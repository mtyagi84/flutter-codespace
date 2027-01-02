# Response to the Finance review · 2 January 2027

Answers [FINANCE_REVIEW_db67631.md](FINANCE_REVIEW_db67631.md). The review's patch is applied, and both of its tests now pass alongside the new ones.

| Finding | Status | Commit |
| --- | --- | --- |
| F1 · Exchange rates | Fixed in Flutter | `3a2ac95` |
| F2 · Reconciliation rights | Fixed in Flutter; a server check is still missing | `52432ab` |
| F3 · Journal settlement | Confirmed against the live database; needs a backend decision | none yet |
| Stale overloads (new) | Migration 253 written, not run | pending |

## F1 · Exchange rates

- **Tagging.** Loaded rows are tagged with their location, date and base currency. Save, copy previous, copy to locations and Review only work when the tag matches the current selection, and every one of those methods checks this, not just its button.
- **Failed load.** The old rows are cleared. Retry loads the selected store.
- **Unsaved edits.** Changing the store or date first asks "Discard unsaved rates?".
- **Copy previous.** It ignores a reply that arrives after the selection changed.
- **Desktop dropdown.** It is now keyed on the location, so it shows the location actually loaded after a cancelled change.

New tests in `exchange_rate_touch_test.dart`:
- a failed switch, then Retry, then save under the new store;
- a failed date change;
- unsaved edits, with Keep editing and with Discard.

## F2 · Reconciliation

- **Which rights.** The screen now reads Bank Reconciliation (`FN-BRM`). Matching and auto-match need add or edit rights there. A missing feature grants nothing; `ScreenPermissionMixin.rightsFor` has no permissive fallback.
- **Book this.** It needs Journal (`/finance/journal`) add and approve rights. The voucher is posted directly, and `fn_post_finance_voucher` checks `FN-JRN` approve on the server.
- **Tests.** Besides the review's case, there are tests for:
  - a reconciler without statement rights;
  - matching without journal rights;
  - journal rights without approve;
  - a missing reconciliation feature.
- **Still open, on the server.** `fn_create_reconciliation_match`, `fn_remove_reconciliation_match` and `fn_auto_match_bank_statement` (migration 175) check tenant RLS only. They check no menu rights. Closing this needs a migration that checks `FN-BRM` add or edit from the JWT user, following `fn_check_approve_permission`. It has not been written yet and is waiting for the owner's decision.

## F3 · Journal settlement

**Confirmed: a journal "settle against an existing bill" line never reduces the bill.** What I checked:
- The function definitions on the dev database (read-only transaction).
- That no posted manual journal on dev has a bill-linked line, so there is no data to repair.

There are two separate defects.

**1. No settlement is recorded.**
- Journal headers are always saved with `is_on_account = true`.
- The deployed `fn_post_finance_voucher(uuid,uuid,uuid,text,date,uuid)` runs its whole settlement block inside `IF NOT v_header.is_on_account`.
- So no `rid_invoice_bill_settlement` row is ever written.

**2. The wrong key is sent.**
- The journal sends the bill's voucher number: `selectedBill['trans_no']` and `['trans_date']`.
- Payment and Receipt sends the bill's own reference (`inv_bill_no`), and `v_pending_bills` groups settlements by that reference.

**The effect is worse than "not settled".**
- The settling line is posted with a bill number, and `v_pending_bills` lists every posted line that has one.
- So the journal line itself appears as a new pending bill on the same account, for example 100 still open **plus** a phantom 30.

**Recommended fix**, held for review and not implemented:
- Add a line-level flag to `rid_finance_lines`, for example `settles_bill boolean default false`.
- Journal settle lines send `settles_bill = true` together with the bill's `inv_bill_no` and `inv_bill_date`, matching Payment and Receipt.
- `fn_post_finance_voucher` settles flagged lines even when the header is on account. Payment and Receipt keep the header rule.
- `v_pending_bills` excludes `settles_bill` lines from the bill list.

This keeps a mixed journal correct: lines that create a bill stay unflagged, and only the chosen lines settle.

**Interim option:** hide "Settle against an existing bill" in the journal, on desktop and phone, until the fix ships. The line then posts on account, the GL is correct, and the bill stays open for Payment and Receipt to settle.

**Related, same area.**
- In the settlement block, `was_balance` and the `settled_amount` update look up `trans_no = inv_bill_no`.
- They only match bills whose reference equals their voucher number.
- For an external supplier reference, the view's balance is right, but `rid_finance_lines.settled_amount` and `was_balance` stay at zero.
- The ledger's "settled" column therefore disagrees with the pending-bills view. Fix this in the same migration.

## New · Stale overloads on the live database

Two leftover function versions are on the dev database. No file in `backend/` creates either one.

- **`fn_post_finance_voucher(uuid,uuid,uuid,text,uuid)`** — the version without `p_trans_date`.
  - It has no approve-permission check and no period or backdate checks.
  - It can be executed by `authenticated` and `anon`.
  - A user could post any draft and bypass approve rights and closed periods.
- **`fn_save_sales_invoice(jsonb,jsonb,jsonb,jsonb,uuid)`** — the version from before charges were added, which skips every later save rule.

`backend/migrations/253_drop_stale_function_overloads.sql` drops both. No caller uses either: I checked the Flutter code and the live SQL function bodies. The migration has not been run.

## Masters phone rollout (wave 1 to 3, plus openings and imports)

The phone layouts use the shared kit in `lib/core/widgets/master_touch.dart`:
- `MasterRegister` for the list;
- `MasterCard` for each record;
- `MasterInput`, `MasterChoice`, `MasterPair`, `MasterSwitch` and `MasterSection` for form fields;
- `showMasterEditor` for the editor: a sheet on phones, a dialog elsewhere;
- `confirmMasterDiscard` before throwing away changes.

Tests that need a fake HTTP server can use `test/test_helpers/fake_dio.dart`.

Each screen has its own phone file. Shared-logic fixes are included where the review asked for them. Commits run from `5e0d39b` to `5192053`.

| Screen | Phone pattern | Fixes in shared logic |
| --- | --- | --- |
| Suppliers | Directory and full-page form | The accounting standard comes from the company (it was always OHADA). Fields are validated before saving. A stale load is ignored. Leaving with unsaved changes asks first. |
| Common masters | Pick a type, search, edit in a sheet | A reply for an earlier type or search is ignored. Changing type with unsaved edits asks first. |
| Category levels, product flags | Sheet editor | Load Defaults shows only the missing flags, including the age-restricted one. A network failure is no longer reported as success. |
| Item categories | One branch at a time, search by path | Errors are shown instead of raw text. |
| Products, product entry | Directory with filters; folding sections | **A second Save or a retry created a duplicate product. Pack sizes and images were inserted again on every save.** Search now also matches barcode and part number when the company uses them. The offline search looks at every cached product. |
| Tax groups | Directory and full-page form; members reorder with arrow buttons | **A new group's members could be attached to the first group in the list.** Removing every member had no effect. A failed member load could wipe the real members. |
| Taxes | Directory; the existing form stays the editor | **A compound tax's sources could be written to another tax.** A failed source load could wipe the sources. An invalid rate was ignored without a message. |
| Additional charges, payment terms | Sheet editor | After a failed save the dialog stayed disabled. Payment terms show the running percent total and validate it before saving. Removed lines are disposed safely. |
| Account link setup, configure, item links | Directory; the level choice wraps as chips | A failed level switch reloads, so the screen shows what was already removed. A retry after a partial save no longer inserts duplicate item links. |
| Chart of accounts | Branch browser with search by path | **Only 500 accounts were loaded**, so larger companies lost part of the tree. The shared account picker cache had the same cap; both now load every page. |
| Opening balances | Sticky Save bar, financial year in the header | Double Save is blocked. Problems show as dialogs. |
| Product upload, account import | Phone header; existing narrow layout kept | None. Open: a file that fails part-way through an upload cannot be re-run without creating duplicates. |

Still to do from the plan: the setup and administration wave (company, locations, users, permissions, period close and so on), POS administration, and print templates. Every Masters screen still needs a physical-device check.
