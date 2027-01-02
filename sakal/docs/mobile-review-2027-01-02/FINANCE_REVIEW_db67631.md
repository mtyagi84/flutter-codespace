# Finance mobile review · 2 January 2027

**Recommendation — return two reproduced issues to development and verify bill settlement before sign-off.** The mobile presentation is broadly consistent with the accepted Payment and Receipt template. Keep the current design and focus on data integrity and permissions.

[Inspect the 18 Flutter renders](Finance-review-db67631/README.md) · [Two regression tests](Finance-regressions-db67631.patch) · [Developer guide](../../docs/mobile_finance_ui.md) · [QA handoff](README.md#qa-handoff)

## Evidence and scope

The checkout advanced nine commits from `2c965d6` through [db67631](https://github.com/mtyagi84/flutter-codespace/commit/db676313a6f623eb91e61b28b9bd41cd01008673) by fast-forward. The developer's guide at this revision describes the rollout and asks whether a journal settlement actually reduces a bill. The December device review predates these changes.

- **Existing suite.** Focused Dart analysis returned no issues. All 206 tests across `test/features/finance` and the shared paged-list controller run passed. The 74 touch scenarios are a subset. The suite covers repository fakes, permissions, review actions, voucher payloads, controller logic and simulated offline queues.
- **Additional layouts.** Replayed the touch fixtures in an isolated copy with the project test configuration. Checked one initial state per screen at 320 × 640, 844 × 390, 1280 × 850 touch, 760 × 360 with a 200-pixel keyboard inset, and 320 × 640 at 1.4× text. The 74 replayed scenarios passed. The statement entry fixture opens through a launcher, so I checked its mounted form separately across the five settings. No layout exception in those 90 screen and size combinations. A simulated inset cannot prove keyboard reachability on hardware.
- **Visuals.** The gallery uses the real Flutter screen widgets, app shell, test fixtures, Roboto and mock services at 390 × 844. Each picture represents one state. It cannot establish every loaded, error or dialog state. No real tenant records, live posting, physical devices, new APK or database changes were involved.
- **New negative cases.** The two additional tests both fail on this revision. The test-only patch applies cleanly from the Git root with `git apply --check`. Its tests were run in isolated copies of the two test files. No changes were applied to tracked tests. Run the patched bank reconciliation and exchange rate touch suites after fixes. Keep the original happy-path tests.

## F1 · High · Old rates can be submitted for the wrong store

**Reproduced with a fake repository.** Load Central store with CDF 2,800. Select East store and simulate its rates request failing. The error appears, yet the old fields and Review remain available. Review → Save rates submitted CDF 2,800 with East's location ID to the fake repository. This is a request payload defect. No live write was attempted.

**Cause.** [exchange_rate_touch.dart](../../lib/features/finance/presentation/screens/exchange_rate_touch.dart#L18) changes the location first. Review checks for existing rows at line 32. [exchange_rate_screen.dart](../../lib/features/finance/presentation/screens/exchange_rate_screen.dart#L239) ignores stale successes but retains prior rows on failure at lines 273–276. Save builds the request with the current location and date at lines 338–354.

**Retest requirement.** Associate loaded values with their company, location, date and base currency. On a switch, either restore the last successful selection or clear prior values and block review, copy and save until the requested context succeeds. Guard the save method as well as the button. Test a failed date change, retry, unsaved edits, previous-date copy and two quick location changes with out-of-order responses. Confirm the displayed and persisted context agree.

## F2 · High · Bank Reconciliation checks Bank Statement access

**Reproduced with two explicit menu features.** A user with add and edit on Bank Statements and read-only Bank Reconciliation saw one Auto-match action and two Book this actions on the synthetic statement lines. Expected counts were zero and zero. The test measures control visibility. Actual server authorization remains unverified.

**Cause.** [BankReconciliationMatchingScreen](../../lib/features/finance/presentation/screens/bank_reconciliation_matching_screen.dart#L74) reads `RouteNames.bankStatements`. Matching uses add or edit, and booking uses add. The [existing test](../../test/features/finance/bank_reconciliation_touch_test.dart#L100) also assigns statement permissions. [Migration 174](../../backend/migrations/174_bank_reconciliation_schema.sql#L427) defines distinct FN-BST and FN-BRM features. This route choice predates this pull.

**Retest requirement.** Use the reconciliation feature for matching. Verify the additional journal permissions needed for Book this and avoid enabling privileged actions on a missing feature. Test opposite role combinations, read-only for both and missing feature, including confirm actions and the test backend. A missing feature can fall back to add and edit in [ScreenPermissionMixin](../../lib/core/utils/screen_permission_mixin.dart#L36).

## F3 · High · Journal settlement requires a backend decision and proof

**Verified in repository source.** [Journal entry](../../lib/features/finance/presentation/screens/journal_voucher_entry_screen.dart#L540) sets `is_on_account` to true. Lines 584–586, 615–617 and 636–638 copy the selected transaction number and date into bill fields. The picker displays the bill reference. [Migration 050](../../backend/migrations/050_grn_vat_deferral_and_line_traceability.sql#L158) persists the header flag. [Migration 113](../../backend/migrations/113_finance_voucher_prv_branch_restore.sql#L166) puts settlement insertion and the finance-line update inside `IF NOT v_header.is_on_account`. On that checked-in path the journal skips the settlement block. [Pending bills](../../backend/migrations/117_pending_bills_report_columns.sql#L49) subtracts the recorded settlements. The deployed function, additional triggers and final balances are unverified.

**Check before sign-off.** On a test company, create a 100 bill whose invoice reference differs from its voucher number. Settle 30 through the journal. If settlement is intended, confirm exactly one linked payment of 30, a remaining balance of 70, and the same result after reopen and retry. Repeat with a journal containing both a new bill and a settlement. Changing the header flag alone could settle the wrong lines. Decide with the backend owner which lines create bills and which settle them. Avoid promising settlement through a mobile label until this is proven.

### Related checks on shared logic

- **Payment and Receipt identity.** [Voucher entry](../../lib/features/finance/presentation/screens/finance_voucher_entry_screen.dart#L930) sends invoice number and date. The posting function uses these fields to look up a **transaction** number and date. The view groups by invoice number, with no date in the settlement grouping. The saved allocation map is keyed by number at lines 487–488. Test a supplier bill with an external reference, partial payments and a repeated reference on different dates where permitted. Compare pending view, ledger settled amount and both currency amounts. This is a compatibility risk, without proof of a live discrepancy.
- **Journal cache.** [Journal lines 622–646](../../lib/features/finance/presentation/screens/journal_voucher_entry_screen.dart#L622) can save twice to fill a generated reference, then send the first-pass lines to the local cache. The offline branch at lines 572–577 documents a missing-reference limitation. Reopen the same voucher online, from cache and after synchronization. Verify the generated reference, including an interrupted second save. Do not infer offline equivalence from queue tests.

## Screen coverage

Paths below are in [lib/features/finance/presentation/screens](../../lib/features/finance/presentation/screens/). Each name ends in `_screen.dart`. Paired rows cover both the register and editor. Tests and screenshots are synthetic.

| Workflow and files | Covered in this review | Next QA case |
| --- | --- | --- |
| Payment and Receipt · `finance_voucher_list`, `finance_voucher_entry` | Four voucher types, remarks, register, filtered allocation, permission and changed-draft guards | External reference, print, offline restart and settlement identity |
| Journal · `journal_voucher_list`, `journal_voucher_entry` | Search, debit and credit lines, balance checks, bill selection, approve-only and offline draft | F3, mixed lines and generated reference |
| Contra · `contra_voucher_list`, `contra_voucher_entry` | Status, remarks, two different accounts, currency and short-receipt difference, draft changes | Foreign currency difference through posting and reversal of failed attempt |
| Expense · `expense_voucher_list`, `expense_voucher_entry` | Supplier, bill, expense account filtering, tax preview, save and permissions | Match approved tax and net payable to desktop |
| Transfer · `cash_transfer_list`, `cash_transfer_entry` | In-transit filter, source and destination, amount, changed draft and offline replacement | Simultaneous edits and sending-side approval |
| Transfer receipt · `cash_transfer_receipt_list`, `cash_transfer_receipt_entry` | Transfer lookup, receiving account, approval-only role, online requirement | Receive once, then retry from a second session |
| Bank accounts · `bank_accounts` | Search, status, validation, server error retention, read-only and deactivate | Long account name, format change and linked-ledger uniqueness |
| Statement formats · `bank_statement_format` | Blank name, PDF column checks and format payload | Realistic sanitized PDF and CSV mapping, invalid columns and file type change |
| Bank statements · `bank_statement_list`, `bank_statement_entry` | Status, manual entry date, review of imported lines, approve rights and rotation | Interrupted import, duplicated lines, signed values and file selection on device |
| Reconciliation · `bank_reconciliation_matching` | Selection across panels, differences, fee journal and auto-match | F2, opposite roles, bank switch and matching on the server |
| Exchange rates · `exchange_rate` | Direction, partly filled rates, location, previous date, copy and read-only | F1, failed date and copy during a slow switch |

**Design observations.** The shared header, search, status tabs, review footer and compact fields generally match the reference. On the bank account and format lists the standalone Activate or Deactivate action takes a row on every card. Consider a clearly labelled overflow action with confirmation, while keeping current state visible. Cash Transfer could put the amount opposite the route text when room permits. Preserve readable amounts and a stacked fallback for long names. These refinements are lower priority than F1–F3.
