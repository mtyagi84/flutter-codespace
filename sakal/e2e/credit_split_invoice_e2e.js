// Forced-currency split on Credit Sales Invoice (migrations 246 + 247).
//  1. API: fn_save_split_sales_invoices with the credit-screen flag leaves two
//     linked CREDIT drafts; fn_approve_split_sales_invoices posts both at once.
//  2. Browser: the credit customer is a USD party, so PRD-00002 is flagged
//     "Always Invoice In: CDF". PRD-00001 (USD) + PRD-00002 → Save Draft gives
//     two linked drafts, the reopened draft names its partner, and one Approve
//     posts both. The flag is restored after.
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

const line = (productId, uomId, rate, rateToBase, rateToLocal) => ({
  serial_no: 1, product_id: productId, uom_id: uomId, uom_conversion_factor: 1,
  qty_pack: 1, qty_loose: 0, base_qty: 1, rate, price_override_reason: 'Credit split e2e',
  gross_amount: rate, discount_percent: 0, discount_amount: 0, tax_amount: 0, final_amount: rate,
  base_amount: rate * rateToBase, local_amount: rate * rateToLocal, charge_amount: 0, landed_amount: rate,
});

(async () => {
  const db = new Client({ connectionString: process.env.SAKAL_DEV_DB_URL, ssl: { rejectUnauthorized: false } });
  await db.connect();
  const one = async (sql, args) => (await db.query(sql, args)).rows[0];
  const today = new Date().toISOString().slice(0, 10);
  const t = await one(`SELECT c.id client_id, co.id company_id FROM ric_clients c JOIN ric_companies co ON co.client_id = c.id WHERE c.client_no = $1`, [T.clientNo]);
  const loc = await one(`SELECT id FROM ric_locations WHERE client_id = $1 AND location_name = 'Main Store'`, [t.client_id]);
  const usd = await one(`SELECT id FROM rim_currencies WHERE client_id = $1 AND currency_id = 'USD'`, [t.client_id]);
  const cdf = await one(`SELECT id FROM rim_currencies WHERE client_id = $1 AND currency_id = 'CDF'`, [t.client_id]);
  const cust = await one(`SELECT id FROM rim_accounts WHERE client_id = $1 AND account_code = '4110001'`, [t.client_id]);
  const p1 = await one(`SELECT id, base_uom_id FROM rim_products WHERE client_id = $1 AND product_code = 'PRD-00001'`, [t.client_id]);
  const p2 = await one(`SELECT id, base_uom_id FROM rim_products WHERE client_id = $1 AND product_code = 'PRD-00002'`, [t.client_id]);
  const cdfToBase = Number((await one(`SELECT fn_get_exchange_rate($1, $2, 'CDF', 'USD', $3::date) r`, [t.company_id, loc.id, today])).r);
  const usdToLocal = Number((await one(`SELECT fn_get_exchange_rate($1, $2, 'USD', 'CDF', $3::date) r`, [t.company_id, loc.id, today])).r);
  const statusOf = async nos => (await db.query(
    `SELECT i.invoice_no, i.status, i.sale_type, i.split_group_id, c.currency_id, i.grand_total::numeric(18,2) total
       FROM rih_sales_invoices i JOIN rim_currencies c ON c.id = i.invoice_currency_id
      WHERE i.client_id = $1 AND i.invoice_no = ANY($2) ORDER BY i.invoice_no`, [t.client_id, nos])).rows;

  // ── 1. API ────────────────────────────────────────────────────────────────
  try {
    const login = await rpc('fn_login', { p_client_no: T.clientNo, p_username: T.adminUsername, p_password: T.adminPassword });
    const token = login.access_token;
    const header = (ccyId, rb, rl, total) => ({
      client_id: t.client_id, company_id: t.company_id, location_id: loc.id, invoice_no: null, invoice_date: today,
      invoice_mode: 'DIRECT', sale_type: 'CREDIT', customer_id: cust.id,
      invoice_currency_id: ccyId, rate_to_base: rb, rate_to_local: rl,
      gross_amount: total, discount_amount: 0, charges_amount: 0, tax_amount: 0, grand_total: total,
      remarks: 'credit_split_invoice_e2e',
    });
    const saved = await rpc('fn_save_split_sales_invoices', {
      p_invoices: [
        { header: header(usd.id, 1, usdToLocal, 40), lines: [line(p1.id, p1.base_uom_id, 40, 1, usdToLocal)] },
        { header: header(cdf.id, cdfToBase, 1, 50000), lines: [line(p2.id, p2.base_uom_id, 50000, cdfToBase, 1)] },
      ],
      p_user_id: login.user_id, p_approve: false, p_enforce_cost_check: true, p_credit_invoice_screen: true,
    }, token);
    const nos = saved.map(s => s.invoice_no);
    let rows = await statusOf(nos);
    if (rows.length !== 2 || rows.some(r => r.status !== 'DRAFT' || r.sale_type !== 'CREDIT') || rows[0].split_group_id !== rows[1].split_group_id) {
      throw new Error('expected two linked CREDIT drafts');
    }
    await rpc('fn_approve_split_sales_invoices', {
      p_client_id: t.client_id, p_company_id: t.company_id, p_split_group_id: rows[0].split_group_id, p_approved_by: login.user_id,
    }, token);
    rows = await statusOf(nos);
    rows.forEach(r => console.log(`    ${r.invoice_no} ${r.currency_id} ${r.status} total ${r.total}`));
    if (rows.some(r => r.status !== 'APPROVED')) throw new Error('both should be APPROVED after the split approve');
    pass(`API: ${nos.join(' + ')} saved as linked credit drafts, then approved together`);
  } catch (e) { fail('API credit split', e); }

  // ── 2. Browser ────────────────────────────────────────────────────────────
  await db.query(`UPDATE rim_products SET force_invoice_currency_id = $1 WHERE id = $2`, [cdf.id, p2.id]);
  const startedAt = (await one(`SELECT now() t`)).t;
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
    await page.goto(`${BASE_URL}/#/sales/credit-invoice-entry`);
    await page.waitForTimeout(5000);

    // Customer (USD party) → invoice currency USD.
    // The Customer picker has no accessible label: it is the ~320px input in the
    // top identity row.
    const cust = await page.evaluate(() => [...document.querySelectorAll('input')].map(e => e.getBoundingClientRect())
      .filter(r => r.y < 200 && r.width > 250 && r.width < 400).map(r => ({ x: r.x + r.width / 2, y: r.y + r.height / 2 }))[0]);
    if (!cust) throw new Error('customer field not found');
    await page.mouse.click(cust.x, cust.y);
    await page.waitForTimeout(300);
    await page.keyboard.type('4110001', { delay: 40 });
    await page.waitForTimeout(1800);
    await page.keyboard.press('Enter');
    await page.waitForTimeout(3000);

    // Line inputs carry no accessible label: Product is the wide input at the
    // left of each line row; row inputs left to right are Product, Qty Pack,
    // Qty Loose, Rate, ..., Override Reason (last).
    const productBoxes = async () => page.evaluate(() => [...document.querySelectorAll('input')]
      .map(e => e.getBoundingClientRect()).filter(r => r.width > 180 && r.width < 260 && r.x < 320 && r.y > 330)
      .map(r => ({ x: r.x + r.width / 2, y: r.y + r.height / 2 })).sort((a, b) => a.y - b.y));
    const rowInputs = async rowIndex => {
      const y = (await productBoxes())[rowIndex].y;
      return page.evaluate(y => [...document.querySelectorAll('input')].map(e => e.getBoundingClientRect())
        .filter(r => Math.abs(r.y + r.height / 2 - y) < 15 && r.width > 0)
        .sort((a, b) => a.x - b.x).map(r => ({ x: r.x + r.width / 2, y: r.y + r.height / 2 })), y);
    };
    const pickProduct = async (index, code) => {
      const boxes = await productBoxes();
      if (!boxes[index]) throw new Error(`product field ${index + 1} not found (${boxes.length} found)`);
      await page.mouse.click(boxes[index].x, boxes[index].y);
      await page.waitForTimeout(300);
      await page.keyboard.type(code, { delay: 40 });
      await page.waitForTimeout(1800);
      await page.keyboard.press('Enter');
      await page.waitForTimeout(3000);
    };
    await pickProduct(0, 'PRD-00001');
    const firstRowY = (await productBoxes())[0].y;
    const addBtn = await page.evaluate(y => [...document.querySelectorAll('flt-semantics[role="button"]')]
      .map(e => e.getBoundingClientRect()).filter(r => Math.abs(r.y + r.height / 2 - y) < 25 && r.x > 1100)
      .sort((a, b) => b.x - a.x).map(r => ({ x: r.x + r.width / 2, y: r.y + r.height / 2 }))[0], firstRowY);
    if (!addBtn) throw new Error('(+) add-line button not found');
    await page.mouse.click(addBtn.x, addBtn.y);
    await page.waitForTimeout(1500);
    await pickProduct(1, 'PRD-00002');

    const banner = textVisible(page, 'This will be saved as two invoices');
    await banner.scrollIntoViewIfNeeded().catch(() => {});
    if (!(await banner.isVisible({ timeout: 5000 }).catch(() => false))) throw new Error('split banner not shown');
    if (!(await textVisible(page, 'INVOICE 2 · CDF').isVisible({ timeout: 3000 }).catch(() => false))) throw new Error('second totals card not shown');

    for (let i = 0; i < 2; i++) {
      await page.locator(':text("Override Price"), [aria-label*="Override Price"]').nth(i).click();
      await page.waitForTimeout(800);
    }
    const rates = ['40', '50000'];
    for (let i = 0; i < 2; i++) {
      let cells = await rowInputs(i);
      await page.mouse.click(cells[3].x, cells[3].y);
      await page.waitForTimeout(200);
      for (let k = 0; k < 8; k++) await page.keyboard.press('Backspace');
      for (let k = 0; k < 8; k++) await page.keyboard.press('Delete');
      await page.keyboard.type(rates[i], { delay: 40 });
      await page.waitForTimeout(300);
      cells = await rowInputs(i);
      const reason = cells[cells.length - 1];
      await page.mouse.click(Math.min(reason.x, 1330), reason.y);
      await page.waitForTimeout(200);
      await page.keyboard.type('Credit split e2e', { delay: 20 });
      await page.waitForTimeout(300);
    }
    await page.screenshot({ path: `${__dirname}/screenshots/credit-split-before-save.png`, fullPage: true });
    pass('Credit Sales Invoice shows the split banner and an INVOICE 2 · CDF totals card');

    await page.getByRole('button', { name: /Save Draft/i }).first().click();
    const partner = textVisible(page, 'Part of a split sale with');
    await partner.waitFor({ timeout: 30000 });
    await page.screenshot({ path: `${__dirname}/screenshots/credit-split-draft.png`, fullPage: true });
    const drafts = (await db.query(
      `SELECT i.invoice_no, i.status, i.split_group_id, c.currency_id, i.grand_total::numeric(18,2) total
         FROM rih_sales_invoices i JOIN rim_currencies c ON c.id = i.invoice_currency_id
        WHERE i.client_id = $1 AND i.split_group_id IS NOT NULL AND i.created_at > $2 ORDER BY i.invoice_no`,
      [t.client_id, startedAt])).rows;
    drafts.forEach(r => console.log(`    ${r.invoice_no} ${r.currency_id} ${r.status} total ${r.total}`));
    const u = drafts.find(r => r.currency_id === 'USD'), c = drafts.find(r => r.currency_id === 'CDF');
    if (drafts.length !== 2 || drafts.some(r => r.status !== 'DRAFT') || drafts[0].split_group_id !== drafts[1].split_group_id
        || !u || !c || Number(u.total) !== 40 || Number(c.total) !== 50000) {
      throw new Error('Save Draft did not give two linked drafts with USD 40 + CDF 50,000');
    }
    pass('Save Draft: two linked drafts (USD 40, CDF 50,000); the reopened draft names its partner');

    await page.getByRole('button', { name: /^Approve$/i }).first().click();
    await page.waitForTimeout(6000);
    const after = (await db.query(`SELECT invoice_no, status FROM rih_sales_invoices WHERE client_id = $1 AND invoice_no = ANY($2)`,
      [t.client_id, drafts.map(r => r.invoice_no)])).rows;
    await page.screenshot({ path: `${__dirname}/screenshots/credit-split-approved.png`, fullPage: true });
    if (after.length !== 2 || after.some(r => r.status !== 'APPROVED')) {
      throw new Error(`after Approve: ${after.map(r => `${r.invoice_no} ${r.status}`).join(', ')}`);
    }
    pass('One Approve posts both invoices of the split');
  } catch (e) {
    fail('Credit Sales Invoice split UI', e);
  } finally {
    await db.query(`UPDATE rim_products SET force_invoice_currency_id = NULL WHERE id = $1`, [p2.id]);
  }

  await browser.close();
  await db.end();
  const failed = results.filter(r => !r).length;
  console.log(`\n${results.length - failed}/${results.length} passed`);
  process.exit(failed ? 1 : 0);
})().catch(e => { console.error('FATAL', e); process.exit(1); });
