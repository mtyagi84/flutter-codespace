// Forced-currency invoice split (migration 246).
//  1. API: the admin's real PostgREST token saves + approves a CDF/USD pair in
//     one fn_save_split_sales_invoices call; both invoices must be APPROVED,
//     share one split_group_id and settle from their own cash tender.
//  2. Browser: with PRD-00002 flagged "Always Invoice In: USD", a cash sale
//     (CDF) of PRD-00001 + PRD-00002 shows the split banner and two totals,
//     and Save produces two approved invoices. The flag is restored after.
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
  qty_pack: 1, qty_loose: 0, base_qty: 1, rate, price_override_reason: 'Split e2e',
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
  const p1 = await one(`SELECT id, base_uom_id FROM rim_products WHERE client_id = $1 AND product_code = 'PRD-00001'`, [t.client_id]);
  const p2 = await one(`SELECT id, base_uom_id FROM rim_products WHERE client_id = $1 AND product_code = 'PRD-00002'`, [t.client_id]);
  const cdfToBase = Number((await one(`SELECT fn_get_exchange_rate($1, $2, 'CDF', 'USD', $3::date) r`, [t.company_id, loc.id, today])).r);
  const usdToLocal = Number((await one(`SELECT fn_get_exchange_rate($1, $2, 'USD', 'CDF', $3::date) r`, [t.company_id, loc.id, today])).r);

  // ── 1. API ────────────────────────────────────────────────────────────────
  try {
    const login = await rpc('fn_login', { p_client_no: T.clientNo, p_username: T.adminUsername, p_password: T.adminPassword });
    const token = login.access_token;
    const qs = await one(`SELECT cash_customer_id FROM ric_user_quick_invoice_setup WHERE user_id = $1`, [login.user_id]);
    const header = (ccyId, rb, rl, total, extra) => ({
      client_id: t.client_id, company_id: t.company_id, location_id: loc.id, invoice_no: null, invoice_date: today,
      invoice_mode: 'DIRECT', sale_type: 'CASH', customer_id: qs.cash_customer_id, party_name: 'Split e2e walk-in',
      invoice_currency_id: ccyId, rate_to_base: rb, rate_to_local: rl,
      gross_amount: total, discount_amount: 0, charges_amount: 0, tax_amount: 0, grand_total: total,
      remarks: 'split_invoice_e2e', ...extra,
    });
    const saved = await rpc('fn_save_split_sales_invoices', {
      p_invoices: [
        { header: header(cdf.id, cdfToBase, 1, 10000, { collected_amount_local: 10000 }),
          lines: [line(p1.id, p1.base_uom_id, 10000, cdfToBase, 1)], charges: [], batches: [], serials: [] },
        { header: header(usd.id, 1, usdToLocal, 25, { collected_amount_base: 25 }),
          lines: [line(p2.id, p2.base_uom_id, 25, 1, usdToLocal)], charges: [], batches: [], serials: [] },
      ],
      p_user_id: login.user_id, p_approve: true,
    }, token);
    const nos = saved.map(s => s.invoice_no);
    const rows = (await db.query(
      `SELECT i.invoice_no, i.status, i.split_group_id, c.currency_id, i.local_receipt_voucher_no, i.base_receipt_voucher_no
         FROM rih_sales_invoices i JOIN rim_currencies c ON c.id = i.invoice_currency_id
        WHERE i.client_id = $1 AND i.invoice_no = ANY($2) ORDER BY i.invoice_no`, [t.client_id, nos])).rows;
    rows.forEach(r => console.log(`    ${r.invoice_no} ${r.currency_id} ${r.status} group ${r.split_group_id} rcpt ${r.local_receipt_voucher_no || ''} ${r.base_receipt_voucher_no || ''}`));
    if (rows.length !== 2 || rows.some(r => r.status !== 'APPROVED')) throw new Error('both invoices should be APPROVED');
    if (!rows[0].split_group_id || rows[0].split_group_id !== rows[1].split_group_id) throw new Error('split_group_id not shared');
    if (!rows.every(r => r.local_receipt_voucher_no || r.base_receipt_voucher_no)) throw new Error('cash receipt missing');
    pass(`API: ${nos.join(' + ')} saved and approved together, cash settled on each`);
  } catch (e) { fail('API split save', e); }

  // ── 2. Browser ────────────────────────────────────────────────────────────
  await db.query(`UPDATE rim_products SET force_invoice_currency_id = $1 WHERE id = $2`, [usd.id, p2.id]);
  const startedAt = (await one(`SELECT now() t`)).t;
  const before = Number((await one(`SELECT count(*) n FROM rih_sales_invoices WHERE client_id = $1`, [t.client_id])).n);
  const browser = await chromium.launch({ headless: true });
  try {
    const page = await (await browser.newContext({ viewport: { width: 1366, height: 1100 } })).newPage();
    page.setDefaultTimeout(20000);
    page.on('dialog', d => d.accept());
    await page.goto(`${BASE_URL}/#/login`);
    await enableSemantics(page);
    await typeInto(page, 'Email', T.adminEmail);
    await typeInto(page, 'Password', T.adminPassword);
    await page.getByRole('button', { name: 'Sign In', exact: true }).click();
    await textVisible(page, 'Quick Access').waitFor({ timeout: 30000 });
    await dismissFirstLoginWelcomeIfPresent(page);
    await page.goto(`${BASE_URL}/#/sales/invoice-entry`);
    await page.waitForTimeout(5000);

    // Line inputs carry no accessible label: Product is the wide input at the
    // left of each line row, and (+) is the first icon button right of it.
    const productBoxes = async () => page.evaluate(() => [...document.querySelectorAll('input')]
      .map(e => e.getBoundingClientRect()).filter(r => r.width > 180 && r.width < 260 && r.x < 320 && r.y > 380)
      .map(r => ({ x: r.x + r.width / 2, y: r.y + r.height / 2 })).sort((a, b) => a.y - b.y));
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
    await page.screenshot({ path: `${__dirname}/screenshots/split-step1.png` });
    const firstRowY = (await productBoxes())[0].y;
    const addBtn = await page.evaluate(y => [...document.querySelectorAll('flt-semantics[role="button"]')]
      .map(e => e.getBoundingClientRect()).filter(r => Math.abs(r.y + r.height / 2 - y) < 25 && r.x > 1100)
      .sort((a, b) => b.x - a.x).map(r => ({ x: r.x + r.width / 2, y: r.y + r.height / 2 }))[0], firstRowY);
    if (!addBtn) throw new Error('(+) add-line button not found');
    await page.mouse.click(addBtn.x, addBtn.y);
    await page.waitForTimeout(1500);
    await page.screenshot({ path: `${__dirname}/screenshots/split-step2.png` });
    await pickProduct(1, 'PRD-00002');
    await page.screenshot({ path: `${__dirname}/screenshots/split-invoice-lines.png`, fullPage: true });

    const banner = textVisible(page, 'This sale will be saved as two invoices');
    await banner.scrollIntoViewIfNeeded().catch(() => {});
    if (!(await banner.isVisible({ timeout: 5000 }).catch(() => false))) throw new Error('split banner not shown');
    if (!(await textVisible(page, 'INVOICE 2 · USD').isVisible({ timeout: 3000 }).catch(() => false))) throw new Error('second totals card not shown');
    await page.screenshot({ path: `${__dirname}/screenshots/split-invoice-banner.png`, fullPage: true });
    pass('Quick Invoice shows the split banner and an INVOICE 2 · USD totals card');

    // Price both lines by override (no Price Master rows on this tenant).
    for (let i = 0; i < 2; i++) {
      await page.locator(':text("Override Price"), [aria-label*="Override Price"]').nth(i).click();
      await page.waitForTimeout(800);
    }
    // Each line row's inputs, left to right: Product, Qty Pack, Qty Loose,
    // Rate, Disc %, ..., Override Reason (last). Re-read every time — the
    // row scrolls sideways once the reason column appears.
    const rowInputs = async rowIndex => {
      const y = (await productBoxes())[rowIndex].y;
      return page.evaluate(y => [...document.querySelectorAll('input')].map(e => e.getBoundingClientRect())
        .filter(r => Math.abs(r.y + r.height / 2 - y) < 15 && r.width > 0)
        .sort((a, b) => a.x - b.x).map(r => ({ x: r.x + r.width / 2, y: r.y + r.height / 2 })), y);
    };
    const rates = ['10000', '25'];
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
      await page.keyboard.type('Split e2e price', { delay: 20 });
      await page.waitForTimeout(300);
    }
    await typeInto(page, 'COLLECTED — LOCAL CURRENCY', '10000');
    await typeInto(page, 'COLLECTED — BASE CURRENCY', '25');
    await page.waitForTimeout(800);
    await page.screenshot({ path: `${__dirname}/screenshots/split-step3.png`, fullPage: true });
    await page.getByRole('button', { name: /Save Invoice/i }).first().click();
    const printPrompt = textVisible(page, 'Print both invoices now?');
    await printPrompt.waitFor({ timeout: 30000 });
    await page.screenshot({ path: `${__dirname}/screenshots/split-saved.png` });
    await page.getByRole('button', { name: 'No', exact: true }).click();
    await page.waitForTimeout(1500);
    const saved = (await db.query(
      `SELECT i.invoice_no, i.status, i.split_group_id, c.currency_id, i.grand_total::numeric(18,2) total,
              coalesce(i.collected_amount_local, 0)::numeric(18,2) cl, coalesce(i.collected_amount_base, 0)::numeric(18,2) cb
         FROM rih_sales_invoices i JOIN rim_currencies c ON c.id = i.invoice_currency_id
        WHERE i.client_id = $1 AND i.split_group_id IS NOT NULL AND i.created_at > $2
          AND i.party_name IS DISTINCT FROM 'Split e2e walk-in' ORDER BY i.invoice_no`, [t.client_id, startedAt])).rows;
    saved.forEach(r => console.log(`    ${r.invoice_no} ${r.currency_id} ${r.status} total ${r.total} cash local ${r.cl} base ${r.cb}`));
    if (saved.length !== 2 || saved.some(r => r.status !== 'APPROVED') || saved[0].split_group_id !== saved[1].split_group_id) {
      throw new Error('screen save did not produce two linked approved invoices');
    }
    const cdfInv = saved.find(r => r.currency_id === 'CDF'), usdInv = saved.find(r => r.currency_id === 'USD');
    if (Number(cdfInv.total) !== 10000 || Number(cdfInv.cl) !== 10000 || Number(usdInv.total) !== 25 || Number(usdInv.cb) !== 25) {
      throw new Error('totals or cash allocation not as expected');
    }
    pass('Save from the screen: CDF 10,000 paid in CDF + USD 25 paid in USD, two linked approved invoices');
  } catch (e) {
    fail('Quick Invoice split UI', e);
  } finally {
    await db.query(`UPDATE rim_products SET force_invoice_currency_id = NULL WHERE id = $1`, [p2.id]);
  }

  await browser.close();
  const after = Number((await one(`SELECT count(*) n FROM rih_sales_invoices WHERE client_id = $1`, [t.client_id])).n);
  console.log(`    invoices created by the browser part: ${after - before}`);
  await db.end();
  const failed = results.filter(r => !r).length;
  console.log(`\n${results.length - failed}/${results.length} passed`);
  process.exit(failed ? 1 : 0);
})().catch(e => { console.error('FATAL', e); process.exit(1); });
