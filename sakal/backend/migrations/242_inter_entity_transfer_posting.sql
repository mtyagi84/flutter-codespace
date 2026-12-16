-- =============================================================================
-- 242 — Inter-entity stock transfers: post as an invoice, or move stock only
-- =============================================================================
-- Company setting for INTER_ENTITY companies (plan_multi_shop_virtual_company.md,
-- decision 1). INVOICE = existing behaviour (STXS/STXC: Sales + COGS between
-- groups). STOCK_ONLY = transfers between groups post like same-group ones
-- (stock-in-transit, no Sales/COGS); groups still give each shop its own P&L.
-- The choice is stamped on each transfer as posting_mode at approval and the
-- Receipt follows that stamp, so changing the setting never splits a transfer.
-- Like inter_location_model, the app locks it once transactions exist.
-- fn_approve_stock_transfer body = migration 112's (verified identical to live
-- 2026-12-16) with only the posting_mode decision changed.
-- =============================================================================

ALTER TABLE ric_companies ADD COLUMN IF NOT EXISTS inter_entity_transfer_posting TEXT NOT NULL DEFAULT 'INVOICE';
ALTER TABLE ric_companies DROP CONSTRAINT IF EXISTS chk_ric_companies_inter_entity_transfer_posting;
ALTER TABLE ric_companies ADD CONSTRAINT chk_ric_companies_inter_entity_transfer_posting
    CHECK (inter_entity_transfer_posting IN ('INVOICE', 'STOCK_ONLY'));

CREATE OR REPLACE FUNCTION public.fn_approve_stock_transfer(p_client_id uuid, p_company_id uuid, p_transfer_no text, p_transfer_date date, p_approved_by uuid)
 RETURNS void
 LANGUAGE plpgsql
AS $function$
DECLARE
    v_header             rih_stock_transfers%ROWTYPE;
    v_from_group_id      UUID;
    v_to_group_id        UUID;
    v_inter_location_model TEXT;
    v_transfer_posting   TEXT;
    v_posting_mode       TEXT;
    v_from_group_name    TEXT;
    v_to_group_name      TEXT;
    v_req                rih_stock_transfer_requests%ROWTYPE;
    v_req_line           rid_stock_transfer_request_lines%ROWTYPE;
    v_line               RECORD;
    v_batch              rid_transaction_line_batches%ROWTYPE;
    v_serial_row         rid_transaction_line_serials%ROWTYPE;
    v_charge             RECORD;
    v_has_batches        BOOLEAN;
    v_has_serials        BOOLEAN;
    v_cost_price         NUMERIC;
    v_sales_price         NUMERIC;
    v_stock_account       UUID;
    v_transit_account      UUID;
    v_customer_account      UUID;
    v_ie_sales_account        UUID;
    v_ie_cogs_account          UUID;
    v_stxj_lines          JSONB := '[]'::jsonb;
    v_stxs_lines          JSONB := '[]'::jsonb;
    v_stxc_lines          JSONB := '[]'::jsonb;
    v_sales_total         NUMERIC := 0;
    v_cogs_total          NUMERIC := 0;
    v_stxj_trans_no       TEXT; v_stxj_trans_date DATE;
    v_stxs_trans_no       TEXT; v_stxs_trans_date DATE;
    v_stxc_trans_no       TEXT; v_stxc_trans_date DATE;
    v_req_total_ordered   NUMERIC;
    v_req_total_transferred NUMERIC;
BEGIN
    -- 1. Lock header, validate status
    SELECT * INTO v_header FROM rih_stock_transfers
    WHERE client_id = p_client_id AND company_id = p_company_id
      AND transfer_no = p_transfer_no AND transfer_date = p_transfer_date
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Stock Transfer % dated % not found', p_transfer_no, p_transfer_date;
    END IF;
    IF v_header.status != 'DRAFT' THEN
        RAISE EXCEPTION 'Stock Transfer % is % and cannot be approved again', p_transfer_no, v_header.status;
    END IF;

    -- NEW: server-side re-check of approve permission, resolved from the
    -- JWT (never a client-supplied parameter) — see migration 108's own
    -- header comment for the full reasoning.
    PERFORM fn_check_approve_permission(p_client_id, p_company_id, 'IN-TRF');

    -- 2. Period + backdate + future-date checks
    PERFORM fn_check_period_open(p_company_id, p_transfer_date);
    PERFORM fn_check_backdate_allowed(p_client_id, p_company_id, 'STOCK_TRANSFER', p_transfer_date);

    IF p_transfer_date > CURRENT_DATE THEN
        RAISE EXCEPTION 'FUTURE_DATE_NOT_ALLOWED'
            USING DETAIL = format('Transfer date %s is in the future — a stock transfer cannot be dated ahead of today.', p_transfer_date);
    END IF;

    IF v_header.from_location_id = v_header.to_location_id THEN
        RAISE EXCEPTION 'FROM_TO_LOCATION_SAME'
            USING DETAIL = 'From Location and To Location cannot be the same.';
    END IF;

    -- 3. Resolve posting_mode: INTER_ENTITY only if the company model says
    --    so AND both locations have a group assigned AND those groups
    --    differ AND the company posts inter-entity transfers as an invoice
    --    (242) — otherwise SAME_BOOK: stock moves via stock-in-transit with
    --    no Sales/COGS, so a company-wide P&L needs no elimination.
    SELECT group_id INTO v_from_group_id FROM ric_locations WHERE id = v_header.from_location_id;
    SELECT group_id INTO v_to_group_id   FROM ric_locations WHERE id = v_header.to_location_id;
    SELECT inter_location_model, inter_entity_transfer_posting
      INTO v_inter_location_model, v_transfer_posting
      FROM ric_companies WHERE id = p_company_id;

    v_posting_mode := CASE
        WHEN v_inter_location_model = 'INTER_ENTITY'
         AND v_from_group_id IS NOT NULL AND v_to_group_id IS NOT NULL
         AND v_from_group_id != v_to_group_id
         AND v_transfer_posting = 'INVOICE'
        THEN 'INTER_ENTITY'
        ELSE 'SAME_BOOK'
    END;

    -- 4. Lock the referenced request, one row per statement (its lines are
    --    locked inside the main line loop below, in product_id order).
    IF v_header.against_request THEN
        SELECT * INTO v_req FROM rih_stock_transfer_requests
        WHERE client_id = p_client_id AND company_id = p_company_id
          AND request_no = v_header.source_request_no AND request_date = v_header.source_request_date
        FOR UPDATE;
    END IF;

    -- 5. Resolve inter-entity accounts up front (once), if needed.
    IF v_posting_mode = 'INTER_ENTITY' THEN
        SELECT customer_account_id, group_name INTO v_customer_account, v_to_group_name
        FROM ric_location_groups WHERE id = v_to_group_id;
        SELECT inter_entity_sales_account_id, inter_entity_cogs_account_id, group_name
        INTO v_ie_sales_account, v_ie_cogs_account, v_from_group_name
        FROM ric_location_groups WHERE id = v_from_group_id;

        IF v_customer_account IS NULL THEN
            RAISE EXCEPTION 'ACCOUNT_LINK_NOT_CONFIGURED'
                USING DETAIL = format('Location group "%s" has no Customer Account configured — set it up in Location Groups first.', v_to_group_name);
        END IF;
        IF v_ie_sales_account IS NULL OR v_ie_cogs_account IS NULL THEN
            RAISE EXCEPTION 'ACCOUNT_LINK_NOT_CONFIGURED'
                USING DETAIL = format('Location group "%s" has no Inter-Entity Sales/COGS account configured — set it up in Location Groups first.', v_from_group_name);
        END IF;
    END IF;
    -- v_transit_account is resolved PER LINE inside the loop below, with
    -- that line's real product_id — fn_resolve_account_link's own cache
    -- (rim_account_links) requires a NOT NULL product_id, so it can never
    -- be called with NULL here even for a COMPANY-granularity setup.

    -- 6. Per line: lock+cap the request line (if any), validate cost price,
    --    post stock (batch/serial branch), accumulate GL. Sorted by
    --    product_id — fixed lock-ordering rule.
    FOR v_line IN
        SELECT * FROM rid_stock_transfer_lines
        WHERE client_id = p_client_id AND company_id = p_company_id
          AND transfer_no = p_transfer_no AND transfer_date = p_transfer_date AND is_deleted = false
        ORDER BY product_id
    LOOP
        IF v_line.source_request_no IS NOT NULL THEN
            SELECT * INTO v_req_line FROM rid_stock_transfer_request_lines
            WHERE client_id = p_client_id AND company_id = p_company_id
              AND request_no = v_line.source_request_no AND request_date = v_line.source_request_date
              AND serial_no = v_line.source_request_line_serial
            FOR UPDATE;

            IF v_req_line.transferred_qty + v_line.base_qty > v_req_line.base_qty THEN
                RAISE EXCEPTION 'TRANSFER_QTY_EXCEEDS_REQUESTED'
                    USING DETAIL = format(
                        'Request %s line %s: already transferred %s of %s requested, this transfer adds %s more.',
                        v_line.source_request_no, v_line.source_request_line_serial,
                        v_req_line.transferred_qty, v_req_line.base_qty, v_line.base_qty);
            END IF;

            UPDATE rid_stock_transfer_request_lines SET
                transferred_qty = transferred_qty + v_line.base_qty,
                updated_at = now(), updated_by = p_approved_by
            WHERE id = v_req_line.id;
        END IF;

        -- Cost price: lock + snapshot FROM's current moving average. Hard
        -- block if unavailable — you cannot transfer stock with no known
        -- value, and Receipt has no way to fix this after the fact.
        SELECT cost_price INTO v_cost_price
        FROM rim_product_location
        WHERE client_id = p_client_id AND company_id = p_company_id
          AND location_id = v_header.from_location_id AND product_id = v_line.product_id
        FOR UPDATE;

        IF v_cost_price IS NULL OR v_cost_price <= 0 THEN
            RAISE EXCEPTION 'COST_PRICE_NOT_AVAILABLE'
                USING DETAIL = format('No cost price available for [%s] %s at %s — it has no prior stock movement to derive a value from.',
                    (SELECT product_code FROM rim_products WHERE id = v_line.product_id),
                    (SELECT product_name FROM rim_products WHERE id = v_line.product_id),
                    (SELECT location_name FROM ric_locations WHERE id = v_header.from_location_id));
        END IF;

        v_sales_price := CASE WHEN v_posting_mode = 'INTER_ENTITY'
                               THEN coalesce(v_line.sales_price, v_cost_price)
                               ELSE NULL END;

        UPDATE rid_stock_transfer_lines SET cost_price = v_cost_price, sales_price = v_sales_price
        WHERE id = v_line.id;

        -- Stock: always leaves FROM immediately (TRANSFER_OUT), batch/serial
        -- branch mirrors fn_approve_grn's/fn_approve_purchase_return's
        -- v_has_batches/v_has_serials pattern exactly.
        SELECT EXISTS (
            SELECT 1 FROM rid_transaction_line_batches
            WHERE client_id = p_client_id AND company_id = p_company_id
              AND source_doc_type = 'STOCK_TRANSFER' AND source_doc_no = p_transfer_no AND source_doc_date = p_transfer_date
              AND line_serial = v_line.serial_no
        ) INTO v_has_batches;

        SELECT EXISTS (
            SELECT 1 FROM rid_transaction_line_serials
            WHERE client_id = p_client_id AND company_id = p_company_id
              AND source_doc_type = 'STOCK_TRANSFER' AND source_doc_no = p_transfer_no AND source_doc_date = p_transfer_date
              AND line_serial = v_line.serial_no
        ) INTO v_has_serials;

        IF v_has_batches THEN
            FOR v_batch IN
                SELECT * FROM rid_transaction_line_batches
                WHERE client_id = p_client_id AND company_id = p_company_id
                  AND source_doc_type = 'STOCK_TRANSFER' AND source_doc_no = p_transfer_no AND source_doc_date = p_transfer_date
                  AND line_serial = v_line.serial_no
            LOOP
                PERFORM fn_post_stock_movement(
                    p_client_id, p_company_id, v_header.from_location_id, v_line.product_id,
                    p_transfer_date, 'TRANSFER_OUT', -v_batch.base_qty,
                    NULL, NULL, v_batch.batch_no, v_batch.expiry_date, NULL,
                    'STOCK_TRANSFER', p_transfer_no, p_transfer_date, p_approved_by,
                    p_manufacturing_date => v_batch.manufacturing_date
                );
            END LOOP;
        ELSIF v_has_serials THEN
            FOR v_serial_row IN
                SELECT * FROM rid_transaction_line_serials
                WHERE client_id = p_client_id AND company_id = p_company_id
                  AND source_doc_type = 'STOCK_TRANSFER' AND source_doc_no = p_transfer_no AND source_doc_date = p_transfer_date
                  AND line_serial = v_line.serial_no
            LOOP
                PERFORM fn_post_stock_movement(
                    p_client_id, p_company_id, v_header.from_location_id, v_line.product_id,
                    p_transfer_date, 'TRANSFER_OUT', -1,
                    NULL, NULL, NULL, NULL, v_serial_row.serial_no,
                    'STOCK_TRANSFER', p_transfer_no, p_transfer_date, p_approved_by
                );
            END LOOP;
        ELSE
            PERFORM fn_post_stock_movement(
                p_client_id, p_company_id, v_header.from_location_id, v_line.product_id,
                p_transfer_date, 'TRANSFER_OUT', -v_line.base_qty,
                NULL, NULL, NULL, NULL, NULL,
                'STOCK_TRANSFER', p_transfer_no, p_transfer_date, p_approved_by
            );
        END IF;

        v_stock_account := fn_resolve_account_link(p_client_id, p_company_id, v_header.from_location_id, v_line.product_id, 'STOCK_ACCOUNT');
        IF v_stock_account IS NULL THEN
            RAISE EXCEPTION 'ACCOUNT_LINK_NOT_CONFIGURED'
                USING DETAIL = format('No Stock Account resolved for product %s.',
                    (SELECT '[' || product_code || '] ' || product_name FROM rim_products WHERE id = v_line.product_id));
        END IF;

        IF v_posting_mode = 'SAME_BOOK' THEN
            -- Resolved fresh per line (never cached across iterations) —
            -- a CATEGORY/ITEM-granularity setup could legitimately resolve
            -- a different transit account per product.
            v_transit_account := fn_resolve_account_link(p_client_id, p_company_id, v_header.from_location_id, v_line.product_id, 'STOCK_IN_TRANSIT_ACCOUNT');
            IF v_transit_account IS NULL THEN
                RAISE EXCEPTION 'ACCOUNT_LINK_NOT_CONFIGURED'
                    USING DETAIL = format('No Stock in Transit Account resolved for product %s.',
                        (SELECT '[' || product_code || '] ' || product_name FROM rim_products WHERE id = v_line.product_id));
            END IF;

            v_stxj_lines := v_stxj_lines || jsonb_build_array(
                jsonb_build_object(
                    'account_id', v_transit_account, 'trans_nature', 'DR',
                    'trans_amount', v_cost_price * v_line.base_qty + v_line.charge_amount, 'trans_currency',
                        (SELECT base_currency FROM ric_companies WHERE id = p_company_id),
                    'base_amount', v_cost_price * v_line.base_qty + v_line.charge_amount, 'base_rate', 1,
                    'local_amount', (v_cost_price * v_line.base_qty + v_line.charge_amount), 'local_rate', 1,
                    'party_amount', v_cost_price * v_line.base_qty + v_line.charge_amount,
                        'party_currency', (SELECT base_currency FROM ric_companies WHERE id = p_company_id), 'party_rate', 1,
                    'source_line_type', 'STOCK_IN_TRANSIT', 'source_line_no', v_line.serial_no
                ),
                jsonb_build_object(
                    'account_id', v_stock_account, 'trans_nature', 'CR',
                    'trans_amount', v_cost_price * v_line.base_qty, 'trans_currency',
                        (SELECT base_currency FROM ric_companies WHERE id = p_company_id),
                    'base_amount', v_cost_price * v_line.base_qty, 'base_rate', 1,
                    'local_amount', v_cost_price * v_line.base_qty, 'local_rate', 1,
                    'party_amount', v_cost_price * v_line.base_qty,
                        'party_currency', (SELECT base_currency FROM ric_companies WHERE id = p_company_id), 'party_rate', 1,
                    'source_line_type', 'STOCK_REDUCTION', 'source_line_no', v_line.serial_no
                )
            );
        ELSE
            v_sales_total := v_sales_total + (v_sales_price * v_line.base_qty);
            v_cogs_total  := v_cogs_total + (v_cost_price * v_line.base_qty);

            v_stxc_lines := v_stxc_lines || jsonb_build_array(jsonb_build_object(
                'account_id', v_stock_account, 'trans_nature', 'CR',
                'trans_amount', v_cost_price * v_line.base_qty, 'trans_currency',
                    (SELECT base_currency FROM ric_companies WHERE id = p_company_id),
                'base_amount', v_cost_price * v_line.base_qty, 'base_rate', 1,
                'local_amount', v_cost_price * v_line.base_qty, 'local_rate', 1,
                'party_amount', v_cost_price * v_line.base_qty,
                    'party_currency', (SELECT base_currency FROM ric_companies WHERE id = p_company_id), 'party_rate', 1,
                'source_line_type', 'STOCK_REDUCTION', 'source_line_no', v_line.serial_no
            ));
        END IF;
    END LOOP;

    -- 7. Charges — SAME_BOOK only (inter-entity defers these to Receipt).
    IF v_posting_mode = 'SAME_BOOK' THEN
        FOR v_charge IN
            SELECT * FROM rid_stock_transfer_charge_lines
            WHERE client_id = p_client_id AND company_id = p_company_id
              AND transfer_no = p_transfer_no AND transfer_date = p_transfer_date AND is_deleted = false
        LOOP
            IF v_charge.gl_account_id IS NULL THEN
                RAISE EXCEPTION 'ACCOUNT_LINK_NOT_CONFIGURED'
                    USING DETAIL = format('Charge %s has no GL account configured.', v_charge.charge_name);
            END IF;
            v_stxj_lines := v_stxj_lines || jsonb_build_array(jsonb_build_object(
                'account_id', v_charge.gl_account_id,
                'trans_nature', CASE WHEN v_charge.nature = 'DEDUCT' THEN 'DR' ELSE 'CR' END,
                'trans_amount', v_charge.amount, 'trans_currency', (SELECT base_currency FROM ric_companies WHERE id = p_company_id),
                'base_amount', v_charge.amount, 'base_rate', 1,
                'local_amount', v_charge.amount, 'local_rate', 1,
                'party_amount', v_charge.amount, 'party_currency', (SELECT base_currency FROM ric_companies WHERE id = p_company_id), 'party_rate', 1,
                'source_line_type', 'CHARGE', 'source_line_no', v_charge.serial_no
            ));
        END LOOP;

        SELECT trans_no, trans_date INTO v_stxj_trans_no, v_stxj_trans_date FROM fn_post_voucher(
            p_client_id, p_company_id, v_header.from_location_id, 'STXJ', p_transfer_date,
            v_stxj_lines, 'STOCK_TRANSFER', p_transfer_no, p_transfer_date, p_approved_by
        );
    ELSE
        v_stxs_lines := jsonb_build_array(
            jsonb_build_object(
                'account_id', v_customer_account, 'trans_nature', 'DR',
                'trans_amount', v_sales_total, 'trans_currency', (SELECT base_currency FROM ric_companies WHERE id = p_company_id),
                'base_amount', v_sales_total, 'base_rate', 1,
                'local_amount', v_sales_total, 'local_rate', 1,
                'party_amount', v_sales_total, 'party_currency', (SELECT base_currency FROM ric_companies WHERE id = p_company_id), 'party_rate', 1,
                'inv_bill_no', p_transfer_no, 'inv_bill_date', p_transfer_date,
                'source_line_type', 'INTER_ENTITY_RECEIVABLE'
            ),
            jsonb_build_object(
                'account_id', v_ie_sales_account, 'trans_nature', 'CR',
                'trans_amount', v_sales_total, 'trans_currency', (SELECT base_currency FROM ric_companies WHERE id = p_company_id),
                'base_amount', v_sales_total, 'base_rate', 1,
                'local_amount', v_sales_total, 'local_rate', 1,
                'party_amount', v_sales_total, 'party_currency', (SELECT base_currency FROM ric_companies WHERE id = p_company_id), 'party_rate', 1,
                'source_line_type', 'INTER_ENTITY_SALES'
            )
        );
        SELECT trans_no, trans_date INTO v_stxs_trans_no, v_stxs_trans_date FROM fn_post_voucher(
            p_client_id, p_company_id, v_header.from_location_id, 'STXS', p_transfer_date,
            v_stxs_lines, 'STOCK_TRANSFER', p_transfer_no, p_transfer_date, p_approved_by
        );

        v_stxc_lines := jsonb_build_array(jsonb_build_object(
            'account_id', v_ie_cogs_account, 'trans_nature', 'DR',
            'trans_amount', v_cogs_total, 'trans_currency', (SELECT base_currency FROM ric_companies WHERE id = p_company_id),
            'base_amount', v_cogs_total, 'base_rate', 1,
            'local_amount', v_cogs_total, 'local_rate', 1,
            'party_amount', v_cogs_total, 'party_currency', (SELECT base_currency FROM ric_companies WHERE id = p_company_id), 'party_rate', 1,
            'source_line_type', 'INTER_ENTITY_COGS'
        )) || v_stxc_lines;
        SELECT trans_no, trans_date INTO v_stxc_trans_no, v_stxc_trans_date FROM fn_post_voucher(
            p_client_id, p_company_id, v_header.from_location_id, 'STXC', p_transfer_date,
            v_stxc_lines, 'STOCK_TRANSFER', p_transfer_no, p_transfer_date, p_approved_by
        );
    END IF;

    -- 8. Recompute status of the referenced request, if any — unconditional,
    --    same rollup pattern as Material Requisition/Issue.
    IF v_header.against_request THEN
        SELECT coalesce(sum(base_qty), 0), coalesce(sum(transferred_qty), 0)
        INTO v_req_total_ordered, v_req_total_transferred
        FROM rid_stock_transfer_request_lines
        WHERE client_id = p_client_id AND company_id = p_company_id
          AND request_no = v_header.source_request_no AND request_date = v_header.source_request_date
          AND is_deleted = false;

        UPDATE rih_stock_transfer_requests SET
            status = CASE WHEN v_req_total_transferred >= v_req_total_ordered THEN 'CLOSED' ELSE 'PARTIALLY_TRANSFERRED' END,
            updated_at = now(), updated_by = p_approved_by
        WHERE client_id = p_client_id AND company_id = p_company_id
          AND request_no = v_header.source_request_no AND request_date = v_header.source_request_date
          AND status IN ('APPROVED', 'PARTIALLY_TRANSFERRED');
    END IF;

    -- 9. Mark the transfer approved.
    UPDATE rih_stock_transfers SET
        status = 'APPROVED',
        posting_mode = v_posting_mode,
        approved_by = p_approved_by,
        approved_at = now(),
        posted_voucher_no   = coalesce(v_stxc_trans_no, v_stxj_trans_no),
        posted_voucher_date = coalesce(v_stxc_trans_date, v_stxj_trans_date),
        updated_at = now(), updated_by = p_approved_by
    WHERE id = v_header.id;
END;
$function$;
