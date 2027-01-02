# Mobile Finance in LiteLink ERP

[2 January developer handoff](mobile-review-2027-01-02/README.md) · [Finance findings and retests](mobile-review-2027-01-02/FINANCE_REVIEW_db67631.md) · [Masters plan](mobile-review-2027-01-02/MASTERS_MOBILE_PLAN.md)

## Visual reference

Use these Flutter renders to compare spacing, alignment and the order of actions. They use sample records and Roboto. Select a screenshot for a full-size view.

| Register | Payment against bills | Review |
| --- | --- | --- |
| [![Register with short, empty and long remarks](mobile-finance/list.png)](mobile-finance/list.png) | [![Bank payment with cheque and currency fields](mobile-finance/payment.png)](mobile-finance/payment.png) | [![Review with save, post and print actions](mobile-finance/review.png)](mobile-finance/review.png) |

- **Register** · [Date and type filters](mobile-finance/filters.png) · [New voucher menu](mobile-finance/choices.png)
- **Receipt** · [New receipt](mobile-finance/receipt.png) · [Bill allocation](mobile-finance/allocation.png) · [Bill search](mobile-finance/find-bill.png)
- **Payment and history** · [Supplier balances](mobile-finance/payment-lines.png) · [On account](mobile-finance/account.png) · [Posted receipt](mobile-finance/posted.png)
- **Wider screens** · [Landscape phone](mobile-finance/landscape.png) · [Tablet](mobile-finance/tablet.png)

## What to reuse

Payment and Receipt is the reference implementation. Both routes live in [app_router.dart](../lib/core/router/app_router.dart). Use the existing ERP account, permissions, master data, calculations, local queue and repository. The mobile layer arranges controls and collects the user's choice. Keep the document's existing save and posting methods authoritative.

| Code | Responsibility |
| --- | --- |
| [finance_touch.dart](../lib/features/finance/presentation/widgets/finance_touch.dart) | Reusable FinanceRegister, FinanceForm, FinanceReviewPanel, FinancePair, FinanceField and FinanceInput. No repository dependency. |
| [finance_voucher_list_screen.dart](../lib/features/finance/presentation/screens/finance_voucher_list_screen.dart) and [finance_voucher_register.dart](../lib/features/finance/presentation/screens/finance_voucher_register.dart) | Query scope, refresh, filter sheet, result cards and creation menu. |
| [finance_voucher_entry_screen.dart](../lib/features/finance/presentation/screens/finance_voucher_entry_screen.dart) and [finance_voucher_touch.dart](../lib/features/finance/presentation/screens/finance_voucher_touch.dart) | Existing document state and actions, touch widgets for each section, review and posting guards. |
| [Document widgets](../lib/core/widgets/mobile_document_widgets.dart), [picker](../lib/core/widgets/mobile_document_picker.dart), [list](../lib/core/widgets/mobile_document_list.dart) and [theme](../lib/core/theme/mobile_document_theme.dart) | Shared ERP palette, sizes, controls, safe areas, dialogs and sheets. |
| [Widget tests](../test/features/finance/finance_voucher_touch_test.dart) | Synthetic accounts, bills and roles, an isolated queue and assertions on saved payloads. |

## Screen standard

1. Enable only the target list and entry routes in the existing document branch. Use `Responsive.isMobile(context)` so rotated phones, tablets and the layout switch follow the same rule. Keep the shared TopBar and offline banner. Set `ScreenHeaderInfo.mobileBackgroundColor` to `pine`. Use one title and a short status or document number. Preserve desktop actions and layout.
2. For registers, place search above status tabs. Move date and type choices into a sheet. Apply changes together. Keep search, scope and status when returning from entry. Refresh after return and discard stale responses. Preserve role restrictions, sync markers, empty and retry states. Use the same repository paging and search scope as the source list. Extend the result footer for paged lists to support load more and retry.
3. Show the identifier, status and date on each card. Use the right edge for amounts only when the list query actually returns the currency and amount. Payment and Receipt receives headers without amounts. Avoid a detail request per voucher. Its search covers number and remarks within up to 500 loaded headers. Preserve number **and date** when opening a voucher.
4. Put the main account and date first. Use full-width searchable pickers for long account names, filtered by the original eligibility rules. Use one or two fields per row. FinancePair stacks when available width or text scale requires it. Keep required conditional inputs visible. Collapse optional references and remarks. Keep controllers with the screen, independent of scrolling, filtering and rotation.
5. Use a safe-area footer for the running total and Review. It yields to the keyboard. Keep all allocations in the total, including filtered rows. Review shows the number, currency, applicable accounts and allocations. Give the original actions their own labels. Keep permanent actions separately confirmed. Recheck permissions and online status before acting. Use DocumentProblemDialog for actionable errors. Keep success feedback clear of the footer.
6. Use the existing rate direction, precision, conversion and rounding for each document. Explain both currencies where they differ. Avoid converting a displayed, rounded total back into a stored amount. Use debit and credit totals and the difference on a journal.

## Payment and Receipt behavior

| Voucher | Cash or bank side | Against bill | On account |
| --- | --- | --- | --- |
| CRV or BRV | Debit cash or bank | Customer | Credit eligible accounts |
| CPV or BPV | Credit cash or bank | Supplier | Debit eligible accounts |

- The list opens a four-way creation sheet. The form asks before resetting populated lines on a type change. Location appears for inter-entity accounting. Bank mode and cheque details follow the existing configuration.
- On register cards, put short remarks under the status at the right edge of the settlement row. Use a wrapping layout so longer remarks can take the full width below, with a two-line preview. Omit empty remarks. Opening the voucher shows the full text under Reference & remarks.
- Against bill keeps the settlement lock while bills are loaded. Clear the party to change mode. A search field appears above five or more bills. Clearing search leaves allocations intact. A failed bill lookup has a retry path. A posted voucher uses the stored allocations even when no pending invoices remain.
- On account retains the original eligible ledger accounts and excludes an account already used on a different line. Each line keeps its own amount, party equivalent and remarks.
- Saving, posting, copying and printing are in Review. New vouchers can use Save & post when allowed. A changed saved draft must be saved before Post because the existing post call takes the saved document key. Copy to new needs an existing on-account voucher and both add and copy permissions. Posted documents stay read-only. Offline draft behavior uses the existing queue. Posting requires an online session.

## Finance screen inventory and proposed adaptations

All paths in this table are under [Finance screens](../lib/features/finance/presentation/screens/). Every row is implemented as of 1 January 2027. Each phone layout sits in a `*_touch.dart` part file next to its screen; the setup screens keep theirs inline. The right column records what the phone does.

| Source files | Existing behavior to preserve | Mobile treatment |
| --- | --- | --- |
| `finance_voucher_list_screen.dart`, `finance_voucher_entry_screen.dart` | Four voucher types, two settlement modes, scoped accounts, draft, post, print and copy | Reference flow above. |
| `journal_voucher_list_screen.dart`, `journal_voucher_entry_screen.dart` | Paged search, debit and credit lines, settlement bill picker, rates, balance checks, copy, reverse and approve | Debit or Credit selector per line, running difference in the footer, review with save, approve, print, copy and reverse. Paged register with a date sheet and load more. |
| `contra_voucher_list_screen.dart`, `contra_voucher_entry_screen.dart` | Source and destination, swap, actual and system rates, charges and differences, reversal | From and To panels with swap, system and actual rates, the difference booked to an account, both amounts in review. |
| `expense_voucher_list_screen.dart`, `expense_voucher_entry_screen.dart` | Paged search, supplier bill reference, expense lines, tax preview, currency and approval | Supplier and bill first, tax group and tax preview per line, expenses, tax, withheld and net payable in the totals and review. |
| `cash_transfer_list_screen.dart`, `cash_transfer_entry_screen.dart` | Paged search, sending and receiving locations, account, rates, draft and approval | Both locations first, the route in the footer, the amount sent with its currency. Register tabs: Draft, In transit, Received. |
| `cash_transfer_receipt_list_screen.dart`, `cash_transfer_receipt_entry_screen.dart` | Paged search, selected transfer, receiving account and approval | Choose the transfer awaiting receipt first; its values are read-only. Receiving accounts are filtered to the transfer currency. Online only. |
| `bank_statement_list_screen.dart`, `bank_statement_entry_screen.dart` | File import, template download, manual lines, review requirement, save and approve | Compact line cards with an edit sheet, upload and template actions, an unreviewed-lines banner with Next. Approval stays blocked until PDF lines are reviewed. |
| `bank_reconciliation_matching_screen.dart` | Statement and book selections, automatic and manual matches, quick entry | Book and Bank views with persistent ticks, both totals and the difference in the footer, review before Confirm match, Book this as an edit sheet. |
| `bank_accounts_screen.dart`, `bank_statement_format_screen.dart` | Lists, edit dialogs and active status | Searchable lists with status tabs and edit sheets (`showFinanceEditor`). Activate and deactivate are separate, confirmed actions. |
| `exchange_rate_screen.dart` | Effective date, rate rows, prior rates and copy to other locations | One card per currency with its direction (1 base = ? currency), review before save, copy to locations only after saving. |

## Fixes made during the rollout (1 January 2027)

These apply to desktop as well as phones.

- Offline re-saves of Payment/Receipt, Journal, Contra and Expense drafts replace the pending draft (`SyncEngine.queueDraft`) instead of queueing a duplicate under a new local id.
- A changed saved draft must be saved before Approve, because approval posts the server copy. Approve-only users can approve an unchanged saved draft.
- `PagedListController` ignores a slower, older first page.
- Bank statements: Save & Approve needs approve permission; a line with no date or an unreadable amount is rejected; parse errors no longer show raw text.
- Bank reconciliation: matching needs add or edit rights; stale loads for another bank account are ignored.
- Bank Accounts, Statement Formats and reconciliation Book this: the editor owns its controllers, validates in place and closes only after a successful save.
- Exchange rates: a partly filled currency blocks the save; copying to other locations needs the edits saved first.

**Open question for the backend:** a Journal line marked "Settle against an existing bill" stores the chosen bill's `trans_no` as `inv_bill_no`, and `fn_post_finance_voucher` only records bill settlements for vouchers that are not on account, while a Journal is always saved on account. Check whether these settlements ever reduce the bill's balance.

## QA handoff

Run from the Flutter root with existing dependencies.

```sh
dart analyze lib/features/finance lib/core/router/app_router.dart test/features/finance
flutter --no-version-check test --no-pub --concurrency=2 test/features/finance
```

Exercise each type, settlement mode and role. Include 320-pixel phones, large text, tablet, rotation with data entered, a landscape keyboard and a desktop window. Check narrow pickers, long identifiers, duplicate accounts, pending bills, hidden allocations, failed lookups, foreign currencies and cheque details. Compare the saved payload and reopened voucher. A simulated queue verifies the handoff only.

On a test build, verify the route from Finance, return to list, physical keyboard behavior, print and PDF, posting with a permitted user, approval-only access, offline restart and reconnect. Compare stored lines and posted balances with the existing ERP in a controlled test company. Record device, build and commit. No migration is required for this UI change.
