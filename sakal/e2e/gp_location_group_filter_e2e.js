// Item-wise Gross Profit: the "Location Group" filter (migration 243) shows,
// can be picked, and the report runs with it. A temporary group holding the
// test tenant's Main Store is created for the run and always removed after.
const { chromium } = require('playwright');
require('./helpers/env');
const { Client } = require('pg');
const { enableSemantics, textVisible, typeInto, dismissFirstLoginWelcomeIfPresent } = require('./helpers/flutter');

const BASE_URL = 'http://localhost:8099';
const T = require('./.test_tenant.json');
const GROUP_NAME = 'QA GP Group 243';

(async () => {
  const db = new Client({ connectionString: process.env.SAKAL_DEV_DB_URL, ssl: { rejectUnauthorized: false } });
  await db.connect();
  const { rows: [t] } = await db.query(
    `SELECT c.id client_id, co.id company_id, l.id main_id, l.group_id old_group
       FROM ric_clients c JOIN ric_companies co ON co.client_id = c.id
       JOIN ric_locations l ON l.client_id = c.id AND l.location_name = 'Main Store'
      WHERE c.client_no = $1`, [T.clientNo]);
  const { rows: [g] } = await db.query(
    `INSERT INTO ric_location_groups (client_id, company_id, group_code, group_name, is_active)
     VALUES ($1, $2, 'QAGP243', $3, true) RETURNING id`, [t.client_id, t.company_id, GROUP_NAME]);
  await db.query(`UPDATE ric_locations SET group_id = $1 WHERE id = $2`, [g.id, t.main_id]);
  const { rows: [expected] } = await db.query(
    `SELECT row_count FROM fn_item_gross_profit_totals($1, $2, p_location_group_id => $3, p_status => 'APPROVED')`,
    [t.client_id, t.company_id, g.id]);

  let ok = true;
  const step = (cond, msg) => { console.log(`${cond ? 'PASS' : 'FAIL'}: ${msg}`); ok = ok && cond; };
  const browser = await chromium.launch({ headless: true });
  try {
    const page = await (await browser.newContext({ viewport: { width: 1366, height: 900 } })).newPage();
    page.setDefaultTimeout(20000);
    const calls = [];
    page.on('response', async r => { if (/gross_profit|v_sales_gross_profit_lines/.test(r.url())) calls.push({ url: r.url(), status: r.status(), body: r.request().postData() || '' }); });
    await page.goto(`${BASE_URL}/#/login`);
    await enableSemantics(page);
    await typeInto(page, 'Email', T.adminEmail);
    await typeInto(page, 'Password', T.adminPassword);
    await page.getByRole('button', { name: 'Sign In', exact: true }).click();
    await textVisible(page, 'Quick Access').waitFor({ timeout: 30000 });
    await dismissFirstLoginWelcomeIfPresent(page);

    await page.goto(`${BASE_URL}/#/reports/ITEM_GROSS_PROFIT`);
    await page.waitForTimeout(3500);
    const filter = textVisible(page, 'Location Group');
    step(await filter.isVisible({ timeout: 5000 }).catch(() => false), '"Location Group" filter is shown on Item-wise Gross Profit');
    await filter.click();
    await page.waitForTimeout(800);
    await textVisible(page, GROUP_NAME).click();
    await page.waitForTimeout(500);
    await page.waitForTimeout(4000);
    const withGroup = calls.filter(c => c.body.includes(g.id) || c.url.includes(g.id));
    for (const c of withGroup) console.log(`    ${c.status} ${c.url.split('/rest/v1')[1].split('?')[0]}`);
    step(withGroup.length > 0 && withGroup.every(c => c.status === 200), 'report queries carrying the selected group all return HTTP 200');
    await page.screenshot({ path: `${__dirname}/screenshots/gp-location-group.png` });
    const err = await textVisible(page, 'Unable to').isVisible({ timeout: 1000 }).catch(() => false);
    step(!err, 'report runs with the group selected (no error shown)');
    console.log(`expected rows for the group (from the database): ${expected.row_count}`);
  } catch (e) {
    step(false, e.message);
  } finally {
    await db.query(`UPDATE ric_locations SET group_id = $1 WHERE id = $2`, [t.old_group, t.main_id]);
    await db.query(`DELETE FROM ric_location_groups WHERE id = $1`, [g.id]);
    console.log('temporary group removed, Main Store restored');
    await browser.close(); await db.end();
  }
  process.exit(ok ? 0 : 1);
})();
