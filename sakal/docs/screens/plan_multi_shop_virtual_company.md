Status: Approved 2026-12-14; all open questions resolved 2026-12-15. Build step 1 (data isolation) implemented
2026-12-16 — migration 241 applied to the dev DB, 24/24 pgTAP + 9/9 browser/API e2e (`e2e/loc_isolation_e2e.js`).
Step 2 (transfer posting toggle) implemented 2026-12-16 — migration 242 applied to dev, 8/8 pgTAP, existing
transfer suite 24/24, Company screen checked in the browser. Step 3 (shop-wise Gross Profit) implemented 2026-12-16 —
migration 243 applied to dev: "Location Group" filter on Item/Invoice/Customer GP + Salesperson Performance, checked
against real data (group totals == location totals, groups add up to company) and in the browser. Step 4 (Cash
Transfer + Cash Transfer Receipt) implemented 2026-12-16 — migration 244 applied to dev, 16/16 pgTAP, browser e2e
4/4 (`e2e/cash_transfer_e2e.js`: shop sends, Main Store receives, ledger checked). Cash Transfer saves drafts
offline; the receipt is online-only. Step 5 (Quick Invoice bank payment) implemented 2026-12-16 — migration 245
applied to dev, 8/8 pgTAP + existing Sales Invoice suite 20/20, e2e 3/3 (`e2e/quick_invoice_bank_e2e.js`: real-token
save → bank payment → approve, BRV with reference, invoice fully settled; screen shows the Bank section). Step 6 (forced-currency split) implemented 2026-12-21 — migration 246 applied to dev, 7/7 pgTAP; Product Master
"Always Invoice In"; Drift v29; Quick Invoice split (banner, two totals, by-currency payment allocation, one-call
save, offline as one queue item); Sales widget tests 101/101; e2e 3/3 (`e2e/split_invoice_e2e.js`: API pair, banner
+ two totals on screen, real Save from the screen giving CDF 10,000 paid in CDF + USD 25 paid in USD as two linked
approved invoices). Extended to Credit Sales Invoice 2026-12-21 — migration 247 applied to dev, 5/5 pgTAP (246
suite still 7/7): Save Draft creates two linked credit drafts, the reopened draft names its partner, and one Approve
posts both in one transaction (`fn_approve_split_sales_invoices`); e2e 4/4 (`e2e/credit_split_invoice_e2e.js`).
All six build steps are done. Decided 2026-12-21: POS will NOT get the split; other sales screens do not split.

**Correction to Finding 4 (verified 2026-12-16 against the live fn_approve_sales_invoice):** cash in two currencies is
NOT blended. Sales invoices already carry `collected_amount_local` and `collected_amount_base`, posted to separate
local- and base-currency cash accounts (`ric_user_quick_invoice_setup.local_cash_account_id`/`base_cash_account_id`;
POS terminals carry the same pair). For this client (base USD, local ZMW) USD and ZMW cash are already separate.
Step 5 therefore shrinks to adding a **Bank** payment option at invoice time. Decided 2026-12-16: **Quick
Invoice only** (POS unchanged); the list offers accounts from Bank Accounts setup (`rim_bank_accounts`, so they work
with Bank Reconciliation); the transfer/slip **reference is required**.

# New Client Requirement: Multi-Shop "Virtual Company" Architecture

## Context
A prospective client wants LiteLink ERP for: 1 registered company, 3 retail shops + 1 central store
(~10,000 products), where each shop behaves almost like its own virtual sub-company — separate buying/
selling, separate cash handling, shop-to-shop and store-to-shop stock transfers, strict data isolation
between shop staff, but full consolidated visibility for Head Office, plus two specific new workflows
(day-close cash remittance to HO, and forced-USD invoicing for certain products). The user explicitly wants
this delivered without hardcoding anything specific to this client, and without breaking existing standard
functionality — everything should be parameterized via masters/control accounts, reusing the existing
multi-tenant/multi-entity architecture wherever possible.

This plan is being built from real codebase research (4 parallel research passes), not just inference from
project memory, since several of these requirements (cross-group cash remittance, consolidated reporting,
product-forced-currency invoicing) touch areas where memory alone isn't a reliable enough basis for a
client-facing effort estimate.

## Requirement-by-requirement assessment

1. **1 company, 3 shops + 1 store, ~10,000 products** — already natively supported (multi-location,
   multi-tenant architecture is the whole point of this schema). No gap.
2. **Each shop buys/sells independently** — already supported; every Purchase/Sales transaction is
   location-scoped by design. No gap.
3. **Store also buys from supplier** — same as #2, Store is just another location. No gap.
4. **Store → Shop stock transfer** — maps directly onto the existing `inter_location_model` /
   `ric_location_groups` design (SIMPLE vs INTER_ENTITY, documented in CLAUDE.md's "Inter-Location Model"
   section) — *pending confirmation of exact mechanics via research*.
5. **Shop ↔ Shop stock transfer** — same mechanism as #4, cross-group if each shop is its own
   `location_group` — *pending research + a real policy question: at-cost or with transfer-pricing markup?*
6. **Each shop pays supplier / receives from customer** — already supported, standard Payment/Receipt
   Voucher, location-scoped. No gap.
7. **Multi-currency, multi-tender cash collection at invoice time (USD/ZMW/Bank)** — *pending research*:
   POS already has split-tender (migration 211) — likely already solves this if the client uses POS for
   shop checkout; needs confirming whether it already supports 2+ *currencies* in one split, not just
   payment *modes*.
8. **Shop-level expenses** — already supported, Expense Voucher module, location-scoped. No gap.
9. **Day-close: shop remits cash (net of expenses) to HO** — *pending research*: no known existing
   "remittance" workflow; likely needs new work, scoped by research into whether the existing inter-entity
   account bridge (`ric_location_groups.customer_account_id`/`supplier_account_id`) can be reused for cash
   as well as stock.
10. **HO receives shop's remittance** — other side of #9, same research dependency.
11. **HO pays a shop's supplier on the shop's behalf** — *pending research*: real question is whether any
    existing voucher mechanism allows a transaction at one location to correctly post against another
    location's party account and reflect properly in both entities' own books/reports.
12. **HO collects from a shop's customer on the shop's behalf** — same as #11, receivable side.
13. **Shop staff must never see another shop's data** — *pending research*: `ric_user_location_access`
    exists and is used by several reports; needs confirming whether it's enforced at the RLS/transaction
    level too, or only in reporting views today.
14. **HO sees full consolidated data** — depends on #13's access model plus #15's reporting capability.
15. **Shop-wise P&L and GP report** — CLAUDE.md states INTER_ENTITY mode already gives "each location
    group = independent entity with own P&L + Balance Sheet" — *pending research* to confirm the actual
    HIERARCHICAL P&L/BS report functions already support a location_group filter, and whether a genuine
    *consolidated* (inter-entity-eliminated) view exists or would need building.
16. **Forced-USD invoicing for specific products, auto-splitting one cart into two invoices** — *pending
    research*, but based on documented architecture ("one document = one trans_currency, locked from line
    1" is a hard rule everywhere in this schema), this is very likely a genuine new feature, not a gap-fill.

## Research findings

### Finding 1 — Inter-entity stock mechanics exist and work; cash/fund transfer between groups does NOT (requirements #4, #5, #9, #10, #11, #12)
Confirmed via direct code research:
- `ric_companies.inter_location_model` (SIMPLE/INTER_ENTITY) + `ric_location_groups`
  (`customer_account_id`/`supplier_account_id`, plus migration 071's
  `inter_entity_sales_account_id`/`inter_entity_cogs_account_id`) + `ric_locations.group_id` is **fully
  built and working** for STOCK transfers (migrations 028, 071-074). A cross-group transfer posts two
  final linked vouchers at approval (STXS: sales-price inter-entity invoice; STXC: cost-price COGS
  clearing) — FOB-shipping-point style. Same-group transfers are a plain stock-in-transit journal. This
  answers #4 and #5 directly — **already supported, just needs correct location_group setup**, no new
  schema. (#5's open question — at-cost vs. markup for shop-to-shop — is answered by this mechanism
  itself: it already posts at the transfer's own entered sales price, so markup is naturally supported if
  entered; at-cost is just entering cost as the price.)
- **No equivalent exists for pure cash/fund movement.** Grepped the whole backend + Flutter finance
  screens for `location_group`/`inter_entity_group_id` — zero references in
  `fn_save_finance_voucher`/`fn_post_finance_voucher`/`fn_post_voucher` or any Payment/Receipt/Contra/
  Journal Voucher screen. Nothing lets a voucher raised at one location post against another location's
  party account.
- **No day-close/remittance concept exists at all** — grepped for remit/day-close/fund-transfer/cash-
  transfer; the only hit is a plain UI label in Contra Voucher's same-location Cash→Cash flow, unrelated.
- **A voucher is hard-scoped to exactly one location** — `rih_finance_headers.location_id` is `NOT NULL`
  and part of the composite key; one voucher cannot span two locations by design.

**Verdict: #9/#10/#11/#12 are a genuine gap, not a parameterization job** — but the *right* building block
already exists (`ric_location_groups`' own customer/supplier bridge accounts) and should be reused, not
replaced. Natural design, following the stock-transfer precedent exactly (two linked vouchers, one per
location, rather than fighting the single-location-per-voucher rule): a new "Fund Remittance" document
type that posts a paired Dr/Cr voucher at the shop (Cr Cash/Bank, Dr the shop-group's HO-side account) and
a matching voucher at HO (Dr Bank, Cr the same bridge account) — reusing `ric_location_groups`' existing
fields, never hardcoding account numbers. "HO pays/collects on behalf of a shop" is the same pattern: HO's
own voucher posts against that shop-group's bridge account instead of a regular external party, and a
mirrored entry at the shop's own books clears its real supplier/customer balance.

### Finding 2 — Shop-wise P&L/BS already built; shop-wise GP is a small extension; true consolidation is genuinely new (requirements #14, #15)
Confirmed via direct code research:
- **Shop-wise P&L and Balance Sheet already fully exist.** `fn_pl_tree_base`/`fn_pl_tree_local` (migration
  143) and `fn_balance_sheet_tree_base`/`fn_balance_sheet_tree_local` (144) already take a real
  `p_location_group_id` parameter, already wired into each report's filter UI (`DROPDOWN_LOOKUP` against
  `v_location_groups_lookup`). **No new work needed** — just set each shop up as its own `location_group`
  and these reports work per-shop today.
- **Shop-wise Gross Profit is NOT built yet** — migration 163's GP functions only take `p_location_id`
  (single physical location), never `p_location_group_id`. CLAUDE.md's note about GP-per-group is
  aspirational, not actually implemented. **This is real but small, low-risk work** — mechanically
  mirrors the already-proven 143/144 pattern (add the parameter + an `EXISTS` join to
  `ric_locations.group_id`, add the same filter-dropdown row via the existing reporting-engine
  convention). No new engine capability required.
- **True consolidation (inter-entity elimination) does not exist anywhere — confirmed by direct grep**
  (zero hits for "inter_entity"/"elimina" in 143/144). When `location_group_id` is left NULL for a
  "company-wide" view, both reports do a pure unfiltered sum — which **double-counts** every inter-entity
  transaction: Store→Shop inter-entity sales inflate consolidated Sales AND COGS simultaneously, and
  inter-entity AR/AP (via each group's own `customer_account_id`/`supplier_account_id`) shows as real
  receivables/payables instead of netting to zero, since the company effectively owes itself.
  **This is genuinely new accounting logic**, not a missing filter — needs identifying
  `rim_accounts.inter_entity_group_id IS NOT NULL` transactions and subtracting both sides before
  rolling up to a true company-wide total.

**Verdict**: #15 (shop P&L/GP) is "already built + one small extension." #14 (HO sees *consolidated*
data) needs a real decision — does the client actually need true elimination-based consolidation, or would
a "sum of each shop's own P&L, inter-entity lines clearly labeled" view be acceptable? This materially
changes effort and is worth asking directly rather than assuming.

### Finding 3 — `ric_user_location_access` is permissive-by-default and only enforced in reports, not in RLS or transaction entry (requirement #13)
Confirmed via direct code research:
- `ric_user_location_access` (migration 029) is a simple grant table; **default is permissive, not
  restrictive** — a user with zero rows sees every location. HO users get full visibility "for free" this
  way (no new mechanism needed for #14's access side).
- It's genuinely well-enforced across the **reporting layer** (41 files, every Sales/Purchase/Inventory/
  Finance report view uses the identical `NOT EXISTS ... OR location_id IN` pattern).
- **It is NOT enforced in transaction entry/approval** — only 5 of dozens of Flutter entry screens even
  consume it; `sales_invoice_entry_screen.dart` and others have zero references. No backend
  `fn_save_*`/`fn_approve_*` function checks it at all.
- **It is NOT enforced in RLS** — confirmed every transaction table's RLS policy is the standard
  `client_id + company_id` only, with **no `location_id` predicate anywhere in the schema**. Any
  authenticated company user can currently read/write any location's transactions via direct PostgREST
  calls, regardless of their granted location access.

**Verdict: #13 is a real, current gap — and a genuine pre-existing security gap independent of this
client**, not something specific to the new requirement. Closing it properly needs three layers (RLS +
backend validation + UI scoping), mirroring the project's own existing `fn_check_approve_permission`
precedent for permission checks.

### Finding 4 — Multi-currency cash tender partially exists but doesn't post correctly; forced-USD product invoicing is a confirmed new feature (requirements #7, #16)
Confirmed via direct code research:
- **(#7) POS's split-tender (migration 211/218) already lets a cashier record multiple tender lines, each
  with its own currency** — but only non-cash tenders (CARD/MOBILE_MONEY/etc.) post correctly (one Receipt
  Voucher per tender, each in its own currency, to a proper clearing account via the existing
  `fn_resolve_company_account_link` pattern). **Cash tenders in different currencies are all summed into
  ONE generic local-currency cash account at posting time** (confirmed in `fn_approve_sales_invoice`,
  migration 221) — USD cash and ZMW cash currently get blended, which won't give the client real per-
  currency till reconciliation. **No `BANK` tender type exists yet either** (only CASH/CARD/MOBILE_MONEY/
  VOUCHER/GIFT_CARD/STORE_CREDIT).
  **Verdict: real extension, not a gap-fill** — make cash tenders post like non-cash already does (one
  voucher per currency, to a currency-specific cash-in-hand account, same resolution pattern already
  proven), and add a `BANK` tender type whose settlement account is a specific `rim_bank_accounts` row
  the cashier selects.
- **(#16) Confirmed no existing precedent anywhere** — `rim_products` has no forced/billing/invoice-
  currency concept (`cost_currency_id` is purely a procurement-costing field, unrelated). The sales-invoice
  save function (`fn_save_sales_invoice`) is architecturally "one call = one invoice, one currency," with
  zero multi-invoice-split mechanism. **This must be built as new**, but the natural shape is clean and
  parameterized: one new nullable `rim_products` column (e.g. `force_invoice_currency_id`), cart-
  partitioning logic in the Flutter entry screen, and calling the *existing, unchanged*
  `fn_save_sales_invoice`/approve functions **twice** instead of once. No backend currency-engine or
  save-function signature changes needed — this is UI/workflow orchestration on top of already-correct
  per-voucher currency handling, not new accounting logic.

## Summary — what's already solved vs. genuinely new work

| # | Requirement | Status |
|---|---|---|
| 1-3, 6, 8 | Basic multi-location buy/sell/expense | Already supported, zero work |
| 4, 5 | Store↔Shop, Shop↔Shop stock transfer | Already supported (INTER_ENTITY model) — setup only |
| 15 (P&L/BS) | Shop-wise P&L/Balance Sheet | Already supported — setup only |
| 15 (GP) | Shop-wise Gross Profit | Small, low-risk extension of a proven existing pattern |
| 7 | Multi-currency cash tender | Partial — needs real extension (currency-specific cash posting + new BANK tender type) |
| 9, 10, 11, 12 | Day-close remittance, pay/collect on behalf of shop | Genuine new feature — but reuses existing `ric_location_groups` bridge-account design |
| 13 | Shop data isolation | Genuine **pre-existing gap** (RLS has no location predicate anywhere, not client-specific) |
| 14 | HO consolidated view | Depends on decision below — "sum of shops" already works; true elimination-based consolidation is new |
| 16 | Forced-USD product invoicing, auto-split cart | Genuine new feature, cleanly scoped, fully parameterized |

This is a real, multi-part delivery — not a quick config job — but roughly half of the client's stated
requirements are **already fully built** (multi-location trading, inter-entity stock transfers, shop-wise
P&L/BS), which meaningfully changes the honest effort picture from "build a multi-entity ERP module" to
"close four specific, well-scoped gaps on top of an architecture that already fits this client's shape
unusually well."

## Decisions locked in with the user

1. **Inter-entity mode gets a NEW parameterized toggle — this resolves consolidation cleanly, without
   needing elimination logic at all.** User's own proposal, and a better design than what the research
   initially pointed toward: instead of building real elimination-based consolidation (genuinely complex
   new accounting logic), add a company-level (per their explicit ask) setting that controls whether
   INTER_ENTITY stock transfers between groups behave as:
   - **(a) True inter-entity** (today's existing behavior — posts real Sales+COGS via STXS/STXC, migrations
     028/071-074), or
   - **(b) Stock-only** (pure stock movement, zero GL impact — behaves like SIMPLE mode's stock-in-transit
     journal, but locations stay grouped for P&L/cash-isolation purposes).

   **Why this is the right call**: if transfers never post artificial Sales/COGS in the first place, a
   company-wide "sum everything" P&L is automatically correct — there's nothing to eliminate. Shop-wise
   P&L/GP (already built, migrations 143/144) still works correctly either way, since each shop's own real
   external Sales and the COGS flowing from whatever cost basis stock arrived at (transfer cost, no
   markup) still roll up meaningfully per shop. This also resolves the earlier open "transfer
   pricing" question: in stock-only mode, transfer is simply at cost (no price to enter); in true-
   inter-entity mode, whatever price is entered at transfer time is the transfer price (markup or cost, the
   user's own call per transfer — no separate default-markup setting needed, matches the user's "already
   covered" answer).
   **Scope**: extend `ric_companies`/`ric_location_groups` with this toggle, and extend
   `fn_approve_stock_transfer`'s existing branch-on-`inter_location_model`+`group_id` logic with a third
   behavioral path — a genuinely small, surgical addition to code that already branches on exactly this
   kind of setting today, not new architecture.

2. **Shop data isolation: fix app-wide, all three layers.** Confirmed with the user this is what they
   actually need: a user should only ever **see** data for locations they have access to (reports AND
   transaction screens), and must be **unable to save/approve** against a location they can't see — not
   just a UI convenience, a real boundary. Locked in as:
   - RLS policies on every transaction table gain a `location_id` predicate (gated by
     `ric_user_location_access`, same `NOT EXISTS ... OR location_id IN` pattern already proven in the
     reporting layer).
   - Every `fn_save_*`/`fn_approve_*` function gains a location-access guard, mirroring the project's own
     existing `fn_check_approve_permission` precedent (migrations 108/109).
   - Every transaction list/entry screen is scoped to `accessibleLocationsProvider` (today only 5 of
     dozens of screens use it) instead of the unscoped `locationsProvider`.
   This is real, pre-existing security hardening that benefits every tenant — not something specific to
   this client, and worth doing properly rather than scoped narrowly.

3. **Day-close remittance: a Cash Transfer + Cash Receipt screen pair, via a transit/clearing account —
   not an automated day-close workflow.** User's own design, and it's a clean fit with this project's
   existing GR/IR-style provisional-liability pattern (migration 050's Purchase Accrual clearing account
   is the established precedent for exactly this shape): any location can **transfer** cash (any currency)
   — Dr a "Cash-in-Transit" clearing account, Cr the sending location's Cash/Bank — and any other location
   (another shop, or Head Office) can **receive** against it — Dr Cash/Bank, Cr the same clearing account,
   zeroing it out. Resolved via the existing generic account-link-setup framework (`fn_resolve_account_link`
   /`rim_account_link_setup`), never hardcoded — this also naturally covers "HO receives shop's
   remittance" (#10) as the same Receive screen, HO is just another location doing the receiving side.
   **Resolved 2026-12-15 — #11/#12 are a separate mechanism, not the transit pattern** (user-specified):
   - Cash Transfer to HO: Dr HO Cash / Cr Shop Cash (via the Cash-in-Transit account above).
   - HO pays on behalf of a shop: Dr the shop's Supplier / Cr HO Cash. HO collects on behalf of a shop:
     Dr HO Cash / Cr the shop's Customer. No transit account involved.
   - **Already supported, no new work (confirmed 2026-12-15)**: under INTER_ENTITY, Payment/Receipt Voucher
     (`finance_voucher_entry_screen.dart`) already shows a header Location picker fed by
     `userAccessibleLocationsProvider`, and loads pending bills for the picked location. An HO user with
     access to all locations picks the shop's location and posts there, so the settlement is recorded under
     the shop and the shop's bill clears. The Cash/Bank account picker isn't filtered by location, so HO Cash
     can be selected. (Settlement is location-scoped — `v_pending_bills`, migration 117 — which is exactly
     why posting at the shop's location is the right way to do it.)
   - Reporting side-effect to be aware of: because the voucher is posted at the shop's location, the shop's
     own Balance Sheet shows a credit on HO's Cash account (in effect, "owed to HO"). Company-level totals
     and shop P&L are unaffected.

## Client setup (agreed 2026-12-15)
- `inter_location_model = INTER_ENTITY`, with the new transfer toggle set to stock-only.
- Groups: "Main Store" (Store), one group per shop (shop + backroom if any), Head Office in its own group.
- Each group's customer/supplier/inter-entity accounts configured on the group master.
- **Groups and the INTER_ENTITY setting must be final before the first transaction** — changing them
  afterwards makes old and new postings inconsistent.
- HO users: no rows in `ric_user_location_access` (sees all). Shop users: granted only their own location(s).

## Data isolation — FINAL design (benchmarked 2026-12-16, supersedes the 12-15 section below where they differ)
- User decision 2026-12-16: shop staff must NOT see other shops' stock — `rim_product_location` is isolated too.
- **Two database roles.** All-locations users (HO) keep the normal `authenticated` role — zero change, zero
  overhead. Every other user gets a new role `authenticated_scoped`, which is a *member of* `authenticated`
  (inherits every existing GRANT automatically — no extra grants in future migrations). `fn_login*` sets the
  JWT `role` claim from the user's new `all_locations` flag (default false = scoped = deny by default).
- **Existing `auth_rw_<table>` policies are untouched.** Each location-bearing table gets ONE extra
  `AS RESTRICTIVE ... TO authenticated_scoped` policy (USING + WITH CHECK):
  `location_id = ANY ((SELECT fn_user_location_ids())::uuid[])`. Restrictive policies are ANDed with the
  existing ones, so a scoped user gets company check AND location check; HO is not a member of the scoped
  role, so the policy never applies to them.
- Transfer-family tables (`rih_stock_transfer_requests`/`rih_stock_transfers`/`rih_stock_receipts`): visible
  if `from_location_id` OR `to_location_id` is permitted (Transfer approve and Receipt approve update each
  other's status; each posts stock/GL only at its own location — verified in live function bodies).
- **Line tables (43 with no location column)**: add `location_id`, filled automatically by a BEFORE INSERT
  trigger copying it from the header (no `fn_save_*` signature changes), backfilled, indexed. Benchmarked:
  EXISTS-to-header policy was 3–25x slower on reports (rejected); trigger write cost ~+40% on line inserts
  (20k lines 1.1s → 1.6s — a few ms per invoice).
- ~60 `fn_save_*`/`fn_approve_*` functions are SECURITY INVOKER, so they run as the scoped role and the
  restrictive policies enforce location access inside them automatically (the "backend guard" layer).
- Benchmark, 300k invoices × 4 lines, 5 locations, rolled back on dev DB:

  | | Today (company check only) | Final design |
  |---|---|---|
  | Shop 6-month report (header+lines join) | 611 ms, sees all shops | 244 ms, own shop only |
  | Shop product report (lines only) | 94 ms | 30 ms |
  | HO reports | unchanged — identical policy, identical plan |

## Data isolation — earlier design notes (benchmarked 2026-12-15)
- **Deny by default.** New `all_locations` flag on the user master (default false). Unticked + no
  `ric_user_location_access` rows = sees nothing; login blocked with a clear message. First admin at
  registration gets the flag. No backfill needed (no existing tenants).
- **One shared helper**: `SECURITY DEFINER STABLE` function returning the user's allowed location ids as
  `uuid[]` (every company location when `all_locations`). RLS policy form, exactly:
  `location_id = ANY ((SELECT fn_user_location_ids())::uuid[])` — the `(SELECT ...)` wrapper makes it run
  once per query, and the `::uuid[]` cast is required (without it Postgres reads the subquery as a row set).
  Same function reused by backend save/approve guards and the report views, so there is one rule.
- **New index** `(client_id, company_id, location_id, <doc date> DESC)` on the large transaction tables.
- Benchmark: 600k-row copy of `rih_sales_invoices` with its real indexes, 20 locations, run in a
  rolled-back transaction on the dev DB (median of 5 runs):

  | Option | Shop list (50 rows) | Shop 6-month report | HO report | Verdict |
  |---|---|---|---|---|
  | No location check (today) | 0.13 ms | 87 ms | 87 ms | not secure |
  | A. Inline subquery on access table | 7–17 ms | 67 ms | 95 ms | works, can't use new index |
  | B1. Helper fn + "OR all-access" | 7.7 ms | 66 ms | 96 ms | the OR blocks index use |
  | **B2. Helper fn returning full array + new index** | **0.6 ms** (list filtered to own shop) | **5.9 ms** | 96 ms | **chosen** |
  | C. Location list inside the login token | 7 ms | 65 ms | 97 ms | no faster than B2, and stale until re-login |
  | D. Per-row function `fn_can_access(location_id)` | 1,045 ms | 10,693 ms | 10,238 ms | rejected — 100x slower |

## Build order
1. Shop data isolation (RLS + backend guards + screen scoping) — largest piece, benefits every tenant.
2. Stock-transfer toggle (true inter-entity vs. stock-only).
3. Shop-wise Gross Profit report.
4. Cash Transfer + Cash Receipt screens (Cash-in-Transit account).
5. Multi-currency cash tender posting fix + new BANK tender type.
6. Forced-USD split on Quick Sales Invoice.

## Effort picture (qualitative, not a quoted estimate)
- **Zero new work**: multi-location buy/sell/expense (#1-3, 6, 8), inter-entity stock transfers (#4, #5),
  shop-wise P&L/Balance Sheet (#15's P&L/BS half) — all already built, just need correct location_group
  setup for this client.
- **Small, low-risk, proven-pattern extensions**: shop-wise Gross Profit report (mirrors 143/144's own
  filter pattern), the new stock-transfer GL-impact toggle (extends existing branch logic).
- **Real, scoped new features**: multi-currency cash tender GL posting fix + new BANK tender type (#7),
  Cash Transfer/Receipt screens (#9-12), forced-USD product invoicing with cart-splitting (#16).
- **Real, pre-existing hardening**: data isolation (#13) — genuinely app-wide in scope, independent of this
  client's other requirements, done once and benefits everything going forward.

## Forced-USD split — discount/charge rule (resolved 2026-12-15, user-specified)
Item-level discounts stay on their own line and go to whichever invoice that line lands on. Header-level
discounts/charges are split across the two invoices in proportion to each invoice's item value.

## Forced-USD split — further decisions (2026-12-15, user-specified)
- **Scope: Quick Sales Invoice only** (`sales_invoice_entry_screen.dart`). Not POS, not Credit Sales Invoice.
- **No new screen.** Same screen shows two subtotals (USD-only products / everything else); on save it
  partitions the lines and a new backend wrapper saves + approves both invoices in ONE transaction (never two
  separate RPC calls from Flutter — a half-saved sale must be impossible). Both invoices share a link
  reference for reprint/returns/reports. Two receipts print. Offline queues the pair as one item.
- **Payment split: currency-wise.** USD tenders settle the USD invoice first, ZMW tenders settle the
  ZMW invoice first; any excess converts and applies to the other invoice; Bank fills whatever remains.
- **UI (decided 2026-12-16):** banner + two totals; the line grid is unchanged.
- **Flag (decided 2026-12-16): Product Master only** — `rim_products.force_invoice_currency_id`, a currency picker
  labelled "Always invoice in currency", blank = normal. Not a USD checkbox, so nothing is hardcoded.

### Step 6 build design (2026-12-16)
- Migration 246: the product field; `rih_sales_invoices.split_group_id` linking the pair;
  `fn_save_split_sales_invoices(p_invoices jsonb, p_user_id, p_approve)` saving (and optionally approving) every
  invoice of a split sale in ONE transaction via the unchanged `fn_save_sales_invoice` /
  `fn_set_sales_invoice_bank_collection` / `fn_approve_sales_invoice`.
- Product lookups and the offline product cache carry the field, so a split also happens offline (offline queues the
  wrapper with `p_approve = false` as one item).
- Quick Invoice, DIRECT mode only (AGAINST_* copy lines from the source document): a line is "split" when its
  product's forced currency differs from the invoice currency; it is priced (`fn_get_active_price` target currency)
  and totalled in its own currency. One forced currency per cart. Charges split by each invoice's item value; the
  header discount already fans out per line. Payment allocation as above. Save confirms both numbers and prints both.
- Known scope limit: the rule is applied by Quick Invoice; POS and the other sales screens do not split yet.
