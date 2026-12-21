-- =============================================================================
-- 249 — Day Book Register: lines under an expanded voucher failed to load
-- =============================================================================
-- Migration 233 set DAY_BOOK_REGISTER's date filter param_target to 'date' so the
-- grouped summary (fn_day_book_group_summary, p_date_from/p_date_to) works. But
-- expanding a group loads its detail lines from the report's own VIEW with the
-- same filter as a column filter (date=gte...), and v_finance_voucher_lines has
-- no "date" column — HTTP 400 "column v_finance_voucher_lines.date does not
-- exist". Found 2026-12-21 by the reports smoke test on a fresh tenant.
--
-- Fix: append "date" (= trans_date) as the view's LAST column (CREATE OR REPLACE
-- VIEW can only append). Only DAY_BOOK_REGISTER reads this view; nothing depends
-- on it. Body otherwise copied verbatim from the live definition.
-- =============================================================================

CREATE OR REPLACE VIEW v_finance_voucher_lines AS
SELECT h.client_id,
    h.company_id,
    h.trans_no,
    h.trans_date,
    h.voucher_type_code,
    h.payment_mode_code,
    h.reference_no,
    h.reference_date,
    h.remarks AS header_remarks,
    h.is_posted,
    h.posted_at,
    pu.full_name AS posted_by_name,
    h.source_doc_type,
    h.source_doc_no,
    h.source_doc_date,
    h.location_id,
    loc.location_name,
    l.serial_no AS line_serial,
    l.account_id,
    a.account_code,
    a.account_name,
    l.trans_nature,
    l.trans_amount,
    l.trans_currency,
    l.base_amount,
    l.local_amount,
    l.party_amount,
    l.party_currency,
    l.inv_bill_no,
    l.inv_bill_date,
    l.line_remarks,
    h.trans_date AS date
   FROM rih_finance_headers h
     JOIN rid_finance_lines l ON l.client_id = h.client_id AND l.company_id = h.company_id AND l.location_id = h.location_id AND l.trans_no = h.trans_no AND l.trans_date = h.trans_date
     JOIN rim_accounts a ON a.id = l.account_id
     LEFT JOIN rim_users pu ON pu.id = h.posted_by
     LEFT JOIN ric_locations loc ON loc.id = h.location_id
  WHERE h.is_deleted = false AND l.is_deleted = false AND (NOT (EXISTS ( SELECT 1
           FROM ric_user_location_access ula
          WHERE ula.user_id = ((current_setting('request.jwt.claims'::text, true)::json ->> 'user_id'::text)::uuid) AND ula.client_id = h.client_id AND ula.company_id = h.company_id AND ula.is_active = true AND ula.is_deleted = false)) OR (h.location_id IN ( SELECT ula.location_id
           FROM ric_user_location_access ula
          WHERE ula.user_id = ((current_setting('request.jwt.claims'::text, true)::json ->> 'user_id'::text)::uuid) AND ula.client_id = h.client_id AND ula.company_id = h.company_id AND ula.is_active = true AND ula.is_deleted = false)));

ALTER VIEW v_finance_voucher_lines SET (security_invoker = true);
