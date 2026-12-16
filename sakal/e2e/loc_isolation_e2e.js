// Location data isolation (migration 241) — real browser + real API check.
// Admin (all locations) creates a shop user limited to ONE location through
// the Users screen, then that shop user's API access and screens are checked.
// Uses the test tenant in .test_tenant.json. Run with the release build
// served on :8099 (see README.md).
const { chromium } = require('playwright');
const { execFileSync } = require('child_process');
const path = require('path');
require('./helpers/env');
const { Client } = require('pg');
const { enableSemantics, textVisible, typeInto, dismissFirstLoginWelcomeIfPresent } = require('./helpers/flutter');

const BASE_URL = 'http://localhost:8099';
const T = require('./.test_tenant.json');
const SHOP_LOCATION = process.env.SHOP_LOCATION || 'QA Second Store 70705';
const STAMP = Date.now().toString().slice(-6);
const SHOP_USER = `shopqa${STAMP}`;
const SHOP_PASSWORD = 'ShopTest12345';

const results = [];
const pass = s => { results.push({ s, ok: true }); console.log(`PASS: ${s}`); };
const fail = (s, e) => { results.push({ s, ok: false }); console.log(`FAIL: ${s} -- ${e && e.message || e}`); };
const shot = (page, n) => page.screenshot({ path: `${__dirname}/screenshots/${n}.png` }).catch(() => {});

// Exact-label variant of helpers/flutter.typeInto ("Password *" would also
// match "Confirm Password *").
async function typeExact(page, label, value) {
  await page.getByLabel(label, { exact: true }).click();
  await page.waitForTimeout(150);
  await page.keyboard.type(value, { delay: 30 });
}

async function clickCheckboxBesideText(page, text) {
  const label = textVisible(page, text);
  const lb = await label.boundingBox();
  const boxes = page.getByRole('checkbox');
  let best = null, bestDy = 1e9;
  for (let i = 0; i < await boxes.count(); i++) {
    const b = await boxes.nth(i).boundingBox();
    if (!b) continue;
    const dy = Math.abs((b.y + b.height / 2) - (lb.y + lb.height / 2));
    if (dy < bestDy) { bestDy = dy; best = boxes.nth(i); }
  }
  if (!best || bestDy > 20) throw new Error(`no checkbox on the row of "${text}"`);
  await best.click();
}

(async () => {
  const db = new Client({ connectionString: process.env.SAKAL_DEV_DB_URL, ssl: { rejectUnauthorized: false } });
  await db.connect();
  const { rows: [ten] } = await db.query(`SELECT id FROM ric_clients WHERE client_no = $1`, [T.clientNo]);
  const { rows: locs } = await db.query(`SELECT id, location_name FROM ric_locations WHERE client_id = $1 AND NOT is_deleted`, [ten.id]);
  const shopLoc = locs.find(l => l.location_name === SHOP_LOCATION);
  const otherLoc = locs.find(l => l.location_name !== SHOP_LOCATION);
  const { rows: otherInvoices } = await db.query(
    `SELECT invoice_no FROM rih_sales_invoices WHERE client_id = $1 AND location_id = $2`, [ten.id, otherLoc.id]);
  console.log(`shop location: ${shopLoc.location_name}; other location: ${otherLoc.location_name} (${otherInvoices.length} invoices there)`);

  const browser = await chromium.launch({ headless: true });

  // ── A. Admin creates the shop user through the Users screen ──────────────
  const admin = await (await browser.newContext({ viewport: { width: 1366, height: 900 } })).newPage();
  admin.setDefaultTimeout(20000);
  try {
    await admin.goto(`${BASE_URL}/#/login`);
    await enableSemantics(admin);
    await typeInto(admin, 'Email', T.adminEmail);
    await typeInto(admin, 'Password', T.adminPassword);
    await admin.getByRole('button', { name: 'Sign In', exact: true }).click();
    // Wait for the post-login redirect to land, or a goto() right after it
    // gets overridden back to the dashboard.
    await textVisible(admin, 'Quick Access').waitFor({ timeout: 30000 });
    await dismissFirstLoginWelcomeIfPresent(admin);
    pass('Admin (all locations) logs in');
  } catch (e) { fail('Admin login', e); await shot(admin, 'iso-a1-fail'); }

  try {
    await admin.goto(`${BASE_URL}/#/setup/users`);
    await admin.waitForTimeout(2500);
    await admin.getByRole('button', { name: 'Add User', exact: true }).first().click();
    await admin.waitForTimeout(1200);
    const sw = textVisible(admin, 'Access to all locations');
    await sw.waitFor();
    const checked = await sw.getAttribute('aria-checked');
    await shot(admin, 'iso-a2-new-user-dialog');
    if (checked === 'true') throw new Error('switch is ON by default for a new user');
    pass('New-user dialog shows "Access to all locations", OFF by default');

    await typeExact(admin, 'Full Name *', 'Shop QA User');
    await typeExact(admin, 'Username *', SHOP_USER);
    await typeExact(admin, 'Password *', SHOP_PASSWORD);
    await typeExact(admin, 'Confirm Password *', SHOP_PASSWORD);
    await clickCheckboxBesideText(admin, SHOP_LOCATION);
    await admin.waitForTimeout(300);
    await shot(admin, 'iso-a3-filled');
    await admin.getByRole('button', { name: 'Add User', exact: true }).last().click();
    await admin.waitForTimeout(3500);
    await shot(admin, 'iso-a4-after-save');

    const { rows: [u] } = await db.query(
      `SELECT id, all_locations, default_location_id FROM rim_users WHERE client_id = $1 AND username = $2`, [ten.id, SHOP_USER]);
    if (!u) throw new Error('user row not created');
    const { rows: acc } = await db.query(
      `SELECT location_id FROM ric_user_location_access WHERE user_id = $1 AND is_active AND NOT is_deleted`, [u.id]);
    if (u.all_locations) throw new Error('user saved with all_locations = true');
    if (acc.length !== 1 || acc[0].location_id !== shopLoc.id) throw new Error(`expected exactly ${SHOP_LOCATION}, got ${JSON.stringify(acc)}`);
    pass(`Shop user ${SHOP_USER} saved: all_locations=false, access = ${SHOP_LOCATION} only`);
    // Test convenience only: skip the forced first-login password change.
    await db.query(`UPDATE rim_users SET must_change_password = false WHERE id = $1`, [u.id]);
  } catch (e) { fail('Create shop user via Users screen', e); await shot(admin, 'iso-a-fail'); }

  // ── B. Shop user through the real API ─────────────────────────────────────
  try {
    const out = execFileSync(process.execPath, [
      process.env.API_CHECK_JS, path.join(__dirname, '../lib/core/config/app_config.dart'),
      T.clientNo, SHOP_USER, SHOP_PASSWORD, otherLoc.id,
    ], { encoding: 'utf8' });
    console.log(out.trim().split('\n').map(l => '    ' + l).join('\n'));
    const rowsOf = label => Number((out.match(new RegExp(`${label}\\s+HTTP 200\\s+rows=(\\d+)`)) || [])[1]);
    if (!/role=authenticated_scoped/.test(out)) throw new Error('token does not carry the scoped role');
    if (rowsOf('sales invoices') !== 0) throw new Error('shop user can see the other location\'s invoices');
    if (rowsOf('all locations \\(master\\)') !== locs.length) throw new Error('location master should stay fully visible');
    if (!/HTTP 403 code=42501/.test(out)) throw new Error('write at the other location was not refused');
    pass('API: scoped role, 0 of the other location\'s invoices, write at the other location refused (42501)');
  } catch (e) { fail('Shop user API access', e); }

  // ── C. Shop user in the browser ───────────────────────────────────────────
  const shop = await (await browser.newContext({ viewport: { width: 1366, height: 900 } })).newPage();
  shop.setDefaultTimeout(20000);
  try {
    await shop.goto(`${BASE_URL}/#/login`);
    await enableSemantics(shop);
    await textVisible(shop, 'Sign in with Client ID instead').click();
    await shop.waitForTimeout(500);
    await typeInto(shop, 'Client ID', T.clientNo);
    await typeInto(shop, 'Username', SHOP_USER);
    await typeInto(shop, 'Password', SHOP_PASSWORD);
    await shop.getByRole('button', { name: 'Sign In', exact: true }).click();
    await textVisible(shop, 'Quick Access').waitFor({ timeout: 30000 }).catch(() => {});
    await shot(shop, 'iso-c1-after-login');
    const still = await shop.getByRole('button', { name: 'Sign In', exact: true }).isVisible({ timeout: 2000 }).catch(() => false);
    if (still) throw new Error('still on the login screen');
    pass('Shop user logs in');
  } catch (e) { fail('Shop user login', e); await shot(shop, 'iso-c1-fail'); }

  try {
    await shop.goto(`${BASE_URL}/#/sales/invoices`);
    await shop.waitForTimeout(3000);
    await shot(shop, 'iso-c2-invoice-list');
    for (const inv of otherInvoices) {
      if (await textVisible(shop, inv.invoice_no).isVisible({ timeout: 300 }).catch(() => false)) {
        throw new Error(`${inv.invoice_no} (other location) is visible`);
      }
    }
    pass(`Sales Invoice list hides all ${otherInvoices.length} invoices of ${otherLoc.location_name}`);
  } catch (e) { fail('Invoice list isolation', e); }

  try {
    await shop.goto(`${BASE_URL}/#/purchase/grn-entry`);
    await shop.waitForTimeout(3500);
    await textVisible(shop, SHOP_LOCATION).click();
    await shop.waitForTimeout(800);
    await shot(shop, 'iso-c3-grn-location-dropdown');
    const otherShown = await textVisible(shop, otherLoc.location_name).isVisible({ timeout: 800 }).catch(() => false);
    if (otherShown) throw new Error(`${otherLoc.location_name} offered in the GRN location picker`);
    pass(`GRN location picker offers only ${SHOP_LOCATION}`);
    await shop.keyboard.press('Escape');
  } catch (e) { fail('GRN location picker', e); }

  try {
    const { rows: tr } = await db.query(
      `SELECT transfer_no FROM rih_stock_transfers WHERE client_id = $1 AND ($2 IN (from_location_id, to_location_id))`, [ten.id, shopLoc.id]);
    await shop.goto(`${BASE_URL}/#/inventory/transfers`);
    await shop.waitForTimeout(3000);
    await shot(shop, 'iso-c4-transfer-list');
    for (const t of tr) {
      if (!(await textVisible(shop, t.transfer_no).isVisible({ timeout: 2000 }).catch(() => false))) {
        throw new Error(`${t.transfer_no} involving ${SHOP_LOCATION} is not visible`);
      }
    }
    pass(`Stock Transfer list shows the ${tr.length} transfer(s) involving ${SHOP_LOCATION}`);
  } catch (e) { fail('Transfer list (from-or-to rule)', e); }

  // ── D. Admin still sees everything ───────────────────────────────────────
  try {
    await admin.goto(`${BASE_URL}/#/sales/invoices`);
    await admin.waitForTimeout(3000);
    if (otherInvoices.length && !(await textVisible(admin, otherInvoices[0].invoice_no).isVisible({ timeout: 3000 }).catch(() => false))) {
      throw new Error(`admin cannot see ${otherInvoices[0].invoice_no}`);
    }
    pass('Admin still sees every location\'s invoices');
  } catch (e) { fail('Admin unaffected', e); await shot(admin, 'iso-d-fail'); }

  await browser.close();
  await db.end();
  const failed = results.filter(r => !r.ok).length;
  console.log(`\n${results.length - failed}/${results.length} passed`);
  process.exit(failed ? 1 : 0);
})().catch(e => { console.error('FATAL', e); process.exit(1); });
