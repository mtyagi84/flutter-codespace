// Runs the backend-RPC test suite (test/backend/) against the tenant created by
// seed_backend_tenant.js, reading its login + fixture IDs from the gitignored
// .backend_tenant.json so no password ever lands in a committed file.
// Usage: node run_backend_tests.js [test path, default test/backend/]
const { spawnSync } = require('child_process');
const path = require('path');
const t = require('./.backend_tenant.json');

const target = process.argv[2] || 'test/backend/';
const defines = {
  QA_CLIENT_NO: t.clientNo,
  QA_USERNAME: t.username,
  QA_PASSWORD: t.password,
  QA_LOCATION_ID: t.locationId,
  QA_PRODUCT_ID: t.productId,
  QA_CUSTOMER_ID: t.customerId,
  QA_SUPPLIER_ID: t.supplierId,
  QA_STOCK_ACCOUNT_ID: t.stockAccountId,
};
const args = ['test', target, '--concurrency=1', '--reporter=expanded',
  ...Object.entries(defines).map(([k, v]) => `--dart-define=${k}=${v}`)];
const res = spawnSync('flutter', args, { cwd: path.join(__dirname, '..'), stdio: 'inherit', shell: true });
process.exit(res.status ?? 1);
