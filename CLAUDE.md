# SAKAL ERP — Flutter Multi-Platform ERP

## Project Overview
**SAKAL** (Sampurna = Complete in Sanskrit) is a full ERP system built by **Rigvedam Innovations** for retail/wholesale stores targeting DRC (Congo) and Zambia — regions with unstable internet. The app works fully online and offline.

- **App ID**: `com.rigevedam.sakal`
- **Version**: 1.0.0
- **GitHub**: https://github.com/mtyagi84/flutter-codespace
- **Codespace**: https://psychic-meme-q7jp9q54wj53pvv.github.dev
- **Flutter project root**: `C:\Manglu\SAKAL\sakal\`
- **Codespace project path**: `/workspaces/flutter-codespace/sakal/`

---

## Tech Stack

| Layer | Choice |
|---|---|
| Framework | Flutter 3.x — Web, Android, iOS, Desktop (one codebase) |
| State management | `flutter_riverpod ^2.5.1` |
| Navigation | `go_router ^14.0.0` |
| Local DB (offline) | `drift` + `drift_flutter` + `sqlite3_flutter_libs` |
| Remote DB | PostgreSQL |
| API layer | PostgREST — auto REST from PG schema; PG functions for complex reports |
| HTTP client | `dio ^5.6.0` |
| Auth tokens | `flutter_secure_storage` (JWT) |
| Connectivity | `connectivity_plus` |
| Models | `freezed` + `json_serializable` (code generation not yet activated) |

---

## Architecture: Feature-first + Clean Architecture

```
lib/
├── core/                    # Shared infrastructure (no business logic)
│   ├── config/              # AppConfig, AppConstants
│   ├── database/tables/     # Drift table definitions per module
│   ├── network/             # Dio client, auth interceptor, connectivity
│   ├── sync/                # Offline→Online sync engine
│   ├── auth/                # Session manager, token storage
│   ├── errors/              # Failure types, AppException types
│   ├── theme/               # AppTheme, AppColors (Material 3)
│   ├── router/              # GoRouter config, RouteNames constants
│   ├── layout/              # Responsive layout (sidebar/bottom nav)
│   ├── utils/               # Currency, date, validators, ID generator
│   └── widgets/             # Shared UI components (SakalButton, SakalDataTable...)
│
└── features/                # One folder per ERP module
    ├── auth/                # Login, change password
    ├── setup/               # Client, company, location, currency setup
    │   ├── client/
    │   ├── company/
    │   ├── location/
    │   └── currency/
    ├── master/              # Shared master data
    │   ├── customers/
    │   ├── suppliers/
    │   ├── products/
    │   ├── accounts/        # Chart of Accounts
    │   ├── uom/
    │   └── tax_codes/
    ├── users/               # User management + menu permissions
    ├── dashboard/           # Home screen with KPIs
    ├── sales/               # Invoices, receipts, returns
    ├── purchase/            # POs, GRN, purchase invoices, payments
    ├── inventory/           # Stock, transfers, adjustments
    ├── finance/             # Double-entry bookkeeping, reports
    └── reports/             # Cross-module reports
```

Each feature follows Clean Architecture internally:
```
feature/
├── data/
│   ├── datasources/     # local_ds.dart (Drift) + remote_ds.dart (PostgREST)
│   ├── models/          # JSON-serializable models
│   └── repositories/    # Repository implementations
├── domain/
│   ├── entities/        # Pure Dart business objects
│   ├── repositories/    # Abstract interfaces
│   └── usecases/        # Business logic
└── presentation/
    ├── providers/        # Riverpod providers
    ├── screens/          # Full-page widgets
    └── widgets/          # Feature-specific widgets
```

---

## Multi-Tenant Design

**Every single table has**: `client_id + company_id + location_id`

```
clients → companies → location_groups → locations
```
- 1 client → multiple companies
- 1 company → multiple location groups (entities)
- 1 location group → multiple physical locations (e.g. shop floor + backroom)
- Consolidation: UPSERT from location servers → central server (no conflicts — composite key)
- Same codebase works for SaaS (cloud-hosted) or on-premise (client's LAN server)

---

## Inter-Location Model (set once at company setup — never change after transactions exist)

`ric_companies.inter_location_model` has two values:

```
SIMPLE
  All locations share one P&L + Balance Sheet.
  Internal stock movements = pure stock transfer, no financial posting.
  Groups show Gross Profit report only (Sales − COGS per group).

INTER_ENTITY
  Each location group = independent entity with own P&L + Balance Sheet.
  Same group   → pure stock transfer (e.g. shop floor ↔ shop backroom)
  Diff group   → inter-entity invoice (creates customer/supplier transaction)
  Each group has TWO separate accounts for bill-by-bill reconciliation:
    customer_account_id  — receivable (DR when others sell TO this group)
    supplier_account_id  — payable   (CR when this group sells TO others)
```

`ric_companies.inter_entity_transfer_posting` (migration 242, INTER_ENTITY companies only): `INVOICE` (default,
behaviour above) or `STOCK_ONLY` — cross-group transfers then post like same-group ones (stock-in-transit at cost,
no Sales/COGS), so a company-wide P&L needs no elimination while each group keeps its own P&L. Decided once in
`fn_approve_stock_transfer` and stamped on the transfer as `posting_mode`; the Receipt follows the stamp. Locked in
the Company screen together with `inter_location_model`.

**CRITICAL rules for all transaction screens:**
- NEVER restrict any location from doing any external transaction (PO, Sales Invoice, GRN etc.)
- Groups ONLY determine how internal movements between the company's OWN locations are treated
- Always check `company.inter_location_model` + `location.group_id` before posting any stock transfer
- Same `group_id` = always stock transfer regardless of mode
- Different `group_id` + INTER_ENTITY = inter-entity invoice (use group's customer/supplier accounts)

**`ric_location_groups` key fields:**
```dart
group_code, group_name
responsible_user_id       // accountable manager
customer_account_id       // → rim_accounts (this group as Customer in other groups' books)
supplier_account_id       // → rim_accounts (this group as Supplier in other groups' books)
```

**`rim_accounts.inter_entity_group_id`** — marks an account as belonging to a location group.
NULL = regular external party. NOT NULL = inter-entity account (separate aging/reports).

---

## Multi-Currency Design

Set at **company setup**:
1. **Base currency** — all financial books shown in this by default
2. **Local currency** — regional currency (e.g. FC for DRC, ZMW for Zambia)

Set at **customer/supplier creation**:
3. **Ledger currency** — currency that party sees their ledger in

Every transaction stores exchange rate → all 3 currencies derived automatically.

---

## ERP Modules

| Module | Status |
|---|---|
| Auth (login, session) | UI done, logic pending |
| Setup (client, company, location, currency) | Pending |
| Master (customers, suppliers, products, COA, UOM, tax) | Pending |
| Users & Permissions | Pending |
| Sales (quotations, orders, invoices, receipts, returns) | Sales Quotation (with Prospect support), Sales Order (Direct + Against-Quotation, price/discount governance, Payment Terms master), Sales Invoice / Quick Invoice (Direct + Against-Quotation/Order, first screen with real GL/stock impact, offline + Manager Review), and Credit Sales Invoice (migration 146 — same rih_sales_invoices engine, dedicated Save Draft + Approve document lifecycle, always-DEFERRED dispatch, hard future-date block, date locked after first save) done. |
| Purchase (PO, GRN, invoices, payments) | Pending |
| Inventory (stock, transfers, adjustments) | Material Requisition/Issue, Stock Transfer (Request/Transfer/Receipt), and Stock Adjustment all done. Barcode traceability + company-config field gating (Pack/Loose Qty, Barcode) audited complete app-wide. Reports: Stock Balance by Location (location-scoped), Stock Value by Location (weighted-avg cost across locations, category subtotals, dual-currency columns), Stock Details (Opening/Inward/Outward/Closing per product over a date range), Stock Ledger (per-product transaction statement with running balance, modeled on the Finance Account Ledger report, `remarks` resolved via a dedicated reusable `fn_resolve_transaction_remarks` function), Stock Transfer Register (document-register style, one row per transfer line, `v_stock_transfer_lines` view modeled on Sales Register), Pending Transfer to Receive (transfers not yet received + already-closed transfers received short, flagged via `Receipt Status`/`Pending Qty` — this schema has no true partial-receipt tracking, confirmed via migration 151's own research), Stock Receipt Register (document-register of what was actually received, `v_stock_receipt_lines`, `Short Received` shown inline on every row via the same per-line shortfall logic as Pending Transfer to Receive), and Stock Adjustment Register — TWO variants (`v_stock_adjustment_lines`), a Qty-only report auto-granted to existing users plus a separate "(with Value)" report deliberately NOT auto-granted (cost/value visibility reuses the existing per-report `ric_user_menus` permission system rather than a new column-level gate), Material Requisition Register, and Material Issue Register (Requisition has no batch/serial at all; Issue does; Department→Consumption Area is the first cascading-lookup-filter use with a plain-equality `depends_on_expand_fn=NULL` instead of a hierarchy expand function) — all eleven gated behind the engine-wide `auto_load`/"Run Report" mechanism (migration 148). Stock Details' Product filter is the first use of the generic cascading-lookup-filter engine capability itself (migration 149, `ric_report_filters.depends_on_*`) — reusable for future Sales/Inventory report filters |
| Finance (double-entry, trial balance, P&L, balance sheet, cash flow) | Payment/Receipt Voucher, Journal Voucher, Contra Voucher, and Expense Voucher (manual transaction entry, full double-entry) done. Trial Balance, Customer Ageing, Supplier Ageing, Pending Bills by Customer/Supplier, month-wise Expense Report, Profit & Loss (Summary + Account Detail), Balance Sheet (Summary + Account Detail), and Cash Flow Statement (Summary + Account Detail, Direct method) all done — all four core financial statements complete |
| Dashboard | Placeholder only |
| Reports | Pending |

**Finance is full double-entry bookkeeping** — every sales/purchase/payment transaction auto-posts journal entries (DR/CR). Chart of Accounts is hierarchical.

---

## User Permission System

```
users  ──→  user_menu_permissions  ←──  menus
                  ↓
       can_add | can_edit | can_view | can_approve
       (separate rights per menu item)
```

---

## Offline Strategy

**Scenario 1 — Office (LAN)**:
Flutter → PostgREST → PostgreSQL (local server). No internet needed if on LAN.

**Scenario 2 — Field (offline)**:
Flutter → Drift (SQLite on device). Master data pre-synced before leaving.

**Scenario 3 — Back online**:
Pending transactions → push to server → mark SYNCED.

Rules:
- Master data: full replace on sync (server wins)
- Transactions: append-only — PENDING → SYNCED, never re-pushed
- No FAILED state — failures stay PENDING, auto-retry on next sync

---

## Backend (PostgreSQL + PostgREST)

SQL lives in `backend/` alongside Flutter code:

```
backend/
├── migrations/      # Numbered SQL files — run in order
│   ├── 001_tenancy.sql
│   ├── 002_users_permissions.sql
│   ├── 003_currencies.sql
│   ├── 004_master_data.sql
│   ├── 005_finance.sql
│   ├── 006_sales.sql
│   ├── 007_purchase.sql
│   └── 008_inventory.sql
├── functions/       # PG functions for complex reports (trial balance, P&L, stock valuation)
├── rls/             # Row Level Security policies (client_id isolation)
└── seeds/           # Default COA, currencies seed data
```

---

## Theme & Brand

```dart
// app_colors.dart
primary:    #1B3A6B  // Deep Navy
secondary:  #D4860B  // Amber Gold
positive:   #2E7D32  // Green (profit)
negative:   #C62828  // Red (loss/error)
background: #F5F7FA
surface:    #FFFFFF
```

Material 3. Sidebar navigation on Web/Desktop. Bottom navigation on Mobile.

---

## Rebranding (product display name — SAKAL → LiteLink ERP, 2026-12-11)

The product's **internal** codename stays `sakal`/`SAKAL` forever — package IDs (`com.rigevedam.sakal`), DB
table prefixes (`ric_`/`rim_`/etc.), every `Sakal*` Dart class name (`SakalApp`, `SakalAutocomplete`,
`SakalAdaptiveList`, ...), `sakal/docs/` paths, the Flutter package name in `pubspec.yaml`, and the local
Drift DB file name — **none of that ever changes on a rebrand.** Renaming the codebase's own identifiers is
real, risky churn (breaks existing installs' app-store identity, local DB files, etc.) for zero user-visible
benefit, and is explicitly out of scope every time this comes up.

What DOES change is the **product's display name**, i.e. literally everything a user reads. That's split into
two categories:

1. **Everything inside the Flutter app** — single source of truth: `lib/core/config/app_config.dart`'s
   `appName` (full form, e.g. "LiteLink ERP") and `shortName` (compact form, e.g. "LiteLink", for POS headers/
   "contact the ... team" messages where the full name reads too long). Every in-app string interpolates one
   of these two constants — never a fresh hardcoded literal. A future rename is a two-constant edit in this
   one file, nothing else in `lib/`.
2. **Native/web shell metadata — read only at build time by each platform's own tooling, so it CANNOT be
   routed through a Dart constant.** This is the complete list, every time:
   - `android/app/src/main/AndroidManifest.xml` — `android:label` (home-screen app name).
   - `ios/Runner/Info.plist` — `CFBundleName` + `CFBundleDisplayName`.
   - `windows/runner/Runner.rc` — `FileDescription`/`InternalName`/`ProductName` string values (leave
     `OriginalFilename` alone — that's a build-artifact filename, not visible brand text).
   - `windows/runner/main.cpp` — the literal passed to `window.Create(L"...", ...)` (the actual OS title-bar
     text on Windows desktop builds).
   - `web/index.html` — `<title>`, `apple-mobile-web-app-title`, the `description` meta tag, and the `#loading`
     splash `<span>` text.
   - `web/manifest.json` — `name` and `short_name` (the PWA install-prompt name).

When the name changes again, update `app_config.dart`'s two constants, then these 6 files — no grep-the-whole-
app investigation needed; this list is exhaustive as of the 2026-12-11 rebrand.

---

## Development Workflow

1. Claude edits files at `C:\Manglu\SAKAL\sakal\`
2. Commit + push from local terminal
3. In Codespace terminal: `git pull`
4. In Codespace terminal: `flutter run -d web-server --web-port 8080 --web-hostname 0.0.0.0`

### Adding a new module (future)
1. Add folder under `lib/features/<module>/` with `data/domain/presentation` structure
2. Add route in `lib/core/router/route_names.dart` and `app_router.dart`
3. Add Drift table in `lib/core/database/tables/<module>_tables.dart`
4. Register table in `lib/core/database/app_database.dart`
5. Add SQL migration in `backend/migrations/`

### Changing DB schema (Drift)
- Increment `schemaVersion` in `app_database.dart`
- Add migration step in `MigrationStrategy`

### Plan-mode plans — always persist to `sakal/docs/screens/`
Whenever Claude produces an implementation plan (via plan mode) and the user approves it, save the plan itself as a markdown file under `sakal/docs/screens/` before implementation starts — not just left in the ephemeral `~/.claude/plans/` file, which doesn't survive as project history. Name it `plan_<topic>.md` (snake_case, `plan_` prefix) to stay distinguishable from this same folder's existing per-screen requirement docs (`journal_voucher.md`, `sales_quotation.md`, etc. — the 5-section Screen Name/Description/Layout/Functionality/Data Flow format, a different document type). Include a `Status:` line at the top (e.g. "Approved, not yet implemented" / "Implemented <date>") so the file stays a useful record of what was decided and why, not just a snapshot of the moment it was written.

---

## Key Coding Conventions

- Vanilla Dart / Flutter — no unnecessary abstraction
- Riverpod for all state — no setState except purely local UI state
- Repository pattern — UI never touches datasources directly
- All IndexedDB/Drift operations return Futures/Streams
- No comments unless WHY is non-obvious
- Flat imports — use barrel files (`feature/feature.dart`) when a feature grows large
- No external CDN dependencies — app must work fully offline

---

## Mandatory Patterns (must follow on every new screen)

### Screen permissions
Every screen uses `ScreenPermissionMixin` — never write `_findFeature()` by hand:

```dart
// lib/core/utils/screen_permission_mixin.dart
class _MyScreenState extends ConsumerState<MyScreen>
    with ScreenPermissionMixin<MyScreen> {
  @override String get screenName => '/module/screen-route'; // MUST be the route path (e.g. '/master/tax-groups'), NOT a simple name

  // Use canAdd / canEdit / canApprove directly — no other code needed
}
```

`MenuGroup` field is `.features` (NOT `.items`).
`MenuFeature` fields are `.addAllowed` / `.editAllowed` / `.approveAllowed` (NOT `.canAdd` / `.canEdit`).

### Adaptive list (all list screens)
Mobile = card layout, Desktop = table. Use the real shared widget: `lib/core/widgets/sakal_adaptive_list.dart` — `SakalAdaptiveList<T>({loading, error, rows, columns, rowBuilder, cardBuilder, emptyState})`, generic over the row type (`Map<String, dynamic>` for most Inventory screens, a typed model like `PurchaseReturnModel`/`GrnModel` for Purchase/Finance screens). It owns the loading/error/empty + `Responsive.isMobile(context)` switch internally — a list screen only supplies its own `SakalListColumn` header spec plus a `rowBuilder`/`cardBuilder` pair.
**History**: this widget was planned early on but not actually built — flagged in a 2026-07-09 audit that found 14 list screens (Purchase/Inventory/Finance) each hand-rolling the identical switch, including the file still cited below as "template". Built for real the same day and all 14 screens migrated to it — no more hand-rolled copies should exist. When adding a new list screen, use this widget from the start; don't reintroduce the inline pattern.
Template: `lib/features/finance/presentation/screens/finance_voucher_list_screen.dart` (now an actual consumer of the widget, not just an inline example).

### Searchable pickers (product/customer/account/etc.)
Use the shared widget: `lib/core/widgets/sakal_autocomplete.dart` — `SakalAutocomplete<T>({initialValue, displayStringForOption, optionsBuilder, onSelected, decoration, enabled, style, focusNode, optionBuilder, onChanged})`. Built on `RawAutocomplete`, adding Up/Down-arrow highlight navigation and Enter-to-select — capabilities Flutter's own `Autocomplete` never provides.
**History**: every picker in the app used to hand-roll its own `Autocomplete<T>` + a copy-pasted `optionsViewBuilder`, none keyboard-navigable — a real user complaint ("I am not able to select product from product dropdown by pressing UP and Down key"). Built 2026-07-18, migrated onto Sales Invoice's Customer + Product fields as the reference migration. **Rollout completed 2026-07-19** — every remaining raw `Autocomplete<T>` call site across the app (19 sites / 17 files, including GRN/PO's own shared `_searchField<T>` internal helper) migrated onto this widget; confirmed via `grep '\bAutocomplete<'` across all of `lib/` that zero raw usages remain anywhere except the doc-comment inside `sakal_autocomplete.dart` itself. A parent-group subtitle in an old inline `itemBuilder` (account pickers) ports onto the widget's own `optionBuilder` callback; a caller that needs to force-clear the field should drive a `key: ValueKey(...)` remount via `setState`, since the widget owns its `TextEditingController` internally and doesn't expose it. **Never reintroduce the inline `optionsViewBuilder` pattern for any new picker** — always use this widget from the start.
**Gotcha (why this widget owns its own `TextEditingController`/`FocusNode` internally rather than just forwarding `focusNode` straight into `RawAutocomplete`)**: `RawAutocomplete` asserts `(focusNode == null) == (textEditingController == null)` — supplying one without the other crashes immediately on build. A caller that needs to programmatically focus the field (e.g. "click (+) → focus the new line's Product field", Sales Invoice's own keyboard-chaining feature) would trip this the moment it passed an external `focusNode`. `SakalAutocomplete` sidesteps it by always owning and pairing both internally — external callers just pass an optional `focusNode` and call `.requestFocus()` on it; the widget forwards that same node into `RawAutocomplete` paired with its own internally-created controller, never leaving one supplied without the other.

### Save/Approve buttons — top-right of the header row (all entry screens)
Every entry screen places its primary action buttons (`Save Draft`, `Approve`, `Post`, etc.) in the **top header row, right-aligned next to the title** — never at the bottom of the scrollable form. Desktop: `Row(children: [Expanded(child: titleBlock), if (canSave || canApprove) actionButtons])`. Mobile: stack the buttons in a `Column` below the title block instead of inline, to avoid overflow on narrow screens. Extract the title+status block into its own small widget (e.g. `_buildTitleBlock`) so it can be reused in both the mobile and desktop branches.
Template: `lib/features/purchase/presentation/screens/purchase_order_entry_screen.dart`.
This supersedes the earlier bottom-of-form placement used by Finance Voucher Entry — retrofit older screens opportunistically, don't leave the two conventions coexisting long-term.

### Row & Column layout distribution — every screen, mandatory self-check
A bare `Row(children: [...])` with 2+ children and no `Expanded`/`Flexible`/`Wrap` fallback overflows at narrow widths — the single recurring layout bug in this app (found live 2026-08-06 on a `SegmentedButton` + label pair, and at several other `SegmentedButton` sites app-wide). Pick one of exactly two implementations: `SakalFieldRow` (`core/widgets/sakal_field_row.dart`) for a small fixed field set that should compress via `Expanded(flex:)`; `SakalReflowRow` (`core/widgets/sakal_reflow_row.dart`) for a larger/variable field set (e.g. a filter bar) that must reflow onto new rows via `Wrap` instead of leaving dead trailing space. A small inline cluster that isn't a field grid (a label + one control) just needs a plain `Wrap` — never a bare `Row`.
Separately: **no `CrossAxisAlignment` value except `stretch` widens a `Column`'s children to fill available width** — `start` and Flutter's actual default (`center`) both just position each child at its own intrinsic width, so a `Card`/`Container` dropped into a non-stretch `Column` silently shrink-wraps (found live on `backdated_entry_control_screen.dart` — a settings `Card` collapsed to a fraction of the screen). Default every entry/settings-screen body `Column` to `crossAxisAlignment: CrossAxisAlignment.stretch`.
**Mandatory self-check** (hard gate, same as Pack/Loose/Barcode below — run it, don't just remember the rule): grep the changed file for `Row(` and confirm every 2+-child match is `Expanded`/`Flexible`-wrapped, built via `SakalFieldRow`/`SakalReflowRow`, or a deliberate `Wrap`; grep for `Card(`/`Container(` as a direct `Column` child and confirm that `Column` is `stretch`.
Full decision table + rationale: `sakal/docs/design_system_guide.md` §4.1.

### Screen header — single unified AppBar, never a duplicate content-level title block
Every screen registers its title (+ optional subtitle/doc-number, + optional status badge, + optional per-document trailing action like Print) with the shared `TopBar` via `ScreenHeaderMixin<T>` (`lib/core/layout/screen_header.dart`) — never build a separate title `Column`/`Row` as the first element of the scrollable body; that duplicates the existing chrome bar and wastes ~80-100px of vertical space (confirmed live 2026-08-06 on Quick Invoice Setup / Sales Quotation / GRN at 440px).
```dart
class _MyScreenState extends ConsumerState<MyScreen>
    with ScreenPermissionMixin<MyScreen>, ScreenHeaderMixin<MyScreen> {
  @override
  ScreenHeaderInfo buildScreenHeader() => ScreenHeaderInfo(
    title: _docNo != null ? 'My Document · $_docNo' : 'New My Document',
    subtitle: _docNo == null ? 'Unsaved draft' : null,
    badgeText: _status != 'DRAFT' ? _status : null,
    badgeColor: _status == 'APPROVED' ? AppColors.positive : AppColors.secondary,
    actions: _docNo != null ? [_buildPrintButton()] : const [],
  );

  @override
  Widget build(BuildContext context) {
    refreshScreenHeader(); // call every build — header must track current state
    return ...; // body starts directly with real content, no title block
  }
}
```
Global, app-wide preferences (Theme, Density) live ONLY in the `TopBar`'s avatar popup menu — never as a persistent per-screen `actions:` icon. **Action buttons (Save / Save Draft / Approve / Cancel / Print), superseding the earlier body-row rule**: on **desktop** they go in `TopBar.actions` as `SakalHeaderActionButton` (`core/widgets/sakal_header_action_button.dart` — `kind:` save/approve/cancel/neutral gives each a contrasting color on the navy bar), built inside `buildScreenHeader()` gated on `!Responsive.isMobile(context)`; on **phones** the same buttons stay as a slim body-level `Wrap` row (the AppBar has no spare width). Template: `purchase_order_entry_screen.dart`. Swept app-wide 2026-12-28 (Product, Price Master, Bank Statement, Customer/Supplier panel, User Location Access, Template Designer moved; Company/Backdated/Quick Invoice Setup/Consumption Areas restyled). Buttons inside dialogs, per-row actions (e.g. Pending Approvals' Post) and one-shot wizard steps (Accounting Setup) stay where they are.
**Rollout status**: mechanism built + proven on 4 screens (Quick Invoice Setup, Sales Quotation list/entry, GRN entry) 2026-08-06. The large majority of screens are NOT yet migrated (additive/opt-in — `TopBar` falls back to its pre-existing company-name/blank title when no screen has registered a header) — migrate opportunistically, same rollout shape as `SakalAdaptiveList`/`SakalAutocomplete`. Template: `grn_entry_screen.dart`.
**Real regression, fixed 2026-08-06**: the first version never cleared the header on `dispose()` at all (to dodge a different race with the pop-reveal `RouteObserver` hook above), which left the TopBar stuck showing a screen's title forever after navigating away via `context.go()` to a screen that doesn't use this mixin. Fixed with an ownership token (`_screenHeaderOwner` in `screen_header.dart`) — `dispose()` only clears the header if this screen is still the current owner (nothing else has claimed it since); see `design_system_guide.md` §5.1 for the full trace of both scenarios this resolves. Any future change to this mixin must preserve the ownership check, not just the `RouteObserver` hook, or one of the two bugs comes back.

### Line-items grid — desktop tables and phone editors
Use the mobile branch selected by `Responsive.isMobile(context)` and `TouchLayoutScope`. Keep phones in the touch layout when rotated and retain the touch layout on tablets. For phone redesigns follow `sales_invoice_phone.dart` and `grn_phone.dart`. Use dedicated phone cards with at most two fields per row, reusing the screen's line builder, controllers, totals, validation and permissions. Older mobile screens can continue to use `SakalLineItemCard`.

Use `DocumentBottom` in `lib/core/widgets/mobile_document_widgets.dart` for sticky phone actions. It handles keyboard insets and the safe area. Keep Quick Invoice's landscape rail for short screens and require review before saving. On a phone, GRN Save Draft and Approve sit next to each other and edited lines may be collapsed. The phone compares the current form with the last successful save before approving so the user cannot accidentally approve an older server copy. Desktop retains its existing approval flow.

On desktop use one `SakalTableHeaderBar` shown once above the list + a plain bordered `Row` per line (bottom border, no card chrome), with cell widths/flex matching the header exactly so columns stay pixel-aligned. **Never render `SakalLineItemCard` unconditionally** — confirmed live 2026-08-06 on Sales Quotation Entry and GRN Entry, both showing tall repeating mobile-style cards on desktop, wasting significant vertical space compared to a compact table. A column whose visibility varies per-row (e.g. a "Converted" or "Barcode" column that only some lines populate) still gets a header cell if ANY row could show it — compute that once (`_lines.any(...)`, or a company-level setting rather than a per-row one), and render a blank placeholder cell (not a shifted layout) on rows where it doesn't apply, so columns never drift out of alignment row-to-row.
**Mobile enhancement**: within each `SakalLineItemCard`, pair secondary fields into a 2-column grid via `SakalFieldRow(isMobile: true, children: [a, b])` (chunk the field list two at a time) instead of leaving them as a loose `Wrap` — predictable pairing instead of however-it-happens-to-wrap. `SakalLineItemCard.fields` is required but accepts `const []`; put the grid in its `body` slot instead.
**Mandatory self-check** — Inspect the entry screen and any phone part file for `SakalLineItemCard(`, custom phone cards and the desktop table. Confirm that cards only render in the mobile branch and that the desktop header and cells still align. Check both orientations, 320 and 390 logical pixels, the keyboard, associated sheets, draft resume, company flags, packaging, barcode traceability and batch/serial validation. Keep manual lookup available for Direct documents. Against PO receives only order lines. Test with real devices separately from simulated results.
Template: `sales_invoice_entry_screen.dart:2107-2268` (the original correct implementation), `sales_quotation_entry_screen.dart`/`grn_entry_screen.dart` (2026-08-06 ports, including the mobile 2-column grid and the per-row-optional-column handling above).

### Print / PDF support (every entry screen that produces a saved document)
Every transaction document a user can save (PO, GRN, Purchase Invoice, Purchase Return, Material Requisition, Material Issue, Stock Transfer Request, Stock Transfer, Stock Receipt, Finance Voucher, ...) must be printable. The underlying system (`lib/core/printing/` — `PrintEngine`, `PrintTemplate`/`PrintElement`, `PrintFieldRegistry`) is fully generic; adding print support to a new module is additive-only, never a change to the engine:
1. `print_field_registry.dart` — add the module's scalar fields, table name(s), row fields to all 4 switches (`scalarFields`, `tableNames`, `rowFields`, `documentTypeLabel`) and to the `documentTypes` list.
2. `default_templates/<module>_default_template.dart` — a hardcoded fallback template mirroring an existing one of the same shape (e.g. `purchase_return_default_template.dart` for a header+lines+charges+totals document).
3. `print_template_provider.dart` — one `defaultTemplateFor()` switch case.
4. `print_sample_data.dart` — one `forDocumentType()` case with placeholder data, for the template designer's Preview button.
5. The entry screen itself — `_buildPrintDocument()` (map the screen's own state into the registry's field names), `_print<Doc>()` (fetch company + template, call `PrintEngine.printDocument`), `_buildPrintButton()` (icon button, `Tooltip`, spinner while `_printing`), wired into `build()`'s header row (both mobile and desktop branches) guarded by `<docNo> != null` (no button until the document has been saved at least once) — same placement as the Save/Approve buttons above, see any of the Inventory module screens as a template.
Template: `lib/features/inventory/presentation/screens/stock_transfer_entry_screen.dart` (has the fullest shape: header + lines + charges + totals).

**Signature fields (`signatures.prepared_by`/`signatures.authorised_by`) are now registered for EVERY document type, not just VOUCHER** (fixed 2026-07-18 — real gap: every non-voucher default template already rendered "Prepared By"/"Authorised Signatory" as static unbound text, so the label printed with no name under it on every module's print, on every company, since these features were first built). `print_field_registry.dart`'s `scalarFields()` appends a `_signatureFields` const (mirroring the existing `_companyFields` idiom) to every document type's list — a new document type gets these fields automatically, no per-type registration needed. Still two things every NEW module's print support must do that the registry fix alone doesn't cover:
1. **Template**: bind the signature line(s) as `PrintElementType.field, bind: 'signatures.prepared_by'/'signatures.authorised_by', label: '<Your Own Wording>: '` — never `PrintElementType.text` with a static string. Reuse whatever role-specific wording fits the document (`'Received By: '` for GRN/Stock Receipt, `'Requested By: '` for Material Requisition/Stock Transfer Request, `'Issued By: '`/`'Received By: '` for Material Issue, etc.) — the element `id`/`label` text is presentational per-module choice; only the `bind` path is fixed to the two universal keys.
2. **Entry screen**: `_buildPrintDocument()` must supply a `'signatures': {'prepared_by': ..., 'authorised_by': ...}` map, resolved from the loaded header's `created_by`/`approved_by` UUIDs against the screen's own already-loaded `_users` list (`getUsersForAutocomplete`, id→full_name — every entry screen already loads this for other pickers, so this is reuse, not new plumbing). `approved_by` naturally resolves to `null`/blank on a still-DRAFT document — that's correct, not a bug to fix (an unsigned document has no signature yet).
Sales Invoice (2026-07-18) is a deliberate exception: its own default template is a POS receipt with no signature block at all (never had one, not a gap) — but `_buildPrintDocument()` still supplies the `signatures` map regardless, so a company's own custom template can bind to it via the print designer if they want one.
**As of 2026-07-18**: registry + all 16 non-voucher default templates fixed app-wide. Data-supply (`_buildPrintDocument()`) wired for Sales Invoice and Sales Order only so far (the two modules with concrete evidence of the bug); the remaining ~10 modules' entry screens (PO, GRN, Purchase Invoice, Purchase Return, Material Requisition, Material Issue, Stock Transfer Request/Transfer/Receipt, Stock Adjustment, Opening Stock, Stock Count, Stock Count Review, Price Master) still need the same small `_buildPrintDocument()` addition — mechanical, low-risk, one screen at a time. Voucher already worked correctly before this fix (confirmed) and needed no change.
**As of 2026-08-19: fully complete app-wide.** Every remaining module's `_buildPrintDocument()` now supplies `'signatures'` (top-level, sibling of `'header'`, never nested inside it — that nesting was the actual root cause of every "blank Prepared By" report, not a data-population gap as first suspected each time). 8 modules (GRN, Purchase Return, Purchase Invoice, Material Issue, Stock Transfer Request/Transfer/Receipt, Stock Adjustment) had no `_users`/user-lookup plumbing at all yet — added `getUsers()`/`getUsersForAutocomplete()` through the remote datasource + repository interface + impl for each, not just the screen. Stock Count is a deliberate exception: it has no approve step of its own (only Submit — approval happens one level up on Stock Count Review), so its `authorised_by` binds to its own `submitted_by` column instead of a nonexistent `approved_by`. See the `PrintElementType.block` entry below for the same-session letterhead redesign this shipped alongside.

### `PrintElementType.block` — a guaranteed-aligned multi-line group within one row (2026-08-19)
The flat x/y/w row model (see the class comment on `PrintElement` in `print_models.dart`) has **no way to make one row's column boundary provably match another's** — three separate attempts at keeping a multi-line company-info/title block "aligned" via matching flex ratios across sibling rows (identical `w:` values, then a fixed-width shared column) all still drifted out of alignment in the real renderer, confirmed live, non-negotiably, by the user pointing at the rendered PDF each time despite the flex math appearing correct on paper. The only actual fix: a new `block` element type — a fixed vertical stack of sub-elements (each a normal `field`/`text` element with its own bind/label/font) rendered as **one `pw.Column`**, so line 2 sits directly under line 1 *by construction*, not by any cross-row matching at all.
- Every letterhead across all 22 templates (Journal Voucher + the shared Payment/Receipt/Contra `voucher_default_template.dart` + all 20 transaction templates) is now ONE row: `logo` (x:1) + `company_block` (x:2, lines: company_name/address/city) + `title_block` (x:3, lines: title/doc-no/date, `font: PrintFont(align: PrintAlign.right)` on the block itself, right-aligned) — replacing the old pattern of a big centered ALL-CAPS banner title below a divider, with separate doc-no/date fields further down.
- **A right-aligned block needs `pw.Row(mainAxisAlignment: end)` wrapping the Column, NOT `pw.SizedBox(width: double.infinity)`.** The SizedBox approach was tried first and looked like it worked — but only because "Journal Voucher" itself is wide enough to nearly reach the true margin anyway; shorter titles on other documents (e.g. "Purchase Return") exposed that the Column was still shrink-wrapping to its own widest line, leaving a visible gap short of the same right margin the divider/table below it correctly reaches. `pw.Row`'s own space-filling behavior is far more basic and reliably implemented in this `pdf` package than an infinite-width `SizedBox` nested inside an `Expanded`.
- The logo's own displayed size in any letterhead is capped to a compact 0.5in box (`pdf_canvas_renderer.dart`'s image case) regardless of the company's configured `logo_width_inch`/`logo_height_inch` — a full 1in-default logo shared a row with 2-3 lines of text either way (beside it or on its own row), and made that row far taller than the text needed, wasting significant vertical space. The company's full configured size still applies elsewhere (the separate Reports PDF header).
- Model/renderer support (`print_models.dart`'s `PrintElement.lines` + `fromJson`/`toJson`, both `pdf_canvas_renderer.dart` and `pdf_flow_renderer.dart`'s `block` case, `print_template_designer_screen.dart`'s `_ElementDraft.lines` + all 4 exhaustive `PrintElementType` switches) is generic and reusable for any future multi-line-group need, not letterhead-specific. The designer's own "change element type" dropdown deliberately excludes `block` as a selectable target for an existing non-block element — there's no per-line editor UI yet (Phase 2), so it only ever appears where a default template already places one; opening such a template in the designer still preserves its `lines` on save even without a rich editor for them.
- Accent styling that shipped alongside in the same pass, applied to every template: `div1`(under the letterhead)/`div3`(before signatures) upgraded from the default thin grey `line` to a thicker navy one via `h: 1.4, font: PrintFont(colorHex: '#1B3A6B')` — a `line` element's `h`/`font.colorHex` are opt-in thickness/color overrides only when set away from the type's own defaults (`h: 10`, `colorHex: '#000000'`), so every template that doesn't explicitly set them renders identically to before; a `div_totals` thin rule (`h: 0.5`) added directly above every totals block that has one; "sign above the line" thin rules added above every signature field, matching however many signature columns that specific document actually has (one/two/three) and their real widths, never assumed uniform. Shared print footer (`Printed By: <user> | Printed On: <timestamp>` left-aligned, `Page N of M` right-aligned, `pw.Row(mainAxisAlignment: spaceBetween)`) now wired via `printedByName`/`printedOn` params on every entry screen's `PrintEngine.printDocument()` call, not just Finance vouchers.

### Error handling — never interpolate a raw exception into user-facing text
Every save/action catch block uses `ErrorPresenter.format(e, action: '...')` (`lib/core/errors/error_presenter.dart`) + `AppLogger.error('<Tag>', e, st)` (`lib/core/utils/app_logger.dart`) — never `'Unexpected error: $e'` or a bespoke per-screen `_serverError(DioException e)` helper again:
```dart
} catch (e, st) {
  AppLogger.error('MyScreenSave', e, st);
  setState(() { _saving = false; _actionError = ErrorPresenter.format(e, action: 'save this document'); });
}
```
`ErrorPresenter.format` already knows how to read a `DioException`'s response body (PostgREST's `message`, itself already promoted from `details` by `DioClient`'s own interceptor — see "DioClient JWT rules" below) — a single catch clause replaces the old two-branch `on DioException catch (e) { ... } catch (e) { ... }` shape, so this is a net simplification, not an addition.
**History**: found live 2026-07-27 during a QA-checklist pass — 37 files interpolated a raw Dart exception into a snackbar/error banner in the catch-all branch, in 3 slightly different shapes (some with a bespoke `_serverError()` helper, some inlining `e.response?.data?['message']`). Fixed across every Finance/Sales/Purchase entry+list screen the same session; the remaining files with the old pattern are opportunistic follow-up — never write the old pattern in a new screen.

### Crash visibility — `AppLogger`
No crash-reporting SDK is configured in this app — `AppLogger` (`lib/core/utils/app_logger.dart`) is the only record of what went wrong on a device, so every catch block should call it (see above), not just the ones that also show the user a message. Wired at the framework level in `main.dart` (`runZonedGuarded` + `FlutterError.onError` + `PlatformDispatcher.instance.onError`) so uncaught errors are captured too, with zero per-screen wiring needed. Persists a rotating local file via the already-present `path_provider` package (skipped on web) plus an in-memory ring buffer for the in-app viewer at `/dev/logs` (`log_viewer_screen.dart`, linked from the TopBar's account menu — "View Logs"). Nothing new required per screen beyond the existing "Error handling" rule above.

### Row disposal — `DeferredRowDisposal` mixin, never dispose a removed row immediately
A per-row `FocusNode`/`TextEditingController` (a line, a charge, a bill-apply row) must never be disposed synchronously inside the same `setState` that removes it from a live list — it may still be attached to a widget in the current frame, and disposing it throws "used after being disposed". Use `lib/core/utils/deferred_row_disposal.dart`:
```dart
class _MyRow implements DisposableRow {
  final FocusNode node = FocusNode();
  @override void dispose() => node.dispose();
}
class _MyScreenState extends ConsumerState<MyScreen> with DeferredRowDisposal<MyScreen> {
  void _removeLine(_MyRow row) {
    setState(() => _lines.remove(row));
    deferRowDisposal(row); // NOT row.dispose() here
  }
  @override
  void dispose() {
    for (final l in _lines) { l.dispose(); }
    disposeDeferredRows(); // flushes everything deferred above
    super.dispose();
  }
}
```
**History**: the underlying crash was found and fixed independently, screen by screen (Sales Invoice, Cash Receipt, Journal Voucher, Expense Voucher), each hand-rolling its own `_pendingXDisposal` list before this mixin existed. Extracted into a shared mixin 2026-07-27 after a QA pass found two still-unfixed live instances (`price_master_entry_screen.dart`'s `_removeLine` — the one with an actual `FocusNode` in play, and `sales_invoice_entry_screen.dart`'s charge rows) plus several in `finance_voucher_entry_screen.dart`. Any screen with row deletion uses this mixin from the start — don't hand-roll the pending-list bookkeeping again.

### Pagination — `PagedListController` for any list expected to grow
Flat `limit: 200-500` single-shot fetches with no real paging are a real gap on ~20 list screens (only `product_list_screen.dart`/`common_masters_screen.dart` had hand-rolled paging before this). Any new list screen expected to grow past ~50-100 rows uses `lib/core/utils/paged_list_controller.dart`'s `PagedListController<T>` + `SakalAdaptiveList`'s `onLoadMore`/`hasMore`/`loadingMore` params (scroll-triggered, not a manual button) from the start:
```dart
final _controller = PagedListController<Map<String, dynamic>>(
  fetchPage: ({required limit, required offset}) => repo.listThings(..., limit: limit, offset: offset),
);
// initState: await _controller.loadFirstPage(); build(): rows: _controller.items,
// onLoadMore: _loadMore, hasMore: _controller.hasMore, loadingMore: _controller.isLoadingMore
```
Search should be server-side (pass `search:` into `fetchPage`, debounced ~350ms with a `Timer`) rather than a client-side filter over already-loaded rows — a client-side filter silently misses anything not yet paged in. Template: `expense_voucher_list_screen.dart` and `journal_voucher_list_screen.dart` (the latter's shared `listHeaders()` repository method gained `limit`/`offset`/`search` params for this — `finance_voucher_list_screen.dart`/`contra_voucher_list_screen.dart` explicitly pass `limit: 500` to preserve their pre-pagination behavior since they haven't been converted yet). The other ~15+ list screens are opportunistic follow-up, same rollout shape as `SakalAdaptiveList`/`SakalAutocomplete`.

### Company-configurable line fields (Pack/Loose Qty, Barcode) — every screen with a product/item line
Two company-level settings must be respected by every screen that has a product/item code line, computed once in `build()` and threaded down to the line-rendering method(s) as plain bool params — never re-read per-row:
```dart
final showLooseQty = (session?.qtyEntryMode ?? 'PACK_AND_LOOSE') != 'PACK_ONLY';
final showBarcode  = session?.enableBarcode ?? false;
...
_buildLinesCard(locked, showLooseQty, showBarcode);
```
- **`showLooseQty`** (`ric_companies.qty_entry_mode`, migration 034) — gates whether a "Qty Loose" field renders next to "Qty Pack". When hidden, the Pack field's label switches to the bare unit name (`showLooseQty ? 'Qty Pack' : 'Quantity'`) rather than staying labeled "Qty Pack" with no counterpart. Applies to every NEW-lot quantity entry (a document's main line, and a `+`-direction batch/serial sub-row entering a fresh lot) — never to a candidate picker confirming/allocating against an already-known EXISTING lot (that field has no conversion-factor context and stays single-quantity, same reasoning as every `allocatedQty`-style picker in the app: Material Issue's/Stock Adjustment's/Purchase Return's/Stock Receipt's batch or serial candidate rows).
- **`showBarcode`** (`ric_companies.enable_barcode`, migration 027, locked once products exist) — gates the barcode scan `TextFormField` itself, not just its usefulness. Never render it unconditionally.
- **Real gap found and fixed (2026-07-08)**: both settings already existed and were correctly wired in GRN/Purchase Order from day one, but four more screens (Material Requisition, Stock Transfer Request, Stock Transfer, Stock Adjustment) grew their own barcode field later without this gating, and two screens (Stock Adjustment, Stock Receipt) had the Loose Qty *controller* in their row model but never rendered the *field*. A full-app audit was needed to find every offender — before considering a new screen's line entry complete, grep for `qtyPackCtrl`/`qtyLooseCtrl`/`barcodeCtrl` in the file and confirm `qtyEntryMode`/`enableBarcode` gates each one.
- **Batch/Serial is intentionally NOT part of this pattern.** `rim_products.tracking_type` (`NONE`/`BATCH`/`SERIAL`/`BATCH_WITH_EXPIRY`) is a per-PRODUCT attribute, never a company-level toggle — there is no `ric_companies` column for it and none should be added. Every transaction screen already branches correctly on each line's own product's tracking_type (`isBatchTracked`/`isSerialTracked` getters) — nothing to gate beyond that.

### MANDATORY pre-completion self-check — Pack/Loose, Barcode, Batch/Serial
This exact class of bug (Pack/Loose/Barcode gating silently missing on a new screen) has recurred across **multiple separate sessions** (2026-07-08's full-app audit, then again inside the Stock Count build) despite being documented above. Narrative documentation alone has proven insufficient — it gets read, not mechanically applied. Treat the following as a **hard gate, not a suggestion**: run these checks and state the result before telling the user a line-entry screen is done, every time, no exceptions.

1. **Grep the new screen file** for `qtyPackCtrl|qtyLooseCtrl|barcodeCtrl|showLooseQty|showBarcode|trackingType|isBatchTracked|isSerialTracked` (see any recent module's build for the exact command). For every `qtyPackCtrl`/`qtyLooseCtrl` pair, confirm the Loose field is actually gated by `showLooseQty` — not just present in the row model (076/077's original bug: controller existed, field was never rendered). For every barcode-capable field, confirm it's wrapped in `if (showBarcode)` — never rendered unconditionally.
2. **If the screen has ANY "which code was scanned" traceability field** (a `barcode` column being saved onto a transaction line): verify it holds **what the user actually scanned this session**, not a value silently defaulted from the product master's own catalog barcode/part number. These are two different pieces of data — a catalog value is a MATCH KEY for resolving a scan to a product; a traceability value is an AUDIT TRAIL of what was scanned. Conflating them (using the catalog value as the saved traceability value regardless of whether scanning even happened) was a real bug found and fixed in the Stock Count build (2026-07-08) — the two need separate fields on the row model (e.g. `catalogBarcode`/`catalogPartNumber` vs `scannedCode`), and the save payload must use the latter.
3. **If the screen has a "resume a saved draft" path** (re-opening a DRAFT), confirm the datasource's read query (`getLines`/equivalent) actually fetches everything the entry UI needs to keep working after resume — not just what was needed for the *first* save. A screen that works right after creation but silently degrades after being reopened (e.g. scan-to-jump losing its match data because the resume query's product embed didn't select `barcode`/`part_number`) is exactly as much a bug as never having built the feature, and is easy to miss because it only shows up on a second session, not the one where the screen was built and smoke-tested.
4. **Batch/Serial**: confirm every product/item line branches on `tracking_type` (`isBatchTracked`/`isSerialTracked`), and that whichever UI shape is appropriate for this specific document (new-lot free-text entry vs. existing-lot candidate picker — never both, never neither) is actually wired for both BATCH and SERIAL, not just one.

/ **Why this keeps happening**: building a new screen by mirroring an existing template silently propagates whatever the template itself got right — if the template has the gap, the copy does too, and if the new screen is written fresh rather than copied, it's easy to remember the "big" business logic and forget these smaller cross-cutting details. Neither failure mode is fixed by reading CLAUDE.md once at the start of a session; it's fixed by re-running this literal check at the *end* of building each screen, using the actual current state of the file, not memory of what was intended.

### Definition of complete (every new transaction screen)
Before considering a new entry/list screen pair done, check all six:
1. **Permissions** — `ScreenPermissionMixin`, `canAdd`/`canEdit`/`canApprove` gate the right buttons.
2. **Security** — RLS policy follows the `auth_rw_<table>` convention, no permissive dev-style policy.
3. **Responsiveness** — `SakalAdaptiveList` on the list screen, mobile/desktop branches on the entry screen, PLUS the "Row & Column layout distribution" mandatory self-check above (no bare multi-child `Row`, `Column` bodies use `stretch`).
4. **Offline support** — Drift local cache + `<module>_local_ds.dart` + `SyncEngine` enqueue on save; Approve stays online-only.
5. **Print support** — see above.
6. **Company-configurable line fields** — `showLooseQty`/`showBarcode` gating on every product/item line, PLUS the full **MANDATORY pre-completion self-check** above (run it, don't just remember it).

### PostgREST save (INSERT or UPDATE)
- No `Prefer: return=representation` header (causes 401 with RLS)
- PATCH uses `?id=eq.<id>` filter

### Account pickers
Every account picker shows `[code] name`, searches code OR name, shows parent group as subtitle.
Use `Autocomplete` widget — never `DropdownButton` for accounts.

### Backend security (NEVER use these — Supabase lock-in)
- `auth.uid()` — NEVER
- `auth.jwt()` — NEVER
- `supabase_flutter` package auth — NEVER
- RLS policies: always use `current_setting('request.jwt.claims', true)::json` (portable PostgREST standard)

### Drift / offline guard
```dart
// kIsWeb guard — driftDatabase() crashes on web without web workers
if (!kIsWeb) { ... }
```
Web = always online, Drift only on mobile/desktop.

### DioClient JWT rules — never get these wrong
**Never inject the stored JWT into `/rpc/fn_login`.**
`fn_login` fetches a *new* token. If the stored token is expired, injecting it causes PostgREST to reject the call with `PGRST303 JWT expired` before even checking credentials — the user cannot log back in.
The `onRequest` interceptor in `DioClient` already guards this with `options.path == '/rpc/fn_login'`.

**Always handle 401 in `onError` — never let it bubble to the screen.**
Any 401 from a non-login endpoint means the JWT expired. The `onError` interceptor must:
1. Delete the stored JWT from `FlutterSecureStorage`
2. Call `DioClient.onSessionExpired?.call()` → GoRouter redirects to `/login`
3. Call `OfflineSessionCache.deactivate()` → prevents stale session restore on page refresh
Do NOT call `onSessionExpired` when the 401 comes from `fn_login` itself.

**Always show `details`, never just `message` — `onError` promotes this once for every screen.**
PostgREST error bodies are `{code, details, hint, message}` — `message` is the short `RAISE EXCEPTION` string (this codebase's convention is always a machine code, e.g. `'ACCOUNT_LINK_NOT_CONFIGURED'`), `details` is the actual human-readable text from `USING DETAIL = format(...)` — the field every "Error messages — never a raw ID" backend fix (see that section below) exists to populate. Real bug found live 2026-07-18: every save/action error handler in the app (confirmed: 75 occurrences across 43 files) read only `data['message']`, silently discarding `details` — meaning the user only ever saw the bare code, never the carefully human-readable text the backend built. Two screens (`purchase_order_entry_screen.dart`, `grn_entry_screen.dart`) had already independently discovered this and worked around it with their own private `_serverError()` helper, but the fix was never generalized. Fixed once in `DioClient`'s own `onError` interceptor — promotes `details` into `message` in place before `handler.next(error)`, so every existing (and future) `e.response?.data?['message'] ?? '...'` call site across the whole app automatically gets the richer text, no screen-level change needed. **Never write a new per-screen `_serverError()`-style helper for this** — it already happens for free at the interceptor level.

---

## Backend / PostgreSQL Rules (must follow on every new transaction module)

### Shared posting engines — never write directly to the ledger tables
Every module that posts GL entries or moves stock calls ONE shared procedure — never inserts into `rih_finance_headers`/`rid_finance_lines` or updates `rim_product_location` directly from its own `fn_approve_*`/`fn_post_*` function:
- **`fn_post_voucher(...)`** (`backend/migrations/037_voucher_posting_engine.sql`, fixed in `047_post_voucher_serial_no_fix.sql` + `048_post_voucher_ambiguous_column_fix.sql` + `058_voucher_balance_check_uses_base_amount.sql`) — the only entry point for auto-generated GL postings. Composes the existing `fn_save_finance_voucher` + `fn_post_finance_voucher` rather than reimplementing them; tags the header `source_doc_type/no/date` + `posting_source='AUTO'`; assigns each line's `serial_no` itself (1-based, array order) before calling `fn_save_finance_voucher` — that function requires it with no default (manual entry always supplies it), so every caller's line-object contract (`{account_id, trans_nature, trans_amount, ...}`) is deliberately left without it. Three real bugs found live: (1) `serial_no` was missing entirely until 047 — the very first `fn_approve_grn` call through this path failed NOT NULL; (2) once past that, its own `RETURNS TABLE (trans_no text, trans_date date)` made `trans_no`/`trans_date` implicit PL/pgSQL variables that collided with the same-named columns in its own closing `UPDATE rih_finance_headers` — fixed in 048 by qualifying with the table name; (3) both this function's own pre-check AND `fn_post_finance_voucher`'s authoritative DR=CR check summed raw `trans_amount` across all lines — meaningless once a voucher legitimately mixes currencies across lines (Purchase Bill's Exchange Gain/Loss line posts in base currency while every other line posts in the document's own currency), since amounts in different currencies aren't comparable. Fixed in 058 to sum `base_amount` instead — the one column guaranteed to share a single currency (the company's base currency) across every line of a voucher regardless of each line's own `trans_currency`. Invisible until Purchase Bill because every prior caller (manual vouchers, GRN) happens to keep a whole voucher in one `trans_currency`. **Any `RETURNS TABLE (col, ...)` PL/pgSQL function must qualify `col` with the table name in any query against a table with a same-named column** — the ambiguity is otherwise silent until that exact code path finally executes. **Any DR=CR balance check across a voucher's lines must sum `base_amount`, never `trans_amount`** — a voucher can legitimately mix trans_currencies across lines.
- **`fn_post_stock_movement(...)`** (`backend/migrations/036_stock_posting_engine.sql`, negative-stock checks added in `060_stock_movement_negative_stock_check.sql` + `063_purchase_return_batch_serial.sql`) — the only entry point for stock movement. Writes `ril_stock_ledger` (immutable) and updates `rim_product_location.current_stock`/`cost_price` atomically, guaranteeing `current_stock` always equals `SUM(ledger.qty_change)`. Two independent negative-stock rules, checked in this order: (1) **batch/serial-tracked products (`p_batch_no`/`p_serial_no` supplied) can NEVER go negative** — a batch or serial is a specific identifiable lot/unit, not a fungible quantity, so `allow_negative_stock` flags never apply to it, full stop (`BATCH_INSUFFICIENT_STOCK`/`SERIAL_NOT_IN_STOCK`); (2) untracked/aggregate products fall back to the **item-AND-location** `allow_negative_stock` flag combination from 060 (`NEGATIVE_STOCK_NOT_ALLOWED`) — both must explicitly permit it, checked only for outward movements. `v_batch_stock_balance`/`v_serial_stock_status` (063) are plain `ril_stock_ledger` aggregate views for UI hints ("Available: N") — the ledger itself, never a separate running-balance table, stays the one source of truth for both.
Every future module (Purchase Invoice, Sales Invoice, Transfer, Adjustment) calls these two, not bespoke SQL.

### Concurrency — row-level locking, and a real gotcha to avoid repeating
Use `SELECT ... FOR UPDATE` on any row a concurrent writer could race on (e.g. `rim_product_location`, PO/GRN lines) — see `fn_post_stock_movement` for the pattern. Locking is scoped per row, not global: different rows never contend.
**`SELECT ... ORDER BY ... FOR UPDATE` does NOT guarantee PostgreSQL acquires locks in that ORDER BY sequence** — the sort and the row-locking are not reliably sequenced together. When a function must lock multiple rows in a deterministic order to avoid deadlocks, lock **one row per statement**, in a loop over an already-sorted key list (see `fn_approve_grn`'s PO-line-locking loop in `038_grn.sql` for the correct pattern — this was a real bug caught on self-review).
**Fixed lock order** (binding on every future function touching more than one row-type): PO lines, then `rim_product_location` rows sorted by `product_id`.

### Period / backdate checks — every posting function's first validation
`fn_check_period_open(company_id, trans_date)` and `fn_check_backdate_allowed(client_id, company_id, transaction_type, trans_date)` (`backend/migrations/035_period_close_backdated_control.sql`) must be called by every `fn_approve_*`/`fn_post_*` as its first action, before any other validation. Enforced only at Approve/Post — never block a DRAFT save, since drafts don't affect books.

### RLS policy convention — never a permissive dev policy on a real table
Every new table uses the `auth_rw_<table>` pattern (see `013_chart_of_accounts.sql`, `031_purchase_orders.sql`, `032_account_link_setup.sql`):
```sql
CREATE POLICY "auth_rw_<table>" ON <table>
    FOR ALL TO authenticated
    USING     (client_id  = (current_setting('request.jwt.claims', true)::json->>'client_id')::uuid
           AND company_id = (current_setting('request.jwt.claims', true)::json->>'company_id')::uuid)
    WITH CHECK(client_id  = (current_setting('request.jwt.claims', true)::json->>'client_id')::uuid
           AND company_id = (current_setting('request.jwt.claims', true)::json->>'company_id')::uuid);

REVOKE ALL ON <table> FROM anon;
GRANT SELECT, INSERT[, UPDATE] ON <table> TO authenticated;
```
Never `CREATE POLICY ... FOR ALL USING (true) WITH CHECK (true)` on a real migration table — that permissive shape belongs only in pgTAP test fixtures, and was mistakenly copied into a real migration once already (caught and fixed same-session).

### Every `CREATE VIEW` MUST include `WITH (security_invoker = true)` — CRITICAL, no exceptions
**A real, severe production bug, found live 2026-09-13 via a user report** (Purchase Order Register showed another tenant's own purchase orders): a PostgreSQL view executes Row Level Security using the **view owner's** security context by default, not the querying user's — this is documented Postgres behavior, not a bug in Postgres itself. Every view in this schema is created via a direct superuser connection during development (the Supabase SQL Editor, or a direct `psql`/`pg`-based deploy tool), so every view is owned by `postgres`, which has `rolbypassrls = true`. Without `security_invoker = true`, querying such a view via PostgREST silently runs with `postgres`'s RLS-bypassing context **regardless of the actual JWT's client_id/company_id** — every tenant's rows leak to whichever tenant happens to query the report. Any `client_id`/`company_id` filter written into the view's own SQL is NOT the real security boundary and never was — RLS on the underlying tables is supposed to be that boundary, and `security_invoker=false` silently defeats it entirely.
```sql
CREATE OR REPLACE VIEW v_my_report AS
SELECT ...
FROM ...;

ALTER VIEW v_my_report SET (security_invoker = true);   -- MANDATORY on every view, no exceptions
```
**Correction (2026-10-25, found live)**: the inline `CREATE VIEW ... AS <query> WITH (security_invoker = true);`
form shown in earlier revisions of this doc does **not** parse — PostgreSQL's real grammar places a view's
`WITH (options)` clause before `AS query`, not after it; `ALTER VIEW ... SET (...)` as a second statement
(exactly migration 194's own pattern, e.g. `v_product_master_report`) is the only form that actually deploys.
Hit live while writing migration 235 — the single-statement form failed with a plain `syntax error at or near "("`
with no indication the cause was the trailing `WITH`, costing real debugging time before the two-statement form
was found by grepping this project's own already-working migrations instead of trusting this doc's own snippet.
**Always verify a security_invoker fix against a real working example in this repo before trusting this snippet.**
Fixed app-wide in migration 185 (`ALTER VIEW ... SET (security_invoker = true)` on all 73 existing views, metadata-only, no recreation needed) — verified directly by querying a view as the `authenticated` role with a real tenant's JWT claims set and confirming only that tenant's rows come back. **Any future `CREATE VIEW`/`CREATE OR REPLACE VIEW` that omits this clause reintroduces a cross-tenant data leak** — this applies to every reporting-engine view (Sales/Purchase/Inventory/Finance/Master Data reports) and any future view of any kind. Functions (`SECURITY DEFINER`/`SECURITY INVOKER`, e.g. Account Ledger, Trial Balance) are a separate, already-correct mechanism and are not affected by this specific issue — this rule is about `CREATE VIEW` specifically.

### Location isolation (migration 241) — every new table with a location column
Shop users only see/write their assigned locations; HO users ("Access to all locations", `rim_users.all_locations`)
see everything. Mechanism: all-locations users log in with the normal `authenticated` role (zero overhead); everyone
else gets `authenticated_scoped` (a member of `authenticated`, so it inherits every GRANT and every `auth_rw_<table>`
policy) plus ONE extra `AS RESTRICTIVE` policy `loc_scope` per location table. Chosen by benchmark — see
`sakal/docs/screens/plan_multi_shop_virtual_company.md` ("Data isolation — FINAL design"); a per-row
`fn_can_access(location_id)` style policy was ~100x slower, never write one.
- **New table with `location_id` (or `from_location_id`/`to_location_id`)**: after the `auth_rw_<table>` policy, add
  `SELECT fn_apply_location_isolation('<table>'::regclass);` — it picks the right predicate (location / from-or-to).
- **New line/child table** of a location header: add `location_id` (+ `to_location_id` for transfer-type headers), a
  BEFORE INSERT trigger copying it from the header, and the header's `trg_locprop` propagation — copy the generator
  pattern in 241 §5 rather than hand-writing. Then `fn_apply_location_isolation`.
- **New document type writing `rid_transaction_line_batches`/`_serials`/`rid_transport_details`**: insert its header
  into `ric_doc_location_sources`, or every save raises `DOC_LOCATION_SOURCE_MISSING` (deliberately loud, never
  silently unscoped).
- Deliberately company-wide: `ril_trans_no_seq` (requests/receipts are numbered at the OTHER location),
  `rim_exchange_rates` (stock valuation reads every location's rates), loyalty tables, opening balances, masters.
- **Flutter**: a field naming the location a document is booked at uses `accessibleLocationsProvider` (or
  `onlyAccessibleLocations(list, accessible)` for a datasource's own list); a field that may point anywhere (a
  transfer's destination) and HO setup screens keep `locationsProvider`. Test files override
  `accessibleLocationsProvider` or the screen hangs in `pumpAndSettle`.
- Invariant: an all-locations user has NO `ric_user_location_access` rows (triggers enforce it). This is what keeps the
  ~60 older report views/functions using the "no rows = all locations" pattern correct without rewriting them.

### The three root tenancy tables are RLS-critical too, not just leaf tables
`ric_clients`/`ric_companies`/`ric_locations` (migration 001) shipped with a permissive `dev_allow_all_*` policy (`USING (true) WITH CHECK (true)`) — its own comment said "tighten before production deployment," but no later migration ever did, since every subsequent table followed the `auth_rw_<table>` convention from creation and these three predate that convention entirely. Found live 2026-09-14 (Production-Readiness Roadmap, Phase B prep): any tenant's JWT could `SELECT` all rows from all three tables with no filter, leaking every OTHER tenant's client/company/location names. Fixed in migration 188. Scoping is NOT the standard `auth_rw_<table>` shape since these tables sit ABOVE `client_id`/`company_id` rather than carrying them as ordinary columns:
- `ric_clients` has no `client_id`/`company_id` column — it IS the client. Policy: its own `id` = JWT's `client_id` claim.
- `ric_companies` has `client_id` but no `company_id` — it IS the company. Policy: `client_id` matches AND its own `id` = JWT's `company_id` claim.
- `ric_locations` already carries both — standard `auth_rw_<table>` pattern applies directly.
**Lesson: a table predating the RLS convention is not "grandfathered in safe" — it's exactly the kind of table a later audit needs to re-check, since nothing ever forces old tables to pick up a new convention automatically.** `fn_register_client`/`fn_login` are unaffected (SECURITY DEFINER bypasses RLS/GRANTs on the calling role entirely).

### Migration idempotency — every CREATE TRIGGER / CREATE POLICY needs a DROP IF EXISTS first
`CREATE TABLE IF NOT EXISTS`, `CREATE INDEX IF NOT EXISTS`, `ALTER TABLE ADD COLUMN IF NOT EXISTS`, `INSERT ... ON CONFLICT DO NOTHING`, and `CREATE OR REPLACE FUNCTION` are all naturally safe to re-run — but plain `CREATE TRIGGER` and `CREATE POLICY` are NOT (Postgres has no `IF NOT EXISTS` for either) and will error on a second run. Since a migration is very often re-run mid-session while iterating on a new module (a later statement fails, you fix it, you re-run the whole file), every new trigger/policy needs:
```sql
DROP TRIGGER IF EXISTS trg_<name> ON <table>;
CREATE TRIGGER trg_<name> ...

DROP POLICY IF EXISTS "auth_rw_<table>" ON <table>;
CREATE POLICY "auth_rw_<table>" ON <table> ...
```
Real bug caught live: migration 054 re-run failed with `trigger "trg_rih_purchase_invoices_updated_at" already exists` — would have hit the identical error on `CREATE POLICY` right after, had the trigger not been fixed first.

**Caveat on "`CREATE OR REPLACE FUNCTION` is naturally safe"**: that's only true when the parameter list and `RETURNS` shape are unchanged. Two distinct ways it isn't:
1. A function using `RETURNS TABLE (...)` is implemented via OUT parameters — Postgres raises `42P13 cannot change return type of existing function / Row type defined by OUT parameters is different` if you insert/reorder/remove a column in that list (even appending is sometimes fine, but inserting one in the middle — e.g. adding `manufacturing_date` next to `expiry_date` rather than at the end — never is).
2. Appending a genuinely new INPUT parameter (e.g. `fn_post_stock_movement`'s new 18th param) does NOT replace the old function — Postgres matches by parameter-type list, so a changed list targets a different signature and silently creates a second OVERLOAD, leaving the old one live. Any caller that omits enough trailing default-having args to be ambiguous between the two arities then fails with `42725 function ... is not unique`. This is exactly the kind of caller a backward-compatibility test (verifying the OLD, shorter call shape still works) is designed to exercise — so it can surface even inside the same migration session that added the parameter, not just for genuinely old external callers.

Both need an explicit `DROP FUNCTION IF EXISTS fn_name(<old arg types>)` immediately before the `CREATE OR REPLACE`, same shape as the trigger/policy fix above. Both caught live in migration 080 (manufacturing_date retrofit): #1 widening `fn_compute_stock_count_variance`'s `RETURNS TABLE`, #2 appending `fn_post_stock_movement`'s new parameter.

### New client-scoped table — add it to the tenant purge list in the same migration
`fn_delete_client_permanently` (229, latest 248) deletes from an explicit `v_tables` array under
`session_replication_role = replica`, so a table missing from that array is silently ORPHANED, never a loud error.
Missed twice (238's `ric_outbound_emails` → fixed in 239; 244's Cash Transfer tables → fixed in 248). Any migration
that creates a table with a `client_id` column must also re-issue that function with the new name added (copy the
latest definition). Check: every `information_schema.columns` table with `client_id` appears in
`pg_get_functiondef('fn_delete_client_permanently(uuid,text,text)'::regprocedure)`.

### New function names — check the LIVE database for the name first, every time
`CREATE OR REPLACE FUNCTION` with a name AND parameter-type list that already exist silently REPLACES that function,
even when it belongs to a different module. Real incident (2026-12-16, migration 244): a new Cash Transfer
document's approve function was named `fn_approve_cash_receipt(uuid,uuid,text,date,uuid)` — identical to the Sales
Cash Receipt's own approve function — and the first apply overwrote it on the dev DB; its own pgTAP test passed
regardless. Restored from migration 114 and the new objects renamed (`fn_*_cash_transfer_receipt`,
`rih_cash_transfer_receipts`). Before writing a migration that creates a function, run
`SELECT oid::regprocedure FROM pg_proc WHERE proname = '<name>'` against the live DB (and grep `backend/`), and
choose a module-specific name — never a generic one another module may already use ("cash_receipt", "receipt",
"transfer", "payment").

### Postgres aggregate gotcha — no MIN()/MAX() for uuid
`SELECT min(some_uuid_column)` raises `function min(uuid) does not exist` — uuid has no default aggregate. Caught live in `fn_approve_purchase_invoice` picking an "any one product" anchor for account-link resolution. Use `SELECT col INTO v FROM ... LIMIT 1` instead (or `(array_agg(col))[1]` if it must ride inside a single aggregate query).

### Immutability — never edit a posted/approved transaction in place
Once a GRN/voucher/PO is APPROVED or POSTED, no screen or function may UPDATE its lines or amounts. A correction is always a new reversing entry + a new correct entry, never an in-place edit — this is what makes historical reports and backdated cost/tax corrections trustworthy. `fn_save_finance_voucher`/`fn_save_purchase_order`/`fn_save_grn` already enforce this (block edits once status leaves DRAFT); keep that enforcement in every future `fn_save_*`.

### Error messages — never a raw ID, always the human label
Never interpolate a raw UUID (or any other system-generated id) into a `RAISE EXCEPTION`/`USING DETAIL` message, or into any Flutter-side error/snackbar text. Always resolve and show the human label instead — `[code] name` for master data (accounts, taxes, products, charges), matching the Account Picker convention. This applies app-wide, backend and Flutter alike, not just posting functions.
```sql
-- WRONG — user sees a meaningless UUID
USING DETAIL = format('Tax %s has no Input GL account configured.', v_tax_row.tax_id);

-- CORRECT — resolve the label first (join/select the code+name columns you need)
USING DETAIL = format('Tax [%s] %s has no Input GL account configured.', v_tax_row.tax_code, v_tax_row.tax_name);
```
Real bug caught live: `fn_approve_grn` showed `Tax c4dc5508-...-a914f785fa35 has no Input GL account configured.` — fixed in `046_grn_readable_error_messages.sql` (also fixed the two "no account resolved for product" messages and the charge-tax message in the same function, which had the identical defect). When adding a new `RAISE EXCEPTION` that references a row, pull its code/name columns into the query already in scope rather than reaching for `.id` as a shortcut.

### VAT/tax on a goods-in-transit document (GRN, and future Transfer/Adjustment) — never post it, always defer
VAT is a recoverable asset, not part of inventory cost, and it isn't yours to claim until the actual supplier tax invoice exists. A GRN's `tax_amount`/`tax_group_id` (item) and `tax_id`/`tax_amount` (charge) are only an *estimate* from the tax group assigned at entry — posting Input Tax at GRN time recognizes a credit before the document that entitles you to it exists, and risks mismatching the real invoice's tax (rate changes, exemptions, rounding). Fixed in `fn_approve_grn` via migration 050 (GR/IR provisional-liability pattern, user-specified):
- **At GRN**: Stock Dr = tax-exclusive item value + tax-exclusive apportioned charges. Purchase Accrual Cr = tax-exclusive item value. Each additional charge Cr's (or Dr's, if `nature='DEDUCT'`) its own **provisional/clearing** account for its tax-exclusive amount. No VAT line anywhere.
- **At the Purchase Invoice** (built — migration 054, see the dedicated section below): Dr Purchase Accrual (clears what GRN credited) + Dr Input VAT (the *real* invoiced amount) + Cr Supplier Account (the real payable) — one such entry per originating supplier (goods supplier and each charge's own supplier, e.g. a transport company, are cleared independently against their own provisional account — charges are NOT yet cleared by Purchase Invoice, see below).
- A charge's `nature` (`ADD`/`DEDUCT`) must flip its own account's Dr/Cr direction — a DEDUCT charge (e.g. a supplier rebate) posts Dr instead of Cr, same unsigned amount, since it reduces the landed cost rather than adding to the provisional liability. (A real bug: this was never applied — every charge posted Cr regardless of nature — fixed in the same migration.)
- The GRN's own stored totals and printed document are untouched — `tax_amount` stays on `rid_grn_lines`/`rid_grn_charge_lines` as the reconciliation estimate for the future Purchase Invoice screen.
- **Real bug, fixed in migration 051**: every voucher line's `trans_currency` was hardcoded to the company's base currency, with `base_rate` hardcoded to `1` — a GRN raised in a foreign currency (e.g. EUR, base USD) posted as if it were already in base currency, no conversion at all (only `local_amount` was ever correctly computed). Fixed to match the Payment/Receipt Voucher convention: `trans_currency` = the GRN's own currency for every line; `base_amount = trans_amount × header.rate_to_base`; `party_amount`/`party_currency` resolved **per account** (same-currency shortcut when that account's own `account_currency_id` matches the GRN's currency, otherwise a real `fn_get_exchange_rate` lookup) — never blindly base currency.

### Purchase Bill (Purchase Invoice) — closes the GR/IR loop GRN opened (migration 054)
Matches SAP MIRO / Oracle Payables "match to receipt" — researched and confirmed against both before building. One supplier per bill, one currency per bill (GRNs of a different currency are filtered out at the picker, same convention as GRN's own "pick currency, then pick POs" step).
- **No new line-items table.** A GRN either belongs to a bill or it doesn't (whole-GRN billing only, no partial-GRN split across bills — v1 scope). `rih_grn_headers.billed_invoice_no`/`billed_invoice_date` IS the linkage — doubles as the "already billed" flag AND answers "which GRNs are in bill X" via a plain `WHERE`, no junction table. Reserved at DRAFT save already (not just Approve), so two draft bills can't both claim the same GRN; un-reserved and re-reserved on every DRAFT edit.
- **DR Purchase Accrual**: replicate each linked GRN's own `ACCRUAL` lines from `rid_finance_lines` *exactly* (same account, same `base_amount`) — never a lump sum. `PURCHASE_ACCRUAL_ACCOUNT` can resolve differently per product/category, so only replaying the exact original lines guarantees an exact clearing.
- **DR Input VAT**: the real lump-sum VAT typed in from the supplier's paper invoice, apportioned two levels deep — first across the linked GRNs' lines by each line's share of the *estimated* tax that GRN deferred (`rid_grn_lines.tax_amount`), then within each line across its tax group's member taxes by rate weight (`fn_get_active_tax_rate`) — same weighting `fn_approve_grn` used before VAT deferral (049), now applied to the real figure. Resolved directly from `rim_taxes.gl_input_account_id`, **not** `fn_resolve_account_link` — a same-named `INPUT_VAT_ACCOUNT` link type was seeded in 054 but never actually consumed anywhere; removed as dead/misleading config in 056.
- **CR Supplier Account** (in the PUR voucher): `trans_amount`/`party_amount`/`party_currency` are the real invoice total at the bill's own rate, tagged `inv_bill_no`/`inv_bill_date` = the **supplier's own** invoice number/date (never our internal `invoice_no`) — this is what wires the payable into the existing, already-working "pending bills against this party" mechanism (`020_pending_bills_view.sql` is fully generic — any `rid_finance_lines` row with `inv_bill_no` set) for free, straight into Payment Voucher's Against Bill settlement. Its `base_amount`, however, is **forced** to exactly balance the PUR voucher against Accrual+VAT (see below) — it is deliberately *not* `trans_amount × header.rate_to_base` whenever GRN's rate differs from the bill's rate.
- **Exchange restatement — its own separate `EXC` voucher, never a plug line inside the `PUR` voucher** (migration 059, superseding 054/055's original single-voucher design): every voucher posted through `fn_post_voucher`/`fn_post_finance_voucher` **must balance on its own** — that's fundamental to the shared engine and to double-entry itself — so a GRN-rate-vs-bill-rate FX gap can never live as a plug line squeezed into the PUR voucher (054/055's original approach put that line's `trans_currency` in the company's *base* currency while every other line of the same voucher was in the bill's *invoice* currency, silently violating `rid_finance_lines`'s own documented rule that `trans_currency` is "locked from line 1" — one common transaction currency per voucher, see `019_finance_vouchers.sql`). Matches how real ERPs handle it (Tally posts a separate Journal voucher for realized exchange gain/loss; SAP's underlying accounting logic decomposes the same way even when bundled into one document): clearing the accrual at its *own* historical rate is a wash with zero FX impact (the PUR voucher, always balanced by construction — Supplier's `base_amount` there is forced to match Accrual+VAT's total); the *separate* `EXC` voucher then restates the resulting payable to the bill's *current* rate — two lines, **both natively in the company's base currency** (a pure valuation adjustment has no natural existence in the invoice's own currency), DR/CR `EXCHANGE_GAIN_LOSS_ACCOUNT` (seeded in 032, resolved via `fn_resolve_account_link` anchored on any one product from the linked GRN lines — always configured at COMPANY granularity in practice) vs CR/DR the Supplier account directly — **no `inv_bill_no`** on that Supplier line, since this is a pure GL valuation adjustment invisible to the party-currency pending-bills view (the party is still owed the exact same amount in their own currency regardless of how the base-currency translation moves). Both vouchers tag the same `source_doc_type`/`source_doc_no`, so the Purchase Bill screen's Posted Journal Entries section (which already queries by source doc) shows both with no Flutter change. `rih_purchase_invoices.posted_voucher_no` still stores only the PUR voucher's number.
- **Rate inheritance**: GRN's Against-PO consolidation now defaults its own rate from the PO's `rate_to_base`/`rate_to_local` instead of a fresh live lookup (still editable) — the PO rate is the actual commercial agreement, not a stale estimate to silently replace. Purchase Bill's rate defaults the same way from the most-recently-checked GRN. Both GRN's `party_rate` resolution (052) and its `cost_price_specific` rate (053) were fixed the same session to reuse the header's own confirmed rate — for base/local/GRN-currency accounts — instead of a fresh `fn_get_exchange_rate` lookup that could silently disagree with the rate the user just confirmed on the document. **Migration 057** fixed the one place this class of bug was missed: `v_rate_to_base` itself (feeding `v_unit_cost_base` → `rim_product_location.cost_price`/`ril_cost_price_history`, i.e. actual stock valuation) was still doing an unconditional fresh lookup for GRN-currency→base-currency — the exact same conversion already sitting in `v_header.rate_to_base` and already used for the journal voucher's own amounts. Found while writing pgTAP tests for Purchase Bill: a foreign-currency GRN with no matching `rim_exchange_rates` row failed Approve outright despite having a fully valid confirmed header rate. Fixed to `v_rate_to_base := v_header.rate_to_base` — no lookup needed at all.
- **Not yet handled**: `rid_grn_charge_lines` (freight/handling) charges each clear against their own provisional account per migration 050, but Purchase Bill doesn't clear them — a charge's real supplier (e.g. a transport company) is usually different from the goods supplier, so charge-clearing needs its own bill against that supplier, not this one. Flagged as a known gap, not yet built.
- **Posts as `PUR` (Purchase Voucher), not `JV`** (migration 055): `fn_post_voucher`'s `voucher_type_code` parameter is generic — only the *caller* decides what to pass. A document that books a REAL external payable/receivable against a REAL party bill (Purchase Invoice now; future Sales Invoice, Sales Return, Purchase Return) must post under its own dedicated voucher type so a Purchase Register / Sales Day Book can filter by voucher type — never the generic `'JV'`. GRN is the one deliberate exception: it books a *provisional* accrual before the real vendor bill exists, which is genuinely closer to a journal entry, so it stays on `JV`. The voucher type used for the GL posting (`PUR`) must be a **separate** `rim_voucher_types` code from the one used to number the source document itself (`PINV` for `invoice_no`) — `ril_trans_no_seq` keys its counter purely on `(company, location, voucher_type_code)`, so reusing the same code for both would make approving a bill silently consume/skip numbers from the invoice-numbering sequence.

### Purchase Return — "return" and "reverse" are ONE feature, never two (migration 061, batch/serial in 063)
User-specified: whether goods physically go back to the supplier or a GRN was simply entered wrong, it's the same document — `reason` is a free-text audit label, never a branch in the code. Flow: pick a Supplier → pick one or more of their APPROVED GRNs (billed or not) → lines pre-fill with GRN qty as suggested return qty → user edits/zeroes/removes → Approve.
- **One return can mix billed and unbilled GRNs.** Each line branches independently: an unbilled GRN's line reverses the still-provisional Accrual (posts a `JV`); a billed GRN's line reverses real Stock+Input VAT, with the Supplier DR posted once in aggregate (posts an `SDN` — Supplier Debit Note). A single Approve can post both vouchers together, tagged with the same `source_doc_type='PURCHASE_RETURN'`/`source_doc_no` so the Posted Journal Entries UI finds both for free (same pattern as Purchase Bill's PUR+EXC pair).
- **PO `qty_received` always rolls back**, regardless of `p_reopen_po` — that flag only gates whether the PO's own `status` recomputes back to `PARTIALLY_RECEIVED`.
- **Batch/serial-tracked products can NEVER go negative, full stop** (migration 063) — a batch or serial is a specific identifiable lot/unit, not a fungible quantity, so `allow_negative_stock` flags (item or location) never apply to it. The entry screen makes batch/serial allocation **mandatory** whenever a tracked line's return qty > 0 (stricter than GRN's own free-text batch/serial entry, which allows leaving a line un-split at DRAFT) — leaving it unallocated would silently fall through `fn_approve_purchase_return`'s `v_has_batches`/`v_has_serials` check into the plain aggregate movement, bypassing the strict check entirely. The picker shows only batches/serials the SPECIFIC source GRN line actually received (`rid_transaction_line_batches`/`rid_transaction_line_serials` filtered by that GRN's `source_doc_no`+`line_serial`) with each one's CURRENT ledger balance as a UX hint (`v_batch_stock_balance`/`v_serial_stock_status`) — real enforcement is server-side in `fn_post_stock_movement`, not this hint.
- **`fn_save_purchase_return`'s signature changed** from `(header, lines, charges, user_id)` to `(header, lines, batches, serials, charges, user_id)` in 063, mirroring `fn_save_grn`'s param order exactly — the old 4-param overload was explicitly `DROP FUNCTION`'d, not left as a dead orphan, since this was a straight signature change.

### Material Requisition + Material Issue for Consumption (migrations 066-068) — first Inventory module
Requisition mirrors PO's role relative to GRN (pure intent, no stock/GL effect); Issue mirrors GRN's role fulfilling it (posts stock + GL). One Issue can consolidate multiple APPROVED/PARTIALLY_ISSUED requisitions as long as they share the Issue's own From Location.
- **Department → Consumption Area → Account** (`rim_department_consumption_areas`): a Consumption Area belongs to exactly ONE Department and has exactly ONE expense account — company-wide UNIQUE on `consumption_area_id` alone (partial index, `WHERE is_deleted=false`), never on the (department, area) pair. `department_id`/`consumption_area_id` themselves are the SAME `rim_common_masters` columns already on `rid_grn_lines`/`rid_purchase_order_lines` since migration 031 — nothing new there, just a new table that turns that per-line pair into a resolvable GL account. Superseded the unused `STOCK_CONSUMPTION_ACCOUNT` link type (seeded 032, never wired to anything — removed in 066, same dead-config cleanup as `INPUT_VAT_ACCOUNT`'s removal in 056).
- **No document currency at all** — Material Issue is a pure internal stock/expense movement (no supplier/customer), so its `MIC` voucher posts entirely in the company's BASE currency (`trans_currency` = base, `base_rate` = 1 on every line) — `local_amount` is still derived via a fresh `fn_get_exchange_rate` (base→local) lookup for ledger-printing consistency, matching the always-multiply rule even when trans and base happen to coincide.
- **Valuation**: `fn_approve_material_issue` pre-fetches `rim_product_location.cost_price` (current moving average) itself, under the SAME row lock `fn_post_stock_movement` re-acquires internally — that function `RETURNS VOID` and never hands the cost back to the caller, so there's no other way to know the line's value for the Dr Expense/Cr Stock pair. One Dr/Cr pair PER LINE, no aggregation across lines sharing an account (same simplicity precedent as GRN/Purchase Return's own per-line postings).
- **Batch/serial support built in from day one** (unlike Purchase Return, which got it in a follow-up migration) — same mandatory-allocation + strict, flag-independent negative-stock check from 060/063. Candidates come from whatever is CURRENTLY in stock at the location (`v_batch_stock_balance`/`v_serial_stock_status` filtered to balance>0/IN_STOCK) — there's no "originating GRN line" a Requisition can point back to, unlike Purchase Return's GRN-line-scoped candidates.
- **Future-dated transactions are a hard block, always** (`p_trans_date > CURRENT_DATE` raises `FUTURE_DATE_NOT_ALLOWED`) — no company-configurable allowance, unlike backdating's `fn_check_backdate_allowed`. Deliberately simpler.
- **Two document-numbering codes (`MREQ`/`MISS`) + one separate GL posting code (`MIC`)** — same "numbering code != posting code" rule as Purchase Invoice's `PINV`/`PUR` split (055), since `ril_trans_no_seq` keys its counter on `(company, location, voucher_type_code)` alone.
- **`ric_locations.is_issue_allowed`** (new flag, default `true`) gates the From Location picker — mirrors `is_negative_stock_allowed`'s shape (028).
- **`ril_stock_ledger` has TWO separate CHECK constraints on `trans_type`**, both needing the same update whenever a new stock-movement type is introduced: `chk_stock_ledger_direction` (036, a named table-level constraint validating trans_type against the sign of `qty_change`) and `ril_stock_ledger_trans_type_check` (036's inline column-level CHECK, auto-named by Postgres — a plain enum whitelist regardless of direction). Neither had `MATERIAL_ISSUE` — every `fn_approve_material_issue` call failed one, then the other, each as a generic Postgres constraint violation deep inside `fn_post_stock_movement`, not a friendly `RAISE EXCEPTION` from the calling module. Fixed in 069 (direction) + 070 (enum). **Any brand-new `trans_type` passed to `fn_post_stock_movement` must be added to BOTH constraints** — easy to fix only one and get a second, confusingly identical-looking failure.

### Finance-line traceability — every auto-posted GL line must be findable back to its source
`rid_finance_lines` has `source_line_type`/`source_line_no` (migration 050) alongside the header's existing `source_doc_type/no/date` (037) — the header tells you *which document* posted a voucher, the line tells you *which line of that document* generated *this specific* Dr/Cr row. `fn_post_voucher`/`fn_save_finance_voucher` already pass through whatever extra keys a caller puts on a line object, so this is free for every future auto-posting module — just add `'source_line_type', '<TAG>', 'source_line_no', <the originating line's serial_no>` to each `jsonb_build_object(...)` a `fn_approve_*`/`fn_post_*` function builds. GRN's tags: `STOCK`/`ACCRUAL` (per item line, keyed by that line's own `serial_no`), `CHARGE` (per charge line, keyed by that charge's own `serial_no`). Keep tags short and generic (no per-doc-type prefix) — the header's `source_doc_type` already disambiguates which document a voucher came from.

### Barcode traceability — every transaction line table (migration 075)
`rim_products.barcode` and `rim_product_uom.barcode` (per-pack-size barcode — a carton and a piece of the same product can each carry their own) are product-master data; no transaction line table persisted WHICH barcode built that line until migration 075 added a `barcode TEXT` column to all 8 (GRN, PO, Material Requisition/Issue, Stock Transfer/Request/Receipt, Purchase Return — `rid_purchase_order_lines` already had it from day one). Every `fn_save_*` reads it identically: `nullif(v_line->>'barcode', '')` — one more optional JSONB key, no signature change.
- **Origin documents** (free product entry: GRN, PO, Material Requisition, Stock Transfer Request, Stock Transfer's DIRECT mode, Stock Adjustment) get a fresh per-row barcode-scan `TextFormField` + `_onBarcodeSubmitted` calling `getProductByBarcode` (needed on both the remote datasource AND the repository — `_ds` in every entry screen is the repository, not the raw datasource, so both layers need the method added). MUST be gated by `session.enableBarcode` — see "Company-configurable line fields" above.
- **Consolidation documents** (lines copied from a prior document: Material Issue ← Requisition, Purchase Return ← GRN, Stock Receipt ← Transfer, Stock Transfer's AGAINST_REQUEST ← Request) have no independent product-selection step — their barcode is **carried forward from the source line**'s own saved `barcode` column, never freshly scanned. No `enableBarcode` gating needed there since there's no UI control to gate, just a value threaded through the save payload (and the source line's own `getLines`-equivalent `select` must actually include `barcode`, or there's nothing to carry).
- **Real bug found live**: GRN, PO, and Material Requisition's scan flow already existed, but `_onBarcodeSubmitted` resolved the match then unconditionally called `row.barcodeCtrl.clear()` **before** the save payload was ever built — the scanned value was silently discarded on every save. Fix: store the resolved value into a separate `matchedBarcode` field on the row (sibling to `uomId`) before clearing the visible text field, and read `matchedBarcode` (not the now-empty controller) when building the payload.

### Manufacturing date — every batch-tracked line, alongside expiry_date (migration 080)
Regulatory/traceability requirement (DRC/Zambia labels/invoices/reports), added with the **full footprint** of `expiry_date` itself — not print-only: `rid_transaction_line_batches`, `ril_stock_ledger` (the permanent posted ledger), `rid_opening_stock_lines`, and `fn_post_stock_movement` (the one shared posting engine). `expiry_date` today has zero business-logic consumption (no FEFO, no near-expiry alerts) — pure stored/display value, so no new CHECK constraints were added for manufacturing_date either.
- **Gating uses the EXISTING product-level `tracking_type`** (`isBatchTracked`: `BATCH` or `BATCH_WITH_EXPIRY`) — deliberately broader than Expiry Date's own `BATCH_WITH_EXPIRY`-only gate, since a manufacturing date is meaningful even for a batch with no formal expiry. No new `ric_companies` toggle (unlike `enable_barcode`/`qty_entry_mode`) — user-specified, since this is a product-master attribute, not a company preference.
- **`fn_post_stock_movement`'s new `p_manufacturing_date DATE DEFAULT NULL` is appended as the LAST parameter** (18th, after the existing `p_rate_to_base` from 049/063) — never insert a new parameter mid-list on a function every `fn_approve_*` calls positionally, or every existing call site breaks. Every `fn_save_*` that unpacks `p_batches` JSONB gets one more optional key (`nullif(v_batch->>'manufacturing_date','')::date`), same proven low-risk shape as barcode's own retrofit (075) — no signature change there.
- **`v_batch_stock_balance`'s new `max(manufacturing_date)` is appended at the END of its SELECT list** — `CREATE OR REPLACE VIEW` does not allow reordering/inserting a column in the middle of an existing view's column list, only appending.
- Same origin-vs-consolidation split as barcode: origin (new-lot) screens — GRN, Opening Stock, Stock Adjustment `+`, Stock Count — get a fresh date-picker; consolidation (carry-forward) screens — Purchase Return, Material Issue, Stock Transfer, Stock Receipt, Stock Adjustment `-` — get no new input control, only a widened `select` + payload plumbing.
- **Print is a known, explicitly scoped-out gap**: `print_field_registry.dart`'s `rowFields` maps don't expose `batch_no`/`expiry_date` on ANY document today (only aggregate line fields like qty/rate/amount) — making batch-level fields printable needs a new `'batches'` row-source design per document, a separate follow-up.
- **Real gap caught by the MANDATORY self-check below**: Opening Stock's downloadable Excel-upload **template** (`_downloadTemplate`'s hardcoded header list) wasn't updated even though the upload-parsing logic recognizes the new optional column — the self-check's grep-pairing (an `expiry_date` hit with no `manufacturing_date` counterpart nearby) is what caught it, not manual review.

### Stock Adjustment (migration 076) — increase/decrease stock at a location with a reason
Deliberately NOT combined with Stock Take/physical count — a fully separate future module, no shared `adjustment_type` column or other hook.
- **Cost is NEVER user-entered.** A `+` line's `unit_cost`/`unit_cost_specific` are fetched from `rim_product_location` at Approve time (same row lock `fn_post_stock_movement` re-acquires internally) and persisted onto the line for reporting — blending "current average" into itself is mathematically a no-op on cost, only quantity moves. A `+` line on a product/location with no established cost yet (`cost_price` NULL or 0 — never received via GRN) is a hard block: `COST_NOT_ESTABLISHED`, never a silent zero-value post. A `-` line is never blocked on this — it just records whatever cost is currently there, same as every other outward-movement precedent in this schema.
- **Batch/serial is dual-direction**, a first for this schema: a `+` line gets a GRN-style NEW-lot entry UI (user types a fresh batch_no/expiry/serial); a `-` line gets a Material-Issue-style EXISTING-lot candidate picker (`v_batch_stock_balance`/`v_serial_stock_status`). Both reuse the generic `rid_transaction_line_batches`/`rid_transaction_line_serials` tables unchanged — direction lives on the parent line's `adjust_flag`, never on the batch/serial row itself, so `fn_save_stock_adjustment`'s batch/serial handling is identical regardless of direction; only `fn_approve_stock_adjustment` branches on it.
- **GL**: `+` → Dr Stock Account / Cr Stock Adjustment Account; `-` → Dr Stock Adjustment Account / Cr Stock Account. `STOCK_ADJUSTMENT_ACCOUNT` link type was seeded back in migration 032 but never consumed until this module. `ADJUSTMENT_IN`/`ADJUSTMENT_OUT` were likewise already-valid `ril_stock_ledger.trans_type` values since migration 036, unused until now — no CHECK-constraint migration needed this time (unlike Material Issue's 069/070 gap for `MATERIAL_ISSUE`).
- **`ADJ`/`ADJV` voucher split** — same numbering-code-vs-posting-code separation as `PINV`/`PUR` and `MREQ`+`MISS`/`MIC`, for the same reason (`ril_trans_no_seq` keys its counter on `(company, location, voucher_type_code)` alone).
- **`IN-ADJ` menu entry** (`/inventory/adjustments`) already existed since the very first menu seed (migration 005) as a placeholder — same situation migration 071 documented for `IN-TRF`/Stock Transfer. **Always check `ric_master_menus` for an existing placeholder row before assuming a new module needs a menu-seed migration** — swapping the Flutter placeholder route for the real screen may be the only wiring needed.

### Opening Stock (migration 077) — establishes starting quantity + cost before go-live
One-time (per product/location) document with **no GL posting at all** — the first module in this schema to call `fn_post_stock_movement` without also calling `fn_post_voucher`. The company's overall opening trial balance is handled separately via a future Finance-side account-opening-balances upload; `rim_opening_balances` (013) is unrelated (Chart-of-Accounts opening balance per account per FY, a different shape of data).
- **One line per physical LOT/UNIT, not one line per product** — deliberate divergence from every other module's "line + child batch/serial table" shape (`batch_no`/`expiry_date`/`serial_no` live directly on `rid_opening_stock_lines`). A serial-tracked product with 5 units is 5 lines. Fits what this document actually is (a flat stock-take/legacy-export list) and made Excel-upload trivial.
- **Cost IS user-entered** — the one deliberate inversion of Stock Adjustment's rule, since this module's entire job is establishing the cost basis for the first time. `unit_cost` (base currency) required per line; `unit_cost_specific` derived via `fn_get_exchange_rate` when the product's `cost_currency_id` differs from base.
- **`OPENING_STOCK_ALREADY_ESTABLISHED` guard**: blocks a line at Approve if the product already has ANY stock/cost at that location (`current_stock <> 0 OR cost_price <> 0`) — prevents re-running opening stock on something already received via a real GRN.
- **First real consumers of two previously-dormant flags**: `MenuFeature.excelUploadAllowed` (Excel bulk upload for legacy-data migration at client onboarding, parsed client-side with the `excel` package, matched to products by `product_code`) and `session.enablePartNumber` (scan-to-add header field, alongside barcode).
- **`OPST`** voucher code — numbering only, no posting code needed since there's no posting at all.

### Stock Count (migrations 078/079) — physical stock take, two screens
Screen 1 (Counter): picks Location + category/nature filter, gets a pre-populated worksheet, counts blind (never sees system qty), Submits. Screen 2 (Manager): picks multiple SUBMITTED counts for the same location, sees them clubbed against system stock, Approves — which posts a real Stock Adjustment through the **existing** engine, never a bespoke posting path.
- **Blind count is enforced at the schema level**, not just the UI: `rid_stock_count_lines` has no `system_qty` column at all (unlike Stock Adjustment's own line), and the batch/serial entry on this screen is **pure free-text new-lot entry only** — no existing-lot candidate picker anywhere, since that would leak system data into what must stay blind.
- **`is_counted BOOLEAN`, not just nullable qty, is the authoritative "row touched" flag.** For a batch/serial-tracked product, "confirmed empty" (0 children, explicitly touched) and "never touched" (0 children, untouched) look identical unless flagged explicitly — a missed item must NEVER be silently treated as counted-zero. An explicit "Mark Counted — None Found" action is what lets a tracked product be confirmed-empty.
- **Variance basis = system stock AS OF a manager-chosen `as_of_date`, computed by summing `ril_stock_ledger`** (immutable, append-only, the schema's sole source of truth) — never a live read of `rim_product_location.current_stock`. Stays correct even if counting spans days or the manager reviews long after counting; a transaction posted after `as_of_date` provably has zero effect on the computed variance.
- **Never merge same-product quantities at write time** (confirmed codebase-wide convention across Purchase Bill←GRNs/GRN←POs/Material Issue←Requisitions — none of them merge). Screen 2's `rid_stock_count_review_sources` is a plain membership junction; the clubbed variance is computed on demand by `fn_compute_stock_count_variance`, called by BOTH the preview grid and Approve so what the manager sees is guaranteed to be what posts. Untracked/batch quantities SUM across sources (different counters, non-overlapping zones); serials use `DISTINCT` — the same physical serial found in two overlapping counts is one unit, never double-counted.
- **Unknown serial** (physically found, zero ledger history at this location): flagged `is_unknown_serial`, excluded from auto-adjustment entirely — no established cost/origin to safely invent a `+` line from. Batch gets normal `+`/`-` treatment (a never-before-seen batch is a legitimate `+`, same as Stock Adjustment already allows) — only serial gets the exception treatment.
- **Composes the existing Stock Adjustment engine rather than reimplementing it**: `fn_approve_stock_count_review` computes netted `+`/`-` lines then calls `fn_save_stock_adjustment` + `fn_approve_stock_adjustment` directly — inheriting cost-lookup, GL posting, and the strict batch/serial negative-stock rule for free. `rih_stock_adjustment_headers` gained nullable `source_doc_type`/`source_doc_no`/`source_doc_date` (mirrors `rih_finance_headers`' existing columns) so an auto-posted-from-Review adjustment traces back.
- **Reservation-once-consumed**, exact mirror of GRN's `billed_invoice_no` pattern: a `SUBMITTED` count picked into a manager's DRAFT review (`consolidated_into_review_no`/`date`) is locked from being picked into a second concurrent review, reserved at DRAFT save already.
- **Screen 1 is fully offline-capable** (Drift cache + `SyncEngine`, same as every other module) since neither Save nor Submit touches the ledger/GL — a store count spanning hours/days on unreliable connectivity is exactly the scenario offline mode exists for. **Screen 2 is deliberately online-only** — needs a live view of other counters' SUBMITTED status and a live ledger-based system-qty computation; a stale local replica would actively mislead the manager.
- **First Flutter consumer of `fn_category_subtree`** (024, existed since the Item Category migration but never called from the client before this).
- **`CNT`/`CNTR`** voucher codes — numbering only for both screens; all GL/stock posting happens under the existing `ADJ`/`ADJV` codes via the composed call.

### Sales Quotation (migrations 081/082) — first Sales module screen, no GL/stock ever
Pre-commitment offer document — sales-side mirror of Purchase Order's role. Converts later (Sales Order and/or Sales Invoice — user's choice, not a fixed pipeline). **Numbering is per-location** (unlike PO's company-wide numbering) but `location_id` is deliberately **NOT** part of the header's composite key (a wrong first draft added it, then wrongly pushed it onto the child tables too to fix the resulting FK error — reverted; see [[feedback_dont_filter_where_on_updated_column]]).
- **Prospect support**: `customer_type` (`CUSTOMER`/`PROSPECT`) + nullable `customer_id` + always-populated `party_name`/`party_phone`/`party_email`/`party_address` snapshot columns (auto-filled from an existing customer, or typed directly for a prospect) — printing/reports read `party_*` unconditionally, never branch on `customer_type`. A prospect only gets a real `rim_accounts` row at the point a future document conversion forces it, never at quoting time.
- **Item-wise charge apportionment** (`charge_amount`/`landed_amount` on lines, `allocation_factor` on charges) exists purely so the customer sees an all-inclusive per-item price — same value-based apportionment formula as PO's landed cost, zero costing/inventory purpose here.
- Introduced the `docs/screens/<screen>.md` requirement-doc-first workflow (5 mandated sections: Screen Name/Description/Layout/Functionality/Data Flow) — used for every Sales screen since.
- First Introduction Row: A screen (`fn_seed_client_modules.sql`) module gained a placeholder in the very first menu seed (migration 005) — always check `ric_master_menus`/`fn_seed_client_modules.sql` for an existing placeholder before assuming a new module needs a menu-seed migration.

### Sales Order (migrations 086/087) — Direct + Against-Quotation modes, price/discount governance, Payment Terms master
**086 = Payment Terms master + currency-aware pricing, 087 = Sales Order itself — 086 MUST run first.** Originally authored the other way round (Sales Order as 086, Payment Terms as 087); renumbered/swapped 2026-07-16 after user review caught that Sales Order's own `CREATE TABLE rih_sales_orders` has `payment_term_id UUID REFERENCES rim_payment_terms(id)` and `fn_save_sales_order` calls the new 8-parameter `fn_get_active_price` — both only exist once the Payment Terms migration has run. Running migrations in numeric order (as CI's `for f in $(ls .../*.sql | sort)` loop and the Supabase SQL Editor workflow both do) hit `relation "rim_payment_terms" does not exist` on the old ordering. Payment Terms has zero dependency on anything Sales Order creates, so swapping was safe. **When a "pre-launch revision" migration introduces a table/function an earlier-numbered sibling migration references, it isn't just docs-adjacent — it's a hard prerequisite and must be renumbered to run first, not left as a later-numbered follow-up.**

Two entry modes on one screen: **DIRECT** (a fresh order, priced live) and **AGAINST_QUOTATION** (consolidates one Sales Quotation's lines, every priced field frozen server-side from the source line — client-supplied `rate`/`discount_percent` for this mode is always ignored, same "never trust the client payload for a frozen field" rule as GRN-against-PO).
- **`ric_user_sales_controls`** (client_id, company_id, user_id → `can_override_price`, `can_give_discount`, `max_discount_percent`, `can_view_cost_price`) — a per-user price/discount/cost-visibility governance table, modeled after Odoo's `sales_margin.group_sale_margin` but per-user with explicit numeric caps rather than a group flag. **A missing row means every permission defaults false/null — never permissive.** Checked identically client-side (UI gating) and server-side (`fn_save_sales_order`'s authoritative re-check) — the client check is just UX, the server check is what actually protects the data.
- **Prospect → Customer conversion happens at Sales Order creation time** (not at quotation time, consistent with Sales Quotation's own design): `fn_convert_prospect_to_customer` creates a real `rim_accounts` row (via `fn_next_account_code`), writes the new `customer_id`/`customer_type='CUSTOMER'` back onto the source quotation, and logs to `rih_prospect_conversions` for audit. `fn_next_account_code` requires the account_code's last 3 characters to be numeric (`RIGHT(account_code,3)::INTEGER`) — a non-numeric suffix on a sibling account breaks the *next* conversion, not this one; a real pgTAP fixture bug caught live.
- **Available-stock hint is deliberately NEVER gated** (`row.availableStock`, fetched alongside cost via the same `getProductLocationCost` call) — unlike cost price (`can_view_cost_price`-gated), a quantity-on-hand number is operational information every salesperson needs to quote realistically, not sensitive margin data. When adding a new per-line informational field, ask whether it's "sensitive" (gate it) or "operational" (never gate it) rather than defaulting to gating everything cost-adjacent.
- **Migration 086 — pre-launch revision, done before 087 (Sales Order) ever ran against real Supabase** (so table/function edits to 087 itself went directly into 087 rather than a follow-up migration, per [[feedback_migration_already_run]]'s own carve-out): three fixes bundled because the review found them all before first deployment —
  1. **`fn_get_active_price` became currency-aware** — a real bug: it returned a raw `selling_price` with no indication of what currency it was IN, and `fn_save_sales_order` took that number directly as the line rate. A Sales Order raised in a currency different from whatever the Price Master batch was entered in would have silently charged the wrong amount. Fixed via `DROP FUNCTION` + `CREATE` (RETURNS TABLE shape changed) adding `p_target_currency TEXT`; returns both the converted `selling_price` (what every caller uses) and `native_selling_price`/`price_currency_code`/`conversion_rate` for audit/display. Same-currency shortcut (`conversion_rate = 1`) avoids an unnecessary `fn_get_exchange_rate` lookup when the batch already matches the caller's currency.
  2. **`rim_payment_terms`/`rim_payment_term_lines`** — Payment Terms became a proper Odoo-shaped master (`account.payment.term`/`account.payment.term.line`: header + installment lines with `value_type` PERCENT/FIXED, `value_amount`, `due_days`, `is_end_of_month`), replacing a bare `payment_terms TEXT` field that had been copy-pasted identically across PO/Sales Quotation/Sales Order. `fn_save_payment_term` validates PERCENT-only batches sum to 100% — **deliberately skips that check when a batch mixes FIXED+PERCENT lines** (a documented v1 simplification: validating a mixed batch correctly needs the document's own total, not available at this master-data layer). No due-date computation logic lives here at all — this module is referenced-only until a future module (Sales Invoice) actually needs to post a receivable against it.
  3. **Incoterm reuses the existing `rim_common_masters`/`rim_common_master_types` generic mechanism** (same one already used for Brand/Unit/Color/reason-type lookups) rather than a new bespoke table — seeded with the 11 Incoterms 2020 codes for every *existing* company at migration time; a company created after the migration runs does NOT get auto-seeded (same as any other common-master type) — an admin adds/deactivates via the existing Common Masters screen.
  - `rih_sales_quotations` (081, already shipped) retrofitted **additively** with nullable `payment_term_id`/`incoterm_id` — the old `payment_terms`/`delivery_terms` TEXT columns are kept, never dropped.
  - Sales Order itself gained `ship_to`/`bill_to` (mirrors PO's own fields), `expected_delivery_date`, and a **required** `cancellation_reason` (`fn_cancel_sales_order` now takes a mandatory `p_reason`, validated as its first statement — same reason-required precedent as Stock Adjustment/Purchase Return).
- **Real deadlock-ordering bug caught by self-review**: `fn_save_sales_order`'s AGAINST_QUOTATION line loop locked `rid_sales_quotation_lines` rows in raw JSONB array order rather than a sorted order — violating this project's own documented rule (see "Concurrency" above) that multi-row locking must iterate a pre-sorted key list. Fixed by adding `ORDER BY (value->>'source_quotation_line_serial')::integer NULLS LAST, (value->>'serial_no')::integer` to the loop's source query.
- **Run against real Supabase 2026-07-16**, in the corrected 086-before-087 order, after the numbering fix above — committed and pushed (`801848e`).

### Sales Invoice ("Quick Invoice") — migrations 088/089, first Sales-module screen with real GL/stock impact
**Full requirement doc, kept in sync, is the canonical reference for this module**: `docs/screens/sales_invoice.md` — includes a dedicated §6 chronological bug list and a §7 cross-cutting checklist (barcode/loose-qty/batch-serial/negative-stock/FEFO/charges) written specifically because this module's details have been rediscovered across multiple sessions. Read that file before extending this screen, not just this summary.
POS-style fast entry (Cash/Credit, Direct/Against-Quotation/Against-Order) — deliberately not a heavyweight multi-step document like every prior Sales screen. "Save" *is* the approve step: online, the entry screen chains `fn_save_sales_invoice` then `fn_approve_sales_invoice` in one click; the two-function shape is identical to every other module, so no novel merged mega-function was needed.
- **Whole-document consumption of a Quotation/Order, never partial** — one invoice per source document. **No reservation column** on `rih_sales_quotations`/`rih_sales_orders` for this: `fn_save_sales_invoice` locks the source row `FOR UPDATE` (already needed to validate it) and checks a live `NOT EXISTS` against `rih_sales_invoices` inside that same lock — identical concurrency guarantee to GRN's `billed_invoice_no` stored-flag pattern, zero schema addition, and cancelling an invoice automatically re-opens its source with no separate "un-reserve" step. Caught live during design review: the user correctly pushed back on an earlier draft that WOULD have added `invoiced_no`/`invoiced_date` columns.
- **AGAINST_QUOTATION/AGAINST_ORDER modes ignore the client's own line payload entirely** — every line is re-derived server-side from the locked source document, copied verbatim. Stricter than Sales Order's own quotation-consuming mode (which at least lets the client choose a partial qty) — here there's nothing left for the client to legitimately choose.
- **Two GL vouchers: `SI` (Sales, always) + `COS` (Cost of Sales, JV nature, only when stock actually dispatches)** — mirrors Purchase Bill's `PUR`+`EXC` split for the identical reason: a voucher can only have one `trans_currency`, but Customer/Sales/Tax are in the invoice's own currency while Stock/COGS are always base currency.
- **Cash sales post through the exact same Customer-DR/Sales-CR mechanism as Credit sales** — a cash sale is just a credit sale to the cashier's own assigned `cash_customer_id` (from `ric_user_quick_invoice_setup`, migration 088), same-day settled. Settlement calls `fn_save_finance_voucher`+`fn_post_finance_voucher` **directly**, never `fn_post_voucher` (hardcodes `is_on_account=true`, never runs Against-Bill settlement). The settling line's `account_id` must exactly match the SI voucher's own Customer DR line, since `fn_post_finance_voucher`'s settlement lookup joins on `account_id` too, not just `trans_no`/`trans_date`.
- **`discount_given_by` is populated on every discounted line, not just overridden ones** — the cashier's own id when in-cap, a verified supervisor's id when an override was used (user-specified during design review, a refinement over the original "override-only" draft). A new `fn_verify_discount_override` (never a reuse of `fn_login`) checks a supervisor's password with the same `crypt()` call but skips `failed_attempts`/`locked_until`/JWT minting — the cashier's own session is untouched. Header-level `discount_percent` is a pure Flutter-side fan-out convenience (applies to every line as if typed individually) — never a second server-side validation path.
- **Cancel only from DRAFT** — once APPROVED (GL/stock posted), no reversal path exists in this build; that's a future Sales Return module's job (Immutability principle, applied literally).
- **`fn_get_invoiceable_quotations`/`fn_get_invoiceable_orders` were considered and dropped** — Sales Order's own quotation picker already does its remaining-qty filtering client-side with no dedicated RPC, and `rih_sales_invoices.quotation_no`/`order_no` are soft (non-FK) links PostgREST can't embed-filter on anyway. Same approach here: a plain status-filtered fetch plus a plain "already-invoiced key" fetch, client-side subtraction — the picker is only ever a UX pre-check, the row-locked `NOT EXISTS` above is what's authoritative.
- **Real bugs caught by self-review before this ever ran anywhere**: (1) invalid PL/pgSQL — `FOR var1, var2 IN SELECT ...` destructuring straight into two scalars isn't legal syntax, only `FOR rec IN SELECT ...` into a `RECORD` is; (2) guessed the tax-group join table name wrong (`rim_tax_group_lines` vs the real `rim_tax_group_members`); (3) an uninitialized-`RECORD` crash — when stock dispatch is deferred, a `RECORD` variable for the (skipped) COS voucher result was never assigned, but the final `UPDATE` unconditionally read a field off it ("record not assigned yet" at runtime) — fixed with plain nullable scalars instead; (4) the Receipt Voucher's cash-drawer lookup used `p_approved_by` (whoever posts it — possibly a manager during offline Manager Review) instead of the invoice's own `created_by` (the cashier who actually collected the cash); (5) the Receipt Voucher's currency math reused the invoice's own `rate_to_base`/`rate_to_local` (anchored on invoice currency) for legs that are actually in LOCAL or BASE currency — needed fresh local↔base and local/base→customer-currency rate resolution instead; (6) batch/serial mandatory-allocation was only checked inside the DIRECT-mode line loop, silently skipped for AGAINST_QUOTATION/ORDER lines — fixed with a single unified post-insert check across all three modes, caught while writing the pgTAP test for AGAINST_QUOTATION.
- **Real bugs caught only once the pgTAP suite actually ran against Supabase** (self-review missed all of these — the suite had never executed end-to-end before this session, so each surfaced one at a time as execution reached further): (7) `rim_accounts.account_nature` fixture rows used `'Income'/'Expense'/'Asset'/'Liability'` — not real values; the column is a party/screen-routing enum (`General/Customer/Supplier/Cash/Bank/Employee/Tax`), every GL account should be `'General'` (same convention already used in e.g. `054_purchase_invoice_test.sql`); (8) the fixture never created a `rim_financial_years` row, so `fn_check_period_open` (the mandatory first check in every `fn_approve_*`) raised `FY_CLOSED`; (9) the fixture had `can_override_price=false` and no Price Master rows at all, so every DIRECT-mode save hit `PRICE_NOT_CONFIGURED` — fixed by flipping to `can_override_price=true` + a `price_override_reason` on each line (MANUAL_OVERRIDE path), the same shortcut Sales Order's own test file already uses rather than building a full Price Master fixture; (10) **the COS voucher's two lines never set `party_amount`/`party_currency`/`party_rate` at all** — `rid_finance_lines.party_currency` is NOT NULL regardless of whether there's a real external party, and every other purely-internal voucher (Material Issue's `MIC` lines, `068_material_issue.sql`) already sets these self-referentially (`party_currency`=`trans_currency`, `party_rate`=1); the COS lines were the one place this was missed. (11) `fn_save_sales_invoice`'s CASH/CREDIT customer resolution (`IF v_sale_type = 'CASH' ... ELSE ... END IF`) runs *before* the AGAINST_QUOTATION/AGAINST_ORDER block that re-derives `v_customer_id` from the locked source document further down — a CREDIT sale in either AGAINST_* mode legitimately omits `customer_id` from the payload (it comes from the quotation/order), but the upfront check raised `'Select a customer.'` before ever reaching that re-derivation. Fixed by scoping the upfront check to `v_invoice_mode = 'DIRECT'` only. (7)-(9) were test-fixture-only; (10)-(11) were real bugs in `fn_approve_sales_invoice`/`fn_save_sales_invoice` themselves, fixed in place.
- **Offline design, user-specified after an initial two-option proposal**: online supports all 3 modes; offline supports Direct (Cash or Credit) only, queued via the standard `SyncEngine`/`generateLocalId()` retrofit — but unlike every other module, the queued call is `fn_save_sales_invoice` ONLY, never auto-chained with approve. The invoice lands in real `DRAFT` status once synced (a real `invoice_no` gets assigned then, since `fn_next_trans_no` needs to run online) and stays there until a human reviews it on the new **Manager Review** screen — which lists `status='DRAFT'` invoices for a location, shows each line's live stock position as a read-only preview (`rim_product_location.current_stock`, no new stock-check logic — `fn_post_stock_movement`'s existing negative-stock rules are the real, authoritative check), and calls the exact same `fn_approve_sales_invoice` per invoice. This same screen is also the safety net for a rare *online* race-condition failure (stock vanishes between save and approve). A failed post is shown inline for that attempt only, never persisted as a status — the manager just retries after fixing something.
- **Manager Review needed no new migration at all** — it reads `rih_sales_invoices`/`rid_sales_invoice_lines`/`rim_product_location` directly via PostgREST and reuses `fn_approve_sales_invoice`/`fn_cancel_sales_invoice` from 089 unchanged.
- **Column naming**: `source_quotation_no/date`/`source_order_no/date` were renamed to plain `quotation_no/date`/`order_no/date` on `rih_sales_invoices` at the user's request mid-build (no collision within that table — its own identity is `invoice_no`/`invoice_date`). The blanket rename briefly broke one query that reads `rih_sales_orders`' own **unrelated** `source_quotation_no`/`source_quotation_date` columns (that table's own link to *its* source quotation, from 087, never renamed) — caught immediately by re-reading the diff, a small but real lesson that a project-wide find/replace on a common column-name pattern needs per-occurrence table-context verification, not just a syntactic match.
- **Resume-a-DRAFT gap caught by the mandatory self-check**: reopening a DRAFT invoice with a batch/serial-tracked line never reloaded its existing allocation or even the live candidate list — fixed by fetching `rid_transaction_line_batches`/`rid_transaction_line_serials` for the invoice and re-populating matched candidates on load, same category of bug the self-check rule was written to catch (076/077's Stock Count session), and proof the rule still needs to be run mechanically, not recalled from memory.
- **Charges — a real gap caught by user review before 089 was ever run, fixed in place (still pre-launch)**: the very first draft carried Sales Order/Quotation's own `rid_sales_order_charges`/`rid_sales_quotation_charges` (freight/packing etc., migrations 081/087) nowhere onto the Invoice — converting an AGAINST_QUOTATION/AGAINST_ORDER document with a real charge on it would have silently billed the customer for less than the source document said, and posted no GL for it at all. Fixed with `rid_sales_invoice_charges` + `rih_sales_invoices.charges_amount` + `rid_sales_invoice_lines.charge_amount`/`landed_amount`, same shape as the other two Sales documents. User-specified scope: **both** an editable Charges card on DIRECT (ad-hoc, e.g. a walk-in delivery fee) **and** true carry-forward on AGAINST_QUOTATION/AGAINST_ORDER.
  - **AGAINST_QUOTATION/AGAINST_ORDER charges are server-copied VERBATIM, client's own `p_charges` ignored** — deliberately *stricter* than Sales Order's own charges handling (which stays freely client-editable in every mode, since Order never posts GL and allows partial-qty conversion). Sales Invoice already established "nothing left for the client to legitimately choose" for line items in these two modes; charges follow the identical rule, for the identical reason — this is the first Sales-module document where a charge's `gl_account_id` actually posts anywhere.
  - **DIRECT mode's charges are freely client-supplied every save** — same "always editable" convention Sales Order already uses, reusing the identical apportionment formula (`allocation_factor = charge.amount / subtotalBeforeCharges`, fanned back onto each line as `charge_amount`/`landed_amount = final_amount + charge_amount`) and the identical Charges-card widget shape, ported over almost verbatim from `sales_order_entry_screen.dart`.
  - **GL posting (new — Quotation/Order never needed this)**: one CR (ADD) or DR (DEDUCT) leg straight to the charge's own `gl_account_id` (never `fn_resolve_account_link` — a charge's account is captured directly on its own row at entry, same as GRN/PO charges), plus one CR/DR tax leg to `rim_taxes.gl_output_account_id` when taxable. The charge's own `tax_amount` is trusted as stored rather than recomputed server-side — unlike a product line's tax *group* (multiple member taxes needing rate-weighted apportionment, which Sales Invoice does recompute), a charge references exactly one `tax_id`, so there's no apportionment ambiguity to protect against.
  - **Flutter's `_loadTaxRates` had to fold in charge tax IDs too** — it originally only resolved rates for taxes that are members of some product's tax *group*; a charge's own standalone `tax_id` could easily not be a member of any group, which would have silently shown a 0% charge-tax rate on screen despite a correctly-configured charge. Fixed by unioning `_additionalCharges`' own taxable `tax_id`s into the same rate-fetch call.
  - **Offline scope**: only the header's own `charges_amount` rollup is cached locally (keeps a reopened offline DRAFT's totals breakdown accurate) — the individual charge line items are not, same narrow, already-documented limitation as batch/serial allocations on an offline-created DRAFT.
- **Batch/serial auto-allocation (FEFO) — Flutter-only, no schema change** (user-raised discussion point, resolved same session): every other batch/serial-tracked module in this schema makes allocation deliberately manual (mandatory, but the user picks) — correct for a back-office document, wrong for a POS checkout flow where making the cashier hand-pick a batch on every scan defeats the point of "Quick." When `stock_dispatch_mode='IMMEDIATE'` and a product/qty resolves on a tracked line, the entry screen (`_autoAllocateBatchSerial`) auto-fills batch quantities / selects serials straight from the candidate lists' own existing fetch order — batches from `getBatchStockBalance` (`expiry_date.asc.nullslast`, the same FEFO convention already used as a UX hint everywhere else in the app), serials from `getSerialStockStatus` (`serial_no.asc`) — capped at whatever's available per candidate, up to the line's own needed quantity. Runs on product selection/barcode scan and again on every qty edit (always recomputed from a clean slate — a prior manual override on that line does NOT survive a qty change, an accepted trade-off for speed); a "Reset to FEFO" button lets the cashier manually re-trigger it after editing. Fields stay fully editable throughout — this is a starting point, never a lock — and an insufficient-balance shortfall is simply left unfilled so the existing `_batchSerialError`/server-side `BATCH_INSUFFICIENT_STOCK` check still catches it. **Deliberately not a company-configurable toggle** — consistent with this project's existing rule that `tracking_type` handling is a per-product attribute, never a `ric_companies` flag; this is a per-screen (Quick Invoice only) UX behavior, not a company policy choice, so no schema/migration change was needed for this feature at all. Resuming a DRAFT (`_restoreBatchSerialAllocations`) is unaffected — it restores whatever was actually saved, never re-runs FEFO over it.

**Cash sale currency + exact collection, 2026-12-28 (migration 251)**: a cash sale's invoice currency is no longer hard-coded to the local currency — `ric_companies.cash_sale_currency` (`BASE`|`LOCAL`; new companies BASE, pre-existing companies backfilled LOCAL) decides it, read via `cashSaleCurrencyProvider` (`master_cache_providers.dart`) and set on the Company screen's Quick Invoice section. DRC = LOCAL (books USD, invoices CDF); Zambia = BASE (books and invoices ZMW). Credit/back-office invoices are unaffected. Cash collected must equal the invoice total — local + base + bank tenders converted into invoice currency — within ±0.25 (or one 0.01 of a foreign tender's currency, whichever is larger); both over- and under-collection are blocked client-side, blank still defers. **POS follows the same setting (migration 252, 2026-12-29)**: one sale currency (`posSaleCurrency()`, `lib/features/pos/data/pos_sale_currency.dart`) drives invoice currency, price lookup, totals and tenders; a BASE sale records its cash as `collected_amount_base` (base cash account, still deferred to shift close — `fn_approve_sales_invoice`), `fn_close_pos_shift` counts it in the base currency's expected cash, and POS Return refunds from the same leg. Tender lines' `amount_local` is the true local value. Plan: `sakal/docs/screens/plan_pos_cash_sale_currency.md`.

**UI/UX pass, 2026-07-18 (user hands-on testing found a real crash + a batch of UX gaps, all fixed same session)**:
- **Real crash, fixed**: `_loadFromQuotation`/`_loadFromOrder` declared their `ds`/`session` parameters as `dynamic` instead of `SalesInvoiceRepository`/`UserSession` — every other line-loading method in this file (`_loadExisting`) used a properly-typed local instead. Once a method parameter is `dynamic`, `lines.map(_lineRowFromMap).toList()` becomes fully dynamic dispatch and loses static generic-type inference, producing a runtime `List<dynamic>` instead of `List<_InvoiceLineRow>` — which then fails the implicit downcast into `_lines`, exactly matching the crash the user hit: `type 'List<dynamic>' is not a subtype of type 'List<_InvoiceLineRow>'`. **General lesson**: never type a helper method's `ds`/`session` params as `dynamic` when the method's body performs a `.map(...).toList()` whose result gets assigned into a statically-typed field — the dynamic receiver silently drops the compiler's ability to infer the right generic type.
- **New Invoice flow redesigned**: the old upfront `SimpleDialog` mode picker (list screen's `_openNew`) is gone — "New Invoice" now opens straight into this screen in DIRECT mode. A `Direct`/`Against Quotation`/`Against Order` `SegmentedButton` sits inline next to Cash/Credit (`_onModeSegmentChanged`), switchable at any point while the invoice is still `_isNew`; switching away from a mode with real content entered prompts a confirm-and-discard dialog (`_confirmDiscardIfDirty`, gated on `_hasUnsavedWork`). Picking Against Quotation/Order reopens the same picker dialogs (`_pickQuotation`/`_pickOrder`, moved from the list screen onto this screen) and shows the picked doc number as a `Chip` with a "Change" link (`_reselectSource`) to re-pick without round-tripping through Direct. Offline still restricts to Direct only — the SegmentedButton's `segments` list conditionally omits the other two when `isOffline`, but **always keeps whichever one is the CURRENT `_invoiceMode`** even if offline (guards against `SegmentedButton`'s own assert that every `selected` value must have a matching segment — a real crash risk if connectivity drops mid-entry after already switching to Against Quotation while online).
- **Direct mode auto-seeds one blank line** on open (already existed via `_init()`'s own `_addLine()` call) and now **re-seeds after the last line is deleted** (`_removeLine`) — an invoice always needs ≥1 line anyway (`fn_save_sales_invoice` itself rejects an empty DIRECT save), so there's no longer a genuine "zero lines" UI state to special-case.
- **Line layout**: the separate "Lines" card + "Add Line" button is gone — every line row now has its own trailing `(+)`/`(x)` icon pair (`_addLine`/`_removeLine`), `(+)` always appends. Keyboard-only chaining: Disc%'s `onFieldSubmitted` requests focus onto that row's own `(+)` button (`row.addButtonFocusNode`); the `(+)` handler (`_addLine`) requests focus onto the newly-added row's Product field (`row.productFocusNode`) via a post-frame callback once it's actually built.
- **Tax-column width**: the numeric field row was a `Wrap` of fixed-width `SizedBox`es — a tax GROUP name (e.g. "DRC Standard (TVA 16%)") wrapped across 3 lines inside a ~90px box while real space sat unused to its right, a `Wrap` never grows a child to fill leftover row space no matter how much exists. Fixed on desktop with a `Row` + `Expanded(child: taxField)`; mobile keeps the original `Wrap` (narrower screens genuinely want vertical stacking).
- **Discount-approver "by {name}" label removed** from the line display entirely (per direct user instruction) — the underlying `discountGivenBy`/`discountGivenByName` tracking is untouched, still sent to `fn_save_sales_invoice` for governance; only the on-screen Text was removed.
- **Currency/rate locking**: Cash sales now force the invoice currency to the location's own local currency regardless of the cash customer account's own ledger currency (`_resolveCurrencyForCustomer`'s new `forceLocalCurrency` param) — a cash drawer only ever holds local-currency notes. Rate-to-Base/Local fields are now locked (not just gated on `_canOverridePrice`) whenever `_isAgainstSource` or `_saleType == 'CASH'`, since neither case leaves a real exchange-rate decision for a human to make. Header Discount % moved onto the same `Wrap` row as Currency/Rate (was previously its own separate row).
- **Product/Customer pickers migrated to `SakalAutocomplete`** (see the new shared-pattern entry above) — Up/Down arrow + Enter now work on both fields, the #1 specific complaint in the bug report.

### Journal Voucher (Finance) — migration 105, first manual free-form Dr/Cr entry screen
Reuses `fn_save_finance_voucher`/`fn_post_finance_voucher` completely unchanged (both already fully generic — no special-casing of a cash/bank first line) — zero new posting logic needed, unlike Expense Voucher below. New shared widgets: `SakalReciprocalRateField` (`lib/core/widgets/sakal_reciprocal_rate_field.dart`) — the always-multiply rate is shown and used directly (no hidden inversion, unlike Payment/Receipt Voucher's own rate field, which displays the *inverted* "1 base = X trans" value and silently re-inverts before use — a known divergence, not yet reconciled); a small `@` icon (shown only when the rate is `< 1`) opens a popup to type the easier reciprocal number, converting back automatically. `FinanceAccountPicker` (`lib/features/finance/presentation/widgets/finance_account_picker.dart`) — a Finance-only 3-column (Code/Name/Parent Group) searchable account picker, since two Finance accounts can legitimately share a name under different parent groups; built on `SakalAutocomplete`'s existing `optionBuilder` hook, no core widget change. JV's own picker excludes Cash/Bank (`account_nature NOT IN ('Cash','Bank')`) — that's exclusively Payment/Receipt Voucher's job.
- **Bill-linkage is opt-in and automatic, never a field the user fills in**: a line that debits a Customer or credits a Supplier auto-tags `inv_bill_no`/`inv_bill_date` (from Reference No/Date if both set, else the voucher's own no/date) so it rides the existing `v_pending_bills` mechanism. At most one auto-tagged line per customer/supplier per voucher (validated at Save). The reverse directions (credit a Customer / debit a Supplier) get an **optional** "Settle against an existing bill" checkbox — never forced.
- **`fn_check_backdate_allowed` gained a `p_reference_date` parameter** (5th arg, defaults `CURRENT_DATE`, fully backward-compatible with every existing 4-arg call site) — fixes a real bug: the backdate check compared `trans_date` against LIVE `CURRENT_DATE` at Approve time rather than the document's own creation date, so a same-day-created draft approved a day later could falsely trip as backdated. `fn_post_finance_voucher` now passes `v_header.created_at::date` — fixes this for every voucher type sharing this engine (CRV/BRV/CPV/BPV/JV/CTR/EXV) at once. Not yet retrofitted to every OTHER module's own `fn_approve_*` (~15 functions still compare against live `CURRENT_DATE`) — a known, deferred gap.
- **`fn_reverse_voucher`** (originally `fn_reverse_journal_voucher`, renamed once Contra Voucher confirmed it was already 100% generic over `voucher_type_code`) — one-click reversal of a posted voucher: flips every line's Dr/Cr, drops `inv_bill_no`/`inv_bill_date` (a reversal is a pure GL correction, never a new bill), re-posts under the ORIGINAL voucher's own `voucher_type_code`. First real consumer of the dormant `rih_finance_headers.reversal_of_trans_no` column. Now shared by JV, Contra Voucher, and Expense Voucher — three consumers, zero duplication.

### Contra Voucher (Finance) — migration 106, Cash↔Cash / Bank↔Bank / deposit / withdrawal
Modeled on Tally's Contra Voucher (F4). A two-block From/To transfer, NOT a JV-style line grid — direction is always implicit (FROM=CR, TO=DR), never a field the user picks. From-amount and To-amount are two INDEPENDENTLY editable fields (idea taken from Odoo's own Internal Transfer — lets the user type the actual amount credited rather than trusting a locked one-way rate multiply); when they don't reconcile at the current rate, the gap is a real accounting event (a bank fee, or a real rate difference) — idea taken from Zoho Books' Transfer Charge — auto-computed live and offered as an optional third line (defaulting to `EXCHANGE_GAIN_LOSS_ACCOUNT`, freely re-pickable). `trans_currency` = the FROM account's own currency (one voucher, one currency, same rule as everywhere else). Reuses `fn_save_finance_voucher`/`fn_post_finance_voucher`/`fn_reverse_voucher` completely unchanged.
- **A `voucher_nature` CHECK constraint is not static — it drifts across migrations.** `rim_voucher_types.voucher_nature`'s CHECK had already been widened twice since its original 017 definition (031 added `PURCHASE`, 081 added `SALES`) by the time this migration touched it. A real bug caught live: an early draft re-derived the constraint from the ORIGINAL 017 list instead of grepping every migration for the CURRENT one — would have silently narrowed it back and broken every already-shipped PURCHASE/SALES-natured system voucher type. **Before extending ANY CHECK constraint, grep every migration that touches it for the current definition — never trust the table's own original CREATE statement.**

### Expense Voucher (Finance) — migration 107, service-bill accrual with Odoo-style automatic tax
Creates a Supplier bill for a service (electricity, water, internet, ...) in the period it belongs to even when entered/paid later — accrual accounting. Each line is Account + Amount (always an implicit debit — no manual Dr/Cr; the user explicitly dropped that requirement after seeing Odoo's model explained) + an optional Tax Group. A normal (VAT-type) tax ADDS to the payable (posts to `gl_input_account_id`); a WITHHOLDING-type tax SUBTRACTS from it (posts to `gl_expense_account_id`) — first real consumer of `rim_tax_types.is_withholding` anywhere in this schema (seeded since migration 025, dormant until now). Supplier is always `serial_no=1` (mirroring Payment/Receipt Voucher's "line 1 is the fixed/anchor line" convention) even though it's visually entered/computed last — achieved by prepending it to the line array before `fn_post_voucher` assigns serial numbers in array order. Bill-linkage is MANDATORY (not opt-in like JV's) — `inv_bill_no`/`inv_bill_date` always = the header's own Bill No/Bill Date.
- **Structurally closer to Purchase Bill than JV/Contra**: needs its own real source-document tables (`rih_expense_voucher_headers`/`rid_expense_voucher_lines`) and a bespoke `fn_approve_expense_voucher` that composes `fn_post_voucher`, because tax computation must be authoritative server-side (same principle as GRN/Sales Invoice never trusting a client-sent tax amount) — the generic `fn_save_finance_voucher`/`fn_post_finance_voucher` pair alone (JV/Contra's whole trick) isn't enough once server-side tax expansion is involved.
- **Two voucher_type_codes, not one — `EXV` (document numbering, `fn_save_expense_voucher`'s own `fn_next_trans_no` call) vs `EXP` (GL posting, `fn_approve_expense_voucher`'s `fn_post_voucher` call).** A real bug caught before ever running: an early draft used `EXV` for both, which would have made Approve silently consume/skip numbers from the document's own sequence, since `ril_trans_no_seq` keys its counter on `(company, location, voucher_type_code)` alone. Same split rationale as Purchase Bill's PINV/PUR and Material Issue's MREQ+MISS/MIC — now the third occurrence. **Any new module with its own document-numbering identity that ALSO auto-posts a GL voucher needs two separate voucher_type_codes, never one reused for both.**
- **A child table with a date-based FK needs the OLD date captured before an edit changes the header's date.** `rid_expense_voucher_lines` has a real FK on `(client_id, company_id, trans_no, trans_date)`. A first draft of `fn_save_expense_voucher` updated the header's `trans_date` to the new value, THEN deleted old lines filtering on that SAME new value — matching nothing, and the header UPDATE itself would have failed outright with a foreign-key violation the moment a user edited the date on an existing draft with lines already saved. Fixed by capturing the old date first (`v_old_trans_date`) and deleting under it BEFORE the header changes — the exact same fix GRN's own `fn_save_grn` already uses (`v_old_grn_date`), confirmed by reading GRN's code directly, not by assuming. **Any module with its own header+lines pair keyed by a mutable date needs this same old-value-first ordering.**
- **`rim_accounts.default_tax_group_id`** (new column) — Chart of Accounts can configure a default Tax Group per account; auto-suggested (never forced) when that account is picked on an Expense Voucher line. New shared `taxGroupsProvider` (`master_cache_providers.dart`) — the same query shape every module already used ad hoc (Purchase Order's own `getTaxGroupMemberTaxIds`/`getTaxRatesByIds`), now centralized since two new call sites needed it at once.
- **Client-side tax preview is explicitly a preview, never authoritative** — the entry screen shows a live "Net Payable" using the same rate-lookup pattern Purchase Order's own screen already established, labeled "(preview — confirmed at Approve)" in the UI. The backend is always the real computation.

### Server-side approve/reverse permission check (migrations 108/109) — `fn_check_approve_permission`
A real security gap found in a 2026-07-27 QA-checklist pass: the Flutter UI gated Approve via `ScreenPermissionMixin`'s `canApprove` (from the cached menu-permissions list), but no backend function ever re-checked it — `fn_post_finance_voucher` (Journal/Contra/Payment-Receipt Voucher's shared approve path), `fn_approve_expense_voucher`, and `fn_reverse_voucher` only ever checked document status + period/backdate.
- **New shared helper `fn_check_approve_permission(p_client_id, p_company_id, p_feature_code)`** — call it as the very FIRST check inside any `fn_approve_*`/`fn_post_*`/`fn_reverse_*` that posts/reverses a real GL entry, before period/backdate checks. Looks up `ric_user_menus.approve_allowed` for `(client_id, company_id, user_id, feature_code)`; a missing row or `false` raises `APPROVE_NOT_PERMITTED` with a human `feature_name` resolved from `ric_master_menus` — same "missing row = deny, never permissive" convention as Sales Order's `ric_user_sales_controls`.
- **The user being checked is resolved from the JWT's own signed `user_id` claim** (`current_setting('request.jwt.claims', true)::json->>'user_id'`), **never from a client-supplied `p_posted_by`/`p_approved_by`/`p_user_id` parameter** — checking against a client-supplied value would be trivially bypassable by sending a different user's id in the RPC payload while authenticated as yourself. This is the first function in the schema to read `user_id` out of the JWT rather than trusting a parameter for anything security-relevant.
- **No JWT context at all → skip, not deny.** pgTAP tests (and migrations) call these functions directly via SQL with no `request.jwt.claims` ever set — same trust boundary RLS itself already assumes for a privileged/direct caller. `fn_check_approve_permission` treats a NULL/unparseable JWT as "nothing to enforce" rather than raising, so every pre-existing 105/106/107 pgTAP assertion keeps passing unchanged; `10x_..._test.sql` files explicitly `set_config('request.jwt.claims', ...)` to exercise the real enforcement path instead.
- **`fn_post_finance_voucher` maps `voucher_type_code` → `feature_code`**: `'JV'` → `FN-JRN`, `'CTR'` → `FN-CTR`, `'CRV'/'BRV'/'CPV'/'BPV'` → `FN-PRV` (Payment/Receipt Voucher, `finance_voucher_entry_screen.dart`). `fn_reverse_voucher` maps the same, plus `'EXP'` → `FN-EXP` (the posted GL voucher's own `voucher_type_code` — the posting code, never `'EXV'` the document-numbering code, per Expense Voucher's numbering-vs-posting split).
- **Migration 108 originally shipped WITHOUT the `FN-PRV` mapping** — grepping the whole backend (`fn_seed_client_modules.sql` and every migration) found no seeded `feature_code`/`screen_name` row for `/finance/voucher-list` anywhere, so it looked like a pre-existing, unrelated menu-wiring gap and was deliberately left ungated rather than guessed at. **The row turned out to exist** — created manually, directly in Supabase, outside of any migration (`FN-PRV` / `Payment/Receipt Voucher` / `/finance/voucher-list`), which is exactly why grepping migrations never found it. Migration 109 closed the loop once this was confirmed: backfills `FN-PRV` for any other existing company via the same `INSERT ... SELECT FROM ric_companies JOIN ric_system_modules ... ON CONFLICT DO UPDATE` shape as migration 107's own `FN-EXP` backfill (never overwrites an existing company's own `feature_name`/`screen_name`/`serial_no`), adds `FN-PRV` to `fn_seed_client_modules.sql` itself so new clients get it automatically, and extends `fn_post_finance_voucher`/`fn_reverse_voucher`'s mapping. **Lesson: grepping migrations/functions proves what's SEEDED, not what's LIVE — a live database can carry manual patches no file on disk reflects. When a gap looks surprising ("this screen would be totally unreachable"), it's worth confirming against the live DB before treating the grep result as ground truth.**
- No Flutter changes needed — `DioClient`'s `onError` interceptor + `ErrorPresenter.format` (see "Error handling" under Mandatory Patterns) already surface the new `APPROVE_NOT_PERMITTED` DETAIL as a friendly `_actionError` message with zero additional code.
- **Rollout to every other module, batched (Purchase → Inventory → Sales), same pattern, same helper — no new infra needed.** 20 more `fn_approve_*`/`fn_cancel_*` functions across the app had the identical gap (client-side `canApprove` only, no server-side re-check). **Migration 110 (Purchase) covers all 4**: `fn_approve_purchase_order` → `PR-PO`, `fn_approve_grn` → `PR-GRN`, `fn_approve_purchase_invoice` → `PR-INV`, `fn_approve_purchase_return` → `PR-RET` (6-param signature, extra `p_reopen_po BOOLEAN` before `p_approved_by` — preserved). Same insertion rule as 108/109: `PERFORM fn_check_approve_permission(...)` goes immediately after each function's existing `IF v_header.status != 'DRAFT' THEN ... END IF;` block, before period/backdate checks — every other line of each function reproduced verbatim, never truncated (see [[feedback_check_latest_function_signature]]).
- **Migration 112 (Inventory) covers all 8**: `fn_approve_material_requisition` → `IN-MRQ`, `fn_approve_material_issue` → `IN-MIS`, `fn_approve_stock_transfer_request` → `IN-STR`, `fn_approve_stock_transfer` → `IN-TRF`, `fn_approve_stock_receipt` → `IN-SRC`, `fn_approve_stock_adjustment` → `IN-ADJ` (guarded, see below), `fn_approve_opening_stock` → `IN-OPN`, `fn_approve_stock_count_review` → `IN-CNR` (`RETURNS TEXT`, not `VOID` — preserved). **`fn_approve_stock_adjustment`'s `IN-ADJ` check needed the SAME guard as migration 111's fix, applied proactively this time instead of discovered as a live regression**: `fn_approve_stock_count_review` doesn't go through a generic posting engine — it directly composes `fn_save_stock_adjustment` + `fn_approve_stock_adjustment` (tagging the adjustment's header `source_doc_type='STOCK_COUNT_REVIEW'`, a nullable column added in migration 079 specifically for this traceability). Checking `IN-ADJ` unconditionally would have silently required a Stock Count Review approver to ALSO hold separate Stock Adjustment permission — the identical bug class 111 fixed for GRN/Purchase Return's auto-posted JV. Fixed with the same recipe: `IN-ADJ` is only checked `WHEN v_header.source_doc_type IS NULL` (a direct human approval on the Stock Adjustment screen); an auto-posted-from-Review adjustment is already gated by the Review's own `IN-CNR` check one level up. Verified by a dedicated pgTAP pair in `112_inventory_approve_permission_test.sql`: a user with `IN-CNR` but explicitly NOT `IN-ADJ` can approve a Review (composition bypasses the check) but is still correctly denied approving a DIRECT Stock Adjustment (the guard's scope, not a blanket skip). **Any future module that composes another module's approve function directly (not through a shared posting engine) needs this same `source_doc_type IS NULL`-style guard question asked before shipping — this is now the second occurrence of the identical bug shape, once found live, once caught proactively.**
- **Real regression caught by migration 110's own pgTAP suite, fixed in migration 111**: `fn_post_finance_voucher`'s `IF v_header.voucher_type_code = 'JV' THEN PERFORM fn_check_approve_permission(..., 'FN-JRN')` (108) fires unconditionally — but GRN's and Purchase Return's own accrual/reversal postings ALSO go through this same shared function (`fn_approve_grn`/`fn_approve_purchase_return` call `fn_post_voucher(..., 'JV', ...)`, which composes `fn_save_finance_voucher` + `fn_post_finance_voucher`). Since 108 shipped, approving a GRN or an unbilled Purchase Return silently ALSO required the acting user to hold unrelated Journal Voucher (`FN-JRN`) permission — an internal implementation detail (which `voucher_type_code` the accrual happens to post under) leaking into a different module's permission model. **Fix (111)**: `fn_post_voucher` already stamps `source_doc_type` (`'GRN'`, `'PURCHASE_RETURN'`, ...) onto the header *before* calling `fn_post_finance_voucher`, so a direct human JV/CTR entry (`source_doc_type IS NULL` — `fn_save_finance_voucher` is called directly there with no `source_doc_type` key) is reliably distinguishable from an auto-posted one. The permission check is now gated `AND v_header.source_doc_type IS NULL` on both the `JV` and `CTR` branches — only a direct voucher entry re-checks `FN-JRN`/`FN-CTR`; an auto-posted voucher already got checked at its OWN calling module's level (`PR-GRN`, `PR-RET`, ...), so no coverage is lost. **Any future module that auto-posts through `fn_post_voucher` under `voucher_type_code IN ('JV','CTR')` is automatically covered by this same guard — no per-module change needed.**
- **Migration 111 itself introduced a SECOND, more serious regression, fixed in migration 113**: 111 reproduced `fn_post_finance_voucher`'s body from **migration 108's own definition** rather than the true latest — migration 109 had already extended the same function with a third branch (`voucher_type_code IN ('CRV','BRV','CPV','BPV') THEN fn_check_approve_permission(..., 'FN-PRV')`). Building 111 from the stale (108) body silently **dropped that branch entirely** — from the moment 111 shipped until 113 fixed it, posting/approving ANY Payment or Receipt Voucher performed NO server-side permission check at all, the exact gap 109 was built to close, silently reopened. Root cause: 111 was built reactively, under time pressure, and skipped the "grep every migration for the function's current definition" discipline used everywhere else (see [[feedback_check_latest_function_signature]]) — reading "the complete current body" from *a* migration is not the same as reading it from *the latest* one. **Migration 113 restores the branch and, since already touching every branch, proactively extends the same `source_doc_type IS NULL` guard to it** — needed because migration 114 (Sales) has Sales Invoice compose a `CRV` settlement voucher directly via `fn_save_finance_voucher`/`fn_post_finance_voucher` (never `fn_post_voucher`) for immediate cash collection; without the guard, approving a cash Sales Invoice would have silently also demanded unrelated `FN-PRV` permission. Migration 114 tags that composed voucher's header `source_doc_type='SALES_INVOICE'` (mirroring `fn_post_voucher`'s own convention, and adding traceability that voucher never had) so the guard exempts it correctly while still gating any voucher entered directly via the Payment/Receipt Voucher screen. **Lesson, generalizing further: when fixing a shared function reactively (a live-test failure, not a planned rollout step), the "grep for the latest definition" step is not optional even under time pressure — it is exactly the moment skipping it is most likely, and most costly.**
- **Migration 114 (Sales, final batch) covers all 8**: `fn_approve_sales_quotation` → `SL-QUO`, `fn_approve_sales_order`/`fn_cancel_sales_order` → `SL-SO`, `fn_approve_sales_invoice`/`fn_cancel_sales_invoice` → `SL-INV`, `fn_approve_sales_return` → `SL-RET`, `fn_approve_sales_delivery` → `SL-DEL`, `fn_approve_cash_receipt` → `SL-RCP`. **A THIRD occurrence of the composition-guard pattern, found here proactively (not after a failed test)**: `fn_approve_sales_invoice`, `fn_approve_sales_return`, and `fn_approve_cash_receipt` each compose a CRV/CPV settlement voucher directly via `fn_save_finance_voucher`/`fn_post_finance_voucher` (never `fn_post_voucher`) whenever cash actually moves — immediate collection on a cash sale, a cash refund on a return, and bill settlement respectively — and none of these composed vouchers were ever tagged with `source_doc_type`. Without the guard, approving any of these would have silently also required unrelated `FN-PRV` permission — six call sites total (each of the three functions has a LOCAL-currency leg and a BASE-currency leg). Fixed by tagging each composed voucher's header (`UPDATE rih_finance_headers SET source_doc_type = 'SALES_INVOICE'/'SALES_RETURN'/'CASH_RECEIPT', source_doc_no = ..., source_doc_date = ...`) immediately after `fn_save_finance_voucher` and before `fn_post_finance_voucher`, mirroring `fn_post_voucher`'s own convention exactly and adding traceability these vouchers never had. Verified in `114_sales_approve_permission_test.sql`: `v_user_ok` holds every `SL-*` feature_code used but is deliberately never granted `FN-PRV`, and still successfully approves a CASH invoice, a cash-refund return, and a bill-settling receipt — each assertion checking not just "no error" but that the composed voucher's own number actually got recorded on the header (proof the composition genuinely completed, not merely skipped a check and stalled).

---

## Dart / Flutter Rules (never get these wrong)

### Riverpod class names — exact spelling
| Use this | Never this |
|---|---|
| `ConsumerStatefulWidget` | `ConsumerStatefulMixin` |
| `ConsumerState<T>` | `ConsumerStateMixin`, raw `ConsumerState` |
| `ConsumerWidget` | anything else |
| `WidgetRef` | `Ref` (wrong in widget context) |

### Mixin with Riverpod — always parameterize
```dart
// CORRECT
mixin MyMixin<T extends ConsumerStatefulWidget> on ConsumerState<T> { }
class _MyState extends ConsumerState<MyWidget> with MyMixin<MyWidget> { }

// WRONG — raw type causes "can't implement both" error
mixin MyMixin on ConsumerState { }
```

### PostgREST endpoint paths — never include /rest/v1/ in datasource paths
DioClient baseUrl already ends with `/rest/v1`. All datasource paths must start with just `/table_name`:
```dart
// CORRECT
_dio.get('/rim_product_flag_types', ...)
// WRONG — produces /rest/v1/rest/v1/rim_product_flag_types → 404
_dio.get('/rest/v1/rim_product_flag_types', ...)
```

### PostgREST partial select — include every non-nullable model field
When using a partial `select`, every field cast as non-nullable in `fromJson` (`as String`, `as int`, `as bool`) MUST be in the select. Omitting it returns `null` from PostgREST → runtime `TypeError: null is not a subtype of String`. Fields cast as nullable (`as String?`, `as bool? ?? default`) are safe to omit.
```dart
// CORRECT — all non-nullable fields included
'select': 'id,client_id,company_id,type_id,description,sort_order,is_active,is_deleted'

// WRONG — client_id missing → fromJson crashes at runtime
'select': 'id,type_id,description'
```
If in doubt, use `select: '*'` for single-record fetches.

### SwitchListTile / ListTile — never inside a bare Row
`ListTile` uses `Row(Expanded(...))` internally. Placing it inside an unconstrained outer `Row` passes `maxWidth = infinity` → "BoxConstraints forces an infinite width" crash.
```dart
// CORRECT — directly in Column
Column(children: [SwitchListTile(...)])

// WRONG — bare Row gives infinite width → crash
Row(children: [SwitchListTile(...)])
```
Same rule: `CheckboxListTile`, `RadioListTile`, `ExpansionTile`.

### DropdownButtonFormField in a fixed-width container — always set isExpanded: true
Without `isExpanded: true`, the dropdown sizes its selected-item display to the item's intrinsic content width, not the box width — a long item label (tax group, department, account name) overflows past a `SizedBox(width: ...)` edge, producing "RIGHT OVERFLOWED BY N PIXELS". Set `isExpanded: true` by default on every `DropdownButtonFormField` placed inside a fixed-width `SizedBox` (table columns, `Wrap` line-item rows, compact form grids) unless the item set is short and fixed (e.g. a 2-value Local/Import toggle, where overflow is impossible).

### DropdownButtonFormField height mismatch vs TextFormField — set isDense: true AND itemHeight: null
Even when both are wrapped in an identical `SizedBox(height: X)` with an identical `InputDecoration`, a `DropdownButtonFormField` still looks visually mismatched next to a plain `TextFormField` — it carries its own separate `isDense`/`itemHeight` pair (distinct from `decoration.isDense`) and defaults to Flutter's `kMinInteractiveDimension` (48px) touch-target floor regardless of the decoration. Set `isDense: true` and `itemHeight: null` on every `DropdownButtonFormField` that sits alongside `TextFormField`/`Autocomplete` fields in the same row/card, to remove that floor and let it hug the border the same way.

### rim_currencies column names
- ISO code: `currency_id` (NOT `currency_code`)
- Display: `${row['currency_id']} — ${row['currency_name']}`

### OfflineBanner — no parameters
`OfflineBanner` reads `sessionProvider` internally. Always: `const OfflineBanner()`. Never pass `visible:` or any other param.

### saveProduct — always pass isNew flag
Entry screens generate a UUID for new records and include it in the payload. The datasource cannot use `if (id == null) POST else PATCH` because id is always provided. Always call `saveProduct(payload, isNew: _isNew)`.

### Required field labels — use _req() helper, never plain asterisk in labelText
Use `label: _req('Field Name')` (a RichText widget with red `*`) instead of `labelText: 'Field Name *'`.
Every entry screen should have this static helper:
```dart
static Widget _req(String text) => RichText(
  text: TextSpan(
    text: text,
    style: const TextStyle(color: AppColors.textSecondary, fontSize: 14, fontWeight: FontWeight.w400),
    children: const [
      TextSpan(text: ' *', style: TextStyle(color: AppColors.negative, fontWeight: FontWeight.w600)),
    ],
  ),
);
```
Use it on any `InputDecoration` with a non-null validator. Do NOT put `*` in `labelText` strings.

### Form save — always give user feedback on validation failure
When `_formKey.currentState!.validate()` returns false, always show a snackbar before returning.
```dart
if (!_formKey.currentState!.validate()) {
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(content: Text('Please fill in all required fields.'), backgroundColor: Colors.orange),
  );
  return;
}
```

### Save exception handling — one catch clause via ErrorPresenter, not a DioException/catch-all split
Superseded 2026-07-27 by `ErrorPresenter.format` (see "Error handling" under Mandatory Patterns above) — it already knows how to read a `DioException`'s response, so a single `catch (e, st)` replaces the old two-branch shape:
```dart
} catch (e, st) {
  AppLogger.error('MyScreenSave', e, st);
  setState(() { _saving = false; _error = ErrorPresenter.format(e, action: 'save this document'); });
}
```
Never write `on DioException catch (e) { ... } catch (e) { ... }` or interpolate `$e` directly into user-facing text in a new screen.

### JWT expiry check on app startup
`OfflineSessionCache.tryRestoreSession()` now decodes the JWT `exp` claim on startup.
If the token is already expired it deactivates the session and returns null → router sends user to login immediately.
Do NOT skip this check or move it — users must never reach the dashboard with an expired token.

### No deprecated Flutter/Dart APIs — ever
`flutter analyze` must stay at zero warnings. Never use deprecated members. Common ones:
| Deprecated | Use instead |
|---|---|
| `.withOpacity(x)` | `.withValues(alpha: x)` |
| `Switch(activeColor:)` | `Switch(activeThumbColor:)` |
| `Checkbox(activeColor:)` | `Checkbox(fillColor: WidgetStateProperty.all(...))` |
| `Autocomplete(value:)` | `Autocomplete(initialValue:)` |
| `DropdownButtonFormField(value:)` | `DropdownButtonFormField(initialValue:)` |
| `Radio(onChanged:)` | Wrap in `RadioGroup` ancestor |
Always add `const` to constructors/literals where all arguments are compile-time constants.
Always add `{ }` braces to single-statement `if`/`for` bodies (`curly_braces_in_flow_control_structures`).

### Before adding a method to an existing file — always read the file first
Dart has no method overloading. Duplicate method names are a compile error.
Always `Read` the full file before adding new methods or imports.

### FormField-family widgets — externally-driven value changes need `key: ValueKey(currentValue)`
Any `FormField` subclass (`TextFormField`, `DropdownButtonFormField`, `SakalAutocomplete`) reads `initialValue` **once**, at first build, and manages its own internal state afterward — a later rebuild with a *different* `initialValue` does NOT resync the displayed value. This is invisible as long as the field's value only ever changes via its own `onChanged` (the common case), but breaks the moment something ELSE sets the underlying state variable — e.g. picking a Supplier auto-fills the Currency dropdown, or picking an Expense account auto-suggests its Tax Group. Caught four times this session across two different widget types (`SakalAutocomplete` on Contra Voucher's From/To swap; `DropdownButtonFormField` on Expense Voucher's Currency and Tax Group fields). Fix: give the widget `key: ValueKey(theStateVariable)` so a real value change forces a clean remount instead of silently keeping the stale display. Apply this proactively on any picker/dropdown whose value can be set from more than one place — don't wait to find it by testing.

### pgTAP tests — hardcoded UUIDs, never temp tables
Supabase SQL Editor auto-commits after each `DO` block. Any `CREATE TEMP TABLE ... ON COMMIT DROP` is destroyed immediately — SELECT tests that follow cannot see the IDs.

**Correct pattern (always):**
```sql
BEGIN;
DO $$ DECLARE
  v_client_id uuid := '00000000-0000-0000-0000-000000000001'; -- hardcoded
  ...
BEGIN
  INSERT INTO ... VALUES (v_client_id, ...) ON CONFLICT (id) DO NOTHING;
END $$ LANGUAGE plpgsql;

SELECT plan(N);
SELECT ok(EXISTS(SELECT 1 FROM ... WHERE id = '00000000-0000-0000-0000-000000000001'), 'ok 1 — ...');
...
SELECT * FROM finish();
ROLLBACK;
```
Reference hardcoded UUIDs directly in every `SELECT ok()` — no variable passing across statements needed.

---

## Route Names Reference

```dart
RouteNames.login           // /login
RouteNames.dashboard       // /dashboard
RouteNames.sales           // /sales
RouteNames.salesInvoices   // /sales/invoices
RouteNames.purchase        // /purchase
RouteNames.inventory       // /inventory
RouteNames.finance         // /finance
RouteNames.customers       // /master/customers
RouteNames.products        // /master/products
// ... see lib/core/router/route_names.dart for full list
```
