# Backend-RPC test suite

Primary test method for the screen-by-screen test plan (see
`docs/Unit Testing/test_plans/00_INDEX.md`) as of 2026-09-14 — see
`AUTOMATED_RUN_LOG.md`'s "Strategy pivot" entry and `integration_test/
README.md`'s "OPEN" section for why: `flutter drive` UI automation's login
flow is unreliable in this local environment (confirmed NOT an app bug),
so business-logic correctness is verified by calling the exact same
`fn_save_*`/`fn_approve_*`/`fn_cancel_*` RPCs the UI calls, directly via
`BackendVerifier.rpc()` — no browser, no chromedriver, seconds not minutes.

## Running

**Always pass `--concurrency=1`.** Every file in this folder calls
`resetQaTenant()` against the SAME shared QA tenant — running multiple
files in parallel (`flutter test`'s default) races two resets/saves against
each other and produces spurious 400s. Confirmed live 2026-09-14.

The suite runs against its own dedicated tenant, **SK-53784 "QA Backend Tests"**
(INTER_ENTITY, inter-entity transfers posted as a sale, barcodes on; groups
STORE = Main Store + QA Warehouse 2, SHOPA = Shop A). It was created by
`e2e/seed_backend_tenant.js`, which writes the login and fixture IDs to the
gitignored `e2e/.backend_tenant.json`. Run through the wrapper, which passes
them as `--dart-define`s so no password lives in a committed file:

```powershell
cd e2e
node run_backend_tests.js                                  # whole suite
node run_backend_tests.js test/backend/grn_backend_test.dart   # one file
```

`fn_reset_qa_tenant()` (`backend/scripts/create_qa_reset_function.sql`) wipes
transactions for THIS tenant only — its client/company IDs are hard-coded on
purpose. If the tenant is ever re-seeded, update those two IDs and re-apply the
script. `scenarios/multi_tenant_isolation_scenario_test.dart` registers a new,
permanent tenant, so it only runs with `--dart-define=RUN_TENANT_REGISTRATION=true`
(purge that tenant afterwards with `fn_delete_client_permanently`).


## Pattern for a new screen's test file

1. Grep every migration touching the screen's `fn_save_*`/`fn_approve_*`
   for the CURRENT signature and JSONB field shape (never trust an early
   migration — see CLAUDE.md's "Check Latest Function Signature" rule).
   `p_header`/`p_lines` JSONB keys map 1:1 to what the function's own
   `->>'field_name'` reads — read the function body directly rather than
   guessing from the Flutter screen's field names.
2. Use `CommonRefs.load(verifier)` for the shared product UOM / USD
   currency ID rather than re-querying them.
3. Cover, at minimum: Create (DRAFT) → Approve → the resulting data change
   (stock, GL lines, status) → Immutability (CCC #5 — editing after
   Approve must be rejected) → any save/approve-time validation the
   function itself enforces (grep its `RAISE EXCEPTION`s).
4. This does NOT cover CCC #4 (button state) or #7 (responsive layout) —
   note that explicitly in the test file's doc comment and in
   `00_INDEX.md`'s Open Bugs column, since those need real UI automation.
5. Update `AUTOMATED_RUN_LOG.md` and `00_INDEX.md`'s Status column after
   the test passes.
