-- ============================================================
-- 244_cash_transfer_receipt_test.sql — Cash Transfer + Cash Receipt.
-- Shop (location A) sends 500 USD cash to Head Office (location B):
-- transfer posts Dr Cash in Transit / Cr shop cash at A; receipt posts
-- Dr HO cash / Cr Cash in Transit at B, using the transfer's rates.
-- ============================================================

BEGIN;

CREATE TEMP TABLE test_results (n SERIAL PRIMARY KEY, result TEXT);

SELECT plan(16);

DO $$
DECLARE
  v_client   uuid := '00000000-0000-0000-0244-000000000001';
  v_company  uuid := '00000000-0000-0000-0244-000000000002';
  v_loc_shop uuid := '00000000-0000-0000-0244-000000000003';
  v_loc_ho   uuid := '00000000-0000-0000-0244-000000000004';
  v_user     uuid := '00000000-0000-0000-0244-000000000005';
  v_fy       uuid := '00000000-0000-0000-0244-000000000006';
  v_shop_usd uuid := '00000000-0000-0000-0244-000000000011';  -- shop USD cash
  v_ho_usd   uuid := '00000000-0000-0000-0244-000000000012';  -- HO USD cash
  v_shop_zmw uuid := '00000000-0000-0000-0244-000000000013';  -- shop ZMW cash
  v_transit  uuid := '00000000-0000-0000-0244-000000000014';  -- Cash in Transit
  v_expense  uuid := '00000000-0000-0000-0244-000000000015';  -- not a cash account
  v_usd uuid; v_zmw uuid;
BEGIN
  INSERT INTO ric_clients (id, client_name, is_active, is_deleted, created_at)
  VALUES (v_client, 'TEST244', true, false, now()) ON CONFLICT (id) DO NOTHING;
  INSERT INTO ric_companies (id, client_id, company_name, base_currency, local_currency, is_active, is_deleted, created_at)
  VALUES (v_company, v_client, 'TEST244 CO', 'USD', 'ZMW', true, false, now()) ON CONFLICT (id) DO NOTHING;
  INSERT INTO ric_locations (id, client_id, company_id, location_name, location_short, is_active, is_deleted, created_at) VALUES
    (v_loc_shop, v_client, v_company, 'T244 Shop', 'T244S', true, false, now()),
    (v_loc_ho,   v_client, v_company, 'T244 HO',   'T244H', true, false, now())
  ON CONFLICT (id) DO NOTHING;
  INSERT INTO rim_users (id, client_id, company_id, username, full_name, password_hash, is_active, is_deleted, created_at)
  VALUES (v_user, v_client, v_company, 'test244', 'Test244 User', 'x', true, false, now()) ON CONFLICT (id) DO NOTHING;
  INSERT INTO rim_financial_years (id, client_id, company_id, fy_name, fy_start_date, fy_end_date, is_active, is_closed)
  VALUES (v_fy, v_client, v_company, 'FY T244', '2015-01-01', '2035-12-31', true, false) ON CONFLICT (id) DO NOTHING;

  SELECT id INTO v_usd FROM rim_currencies WHERE client_id = v_client AND company_id = v_company AND currency_id = 'USD';
  SELECT id INTO v_zmw FROM rim_currencies WHERE client_id = v_client AND company_id = v_company AND currency_id = 'ZMW';
  IF v_zmw IS NULL THEN
    INSERT INTO rim_currencies (client_id, company_id, currency_id, currency_name) VALUES (v_client, v_company, 'ZMW', 'Zambian Kwacha')
    RETURNING id INTO v_zmw;
  END IF;

  INSERT INTO rim_accounts (id, client_id, company_id, account_code, account_name, account_nature, accounting_std, posting_allowed, account_currency_id, is_active, is_deleted, created_at) VALUES
    (v_shop_usd, v_client, v_company, '5711', 'T244 Shop Cash USD',  'Cash',    'OHADA', true, v_usd, true, false, now()),
    (v_ho_usd,   v_client, v_company, '5712', 'T244 HO Cash USD',    'Cash',    'OHADA', true, v_usd, true, false, now()),
    (v_shop_zmw, v_client, v_company, '5713', 'T244 Shop Cash ZMW',  'Cash',    'OHADA', true, v_zmw, true, false, now()),
    (v_transit,  v_client, v_company, '5850', 'T244 Cash in Transit','General', 'OHADA', true, NULL,  true, false, now()),
    (v_expense,  v_client, v_company, '6100', 'T244 Rent Expense',   'General', 'OHADA', true, v_usd, true, false, now())
  ON CONFLICT (id) DO NOTHING;

  PERFORM set_config('t.client', v_client::text, false);
  PERFORM set_config('t.company', v_company::text, false);
  PERFORM set_config('t.shop', v_loc_shop::text, false);
  PERFORM set_config('t.ho', v_loc_ho::text, false);
  PERFORM set_config('t.user', v_user::text, false);
  PERFORM set_config('t.usd', v_usd::text, false);
  PERFORM set_config('t.shop_usd', v_shop_usd::text, false);
  PERFORM set_config('t.ho_usd', v_ho_usd::text, false);
  PERFORM set_config('t.shop_zmw', v_shop_zmw::text, false);
  PERFORM set_config('t.transit', v_transit::text, false);
  PERFORM set_config('t.expense', v_expense::text, false);
END $$ LANGUAGE plpgsql;

CREATE TEMP TABLE t_hdr AS SELECT jsonb_build_object(
  'client_id', current_setting('t.client'), 'company_id', current_setting('t.company'),
  'from_location_id', current_setting('t.shop'), 'to_location_id', current_setting('t.ho'),
  'transfer_date', '2026-06-10', 'from_account_id', current_setting('t.shop_usd'),
  'currency_id', current_setting('t.usd'), 'amount', 500, 'rate_to_base', 1, 'rate_to_local', 25,
  'remarks', 'Day close') AS h;

INSERT INTO test_results (result) SELECT ok(
  (SELECT count(*) FROM rim_voucher_types WHERE voucher_type_code IN ('CSHT','CSTP','CSHR','CSRP')) = 4
  AND EXISTS (SELECT 1 FROM rim_account_link_types WHERE link_key = 'CASH_IN_TRANSIT_ACCOUNT'),
  'ok 1 — 4 voucher types and the Cash in Transit link type exist');

INSERT INTO test_results (result) SELECT throws_ok(
  format($$ SELECT fn_save_cash_transfer(%L::jsonb || '{"to_location_id": "%s"}'::jsonb, %L) $$,
         (SELECT h FROM t_hdr), current_setting('t.shop'), current_setting('t.user')),
  'P0001', 'FROM_TO_LOCATION_SAME', 'ok 2 — sending and receiving location must differ');

INSERT INTO test_results (result) SELECT throws_ok(
  format($$ SELECT fn_save_cash_transfer(%L::jsonb || '{"from_account_id": "%s"}'::jsonb, %L) $$,
         (SELECT h FROM t_hdr), current_setting('t.shop_zmw'), current_setting('t.user')),
  'P0001', 'CURRENCY_MISMATCH', 'ok 3 — a ZMW account cannot send a USD transfer');

INSERT INTO test_results (result) SELECT throws_ok(
  format($$ SELECT fn_save_cash_transfer(%L::jsonb || '{"from_account_id": "%s"}'::jsonb, %L) $$,
         (SELECT h FROM t_hdr), current_setting('t.expense'), current_setting('t.user')),
  'P0001', 'NOT_A_CASH_BANK_ACCOUNT', 'ok 4 — only a cash or bank account can send');

DO $$ BEGIN
  PERFORM set_config('t.transfer_no', fn_save_cash_transfer((SELECT h FROM t_hdr), current_setting('t.user')::uuid), false);
END $$;

INSERT INTO test_results (result) SELECT ok(
  (SELECT status = 'DRAFT' AND amount = 500 FROM rih_cash_transfers WHERE transfer_no = current_setting('t.transfer_no')
     AND client_id = current_setting('t.client')::uuid)
  AND current_setting('t.transfer_no') LIKE 'CSHT/%',
  'ok 5 — transfer saved as DRAFT with a CSHT number');

INSERT INTO test_results (result) SELECT throws_ok(
  format($$ SELECT fn_approve_cash_transfer(%L, %L, %L, '2026-06-10', %L) $$,
         current_setting('t.client'), current_setting('t.company'), current_setting('t.transfer_no'), current_setting('t.user')),
  'P0001', 'ACCOUNT_LINK_NOT_CONFIGURED', 'ok 6 — approval refused until Cash in Transit is configured');

DO $$
DECLARE v_lt uuid;
BEGIN
  SELECT id INTO v_lt FROM rim_account_link_types WHERE link_key = 'CASH_IN_TRANSIT_ACCOUNT';
  INSERT INTO rim_account_link_setup (client_id, company_id, link_type_id, link_type)
  VALUES (current_setting('t.client')::uuid, current_setting('t.company')::uuid, v_lt, 'COMPANY');
  INSERT INTO rim_account_link_defaults (client_id, company_id, link_type_id, link_key_id, account_id)
  VALUES (current_setting('t.client')::uuid, current_setting('t.company')::uuid, v_lt, NULL, current_setting('t.transit')::uuid);
  PERFORM fn_approve_cash_transfer(current_setting('t.client')::uuid, current_setting('t.company')::uuid,
                                   current_setting('t.transfer_no'), '2026-06-10', current_setting('t.user')::uuid);
END $$;

INSERT INTO test_results (result) SELECT ok(
  (SELECT status FROM rih_cash_transfers WHERE transfer_no = current_setting('t.transfer_no') AND client_id = current_setting('t.client')::uuid) = 'APPROVED',
  'ok 7 — transfer approved');

INSERT INTO test_results (result) SELECT ok(
  (SELECT string_agg(l.trans_nature || ':' || a.account_code || ':' || l.trans_amount::numeric(18,2) || '@' || (h.location_id = current_setting('t.shop')::uuid),
                     ' ' ORDER BY l.trans_nature DESC)
     FROM rih_cash_transfers t
     JOIN rih_finance_headers h ON h.client_id = t.client_id AND h.trans_no = t.posted_voucher_no AND h.trans_date = t.posted_voucher_date
     JOIN rid_finance_lines l ON l.client_id = h.client_id AND l.trans_no = h.trans_no AND l.trans_date = h.trans_date AND l.location_id = h.location_id
     JOIN rim_accounts a ON a.id = l.account_id
    WHERE t.transfer_no = current_setting('t.transfer_no') AND t.client_id = current_setting('t.client')::uuid
      AND h.voucher_type_code = 'CSTP')
  = 'DR:5850:500.00@true CR:5711:500.00@true',
  'ok 8 — transfer posts CSTP at the shop: Dr Cash in Transit 500 / Cr shop cash 500');

INSERT INTO test_results (result) SELECT throws_ok(
  format($$ SELECT fn_save_cash_transfer(%L::jsonb || '{"transfer_no": "%s"}'::jsonb, %L) $$,
         (SELECT h FROM t_hdr), current_setting('t.transfer_no'), current_setting('t.user')),
  'P0001', format('Cash Transfer %s is APPROVED and cannot be edited.', current_setting('t.transfer_no')),
  'ok 9 — an approved transfer cannot be edited');

-- Receipt at HO: the client tries to send a different amount; it must be ignored.
DO $$ BEGIN
  PERFORM set_config('t.receipt_no', fn_save_cash_transfer_receipt(jsonb_build_object(
    'client_id', current_setting('t.client'), 'company_id', current_setting('t.company'),
    'receipt_date', '2026-06-11', 'source_transfer_no', current_setting('t.transfer_no'),
    'source_transfer_date', '2026-06-10', 'to_account_id', current_setting('t.ho_usd'), 'amount', 999),
    current_setting('t.user')::uuid), false);
END $$;

INSERT INTO test_results (result) SELECT ok(
  (SELECT amount = 500 AND to_location_id = current_setting('t.ho')::uuid AND from_location_id = current_setting('t.shop')::uuid
     FROM rih_cash_transfer_receipts WHERE receipt_no = current_setting('t.receipt_no') AND client_id = current_setting('t.client')::uuid),
  'ok 10 — receipt takes amount and locations from the transfer (client amount 999 ignored)');

INSERT INTO test_results (result) SELECT throws_ok(
  format($$ SELECT fn_save_cash_transfer_receipt(jsonb_build_object('client_id', %L, 'company_id', %L, 'receipt_date', '2026-06-11',
            'source_transfer_no', %L, 'source_transfer_date', '2026-06-10', 'to_account_id', %L), %L) $$,
         current_setting('t.client'), current_setting('t.company'), current_setting('t.transfer_no'),
         current_setting('t.ho_usd'), current_setting('t.user')),
  'P0001', 'TRANSFER_ALREADY_RECEIVED', 'ok 11 — only one receipt per transfer');

INSERT INTO test_results (result) SELECT throws_ok(
  format($$ SELECT fn_save_cash_transfer_receipt(jsonb_build_object('client_id', %L, 'company_id', %L, 'receipt_no', %L, 'receipt_date', '2026-06-11',
            'source_transfer_no', %L, 'source_transfer_date', '2026-06-10', 'to_account_id', %L), %L) $$,
         current_setting('t.client'), current_setting('t.company'), current_setting('t.receipt_no'), current_setting('t.transfer_no'),
         current_setting('t.shop_zmw'), current_setting('t.user')),
  'P0001', 'CURRENCY_MISMATCH', 'ok 12 — USD cannot be received into a ZMW account');

DO $$ BEGIN
  PERFORM fn_approve_cash_transfer_receipt(current_setting('t.client')::uuid, current_setting('t.company')::uuid,
                                  current_setting('t.receipt_no'), '2026-06-11', current_setting('t.user')::uuid);
END $$;

INSERT INTO test_results (result) SELECT ok(
  (SELECT r.status = 'APPROVED' AND t.status = 'RECEIVED' AND t.receipt_no = r.receipt_no
     FROM rih_cash_transfer_receipts r JOIN rih_cash_transfers t
       ON t.client_id = r.client_id AND t.transfer_no = r.source_transfer_no AND t.transfer_date = r.source_transfer_date
    WHERE r.receipt_no = current_setting('t.receipt_no') AND r.client_id = current_setting('t.client')::uuid),
  'ok 13 — receipt approved; transfer marked RECEIVED with the receipt number');

INSERT INTO test_results (result) SELECT ok(
  (SELECT string_agg(l.trans_nature || ':' || a.account_code || ':' || l.trans_amount::numeric(18,2) || '@' || (h.location_id = current_setting('t.ho')::uuid),
                     ' ' ORDER BY l.trans_nature DESC)
     FROM rih_cash_transfer_receipts r
     JOIN rih_finance_headers h ON h.client_id = r.client_id AND h.trans_no = r.posted_voucher_no AND h.trans_date = r.posted_voucher_date
     JOIN rid_finance_lines l ON l.client_id = h.client_id AND l.trans_no = h.trans_no AND l.trans_date = h.trans_date AND l.location_id = h.location_id
     JOIN rim_accounts a ON a.id = l.account_id
    WHERE r.receipt_no = current_setting('t.receipt_no') AND r.client_id = current_setting('t.client')::uuid
      AND h.voucher_type_code = 'CSRP')
  = 'DR:5712:500.00@true CR:5850:500.00@true',
  'ok 14 — receipt posts CSRP at HO: Dr HO cash 500 / Cr Cash in Transit 500');

INSERT INTO test_results (result) SELECT ok(
  (SELECT sum(CASE WHEN trans_nature = 'DR' THEN base_amount ELSE -base_amount END) = 0
      AND sum(CASE WHEN trans_nature = 'DR' THEN local_amount ELSE -local_amount END) = 0
     FROM rid_finance_lines
    WHERE client_id = current_setting('t.client')::uuid AND account_id = current_setting('t.transit')::uuid),
  'ok 15 — Cash in Transit nets to exactly zero in base and local currency');

INSERT INTO test_results (result) SELECT throws_ok(
  format($$ SELECT fn_approve_cash_transfer(%L, %L, %L, '2026-06-10', %L) $$,
         current_setting('t.client'), current_setting('t.company'), current_setting('t.transfer_no'), current_setting('t.user')),
  'P0001', format('Cash Transfer %s is RECEIVED and cannot be approved again', current_setting('t.transfer_no')),
  'ok 16 — a received transfer cannot be approved again');

SELECT n, result FROM test_results ORDER BY n;

ROLLBACK;
