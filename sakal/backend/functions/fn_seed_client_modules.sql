-- ============================================================
-- fn_seed_client_modules
-- Seeds default ERP modules and master menus for a new company.
-- Safe to re-run: ON CONFLICT DO NOTHING for modules;
-- ON CONFLICT DO UPDATE backfills group columns on features.
-- Called automatically from fn_register_client.
-- ============================================================
-- Rewritten 2026-08-05 as part of the Settings/Masters reorg (migration
-- 128). Every module's own master data used to be dumped into Admin's
-- "Master Data" group; now Sales/Purchase/Inventory/Finance keep ONLY
-- Transactions + Reports, and ALL configuration/masters live under one
-- "Settings" area (module_code still 'AD', module_name now 'Settings') —
-- organized into System Setup, User Management, and one Masters group
-- per business module (Sales Masters/Purchase Masters/Inventory Masters/
-- Finance Masters).
--
-- This rewrite also reconciled against a real export of the live
-- ric_master_menus table (Current_master.csv, 2026-08-05), which
-- surfaced two real gaps this file alone could never have shown:
-- 1. NINE working screens (routes confirmed live in app_router.dart)
--    had been patched directly into Supabase and never added here at
--    all: AD-CNT (Country Setup), AD-DIV (Country Divisions), AD-CIT
--    (Cities), AD-PDT (Print Templates), AD-ACT (Accounting Setup),
--    AD-ULS (User Location Setup), AD-MST (Master Menu — the tool that
--    edits ric_master_menus itself), AD-PCS (Product Category Level
--    Setup), AD-PGS (Product Flag Types), FN-EX (Exchange Rates). All
--    added below.
-- 2. ~15 duplicate/stray rows had accumulated from iterative rebuilding
--    (same screen_name under 2+ different feature_codes) plus one real
--    bug: the live PR-PO pointed at /purchase/order-entry, a route that
--    no longer exists anywhere in app_router.dart (confirmed via grep —
--    zero matches) — fixed to /purchase/orders, the real list screen,
--    matching this app's Menu->List->Entry convention (entry screens are
--    never menu targets). None of that stray data is reproduced here —
--    migration 128 wipes ric_master_menus/ric_user_menus and reseeds
--    from this file alone, safe because the app is still pre-production
--    (one client, one company, one user, nothing to preserve).
-- ============================================================

create or replace function fn_seed_client_modules(
    p_client_id      uuid,
    p_company_id     uuid,
    p_admin_user_id  uuid default null
) returns void language plpgsql security definer as $$
declare
    v_ad uuid; v_sl uuid; v_pr uuid; v_in uuid; v_fn uuid; v_pos uuid;
begin
    -- --------------------------------------------------------
    -- Modules (SL=0, PR=1, IN=2, FN=3, AD=4) — work modules first, Settings
    -- last (2026-09-21 reorder, user-requested: "Sales Purchase Inventory
    -- Finance and Settings" for every tenant). AD's display name is
    -- 'Settings' — it still holds true system-wide config (System Setup,
    -- User Management) but is also home to every OTHER module's own
    -- Masters group.
    -- --------------------------------------------------------
    insert into ric_system_modules (client_id, company_id, module_code, module_name, serial_no)
    values
        (p_client_id, p_company_id, 'SL', 'Sales',      0),
        (p_client_id, p_company_id, 'PR', 'Purchase',   1),
        (p_client_id, p_company_id, 'IN', 'Inventory',  2),
        (p_client_id, p_company_id, 'FN', 'Finance',    3),
        (p_client_id, p_company_id, 'AD', 'Settings',   4),
        -- Point of Sale (added 2026-10-02, migration 205) — appended after
        -- Settings rather than renumbering the four work modules above,
        -- since those positions are already relied on by every existing
        -- tenant's own sidebar ordering.
        (p_client_id, p_company_id, 'POS', 'Point of Sale', 5)
    on conflict (client_id, company_id, module_code) do update
        set module_name = excluded.module_name, serial_no = excluded.serial_no;

    select id into v_ad from ric_system_modules where client_id = p_client_id and company_id = p_company_id and module_code = 'AD';
    select id into v_sl from ric_system_modules where client_id = p_client_id and company_id = p_company_id and module_code = 'SL';
    select id into v_pr from ric_system_modules where client_id = p_client_id and company_id = p_company_id and module_code = 'PR';
    select id into v_in from ric_system_modules where client_id = p_client_id and company_id = p_company_id and module_code = 'IN';
    select id into v_fn from ric_system_modules where client_id = p_client_id and company_id = p_company_id and module_code = 'FN';
    select id into v_pos from ric_system_modules where client_id = p_client_id and company_id = p_company_id and module_code = 'POS';

    -- --------------------------------------------------------
    -- AD / Settings — System Setup
    -- --------------------------------------------------------
    insert into ric_master_menus
        (client_id, company_id, module_id, feature_code, feature_name, screen_name,
         serial_no, group_code, group_name, group_serial_no,
         approve_allowed, copy_allowed, excel_upload_allowed)
    values
        (p_client_id, p_company_id, v_ad, 'AD-CMP',     'Company Setup',           '/setup/company',                0, 'AD-SETG', 'System Setup', 0, false, false, false),
        (p_client_id, p_company_id, v_ad, 'AD-LOC',     'Location Setup',          '/setup/locations',               1, 'AD-SETG', 'System Setup', 0, false, false, false),
        (p_client_id, p_company_id, v_ad, 'AD-CUR',     'Currency Setup',          '/setup/currencies',              2, 'AD-SETG', 'System Setup', 0, false, false, false),
        (p_client_id, p_company_id, v_ad, 'AD-PDC',     'Period Close',            '/setup/period-close',            3, 'AD-SETG', 'System Setup', 0, true,  false, false),
        (p_client_id, p_company_id, v_ad, 'AD-BDC',     'Backdated Entry Control', '/setup/backdated-entry-control', 4, 'AD-SETG', 'System Setup', 0, false, false, false),
        (p_client_id, p_company_id, v_ad, 'AD-QIS',     'Quick Invoice Setup',     '/setup/quick-invoice-setup',     5, 'AD-SETG', 'System Setup', 0, false, false, false),
        (p_client_id, p_company_id, v_ad, 'AD-CNT',     'Country Setup',           '/setup/countries',               6, 'AD-SETG', 'System Setup', 0, false, false, false),
        (p_client_id, p_company_id, v_ad, 'AD-DIV',     'Country Divisions',       '/setup/divisions',               7, 'AD-SETG', 'System Setup', 0, false, false, false),
        (p_client_id, p_company_id, v_ad, 'AD-CIT',     'Cities',                  '/setup/cities',                  8, 'AD-SETG', 'System Setup', 0, false, false, false),
        (p_client_id, p_company_id, v_ad, 'AD-PDT',     'Print Templates',         '/setup/print-templates',         9, 'AD-SETG', 'System Setup', 0, false, true,  false),
        (p_client_id, p_company_id, v_ad, 'AD-ACT',     'Accounting Setup',        '/setup/accounting',              10, 'AD-SETG', 'System Setup', 0, false, false, false),
        (p_client_id, p_company_id, v_ad, 'MST-CMN',    'Common Masters',          '/master/common-masters',         11, 'AD-SETG', 'System Setup', 0, false, false, false),
        (p_client_id, p_company_id, v_ad, 'AD-PAYTERM', 'Payment Terms',           '/master/payment-terms',          12, 'AD-SETG', 'System Setup', 0, false, false, false)
    on conflict (client_id, company_id, feature_code) do update
        set module_id       = excluded.module_id,
            feature_name    = excluded.feature_name,
            screen_name     = excluded.screen_name,
            serial_no       = excluded.serial_no,
            group_code      = excluded.group_code,
            group_name      = excluded.group_name,
            group_serial_no = excluded.group_serial_no;

    -- --------------------------------------------------------
    -- AD / Settings — User Management
    -- --------------------------------------------------------
    insert into ric_master_menus
        (client_id, company_id, module_id, feature_code, feature_name, screen_name,
         serial_no, group_code, group_name, group_serial_no,
         approve_allowed, copy_allowed, excel_upload_allowed)
    values
        (p_client_id, p_company_id, v_ad, 'AD-USR', 'User Management',     '/setup/users',                 0, 'AD-USMG', 'User Management', 1, false, false, false),
        (p_client_id, p_company_id, v_ad, 'AD-PRM', 'User Permissions',    '/setup/permissions',            1, 'AD-USMG', 'User Management', 1, false, false, false),
        (p_client_id, p_company_id, v_ad, 'AD-ULS', 'User Location Setup', '/setup/user-location-access',   2, 'AD-USMG', 'User Management', 1, false, false, false),
        (p_client_id, p_company_id, v_ad, 'AD-MST', 'Master Menu',         '/setup/master-menu',            3, 'AD-USMG', 'User Management', 1, false, true,  false)
    on conflict (client_id, company_id, feature_code) do update
        set module_id       = excluded.module_id,
            feature_name    = excluded.feature_name,
            screen_name     = excluded.screen_name,
            serial_no       = excluded.serial_no,
            group_code      = excluded.group_code,
            group_name      = excluded.group_name,
            group_serial_no = excluded.group_serial_no;

    -- --------------------------------------------------------
    -- AD / Settings — Sales Masters
    -- --------------------------------------------------------
    insert into ric_master_menus
        (client_id, company_id, module_id, feature_code, feature_name, screen_name,
         serial_no, group_code, group_name, group_serial_no,
         approve_allowed, copy_allowed, excel_upload_allowed)
    values
        (p_client_id, p_company_id, v_ad, 'MST-CUST', 'Customer Master',   '/master/customers',        0, 'SL-MST', 'Sales Masters', 2, false, false, false),
        (p_client_id, p_company_id, v_ad, 'SL-PRC',   'Price Master',      '/sales/price-master',      1, 'SL-MST', 'Sales Masters', 2, true,  false, false),
        (p_client_id, p_company_id, v_ad, 'SL-EXE',   'Sales Executives',  '/sales/sales-executives',  2, 'SL-MST', 'Sales Masters', 2, false, false, false)
    on conflict (client_id, company_id, feature_code) do update
        set module_id       = excluded.module_id,
            feature_name    = excluded.feature_name,
            screen_name     = excluded.screen_name,
            serial_no       = excluded.serial_no,
            group_code      = excluded.group_code,
            group_name      = excluded.group_name,
            group_serial_no = excluded.group_serial_no;

    -- --------------------------------------------------------
    -- AD / Settings — Purchase Masters
    -- --------------------------------------------------------
    insert into ric_master_menus
        (client_id, company_id, module_id, feature_code, feature_name, screen_name,
         serial_no, group_code, group_name, group_serial_no,
         approve_allowed, copy_allowed, excel_upload_allowed)
    values
        (p_client_id, p_company_id, v_ad, 'MST-SUPP', 'Supplier Master', '/master/suppliers', 0, 'PR-MST', 'Purchase Masters', 3, false, false, false)
    on conflict (client_id, company_id, feature_code) do update
        set module_id       = excluded.module_id,
            feature_name    = excluded.feature_name,
            screen_name     = excluded.screen_name,
            serial_no       = excluded.serial_no,
            group_code      = excluded.group_code,
            group_name      = excluded.group_name,
            group_serial_no = excluded.group_serial_no;

    -- --------------------------------------------------------
    -- AD / Settings — Inventory Masters
    -- --------------------------------------------------------
    insert into ric_master_menus
        (client_id, company_id, module_id, feature_code, feature_name, screen_name,
         serial_no, group_code, group_name, group_serial_no,
         approve_allowed, copy_allowed, excel_upload_allowed)
    values
        (p_client_id, p_company_id, v_ad, 'MST-PRD', 'Product Master',                '/master/products',                         0, 'IN-MST', 'Inventory Masters', 4, false, false, false),
        (p_client_id, p_company_id, v_ad, 'MST-ITC', 'Item Categories',               '/master/item-categories',                  1, 'IN-MST', 'Inventory Masters', 4, false, false, false),
        (p_client_id, p_company_id, v_ad, 'AD-PCS',  'Product Category Level Setup',  '/setup/category-levels',                   2, 'IN-MST', 'Inventory Masters', 4, false, false, false),
        (p_client_id, p_company_id, v_ad, 'AD-PGS',  'Product Flag Types',            '/setup/product-flag-types',                3, 'IN-MST', 'Inventory Masters', 4, false, false, false),
        (p_client_id, p_company_id, v_ad, 'IN-DCA',  'Consumption Area Setup',        '/inventory/department-consumption-areas',  4, 'IN-MST', 'Inventory Masters', 4, false, false, false),
        (p_client_id, p_company_id, v_ad, 'MST-BUP', 'Bulk Upload Products',          '/master/bulk-upload-products',             5, 'IN-MST', 'Inventory Masters', 4, false, false, true)
    on conflict (client_id, company_id, feature_code) do update
        set module_id       = excluded.module_id,
            feature_name    = excluded.feature_name,
            screen_name     = excluded.screen_name,
            serial_no       = excluded.serial_no,
            group_code      = excluded.group_code,
            group_name      = excluded.group_name,
            group_serial_no = excluded.group_serial_no;

    -- --------------------------------------------------------
    -- AD / Settings — Finance Masters
    -- --------------------------------------------------------
    insert into ric_master_menus
        (client_id, company_id, module_id, feature_code, feature_name, screen_name,
         serial_no, group_code, group_name, group_serial_no,
         approve_allowed, copy_allowed, excel_upload_allowed)
    values
        (p_client_id, p_company_id, v_ad, 'MST-COA', 'Chart of Accounts',   '/master/accounts',            0, 'FN-MST', 'Finance Masters', 5, false, false, false),
        (p_client_id, p_company_id, v_ad, 'MST-TAX', 'Tax Master',          '/master/tax-master',          1, 'FN-MST', 'Finance Masters', 5, false, false, false),
        (p_client_id, p_company_id, v_ad, 'MST-TXG', 'Tax Groups',          '/master/tax-groups',          2, 'FN-MST', 'Finance Masters', 5, false, false, false),
        (p_client_id, p_company_id, v_ad, 'MST-ALS', 'Account Link Setup',  '/master/account-link-setup',  3, 'FN-MST', 'Finance Masters', 5, false, false, false),
        (p_client_id, p_company_id, v_ad, 'MST-IAL', 'Item Account Links',  '/master/item-account-links',  4, 'FN-MST', 'Finance Masters', 5, false, false, false),
        (p_client_id, p_company_id, v_ad, 'MST-CHG', 'Additional Charges',  '/master/additional-charges',  5, 'FN-MST', 'Finance Masters', 5, false, false, false),
        (p_client_id, p_company_id, v_ad, 'FN-EX',   'Exchange Rates',      '/finance/exchange-rates',     6, 'FN-MST', 'Finance Masters', 5, false, false, false),
        (p_client_id, p_company_id, v_ad, 'MST-OB',  'Opening Balance',     '/master/opening-balances',    7, 'FN-MST', 'Finance Masters', 5, false, false, true),
        (p_client_id, p_company_id, v_ad, 'MST-COAI','Chart of Accounts Import', '/master/coa-import',     8, 'FN-MST', 'Finance Masters', 5, false, false, true),
        (p_client_id, p_company_id, v_ad, 'MST-RPT-PRD', 'Item / Product Master Report',       '/reports/PRODUCT_MASTER_REPORT',          1,  'MST-RPT', 'Master Reports', 6, false, false, false),
        (p_client_id, p_company_id, v_ad, 'MST-RPT-CUS', 'Customer Master Report',             '/reports/CUSTOMER_MASTER_REPORT',         2,  'MST-RPT', 'Master Reports', 6, false, false, false),
        (p_client_id, p_company_id, v_ad, 'MST-RPT-SUP', 'Supplier Master Report',             '/reports/SUPPLIER_MASTER_REPORT',         3,  'MST-RPT', 'Master Reports', 6, false, false, false),
        (p_client_id, p_company_id, v_ad, 'MST-RPT-COA', 'Chart of Accounts Report',           '/reports/CHART_OF_ACCOUNTS_REPORT',       4,  'MST-RPT', 'Master Reports', 6, false, false, false),
        (p_client_id, p_company_id, v_ad, 'MST-RPT-GRP', 'Chart of Groups Report',             '/reports/CHART_OF_GROUPS_REPORT',         5,  'MST-RPT', 'Master Reports', 6, false, false, false),
        (p_client_id, p_company_id, v_ad, 'MST-RPT-ITC', 'Item Category Master Report',        '/reports/ITEM_CATEGORY_MASTER_REPORT',    6,  'MST-RPT', 'Master Reports', 6, false, false, false),
        (p_client_id, p_company_id, v_ad, 'MST-RPT-CMN', 'Common Masters Report',              '/reports/COMMON_MASTERS_REPORT',          7,  'MST-RPT', 'Master Reports', 6, false, false, false),
        (p_client_id, p_company_id, v_ad, 'MST-RPT-TAX', 'Tax Master Report',                  '/reports/TAX_MASTER_REPORT',              8,  'MST-RPT', 'Master Reports', 6, false, false, false),
        (p_client_id, p_company_id, v_ad, 'MST-RPT-TXG', 'Tax Group Master Report',            '/reports/TAX_GROUP_MASTER_REPORT',        9,  'MST-RPT', 'Master Reports', 6, false, false, false),
        (p_client_id, p_company_id, v_ad, 'MST-RPT-PYT', 'Payment Terms Master Report',        '/reports/PAYMENT_TERMS_MASTER_REPORT',    10, 'MST-RPT', 'Master Reports', 6, false, false, false),
        (p_client_id, p_company_id, v_ad, 'MST-RPT-SEX', 'Sales Executives Master Report',     '/reports/SALES_EXECUTIVES_MASTER_REPORT', 11, 'MST-RPT', 'Master Reports', 6, false, false, false),
        (p_client_id, p_company_id, v_ad, 'MST-RPT-CHG', 'Additional Charges Master Report',   '/reports/ADDITIONAL_CHARGES_MASTER_REPORT', 12, 'MST-RPT', 'Master Reports', 6, false, false, false),
        (p_client_id, p_company_id, v_ad, 'MST-RPT-PRC', 'Price List Report',                  '/reports/PRICE_LIST_REPORT',              13, 'MST-RPT', 'Master Reports', 6, false, false, false)
    on conflict (client_id, company_id, feature_code) do update
        set module_id       = excluded.module_id,
            feature_name    = excluded.feature_name,
            screen_name     = excluded.screen_name,
            serial_no       = excluded.serial_no,
            group_code      = excluded.group_code,
            group_name      = excluded.group_name,
            group_serial_no = excluded.group_serial_no;

    -- --------------------------------------------------------
    -- SL — Sales (Transactions + Reports only — masters moved to Settings)
    -- --------------------------------------------------------
    insert into ric_master_menus
        (client_id, company_id, module_id, feature_code, feature_name, screen_name,
         serial_no, group_code, group_name, group_serial_no,
         approve_allowed, copy_allowed, excel_upload_allowed)
    values
        (p_client_id, p_company_id, v_sl, 'SL-QUO', 'Sales Quotation',    '/sales/quotations',        0, 'SL-TXN', 'Transactions', 0, true,  true,  false),
        (p_client_id, p_company_id, v_sl, 'SL-SO',  'Sales Order',        '/sales/orders',            1, 'SL-TXN', 'Transactions', 0, true,  true,  false),
        (p_client_id, p_company_id, v_sl, 'SL-INV', 'Sales Invoice',      '/sales/invoices',          2, 'SL-TXN', 'Transactions', 0, true,  true,  false),
        (p_client_id, p_company_id, v_sl, 'SL-INR', 'Pending Approvals',  '/sales/pending-approvals', 3, 'SL-TXN', 'Transactions', 0, true,  false, false),
        (p_client_id, p_company_id, v_sl, 'SL-RET', 'Sales Return',       '/sales/returns',           4, 'SL-TXN', 'Transactions', 0, true,  false, false),
        (p_client_id, p_company_id, v_sl, 'SL-DEL', 'Sales Delivery',     '/sales/deliveries',        5, 'SL-TXN', 'Transactions', 0, true,  false, false),
        (p_client_id, p_company_id, v_sl, 'SL-RCP', 'Cash Receipt',       '/sales/receipts',          6, 'SL-TXN', 'Transactions', 0, true,  false, false),
        (p_client_id, p_company_id, v_sl, 'SL-CINV', 'Credit Sales Invoice', '/sales/credit-invoices', 7, 'SL-TXN', 'Transactions', 0, true,  false, false),
        (p_client_id, p_company_id, v_sl, 'SL-RPT-REG', 'Sales Register', '/reports/SALES_REGISTER',  0, 'SL-RPT', 'Reports',      1, false, false, false),
        (p_client_id, p_company_id, v_sl, 'SL-RPT-IGP', 'Item-wise Gross Profit', '/reports/ITEM_GROSS_PROFIT', 2, 'SL-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_sl, 'SL-RPT-VGP', 'Invoice-wise Gross Profit', '/reports/INVOICE_GROSS_PROFIT', 3, 'SL-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_sl, 'SL-RPT-CGP', 'Customer-wise Gross Profit', '/reports/CUSTOMER_GROSS_PROFIT', 4, 'SL-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_sl, 'SL-RPT-SPP', 'Salesperson-wise Performance', '/reports/SALESPERSON_PERFORMANCE', 5, 'SL-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_sl, 'SL-RPT-RET', 'Sales Return Register', '/reports/SALES_RETURN_REGISTER', 6, 'SL-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_sl, 'SL-RPT-SQR', 'Sales Quotation Register', '/reports/SALES_QUOTATION_REGISTER', 7, 'SL-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_sl, 'SL-RPT-SOR', 'Sales Order Register', '/reports/SALES_ORDER_REGISTER', 8, 'SL-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_sl, 'SL-RPT-QCA', 'Quotation Conversion Analysis', '/reports/QUOTATION_CONVERSION_ANALYSIS', 9, 'SL-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_sl, 'SL-RPT-OSO', 'Open Sales Orders', '/reports/OPEN_SALES_ORDERS', 10, 'SL-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_sl, 'SL-RPT-SDR', 'Sales Delivery Register', '/reports/SALES_DELIVERY_REGISTER', 11, 'SL-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_sl, 'SL-RPT-PDL', 'Pending Deliveries', '/reports/PENDING_DELIVERIES', 12, 'SL-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_sl, 'SL-RPT-CRR', 'Cash Receipt / Collections Register', '/reports/CASH_RECEIPT_REGISTER', 13, 'SL-RPT', 'Reports', 1, false, false, false)
    on conflict (client_id, company_id, feature_code) do update
        set module_id       = excluded.module_id,
            feature_name    = excluded.feature_name,
            screen_name     = excluded.screen_name,
            serial_no       = excluded.serial_no,
            group_code      = excluded.group_code,
            group_name      = excluded.group_name,
            group_serial_no = excluded.group_serial_no;

    -- --------------------------------------------------------
    -- PR — Purchase (Transactions only — Supplier Master moved to Settings)
    -- PR-PO's screen_name fixed to /purchase/orders (the real list
    -- screen) — the live DB had it pointing at /purchase/order-entry,
    -- a route confirmed no longer present anywhere in app_router.dart.
    -- --------------------------------------------------------
    insert into ric_master_menus
        (client_id, company_id, module_id, feature_code, feature_name, screen_name,
         serial_no, group_code, group_name, group_serial_no,
         approve_allowed, copy_allowed, excel_upload_allowed)
    values
        (p_client_id, p_company_id, v_pr, 'PR-PO',  'Purchase Order',   '/purchase/orders',   0, 'PR-TXN', 'Transactions', 0, true,  true,  false),
        (p_client_id, p_company_id, v_pr, 'PR-GRN', 'Goods Receipt',    '/purchase/grn',      1, 'PR-TXN', 'Transactions', 0, true,  false, false),
        (p_client_id, p_company_id, v_pr, 'PR-INV', 'Purchase Invoice', '/purchase/invoices', 2, 'PR-TXN', 'Transactions', 0, true,  false, false),
        (p_client_id, p_company_id, v_pr, 'PR-RET', 'Purchase Return',  '/purchase/returns',  3, 'PR-TXN', 'Transactions', 0, true,  false, false),
        (p_client_id, p_company_id, v_pr, 'PR-RPT-POR', 'Purchase Order Register', '/reports/PURCHASE_ORDER_REGISTER', 1, 'PR-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_pr, 'PR-RPT-PPO', 'Pending Purchase Orders', '/reports/PENDING_PURCHASE_ORDERS', 2, 'PR-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_pr, 'PR-RPT-GRN', 'GRN Register', '/reports/GRN_REGISTER', 3, 'PR-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_pr, 'PR-RPT-GPB', 'GRN Pending to Bill', '/reports/GRN_PENDING_TO_BILL', 4, 'PR-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_pr, 'PR-RPT-PIR', 'Purchase Invoice Register', '/reports/PURCHASE_INVOICE_REGISTER', 5, 'PR-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_pr, 'PR-RPT-PRR', 'Purchase Return Register', '/reports/PURCHASE_RETURN_REGISTER', 6, 'PR-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_pr, 'PR-RPT-CHG', 'Purchase Charges Register', '/reports/PURCHASE_CHARGES_REGISTER', 7, 'PR-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_pr, 'PR-RPT-SUP', 'Supplier-wise Purchase Analysis', '/reports/SUPPLIER_PURCHASE_ANALYSIS', 8, 'PR-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_pr, 'PR-RPT-ITM', 'Item-wise Purchase History', '/reports/ITEM_PURCHASE_HISTORY', 9, 'PR-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_pr, 'PR-RPT-ROR', 'Reorder / Replenishment', '/reports/REORDER_REPLENISHMENT', 10, 'PR-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_pr, 'PR-RPT-OTD', 'Vendor On-Time Delivery', '/reports/VENDOR_ON_TIME_DELIVERY', 11, 'PR-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_pr, 'PR-RPT-PPV', 'Purchase Price Variance', '/reports/PURCHASE_PRICE_VARIANCE', 12, 'PR-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_pr, 'PR-RPT-TAX', 'Purchase Tax Summary', '/reports/PURCHASE_TAX_SUMMARY', 13, 'PR-RPT', 'Reports', 1, false, false, false)
    on conflict (client_id, company_id, feature_code) do update
        set module_id       = excluded.module_id,
            feature_name    = excluded.feature_name,
            screen_name     = excluded.screen_name,
            serial_no       = excluded.serial_no,
            group_code      = excluded.group_code,
            group_name      = excluded.group_name,
            group_serial_no = excluded.group_serial_no;

    -- --------------------------------------------------------
    -- IN — Inventory (Transactions + Reports only — masters moved to
    -- Settings). Group renamed from "Operations" to "Transactions" for
    -- naming consistency with every other module.
    -- --------------------------------------------------------
    insert into ric_master_menus
        (client_id, company_id, module_id, feature_code, feature_name, screen_name,
         serial_no, group_code, group_name, group_serial_no,
         approve_allowed, copy_allowed, excel_upload_allowed)
    values
        (p_client_id, p_company_id, v_in, 'IN-TRF', 'Stock Transfer',         '/inventory/transfers',                1, 'IN-OPS', 'Transactions', 0, true,  false, false),
        (p_client_id, p_company_id, v_in, 'IN-ADJ', 'Stock Adjustment',       '/inventory/adjustments',              2, 'IN-OPS', 'Transactions', 0, true,  false, false),
        (p_client_id, p_company_id, v_in, 'IN-MRQ', 'Material Requisition',   '/inventory/requisitions',             3, 'IN-OPS', 'Transactions', 0, true,  false, false),
        (p_client_id, p_company_id, v_in, 'IN-MIS', 'Material Issue',         '/inventory/material-issue',           4, 'IN-OPS', 'Transactions', 0, true,  false, false),
        (p_client_id, p_company_id, v_in, 'IN-STR', 'Stock Transfer Request', '/inventory/stock-transfer-requests',  5, 'IN-OPS', 'Transactions', 0, true,  false, false),
        (p_client_id, p_company_id, v_in, 'IN-SRC', 'Stock Receipt',          '/inventory/stock-receipts',           6, 'IN-OPS', 'Transactions', 0, true,  false, false),
        (p_client_id, p_company_id, v_in, 'IN-OPN', 'Opening Stock',          '/inventory/opening-stock',            7, 'IN-OPS', 'Transactions', 0, true,  false, true),
        (p_client_id, p_company_id, v_in, 'IN-CNT', 'Stock Count',            '/inventory/stock-count',              8, 'IN-OPS', 'Transactions', 0, true,  false, false),
        (p_client_id, p_company_id, v_in, 'IN-CNR', 'Stock Count Review',     '/inventory/stock-count-review',       9, 'IN-OPS', 'Transactions', 0, true,  false, false),
        (p_client_id, p_company_id, v_in, 'IN-RPT-SBM', 'Stock Balance by Location', '/reports/STOCK_BALANCE_MATRIX', 0, 'IN-RPT', 'Reports',     1, false, false, false),
        (p_client_id, p_company_id, v_in, 'IN-RPT-SVL', 'Stock Value by Location',   '/reports/STOCK_VALUE_BY_LOCATION', 1, 'IN-RPT', 'Reports',  1, false, false, false),
        (p_client_id, p_company_id, v_in, 'IN-RPT-SDT', 'Stock Details',             '/reports/STOCK_DETAILS',           2, 'IN-RPT', 'Reports',  1, false, false, false),
        (p_client_id, p_company_id, v_in, 'IN-RPT-SDL', 'Stock Ledger',              '/reports/STOCK_LEDGER',             3, 'IN-RPT', 'Reports',  1, false, false, false),
        (p_client_id, p_company_id, v_in, 'IN-RPT-STR', 'Stock Transfer Register',   '/reports/STOCK_TRANSFER_REGISTER',  4, 'IN-RPT', 'Reports',  1, false, false, false),
        (p_client_id, p_company_id, v_in, 'IN-RPT-STP', 'Pending Transfer to Receive','/reports/STOCK_TRANSFER_PENDING_RECEIPT', 5, 'IN-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_in, 'IN-RPT-SRR', 'Stock Receipt Register',    '/reports/STOCK_RECEIPT_REGISTER',   6, 'IN-RPT', 'Reports',  1, false, false, false),
        (p_client_id, p_company_id, v_in, 'IN-RPT-SAD', 'Stock Adjustment Register', '/reports/STOCK_ADJUSTMENT_REGISTER', 7, 'IN-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_in, 'IN-RPT-SAV', 'Stock Adjustment Register (with Value)', '/reports/STOCK_ADJUSTMENT_REGISTER_VALUE', 8, 'IN-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_in, 'IN-RPT-MRQ', 'Material Requisition Register', '/reports/MATERIAL_REQUISITION_REGISTER', 9, 'IN-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_in, 'IN-RPT-MIS', 'Material Issue Register',       '/reports/MATERIAL_ISSUE_REGISTER',       10, 'IN-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_in, 'IN-RPT-SCW', 'Stock Count Worksheet Register', '/reports/STOCK_COUNT_WORKSHEET_REGISTER', 11, 'IN-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_in, 'IN-RPT-SCV', 'Stock Count Variance Report',    '/reports/STOCK_COUNT_VARIANCE_REPORT',    12, 'IN-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_in, 'IN-RPT-SCV-V', 'Stock Count Variance Report (with Value)', '/reports/STOCK_COUNT_VARIANCE_REPORT_VALUE', 13, 'IN-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_in, 'IN-RPT-PMA', 'Product Movement Analysis', '/reports/PRODUCT_MOVEMENT_ANALYSIS', 14, 'IN-RPT', 'Reports', 1, false, false, false)
    on conflict (client_id, company_id, feature_code) do update
        set module_id       = excluded.module_id,
            feature_name    = excluded.feature_name,
            screen_name     = excluded.screen_name,
            serial_no       = excluded.serial_no,
            group_code      = excluded.group_code,
            group_name      = excluded.group_name,
            group_serial_no = excluded.group_serial_no;

    -- --------------------------------------------------------
    -- FN — Finance (Transactions + Reports only — masters moved to Settings)
    -- --------------------------------------------------------
    insert into ric_master_menus
        (client_id, company_id, module_id, feature_code, feature_name, screen_name,
         serial_no, group_code, group_name, group_serial_no,
         approve_allowed, copy_allowed, excel_upload_allowed)
    values
        (p_client_id, p_company_id, v_fn, 'FN-JRN', 'Journal Entry',            '/finance/journal',            0, 'FN-TXN', 'Transactions', 0, true,  false, false),
        (p_client_id, p_company_id, v_fn, 'FN-CTR', 'Contra Voucher',           '/finance/contra',             1, 'FN-TXN', 'Transactions', 0, true,  false, false),
        (p_client_id, p_company_id, v_fn, 'FN-EXP', 'Expense Voucher',          '/finance/expense-vouchers',   2, 'FN-TXN', 'Transactions', 0, true,  false, false),
        (p_client_id, p_company_id, v_fn, 'FN-PRV', 'Payment/Receipt Voucher',  '/finance/voucher-list',       4, 'FN-TXN', 'Transactions', 0, true,  false, false),
        (p_client_id, p_company_id, v_fn, 'FN-CSHT', 'Cash Transfer',           '/finance/cash-transfers',     5, 'FN-TXN', 'Transactions', 0, true,  false, false),
        (p_client_id, p_company_id, v_fn, 'FN-CSHR', 'Cash Transfer Receipt',   '/finance/cash-transfer-receipts', 6, 'FN-TXN', 'Transactions', 0, true,  false, false),
        -- Real bug found live 2026-09-13: migration 135 repointed FN-TRB's
        -- screen_name from the dead '/finance/trial-balance' route to the
        -- real '/reports/TRIAL_BALANCE' registry route, but only via a
        -- one-time UPDATE against companies that existed at the time --
        -- this seed function's own hardcoded value was never updated to
        -- match, so every company registered since then (including the QA
        -- Automation tenant) got the dead route baked in on day one.
        (p_client_id, p_company_id, v_fn, 'FN-TRB', 'Trial Balance',            '/reports/TRIAL_BALANCE',      0, 'FN-RPT', 'Reports',      1, false, false, false),
        (p_client_id, p_company_id, v_fn, 'FN-PNL', 'Profit & Loss',            '/reports/PROFIT_LOSS_SUMMARY', 1, 'FN-RPT', 'Reports',     1, false, false, false),
        (p_client_id, p_company_id, v_fn, 'FN-BSH', 'Balance Sheet',            '/reports/BALANCE_SHEET_SUMMARY', 2, 'FN-RPT', 'Reports',  1, false, false, false),
        (p_client_id, p_company_id, v_fn, 'FN-RPT-PBR', 'Pending Bills Register',      '/reports/PENDING_BILLS_REGISTER',      3, 'FN-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_fn, 'FN-RPT-PBG', 'Pending Bills by Customer',   '/reports/PENDING_BILLS_BY_CUSTOMER',   4, 'FN-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_fn, 'FN-RPT-LDG', 'Account Ledger',              '/reports/ACCOUNT_LEDGER',              5, 'FN-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_fn, 'FN-RPT-CAG', 'Customer Ageing',             '/reports/CUSTOMER_AGEING',             7, 'FN-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_fn, 'FN-RPT-SAG', 'Supplier Ageing',             '/reports/SUPPLIER_AGEING',             8, 'FN-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_fn, 'FN-RPT-PBS', 'Pending Bills by Supplier',   '/reports/PENDING_BILLS_BY_SUPPLIER',   9, 'FN-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_fn, 'FN-RPT-EXR', 'Expense Report',              '/reports/EXPENSE_REPORT_MATRIX',       10, 'FN-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_fn, 'FN-RPT-PNL', 'Profit & Loss Account Detail', '/reports/PROFIT_LOSS_DETAIL',          11, 'FN-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_fn, 'FN-RPT-BSD', 'Balance Sheet Account Detail', '/reports/BALANCE_SHEET_DETAIL',        12, 'FN-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_fn, 'FN-RPT-CFS', 'Cash Flow Summary',            '/reports/CASH_FLOW_SUMMARY',           13, 'FN-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_fn, 'FN-RPT-CFD', 'Cash Flow Account Detail',      '/reports/CASH_FLOW_DETAIL',            14, 'FN-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_fn, 'FN-RPT-DBK', 'Day Book / Voucher Register',   '/reports/DAY_BOOK_REGISTER',            15, 'FN-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_fn, 'FN-RPT-CHQ', 'Cheque Register',               '/reports/CHEQUE_REGISTER',              16, 'FN-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_fn, 'FN-RPT-VAT', 'VAT / Tax Return Summary',      '/reports/VAT_TAX_RETURN_SUMMARY',       17, 'FN-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_fn, 'FN-RPT-WHT', 'Withholding Tax Summary',       '/reports/WITHHOLDING_TAX_SUMMARY',      18, 'FN-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_fn, 'FN-RPT-RAT', 'Financial Ratio Analysis',      '/reports/FINANCIAL_RATIO_ANALYSIS',     19, 'FN-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_fn, 'FN-RPT-CBP', 'Cash & Bank Position Summary',  '/reports/CASH_BANK_POSITION_SUMMARY',   20, 'FN-RPT', 'Reports', 1, false, false, false),
        (p_client_id, p_company_id, v_fn, 'FN-BSF', 'Bank Statement Format Master',      '/finance/bank-statement-formats',       0, 'FN-BRC', 'Bank Reconciliation', 9, false, false, false),
        (p_client_id, p_company_id, v_fn, 'FN-BAC', 'Bank Accounts',                     '/finance/bank-accounts',                1, 'FN-BRC', 'Bank Reconciliation', 9, false, false, false),
        (p_client_id, p_company_id, v_fn, 'FN-BST', 'Bank Statement Upload & Review',    '/finance/bank-statements',              2, 'FN-BRC', 'Bank Reconciliation', 9, true,  false, false),
        (p_client_id, p_company_id, v_fn, 'FN-BRM', 'Bank Reconciliation Matching',      '/finance/bank-reconciliation',          3, 'FN-BRC', 'Bank Reconciliation', 9, true,  false, false),
        (p_client_id, p_company_id, v_fn, 'FN-RPT-BRS', 'Bank Reconciliation Statement', '/reports/BANK_RECONCILIATION_STATEMENT', 21, 'FN-RPT', 'Reports', 1, false, false, false)
    on conflict (client_id, company_id, feature_code) do update
        set module_id       = excluded.module_id,
            feature_name    = excluded.feature_name,
            screen_name     = excluded.screen_name,
            serial_no       = excluded.serial_no,
            group_code      = excluded.group_code,
            group_name      = excluded.group_name,
            group_serial_no = excluded.group_serial_no;

    -- --------------------------------------------------------
    -- POS — Point of Sale (added 2026-10-02, migration 205). Mirrors that
    -- migration's own seed exactly (same feature_codes/screen_names/
    -- group layout) so a tenant registered today gets the identical menu
    -- an existing tenant was backfilled with — see docs/pos/ for the
    -- full design.
    -- --------------------------------------------------------
    insert into ric_master_menus
        (client_id, company_id, module_id, feature_code, feature_name, screen_name,
         serial_no, group_code, group_name, group_serial_no,
         approve_allowed, copy_allowed, excel_upload_allowed)
    values
        (p_client_id, p_company_id, v_pos, 'POS-SALE',      'New Sale',               '/pos/sale',        1, 'POS-OPS',   'Point of Sale', 1, false, false, false),
        (p_client_id, p_company_id, v_pos, 'POS-HOLD',      'Held Sales',             '/pos/hold',        2, 'POS-OPS',   'Point of Sale', 1, false, false, false),
        (p_client_id, p_company_id, v_pos, 'POS-RETURN',    'POS Return',             '/pos/return',      3, 'POS-OPS',   'Point of Sale', 1, true,  false, false),
        (p_client_id, p_company_id, v_pos, 'POS-PRICECHK',  'Price Check',            '/pos/price-check', 4, 'POS-OPS',   'Point of Sale', 1, false, false, false),
        (p_client_id, p_company_id, v_pos, 'POS-SHIFT',     'Shift & Cash',           '/pos/shift',       5, 'POS-OPS',   'Point of Sale', 1, true,  false, false),
        (p_client_id, p_company_id, v_pos, 'POS-PAYOUT',    'Cash In/Out/Payout',     '/pos/payout',      6, 'POS-OPS',   'Point of Sale', 1, true,  false, false),
        (p_client_id, p_company_id, v_pos, 'POS-APPROVALS', 'Manager Review',         '/pos/approvals',   7, 'POS-OPS',   'Point of Sale', 1, false, false, false),
        -- Not a separate screen — a sub-permission checked within
        -- POS-RETURN itself (screen_name is NOT NULL on ric_master_menus).
        (p_client_id, p_company_id, v_pos, 'SL-RET-NOREF',  'Return Without Receipt', '/pos/return',      8, 'POS-OPS',   'Point of Sale', 1, true,  false, false),
        (p_client_id, p_company_id, v_pos, 'POS-SETUP',     'POS Setup',              '/pos/admin',       1, 'POS-SETUP', 'POS Setup',     2, false, false, false),
        (p_client_id, p_company_id, v_pos, 'POS-REPORTS',   'POS Reports',            '/pos/reports',     2, 'POS-SETUP', 'POS Setup',     2, false, false, false)
    on conflict (client_id, company_id, feature_code) do update
        set module_id       = excluded.module_id,
            feature_name    = excluded.feature_name,
            screen_name     = excluded.screen_name,
            serial_no       = excluded.serial_no,
            group_code      = excluded.group_code,
            group_name      = excluded.group_name,
            group_serial_no = excluded.group_serial_no;

    -- --------------------------------------------------------
    -- Grant full admin access to first user (if provided)
    -- --------------------------------------------------------
    if p_admin_user_id is not null then
        perform fn_grant_admin_access(p_admin_user_id, p_client_id, p_company_id);
    end if;
end;
$$;
