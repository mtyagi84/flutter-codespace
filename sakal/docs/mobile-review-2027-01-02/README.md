# LiteLink ERP · Finance feedback and Masters handoff

## Start here · Masters review at a6808ee

**2 January 2027** · [Findings and reproduction steps](Masters-review-a6808ee/README.md) · [47 screenshots and source links](Masters-review-a6808ee/SCREENS.md) · [Route matrix](Masters-review-a6808ee/coverage.csv) · [Nine additional tests](Masters-review-a6808ee/Masters-regressions-a6808ee.patch)

Of the 47 screens, 24 have the main touch layout, two imports have only the new header and 21 still need the mobile layout. The 242 selected existing tests passed. Nine additional tests reproduced failures. Use the [Masters test instructions](Masters-review-a6808ee/README.md#developer-retest) on a clean branch. Open `Masters-review-a6808ee/index.html` locally after pulling for the searchable gallery.

1. **M1** · Block offline writes when editing Customers or Suppliers and creating Sales Executives.
2. **M2–M4** · Respect the pack barcode setting, protect Product flag edits and fix the pack dialog and section controls.
3. **M5** · Restore multiple manual rows on both import screens. Check interrupted file uploads separately.
4. Return the tested revision, role, settings and results. Record real-device checks separately. Then continue the pending Setup, administration, POS and print screens.

The [developer response](RESPONSE_db67631.md) records the Finance F1 and F2 Flutter fixes. Their regression tests passed. The earlier Finance patch is already incorporated. Server-side reconciliation checks and F3 journal settlement remain open.

## Original handoff at db67631

Reviewed on 2 January 2027 against [db67631](https://github.com/mtyagi84/flutter-codespace/commit/db676313a6f623eb91e61b28b9bd41cd01008673). This handoff covers the existing Flutter ERP. The examples use synthetic records.

[Finance findings](FINANCE_REVIEW_db67631.md) · [18 Finance screenshots](Finance-review-db67631/README.md) · [Masters plan and 47 routes](MASTERS_MOBILE_PLAN.md) · [Existing Finance UI guide](../mobile_finance_ui.md)

### Original Finance priorities

**Resolve F1 and F2 first.** Both were reproduced with Flutter tests. The existing Finance and shared paging suite passed 206 tests before adding these two cases. Keep Finance sign-off open until the fixes and F3 settlement behavior have been verified.

| Priority | Work | Evidence to return |
| --- | --- | --- |
| F1 · Exchange rates | Prevent a failed location or date change from leaving earlier rates available for save or copy under the new selection. Check the request as well as the UI. | Failed load sends no stale rates. Retry loads the correct context. Include a rapid switch and a failed date change. |
| F2 · Reconciliation | Check the reconciliation feature separately from statement editing. Verify the extra rights needed to book a journal. | Test statement-only, reconciliation-only, read-only and missing access. Confirm the server enforces the expected permissions on a test company. |
| F3 · Journal settlement | Trace a journal settling 30 against a bill of 100 whose bill reference differs from its transaction number. See the [posting analysis](FINANCE_REVIEW_db67631.md) before changing logic. | If settlement is intended, prove one payment and a balance of 70 after reopening and retrying. Include the mixed journal, cached reference and Payment and Receipt comparisons. |

F3 is a source-level concern. The deployed SQL and end-to-end balances were not verified. Keep any proposed database or business-rule change separate for review. Do not run migrations as part of these checks.

### Reproduce F1 and F2 on db67631 only

The [optional patch](Finance-regressions-db67631.patch) adds two regression tests to existing test files. Pulling the handoff leaves the active suite unchanged. Use a clean working branch or worktree with the project's Flutter dependencies. From the **Git root**, check the patch first. Apply it once if the check succeeds. If the test files have moved, port the two cases to their current fixtures.

```sh
git apply --check sakal/docs/mobile-review-2027-01-02/Finance-regressions-db67631.patch
git apply sakal/docs/mobile-review-2027-01-02/Finance-regressions-db67631.patch
cd sakal
flutter --no-version-check test --no-pub test/features/finance/exchange_rate_touch_test.dart test/features/finance/bank_reconciliation_touch_test.dart
```

On the reviewed revision, the fake repository receives a rate of 2,800 for the store that failed to load. The read-only reconciliation fixture shows one Auto-match action and two Book this actions. Keep the tests with the corresponding fixes. Then run from the **Flutter root**.

```sh
dart analyze lib/features/finance lib/core/router/app_router.dart lib/core/widgets/mobile_document_list.dart lib/core/utils/paged_list_controller.dart test/features/finance test/core/utils/paged_list_controller_test.dart
flutter --no-version-check test --no-pub --concurrency=2 test/features/finance test/core/utils/paged_list_controller_test.dart
```

### Original Masters design

Open **`Masters-mobile.html`** locally after pulling. It contains five interactive examples. Use Products → Options to compare barcode and part number settings. The camera result and saves are simulated. Open **`REVIEW-db67631.html`** for the combined browser report. Keep the folder together so the gallery and patch links work.

The [route inventory](MASTERS_MOBILE_PLAN.md) separates eight existing touch routes from 39 remaining routes, including related administration and setup tools. The recommended pilot is **Suppliers and Common Masters**, followed by Products. Reuse the Customer phone layout and ERP theme. Preserve desktop flows, permissions, company switches, transaction restrictions and offline behavior. The examples illustrate layout choices. Existing validation and complete field coverage still apply.

Before reusing Supplier creation, compare its accounting standard with the company setting. The current payload hardcodes OHADA. Check the ninth product flag, category selection by actual ID, and heading overflow at 320 pixels with enlarged text. The existing baseline below passed 157 of 158 tests. The flag count assertion was the failure.

```sh
flutter --no-version-check test --no-pub --concurrency=2 test/features/master test/features/setup test/features/sales/price_master_touch_test.dart test/features/sales/price_master_entry_screen_test.dart test/features/sales/price_master_list_screen_test.dart
```

## QA handoff

Report the tested commit and build, workflow, role, setup, expected result, observed result and remaining gaps. Separate simulated checks from physical Android, iPhone Safari, touch tablet and desktop results. Check both orientations, the keyboard and related dialogs. Use controlled fixtures and remove credentials and customer details from screenshots and logs.
