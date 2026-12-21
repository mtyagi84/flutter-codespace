-- =============================================================================
-- 246 — "Always invoice in currency" products + split sales invoices
-- =============================================================================
-- plan_multi_shop_virtual_company.md, build step 6. Some products must always be
-- billed in one currency (e.g. USD). A Quick Invoice cart mixing them with other
-- products becomes two invoices — one per currency — saved together.
--
--   * rim_products.force_invoice_currency_id — blank = billed in the invoice's
--     currency as before. A currency picker, never a hardcoded USD flag.
--   * rih_sales_invoices.split_group_id — links the invoices of one sale.
--   * fn_save_split_sales_invoices — saves every invoice of a split sale (and
--     sets its bank part / approves it) in ONE transaction: both or neither.
--     It only orchestrates the existing, unchanged fn_save_sales_invoice,
--     fn_set_sales_invoice_bank_collection and fn_approve_sales_invoice.
--     p_approve = false is the offline path (drafts reviewed later).
-- =============================================================================

ALTER TABLE rim_products
    ADD COLUMN IF NOT EXISTS force_invoice_currency_id UUID REFERENCES rim_currencies(id);

ALTER TABLE rih_sales_invoices
    ADD COLUMN IF NOT EXISTS split_group_id UUID;
CREATE INDEX IF NOT EXISTS idx_rih_si_split_group
    ON rih_sales_invoices (client_id, company_id, split_group_id) WHERE split_group_id IS NOT NULL;

-- p_invoices: [{header, lines, charges, batches, serials,
--               bank: {bank_account_id, amount, reference} | null}, ...]
-- Returns [{invoice_no, invoice_date}, ...] in the same order.
CREATE OR REPLACE FUNCTION fn_save_split_sales_invoices(
    p_invoices JSONB,
    p_user_id  UUID,
    p_approve  BOOLEAN DEFAULT true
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
            p_enforce_cost_check => p_approve);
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
GRANT EXECUTE ON FUNCTION fn_save_split_sales_invoices(JSONB, UUID, BOOLEAN) TO authenticated;
