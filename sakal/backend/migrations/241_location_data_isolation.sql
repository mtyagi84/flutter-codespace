-- =============================================================================
-- 241 — Location data isolation (shop users see/write only their own locations)
-- =============================================================================
-- Design + benchmarks: sakal/docs/screens/plan_multi_shop_virtual_company.md
-- ("Data isolation — FINAL design").
--
-- Model:
--   * rim_users.all_locations (default false = deny by default). HO users get
--     true and keep the plain `authenticated` role — nothing changes for them.
--   * Everyone else logs in as `authenticated_scoped`, a MEMBER of
--     `authenticated` (inherits every existing GRANT and every existing
--     permissive auth_rw_<table> policy). Each location-bearing table gets ONE
--     extra RESTRICTIVE policy `loc_scope` for that role only, so for a shop
--     user: company check AND location check.
--   * Line tables had no location column — they get location_id (and
--     to_location_id for transfer documents) maintained by triggers copied
--     from their header, so no fn_save_* signature changes.
--   * Deliberately company-wide (not isolated): ril_trans_no_seq (transfer
--     requests/receipts are numbered at another location), rim_exchange_rates
--     (stock valuation reads every location's rates), loyalty tables
--     (customer points are shared across shops), opening balances, prospect
--     conversions, company doc numbering, all master data.
--
-- Invariant kept by triggers below: an all_locations user has NO rows in
-- ric_user_location_access. This keeps the ~60 existing report views/functions
-- that use the old "no rows = all locations" pattern correct without
-- rewriting them (HO: no rows -> all; shop users: RLS filters regardless).
--
-- Future tables with a location column: call
--   SELECT fn_apply_location_isolation('<table>'::regclass);
-- and, for a new generic batch/serial document type, insert its header into
-- ric_doc_location_sources.
-- =============================================================================

-- ── 1. User flag ─────────────────────────────────────────────────────────────
ALTER TABLE rim_users ADD COLUMN IF NOT EXISTS all_locations BOOLEAN NOT NULL DEFAULT false;

-- Preserve today's effective behaviour for users that exist when this runs:
-- no access rows meant "all locations".
UPDATE rim_users u SET all_locations = true
WHERE NOT u.all_locations
  AND NOT EXISTS (SELECT 1 FROM ric_user_location_access a
                  WHERE a.user_id = u.id AND a.is_deleted = false);

-- ── 2. Scoped role ───────────────────────────────────────────────────────────
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated_scoped') THEN
        CREATE ROLE authenticated_scoped NOLOGIN INHERIT;
    END IF;
END $$;
GRANT authenticated TO authenticated_scoped;
GRANT authenticated_scoped TO authenticator;

-- ── 3. Helper: the caller's permitted locations ──────────────────────────────
-- SECURITY DEFINER so it reads rim_users / ric_user_location_access regardless
-- of their RLS. Policies call it as `(SELECT fn_user_location_ids())::uuid[]`
-- so it runs once per statement, not once per row (per-row was ~100x slower).
CREATE OR REPLACE FUNCTION fn_user_location_ids()
RETURNS uuid[]
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
    WITH c AS (
        SELECT nullif(current_setting('request.jwt.claims', true), '')::json AS j
    ), u AS (
        SELECT usr.id, usr.all_locations,
               nullif(c.j->>'company_id', '')::uuid AS company_id
        FROM c JOIN rim_users usr ON usr.id = nullif(c.j->>'user_id', '')::uuid
        WHERE usr.is_deleted = false
    )
    SELECT coalesce((
        SELECT CASE WHEN u.all_locations THEN
                   (SELECT array_agg(l.id) FROM ric_locations l
                    WHERE l.company_id = u.company_id AND l.is_deleted = false)
               ELSE
                   (SELECT array_agg(a.location_id) FROM ric_user_location_access a
                    WHERE a.user_id = u.id AND a.company_id = u.company_id
                      AND a.is_active = true AND a.is_deleted = false)
               END
        FROM u), '{}'::uuid[]);
$$;

-- ── 4. Keep users / access rows consistent, and stop self-escalation ────────
CREATE OR REPLACE FUNCTION trg_rim_users_all_locations_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        -- The first user of a client is the registering admin.
        IF NOT EXISTS (SELECT 1 FROM rim_users WHERE client_id = NEW.client_id) THEN
            NEW.all_locations := true;
        END IF;
    END IF;

    -- session_user is the login role; current_user here is the function owner,
    -- so the role PostgREST switched to is read from current_setting('role').
    IF current_setting('role', true) = 'authenticated_scoped'
       AND ((TG_OP = 'INSERT' AND NEW.all_locations)
            OR (TG_OP = 'UPDATE' AND NEW.all_locations IS DISTINCT FROM OLD.all_locations)) THEN
        RAISE EXCEPTION 'NOT_PERMITTED'
            USING DETAIL = 'Only a user with access to all locations can change "Access to all locations".';
    END IF;
    RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS trg_rim_users_all_locations_guard ON rim_users;
CREATE TRIGGER trg_rim_users_all_locations_guard
    BEFORE INSERT OR UPDATE OF all_locations ON rim_users
    FOR EACH ROW EXECUTE FUNCTION trg_rim_users_all_locations_guard();

CREATE OR REPLACE FUNCTION trg_rim_users_all_locations_clear_access()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
    DELETE FROM ric_user_location_access WHERE user_id = NEW.id;
    RETURN NULL;
END $$;

DROP TRIGGER IF EXISTS trg_rim_users_all_locations_clear_access ON rim_users;
CREATE TRIGGER trg_rim_users_all_locations_clear_access
    AFTER UPDATE OF all_locations ON rim_users
    FOR EACH ROW WHEN (NEW.all_locations AND NOT OLD.all_locations)
    EXECUTE FUNCTION trg_rim_users_all_locations_clear_access();

CREATE OR REPLACE FUNCTION trg_ric_user_location_access_guard()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    v_name text;
BEGIN
    SELECT full_name INTO v_name FROM rim_users WHERE id = NEW.user_id AND all_locations;
    IF FOUND THEN
        RAISE EXCEPTION 'USER_HAS_ALL_LOCATIONS'
            USING DETAIL = format('%s already has access to all locations. Untick "Access to all locations" first to restrict them to specific locations.', v_name);
    END IF;
    RETURN NEW;
END $$;

DROP TRIGGER IF EXISTS trg_ric_user_location_access_guard ON ric_user_location_access;
CREATE TRIGGER trg_ric_user_location_access_guard
    BEFORE INSERT OR UPDATE OF user_id ON ric_user_location_access
    FOR EACH ROW EXECUTE FUNCTION trg_ric_user_location_access_guard();

-- ── 5. Line tables: location_id copied from the header ───────────────────────
-- Generic batch/serial/transport tables are keyed by source_doc_type; this
-- table says which header holds the location for each document type.
CREATE TABLE IF NOT EXISTS ric_doc_location_sources (
    source_doc_type     TEXT PRIMARY KEY,
    header_table        TEXT NOT NULL,
    no_column           TEXT NOT NULL,
    date_column         TEXT NOT NULL,
    location_column     TEXT NOT NULL,
    to_location_column  TEXT
);
REVOKE ALL ON ric_doc_location_sources FROM anon, authenticated;

INSERT INTO ric_doc_location_sources VALUES
    ('GRN',              'rih_grn_headers',              'grn_no',        'grn_date',        'location_id',      NULL),
    ('PURCHASE_RETURN',  'rih_purchase_return_headers',  'return_no',     'return_date',     'location_id',      NULL),
    ('MATERIAL_ISSUE',   'rih_material_issue_headers',   'issue_no',      'issue_date',      'location_id',      NULL),
    ('STOCK_ADJUSTMENT', 'rih_stock_adjustment_headers', 'adjustment_no', 'adjustment_date', 'location_id',      NULL),
    ('STOCK_COUNT',      'rih_stock_count_headers',      'count_no',      'count_date',      'location_id',      NULL),
    ('STOCK_TRANSFER',   'rih_stock_transfers',          'transfer_no',   'transfer_date',   'from_location_id', 'to_location_id'),
    ('STOCK_RECEIPT',    'rih_stock_receipts',           'receipt_no',    'receipt_date',    'from_location_id', 'to_location_id'),
    ('SALES_INVOICE',    'rih_sales_invoices',           'invoice_no',    'invoice_date',    'location_id',      NULL),
    ('SALES_RETURN',     'rih_sales_return_headers',     'return_no',     'return_date',     'location_id',      NULL),
    ('SALES_DELIVERY',   'rih_sales_delivery_headers',   'delivery_no',   'delivery_date',   'location_id',      NULL)
ON CONFLICT (source_doc_type) DO UPDATE SET
    header_table = EXCLUDED.header_table, no_column = EXCLUDED.no_column,
    date_column = EXCLUDED.date_column, location_column = EXCLUDED.location_column,
    to_location_column = EXCLUDED.to_location_column;

CREATE OR REPLACE FUNCTION trg_locsync_generic_doc()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
    m      ric_doc_location_sources%ROWTYPE;
    v_loc  uuid;
    v_to   uuid;
BEGIN
    SELECT * INTO m FROM ric_doc_location_sources WHERE source_doc_type = NEW.source_doc_type;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'DOC_LOCATION_SOURCE_MISSING'
            USING DETAIL = format('Document type %s has no location mapping. Add it to ric_doc_location_sources.', NEW.source_doc_type);
    END IF;
    EXECUTE format('SELECT %I, %s FROM %I WHERE client_id = $1 AND company_id = $2 AND %I = $3 AND %I = $4',
                   m.location_column,
                   CASE WHEN m.to_location_column IS NULL THEN 'NULL::uuid' ELSE quote_ident(m.to_location_column) END,
                   m.header_table, m.no_column, m.date_column)
        INTO v_loc, v_to
        USING NEW.client_id, NEW.company_id, NEW.source_doc_no, NEW.source_doc_date;
    NEW.location_id    := v_loc;
    NEW.to_location_id := v_to;
    RETURN NEW;
END $$;

DO $gen$
DECLARE
    v_children text[] := ARRAY[
        'rid_bank_reconciliation_matches', 'rid_bank_statement_lines', 'rid_cash_receipt_lines',
        'rid_expense_voucher_lines', 'rid_grn_charge_lines', 'rid_grn_lines',
        'rid_material_issue_lines', 'rid_material_requisition_lines', 'rid_opening_stock_lines',
        'rid_pos_shift_denomination_counts', 'rih_pos_shift_opening_float', 'rih_pos_payouts',
        'rid_po_payment_terms', 'rid_po_charge_lines', 'rid_purchase_order_lines',
        'rid_purchase_return_charge_lines', 'rid_purchase_return_lines', 'rid_sales_delivery_lines',
        'rid_sales_invoice_lines', 'rid_sales_invoice_charges', 'rid_sales_order_charges',
        'rid_sales_order_lines', 'rid_sales_quotation_charges', 'rid_sales_quotation_lines',
        'rid_sales_return_charges', 'rid_sales_return_lines', 'rid_stock_adjustment_lines',
        'rid_stock_count_lines', 'rid_stock_count_review_sources', 'rid_stock_receipt_lines',
        'rid_stock_transfer_request_lines', 'rid_stock_transfer_charge_lines', 'rid_stock_transfer_lines'];
    v_generic  text[] := ARRAY['rid_transaction_line_batches', 'rid_transaction_line_serials', 'rid_transport_details'];
    r          record;
    v_n        int;
    v_from     text;
    v_to       text;
    v_join_new text;
    v_join_c   text;
    v_cols     text;
    v_date     text;
    v_body     text;
    g          text;
    m          record;
BEGIN
    CREATE TEMP TABLE _locsync (child text, parent text, child_cols text[], parent_cols text[]) ON COMMIT DROP;

    -- Children resolved through their real FK to a location-bearing header.
    FOREACH g IN ARRAY v_children LOOP
        INSERT INTO _locsync
        SELECT g, pc.relname,
               (SELECT array_agg(a.attname::text ORDER BY k.ord) FROM unnest(con.conkey) WITH ORDINALITY k(att, ord)
                  JOIN pg_attribute a ON a.attrelid = con.conrelid AND a.attnum = k.att),
               (SELECT array_agg(a.attname::text ORDER BY k.ord) FROM unnest(con.confkey) WITH ORDINALITY k(att, ord)
                  JOIN pg_attribute a ON a.attrelid = con.confrelid AND a.attnum = k.att)
        FROM pg_constraint con
        JOIN pg_class pc ON pc.oid = con.confrelid
        WHERE con.conrelid = ('public.' || g)::regclass AND con.contype = 'f'
          AND EXISTS (SELECT 1 FROM pg_attribute a WHERE a.attrelid = con.confrelid AND NOT a.attisdropped
                      AND a.attname IN ('location_id', 'from_location_id'));
        GET DIAGNOSTICS v_n = ROW_COUNT;
        IF v_n <> 1 THEN
            RAISE EXCEPTION 'Expected exactly one location-bearing parent FK on %, found %', g, v_n;
        END IF;
    END LOOP;

    -- Children with no FK but keyed by the sales invoice.
    INSERT INTO _locsync VALUES
        ('rid_pos_tender_lines', 'rih_sales_invoices',
         ARRAY['client_id','company_id','invoice_no','invoice_date'], ARRAY['client_id','company_id','invoice_no','invoice_date']),
        ('rid_sales_invoice_line_bundle_components', 'rih_sales_invoices',
         ARRAY['client_id','company_id','invoice_no','invoice_date'], ARRAY['client_id','company_id','invoice_no','invoice_date']);

    FOR r IN SELECT * FROM _locsync LOOP
        v_from := CASE WHEN EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'public'
                                    AND table_name = r.parent AND column_name = 'location_id')
                       THEN 'location_id' ELSE 'from_location_id' END;
        v_to   := CASE WHEN EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'public'
                                    AND table_name = r.parent AND column_name = 'to_location_id')
                       THEN 'to_location_id' END;

        EXECUTE format('ALTER TABLE %I ADD COLUMN IF NOT EXISTS location_id uuid', r.child);
        IF v_to IS NOT NULL THEN
            EXECUTE format('ALTER TABLE %I ADD COLUMN IF NOT EXISTS to_location_id uuid', r.child);
        END IF;

        SELECT string_agg(format('p.%I = NEW.%I', r.parent_cols[i], r.child_cols[i]), ' AND '),
               string_agg(format('p.%I = c.%I',   r.parent_cols[i], r.child_cols[i]), ' AND '),
               string_agg(quote_ident(r.child_cols[i]), ', ')
          INTO v_join_new, v_join_c, v_cols
          FROM generate_subscripts(r.child_cols, 1) i;

        EXECUTE format($f$
            CREATE OR REPLACE FUNCTION %I() RETURNS trigger
            LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $b$
            BEGIN
                SELECT p.%I%s INTO NEW.location_id%s FROM %I p WHERE %s;
                RETURN NEW;
            END $b$$f$,
            'trg_locsync_' || r.child, v_from,
            CASE WHEN v_to IS NULL THEN '' ELSE ', p.to_location_id' END,
            CASE WHEN v_to IS NULL THEN '' ELSE ', NEW.to_location_id' END,
            r.parent, v_join_new);
        EXECUTE format('DROP TRIGGER IF EXISTS trg_locsync ON %I', r.child);
        EXECUTE format('CREATE TRIGGER trg_locsync BEFORE INSERT OR UPDATE OF %s ON %I FOR EACH ROW EXECUTE FUNCTION %I()',
                       v_cols, r.child, 'trg_locsync_' || r.child);

        EXECUTE format('UPDATE %I c SET location_id = p.%I%s FROM %I p WHERE %s',
                       r.child, v_from,
                       CASE WHEN v_to IS NULL THEN '' ELSE ', to_location_id = p.to_location_id' END,
                       r.parent, v_join_c);

        -- Index: (client, company, location[, document date]) — the date is the
        -- last FK key column when that column is a date.
        SELECT r.child_cols[array_length(r.child_cols, 1)] INTO v_date
        WHERE (SELECT data_type FROM information_schema.columns WHERE table_schema = 'public' AND table_name = r.child
               AND column_name = r.child_cols[array_length(r.child_cols, 1)]) = 'date';
        EXECUTE format('CREATE INDEX IF NOT EXISTS %I ON %I (client_id, company_id, location_id%s)',
                       left('idx_' || r.child, 55) || '_loc', r.child,
                       CASE WHEN v_date IS NULL THEN '' ELSE ', ' || quote_ident(v_date) END);
        v_date := NULL;
    END LOOP;

    -- Generic doc tables.
    FOREACH g IN ARRAY v_generic LOOP
        EXECUTE format('ALTER TABLE %I ADD COLUMN IF NOT EXISTS location_id uuid', g);
        EXECUTE format('ALTER TABLE %I ADD COLUMN IF NOT EXISTS to_location_id uuid', g);
        EXECUTE format('DROP TRIGGER IF EXISTS trg_locsync ON %I', g);
        EXECUTE format('CREATE TRIGGER trg_locsync BEFORE INSERT OR UPDATE OF source_doc_type, source_doc_no, source_doc_date ON %I '
                       'FOR EACH ROW EXECUTE FUNCTION trg_locsync_generic_doc()', g);
        FOR m IN SELECT * FROM ric_doc_location_sources LOOP
            EXECUTE format('UPDATE %I c SET location_id = p.%I, to_location_id = %s FROM %I p '
                           'WHERE c.source_doc_type = %L AND p.client_id = c.client_id AND p.company_id = c.company_id '
                           'AND p.%I = c.source_doc_no AND p.%I = c.source_doc_date',
                           g, m.location_column,
                           CASE WHEN m.to_location_column IS NULL THEN 'NULL' ELSE 'p.' || quote_ident(m.to_location_column) END,
                           m.header_table, m.source_doc_type, m.no_column, m.date_column);
        END LOOP;
        EXECUTE format('CREATE INDEX IF NOT EXISTS %I ON %I (client_id, company_id, location_id)', 'idx_' || g || '_loc', g);
    END LOOP;

    -- Header location changes propagate to every child (FK children + generic).
    FOR r IN
        SELECT parent FROM _locsync
        UNION SELECT header_table FROM ric_doc_location_sources
    LOOP
        v_from := CASE WHEN EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'public'
                                    AND table_name = r.parent AND column_name = 'location_id')
                       THEN 'location_id' ELSE 'from_location_id' END;
        v_to   := CASE WHEN EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema = 'public'
                                    AND table_name = r.parent AND column_name = 'to_location_id')
                       THEN 'to_location_id' END;
        v_body := '';
        FOR m IN SELECT * FROM _locsync WHERE parent = r.parent LOOP
            SELECT string_agg(format('c.%I = NEW.%I', m.child_cols[i], m.parent_cols[i]), ' AND ')
              INTO v_join_c FROM generate_subscripts(m.child_cols, 1) i;
            v_body := v_body || format('UPDATE %I c SET location_id = NEW.%I%s WHERE %s; ',
                                       m.child, v_from,
                                       CASE WHEN v_to IS NULL THEN '' ELSE ', to_location_id = NEW.to_location_id' END,
                                       v_join_c);
        END LOOP;
        FOR m IN SELECT * FROM ric_doc_location_sources WHERE header_table = r.parent LOOP
            FOREACH g IN ARRAY v_generic LOOP
                v_body := v_body || format('UPDATE %I SET location_id = NEW.%I, to_location_id = %s '
                                           'WHERE client_id = NEW.client_id AND company_id = NEW.company_id '
                                           'AND source_doc_type = %L AND source_doc_no = NEW.%I AND source_doc_date = NEW.%I; ',
                                           g, m.location_column,
                                           CASE WHEN m.to_location_column IS NULL THEN 'NULL' ELSE 'NEW.' || quote_ident(m.to_location_column) END,
                                           m.source_doc_type, m.no_column, m.date_column);
            END LOOP;
        END LOOP;

        EXECUTE format($f$
            CREATE OR REPLACE FUNCTION %I() RETURNS trigger
            LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $b$
            BEGIN %s RETURN NULL; END $b$$f$,
            'trg_locprop_' || r.parent, v_body);
        EXECUTE format('DROP TRIGGER IF EXISTS trg_locprop ON %I', r.parent);
        EXECUTE format('CREATE TRIGGER trg_locprop AFTER UPDATE OF %s ON %I FOR EACH ROW WHEN (%s) EXECUTE FUNCTION %I()',
                       quote_ident(v_from) || CASE WHEN v_to IS NULL THEN '' ELSE ', to_location_id' END,
                       r.parent,
                       format('NEW.%1$I IS DISTINCT FROM OLD.%1$I', v_from)
                         || CASE WHEN v_to IS NULL THEN '' ELSE ' OR NEW.to_location_id IS DISTINCT FROM OLD.to_location_id' END,
                       'trg_locprop_' || r.parent);
    END LOOP;
END $gen$;

-- ── 6. Restrictive policies ──────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION fn_apply_location_isolation(p_table regclass)
RETURNS void
LANGUAGE plpgsql
AS $$
DECLARE
    v_has_loc  boolean;
    v_has_from boolean;
    v_has_to   boolean;
    v_ids      constant text := '(SELECT fn_user_location_ids())::uuid[]';
    v_pred     text;
BEGIN
    SELECT bool_or(attname = 'location_id'), bool_or(attname = 'from_location_id'), bool_or(attname = 'to_location_id')
      INTO v_has_loc, v_has_from, v_has_to
      FROM pg_attribute WHERE attrelid = p_table AND attnum > 0 AND NOT attisdropped;

    IF v_has_from AND v_has_to THEN
        v_pred := format('from_location_id = ANY (%1$s) OR to_location_id = ANY (%1$s)', v_ids);
    ELSIF v_has_loc AND v_has_to THEN
        v_pred := format('location_id = ANY (%1$s) OR to_location_id = ANY (%1$s)', v_ids);
    ELSIF v_has_loc THEN
        v_pred := format('location_id = ANY (%s)', v_ids);
    ELSE
        RAISE EXCEPTION '% has no location column to isolate on', p_table;
    END IF;

    EXECUTE format('ALTER TABLE %s ENABLE ROW LEVEL SECURITY', p_table);
    EXECUTE format('DROP POLICY IF EXISTS loc_scope ON %s', p_table);
    EXECUTE format('CREATE POLICY loc_scope ON %s AS RESTRICTIVE FOR ALL TO authenticated_scoped USING (%s) WITH CHECK (%s)',
                   p_table, v_pred, v_pred);
END $$;

DO $$
DECLARE
    t text;
BEGIN
    FOR t IN
        SELECT DISTINCT c.table_name
        FROM information_schema.columns c
        JOIN information_schema.tables tb USING (table_schema, table_name)
        WHERE c.table_schema = 'public' AND tb.table_type = 'BASE TABLE'
          AND c.column_name IN ('location_id', 'from_location_id')
          AND c.table_name NOT IN ('ril_trans_no_seq', 'rim_exchange_rates', 'ric_user_location_access')
        ORDER BY 1
    LOOP
        PERFORM fn_apply_location_isolation(('public.' || t)::regclass);
    END LOOP;
END $$;

-- Access rows: a shop user sees only their own rows and can never write any
-- (otherwise they could grant themselves more locations through the API).
DROP POLICY IF EXISTS loc_scope ON ric_user_location_access;
CREATE POLICY loc_scope ON ric_user_location_access AS RESTRICTIVE FOR ALL TO authenticated_scoped
    USING (user_id = nullif(current_setting('request.jwt.claims', true)::json->>'user_id', '')::uuid)
    WITH CHECK (false);

-- Users: a shop user may read the user list but only edit their own row.
DROP POLICY IF EXISTS loc_scope_write ON rim_users;
CREATE POLICY loc_scope_write ON rim_users AS RESTRICTIVE FOR UPDATE TO authenticated_scoped
    USING (id = nullif(current_setting('request.jwt.claims', true)::json->>'user_id', '')::uuid)
    WITH CHECK (id = nullif(current_setting('request.jwt.claims', true)::json->>'user_id', '')::uuid);
DROP POLICY IF EXISTS loc_scope_insert ON rim_users;
CREATE POLICY loc_scope_insert ON rim_users AS RESTRICTIVE FOR INSERT TO authenticated_scoped WITH CHECK (false);
DROP POLICY IF EXISTS loc_scope_delete ON rim_users;
CREATE POLICY loc_scope_delete ON rim_users AS RESTRICTIVE FOR DELETE TO authenticated_scoped USING (false);

-- ── 7. Accessible-locations view (new rule: all_locations, else assigned) ────
CREATE OR REPLACE VIEW v_user_accessible_locations AS
SELECT loc.id, loc.client_id, loc.company_id, loc.location_name, loc.location_short
FROM ric_locations loc
WHERE loc.is_deleted = false
  AND loc.id = ANY ((SELECT fn_user_location_ids())::uuid[]);
ALTER VIEW v_user_accessible_locations SET (security_invoker = true);

-- ── 8. Login: role claim + location check ────────────────────────────────────
CREATE OR REPLACE FUNCTION public.fn_login_finish(p_user rim_users, p_password text)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
AS $function$
DECLARE
    v_client       ric_clients%rowtype;
    v_company      ric_companies%rowtype;
    v_token        text;
    v_secret       text;
    v_is_first_login boolean;
    v_locations    uuid[];
    v_location_id  uuid;
BEGIN
    SELECT * INTO v_client
    FROM ric_clients
    WHERE id = p_user.client_id
      AND is_deleted = false
      AND is_active  = true;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'INVALID_CREDENTIALS';
    END IF;

    IF v_client.license_status = 'EXPIRED' THEN
        RAISE EXCEPTION 'LICENSE_EXPIRED';
    END IF;

    IF v_client.license_status = 'TRIAL'
       AND v_client.trial_end_date < current_date THEN
        UPDATE ric_clients SET license_status = 'EXPIRED' WHERE id = v_client.id;
        RAISE EXCEPTION 'TRIAL_EXPIRED';
    END IF;

    IF NOT p_user.is_active THEN
        RAISE EXCEPTION 'ACCOUNT_INACTIVE';
    END IF;

    IF p_user.locked_until IS NOT NULL AND p_user.locked_until > now() THEN
        RAISE EXCEPTION 'ACCOUNT_LOCKED';
    END IF;

    -- Verify bcrypt password
    IF p_user.password_hash != crypt(p_password, p_user.password_hash) THEN
        UPDATE rim_users
        SET failed_attempts = failed_attempts + 1,
            locked_until = CASE
                WHEN failed_attempts + 1 >= 5
                THEN now() + interval '30 minutes'
                ELSE locked_until
            END
        WHERE id = p_user.id;
        RAISE EXCEPTION 'INVALID_CREDENTIALS';
    END IF;

    -- Location access (241). Checked only after a correct password, so an
    -- unauthenticated caller learns nothing about the account.
    IF p_user.all_locations THEN
        v_location_id := p_user.default_location_id;
    ELSE
        SELECT array_agg(a.location_id ORDER BY a.is_default DESC, a.created_at)
          INTO v_locations
          FROM ric_user_location_access a
          JOIN ric_locations l ON l.id = a.location_id AND l.is_deleted = false
         WHERE a.user_id = p_user.id AND a.company_id = p_user.company_id
           AND a.is_active = true AND a.is_deleted = false;
        IF v_locations IS NULL THEN
            RAISE EXCEPTION 'NO_LOCATION_ASSIGNED'
                USING DETAIL = 'Your user has no location assigned. Contact your administrator.';
        END IF;
        v_location_id := CASE WHEN p_user.default_location_id = ANY (v_locations)
                              THEN p_user.default_location_id ELSE v_locations[1] END;
    END IF;

    -- Success — reset lockout counters and record login time
    UPDATE rim_users
    SET failed_attempts = 0,
        locked_until    = null,
        last_login_at   = now()
    WHERE id = p_user.id;

    -- First-login detection (225) — atomically claim it per COMPANY.
    UPDATE ric_companies
    SET first_login_at = now()
    WHERE id = p_user.company_id AND first_login_at IS NULL;
    v_is_first_login := FOUND;

    SELECT * INTO v_company
    FROM ric_companies
    WHERE id = p_user.company_id;

    BEGIN
        v_secret := coalesce(
            current_setting('app.jwt_secret', true),
            (SELECT value FROM _sakal_config WHERE key = 'jwt_secret')
        );
        IF v_secret IS NOT NULL THEN
            v_token := sign(
                json_build_object(
                    'role',       CASE WHEN p_user.all_locations THEN 'authenticated' ELSE 'authenticated_scoped' END,
                    'user_id',    p_user.id::text,
                    'client_id',  p_user.client_id::text,
                    'company_id', p_user.company_id::text,
                    'iat',        extract(epoch FROM now())::integer,
                    'exp',        extract(epoch FROM (now() + interval '8 hours'))::integer
                )::json,
                v_secret
            );
        END IF;
    EXCEPTION WHEN others THEN
        RAISE NOTICE 'JWT sign error (access_token will be null): %', SQLERRM;
        v_token := null;
    END;

    RETURN json_build_object(
        'user_id',      p_user.id,
        'client_id',    p_user.client_id,
        'client_no',    v_client.client_no,
        'company_id',   p_user.company_id,
        'company_name', coalesce(v_company.company_name, ''),
        'location_id',  v_location_id,
        'all_locations', p_user.all_locations,
        'full_name',    p_user.full_name,
        'username',     p_user.username,
        'must_change',  p_user.must_change_password,
        'is_first_login', v_is_first_login,
        'access_token', v_token,
        'enable_barcode',              coalesce(v_company.enable_barcode, false),
        'enable_part_number',          coalesce(v_company.enable_part_number, false),
        'qty_entry_mode',              coalesce(v_company.qty_entry_mode, 'PACK_AND_LOOSE'),
        'quick_invoice_dispatch_stock', coalesce(v_company.quick_invoice_dispatch_stock, true),
        'quick_invoice_collect_cash',   coalesce(v_company.quick_invoice_collect_cash, true),
        'number_format',               coalesce(v_company.number_format, 'INTERNATIONAL')
    );
END;
$function$;

CREATE OR REPLACE FUNCTION public.fn_pos_pin_login(p_device_uid text, p_pin text)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
AS $function$
DECLARE
    v_device       ric_pos_devices%rowtype;
    v_terminal     ric_pos_terminals%rowtype;
    v_company      ric_companies%rowtype;
    v_candidate    RECORD;
    v_user         rim_users%rowtype;
    v_matched      BOOLEAN := false;
    v_company_name TEXT;
    v_token        TEXT;
    v_secret       TEXT;
BEGIN
    SELECT * INTO v_device FROM ric_pos_devices WHERE device_uid = p_device_uid AND is_deleted = false;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'DEVICE_NOT_REGISTERED';
    END IF;
    IF v_device.is_blocked THEN
        RAISE EXCEPTION 'DEVICE_BLOCKED';
    END IF;
    IF v_device.bound_terminal_id IS NULL THEN
        RAISE EXCEPTION 'DEVICE_NOT_BOUND';
    END IF;
    IF v_device.pin_locked_until IS NOT NULL AND v_device.pin_locked_until > now() THEN
        RAISE EXCEPTION 'PIN_LOCKED'
            USING DETAIL = format('Too many incorrect PINs on this till. Try again after %s.', v_device.pin_locked_until);
    END IF;

    SELECT * INTO v_terminal FROM ric_pos_terminals WHERE id = v_device.bound_terminal_id;
    SELECT * INTO v_company  FROM ric_companies     WHERE id = v_device.company_id;

    -- Candidate set: only users with active, date-effective terminal access
    -- for THIS terminal. A missing/expired row = not a candidate at all
    -- (never "unrestricted").
    FOR v_candidate IN
        SELECT u.* FROM rim_users u
        JOIN ric_user_pos_terminal_access a
          ON a.user_id = u.id AND a.client_id = v_device.client_id AND a.company_id = v_device.company_id
        WHERE a.terminal_id = v_terminal.id
          AND a.is_active = true AND a.is_deleted = false
          AND (a.access_type = 'PERMANENT' OR now() BETWEEN coalesce(a.valid_from, now()) AND coalesce(a.valid_to, now()))
          AND u.is_active = true AND u.is_deleted = false
          AND u.pin_hash IS NOT NULL
          AND (u.locked_until IS NULL OR u.locked_until < now())
    LOOP
        IF crypt(p_pin, v_candidate.pin_hash) = v_candidate.pin_hash THEN
            v_user := v_candidate;
            v_matched := true;
            EXIT;
        END IF;
    END LOOP;

    v_device.last_seen_at := now();

    IF NOT v_matched THEN
        UPDATE ric_pos_devices
           SET failed_pin_attempts = failed_pin_attempts + 1,
               pin_locked_until = CASE
                   WHEN failed_pin_attempts + 1 >= v_company.pos_pin_max_attempts
                   THEN now() + (v_company.pos_pin_lockout_minutes || ' minutes')::interval
                   ELSE pin_locked_until
               END,
               last_seen_at = now()
         WHERE id = v_device.id;
        RAISE EXCEPTION 'INVALID_PIN';
    END IF;

    -- Location access (241): a location-restricted cashier must be assigned
    -- to this till's location, or every POS query would come back empty.
    IF NOT v_user.all_locations AND NOT EXISTS (
        SELECT 1 FROM ric_user_location_access a
        WHERE a.user_id = v_user.id AND a.location_id = v_terminal.location_id
          AND a.is_active = true AND a.is_deleted = false) THEN
        RAISE EXCEPTION 'LOCATION_NOT_ASSIGNED'
            USING DETAIL = 'You are not assigned to this till''s location. Contact your administrator.';
    END IF;

    UPDATE ric_pos_devices SET failed_pin_attempts = 0, pin_locked_until = NULL, last_seen_at = now()
     WHERE id = v_device.id;

    SELECT company_name INTO v_company_name FROM ric_companies WHERE id = v_user.company_id;

    BEGIN
        v_secret := coalesce(
            current_setting('app.jwt_secret', true),
            (SELECT value FROM _sakal_config WHERE key = 'jwt_secret')
        );
        IF v_secret IS NOT NULL THEN
            v_token := sign(
                json_build_object(
                    'role',        CASE WHEN v_user.all_locations THEN 'authenticated' ELSE 'authenticated_scoped' END,
                    'user_id',     v_user.id::text,
                    'client_id',   v_user.client_id::text,
                    'company_id',  v_user.company_id::text,
                    -- POS-specific claims so a later RPC can scope itself to
                    -- this terminal/device without an extra lookup.
                    'pos_terminal_id', v_terminal.id::text,
                    'pos_device_id',   v_device.id::text,
                    'iat', extract(epoch FROM now())::integer,
                    'exp', extract(epoch FROM (now() + interval '8 hours'))::integer
                )::json,
                v_secret
            );
        END IF;
    EXCEPTION WHEN others THEN
        RAISE NOTICE 'JWT sign error (access_token will be null): %', SQLERRM;
        v_token := null;
    END;

    RETURN json_build_object(
        'user_id',       v_user.id,
        'client_id',     v_user.client_id,
        'company_id',    v_user.company_id,
        'company_name',  coalesce(v_company_name, ''),
        'location_id',   v_terminal.location_id,
        'all_locations', v_user.all_locations,
        'full_name',     v_user.full_name,
        'username',      v_user.username,
        'pos_terminal_id', v_terminal.id,
        'pos_terminal_name', v_terminal.terminal_name,
        'pos_device_id', v_device.id,
        'access_token',  v_token
    );
END;
$function$;

-- ── 9. Indexes for location-first access on the largest tables ───────────────
CREATE INDEX IF NOT EXISTS idx_rih_si_location_date
    ON rih_sales_invoices (client_id, company_id, location_id, invoice_date DESC);
CREATE INDEX IF NOT EXISTS idx_rid_finance_lines_location_date
    ON rid_finance_lines (client_id, company_id, location_id, trans_date);
CREATE INDEX IF NOT EXISTS idx_ril_stock_ledger_location_date
    ON ril_stock_ledger (client_id, company_id, location_id, trans_date);
