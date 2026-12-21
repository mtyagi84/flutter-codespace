// Exchange Rates "Copy to Locations…" (migration 250), on the backend test tenant
// (3 locations, admin with add/edit on Exchange Rates).
// Setup today: Main Store USD->CDF 2825; Shop A has no rate; QA Warehouse 2 has
// its own 2700. Then, from Main Store:
//   1. Dialog lists both other locations with what each already has.
//   2. Copy with "Keep rates a location already has" ticked -> Shop A gets 2825,
//      QA Warehouse 2 keeps 2700.
//   3. Copy again with it unticked -> QA Warehouse 2 becomes 2825.
// Restores every location to 2825 for today at the end.
const { chromium } = require('playwright');
require('./helpers/env');
const { Client } = require('pg');
const { enableSemantics, textVisible, typeInto, dismissFirstLoginWelcomeIfPresent } = require('./helpers/flutter');

const BASE_URL = 'http://localhost:8099';
const T = require('./.backend_tenant.json');
const results = [];
const pass = s => { results.push(true); console.log(`PASS: ${s}`); };
const fail = (s, e) => { results.push(false); console.log(`FAIL: ${s} -- ${e && e.message || e}`); };

(async () => {
  const db = new Client({ connectionString: process.env.SAKAL_DEV_DB_URL, ssl: { rejectUnauthorized: false } });
  await db.connect();
  const today = new Date().toISOString().slice(0, 10);
  const rateAt = async loc => {
    const r = (await db.query(`SELECT exchange_rate FROM rim_exchange_rates WHERE location_id = $1 AND rate_date = $2
                                 AND from_currency = 'USD' AND to_currency = 'CDF' AND NOT is_deleted`, [loc, today])).rows[0];
    return r ? Number(r.exchange_rate) : null;
  };
  const setRate = async (loc, rate) => {
    if (rate == null) {
      await db.query(`DELETE FROM rim_exchange_rates WHERE location_id = $1 AND rate_date = $2`, [loc, today]);
      return;
    }
    await db.query(
      `INSERT INTO rim_exchange_rates (client_id, company_id, location_id, rate_date, from_currency, to_currency,
                                       buying_rate, selling_rate, exchange_rate, source)
       VALUES ($1, $2, $3, $4, 'USD', 'CDF', $5, $5, $5, 'MANUAL')
       ON CONFLICT (client_id, company_id, location_id, rate_date, from_currency, to_currency)
       DO UPDATE SET exchange_rate = excluded.exchange_rate, buying_rate = excluded.buying_rate,
                     selling_rate = excluded.selling_rate, is_deleted = false`,
      [T.clientId, T.companyId, loc, today, rate]);
  };
  await setRate(T.locationId, 2825);
  await setRate(T.shopLocationId, null);
  await setRate(T.warehouseLocationId, 2700);

  const browser = await chromium.launch({ headless: true });
  try {
    const page = await (await browser.newContext({ viewport: { width: 1366, height: 1000 } })).newPage();
    page.setDefaultTimeout(20000);
    await page.goto(`${BASE_URL}/#/login`);
    await enableSemantics(page);
    const adminEmail = (await db.query(`SELECT email FROM rim_users WHERE company_id = $1 AND username = $2`,
      [T.companyId, T.username])).rows[0].email;
    await typeInto(page, 'Email', adminEmail);
    await typeInto(page, 'Password', T.password);
    await page.getByRole('button', { name: 'Sign In', exact: true }).click();
    await textVisible(page, 'Quick Access').waitFor({ timeout: 30000 });
    await dismissFirstLoginWelcomeIfPresent(page);
    await page.goto(`${BASE_URL}/#/finance/exchange-rates`);
    await page.waitForTimeout(5000);

    const openDialog = async () => {
      await page.getByRole('button', { name: /Copy to Locations/i }).first().click();
      await textVisible(page, 'Copy Rates to Other Locations').waitFor({ timeout: 15000 });
      await page.waitForTimeout(800);
    };
    await openDialog();
    const shopHint = await textVisible(page, 'No rate for this date yet').isVisible({ timeout: 3000 }).catch(() => false);
    const whHint = await textVisible(page, 'Has: CDF 2700').isVisible({ timeout: 3000 }).catch(() => false);
    await page.screenshot({ path: `${__dirname}/screenshots/exchange-copy-dialog.png` });
    if (!shopHint || !whHint) throw new Error(`dialog hints missing (Shop A "no rate": ${shopHint}, Warehouse "Has: CDF 2700": ${whHint})`);
    pass('Dialog lists the other locations with what each already has');

    await page.getByRole('button', { name: /Copy to 2 locations/i }).click();
    await page.waitForTimeout(4000);
    const [s1, w1] = [await rateAt(T.shopLocationId), await rateAt(T.warehouseLocationId)];
    if (s1 !== 2825 || w1 !== 2700) throw new Error(`keep-existing copy: Shop A ${s1}, Warehouse ${w1}`);
    pass('Keep-existing copy: Shop A gets 2825, QA Warehouse 2 keeps its own 2700');

    await openDialog();
    await page.getByRole('checkbox', { name: /Keep rates a location already has/i }).click();
    await page.waitForTimeout(400);
    await page.getByRole('button', { name: /Copy to 2 locations/i }).click();
    await page.waitForTimeout(4000);
    await page.screenshot({ path: `${__dirname}/screenshots/exchange-copy-done.png` });
    const w2 = await rateAt(T.warehouseLocationId);
    if (w2 !== 2825) throw new Error(`overwrite copy: Warehouse ${w2}`);
    pass('Overwrite copy: QA Warehouse 2 now 2825');
  } catch (e) {
    fail('Exchange rate copy UI', e);
  } finally {
    for (const loc of [T.locationId, T.shopLocationId, T.warehouseLocationId]) await setRate(loc, 2825);
    await browser.close();
    await db.end();
  }
  const failed = results.filter(r => !r).length;
  console.log(`\n${results.length - failed}/${results.length} passed`);
  process.exit(failed ? 1 : 0);
})().catch(e => { console.error('FATAL', e); process.exit(1); });
