-- =============================================================================
-- 244 — Cash Transfer + Cash Receipt (day-close remittance between locations)
-- =============================================================================
-- plan_multi_shop_virtual_company.md, build step 4. A location sends cash/bank
-- money to another location (typically a shop to Head Office at day close):
--   Cash Transfer, approved at the SENDING location:
--       Dr Cash in Transit            Cr sender's Cash/Bank account
--   Cash Receipt, approved at the RECEIVING location:
--       Dr receiver's Cash/Bank       Cr Cash in Transit
-- Cash in Transit is a company-level account link (CASH_IN_TRANSIT_ACCOUNT,
-- resolved via fn_resolve_company_account_link) — never hardcoded. Same shape
-- as SAME_BOOK stock transfers' stock-in-transit pair.
--
-- Rules (user-specified 2026-12-16): one receipt per transfer; the receipt
-- amount always equals the transfer amount (copied server-side, never taken
-- from the client); same currency on both sides (an account with its own
-- currency must match the transfer's); Save Draft + Approve on both documents.
-- The receipt reuses the transfer's exchange rates, so Cash in Transit clears
-- to exactly zero in base and local currency.
--
-- Numbering vs posting codes are separate (same rule as EXV/EXP, PINV/PUR):
-- CSHT numbers a Cash Transfer, CSTP posts it; CSHR numbers a Cash Receipt,
-- CSRP posts it.
-- =============================================================================

-- ── 1. Voucher types + account link type ─────────────────────────────────────
INSERT INTO rim_voucher_types (
    voucher_type_code, type_description, voucher_nature,
    cash_bank_side, reset_frequency, trans_no_format, is_system
) VALUES
    ('CSHT', 'Cash Transfer',          'CONTRA', NULL, 'YEARLY', '{TYPE}/{LOC}/{YYYY}/{SEQ5}', true),
    ('CSTP', 'Cash Transfer Posting',  'CONTRA', NULL, 'YEARLY', '{TYPE}/{LOC}/{YYYY}/{SEQ5}', true),
    ('CSHR', 'Cash Transfer Receipt', 'CONTRA', NULL, 'YEARLY', '{TYPE}/{LOC}/{YYYY}/{SEQ5}', true),
    ('CSRP', 'Cash Receipt Posting',   'CONTRA', NULL, 'YEARLY', '{TYPE}/{LOC}/{YYYY}/{SEQ5}', true)
ON CONFLICT DO NOTHING;

INSERT INTO rim_account_link_types (link_key, link_name, is_system, sort_order, is_active, is_deleted)
SELECT 'CASH_IN_TRANSIT_ACCOUNT', 'Cash in Transit Account', true, 180, true, false
WHERE NOT EXISTS (SELECT 1 FROM rim_account_link_types WHERE link_key = 'CASH_IN_TRANSIT_ACCOUNT');


-- ── 2. rih_cash_transfers ────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS rih_cash_transfers (
    id                  UUID          PRIMARY KEY DEFAULT gen_random_uuid(),
    client_id           UUID          NOT NULL REFERENCES ric_clients(id),
    company_id          UUID          NOT NULL REFERENCES ric_companies(id),
    from_location_id    UUID          NOT NULL REFERENCES ric_locations(id),
    to_location_id      UUID          NOT NULL REFERENCES ric_locations(id),
    transfer_no         TEXT          NOT NULL,
    transfer_date       DATE          NOT NULL,
    from_account_id     UUID          NOT NULL REFERENCES rim_accounts(id),
    currency_id         UUID          NOT NULL REFERENCES rim_currencies(id),
    amount              NUMERIC(18,4) NOT NULL CHECK (amount > 0),
    rate_to_base        NUMERIC(18,8) NOT NULL DEFAULT 1,
    rate_to_local       NUMERIC(18,8) NOT NULL DEFAULT 1,
    reference_no        TEXT,
    remarks             TEXT,
    status              TEXT          NOT NULL DEFAULT 'DRAFT' CHECK (status IN ('DRAFT', 'APPROVED', 'RECEIVED')),
    approved_by         UUID          REFERENCES rim_users(id),
    approved_at         TIMESTAMPTZ,
    posted_voucher_no   TEXT,
    posted_voucher_date DATE,
    receipt_no          TEXT,
    receipt_date        DATE,
    is_deleted          BOOLEAN       NOT NULL DEFAULT false,
    created_at          TIMESTAMPTZ   NOT NULL DEFAULT now(),
    created_by          UUID          REFERENCES rim_users(id),
    updated_at          TIMESTAMPTZ,
    updated_by          UUID          REFERENCES rim_users(id),
    UNIQUE (client_id, company_id, transfer_no, transfer_date),
    CHECK (from_location_id <> to_location_id)
);
CREATE INDEX IF NOT EXISTS idx_cash_transfers_from ON rih_cash_transfers (client_id, company_id, from_location_id, transfer_date DESC);
CREATE INDEX IF NOT EXISTS idx_cash_transfers_to   ON rih_cash_transfers (client_id, company_id, to_location_id, status);

DROP TRIGGER IF EXISTS trg_rih_cash_transfers_updated_at ON rih_cash_transfers;
CREATE TRIGGER trg_rih_cash_transfers_updated_at
    BEFORE UPDATE ON rih_cash_transfers FOR EACH ROW EXECUTE FUNCTION fn_set_updated_at();

ALTER TABLE rih_cash_transfers ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "auth_rw_cash_transfers" ON rih_cash_transfers;
CREATE POLICY "auth_rw_cash_transfers" ON rih_cash_transfers
    FOR ALL TO authenticated
    USING     (client_id  = (current_setting('request.jwt.claims', true)::json->>'client_id')::uuid
           AND company_id = (current_setting('request.jwt.claims', true)::json->>'company_id')::uuid)
    WITH CHECK(client_id  = (current_setting('request.jwt.claims', true)::json->>'client_id')::uuid
           AND company_id = (current_setting('request.jwt.claims', true)::json->>'company_id')::uuid);
REVOKE ALL ON rih_cash_transfers FROM anon;
GRANT SELECT, INSERT, UPDATE ON rih_cash_transfers TO authenticated;
SELECT fn_apply_location_isolation('rih_cash_transfers'::regclass);


-- ── 3. rih_cash_transfer_receipts ─────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS rih_cash_transfer_receipts (
    id                    UUID          PRIMARY KEY DEFAULT gen_random_uuid(),
    client_id             UUID          NOT NULL REFERENCES ric_clients(id),
    company_id            UUID          NOT NULL REFERENCES ric_companies(id),
    from_location_id      UUID          NOT NULL REFERENCES ric_locations(id),
    to_location_id        UUID          NOT NULL REFERENCES ric_locations(id),
    receipt_no            TEXT          NOT NULL,
    receipt_date          DATE          NOT NULL,
    source_transfer_no    TEXT          NOT NULL,
    source_transfer_date  DATE          NOT NULL,
    to_account_id         UUID          NOT NULL REFERENCES rim_accounts(id),
    currency_id           UUID          NOT NULL REFERENCES rim_currencies(id),
    amount                NUMERIC(18,4) NOT NULL CHECK (amount > 0),
    reference_no          TEXT,
    remarks               TEXT,
    status                TEXT          NOT NULL DEFAULT 'DRAFT' CHECK (status IN ('DRAFT', 'APPROVED')),
    approved_by           UUID          REFERENCES rim_users(id),
    approved_at           TIMESTAMPTZ,
    posted_voucher_no     TEXT,
    posted_voucher_date   DATE,
    is_deleted            BOOLEAN       NOT NULL DEFAULT false,
    created_at            TIMESTAMPTZ   NOT NULL DEFAULT now(),
    created_by            UUID          REFERENCES rim_users(id),
    updated_at            TIMESTAMPTZ,
    updated_by            UUID          REFERENCES rim_users(id),
    UNIQUE (client_id, company_id, receipt_no, receipt_date),
    FOREIGN KEY (client_id, company_id, source_transfer_no, source_transfer_date)
        REFERENCES rih_cash_transfers (client_id, company_id, transfer_no, transfer_date)
);
-- One receipt per transfer (a deleted draft frees the transfer again).
CREATE UNIQUE INDEX IF NOT EXISTS uq_cash_transfer_receipts_one_per_transfer
    ON rih_cash_transfer_receipts (client_id, company_id, source_transfer_no, source_transfer_date) WHERE is_deleted = false;
CREATE INDEX IF NOT EXISTS idx_cash_transfer_receipts_to ON rih_cash_transfer_receipts (client_id, company_id, to_location_id, receipt_date DESC);

DROP TRIGGER IF EXISTS trg_rih_cash_transfer_receipts_updated_at ON rih_cash_transfer_receipts;
CREATE TRIGGER trg_rih_cash_transfer_receipts_updated_at
    BEFORE UPDATE ON rih_cash_transfer_receipts FOR EACH ROW EXECUTE FUNCTION fn_set_updated_at();

ALTER TABLE rih_cash_transfer_receipts ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "auth_rw_cash_transfer_receipts" ON rih_cash_transfer_receipts;
CREATE POLICY "auth_rw_cash_transfer_receipts" ON rih_cash_transfer_receipts
    FOR ALL TO authenticated
    USING     (client_id  = (current_setting('request.jwt.claims', true)::json->>'client_id')::uuid
           AND company_id = (current_setting('request.jwt.claims', true)::json->>'company_id')::uuid)
    WITH CHECK(client_id  = (current_setting('request.jwt.claims', true)::json->>'client_id')::uuid
           AND company_id = (current_setting('request.jwt.claims', true)::json->>'company_id')::uuid);
REVOKE ALL ON rih_cash_transfer_receipts FROM anon;
GRANT SELECT, INSERT, UPDATE ON rih_cash_transfer_receipts TO authenticated;
SELECT fn_apply_location_isolation('rih_cash_transfer_receipts'::regclass);


-- ── 4. Shared validation: a Cash/Bank account usable for this currency ───────
CREATE OR REPLACE FUNCTION fn_cash_transfer_check_account(
    p_account_id UUID, p_currency_id UUID, p_role TEXT
)
RETURNS void
LANGUAGE plpgsql
AS $$
DECLARE
    v_acc RECORD;
    v_ccy TEXT;
BEGIN
    SELECT a.account_code, a.account_name, a.account_nature, a.account_currency_id
      INTO v_acc FROM rim_accounts a WHERE a.id = p_account_id AND a.is_deleted = false;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'ACCOUNT_NOT_FOUND' USING DETAIL = format('Select the %s cash or bank account.', p_role);
    END IF;
    IF v_acc.account_nature NOT IN ('Cash', 'Bank') THEN
        RAISE EXCEPTION 'NOT_A_CASH_BANK_ACCOUNT'
            USING DETAIL = format('[%s] %s is not a cash or bank account.', v_acc.account_code, v_acc.account_name);
    END IF;
    IF v_acc.account_currency_id IS NOT NULL AND v_acc.account_currency_id <> p_currency_id THEN
        SELECT currency_id INTO v_ccy FROM rim_currencies WHERE id = v_acc.account_currency_id;
        RAISE EXCEPTION 'CURRENCY_MISMATCH'
            USING DETAIL = format('[%s] %s holds %s; the transfer must be in the same currency.', v_acc.account_code, v_acc.account_name, v_ccy);
    END IF;
END $$;


-- ── 5. fn_save_cash_transfer ─────────────────────────────────────────────────
CREATE OR REPLACE FUNCTION fn_save_cash_transfer(p_header JSONB, p_user_id UUID)
RETURNS TEXT
LANGUAGE plpgsql
AS $$
DECLARE
    v_client_id    UUID := (p_header->>'client_id')::uuid;
    v_company_id   UUID := (p_header->>'company_id')::uuid;
    v_from         UUID := (p_header->>'from_location_id')::uuid;
    v_to           UUID := (p_header->>'to_location_id')::uuid;
    v_transfer_no  TEXT := nullif(trim(p_header->>'transfer_no'), '');
    v_date         DATE := (p_header->>'transfer_date')::date;
    v_account      UUID := (p_header->>'from_account_id')::uuid;
    v_currency     UUID := (p_header->>'currency_id')::uuid;
    v_amount       NUMERIC := (p_header->>'amount')::numeric;
    v_old_status   TEXT;
BEGIN
    IF v_from IS NULL OR v_to IS NULL THEN
        RAISE EXCEPTION 'LOCATION_REQUIRED' USING DETAIL = 'Select both the sending and the receiving location.';
    END IF;
    IF v_from = v_to THEN
        RAISE EXCEPTION 'FROM_TO_LOCATION_SAME' USING DETAIL = 'The receiving location must be different from the sending location.';
    END IF;
    IF v_amount IS NULL OR v_amount <= 0 THEN
        RAISE EXCEPTION 'AMOUNT_REQUIRED' USING DETAIL = 'Enter an amount greater than zero.';
    END IF;
    PERFORM fn_cash_transfer_check_account(v_account, v_currency, 'sending');

    IF v_transfer_no IS NULL THEN
        v_transfer_no := fn_next_trans_no(v_client_id, v_company_id, v_from, 'CSHT');
        INSERT INTO rih_cash_transfers (
            client_id, company_id, from_location_id, to_location_id, transfer_no, transfer_date,
            from_account_id, currency_id, amount, rate_to_base, rate_to_local,
            reference_no, remarks, created_by, updated_by
        ) VALUES (
            v_client_id, v_company_id, v_from, v_to, v_transfer_no, v_date,
            v_account, v_currency, v_amount,
            coalesce((p_header->>'rate_to_base')::numeric, 1), coalesce((p_header->>'rate_to_local')::numeric, 1),
            nullif(p_header->>'reference_no', ''), nullif(p_header->>'remarks', ''), p_user_id, p_user_id
        );
    ELSE
        SELECT status INTO v_old_status FROM rih_cash_transfers
        WHERE client_id = v_client_id AND company_id = v_company_id AND transfer_no = v_transfer_no AND is_deleted = false
        FOR UPDATE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Cash Transfer % not found.', v_transfer_no;
        END IF;
        IF v_old_status <> 'DRAFT' THEN
            RAISE EXCEPTION 'Cash Transfer % is % and cannot be edited.', v_transfer_no, v_old_status;
        END IF;
        UPDATE rih_cash_transfers SET
            from_location_id = v_from, to_location_id = v_to, transfer_date = v_date,
            from_account_id = v_account, currency_id = v_currency, amount = v_amount,
            rate_to_base  = coalesce((p_header->>'rate_to_base')::numeric, 1),
            rate_to_local = coalesce((p_header->>'rate_to_local')::numeric, 1),
            reference_no = nullif(p_header->>'reference_no', ''), remarks = nullif(p_header->>'remarks', ''),
            updated_by = p_user_id
        WHERE client_id = v_client_id AND company_id = v_company_id AND transfer_no = v_transfer_no AND status = 'DRAFT';
    END IF;
    RETURN v_transfer_no;
END $$;
GRANT EXECUTE ON FUNCTION fn_save_cash_transfer(JSONB, UUID) TO authenticated;


-- ── 6. Line builder shared by both approvals ─────────────────────────────────
-- One voucher line in the transfer's own currency; party_* follows the
-- account's own currency, same rules as Expense Voucher (107).
CREATE OR REPLACE FUNCTION fn_cash_transfer_line(
    p_company_id UUID, p_location_id UUID, p_account_id UUID, p_nature TEXT,
    p_amount NUMERIC, p_currency_ccy TEXT, p_rate_to_base NUMERIC, p_rate_to_local NUMERIC,
    p_trans_date DATE, p_line_type TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
AS $$
DECLARE
    v_account_ccy TEXT; v_base_ccy TEXT; v_local_ccy TEXT; v_party_rate NUMERIC; v_party_ccy TEXT;
BEGIN
    SELECT base_currency, local_currency INTO v_base_ccy, v_local_ccy FROM ric_companies WHERE id = p_company_id;
    SELECT c.currency_id INTO v_account_ccy
      FROM rim_accounts a LEFT JOIN rim_currencies c ON c.id = a.account_currency_id WHERE a.id = p_account_id;
    IF v_account_ccy IS NULL OR v_account_ccy = p_currency_ccy THEN
        v_party_rate := 1; v_party_ccy := p_currency_ccy;
    ELSIF v_account_ccy = v_base_ccy THEN
        v_party_rate := p_rate_to_base; v_party_ccy := v_base_ccy;
    ELSIF v_account_ccy = v_local_ccy THEN
        v_party_rate := p_rate_to_local; v_party_ccy := v_local_ccy;
    ELSE
        v_party_rate := fn_get_exchange_rate(p_company_id, p_location_id, p_currency_ccy, v_account_ccy, p_trans_date);
        v_party_ccy := v_account_ccy;
    END IF;
    RETURN jsonb_build_object(
        'account_id', p_account_id, 'trans_nature', p_nature,
        'trans_amount', p_amount, 'trans_currency', p_currency_ccy,
        'base_amount', p_amount * p_rate_to_base, 'base_rate', p_rate_to_base,
        'local_amount', p_amount * p_rate_to_local, 'local_rate', p_rate_to_local,
        'party_amount', p_amount * v_party_rate, 'party_currency', v_party_ccy, 'party_rate', v_party_rate,
        'source_line_type', p_line_type, 'source_line_no', 1);
END $$;


-- ── 7. fn_approve_cash_transfer ──────────────────────────────────────────────
CREATE OR REPLACE FUNCTION fn_approve_cash_transfer(
    p_client_id UUID, p_company_id UUID, p_transfer_no TEXT, p_transfer_date DATE, p_approved_by UUID
)
RETURNS VOID
LANGUAGE plpgsql
AS $$
DECLARE
    v_h        rih_cash_transfers%ROWTYPE;
    v_transit  UUID;
    v_ccy      TEXT;
    v_lines    JSONB;
    v_voucher  RECORD;
BEGIN
    SELECT * INTO v_h FROM rih_cash_transfers
    WHERE client_id = p_client_id AND company_id = p_company_id
      AND transfer_no = p_transfer_no AND transfer_date = p_transfer_date AND is_deleted = false
    FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Cash Transfer % dated % not found', p_transfer_no, p_transfer_date;
    END IF;
    IF v_h.status <> 'DRAFT' THEN
        RAISE EXCEPTION 'Cash Transfer % is % and cannot be approved again', p_transfer_no, v_h.status;
    END IF;

    PERFORM fn_check_approve_permission(p_client_id, p_company_id, 'FN-CSHT');
    IF p_transfer_date > CURRENT_DATE THEN
        RAISE EXCEPTION 'FUTURE_DATE_NOT_ALLOWED' USING DETAIL = 'A cash transfer cannot be dated in the future.';
    END IF;
    PERFORM fn_check_period_open(p_company_id, p_transfer_date);
    PERFORM fn_check_backdate_allowed(p_client_id, p_company_id, 'CASH_TRANSFER', p_transfer_date, v_h.created_at::date);
    PERFORM fn_cash_transfer_check_account(v_h.from_account_id, v_h.currency_id, 'sending');

    v_transit := fn_resolve_company_account_link(p_client_id, p_company_id, 'CASH_IN_TRANSIT_ACCOUNT');
    IF v_transit IS NULL THEN
        RAISE EXCEPTION 'ACCOUNT_LINK_NOT_CONFIGURED'
            USING DETAIL = 'Set the Cash in Transit Account (company level) in Account Link Setup before approving a cash transfer.';
    END IF;

    SELECT currency_id INTO v_ccy FROM rim_currencies WHERE id = v_h.currency_id;
    v_lines := jsonb_build_array(
        fn_cash_transfer_line(p_company_id, v_h.from_location_id, v_transit, 'DR', v_h.amount, v_ccy,
                              v_h.rate_to_base, v_h.rate_to_local, p_transfer_date, 'CASH_IN_TRANSIT'),
        fn_cash_transfer_line(p_company_id, v_h.from_location_id, v_h.from_account_id, 'CR', v_h.amount, v_ccy,
                              v_h.rate_to_base, v_h.rate_to_local, p_transfer_date, 'CASH_BANK'));

    SELECT * INTO v_voucher FROM fn_post_voucher(
        p_client_id, p_company_id, v_h.from_location_id, 'CSTP', p_transfer_date,
        v_lines, 'CASH_TRANSFER', p_transfer_no, p_transfer_date, p_approved_by);

    UPDATE rih_cash_transfers SET
        status = 'APPROVED', approved_by = p_approved_by, approved_at = now(),
        posted_voucher_no = v_voucher.trans_no, posted_voucher_date = v_voucher.trans_date,
        updated_by = p_approved_by
    WHERE id = v_h.id;
END $$;
GRANT EXECUTE ON FUNCTION fn_approve_cash_transfer(UUID, UUID, TEXT, DATE, UUID) TO authenticated;


-- ── 8. fn_save_cash_transfer_receipt ──────────────────────────────────────────────────
-- Amount, currency and both locations are always copied from the transfer;
-- the client only chooses the receiving account, date, reference and remarks.
CREATE OR REPLACE FUNCTION fn_save_cash_transfer_receipt(p_header JSONB, p_user_id UUID)
RETURNS TEXT
LANGUAGE plpgsql
AS $$
DECLARE
    v_client_id   UUID := (p_header->>'client_id')::uuid;
    v_company_id  UUID := (p_header->>'company_id')::uuid;
    v_receipt_no  TEXT := nullif(trim(p_header->>'receipt_no'), '');
    v_date        DATE := (p_header->>'receipt_date')::date;
    v_account     UUID := (p_header->>'to_account_id')::uuid;
    v_t           rih_cash_transfers%ROWTYPE;
    v_old         RECORD;
BEGIN
    SELECT * INTO v_t FROM rih_cash_transfers
    WHERE client_id = v_client_id AND company_id = v_company_id
      AND transfer_no = p_header->>'source_transfer_no'
      AND transfer_date = (p_header->>'source_transfer_date')::date AND is_deleted = false
    FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'TRANSFER_NOT_FOUND' USING DETAIL = 'Select an approved cash transfer to receive.';
    END IF;
    IF v_t.status <> 'APPROVED' THEN
        RAISE EXCEPTION 'TRANSFER_NOT_RECEIVABLE'
            USING DETAIL = format('Cash Transfer %s is %s; only an approved, not yet received transfer can be received.', v_t.transfer_no, v_t.status);
    END IF;
    IF v_date IS NULL OR v_date < v_t.transfer_date THEN
        RAISE EXCEPTION 'RECEIPT_BEFORE_TRANSFER'
            USING DETAIL = format('The receipt date cannot be before the transfer date (%s).', v_t.transfer_date);
    END IF;
    PERFORM fn_cash_transfer_check_account(v_account, v_t.currency_id, 'receiving');

    IF v_receipt_no IS NULL THEN
        IF EXISTS (SELECT 1 FROM rih_cash_transfer_receipts
                   WHERE client_id = v_client_id AND company_id = v_company_id
                     AND source_transfer_no = v_t.transfer_no AND source_transfer_date = v_t.transfer_date
                     AND is_deleted = false) THEN
            RAISE EXCEPTION 'TRANSFER_ALREADY_RECEIVED'
                USING DETAIL = format('Cash Transfer %s already has a receipt.', v_t.transfer_no);
        END IF;
        v_receipt_no := fn_next_trans_no(v_client_id, v_company_id, v_t.to_location_id, 'CSHR');
        INSERT INTO rih_cash_transfer_receipts (
            client_id, company_id, from_location_id, to_location_id, receipt_no, receipt_date,
            source_transfer_no, source_transfer_date, to_account_id, currency_id, amount,
            reference_no, remarks, created_by, updated_by
        ) VALUES (
            v_client_id, v_company_id, v_t.from_location_id, v_t.to_location_id, v_receipt_no, v_date,
            v_t.transfer_no, v_t.transfer_date, v_account, v_t.currency_id, v_t.amount,
            nullif(p_header->>'reference_no', ''), nullif(p_header->>'remarks', ''), p_user_id, p_user_id
        );
    ELSE
        SELECT status, source_transfer_no, source_transfer_date INTO v_old FROM rih_cash_transfer_receipts
        WHERE client_id = v_client_id AND company_id = v_company_id AND receipt_no = v_receipt_no AND is_deleted = false
        FOR UPDATE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Cash Transfer Receipt % not found.', v_receipt_no;
        END IF;
        IF v_old.status <> 'DRAFT' THEN
            RAISE EXCEPTION 'Cash Transfer Receipt % is % and cannot be edited.', v_receipt_no, v_old.status;
        END IF;
        IF v_old.source_transfer_no <> v_t.transfer_no OR v_old.source_transfer_date <> v_t.transfer_date THEN
            RAISE EXCEPTION 'TRANSFER_CHANGE_NOT_ALLOWED'
                USING DETAIL = 'A saved receipt stays linked to its transfer. Create a new receipt instead.';
        END IF;
        UPDATE rih_cash_transfer_receipts SET
            receipt_date = v_date, to_account_id = v_account,
            reference_no = nullif(p_header->>'reference_no', ''), remarks = nullif(p_header->>'remarks', ''),
            updated_by = p_user_id
        WHERE client_id = v_client_id AND company_id = v_company_id AND receipt_no = v_receipt_no AND status = 'DRAFT';
    END IF;
    RETURN v_receipt_no;
END $$;
GRANT EXECUTE ON FUNCTION fn_save_cash_transfer_receipt(JSONB, UUID) TO authenticated;


-- ── 9. fn_approve_cash_transfer_receipt ───────────────────────────────────────────────
CREATE OR REPLACE FUNCTION fn_approve_cash_transfer_receipt(
    p_client_id UUID, p_company_id UUID, p_receipt_no TEXT, p_receipt_date DATE, p_approved_by UUID
)
RETURNS VOID
LANGUAGE plpgsql
AS $$
DECLARE
    v_r        rih_cash_transfer_receipts%ROWTYPE;
    v_t        rih_cash_transfers%ROWTYPE;
    v_transit  UUID;
    v_ccy      TEXT;
    v_lines    JSONB;
    v_voucher  RECORD;
BEGIN
    SELECT * INTO v_r FROM rih_cash_transfer_receipts
    WHERE client_id = p_client_id AND company_id = p_company_id
      AND receipt_no = p_receipt_no AND receipt_date = p_receipt_date AND is_deleted = false
    FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Cash Transfer Receipt % dated % not found', p_receipt_no, p_receipt_date;
    END IF;
    IF v_r.status <> 'DRAFT' THEN
        RAISE EXCEPTION 'Cash Transfer Receipt % is % and cannot be approved again', p_receipt_no, v_r.status;
    END IF;

    PERFORM fn_check_approve_permission(p_client_id, p_company_id, 'FN-CSHR');
    IF p_receipt_date > CURRENT_DATE THEN
        RAISE EXCEPTION 'FUTURE_DATE_NOT_ALLOWED' USING DETAIL = 'A cash receipt cannot be dated in the future.';
    END IF;
    PERFORM fn_check_period_open(p_company_id, p_receipt_date);
    PERFORM fn_check_backdate_allowed(p_client_id, p_company_id, 'CASH_RECEIPT_TRANSFER', p_receipt_date, v_r.created_at::date);

    SELECT * INTO v_t FROM rih_cash_transfers
    WHERE client_id = p_client_id AND company_id = p_company_id
      AND transfer_no = v_r.source_transfer_no AND transfer_date = v_r.source_transfer_date
    FOR UPDATE;
    IF v_t.status <> 'APPROVED' THEN
        RAISE EXCEPTION 'TRANSFER_NOT_RECEIVABLE'
            USING DETAIL = format('Cash Transfer %s is %s and cannot be received.', v_t.transfer_no, v_t.status);
    END IF;
    PERFORM fn_cash_transfer_check_account(v_r.to_account_id, v_t.currency_id, 'receiving');

    v_transit := fn_resolve_company_account_link(p_client_id, p_company_id, 'CASH_IN_TRANSIT_ACCOUNT');
    IF v_transit IS NULL THEN
        RAISE EXCEPTION 'ACCOUNT_LINK_NOT_CONFIGURED'
            USING DETAIL = 'Set the Cash in Transit Account (company level) in Account Link Setup before approving a cash transfer receipt.';
    END IF;

    -- The transfer's own rates, so Cash in Transit clears to exactly zero.
    SELECT currency_id INTO v_ccy FROM rim_currencies WHERE id = v_t.currency_id;
    v_lines := jsonb_build_array(
        fn_cash_transfer_line(p_company_id, v_t.to_location_id, v_r.to_account_id, 'DR', v_t.amount, v_ccy,
                              v_t.rate_to_base, v_t.rate_to_local, p_receipt_date, 'CASH_BANK'),
        fn_cash_transfer_line(p_company_id, v_t.to_location_id, v_transit, 'CR', v_t.amount, v_ccy,
                              v_t.rate_to_base, v_t.rate_to_local, p_receipt_date, 'CASH_IN_TRANSIT'));

    SELECT * INTO v_voucher FROM fn_post_voucher(
        p_client_id, p_company_id, v_t.to_location_id, 'CSRP', p_receipt_date,
        v_lines, 'CASH_RECEIPT_TRANSFER', p_receipt_no, p_receipt_date, p_approved_by);

    UPDATE rih_cash_transfer_receipts SET
        status = 'APPROVED', approved_by = p_approved_by, approved_at = now(),
        posted_voucher_no = v_voucher.trans_no, posted_voucher_date = v_voucher.trans_date,
        updated_by = p_approved_by
    WHERE id = v_r.id;

    UPDATE rih_cash_transfers SET
        status = 'RECEIVED', receipt_no = p_receipt_no, receipt_date = p_receipt_date, updated_by = p_approved_by
    WHERE id = v_t.id;
END $$;
GRANT EXECUTE ON FUNCTION fn_approve_cash_transfer_receipt(UUID, UUID, TEXT, DATE, UUID) TO authenticated;


-- ── 10. Menus for existing companies (fn_seed_client_modules.sql covers new ones)
-- Adding a menu row grants no user access by itself — re-run
-- fn_grant_admin_access(user_id, client_id, company_id) for users who need it.
INSERT INTO ric_master_menus (
    client_id, company_id, module_id, feature_code, feature_name, screen_name,
    serial_no, group_code, group_name, group_serial_no,
    approve_allowed, copy_allowed, excel_upload_allowed
)
SELECT co.client_id, co.id, sm.id, x.feature_code, x.feature_name, x.screen_name,
       x.serial_no, 'FN-TXN', 'Transactions', 0, true, false, false
FROM ric_companies co
JOIN ric_system_modules sm ON sm.client_id = co.client_id AND sm.company_id = co.id AND sm.module_code = 'FN'
CROSS JOIN (VALUES
    ('FN-CSHT', 'Cash Transfer', '/finance/cash-transfers', 5),
    ('FN-CSHR', 'Cash Transfer Receipt', '/finance/cash-transfer-receipts', 6)
) AS x(feature_code, feature_name, screen_name, serial_no)
ON CONFLICT (client_id, company_id, feature_code) DO UPDATE
    SET group_code = excluded.group_code, group_name = excluded.group_name, group_serial_no = excluded.group_serial_no;
