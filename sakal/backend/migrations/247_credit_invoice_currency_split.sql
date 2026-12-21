-- =============================================================================
-- 247 — Forced-currency split on Credit Sales Invoice
-- =============================================================================
-- Follow-up to 246 (already applied). Credit Sales Invoice saves a Draft first
-- and approves later, so a split credit sale needs:
--   * fn_save_split_sales_invoices to pass the credit-screen flag through to
--     fn_save_sales_invoice (date rules of that screen), and the cost check to
--     be chosen by the caller instead of following p_approve (an online draft
--     save checks cost, as a single credit draft does).
--   * fn_approve_split_sales_invoices — approves every DRAFT invoice of one
--     split sale in ONE transaction, so both post or neither does. Each one
--     goes through the unchanged fn_approve_sales_invoice (permission, period
--     and backdate checks included).
-- =============================================================================

DROP FUNCTION IF EXISTS fn_save_split_sales_invoices(JSONB, UUID, BOOLEAN);

-- p_invoices: [{header, lines, charges, batches, serials,
--               bank: {bank_account_id, amount, reference} | null}, ...]
-- Returns [{invoice_no, invoice_date}, ...] in the same order.
CREATE OR REPLACE FUNCTION fn_save_split_sales_invoices(
    p_invoices              JSONB,
    p_user_id               UUID,
    p_approve               BOOLEAN DEFAULT true,
    p_enforce_cost_check    BOOLEAN DEFAULT true,
    p_credit_invoice_screen BOOLEAN DEFAULT false
)
RETURNS JSONB
LANGUAGE plpgsql
AS $$
DECLARE
    v_group   UUID := gen_random_uuid();
    v_inv     JSONB;
    v_header  JSONB;
    v_no      TEXT;
    v_date    DATE;
    v_ccys    TEXT[] := '{}';
    v_result  JSONB := '[]'::jsonb;
BEGIN
    IF jsonb_typeof(p_invoices) <> 'array' OR jsonb_array_length(p_invoices) < 2 THEN
        RAISE EXCEPTION 'SPLIT_NEEDS_TWO_INVOICES'
            USING DETAIL = 'A split sale must contain at least two invoices.';
    END IF;

    FOR v_inv IN SELECT value FROM jsonb_array_elements(p_invoices) LOOP
        v_header := v_inv->'header';
        IF (v_header->>'invoice_currency_id') = ANY (v_ccys) THEN
            RAISE EXCEPTION 'SPLIT_DUPLICATE_CURRENCY'
                USING DETAIL = 'Each invoice of a split sale must be in a different currency.';
        END IF;
        v_ccys := v_ccys || (v_header->>'invoice_currency_id');

        v_no := fn_save_sales_invoice(
            p_header  => v_header,
            p_lines   => coalesce(v_inv->'lines', '[]'::jsonb),
            p_charges => coalesce(v_inv->'charges', '[]'::jsonb),
            p_batches => coalesce(v_inv->'batches', '[]'::jsonb),
            p_serials => coalesce(v_inv->'serials', '[]'::jsonb),
            p_user_id => p_user_id,
            p_enforce_cost_check => p_enforce_cost_check,
            p_credit_invoice_screen => p_credit_invoice_screen);
        v_date := (v_header->>'invoice_date')::date;

        UPDATE rih_sales_invoices SET split_group_id = v_group
         WHERE client_id = (v_header->>'client_id')::uuid AND company_id = (v_header->>'company_id')::uuid
           AND invoice_no = v_no AND invoice_date = v_date;

        IF coalesce((v_inv->'bank'->>'amount')::numeric, 0) > 0 THEN
            PERFORM fn_set_sales_invoice_bank_collection(
                (v_header->>'client_id')::uuid, (v_header->>'company_id')::uuid, v_no, v_date,
                (v_inv->'bank'->>'bank_account_id')::uuid, (v_inv->'bank'->>'amount')::numeric,
                v_inv->'bank'->>'reference', p_user_id);
        END IF;

        IF p_approve THEN
            PERFORM fn_approve_sales_invoice(
                (v_header->>'client_id')::uuid, (v_header->>'company_id')::uuid, v_no, v_date, p_user_id);
        END IF;

        v_result := v_result || jsonb_build_array(jsonb_build_object('invoice_no', v_no, 'invoice_date', v_date));
    END LOOP;
    RETURN v_result;
END $$;
GRANT EXECUTE ON FUNCTION fn_save_split_sales_invoices(JSONB, UUID, BOOLEAN, BOOLEAN, BOOLEAN) TO authenticated;

-- Approves every still-DRAFT invoice of a split sale, in invoice-number order.
-- Returns [{invoice_no, invoice_date}] of the invoices it approved.
CREATE OR REPLACE FUNCTION fn_approve_split_sales_invoices(
    p_client_id      UUID,
    p_company_id     UUID,
    p_split_group_id UUID,
    p_approved_by    UUID
)
RETURNS JSONB
LANGUAGE plpgsql
AS $$
DECLARE
    v_row    RECORD;
    v_result JSONB := '[]'::jsonb;
BEGIN
    FOR v_row IN
        SELECT invoice_no, invoice_date FROM rih_sales_invoices
         WHERE client_id = p_client_id AND company_id = p_company_id
           AND split_group_id = p_split_group_id AND status = 'DRAFT'
         ORDER BY invoice_no
    LOOP
        PERFORM fn_approve_sales_invoice(p_client_id, p_company_id, v_row.invoice_no, v_row.invoice_date, p_approved_by);
        v_result := v_result || jsonb_build_array(
            jsonb_build_object('invoice_no', v_row.invoice_no, 'invoice_date', v_row.invoice_date));
    END LOOP;
    IF jsonb_array_length(v_result) = 0 THEN
        RAISE EXCEPTION 'SPLIT_NOTHING_TO_APPROVE'
            USING DETAIL = 'No draft invoices are left in this split sale.';
    END IF;
    RETURN v_result;
END $$;
GRANT EXECUTE ON FUNCTION fn_approve_split_sales_invoices(UUID, UUID, UUID, UUID) TO authenticated;
