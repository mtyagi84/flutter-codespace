// Company screen: the "Stock transfers between entities" choice (migration 242)
// appears only under Independent Entities and shows the saved value. The test
// tenant is SIMPLE, so it is switched to INTER_ENTITY for the check and always
// restored afterwards.
const { chromium } = require('playwright');
require('./helpers/env');
const { Client } = require('pg');
const { enableSemantics, textVisible, typeInto, dismissFirstLoginWelcomeIfPresent } = require('./helpers/flutter');

const BASE_URL = 'http://localhost:8099';
const T = require('./.test_tenant.json');

(async () => {
  const db = new Client({ connectionString: process.env.SAKAL_DEV_DB_URL, ssl: { rejectUnauthorized: false } });
  await db.connect();
  const { rows: [co] } = await db.query(
    `SELECT co.id, co.inter_location_model, co.inter_entity_transfer_posting
       FROM ric_companies co JOIN ric_clients c ON c.id = co.client_id WHERE c.client_no = $1`, [T.clientNo]);
  let ok = true;
  const browser = await chromium.launch({ headless: true });
  try {
    await db.query(`UPDATE ric_companies SET inter_location_model = 'INTER_ENTITY', inter_entity_transfer_posting = 'STOCK_ONLY' WHERE id = $1`, [co.id]);
    const page = await (await browser.newContext({ viewport: { width: 1366, height: 1400 } })).newPage();
    page.setDefaultTimeout(20000);
    await page.goto(`${BASE_URL}/#/login`);
    await enableSemantics(page);
    await typeInto(page, 'Email', T.adminEmail);
    await typeInto(page, 'Password', T.adminPassword);
    await page.getByRole('button', { name: 'Sign In', exact: true }).click();
    await textVisible(page, 'Quick Access').waitFor({ timeout: 30000 });
    await dismissFirstLoginWelcomeIfPresent(page);
    await page.goto(`${BASE_URL}/#/setup/company`);
    await page.waitForTimeout(3000);
    const heading = textVisible(page, 'Stock transfers between entities');
    await heading.scrollIntoViewIfNeeded();
    await page.waitForTimeout(500);
    await page.screenshot({ path: `${__dirname}/screenshots/iet-company-setting.png` });
    for (const t of ['Stock transfers between entities', 'Post as an inter-entity sale', 'Move stock only']) {
      const v = await textVisible(page, t).isVisible({ timeout: 3000 }).catch(() => false);
      console.log(`${v ? 'PASS' : 'FAIL'}: "${t}" shown under Independent Entities`);
      ok = ok && v;
    }
  } catch (e) {
    ok = false; console.log('FAIL:', e.message);
  } finally {
    await db.query(`UPDATE ric_companies SET inter_location_model = $2, inter_entity_transfer_posting = $3 WHERE id = $1`,
      [co.id, co.inter_location_model, co.inter_entity_transfer_posting]);
    console.log(`restored tenant to ${co.inter_location_model}/${co.inter_entity_transfer_posting}`);
    await browser.close(); await db.end();
  }
  process.exit(ok ? 0 : 1);
})();
