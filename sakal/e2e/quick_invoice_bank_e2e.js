// Quick Invoice bank payment (migration 245).
//  1. API: the admin's real PostgREST token runs the same save → bank payment →
//     approve sequence the Quick Invoice screen runs, for an 80 USD cash sale
//     paid 30 USD cash + 50 into the bank; the resulting vouchers are checked.
//  2. Browser: the Quick Invoice screen shows the "Already paid into the bank"
//     section with the tenant's Bank Accounts entry.
// Needs the release build served on :8099 for part 2 (see README.md).
const fs = require('fs');
const path = require('path');
const { chromium } = require('playwright');
require('./helpers/env');
const { Client } = require('pg');
const { enableSemantics, textVisible, typeInto, dismissFirstLoginWelcomeIfPresent } = require('./helpers/flutter');

const BASE_URL = 'http://localhost:8099';
const T = require('./.test_tenant.json');
const cfg = fs.readFileSync(path.join(__dirname, '../lib/core/config/app_config.dart'), 'utf8');
const API = cfg.match(/supabaseUrl\s*=\s*'([^']+)'/)[1] + '/rest/v1';
const ANON = [...cfg.match(/supabaseAnonKey\s*=([^;]+);/)[1].matchAll(/'([^']*)'/g)].map(m => m[1]).join('');

const results = [];
const pass = s => { results.push(true); console.log(`PASS: ${s}`); };
const fail = (s, e) => { results.push(false); console.log(`FAIL: ${s} -- ${e && e.message || e}`); };

async function rpc(fn, body, token) {
  const r = await fetch(`${API}/rpc/${fn}`, {
    method: 'POST',
    headers: { apikey: ANON, Authorization: `Bearer ${token || ANON}`, 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  });
  const text = await r.text();
  if (r.status >= 300) throw new Error(`${fn} HTTP ${r.status}: ${text}`);
  return text ? JSON.parse(text) : null;
}

(async () => {
  const db = new Client({ connectionString: process.env.SAKAL_DEV_DB_URL, ssl: { rejectUnauthorized: false } });
  await db.connect();
  const one = async (sql, args) => (await db.query(sql, args)).rows[0];
  let invoiceNo = null;
  const today = new Date().toISOString().slice(0, 10);

  // ── 1. API ────────────────────────────────────────────────────────────────
  try {
    const login = await rpc('fn_login', { p_client_no: T.clientNo, p_username: T.adminUsername, p_password: T.adminPassword });
    const token = login.access_token;
    const t = await one(`SELECT c.id client_id, co.id company_id FROM ric_clients c JOIN ric_companies co ON co.client_id = c.id WHERE c.client_no = $1`, [T.clientNo]);
    const loc = await one(`SELECT id FROM ric_locations WHERE client_id = $1 AND location_name = 'Main Store'`, [t.client_id]);
    const usd = await one(`SELECT id FROM rim_currencies WHERE client_id = $1 AND currency_id = 'USD'`, [t.client_id]);
    const qs = await one(`SELECT cash_customer_id FROM ric_user_quick_invoice_setup WHERE user_id = $1`, [login.user_id]);
    const prod = await one(`SELECT l.product_id, l.uom_id FROM rid_sales_invoice_lines l JOIN rim_products p ON p.id = l.product_id
                            WHERE l.client_id = $1 AND p.product_code = 'PRD-00002' LIMIT 1`, [t.client_id]);
    const bank = await one(`SELECT id FROM rim_bank_accounts WHERE client_id = $1 AND is_active AND NOT is_deleted LIMIT 1`, [t.client_id]);
    const toLocal = Number((await one(`SELECT fn_get_exchange_rate($1, $2, 'USD', 'CDF', $3::date) r`, [t.company_id, loc.id, today])).r);

    invoiceNo = await rpc('fn_save_sales_invoice', {
      p_header: {
        client_id: t.client_id, company_id: t.company_id, location_id: loc.id, invoice_no: null, invoice_date: today,
        invoice_mode: 'DIRECT', sale_type: 'CASH', customer_id: qs.cash_customer_id, party_name: 'Bank e2e walk-in',
        invoice_currency_id: usd.id, rate_to_base: 1, rate_to_local: toLocal,
        gross_amount: 80, discount_amount: 0, charges_amount: 0, tax_amount: 0, grand_total: 80,
        collected_amount_base: 30, remarks: 'quick_invoice_bank_e2e',
      },
      p_lines: [{
        serial_no: 1, product_id: prod.product_id, uom_id: prod.uom_id, uom_conversion_factor: 1,
        qty_pack: 1, qty_loose: 0, base_qty: 1, rate: 80, price_override_reason: 'Bank payment e2e',
        gross_amount: 80, discount_percent: 0, discount_amount: 0, tax_amount: 0, final_amount: 80,
        base_amount: 80, local_amount: 80 * toLocal, charge_amount: 0, landed_amount: 80,
      }],
      p_charges: [], p_batches: [], p_serials: [], p_user_id: login.user_id,
      p_enforce_cost_check: true, p_credit_invoice_screen: false,
    }, token);
    await rpc('fn_set_sales_invoice_bank_collection', {
      p_client_id: t.client_id, p_company_id: t.company_id, p_invoice_no: invoiceNo, p_invoice_date: today,
      p_bank_account_id: bank.id, p_amount: 50, p_reference: 'E2E-TRF-0091', p_user_id: login.user_id,
    }, token);
    await rpc('fn_approve_sales_invoice', {
      p_client_id: t.client_id, p_company_id: t.company_id, p_invoice_no: invoiceNo, p_invoice_date: today, p_approved_by: login.user_id,
    }, token);
    pass(`API: ${invoiceNo} saved, bank payment set, approved`);

    const rows = (await db.query(
      `SELECT h.voucher_type_code, h.reference_no, l.trans_nature, a.account_code, l.trans_amount::numeric(18,2) amt
         FROM rih_sales_invoices i
         JOIN rih_finance_headers h ON h.client_id = i.client_id AND h.trans_no IN (i.base_receipt_voucher_no, i.bank_receipt_voucher_no) AND h.trans_date = i.invoice_date
         JOIN rid_finance_lines l ON l.client_id = h.client_id AND l.trans_no = h.trans_no AND l.trans_date = h.trans_date AND l.location_id = h.location_id
         JOIN rim_accounts a ON a.id = l.account_id
        WHERE i.client_id = $1 AND i.invoice_no = $2 ORDER BY h.voucher_type_code, l.trans_nature DESC`, [t.client_id, invoiceNo])).rows;
    rows.forEach(r => console.log(`    ${r.voucher_type_code} ${r.trans_nature} ${r.account_code} ${r.amt}${r.reference_no ? ' ref ' + r.reference_no : ''}`));
    const brv = rows.filter(r => r.voucher_type_code === 'BRV');
    const crv = rows.filter(r => r.voucher_type_code === 'CRV');
    if (brv.length !== 2 || brv[0].account_code !== '5200001' || Number(brv[0].amt) !== 50 || brv[0].reference_no !== 'E2E-TRF-0091') {
      throw new Error('bank receipt not as expected');
    }
    if (crv.length !== 2 || Number(crv[0].amt) !== 30) throw new Error('USD cash receipt not as expected');
    const settled = await one(
      `SELECT coalesce(l.settled_amount, 0) s FROM rih_sales_invoices i
         JOIN rid_finance_lines l ON l.client_id = i.client_id AND l.trans_no = i.sales_voucher_no AND l.trans_date = i.sales_voucher_date
        WHERE i.client_id = $1 AND i.invoice_no = $2 AND l.account_id = i.customer_id`, [t.client_id, invoiceNo]);
    if (Number(settled.s) < 79.99) throw new Error(`customer settled only ${settled.s}`);
    pass('Ledger: USD cash 30 (CRV) + bank 50 (BRV, ref E2E-TRF-0091) settle the 80 USD invoice');
  } catch (e) { fail('API bank payment flow', e); }

  // ── 2. Browser ────────────────────────────────────────────────────────────
  const browser = await chromium.launch({ headless: true });
  try {
    const page = await (await browser.newContext({ viewport: { width: 1366, height: 1100 } })).newPage();
    page.setDefaultTimeout(20000);
    await page.goto(`${BASE_URL}/#/login`);
    await enableSemantics(page);
    await typeInto(page, 'Email', T.adminEmail);
    await typeInto(page, 'Password', T.adminPassword);
    await page.getByRole('button', { name: 'Sign In', exact: true }).click();
    await textVisible(page, 'Quick Access').waitFor({ timeout: 30000 });
    await dismissFirstLoginWelcomeIfPresent(page);
    await page.goto(`${BASE_URL}/#/sales/invoice-entry`);
    await page.waitForTimeout(4000);
    const section = page.locator('[aria-label*="Already paid into the bank" i], :text("Already paid into the bank")').first();
    await section.scrollIntoViewIfNeeded().catch(() => {});
    if (!(await section.isVisible({ timeout: 5000 }).catch(() => false))) throw new Error('bank section not shown');
    await page.locator('[aria-label*="Bank Account" i], :text("Bank Account")').first().click();
    await page.waitForTimeout(800);
    await page.screenshot({ path: `${__dirname}/screenshots/qi-bank-section.png` });
    const option = await page.locator('[aria-label*="QA International Bank" i], :text("QA International Bank")').first()
      .isVisible({ timeout: 3000 }).catch(() => false);
    if (!option) throw new Error('bank account not offered');
    pass('Quick Invoice shows "Already paid into the bank" with the Bank Accounts entry');
  } catch (e) { fail('Quick Invoice bank section', e); }

  await browser.close();
  await db.end();
  const failed = results.filter(r => !r).length;
  console.log(`\n${results.length - failed}/${results.length} passed`);
  process.exit(failed ? 1 : 0);
})().catch(e => { console.error('FATAL', e); process.exit(1); });
