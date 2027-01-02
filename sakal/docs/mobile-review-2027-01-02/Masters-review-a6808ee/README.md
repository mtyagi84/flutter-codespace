# LiteLink ERP · Masters mobile review

**2 January 2027 · main `a6808ee` · Hold mobile sign-off**

[Browse 47 screenshots on GitHub](SCREENS.md) · [Interactive gallery](index.html) · [Route matrix](coverage.csv) · [Nine regression tests](Masters-regressions-a6808ee.patch) · [Developer response](https://github.com/mtyagi84/flutter-codespace/blob/a6808eea814934a66070e231c28ff85e951e136e/sakal/docs/mobile-review-2027-01-02/RESPONSE_db67631.md)

After pulling, open `sakal/docs/mobile-review-2027-01-02/Masters-review-a6808ee/index.html` in a browser for the searchable gallery. The [original design plan](../MASTERS_MOBILE_PLAN.md) and [developer response](../RESPONSE_db67631.md) are one folder up.

The developer has established a consistent mobile layout for the main directories and forms. The highest priority is preventing Master writes in offline mode. Next, protect Product edits, complete both import workflows, then finish Setup and administration. These are review recommendations. No change to ERP business rules is proposed.

## Coverage

Pulled 18 commits from `b8f08c4` to `a6808eea814934a66070e231c28ff85e951e136e`. The developer’s Masters notes cover `5e0d39b` through `5192053`. I checked the resulting main branch. The inventory is the 47 routes in the existing plan, including adjacent Setup, Finance, Sales, Inventory and POS tools. Each route was inspected and rendered with a synthetic session. Touch registration increased from 8 to 26. The counts below describe layout coverage only.

| Area | Main touch layout | Header only | Pending |
| --- | ---: | ---: | ---: |
| Master directories, forms and imports | 16 | 2 | 0 |
| Setup | 2 | 0 | 19 |
| Sales price screens | 2 | 0 | 0 |
| Inventory consumption areas | 1 | 0 | 0 |
| Finance bank and rate screens | 3 | 0 | 0 |
| POS | 0 | 0 | 2 |
| **All planned routes** | **24** | **2** | **21** |

The shared widgets in `lib/core/widgets/master_touch.dart` give directories, editor sheets and actions a consistent look. Keep them as the default. The Taxes list retains its existing editor. Product upload and account import retain their old phone bodies. See `lib/core/router/app_router.dart:308–362` and the source path for each screen in the matrix. A pending screen can still have responsive elements.

**The 21 pending routes** cover Accounting setup, currencies, countries, divisions, cities, company, location groups, locations, Quick Invoice setup, users, user location access, user permissions, master menu, period close, backdated entry, offline settings, application logs, POS administration, till setup, print templates and the print template designer.

## Reproduced failures

The nine additional widget tests failed twice, including the formatted handoff version. HTTP calls were captured by test doubles. No database writes or server acceptance were tested. These issues are present at this revision. Some paths may predate this rollout. Screen file references below are relative to `sakal/lib/features/master/presentation/screens/` unless indicated.

### M1 · High · Three offline write attempts

With an editing role and `testSession(offlineMode: true)`, open an existing customer or supplier, change the phone number and tap Save. Each form sent one PATCH to `/rim_accounts` in the fake client. The lists suppress creation, yet the open forms still enable Save. Creating a Sales Executive also sent one POST to `/rim_sales_executives`. Offline mode is a user session setting. Actual loss of connectivity could instead cause these requests to fail.

- Customers — `customer_master_phone.dart:217,304,376,514` and `customer_master_screen.dart:733–766`.
- Suppliers — `supplier_master_phone.dart:158,245,317,454` and `supplier_master_screen.dart:466–501`.
- Sales executives — `sales_executive_master_phone.dart:21,97–105,151,180` and `sales_executive_master_screen.dart:186–194`.

**Acceptance.** Require the existing operation permission and online mode for changes. Check both the displayed actions and the final save handler. Keep available records readable. Repeat after entering offline mode during an edit. Check customer delivery-location actions, direct navigation, imports and opening balances for the same restriction. Verify zero create, update or delete requests offline. Recheck permitted online saves and a read-only role.

### M2 · High · Pack sizes ignore the barcode switch

In [Product entry](index.html#/master/product-entry), disable barcode at company level. Open **UOM Levels (Pack Sizes) → Add UOM Level**. The Barcode field is visible and editable. The main identifier fields correctly followed all four barcode and part number combinations in separate checks. The pack editor builds its own field and returns the entered value.

**Acceptance.** Apply the same company switch in the pack dialog. When disabled, preserve any existing stored barcode through unrelated edits. Check a new pack, an existing pack, all four company combinations and independent tracking settings. See `product_entry_screen.dart:578–590,810–845,1660–1716,1743–1753`.

### M3 · High · Product flag change can be discarded silently

Open Product Flags, toggle only **Can be sold**, then close the Product editor. The switch changed and the screen left without asking to discard the change. The mobile form observes form-field changes, while this switch updates state directly.

**Acceptance.** Include non-text changes in the unsaved state. Confirm discard on Close and Back. Keep the change when the user chooses to stay. Clear the warning after successful save. Retest flags, media, pack changes and selectors individually. See `product_entry_phone.dart:45–53` and `product_entry_screen.dart:1554–1561`.

### M4 · Medium · Two Product layout failures

- With the pack dialog open, rotate to 844 × 390 and simulate a 160-pixel keyboard inset. Flutter reported **210 pixels of bottom overflow** in the widget test. The exact amount depends on fonts and keyboard. Make dialog content scrollable and keep the focused field and actions reachable. See `product_entry_screen.dart:1660–1716`.
- Try saving an incomplete product, close **Check product**, then collapse Pack Sizes. **Add UOM Level** stays visible. Validation sets `_openAllSections`, and the section's open state stays forced. Expand and reveal invalid fields once, then let the user collapse the section. See `product_entry_screen.dart:381` and `product_entry_phone.dart:53,104`.

### M5 · High for manual imports · No second row on two screens

On a 390 × 844 phone open [Product upload](index.html#/master/bulk-upload-products) or [Account import](index.html#/master/coa-import). Tap **Or add a row manually**. One row appears. **Add Row** is then omitted on mobile, so the user has no way to enter the next row manually. The two tests check for the missing action. If its label changes, test entering and retaining two records directly.

**Acceptance.** Keep a reachable Add Row action until submission. Test adding, editing and deleting two rows, with and without file upload rights. Keep validation and confirmation reachable with the keyboard open. Show file instructions only when that option is available. See `bulk_upload_products_screen.dart:930–956` and `coa_import_screen.dart:698–724`. The developer separately reports duplicate risk on retry after a partial file upload. That requires a controlled integration test before relying on retry.

## Additional checks before acceptance

These are source observations or follow-up risks, outside the nine failures.

| Check | Evidence and expected outcome |
| --- | --- |
| Pack deletion | `product_entry_screen.dart:597–602` issues the delete immediately, ignores errors and removes the row from the form. Simulate a failed delete, then close without saving and reload. Keep the visible state consistent with storage and clarify any immediate destructive action. |
| Primary image | `product_entry_screen.dart:496–522,551` changes the selection locally. The media save loop inserts new images or deletes removed ones. I found no update for a change between two existing images there. Save and reopen a product with two saved images. Verify exactly one primary. |
| Base unit lock | `product_entry_screen.dart:299–308` allows editing if the lock check fails. Use a product with stock history, fail the lookup and verify that a prohibited change cannot be applied. Server enforcement was not checked. |
| Large catalogues | `account_link_configure_screen.dart:161`, `item_account_links_screen.dart:101` and `coa_import_screen.dart:167` request limits of 1,000, 2,000 and 5,000 respectively. Test beyond each boundary and any smaller server page limit. Check paging and exact search separately from the corrected chart browser. |
| Identifiers and camera | `product_entry_screen.dart:810–845` has a barcode text input and icon. I found no camera action in the Product Master form. `product_list_screen.dart:114–126` and `lib/features/master/data/datasources/products_remote_ds.dart:40–46` cover primary identifiers. Verify per-pack matching before promising it. Treat camera capture here as a proposed enhancement. Existing Sales and GRN camera flows were outside this review. |
| Product category test | `test/features/master/product_entry_screen_test.dart:335` logs a missed tap. A stricter check for the selected category ID failed at the original geometry and passed after scrolling the field into view at 390 × 844. Make the checked-in test verify the selected ID or payload. A visible suggestion alone can make the assertion pass. |

## Visual and test evidence

- **Dart analysis** was clean for the reviewed routes, shared changes and focused test files. **242 existing tests passed** across the selected suites below. The category test warning above remains. The existing POS tests cover currency logic and provide no proof of till setup.
- **Improvements verified** include the Supplier company standard path and Zambia regression, nine default product flags, stale common-master results, tax group member saves, account paging past 500 and repeat Product save and retry coverage. Reuse the new shared components. Reduce the blank space on Configure Links and retain the current compact card spacing.
- **47 initial screens** were rendered using Flutter fixtures, local fonts, fake HTTP responses and test session data. Each portrait picture is 390 × 844. The additional viewports were 320 × 640, 844 × 390, 1280 × 850, 760 × 360 with a 200-pixel inset, and 320 × 640 with 1.4× text. Screens may display empty or restricted states. The keyboard inset was simulated even on empty screens.
- **15 routes** had an initial overflow signal outside the test sidebar. Both import empty states overflowed by 102 pixels with the simulated inset. Thirteen pending routes had a screen or header warning. [Offline Settings](screens/OfflineSettingsScreen.png) visibly overlaps labels and refresh actions at normal phone width. Check `lib/features/setup/presentation/screens/offline_settings_screen.dart:149`. Shared top bar warnings need retesting with representative roles. I excluded a small desktop sidebar warning associated with the synthetic menu from the screen counts. The other 24 initial layouts had no detected screen or header overflow. Opening dialogs can still expose problems such as M4.
- **Limits.** This was a local code, widget and layout review. It does not certify every role, nested editor, save, import, sync or printed output. No physical Android, iPhone or tablet testing, live customer data, production access, migrations or live posting. No application source edits. The existing local dependency lockfile was preserved.

## Developer retest

Use a clean test branch based on `a6808ee`. The optional patch touches five test files only. It was checked for applicability to both the worktree and Git index and was left unapplied. From the Git root, run the following once.

```powershell
git apply --check sakal/docs/mobile-review-2027-01-02/Masters-review-a6808ee/Masters-regressions-a6808ee.patch
git apply sakal/docs/mobile-review-2027-01-02/Masters-review-a6808ee/Masters-regressions-a6808ee.patch
Set-Location sakal
flutter --no-version-check test --no-pub --name=audit test/features/master
```

Rerun the selected baseline after the fix. The patch adds nine cases to the original total.

```powershell
flutter --no-version-check test --no-pub --reporter=expanded --concurrency=2 test/features/master test/features/setup test/features/sales/price_master_entry_screen_test.dart test/features/sales/price_master_list_screen_test.dart test/features/sales/price_master_touch_test.dart test/features/inventory/department_consumption_area_screen_test.dart test/features/finance/bank_setup_touch_test.dart test/features/finance/exchange_rate_touch_test.dart test/features/finance/bank_reconciliation_touch_test.dart test/features/pos
```

Return the tested commit, role, offline setting, identifier toggles, device, orientation and result. Use test fixtures and check phone portrait, landscape with the keyboard, a touch tablet and desktop. Prioritize M1–M5, then Accounting setup, company and location configuration, users and permissions, remaining administration, POS and print. Keep the existing desktop flows and permission model.

**Finance follow-up.** Exchange rate F1 and reconciliation F2 Flutter regressions passed. The developer reports that server-side reconciliation permission checks and journal settlement F3 still need work. Those backend findings were not independently verified in this review. No SQL was executed.
