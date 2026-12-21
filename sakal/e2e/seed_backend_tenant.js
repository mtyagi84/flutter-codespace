// Registers the dedicated tenant the backend-RPC test suite (test/backend/)
// runs against, replacing "QA Automation Co" (SK-65503, purged 2026-12-21).
//
// Registration goes through the same RPCs the Registration screen calls
// (fn_register_client + fn_complete_accounting_setup, INDIAN chart — the
// suite looks accounts up by INDIAN codes such as 5210/5230/4110). On top:
//   * Company: INTER_ENTITY, inter-entity transfers posted as a sale
//     (INVOICE), barcodes enabled.
//   * Two location groups, each its own entity with customer/supplier bridge
//     accounts and inter-entity Sales/COGS accounts:
//       STORE — "Main Store" (the suite's QA_LOCATION_ID)
//       SHOPA — "Shop A"
//     plus "QA Warehouse 2" in STORE (same-book transfer partner).
//   * Cash In Hand USD/CDF leaves (1110001001/1110001002), one customer, one
//     supplier, one product, USD->CDF exchange rates, a Main Bank USD leaf,
//     and price-override/discount rights for the admin.
// Everything runs in ONE transaction. Writes the login + fixture IDs to the
// gitignored .backend_tenant.json and prints the flutter test command.
// Run once: node seed_backend_tenant.js
const fs = require('fs');
const crypto = require('crypto');
require('./helpers/env');
const { Client } = require('pg');

const STAMP = Date.now().toString().slice(-6);
const PASSWORD = 'Qa' + crypto.randomBytes(6).toString('hex') + '9';
const USERNAME = 'qa_backend';
const OUT = `${__dirname}/.backend_tenant.json`;

(async () => {
  if (fs.existsSync(OUT)) throw new Error('.backend_tenant.json already exists — this tenant was already seeded.');
  const db = new Client({ connectionString: process.env.SAKAL_DEV_DB_URL, ssl: { rejectUnauthorized: false } });
  await db.connect();
  const one = async (sql, args) => (await db.query(sql, args)).rows[0];
  try {
    await db.query('BEGIN');
    const reg = (await one(
      `SELECT fn_register_client($1,'DR Congo','QA Backend',$2,'+243812345678',$1,'QABACK','USD','CDF',
                                 'Main Store','MAIN','STORE','QA Backend Admin',$3,$4,$5) r`,
      [`QA Backend Tests ${STAMP}`, `qa.backend.${STAMP}@example.com`, `qa.backend.admin.${STAMP}@example.com`, USERNAME, PASSWORD])).r;
    const { client_id: c, company_id: co, location_id: mainLoc, client_no: clientNo } = reg;
    await one(`SELECT fn_complete_accounting_setup($1,$2,'INDIAN',1,1) s`, [c, co]);
    const user = (await one(`SELECT id FROM rim_users WHERE company_id = $1 AND username = $2`, [co, USERNAME])).id;
    const ccy = async code => (await one(`SELECT id FROM rim_currencies WHERE company_id = $1 AND currency_id = $2`, [co, code])).id;
    const usd = await ccy('USD'), cdf = await ccy('CDF');
    const acct = async code => (await one(`SELECT id FROM rim_accounts WHERE company_id = $1 AND account_code = $2`, [co, code])).id;
    const leaf = async (parentCode, name, nature, currencyId = null) => (await one(
      `INSERT INTO rim_accounts (client_id, company_id, account_code, account_name, parent_id, posting_allowed,
                                 account_nature, is_system_fixed, accounting_std, account_currency_id)
       SELECT $1, $2, fn_next_account_code($1, $2, p.id), $4, p.id, true, $5, false, 'INDIAN', $6
         FROM rim_accounts p WHERE p.company_id = $2 AND p.account_code = $3
       RETURNING id`, [c, co, parentCode, name, nature, currencyId])).id;

    // Company settings (what the Company screen saves).
    await db.query(`UPDATE ric_companies SET inter_location_model = 'INTER_ENTITY',
                      inter_entity_transfer_posting = 'INVOICE', enable_barcode = true WHERE id = $1`, [co]);

    // Cash In Hand group + USD/CDF leaves at the codes the suite expects.
    const cashGroup = (await one(
      `INSERT INTO rim_accounts (client_id, company_id, account_code, account_name, parent_id, posting_allowed,
                                 account_nature, is_system_fixed, accounting_std)
       VALUES ($1, $2, '1110001', 'Cash In Hand', $3, false, 'Cash', false, 'INDIAN') RETURNING id`,
      [c, co, await acct('1110')])).id;
    for (const [code, name, cur] of [['1110001001', 'Cash In Hand USD', usd], ['1110001002', 'Cash In Hand CDF', cdf]]) {
      await db.query(
        `INSERT INTO rim_accounts (client_id, company_id, account_code, account_name, parent_id, posting_allowed,
                                   account_nature, is_system_fixed, accounting_std, account_currency_id)
         VALUES ($1, $2, $3, $4, $5, true, 'Cash', false, 'INDIAN', $6)`, [c, co, code, name, cashGroup, cur]);
    }

    // Parties.
    const customer = await leaf('1120', 'QA Test Customer', 'Customer'); // no ledger currency, as the suite expects
    const supplier = await leaf('2110', 'QA Test Supplier', 'Supplier');
    const stockAccount = (await one(
      `SELECT d.account_id id FROM rim_account_link_defaults d JOIN rim_account_link_types t ON t.id = d.link_type_id
        WHERE d.company_id = $1 AND t.link_key = 'STOCK_ACCOUNT'`, [co])).id;

    // Inter-entity groups: bridge accounts + inter-entity sales / COGS accounts.
    const salesParent = (await one(`SELECT p.account_code FROM rim_accounts a JOIN rim_accounts p ON p.id = a.parent_id
                                     WHERE a.company_id = $1 AND a.account_code = '4110'`, [co])).account_code;
    const groups = {};
    for (const [code, name] of [['STORE', 'Store'], ['SHOPA', 'Shop A']]) {
      const g = {
        id: crypto.randomUUID(),
        customer: await leaf('1120', `${name} (inter-entity receivable)`, 'Customer', usd),
        supplier: await leaf('2110', `${name} (inter-entity payable)`, 'Supplier', usd),
        sales: await leaf(salesParent, `${name} inter-entity sales`, 'General'),
        cogs: await leaf('5100', `${name} inter-entity cost of sales`, 'General'),
      };
      await db.query(
        `INSERT INTO ric_location_groups (id, client_id, company_id, group_code, group_name, responsible_user_id,
           customer_account_id, supplier_account_id, inter_entity_sales_account_id, inter_entity_cogs_account_id,
           is_active, is_deleted, created_by)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,true,false,$6)`,
        [g.id, c, co, code, name, user, g.customer, g.supplier, g.sales, g.cogs]);
      await db.query(`UPDATE rim_accounts SET inter_entity_group_id = $1 WHERE id IN ($2, $3)`, [g.id, g.customer, g.supplier]);
      groups[code] = g.id;
    }
    await db.query(`UPDATE ric_locations SET group_id = $1 WHERE id = $2`, [groups.STORE, mainLoc]);
    const shopLoc = (await one(
      `INSERT INTO ric_locations (client_id, company_id, location_name, location_short, group_id, is_active, is_deleted,
                                  is_negative_stock_allowed, is_issue_allowed, created_at)
       VALUES ($1, $2, 'Shop A', 'SHPA', $3, true, false, false, true, now()) RETURNING id`, [c, co, groups.SHOPA])).id;
    // Same-group partner for the suite's same-book stock transfer scenario
    // (CommonRefs.loadOrCreateSecondLocation picks it by group).
    const warehouseLoc = (await one(
      `INSERT INTO ric_locations (client_id, company_id, location_name, location_short, location_type, group_id, is_active,
                                  is_deleted, is_negative_stock_allowed, is_issue_allowed, created_at)
       VALUES ($1, $2, 'QA Warehouse 2', 'QAWH2', 'WAREHOUSE', $3, true, false, false, true, now()) RETURNING id`,
      [c, co, groups.STORE])).id;

    // UOM, category, product.
    const unit = (await one(
      `INSERT INTO rim_common_masters (client_id, company_id, type_id, description, short_name, created_by)
       SELECT $1, $2, id, 'Pieces', 'PCS', $3 FROM rim_common_master_types WHERE type_key = 'UNIT' RETURNING id`, [c, co, user])).id;
    const category = (await one(
      `INSERT INTO rim_item_categories (client_id, company_id, level_no, category_name, created_by)
       VALUES ($1, $2, 1, 'QA Test Category', $3) RETURNING id`, [c, co, user])).id;
    const product = (await one(
      `INSERT INTO rim_products (client_id, company_id, product_code, product_name, product_nature, category_id,
                                 base_uom_id, tracking_type, barcode, created_by)
       VALUES ($1, $2, 'QA-PROD-001', 'QA Test Product', 'TRADING', $3, $4, 'NONE', '8800000000017', $5) RETURNING id`,
      [c, co, category, unit, user])).id;

    // USD -> CDF rates from the start of the financial year, and today. Rates
    // are per location (fn_get_exchange_rate), so every location gets them.
    for (const loc of [mainLoc, shopLoc, warehouseLoc]) {
      for (const date of ['2026-01-01', new Date().toISOString().slice(0, 10)]) {
        await db.query(
          `INSERT INTO rim_exchange_rates (client_id, company_id, location_id, rate_date, from_currency, to_currency,
                                           buying_rate, selling_rate, exchange_rate, source, created_by)
           VALUES ($1, $2, $3, $4, 'USD', 'CDF', 2800, 2850, 2825, 'MANUAL', $5)
           ON CONFLICT DO NOTHING`, [c, co, loc, date, user]);
      }
    }

    // The suite prices lines by override (no Price Master rows) and the old QA
    // admin had these rights; plus one Bank leaf (INDIAN setup creates none).
    await db.query(
      `INSERT INTO ric_user_sales_controls (client_id, company_id, user_id, can_override_price, can_give_discount,
                                            max_discount_percent, can_view_cost_price, created_by)
       VALUES ($1, $2, $3, true, true, 100, true, $3)`, [c, co, user]);
    await leaf('1110', 'Main Bank USD', 'Bank', usd);

    await db.query('COMMIT');
    const out = {
      clientNo, clientId: c, companyId: co, username: USERNAME, password: PASSWORD,
      locationId: mainLoc, shopLocationId: shopLoc, warehouseLocationId: warehouseLoc, groups, productId: product,
      customerId: customer, supplierId: supplier, stockAccountId: stockAccount,
      createdAt: new Date().toISOString(),
    };
    fs.writeFileSync(OUT, JSON.stringify(out, null, 2));
    console.log(`Seeded ${clientNo} (client ${c}, company ${co}). Credentials + IDs written to .backend_tenant.json`);
  } catch (e) {
    await db.query('ROLLBACK').catch(() => {});
    console.error('SEED FAILED (rolled back):', e.message, e.detail || '');
    process.exitCode = 1;
  } finally {
    await db.end();
  }
})();
