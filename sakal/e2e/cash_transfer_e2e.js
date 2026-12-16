// Cash Transfer + Cash Transfer Receipt (migration 244), real browser.
// The shop user (QA Second Store, created by loc_isolation_e2e.js) sends USD
// cash to Main Store; the admin receives it at Main Store. Test data on the
// test tenant (two USD cash accounts, a Cash in Transit account + its account
// link, menu grants) is created idempotently first. Results are checked in
// the ledger. Pass SHOP_USER / SHOP_PASSWORD if the shop user differs.
const { chromium } = require('playwright');
require('./helpers/env');
const { Client } = require('pg');
const { enableSemantics, textVisible, typeInto, dismissFirstLoginWelcomeIfPresent } = require('./helpers/flutter');

const BASE_URL = 'http://localhost:8099';
const T = require('./.test_tenant.json');
const SHOP_USER = process.env.SHOP_USER || 'shopqa160080';
const SHOP_PASSWORD = process.env.SHOP_PASSWORD || 'ShopTest12345';
const SHOP_LOCATION = 'QA Second Store 70705';
const AMOUNT = '150';

const results = [];
const pass = s => { results.push(true); console.log(`PASS: ${s}`); };
const fail = (s, e) => { results.push(false); console.log(`FAIL: ${s} -- ${e && e.message || e}`); };
const shot = (page, n) => page.screenshot({ path: `${__dirname}/screenshots/${n}.png` }).catch(() => {});

async function setup(db) {
  const { rows: [t] } = await db.query(
    `SELECT c.id client_id, co.id company_id FROM ric_clients c JOIN ric_companies co ON co.client_id = c.id WHERE c.client_no = $1`, [T.clientNo]);
  const one = async (sql, args) => (await db.query(sql, args)).rows[0];
  const usd = await one(`SELECT id FROM rim_currencies WHERE client_id = $1 AND company_id = $2 AND currency_id = 'USD'`, [t.client_id, t.company_id]);
  const cashParent = await one(`SELECT id, accounting_std FROM rim_accounts WHERE client_id = $1 AND account_code = '5100'`, [t.client_id]);
  const transitParent = await one(`SELECT parent_id FROM rim_accounts WHERE client_id = $1 AND account_code = '3700'`, [t.client_id]);
  const acct = async (code, name, nature, ccy, parent) => {
    const existing = await one(`SELECT id FROM rim_accounts WHERE client_id = $1 AND company_id = $2 AND account_code = $3`, [t.client_id, t.company_id, code]);
    if (existing) return existing.id;
    return (await one(`INSERT INTO rim_accounts (client_id, company_id, account_code, account_name, parent_id, posting_allowed,
                        account_nature, account_currency_id, accounting_std, is_active, is_deleted)
                       VALUES ($1,$2,$3,$4,$5,true,$6,$7,$8,true,false) RETURNING id`,
      [t.client_id, t.company_id, code, name, parent, nature, ccy, cashParent.accounting_std])).id;
  };
  await acct('5100090', 'QA Shop2 Cash USD', 'Cash', usd.id, cashParent.id);
  await acct('5100091', 'QA Main Store Cash USD', 'Cash', usd.id, cashParent.id);
  const transit = await acct('3790', 'QA Cash in Transit', 'General', null, transitParent.parent_id);

  const lt = await one(`SELECT id FROM rim_account_link_types WHERE link_key = 'CASH_IN_TRANSIT_ACCOUNT'`);
  await db.query(`INSERT INTO rim_account_link_setup (client_id, company_id, link_type_id, link_type) VALUES ($1,$2,$3,'COMPANY')
                  ON CONFLICT (client_id, company_id, link_type_id) DO UPDATE SET link_type = 'COMPANY'`, [t.client_id, t.company_id, lt.id]);
  await db.query(`DELETE FROM rim_account_link_defaults WHERE client_id = $1 AND company_id = $2 AND link_type_id = $3`, [t.client_id, t.company_id, lt.id]);
  await db.query(`INSERT INTO rim_account_link_defaults (client_id, company_id, link_type_id, link_key_id, account_id) VALUES ($1,$2,$3,NULL,$4)`,
    [t.client_id, t.company_id, lt.id, transit]);

  for (const username of [T.adminUsername, SHOP_USER]) {
    const u = await one(`SELECT id FROM rim_users WHERE client_id = $1 AND username = $2`, [t.client_id, username]);
    for (const fc of ['FN-CSHT', 'FN-CSHR']) {
      const m = await one(`SELECT module_id FROM ric_master_menus WHERE client_id = $1 AND company_id = $2 AND feature_code = $3`, [t.client_id, t.company_id, fc]);
      await db.query(`INSERT INTO ric_user_menus (client_id, company_id, user_id, module_id, feature_code, view_allowed, add_allowed, edit_allowed, approve_allowed, is_active, is_deleted)
                      SELECT $1,$2,$3,$4,$5,true,true,true,true,true,false
                      WHERE NOT EXISTS (SELECT 1 FROM ric_user_menus WHERE user_id = $3 AND feature_code = $5 AND company_id = $2)`,
        [t.client_id, t.company_id, u.id, m.module_id, fc]);
    }
  }
  return { ...t, transit };
}

async function login(browser, { email, clientNo, username, password }) {
  const page = await (await browser.newContext({ viewport: { width: 1366, height: 900 } })).newPage();
  page.setDefaultTimeout(20000);
  await page.goto(`${BASE_URL}/#/login`);
  await enableSemantics(page);
  if (email) {
    await typeInto(page, 'Email', email);
  } else {
    await textVisible(page, 'Sign in with Client ID instead').click();
    await page.waitForTimeout(400);
    await typeInto(page, 'Client ID', clientNo);
    await typeInto(page, 'Username', username);
  }
  await typeInto(page, 'Password', password);
  await page.getByRole('button', { name: 'Sign In', exact: true }).click();
  await textVisible(page, 'Quick Access').waitFor({ timeout: 30000 });
  await dismissFirstLoginWelcomeIfPresent(page);
  return page;
}

// Field labels are drawn upper-case; match case-insensitively.
const label = (page, text) => page.locator(`[aria-label*="${text}" i]:not(flt-announcement-polite), :text("${text}"):not(flt-announcement-polite)`).first();

// Opens a FinanceAccountPicker (dialog mode on desktop), searches, picks.
async function pickAccount(page, fieldLabel, search, optionText) {
  await label(page, fieldLabel).click();
  await page.waitForTimeout(700);
  await page.keyboard.type(search, { delay: 30 });
  await page.waitForTimeout(700);
  await textVisible(page, optionText).last().click();
  await page.waitForTimeout(500);
}

async function pickDropdown(page, fieldLabel, optionText) {
  await label(page, fieldLabel).click();
  await page.waitForTimeout(600);
  await textVisible(page, optionText).last().click();
  await page.waitForTimeout(400);
}

// SakalFieldCard renders its label as separate text, so the input has no
// accessible name: type into the input sitting directly under the label.
async function typeUnderLabel(page, label, value) {
  const lb = await page.locator(`[aria-label*="${label}" i], :text("${label}")`).first().boundingBox();
  const inputs = page.locator('input');
  let best = null, bestDy = 1e9;
  for (let i = 0; i < await inputs.count(); i++) {
    const b = await inputs.nth(i).boundingBox();
    if (!b) continue;
    const dy = b.y - lb.y;
    const dx = Math.abs((b.x + b.width / 2) - (lb.x + lb.width / 2));
    if (dy > -10 && dy < 45 && dx < bestDy) { bestDy = dx; best = inputs.nth(i); }
  }
  if (!best) throw new Error(`no input under "${label}"`);
  await best.click();
  await page.waitForTimeout(150);
  await page.keyboard.type(value, { delay: 30 });
}

async function clickButton(page, name) {
  await page.getByRole('button', { name, exact: true }).first().click();
}

(async () => {
  const db = new Client({ connectionString: process.env.SAKAL_DEV_DB_URL, ssl: { rejectUnauthorized: false } });
  await db.connect();
  const env = await setup(db);
  const browser = await chromium.launch({ headless: true });
  let transferNo = null, receiptNo = null;

  // ── 1. Shop user sends the cash ───────────────────────────────────────────
  try {
    const shop = await login(browser, { clientNo: T.clientNo, username: SHOP_USER, password: SHOP_PASSWORD });
    await shop.goto(`${BASE_URL}/#/finance/cash-transfer-entry`);
    await shop.waitForTimeout(3000);
    await shot(shop, 'ct-01-new');
    if (!(await textVisible(shop, SHOP_LOCATION).isVisible({ timeout: 3000 }).catch(() => false))) {
      throw new Error(`From Location is not preset to ${SHOP_LOCATION}`);
    }
    await pickDropdown(shop, 'To Location', 'Main Store');
    await shot(shop, 'ct-01b-to-picked');
    await pickAccount(shop, 'Paid From (Cash / Bank)', 'QA Shop2', 'QA Shop2 Cash USD');
    await typeUnderLabel(shop, 'Amount', AMOUNT);
    await shop.waitForTimeout(300);
    await shot(shop, 'ct-02-filled');
    await clickButton(shop, 'Save Draft');
    await shop.waitForTimeout(3000);
    const { rows: [saved] } = await db.query(
      `SELECT transfer_no, status, amount FROM rih_cash_transfers WHERE client_id = $1 ORDER BY created_at DESC LIMIT 1`, [env.client_id]);
    if (!saved || Number(saved.amount) !== Number(AMOUNT)) throw new Error(`draft not saved as expected: ${JSON.stringify(saved)}`);
    transferNo = saved.transfer_no;
    pass(`Shop user saved Cash Transfer ${transferNo} (${AMOUNT} USD, draft)`);

    await clickButton(shop, 'Approve');
    await shop.waitForTimeout(800);
    await shop.getByRole('button', { name: 'Approve', exact: true }).last().click();
    await shop.waitForTimeout(3500);
    await shot(shop, 'ct-03-approved');
    const { rows: [ap] } = await db.query(`SELECT status FROM rih_cash_transfers WHERE client_id = $1 AND transfer_no = $2`, [env.client_id, transferNo]);
    if (ap.status !== 'APPROVED') throw new Error(`status is ${ap.status}`);
    pass('Shop user approved it — status In Transit');
  } catch (e) { fail('Shop user sends cash', e); }

  // ── 2. Admin receives it at Main Store ────────────────────────────────────
  try {
    if (!transferNo) throw new Error('no transfer to receive');
    const admin = await login(browser, { email: T.adminEmail, password: T.adminPassword });
    await admin.goto(`${BASE_URL}/#/finance/cash-transfer-receipt-entry`);
    await admin.waitForTimeout(3500);
    await pickDropdown(admin, 'Against Cash Transfer', transferNo);
    await pickAccount(admin, 'Received Into (Cash / Bank)', 'QA Main', 'QA Main Store Cash USD');
    await shot(admin, 'ct-04-receipt-filled');
    await clickButton(admin, 'Save Draft');
    await admin.waitForTimeout(3500);
    await clickButton(admin, 'Approve');
    await admin.waitForTimeout(800);
    await admin.getByRole('button', { name: 'Approve', exact: true }).last().click();
    await admin.waitForTimeout(3500);
    await shot(admin, 'ct-05-receipt-approved');
    const { rows: [r] } = await db.query(
      `SELECT r.receipt_no, r.status, t.status AS transfer_status FROM rih_cash_transfer_receipts r
         JOIN rih_cash_transfers t ON t.client_id = r.client_id AND t.transfer_no = r.source_transfer_no
        WHERE r.client_id = $1 AND r.source_transfer_no = $2`, [env.client_id, transferNo]);
    if (!r || r.status !== 'APPROVED' || r.transfer_status !== 'RECEIVED') throw new Error(JSON.stringify(r));
    receiptNo = r.receipt_no;
    pass(`Admin received it with ${receiptNo}; transfer now Received`);
  } catch (e) { fail('Admin receives at Main Store', e); }

  // ── 3. Ledger ─────────────────────────────────────────────────────────────
  try {
    if (!receiptNo) throw new Error('no receipt');
    const { rows } = await db.query(
      `SELECT h.voucher_type_code, l.trans_nature, a.account_code, l.trans_amount::numeric(18,2) amt, loc.location_name
         FROM rih_finance_headers h
         JOIN rid_finance_lines l ON l.client_id = h.client_id AND l.trans_no = h.trans_no AND l.trans_date = h.trans_date AND l.location_id = h.location_id
         JOIN rim_accounts a ON a.id = l.account_id
         JOIN ric_locations loc ON loc.id = h.location_id
        WHERE h.client_id = $1 AND h.source_doc_no IN ($2, $3) ORDER BY h.voucher_type_code DESC, l.trans_nature DESC`,
      [env.client_id, transferNo, receiptNo]);
    rows.forEach(r => console.log(`    ${r.voucher_type_code} ${r.trans_nature} ${r.account_code} ${r.amt} @ ${r.location_name}`));
    const sig = rows.map(r => `${r.voucher_type_code}:${r.trans_nature}:${r.account_code}:${r.amt}:${r.location_name}`).join(' ');
    const expected = `CSTP:DR:3790:150.00:${SHOP_LOCATION} CSTP:CR:5100090:150.00:${SHOP_LOCATION} CSRP:DR:5100091:150.00:Main Store CSRP:CR:3790:150.00:Main Store`;
    if (sig !== expected) throw new Error(`unexpected postings: ${sig}`);
    pass('Ledger: shop posts transit/cash, Main Store posts cash/transit, 150 each side');
  } catch (e) { fail('Ledger check', e); }

  await browser.close();
  await db.end();
  const failed = results.filter(r => !r).length;
  console.log(`\n${results.length - failed}/${results.length} passed`);
  process.exit(failed ? 1 : 0);
})().catch(e => { console.error('FATAL', e); process.exit(1); });
