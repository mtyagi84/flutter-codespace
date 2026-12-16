-- ============================================================
-- 242_inter_entity_transfer_posting_test.sql — company setting that makes
-- inter-entity (cross-group) stock transfers move stock only, with no
-- Sales/COGS. Fixture copied verbatim from 071_074_stock_transfer_test.sql
-- (Company B = INTER_ENTITY, Group 1 Loc1/Loc3, Group 2 Loc2, 20 units @ 10
-- at Loc1); only the scenarios below are new.
-- ============================================================

BEGIN;

CREATE TEMP TABLE test_results (n SERIAL PRIMARY KEY, result TEXT);

-- ══════════════════════════════════════════════════════════════════════════
-- Fixture
-- ══════════════════════════════════════════════════════════════════════════
DO $$
DECLARE
  -- Company A — SIMPLE
  v_client_a  uuid := '00000000-0000-0000-0074-0000000000a1';
  v_company_a uuid := '00000000-0000-0000-0074-0000000000a2';
  v_loc_a1    uuid := '00000000-0000-0000-0074-0000000000a3';  -- from
  v_loc_a2    uuid := '00000000-0000-0000-0074-0000000000a4';  -- to
  v_user_a    uuid := '00000000-0000-0000-0074-0000000000a5';
  v_usd_a     uuid;
  v_stock_acc_a  uuid := '00000000-0000-0000-0074-0000000000a6';
  v_transit_acc_a uuid := '00000000-0000-0000-0074-0000000000a7';
  v_loss_acc_a    uuid := '00000000-0000-0000-0074-0000000000a8';
  v_freight_acc_a uuid := '00000000-0000-0000-0074-0000000000a9';
  v_product_a     uuid := '00000000-0000-0000-0074-0000000000aa';
  v_fy_a          uuid := '00000000-0000-0000-0074-0000000000ab';
  v_charge_a      uuid := '00000000-0000-0000-0074-0000000000ac';

  -- Company B — INTER_ENTITY
  v_client_b  uuid := '00000000-0000-0000-0074-0000000000b1';
  v_company_b uuid := '00000000-0000-0000-0074-0000000000b2';
  v_loc_b1    uuid := '00000000-0000-0000-0074-0000000000b3';  -- Group 1 (from, cross-group transfer)
  v_loc_b2    uuid := '00000000-0000-0000-0074-0000000000b4';  -- Group 2 (to, cross-group transfer)
  v_loc_b3    uuid := '00000000-0000-0000-0074-0000000000b5';  -- Group 1 (same-group transfer partner for b1)
  v_user_b    uuid := '00000000-0000-0000-0074-0000000000b6';
  v_usd_b     uuid;
  v_group1_b uuid := '00000000-0000-0000-0074-0000000000b7';
  v_group2_b uuid := '00000000-0000-0000-0074-0000000000b8';
  v_stock_acc_b   uuid := '00000000-0000-0000-0074-0000000000b9';
  v_transit_acc_b uuid := '00000000-0000-0000-0074-0000000000ba';
  v_loss_acc_b    uuid := '00000000-0000-0000-0074-0000000000bb';
  v_g1_customer_acc uuid := '00000000-0000-0000-0074-0000000000bc';
  v_g1_supplier_acc uuid := '00000000-0000-0000-0074-0000000000bd';
  v_g1_ie_sales_acc uuid := '00000000-0000-0000-0074-0000000000be';
  v_g1_ie_cogs_acc  uuid := '00000000-0000-0000-0074-0000000000bf';
  v_g2_customer_acc uuid := '00000000-0000-0000-0074-0000000000c0';
  v_g2_supplier_acc uuid := '00000000-0000-0000-0074-0000000000c1';
  v_g2_ie_sales_acc uuid := '00000000-0000-0000-0074-0000000000c2';
  v_g2_ie_cogs_acc  uuid := '00000000-0000-0000-0074-0000000000c3';
  v_product_b       uuid := '00000000-0000-0000-0074-0000000000c4';
  v_fy_b            uuid := '00000000-0000-0000-0074-0000000000c5';

  v_stock_link_type   uuid;
  v_transit_link_type uuid;
  v_loss_link_type    uuid;
BEGIN
  -- ── Company A: SIMPLE ─────────────────────────────────────────────────
  INSERT INTO ric_clients (id, client_name, is_active, is_deleted, created_at)
  VALUES (v_client_a, 'TEST074A', true, false, now()) ON CONFLICT (id) DO NOTHING;

  INSERT INTO ric_companies (id, client_id, company_name, base_currency, local_currency, inter_location_model, is_active, is_deleted, created_at)
  VALUES (v_company_a, v_client_a, 'TEST074A CO', 'USD', 'USD', 'SIMPLE', true, false, now())
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO ric_locations (id, client_id, company_id, location_name, location_short, is_active, is_deleted,
                              is_negative_stock_allowed, is_issue_allowed, created_at)
  VALUES
    (v_loc_a1, v_client_a, v_company_a, 'TEST074A Loc1', 'A74A1', true, false, false, true, now()),
    (v_loc_a2, v_client_a, v_company_a, 'TEST074A Loc2', 'A74A2', true, false, false, true, now())
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO rim_users (id, client_id, company_id, username, full_name, password_hash, is_active, is_deleted, created_at)
  VALUES (v_user_a, v_client_a, v_company_a, 'test074a', 'Test User A', 'x', true, false, now())
  ON CONFLICT (id) DO NOTHING;

  SELECT id INTO v_usd_a FROM rim_currencies WHERE client_id = v_client_a AND company_id = v_company_a AND currency_id = 'USD';

  INSERT INTO rim_accounts (id, client_id, company_id, account_code, account_name, account_nature, accounting_std, posting_allowed, is_active, is_deleted, created_at)
  VALUES
    (v_stock_acc_a,   v_client_a, v_company_a, '13A1', 'Stock Account A',        'General', 'OHADA', true, true, false, now()),
    (v_transit_acc_a, v_client_a, v_company_a, '13A2', 'Stock In Transit A',     'General', 'OHADA', true, true, false, now()),
    (v_loss_acc_a,    v_client_a, v_company_a, '61A1', 'Stock Transfer Loss A',  'General', 'OHADA', true, true, false, now()),
    (v_freight_acc_a, v_client_a, v_company_a, '61A2', 'Freight Charges A',      'General', 'OHADA', true, true, false, now())
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO rim_products (id, client_id, company_id, product_code, product_name, cost_currency_id, tracking_type, created_by)
  VALUES (v_product_a, v_client_a, v_company_a, 'STX-A01', 'Transfer Test Item A', v_usd_a, 'NONE', v_user_a)
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO rim_financial_years (id, client_id, company_id, fy_name, fy_start_date, fy_end_date, is_active, is_closed)
  VALUES (v_fy_a, v_client_a, v_company_a, 'FY TEST074A', '2020-01-01', '2030-12-31', true, false)
  ON CONFLICT (id) DO NOTHING;

  SELECT id INTO v_stock_link_type   FROM rim_account_link_types WHERE link_key = 'STOCK_ACCOUNT';
  SELECT id INTO v_transit_link_type FROM rim_account_link_types WHERE link_key = 'STOCK_IN_TRANSIT_ACCOUNT';
  SELECT id INTO v_loss_link_type    FROM rim_account_link_types WHERE link_key = 'STOCK_TRANSFER_LOSS_ACCOUNT';

  INSERT INTO rim_account_link_setup (client_id, company_id, link_type_id, link_type)
  VALUES
    (v_client_a, v_company_a, v_stock_link_type, 'COMPANY'),
    (v_client_a, v_company_a, v_transit_link_type, 'COMPANY'),
    (v_client_a, v_company_a, v_loss_link_type, 'COMPANY')
  ON CONFLICT (client_id, company_id, link_type_id) DO NOTHING;

  INSERT INTO rim_account_link_defaults (client_id, company_id, link_type_id, link_key_id, account_id)
  VALUES
    (v_client_a, v_company_a, v_stock_link_type, NULL, v_stock_acc_a),
    (v_client_a, v_company_a, v_transit_link_type, NULL, v_transit_acc_a),
    (v_client_a, v_company_a, v_loss_link_type, NULL, v_loss_acc_a)
  ON CONFLICT DO NOTHING;

  INSERT INTO rim_additional_charges (id, client_id, company_id, charge_code, charge_name, applicable_on, default_gl_account_id, is_active, created_by)
  VALUES (v_charge_a, v_client_a, v_company_a, 'FRT-A', 'Freight A', 'TRANSFER', v_freight_acc_a, true, v_user_a)
  ON CONFLICT (id) DO NOTHING;

  -- Seed 20 units of product A @ cost 10 (=200) directly into rim_product_location
  -- via a plain stock-in movement, so we have a known moving-average cost to
  -- transfer from without depending on the Purchase/GRN module in this test.
  PERFORM fn_post_stock_movement(
    v_client_a, v_company_a, v_loc_a1, v_product_a,
    '2026-06-01'::date, 'OPENING_STOCK', 20,
    10, 10, NULL, NULL, NULL,
    'OPENING_BALANCE', 'OB-A-001', '2026-06-01'::date, v_user_a
  );

  PERFORM set_config('pgtap.v_usd_074a', v_usd_a::text, false);

  -- ── Company B: INTER_ENTITY ───────────────────────────────────────────
  INSERT INTO ric_clients (id, client_name, is_active, is_deleted, created_at)
  VALUES (v_client_b, 'TEST074B', true, false, now()) ON CONFLICT (id) DO NOTHING;

  INSERT INTO ric_companies (id, client_id, company_name, base_currency, local_currency, inter_location_model, is_active, is_deleted, created_at)
  VALUES (v_company_b, v_client_b, 'TEST074B CO', 'USD', 'USD', 'INTER_ENTITY', true, false, now())
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO rim_users (id, client_id, company_id, username, full_name, password_hash, is_active, is_deleted, created_at)
  VALUES (v_user_b, v_client_b, v_company_b, 'test074b', 'Test User B', 'x', true, false, now())
  ON CONFLICT (id) DO NOTHING;

  SELECT id INTO v_usd_b FROM rim_currencies WHERE client_id = v_client_b AND company_id = v_company_b AND currency_id = 'USD';

  INSERT INTO rim_accounts (id, client_id, company_id, account_code, account_name, account_nature, accounting_std, posting_allowed, is_active, is_deleted, created_at)
  VALUES
    (v_stock_acc_b,     v_client_b, v_company_b, '13B1', 'Stock Account B',            'General',  'OHADA', true, true, false, now()),
    (v_transit_acc_b,   v_client_b, v_company_b, '13B2', 'Stock In Transit B',         'General',  'OHADA', true, true, false, now()),
    (v_loss_acc_b,      v_client_b, v_company_b, '61B1', 'Stock Transfer Loss B',      'General',  'OHADA', true, true, false, now()),
    (v_g1_customer_acc, v_client_b, v_company_b, '41B1', 'Group1 As Customer',         'Customer', 'OHADA', true, true, false, now()),
    (v_g1_supplier_acc, v_client_b, v_company_b, '40B1', 'Group1 As Supplier',         'Supplier', 'OHADA', true, true, false, now()),
    (v_g1_ie_sales_acc, v_client_b, v_company_b, '70B1', 'Group1 Inter-Entity Sales',  'General',  'OHADA', true, true, false, now()),
    (v_g1_ie_cogs_acc,  v_client_b, v_company_b, '60B1', 'Group1 Inter-Entity COGS',   'General',  'OHADA', true, true, false, now()),
    (v_g2_customer_acc, v_client_b, v_company_b, '41B2', 'Group2 As Customer',         'Customer', 'OHADA', true, true, false, now()),
    (v_g2_supplier_acc, v_client_b, v_company_b, '40B2', 'Group2 As Supplier',         'Supplier', 'OHADA', true, true, false, now()),
    (v_g2_ie_sales_acc, v_client_b, v_company_b, '70B2', 'Group2 Inter-Entity Sales',  'General',  'OHADA', true, true, false, now()),
    (v_g2_ie_cogs_acc,  v_client_b, v_company_b, '60B2', 'Group2 Inter-Entity COGS',   'General',  'OHADA', true, true, false, now())
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO ric_location_groups (id, client_id, company_id, group_code, group_name,
    customer_account_id, supplier_account_id, inter_entity_sales_account_id, inter_entity_cogs_account_id, is_active, created_by)
  VALUES
    (v_group1_b, v_client_b, v_company_b, 'GRP1', 'Group 1', v_g1_customer_acc, v_g1_supplier_acc, v_g1_ie_sales_acc, v_g1_ie_cogs_acc, true, v_user_b),
    (v_group2_b, v_client_b, v_company_b, 'GRP2', 'Group 2', v_g2_customer_acc, v_g2_supplier_acc, v_g2_ie_sales_acc, v_g2_ie_cogs_acc, true, v_user_b)
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO ric_locations (id, client_id, company_id, location_name, location_short, group_id, is_active, is_deleted,
                              is_negative_stock_allowed, is_issue_allowed, created_at)
  VALUES
    (v_loc_b1, v_client_b, v_company_b, 'TEST074B Loc1 (Grp1)', 'B74B1', v_group1_b, true, false, false, true, now()),
    (v_loc_b2, v_client_b, v_company_b, 'TEST074B Loc2 (Grp2)', 'B74B2', v_group2_b, true, false, false, true, now()),
    (v_loc_b3, v_client_b, v_company_b, 'TEST074B Loc3 (Grp1)', 'B74B3', v_group1_b, true, false, false, true, now())
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO rim_products (id, client_id, company_id, product_code, product_name, cost_currency_id, tracking_type, created_by)
  VALUES (v_product_b, v_client_b, v_company_b, 'STX-B01', 'Transfer Test Item B', v_usd_b, 'NONE', v_user_b)
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO rim_financial_years (id, client_id, company_id, fy_name, fy_start_date, fy_end_date, is_active, is_closed)
  VALUES (v_fy_b, v_client_b, v_company_b, 'FY TEST074B', '2020-01-01', '2030-12-31', true, false)
  ON CONFLICT (id) DO NOTHING;

  INSERT INTO rim_account_link_setup (client_id, company_id, link_type_id, link_type)
  VALUES
    (v_client_b, v_company_b, v_stock_link_type, 'COMPANY'),
    (v_client_b, v_company_b, v_transit_link_type, 'COMPANY'),
    (v_client_b, v_company_b, v_loss_link_type, 'COMPANY')
  ON CONFLICT (client_id, company_id, link_type_id) DO NOTHING;

  INSERT INTO rim_account_link_defaults (client_id, company_id, link_type_id, link_key_id, account_id)
  VALUES
    (v_client_b, v_company_b, v_stock_link_type, NULL, v_stock_acc_b),
    (v_client_b, v_company_b, v_transit_link_type, NULL, v_transit_acc_b),
    (v_client_b, v_company_b, v_loss_link_type, NULL, v_loss_acc_b)
  ON CONFLICT DO NOTHING;

  -- Seed 20 units of product B @ cost 10 (=200) at Loc1 (Group 1) and
  -- Loc3 (also Group 1) via opening stock, same pattern as Company A.
  PERFORM fn_post_stock_movement(
    v_client_b, v_company_b, v_loc_b1, v_product_b,
    '2026-06-01'::date, 'OPENING_STOCK', 20,
    10, 10, NULL, NULL, NULL,
    'OPENING_BALANCE', 'OB-B-001', '2026-06-01'::date, v_user_b
  );
  PERFORM fn_post_stock_movement(
    v_client_b, v_company_b, v_loc_b3, v_product_b,
    '2026-06-01'::date, 'OPENING_STOCK', 20,
    10, 10, NULL, NULL, NULL,
    'OPENING_BALANCE', 'OB-B-002', '2026-06-01'::date, v_user_b
  );

  PERFORM set_config('pgtap.v_client_a', v_client_a::text, false);
  PERFORM set_config('pgtap.v_company_a', v_company_a::text, false);
  PERFORM set_config('pgtap.v_loc_a1', v_loc_a1::text, false);
  PERFORM set_config('pgtap.v_loc_a2', v_loc_a2::text, false);
  PERFORM set_config('pgtap.v_user_a', v_user_a::text, false);
  PERFORM set_config('pgtap.v_product_a', v_product_a::text, false);
  PERFORM set_config('pgtap.v_charge_a', v_charge_a::text, false);
  PERFORM set_config('pgtap.v_freight_acc_a', v_freight_acc_a::text, false);
  PERFORM set_config('pgtap.v_transit_acc_a', v_transit_acc_a::text, false);
  PERFORM set_config('pgtap.v_loss_acc_a', v_loss_acc_a::text, false);

  PERFORM set_config('pgtap.v_client_b', v_client_b::text, false);
  PERFORM set_config('pgtap.v_company_b', v_company_b::text, false);
  PERFORM set_config('pgtap.v_loc_b1', v_loc_b1::text, false);
  PERFORM set_config('pgtap.v_loc_b2', v_loc_b2::text, false);
  PERFORM set_config('pgtap.v_loc_b3', v_loc_b3::text, false);
  PERFORM set_config('pgtap.v_user_b', v_user_b::text, false);
  PERFORM set_config('pgtap.v_product_b', v_product_b::text, false);
  PERFORM set_config('pgtap.v_g1_customer_acc', v_g1_customer_acc::text, false);
  PERFORM set_config('pgtap.v_g1_supplier_acc', v_g1_supplier_acc::text, false);
  PERFORM set_config('pgtap.v_g1_ie_sales_acc', v_g1_ie_sales_acc::text, false);
  PERFORM set_config('pgtap.v_g1_ie_cogs_acc', v_g1_ie_cogs_acc::text, false);
  PERFORM set_config('pgtap.v_g2_customer_acc', v_g2_customer_acc::text, false);
END;
$$ LANGUAGE plpgsql;

SELECT plan(8);

-- ══════════════════════════════════════════════════════════════════════════
-- SCENARIO C (INTER_ENTITY company, STOCK_ONLY, CROSS GROUP): Loc1 (Group1)
-- -> Loc2 (Group2), 10 units @ cost 10. Groups differ, but the company has
-- chosen "stock movement only": no Sales/COGS, plain stock-in-transit.
-- ══════════════════════════════════════════════════════════════════════════
UPDATE ric_companies SET inter_entity_transfer_posting = 'STOCK_ONLY'
 WHERE id = current_setting('pgtap.v_company_b')::uuid;

DO $$
DECLARE v_transfer_no text;
BEGIN
  v_transfer_no := fn_save_stock_transfer(
    jsonb_build_object(
      'client_id', current_setting('pgtap.v_client_b'), 'company_id', current_setting('pgtap.v_company_b'),
      'from_location_id', current_setting('pgtap.v_loc_b1'), 'to_location_id', current_setting('pgtap.v_loc_b2'),
      'transfer_no', NULL, 'transfer_date', '2026-06-10', 'against_request', false, 'remarks', 'Test C stock-only cross-group'
    ),
    jsonb_build_array(jsonb_build_object('serial_no', 1, 'product_id', current_setting('pgtap.v_product_b'),
      'uom_conversion_factor', 1, 'qty_pack', 10, 'qty_loose', 0, 'base_qty', 10, 'sales_price', 15, 'charge_amount', 0)),
    '[]'::jsonb, '[]'::jsonb, '[]'::jsonb,
    current_setting('pgtap.v_user_b')::uuid
  );
  PERFORM set_config('pgtap.v_transfer_c', v_transfer_no, false);
  PERFORM fn_approve_stock_transfer(
    current_setting('pgtap.v_client_b')::uuid, current_setting('pgtap.v_company_b')::uuid,
    v_transfer_no, '2026-06-10'::date, current_setting('pgtap.v_user_b')::uuid
  );
END;
$$ LANGUAGE plpgsql;

INSERT INTO test_results (result) SELECT ok(
  (SELECT posting_mode FROM rih_stock_transfers WHERE transfer_no = current_setting('pgtap.v_transfer_c')) = 'SAME_BOOK',
  'ok 1 — STOCK_ONLY: cross-group transfer resolves SAME_BOOK even though the groups differ'
);

INSERT INTO test_results (result) SELECT ok(
  NOT EXISTS (SELECT 1 FROM rih_finance_headers h
              WHERE h.source_doc_type = 'STOCK_TRANSFER' AND h.source_doc_no = current_setting('pgtap.v_transfer_c')
                AND h.voucher_type_code IN ('STXS', 'STXC')),
  'ok 2 — STOCK_ONLY: no inter-entity Sales (STXS) or COGS (STXC) voucher is posted'
);

INSERT INTO test_results (result) SELECT ok(
  (SELECT trans_amount FROM rid_finance_lines l
   JOIN rih_finance_headers h ON h.trans_no = l.trans_no AND h.trans_date = l.trans_date
   WHERE h.source_doc_type = 'STOCK_TRANSFER' AND h.source_doc_no = current_setting('pgtap.v_transfer_c')
     AND h.voucher_type_code = 'STXJ' AND l.account_id = '00000000-0000-0000-0074-0000000000ba'::uuid AND l.trans_nature = 'DR') = 100,
  'ok 3 — STOCK_ONLY: Stock-in-Transit Dr = 10 units x cost 10 = 100 (at cost, the entered sales price is ignored)'
);

INSERT INTO test_results (result) SELECT ok(
  NOT EXISTS (SELECT 1 FROM rid_finance_lines l
              JOIN rih_finance_headers h ON h.trans_no = l.trans_no AND h.trans_date = l.trans_date
              WHERE h.source_doc_type = 'STOCK_TRANSFER' AND h.source_doc_no = current_setting('pgtap.v_transfer_c')
                AND l.account_id IN ('00000000-0000-0000-0074-0000000000be'::uuid, '00000000-0000-0000-0074-0000000000bf'::uuid,
                                     '00000000-0000-0000-0074-0000000000c0'::uuid)),
  'ok 4 — STOCK_ONLY: no line touches the inter-entity sales, COGS or receivable accounts'
);

DO $$
DECLARE v_receipt_no text;
BEGIN
  v_receipt_no := fn_save_stock_receipt(
    jsonb_build_object(
      'client_id', current_setting('pgtap.v_client_b'), 'company_id', current_setting('pgtap.v_company_b'),
      'receipt_no', NULL, 'receipt_date', '2026-06-11',
      'source_transfer_no', current_setting('pgtap.v_transfer_c'), 'source_transfer_date', '2026-06-10', 'remarks', 'Test C receipt'
    ),
    jsonb_build_array(jsonb_build_object('serial_no', 1, 'source_transfer_line_serial', 1,
      'product_id', current_setting('pgtap.v_product_b'),
      'uom_conversion_factor', 1, 'received_qty_pack', 10, 'received_qty_loose', 0, 'received_base_qty', 10)),
    '[]'::jsonb, '[]'::jsonb,
    current_setting('pgtap.v_user_b')::uuid
  );
  PERFORM set_config('pgtap.v_receipt_c', v_receipt_no, false);
  PERFORM fn_approve_stock_receipt(
    current_setting('pgtap.v_client_b')::uuid, current_setting('pgtap.v_company_b')::uuid,
    v_receipt_no, '2026-06-11'::date, current_setting('pgtap.v_user_b')::uuid
  );
END;
$$ LANGUAGE plpgsql;

INSERT INTO test_results (result) SELECT ok(
  (SELECT voucher_type_code FROM rih_finance_headers
   WHERE trans_no = (SELECT posted_voucher_no FROM rih_stock_receipts WHERE receipt_no = current_setting('pgtap.v_receipt_c'))) = 'STXJ',
  'ok 5 — STOCK_ONLY receipt follows the transfer''s stamp: STXJ (transit cleared), not STXP (inter-entity payable)'
);

INSERT INTO test_results (result) SELECT ok(
  (SELECT current_stock FROM rim_product_location
   WHERE client_id = current_setting('pgtap.v_client_b')::uuid AND location_id = current_setting('pgtap.v_loc_b2')::uuid
     AND product_id = current_setting('pgtap.v_product_b')::uuid) = 10,
  'ok 6 — the receiving group''s location gets all 10 units'
);

-- Switching back to INVOICE restores today's behaviour for the next transfer.
UPDATE ric_companies SET inter_entity_transfer_posting = 'INVOICE'
 WHERE id = current_setting('pgtap.v_company_b')::uuid;
DO $$
DECLARE v_transfer_no text;
BEGIN
  v_transfer_no := fn_save_stock_transfer(
    jsonb_build_object(
      'client_id', current_setting('pgtap.v_client_b'), 'company_id', current_setting('pgtap.v_company_b'),
      'from_location_id', current_setting('pgtap.v_loc_b1'), 'to_location_id', current_setting('pgtap.v_loc_b2'),
      'transfer_no', NULL, 'transfer_date', '2026-06-12', 'against_request', false, 'remarks', 'Test C2 invoice mode'
    ),
    jsonb_build_array(jsonb_build_object('serial_no', 1, 'product_id', current_setting('pgtap.v_product_b'),
      'uom_conversion_factor', 1, 'qty_pack', 5, 'qty_loose', 0, 'base_qty', 5, 'sales_price', 15, 'charge_amount', 0)),
    '[]'::jsonb, '[]'::jsonb, '[]'::jsonb,
    current_setting('pgtap.v_user_b')::uuid
  );
  PERFORM set_config('pgtap.v_transfer_c2', v_transfer_no, false);
  PERFORM fn_approve_stock_transfer(
    current_setting('pgtap.v_client_b')::uuid, current_setting('pgtap.v_company_b')::uuid,
    v_transfer_no, '2026-06-12'::date, current_setting('pgtap.v_user_b')::uuid
  );
END;
$$ LANGUAGE plpgsql;

INSERT INTO test_results (result) SELECT ok(
  (SELECT posting_mode FROM rih_stock_transfers WHERE transfer_no = current_setting('pgtap.v_transfer_c2')) = 'INTER_ENTITY'
  AND EXISTS (SELECT 1 FROM rih_finance_headers h WHERE h.source_doc_type = 'STOCK_TRANSFER'
              AND h.source_doc_no = current_setting('pgtap.v_transfer_c2') AND h.voucher_type_code = 'STXS'),
  'ok 7 — INVOICE (the default) keeps today''s behaviour: INTER_ENTITY with an STXS sale'
);

INSERT INTO test_results (result) SELECT throws_ok(
  $$ UPDATE ric_companies SET inter_entity_transfer_posting = 'SOMETHING_ELSE' WHERE id = '00000000-0000-0000-0074-0000000000b2' $$,
  '23514', NULL,
  'ok 8 — only INVOICE or STOCK_ONLY are accepted'
);

SELECT n, result FROM test_results ORDER BY n;

ROLLBACK;
