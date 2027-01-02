-- 253 · Drop two stale function overloads left on the live database
--
-- Found 2027-01-02 while tracing the Finance review's F3 (journal settlement)
-- against the deployed functions. Neither overload is created by any file in
-- backend/, so both are leftovers from before a signature change (CREATE OR
-- REPLACE with a new parameter list adds an overload instead of replacing it).
--
-- 1. fn_post_finance_voucher(uuid, uuid, uuid, text, uuid)
--    The pre-021 version, without p_trans_date. It has no
--    fn_check_approve_permission call and no fn_check_period_open /
--    fn_check_backdate_allowed checks, and EXECUTE is granted to authenticated
--    and anon. A signed-in user could post any draft voucher through it by
--    omitting p_trans_date, bypassing approve rights and closed periods.
--    Every caller (Flutter datasources, fn_post_voucher, fn_approve_sales_*,
--    fn_approve_cash_receipt, fn_reverse_voucher,
--    fn_settle_pos_non_cash_tenders) passes six arguments, verified against
--    the live function bodies.
--
-- 2. fn_save_sales_invoice(jsonb, jsonb, jsonb, jsonb, uuid)
--    The pre-charges version (089 before the charges fix). It skips every
--    later save rule (charges, cost check, credit-invoice screen rules, POS
--    and scheme handling). Every Flutter call sends p_charges, and
--    fn_save_split_sales_invoices calls the 8-argument version by name.

DROP FUNCTION IF EXISTS fn_post_finance_voucher(uuid, uuid, uuid, text, uuid);
DROP FUNCTION IF EXISTS fn_save_sales_invoice(jsonb, jsonb, jsonb, jsonb, uuid);

-- Check after running: each name must list exactly one signature.
--   SELECT oid::regprocedure FROM pg_proc
--   WHERE proname IN ('fn_post_finance_voucher', 'fn_save_sales_invoice');
