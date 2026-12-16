-- =============================================================================
-- 243 — Shop-wise Gross Profit: Location Group filter on the Gross Profit reports
-- =============================================================================
-- plan_multi_shop_virtual_company.md, build step 3. P&L/Balance Sheet already
-- filter by location group (143/144); the Gross Profit family (163) only had a
-- single-Location filter. Adds a "Location Group" filter to Item-, Invoice- and
-- Customer-wise Gross Profit and Salesperson-wise Performance.
--   * v_sales_gross_profit_lines gains location_group_id (appended last).
--   * Each report's summary/totals function gains p_location_group_id DEFAULT
--     NULL as its LAST parameter (the reporting engine passes every active
--     filter as p_<param_target>, so a report with the filter but a function
--     without the parameter would fail). Old signatures are dropped first — a
--     changed parameter list would otherwise leave the old overload live.
--   * Function bodies are the live definitions (only ever defined in 163) with
--     one added predicate.
--   * One filter row per existing company, placed right after "Location". New
--     companies copy report definitions from an existing one
--     (fn_seed_report_definitions_for_company), so they inherit it.
-- =============================================================================

CREATE OR REPLACE VIEW v_sales_gross_profit_lines AS
SELECT
    v.*,
    p.category_id, cat.category_name,
    p.brand_id, br.description AS brand_name,
    loc.group_id AS location_group_id
FROM v_sales_details_base v
JOIN rim_products p ON p.id = v.product_id
LEFT JOIN rim_item_categories cat ON cat.id = p.category_id
LEFT JOIN rim_common_masters  br  ON br.id  = p.brand_id
LEFT JOIN ric_locations       loc ON loc.id = v.location_id;
ALTER VIEW v_sales_gross_profit_lines SET (security_invoker = true);
GRANT SELECT ON v_sales_gross_profit_lines TO anon, authenticated, service_role;

DROP FUNCTION IF EXISTS fn_item_gross_profit_group_summary(uuid,uuid,date,date,uuid,uuid,uuid,uuid,uuid,uuid,text,text);
CREATE OR REPLACE FUNCTION public.fn_item_gross_profit_group_summary(p_client_id uuid, p_company_id uuid, p_doc_date_from date DEFAULT NULL::date, p_doc_date_to date DEFAULT NULL::date, p_customer_id uuid DEFAULT NULL::uuid, p_product_id uuid DEFAULT NULL::uuid, p_category_id uuid DEFAULT NULL::uuid, p_brand_id uuid DEFAULT NULL::uuid, p_location_id uuid DEFAULT NULL::uuid, p_sales_person_id uuid DEFAULT NULL::uuid, p_record_type text DEFAULT NULL::text, p_status text DEFAULT NULL::text, p_location_group_id uuid DEFAULT NULL::uuid)
 RETURNS TABLE(product_id uuid, product_code text, product_name text, qty numeric, avg_rate numeric, revenue numeric, cost_value numeric, gross_profit numeric, gross_profit_percent numeric, row_count bigint)
 LANGUAGE sql
 STABLE
AS $function$
    SELECT product_id, MIN(product_code), MIN(product_name),
           COALESCE(SUM(base_qty), 0),
           CASE WHEN SUM(base_qty) = 0 THEN NULL ELSE SUM(final_amount) / SUM(base_qty) END,
           COALESCE(SUM(final_amount), 0), COALESCE(SUM(cost_value), 0),
           COALESCE(SUM(gross_profit), 0),
           CASE WHEN SUM(final_amount) = 0 THEN NULL ELSE SUM(gross_profit) / SUM(final_amount) * 100 END,
           COUNT(*)
    FROM v_sales_gross_profit_lines
    WHERE client_id = p_client_id AND company_id = p_company_id
      AND (p_location_group_id IS NULL OR location_group_id = p_location_group_id)
      AND (p_doc_date_from   IS NULL OR doc_date >= p_doc_date_from)
      AND (p_doc_date_to     IS NULL OR doc_date <= p_doc_date_to)
      AND (p_customer_id     IS NULL OR customer_id = p_customer_id)
      AND (p_product_id      IS NULL OR product_id  = p_product_id)
      AND (p_category_id     IS NULL OR category_id = p_category_id)
      AND (p_brand_id        IS NULL OR brand_id    = p_brand_id)
      AND (p_location_id     IS NULL OR location_id = p_location_id)
      AND (p_sales_person_id IS NULL OR sales_person_id = p_sales_person_id)
      AND (p_record_type     IS NULL OR record_type = p_record_type)
      AND (p_status          IS NULL OR status       = p_status)
    GROUP BY product_id;
$function$;
GRANT EXECUTE ON FUNCTION fn_item_gross_profit_group_summary(uuid,uuid,date,date,uuid,uuid,uuid,uuid,uuid,uuid,text,text, uuid) TO authenticated;

DROP FUNCTION IF EXISTS fn_item_gross_profit_totals(uuid,uuid,date,date,uuid,uuid,uuid,uuid,uuid,uuid,text,text);
CREATE OR REPLACE FUNCTION public.fn_item_gross_profit_totals(p_client_id uuid, p_company_id uuid, p_doc_date_from date DEFAULT NULL::date, p_doc_date_to date DEFAULT NULL::date, p_customer_id uuid DEFAULT NULL::uuid, p_product_id uuid DEFAULT NULL::uuid, p_category_id uuid DEFAULT NULL::uuid, p_brand_id uuid DEFAULT NULL::uuid, p_location_id uuid DEFAULT NULL::uuid, p_sales_person_id uuid DEFAULT NULL::uuid, p_record_type text DEFAULT NULL::text, p_status text DEFAULT NULL::text, p_location_group_id uuid DEFAULT NULL::uuid)
 RETURNS TABLE(final_amount numeric, cost_value numeric, gross_profit numeric, row_count bigint)
 LANGUAGE sql
 STABLE
AS $function$
    SELECT COALESCE(SUM(final_amount),0), COALESCE(SUM(cost_value),0), COALESCE(SUM(gross_profit),0), COUNT(*)
    FROM v_sales_gross_profit_lines
    WHERE client_id = p_client_id AND company_id = p_company_id
      AND (p_location_group_id IS NULL OR location_group_id = p_location_group_id)
      AND (p_doc_date_from   IS NULL OR doc_date >= p_doc_date_from)
      AND (p_doc_date_to     IS NULL OR doc_date <= p_doc_date_to)
      AND (p_customer_id     IS NULL OR customer_id = p_customer_id)
      AND (p_product_id      IS NULL OR product_id  = p_product_id)
      AND (p_category_id     IS NULL OR category_id = p_category_id)
      AND (p_brand_id        IS NULL OR brand_id    = p_brand_id)
      AND (p_location_id     IS NULL OR location_id = p_location_id)
      AND (p_sales_person_id IS NULL OR sales_person_id = p_sales_person_id)
      AND (p_record_type     IS NULL OR record_type = p_record_type)
      AND (p_status          IS NULL OR status       = p_status);
$function$;
GRANT EXECUTE ON FUNCTION fn_item_gross_profit_totals(uuid,uuid,date,date,uuid,uuid,uuid,uuid,uuid,uuid,text,text, uuid) TO authenticated;

DROP FUNCTION IF EXISTS fn_invoice_gross_profit_group_summary(uuid,uuid,date,date,uuid,uuid,uuid,text);
CREATE OR REPLACE FUNCTION public.fn_invoice_gross_profit_group_summary(p_client_id uuid, p_company_id uuid, p_doc_date_from date DEFAULT NULL::date, p_doc_date_to date DEFAULT NULL::date, p_customer_id uuid DEFAULT NULL::uuid, p_sales_person_id uuid DEFAULT NULL::uuid, p_location_id uuid DEFAULT NULL::uuid, p_status text DEFAULT NULL::text, p_location_group_id uuid DEFAULT NULL::uuid)
 RETURNS TABLE(invoice_no text, invoice_date date, customer_name text, sales_person_name text, revenue numeric, cost_value numeric, gross_profit numeric, gross_profit_percent numeric, row_count bigint)
 LANGUAGE sql
 STABLE
AS $function$
    SELECT invoice_no, invoice_date, MIN(customer_name), MIN(sales_person_name),
           COALESCE(SUM(final_amount), 0), COALESCE(SUM(cost_value), 0), COALESCE(SUM(gross_profit), 0),
           CASE WHEN SUM(final_amount) = 0 THEN NULL ELSE SUM(gross_profit) / SUM(final_amount) * 100 END,
           COUNT(*)
    FROM v_sales_gross_profit_lines
    WHERE client_id = p_client_id AND company_id = p_company_id
      AND (p_location_group_id IS NULL OR location_group_id = p_location_group_id)
      AND (p_doc_date_from   IS NULL OR doc_date >= p_doc_date_from)
      AND (p_doc_date_to     IS NULL OR doc_date <= p_doc_date_to)
      AND (p_customer_id     IS NULL OR customer_id = p_customer_id)
      AND (p_sales_person_id IS NULL OR sales_person_id = p_sales_person_id)
      AND (p_location_id     IS NULL OR location_id = p_location_id)
      AND (p_status          IS NULL OR status       = p_status)
    GROUP BY invoice_no, invoice_date;
$function$;
GRANT EXECUTE ON FUNCTION fn_invoice_gross_profit_group_summary(uuid,uuid,date,date,uuid,uuid,uuid,text, uuid) TO authenticated;

DROP FUNCTION IF EXISTS fn_invoice_gross_profit_totals(uuid,uuid,date,date,uuid,uuid,uuid,text);
CREATE OR REPLACE FUNCTION public.fn_invoice_gross_profit_totals(p_client_id uuid, p_company_id uuid, p_doc_date_from date DEFAULT NULL::date, p_doc_date_to date DEFAULT NULL::date, p_customer_id uuid DEFAULT NULL::uuid, p_sales_person_id uuid DEFAULT NULL::uuid, p_location_id uuid DEFAULT NULL::uuid, p_status text DEFAULT NULL::text, p_location_group_id uuid DEFAULT NULL::uuid)
 RETURNS TABLE(final_amount numeric, cost_value numeric, gross_profit numeric, row_count bigint)
 LANGUAGE sql
 STABLE
AS $function$
    SELECT COALESCE(SUM(final_amount),0), COALESCE(SUM(cost_value),0), COALESCE(SUM(gross_profit),0), COUNT(*)
    FROM v_sales_gross_profit_lines
    WHERE client_id = p_client_id AND company_id = p_company_id
      AND (p_location_group_id IS NULL OR location_group_id = p_location_group_id)
      AND (p_doc_date_from   IS NULL OR doc_date >= p_doc_date_from)
      AND (p_doc_date_to     IS NULL OR doc_date <= p_doc_date_to)
      AND (p_customer_id     IS NULL OR customer_id = p_customer_id)
      AND (p_sales_person_id IS NULL OR sales_person_id = p_sales_person_id)
      AND (p_location_id     IS NULL OR location_id = p_location_id)
      AND (p_status          IS NULL OR status       = p_status);
$function$;
GRANT EXECUTE ON FUNCTION fn_invoice_gross_profit_totals(uuid,uuid,date,date,uuid,uuid,uuid,text, uuid) TO authenticated;

DROP FUNCTION IF EXISTS fn_customer_gross_profit_group_summary(uuid,uuid,date,date,uuid,uuid,uuid,uuid,text);
CREATE OR REPLACE FUNCTION public.fn_customer_gross_profit_group_summary(p_client_id uuid, p_company_id uuid, p_doc_date_from date DEFAULT NULL::date, p_doc_date_to date DEFAULT NULL::date, p_customer_id uuid DEFAULT NULL::uuid, p_sales_person_id uuid DEFAULT NULL::uuid, p_location_id uuid DEFAULT NULL::uuid, p_category_id uuid DEFAULT NULL::uuid, p_status text DEFAULT NULL::text, p_location_group_id uuid DEFAULT NULL::uuid)
 RETURNS TABLE(customer_id uuid, customer_name text, invoice_count bigint, qty numeric, revenue numeric, cost_value numeric, gross_profit numeric, gross_profit_percent numeric, row_count bigint)
 LANGUAGE sql
 STABLE
AS $function$
    SELECT customer_id, MIN(customer_name), COUNT(DISTINCT invoice_no), COALESCE(SUM(base_qty), 0),
           COALESCE(SUM(final_amount), 0), COALESCE(SUM(cost_value), 0), COALESCE(SUM(gross_profit), 0),
           CASE WHEN SUM(final_amount) = 0 THEN NULL ELSE SUM(gross_profit) / SUM(final_amount) * 100 END,
           COUNT(*)
    FROM v_sales_gross_profit_lines
    WHERE client_id = p_client_id AND company_id = p_company_id
      AND (p_location_group_id IS NULL OR location_group_id = p_location_group_id)
      AND (p_doc_date_from   IS NULL OR doc_date >= p_doc_date_from)
      AND (p_doc_date_to     IS NULL OR doc_date <= p_doc_date_to)
      AND (p_customer_id     IS NULL OR customer_id = p_customer_id)
      AND (p_sales_person_id IS NULL OR sales_person_id = p_sales_person_id)
      AND (p_location_id     IS NULL OR location_id = p_location_id)
      AND (p_category_id     IS NULL OR category_id = p_category_id)
      AND (p_status          IS NULL OR status       = p_status)
    GROUP BY customer_id;
$function$;
GRANT EXECUTE ON FUNCTION fn_customer_gross_profit_group_summary(uuid,uuid,date,date,uuid,uuid,uuid,uuid,text, uuid) TO authenticated;

DROP FUNCTION IF EXISTS fn_customer_gross_profit_totals(uuid,uuid,date,date,uuid,uuid,uuid,uuid,text);
CREATE OR REPLACE FUNCTION public.fn_customer_gross_profit_totals(p_client_id uuid, p_company_id uuid, p_doc_date_from date DEFAULT NULL::date, p_doc_date_to date DEFAULT NULL::date, p_customer_id uuid DEFAULT NULL::uuid, p_sales_person_id uuid DEFAULT NULL::uuid, p_location_id uuid DEFAULT NULL::uuid, p_category_id uuid DEFAULT NULL::uuid, p_status text DEFAULT NULL::text, p_location_group_id uuid DEFAULT NULL::uuid)
 RETURNS TABLE(final_amount numeric, cost_value numeric, gross_profit numeric, row_count bigint)
 LANGUAGE sql
 STABLE
AS $function$
    SELECT COALESCE(SUM(final_amount),0), COALESCE(SUM(cost_value),0), COALESCE(SUM(gross_profit),0), COUNT(*)
    FROM v_sales_gross_profit_lines
    WHERE client_id = p_client_id AND company_id = p_company_id
      AND (p_location_group_id IS NULL OR location_group_id = p_location_group_id)
      AND (p_doc_date_from   IS NULL OR doc_date >= p_doc_date_from)
      AND (p_doc_date_to     IS NULL OR doc_date <= p_doc_date_to)
      AND (p_customer_id     IS NULL OR customer_id = p_customer_id)
      AND (p_sales_person_id IS NULL OR sales_person_id = p_sales_person_id)
      AND (p_location_id     IS NULL OR location_id = p_location_id)
      AND (p_category_id     IS NULL OR category_id = p_category_id)
      AND (p_status          IS NULL OR status       = p_status);
$function$;
GRANT EXECUTE ON FUNCTION fn_customer_gross_profit_totals(uuid,uuid,date,date,uuid,uuid,uuid,uuid,text, uuid) TO authenticated;

DROP FUNCTION IF EXISTS fn_salesperson_performance_group_summary(uuid,uuid,date,date,uuid,uuid,uuid,text);
CREATE OR REPLACE FUNCTION public.fn_salesperson_performance_group_summary(p_client_id uuid, p_company_id uuid, p_doc_date_from date DEFAULT NULL::date, p_doc_date_to date DEFAULT NULL::date, p_sales_person_id uuid DEFAULT NULL::uuid, p_customer_id uuid DEFAULT NULL::uuid, p_location_id uuid DEFAULT NULL::uuid, p_status text DEFAULT NULL::text, p_location_group_id uuid DEFAULT NULL::uuid)
 RETURNS TABLE(sales_person_id uuid, sales_person_name text, invoice_count bigint, customer_count bigint, qty numeric, revenue numeric, cost_value numeric, gross_profit numeric, gross_profit_percent numeric, row_count bigint)
 LANGUAGE sql
 STABLE
AS $function$
    SELECT sales_person_id, MIN(sales_person_name), COUNT(DISTINCT invoice_no), COUNT(DISTINCT customer_id),
           COALESCE(SUM(base_qty), 0), COALESCE(SUM(final_amount), 0), COALESCE(SUM(cost_value), 0),
           COALESCE(SUM(gross_profit), 0),
           CASE WHEN SUM(final_amount) = 0 THEN NULL ELSE SUM(gross_profit) / SUM(final_amount) * 100 END,
           COUNT(*)
    FROM v_sales_gross_profit_lines
    WHERE client_id = p_client_id AND company_id = p_company_id
      AND (p_location_group_id IS NULL OR location_group_id = p_location_group_id)
      AND (p_doc_date_from   IS NULL OR doc_date >= p_doc_date_from)
      AND (p_doc_date_to     IS NULL OR doc_date <= p_doc_date_to)
      AND (p_sales_person_id IS NULL OR sales_person_id = p_sales_person_id)
      AND (p_customer_id     IS NULL OR customer_id = p_customer_id)
      AND (p_location_id     IS NULL OR location_id = p_location_id)
      AND (p_status          IS NULL OR status       = p_status)
    GROUP BY sales_person_id;
$function$;
GRANT EXECUTE ON FUNCTION fn_salesperson_performance_group_summary(uuid,uuid,date,date,uuid,uuid,uuid,text, uuid) TO authenticated;

DROP FUNCTION IF EXISTS fn_salesperson_performance_totals(uuid,uuid,date,date,uuid,uuid,uuid,text);
CREATE OR REPLACE FUNCTION public.fn_salesperson_performance_totals(p_client_id uuid, p_company_id uuid, p_doc_date_from date DEFAULT NULL::date, p_doc_date_to date DEFAULT NULL::date, p_sales_person_id uuid DEFAULT NULL::uuid, p_customer_id uuid DEFAULT NULL::uuid, p_location_id uuid DEFAULT NULL::uuid, p_status text DEFAULT NULL::text, p_location_group_id uuid DEFAULT NULL::uuid)
 RETURNS TABLE(final_amount numeric, cost_value numeric, gross_profit numeric, row_count bigint)
 LANGUAGE sql
 STABLE
AS $function$
    SELECT COALESCE(SUM(final_amount),0), COALESCE(SUM(cost_value),0), COALESCE(SUM(gross_profit),0), COUNT(*)
    FROM v_sales_gross_profit_lines
    WHERE client_id = p_client_id AND company_id = p_company_id
      AND (p_location_group_id IS NULL OR location_group_id = p_location_group_id)
      AND (p_doc_date_from   IS NULL OR doc_date >= p_doc_date_from)
      AND (p_doc_date_to     IS NULL OR doc_date <= p_doc_date_to)
      AND (p_sales_person_id IS NULL OR sales_person_id = p_sales_person_id)
      AND (p_customer_id     IS NULL OR customer_id = p_customer_id)
      AND (p_location_id     IS NULL OR location_id = p_location_id)
      AND (p_status          IS NULL OR status       = p_status);
$function$;
GRANT EXECUTE ON FUNCTION fn_salesperson_performance_totals(uuid,uuid,date,date,uuid,uuid,uuid,text, uuid) TO authenticated;

DO $$
DECLARE
    r RECORD;
BEGIN
    FOR r IN
        SELECT d.id AS report_id, d.client_id, d.company_id, f.sort_order AS loc_sort
        FROM ric_report_definitions d
        JOIN ric_report_filters f ON f.report_id = d.id AND f.filter_key = 'location_id'
        WHERE d.report_key IN ('ITEM_GROSS_PROFIT', 'INVOICE_GROSS_PROFIT', 'CUSTOMER_GROSS_PROFIT', 'SALESPERSON_PERFORMANCE')
          AND NOT EXISTS (SELECT 1 FROM ric_report_filters g WHERE g.report_id = d.id AND g.filter_key = 'location_group_id')
    LOOP
        UPDATE ric_report_filters SET sort_order = sort_order + 1
         WHERE report_id = r.report_id AND sort_order > r.loc_sort;
        INSERT INTO ric_report_filters
            (client_id, company_id, report_id, filter_key, label, filter_type, lookup_source, lookup_label_column,
             static_options, param_target, required, default_value, sort_order)
        VALUES
            (r.client_id, r.company_id, r.report_id, 'location_group_id', 'Location Group', 'DROPDOWN_LOOKUP',
             'v_location_groups_lookup', 'group_name', NULL, 'location_group_id', false, NULL, r.loc_sort + 1);
    END LOOP;
END $$;
