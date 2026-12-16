-- 241 — Location data isolation.
-- Shop user (location A only), HO user (all locations), unassigned user.
-- Results observed under each role are captured into transaction-local GUCs
-- (pgTAP itself is not callable as authenticated_scoped), then asserted.
BEGIN;

DO $$
DECLARE
    v_client  uuid := '24100000-0000-0000-0000-000000000001';
    v_company uuid := '24100000-0000-0000-0000-000000000002';
    v_loc_a   uuid := '24100000-0000-0000-0000-00000000000a';  -- shop A
    v_loc_b   uuid := '24100000-0000-0000-0000-00000000000b';  -- store
    v_loc_c   uuid := '24100000-0000-0000-0000-00000000000c';  -- shop C
    v_ho      uuid := '24100000-0000-0000-0000-000000000011';
    v_shop    uuid := '24100000-0000-0000-0000-000000000012';
    v_none    uuid := '24100000-0000-0000-0000-000000000013';
    v_prod    uuid := '24100000-0000-0000-0000-000000000021';
BEGIN
    INSERT INTO ric_clients (id, client_name) VALUES (v_client, 'Isolation Test Client');
    INSERT INTO ric_companies (id, client_id, company_name) VALUES (v_company, v_client, 'Isolation Test Co');
    INSERT INTO ric_locations (id, client_id, company_id, location_name) VALUES
        (v_loc_a, v_client, v_company, 'Shop A'),
        (v_loc_b, v_client, v_company, 'Store'),
        (v_loc_c, v_client, v_company, 'Shop C');
    -- First user of the client => all_locations by trigger.
    INSERT INTO rim_users (id, client_id, company_id, username, full_name, password_hash, default_location_id) VALUES
        (v_ho,   v_client, v_company, 'iso_ho',   'HO User',   crypt('pw', gen_salt('bf')), v_loc_b);
    INSERT INTO rim_users (id, client_id, company_id, username, full_name, password_hash, default_location_id) VALUES
        (v_shop, v_client, v_company, 'iso_shop', 'Shop User', crypt('pw', gen_salt('bf')), v_loc_b),
        (v_none, v_client, v_company, 'iso_none', 'No Access', crypt('pw', gen_salt('bf')), NULL);
    INSERT INTO ric_user_location_access (client_id, company_id, user_id, location_id)
        VALUES (v_client, v_company, v_shop, v_loc_a);
    INSERT INTO rim_products (id, client_id, company_id, product_code, product_name)
        VALUES (v_prod, v_client, v_company, 'ISO-P1', 'Isolation Product');

    INSERT INTO rih_material_requisition_headers (client_id, company_id, location_id, requisition_no, requisition_date) VALUES
        (v_client, v_company, v_loc_a, 'MREQ-A', '2026-01-10'),
        (v_client, v_company, v_loc_b, 'MREQ-B', '2026-01-10'),
        (v_client, v_company, v_loc_c, 'MREQ-MOVE', '2026-01-10');
    INSERT INTO rid_material_requisition_lines (client_id, company_id, requisition_no, requisition_date, serial_no, product_id) VALUES
        (v_client, v_company, 'MREQ-A', '2026-01-10', 1, v_prod),
        (v_client, v_company, 'MREQ-B', '2026-01-10', 1, v_prod),
        (v_client, v_company, 'MREQ-MOVE', '2026-01-10', 1, v_prod);

    INSERT INTO rih_stock_transfer_requests (client_id, company_id, from_location_id, to_location_id, request_no, request_date) VALUES
        (v_client, v_company, v_loc_b, v_loc_a, 'STRQ-BA', '2026-01-10'),
        (v_client, v_company, v_loc_b, v_loc_c, 'STRQ-BC', '2026-01-10');
    INSERT INTO rid_stock_transfer_request_lines (client_id, company_id, request_no, request_date, serial_no, product_id) VALUES
        (v_client, v_company, 'STRQ-BA', '2026-01-10', 1, v_prod),
        (v_client, v_company, 'STRQ-BC', '2026-01-10', 1, v_prod);

    INSERT INTO rih_stock_transfers (client_id, company_id, from_location_id, to_location_id, transfer_no, transfer_date) VALUES
        (v_client, v_company, v_loc_b, v_loc_a, 'STXF-BA', '2026-01-10'),
        (v_client, v_company, v_loc_b, v_loc_c, 'STXF-BC', '2026-01-10');
    INSERT INTO rid_transaction_line_batches (client_id, company_id, source_doc_type, source_doc_no, source_doc_date, line_serial, batch_no) VALUES
        (v_client, v_company, 'STOCK_TRANSFER', 'STXF-BA', '2026-01-10', 1, 'BATCH-BA'),
        (v_client, v_company, 'STOCK_TRANSFER', 'STXF-BC', '2026-01-10', 1, 'BATCH-BC');

    -- Header location change must propagate to its line.
    UPDATE rih_material_requisition_headers SET location_id = v_loc_a
     WHERE client_id = v_client AND requisition_no = 'MREQ-MOVE';
END $$ LANGUAGE plpgsql;

GRANT authenticated_scoped TO current_user;

-- Expected failures under the owner role.
DO $$ BEGIN
    INSERT INTO ric_user_location_access (client_id, company_id, user_id, location_id) VALUES
        ('24100000-0000-0000-0000-000000000001', '24100000-0000-0000-0000-000000000002',
         '24100000-0000-0000-0000-000000000011', '24100000-0000-0000-0000-00000000000a');
    PERFORM set_config('t.ho_access_row', 'no error', true);
EXCEPTION WHEN others THEN PERFORM set_config('t.ho_access_row', SQLERRM, true);
END $$;
DO $$ BEGIN
    INSERT INTO rid_transaction_line_batches (client_id, company_id, source_doc_type, source_doc_no, source_doc_date, line_serial, batch_no)
    VALUES ('24100000-0000-0000-0000-000000000001', '24100000-0000-0000-0000-000000000002', 'NOT_A_DOC', 'X', '2026-01-10', 1, 'B');
    PERFORM set_config('t.unknown_doc', 'no error', true);
EXCEPTION WHEN others THEN PERFORM set_config('t.unknown_doc', SQLERRM, true);
END $$;
DO $$ DECLARE r json; BEGIN
    SELECT fn_login_finish(u, 'pw') INTO r FROM rim_users u WHERE u.id = '24100000-0000-0000-0000-000000000013';
    PERFORM set_config('t.login_none', 'no error', true);
EXCEPTION WHEN others THEN PERFORM set_config('t.login_none', SQLERRM, true);
END $$;
DO $$ DECLARE r json; v_payload text; BEGIN
    SELECT fn_login_finish(u, 'pw') INTO r FROM rim_users u WHERE u.id = '24100000-0000-0000-0000-000000000012';
    PERFORM set_config('t.login_shop_location', r->>'location_id', true);
    v_payload := translate(split_part(r->>'access_token', '.', 2), '-_', '+/');
    v_payload := v_payload || repeat('=', (4 - length(v_payload) % 4) % 4);
    PERFORM set_config('t.login_shop_role', convert_from(decode(v_payload, 'base64'), 'utf8')::json->>'role', true);
END $$;

-- ── As the shop user (location A only) ──────────────────────────────────────
SELECT set_config('request.jwt.claims', '{"role":"authenticated_scoped","user_id":"24100000-0000-0000-0000-000000000012","client_id":"24100000-0000-0000-0000-000000000001","company_id":"24100000-0000-0000-0000-000000000002"}', true);
SET ROLE authenticated_scoped;
SELECT set_config('t.shop_headers', (SELECT string_agg(requisition_no, ',' ORDER BY requisition_no) FROM rih_material_requisition_headers WHERE client_id = '24100000-0000-0000-0000-000000000001'), true);
SELECT set_config('t.shop_lines',   (SELECT string_agg(requisition_no, ',' ORDER BY requisition_no) FROM rid_material_requisition_lines WHERE client_id = '24100000-0000-0000-0000-000000000001'), true);
SELECT set_config('t.shop_requests', (SELECT string_agg(request_no, ',' ORDER BY request_no) FROM rih_stock_transfer_requests WHERE client_id = '24100000-0000-0000-0000-000000000001'), true);
SELECT set_config('t.shop_request_lines', (SELECT string_agg(request_no, ',' ORDER BY request_no) FROM rid_stock_transfer_request_lines WHERE client_id = '24100000-0000-0000-0000-000000000001'), true);
SELECT set_config('t.shop_batches', (SELECT string_agg(batch_no, ',' ORDER BY batch_no) FROM rid_transaction_line_batches WHERE client_id = '24100000-0000-0000-0000-000000000001'), true);
SELECT set_config('t.shop_locations', (SELECT string_agg(location_name, ',' ORDER BY location_name) FROM v_user_accessible_locations), true);
DO $$ DECLARE n int; BEGIN
    UPDATE rih_material_requisition_headers SET is_deleted = is_deleted
     WHERE client_id = '24100000-0000-0000-0000-000000000001' AND requisition_no = 'MREQ-B';
    GET DIAGNOSTICS n = ROW_COUNT;
    PERFORM set_config('t.shop_update_other', n::text, true);
END $$;
DO $$ DECLARE n int; BEGIN
    UPDATE rim_users SET full_name = 'hacked' WHERE id = '24100000-0000-0000-0000-000000000011';
    GET DIAGNOSTICS n = ROW_COUNT;
    PERFORM set_config('t.shop_update_other_user', n::text, true);
END $$;
DO $$ BEGIN
    INSERT INTO rih_material_requisition_headers (client_id, company_id, location_id, requisition_no, requisition_date)
    VALUES ('24100000-0000-0000-0000-000000000001', '24100000-0000-0000-0000-000000000002', '24100000-0000-0000-0000-00000000000b', 'MREQ-HACK', '2026-01-11');
    PERFORM set_config('t.shop_insert_other', 'no error', true);
EXCEPTION WHEN others THEN PERFORM set_config('t.shop_insert_other', SQLSTATE, true);
END $$;
DO $$ BEGIN
    INSERT INTO rih_material_requisition_headers (client_id, company_id, location_id, requisition_no, requisition_date)
    VALUES ('24100000-0000-0000-0000-000000000001', '24100000-0000-0000-0000-000000000002', '24100000-0000-0000-0000-00000000000a', 'MREQ-OWN', '2026-01-11');
    PERFORM set_config('t.shop_insert_own', 'ok', true);
EXCEPTION WHEN others THEN PERFORM set_config('t.shop_insert_own', SQLSTATE || ' ' || SQLERRM, true);
END $$;
DO $$ BEGIN
    INSERT INTO ric_user_location_access (client_id, company_id, user_id, location_id)
    VALUES ('24100000-0000-0000-0000-000000000001', '24100000-0000-0000-0000-000000000002', '24100000-0000-0000-0000-000000000012', '24100000-0000-0000-0000-00000000000b');
    PERFORM set_config('t.shop_grant_self', 'no error', true);
EXCEPTION WHEN others THEN PERFORM set_config('t.shop_grant_self', SQLSTATE, true);
END $$;
DO $$ BEGIN
    UPDATE rim_users SET all_locations = true WHERE id = '24100000-0000-0000-0000-000000000012';
    PERFORM set_config('t.shop_escalate', 'no error', true);
EXCEPTION WHEN others THEN PERFORM set_config('t.shop_escalate', SQLERRM, true);
END $$;
RESET ROLE;

-- ── As HO (all locations) ───────────────────────────────────────────────────
SELECT set_config('request.jwt.claims', '{"role":"authenticated","user_id":"24100000-0000-0000-0000-000000000011","client_id":"24100000-0000-0000-0000-000000000001","company_id":"24100000-0000-0000-0000-000000000002"}', true);
SET ROLE authenticated;
SELECT set_config('t.ho_headers', (SELECT count(*)::text FROM rih_material_requisition_headers WHERE client_id = '24100000-0000-0000-0000-000000000001'), true);
SELECT set_config('t.ho_locations', (SELECT count(*)::text FROM v_user_accessible_locations), true);
RESET ROLE;

-- ── As an unassigned user ───────────────────────────────────────────────────
SELECT set_config('request.jwt.claims', '{"role":"authenticated_scoped","user_id":"24100000-0000-0000-0000-000000000013","client_id":"24100000-0000-0000-0000-000000000001","company_id":"24100000-0000-0000-0000-000000000002"}', true);
SET ROLE authenticated_scoped;
SELECT set_config('t.none_headers', (SELECT count(*)::text FROM rih_material_requisition_headers WHERE client_id = '24100000-0000-0000-0000-000000000001'), true);
RESET ROLE;

SELECT plan(24);

SELECT ok((SELECT all_locations FROM rim_users WHERE id = '24100000-0000-0000-0000-000000000011'), 'ok 1 — first user of a client gets all_locations');
SELECT ok(NOT (SELECT all_locations FROM rim_users WHERE id = '24100000-0000-0000-0000-000000000012'), 'ok 2 — later users default to location-restricted');
SELECT is((SELECT location_id FROM rid_material_requisition_lines WHERE requisition_no = 'MREQ-B' AND client_id = '24100000-0000-0000-0000-000000000001'),
          '24100000-0000-0000-0000-00000000000b'::uuid, 'ok 3 — line location copied from header on insert');
SELECT is((SELECT location_id FROM rid_material_requisition_lines WHERE requisition_no = 'MREQ-MOVE' AND client_id = '24100000-0000-0000-0000-000000000001'),
          '24100000-0000-0000-0000-00000000000a'::uuid, 'ok 4 — header location change propagates to lines');
SELECT is((SELECT location_id::text || '>' || to_location_id::text FROM rid_stock_transfer_request_lines WHERE request_no = 'STRQ-BA' AND client_id = '24100000-0000-0000-0000-000000000001'),
          '24100000-0000-0000-0000-00000000000b>24100000-0000-0000-0000-00000000000a', 'ok 5 — transfer-request line carries from and to locations');
SELECT is((SELECT location_id::text || '>' || to_location_id::text FROM rid_transaction_line_batches WHERE batch_no = 'BATCH-BA' AND client_id = '24100000-0000-0000-0000-000000000001'),
          '24100000-0000-0000-0000-00000000000b>24100000-0000-0000-0000-00000000000a', 'ok 6 — generic batch row resolves location via ric_doc_location_sources');
SELECT is(current_setting('t.unknown_doc'), 'DOC_LOCATION_SOURCE_MISSING', 'ok 7 — unmapped document type is rejected, never silently unscoped');
SELECT is(current_setting('t.ho_access_row'), 'USER_HAS_ALL_LOCATIONS', 'ok 8 — access rows cannot be added to an all-locations user');
SELECT is(current_setting('t.login_none'), 'NO_LOCATION_ASSIGNED', 'ok 9 — login blocked for a user with no location');
SELECT is(current_setting('t.login_shop_location'), '24100000-0000-0000-0000-00000000000a', 'ok 10 — login replaces an unassigned default location with an assigned one');
SELECT is(current_setting('t.login_shop_role'), 'authenticated_scoped', 'ok 11 — shop user token carries the scoped role');
SELECT is(current_setting('t.shop_headers'), 'MREQ-A,MREQ-MOVE', 'ok 12 — shop user sees only own-location headers');
SELECT is(current_setting('t.shop_lines'), 'MREQ-A,MREQ-MOVE', 'ok 13 — shop user sees only own-location lines');
SELECT is(current_setting('t.shop_requests'), 'STRQ-BA', 'ok 14 — transfer requests visible when the shop is the destination');
SELECT is(current_setting('t.shop_request_lines'), 'STRQ-BA', 'ok 15 — transfer-request lines follow the same from-or-to rule');
SELECT is(current_setting('t.shop_batches'), 'BATCH-BA', 'ok 16 — incoming transfer batches visible to the receiving shop only');
SELECT is(current_setting('t.shop_locations'), 'Shop A', 'ok 17 — accessible-locations view returns only assigned locations');
SELECT is(current_setting('t.shop_update_other'), '0', 'ok 18 — update of another location''s document affects no rows');
SELECT is(current_setting('t.shop_insert_other'), '42501', 'ok 19 — insert at another location rejected by RLS');
SELECT is(current_setting('t.shop_insert_own'), 'ok', 'ok 20 — insert at own location still works');
SELECT is(current_setting('t.shop_grant_self'), '42501', 'ok 21 — shop user cannot grant themselves a location');
SELECT is(current_setting('t.shop_escalate'), 'NOT_PERMITTED', 'ok 22 — shop user cannot tick all_locations on themselves');
SELECT is(current_setting('t.shop_update_other_user'), '0', 'ok 23 — shop user cannot edit another user');
SELECT is(current_setting('t.ho_headers') || '/' || current_setting('t.ho_locations') || '/' || current_setting('t.none_headers'),
          '4/3/0', 'ok 24 — HO sees all (4 docs incl. the shop''s own insert, 3 locations); unassigned user sees nothing');

SELECT * FROM finish();
ROLLBACK;
