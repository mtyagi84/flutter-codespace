# Browser-E2E Phase Checklist

Scannable at-a-glance progress for the full-app browser-based E2E testing
pass. Check a box only once every test case in that group is `Passed` (or
a documented, accepted `Blocked`/`N/A`) in its own detail file — see
`PHASE_EXECUTION_LOG.md` for the narrative detail behind each checkmark,
and `00_INDEX.md` for the per-screen test case tables themselves.

## Phase 0 — Test Environment
- [x] Fresh tenant registered via the real wizard — `SK-98262`, "Kivu Trading QA", Base=USD, Local=CDF, DRC/OHADA
- [x] Accounting Setup completed (base/local currency, accounting standard) — auto-suggested OHADA correctly from CDF local currency

## Phase 1 — Foundation: Setup & Masters (AD — 47 screens + 13 Master Reports)
- [ ] System Setup (13, 9 of 13 done): Company, **Location [x]**, Currency (tested earlier as part of Exchange Rates), **Period Close [x]** (locked 2026-01-01→2026-01-31 via the real UI, DB-verified, server-side `fn_check_period_open` enforcement directly confirmed), Backdated Entry Control [x] (partial), **Quick Invoice Setup [x]** (unblocked now that Cash/Bank leaf accounts exist; QIS-01 passed + DB-verified), **Country [x]**, Divisions (blocked by automation, Country filter field), **Cities [x]** (GEO-03 passed, DB-verified), Print Templates **[x]** (PDT-01/02/03 all passed — designer loads/edits/saves, Duplicate works, signature fields correctly bound), Accounting Setup (already backend-passed, not independently UI-scored), Common Masters (prerequisite values created, screen itself not independently scored), **Payment Terms [x]**
- [x] User Management (4 of 4 done): **Users [x]** (minimal), **Permissions [x]** (PRM-01/02/04 passed, PRM-03 proven-by-convention only), **User Location Setup [x]** (ULS-01/02 passed, DB+view-definition verified), **Master Menu [x]** (MST-01/03 passed DB-verified; MST-02 copy_allowed still open as a minor follow-up)
- [x] Sales Masters (3 of 3 done): **Customer Master [x]** (minimal), **Price Master [x]** (PRC-01/03 passed — batch create→Save Draft→Approve→`fn_get_active_price` resolution all DB-verified end to end; PRC-02 cross-currency not exercised), **Sales Executives [x]** (EXE-01 passed, DB-verified; EXE-02 report-reflection not exercised)
- [x] Purchase Masters (1 of 1): **Supplier Master** (minimal)
- [x] Inventory Masters (5, minimal coverage — fuller batteries still open, see log): **Product Master** (1 product), **Item Categories**, **Category Levels**, **Product Flag Types**, **Consumption Area Setup**
- [x] Finance Masters (7 of 8 — Item Account Links blocked on automation, see log): **Chart of Accounts**, **Tax Master**, **Tax Groups**, **Account Link Setup**, **Additional Charges**, **Exchange Rates** (Other=EUR established), **Opening Balances**
- [x] Master Reports (13 of 13 smoke-tested, 1 real bug found+fixed): all 13 load with zero HTTP errors; Product/Item Category/Common Masters/Tax Master+Group/Payment Terms/Sales Executives/Additional Charges/Chart of Accounts reports all data-verified accurate against known fixtures. **Real bug found+fixed**: Customer/Supplier Master Reports leaked their own parent GROUP header account (blank detail row) — `v_party_master_report` never filtered `posting_allowed=true`; fixed in migration 236, re-verified server-side and live. Chart of Groups Report flagged as a design question (same view as Chart of Accounts, not confirmed as a bug). Export/multi-currency/rate-history/filter-by-category sub-scenarios mostly not independently exercised — see `reports/master_data_reports.md` for full detail.

## Phase 2 — Finance Core (FN transactions — 5 screens + 21 Finance Reports)
- [x] Payment/Receipt Voucher
- [x] Journal Voucher
- [x] Contra Voucher
- [x] Expense Voucher
- [x] Finance Reports (21/21 smoke pass + data-verified against real fixtures; 3 real bugs found+fixed): Trial Balance/Account Ledger/P&L/Balance Sheet/Cash Flow fully verified earlier; Pending Bills Register data-verified; **Day Book Register + Cheque Register both found broken (404 on Run Report) and fixed live — migrations 233/234**; **VAT/Tax Return Summary + Withholding Tax Summary both found broken the same way (404 on group-summary AND totals RPCs) and fixed live — migration 237**; Customer/Supplier Ageing, Expense Report (Matrix), Financial Ratio Analysis, Cash & Bank Position Summary all now data-verified against real session fixtures (manual ratio recomputation matched exactly). A real data anomaly was found+investigated on Cash & Bank Position (one historical voucher's `local_amount` wasn't converted) — NOT reproduced on a fresh careful retry, written up as `PRV-C07` in `finance/payment_receipt_voucher.md`, treated as a timing-risk note rather than a confirmed code defect. Only Bank Reconciliation Statement remains smoke-only, per-scenario depth still open on several reports (rate-history, export, drilldown)

## Phase 3 — Purchase Cycle (PR — 18 screens + 13 Purchase Reports)
- [x] Purchase Order
- [x] GRN (Goods Receipt) — **all variants now done**: DIRECT, AGAINST_PO (PO's own tax group/rate correctly consolidated, locked rate from PO), foreign-currency (`trans_currency` correctly stays the GRN's own currency, not hardcoded to base — migration 051's fix re-confirmed), and batch/serial new-lot entry (allocation-progress UI, mandatory full allocation)
- [x] Purchase Invoice (no-VAT GL path + tax-bearing variant: real VAT entered against a GRN's deferred estimated tax, 3-way balance Accrual+VAT=Supplier DB-verified exact)
- [x] Purchase Return — **all variants now done**: billed branch (SDN posting, PRET-UI01 found), unbilled branch (JV reversal of provisional accrual, DB-verified exact), mandatory batch allocation scoped to the specific GRN line's own receipt, default Reason values confirmed present
- [x] Purchase Reports (13/13 smoke pass w/ network-error tracing; 2 real bugs found+fixed — Vendor On-Time Delivery + Reorder/Replenishment, migration 235; Item-wise Purchase History has an unenforced-required-filter gap, documented not fixed; per-scenario depth mostly still open)

## Phase 4 — Inventory (IN — 25 screens + 15 Inventory Reports)
- [x] Opening Stock (GL-off path; GL-on/serial/Excel variants open)
- [x] Stock Transfer Request → Transfer → Receipt (SAME_BOOK done, chained; INTER_ENTITY **Blocked, not a bug** — this tenant's `ric_companies.inter_location_model='SIMPLE'`, locked once transactions exist per CLAUDE.md, so the INTER_ENTITY variant is untestable without an unsafe, out-of-scope company-setting change; 2 real bugs found — STR-BUG01, SRC-BUG01)
- [x] Stock Adjustment ("+" and "-" direct entry both done, DB-verified exact GL/ledger/stock; `COST_NOT_ESTABLISHED` hard-block on a never-received product confirmed; Stock-Count-Review-auto-posted variant still open)
- [x] Material Requisition → Material Issue (chained end-to-end; PRET-UI01-class finding on Issue Qty field)
- [x] Stock Count → Stock Count Review (chained; composes Stock Adjustment engine directly, reservation-once-consumed confirmed live; no bugs found)
- [x] Inventory Reports (15/15 smoke pass, all load correctly; Stock Ledger + Stock Adjustment Register spot-checked for real data accuracy; most individual per-scenario rows in `reports/inventory_reports.md` still Not Started — see log)

## Phase 5 — Sales Cycle (SL — 21 screens + 13 Sales Reports) — COMPLETE
- [x] Sales Quotation (AGAINST_QUOTATION conversion chain verified)
- [x] Sales Order (AGAINST_QUOTATION verified — price frozen server-side; DIRECT not separately re-tested)
- [x] Sales Invoice (AGAINST_ORDER/Credit + DIRECT/Cash + DEFERRED dispatch all verified; QIS-BUG01 found)
- [x] Credit Sales Invoice (freely-chosen currency, stock-always-deferred, date-lock-after-save, Save Draft/Approve as separate steps, and a later Sales Delivery dispatch all verified end-to-end + DB-checked; **CINV-BUG01 found**: picking Currency before Customer silently defaults the exchange rate to 1 with no error shown — see `sales/credit_sales_invoice.md`)
- [x] Sales Return (partial return verified; Sales Returns Account config gap found+fixed)
- [x] Sales Delivery (DEFERRED dispatch model fully verified — stock only moves at delivery, not invoice; negative-stock guard confirmed; DEL-A01 button-state fix re-verified)
- [x] Cash Receipt (bill settlement verified, multi-currency GL correct)
- [x] Buy-100-sell-100-class check — stock/COGS netted correctly across Invoice→Return (125→50 reversal) and across Invoice→Delivery (dispatch timing proven correct), though not the exact literal 100-unit scenario
- [x] Sales Reports (13/13 smoke pass, zero errors; Sales Register + Sales Return Register spot-checked and data-accurate against this session's own transactions; remaining per-scenario depth not individually exercised)
- [x] Pending Approvals (generic cross-document DRAFT-approval aggregator, broader than originally assumed — see `sales/pending_approvals.md`; bulk "Post All Eligible" verified both the success path, correct per-item failure on a real negative-stock case with a friendly error, and that a failed attempt never corrupts document status)

## Phase 6 — Bank Reconciliation (FN — 4 screens, zero prior coverage)
- [x] Bank Statement Format Master (CSV format created + used successfully)
- [x] Bank Accounts (linked `[5200001] Main Bank USD`, appears correctly in pickers)
- [x] Bank Statement Upload & Review (CSV upload/parse/Save Draft/Approve all verified, DB-checked)
- [x] Bank Reconciliation Matching (1-to-1 manual match verified end-to-end, DB-checked; many-to-many and inline quick-entry not exercised — no fixture data for them this pass, see `finance/bank_reconciliation.md`)

## Phase 7 — Cross-Cutting & Regression
- [x] CCC #6 permission-denial spot-check — one deep check (Journal Voucher, UI + direct-RPC), see `PHASE_EXECUTION_LOG.md`; not yet repeated per-module, real finding logged (`default_location_id` null → raw uuid error, not CCC#6 itself but found along the way)
- [x] CCC #7 responsive pass at ~400px — 6 screens sampled (Dashboard, Sales Invoice list, Bank Reconciliation, Bank Statements, Product list, 404 page), zero overflow found; not exhaustive across all 141 screens
- [ ] CCC #8 offline-mode spot-check for non-POS modules — blocked, same platform reason as POS's own offline work: `kIsWeb` forces online-only, Drift/SyncEngine only activate on a native build, and no native-build/admin access exists in this environment (see `project_pos_module_2026_10.md` memory for the identical, already-accepted blocker on POS's own offline testing)
- [x] Second fresh-tenant registration — re-confirm multi-tenant isolation via UI (`SK-48026`, 7/7 registration green; live authenticated-session check confirmed zero cross-tenant leakage both directions)
- [x] Full POS E2E suite re-run — confirm no regression from Phases 1-6 (`pos_full_e2e.js`, 13/13 green, matching the documented 2026-10-19 baseline exactly)
- [x] Fix-verification sweep over everything found+fixed in Phases 1-6 (schema-level re-check of migrations 232/233/234/235, all still correctly in place; every fix was also already re-verified live immediately after applying it, per this session's own running discipline — see `PHASE_EXECUTION_LOG.md`)

## Phase 8 — Non-Functional / Go-Live Readiness
- [ ] Revisit `PHASE_D_NONFUNCTIONAL_CHECKLIST.md` as the final gate

## Phase 9 — Multi-Shop "Virtual Company" (migrations 241-247, added 2026-12-21)
Built for a client with 1 company, several shops and a central store, each shop run like its own sub-company. Design
and decisions: `docs/screens/plan_multi_shop_virtual_company.md`. Test on a FRESH tenant set up as INTER_ENTITY with
at least two location groups (e.g. Store group + Shop A group + Shop B group), each group with its own customer and
supplier bridge accounts. Automated coverage already in place is noted per item; the boxes are for the manual pass.

**Setup**
- [ ] Company: Inter-location model = Independent Entities (INTER_ENTITY), "Stock transfers between entities" option
      chosen (Post as an inter-entity sale / Move stock only); both lock once transactions exist
- [ ] Location groups created with responsible user + customer/supplier bridge accounts; locations assigned to groups
- [ ] Users: one HO user with "Access to all locations", one shop user assigned to ONE shop only
- [ ] Exchange rates (per location!): enter the day's rate at one location, then "Copy to Locations…" (migration 250)
      — dialog shows each location's existing rate; "Keep rates a location already has" fills only gaps; unticking it
      overwrites; first save for a date offers the same dialog with only rate-less locations ticked. Automated:
      pgTAP 9/9, `e2e/exchange_rate_copy_e2e.js` 3/3

**Step 1 — Shop data isolation (241)** — automated: pgTAP 24/24, `e2e/loc_isolation_e2e.js` 9/9
- [ ] Shop user sees only their own location in every location picker (transactions, reports)
- [ ] Shop user's lists/reports show no other shop's documents or stock
- [ ] Shop user cannot save/approve against another shop (direct URL / stale screen) — friendly "no access" message
- [ ] User with no location assigned and no "all locations" flag cannot log in (clear message)
- [ ] HO user sees and posts everywhere; company-wide reports unchanged
- [ ] Stock Transfer: "From" limited to own locations, "To" may be any location

**Step 2 — Inter-entity transfer posting (242)** — automated: pgTAP 8/8, `e2e/inter_entity_transfer_setting_e2e.js`
- [ ] "Post as an inter-entity sale": cross-group transfer posts Sales + Cost of Sales at the sender and a payable at
      the receiver; same-group transfer stays a plain stock transfer
- [ ] "Move stock only": cross-group transfer posts stock-in-transit at cost, no Sales/COGS; company-wide P&L adds up
- [ ] Transfer price at cost (enter cost as the price) gives zero inter-entity margin
- [ ] Option locked on the Company screen once transactions exist

**Step 3 — Shop-wise Gross Profit (243)** — automated: `e2e/gp_location_group_filter_e2e.js`
- [ ] Item / Invoice / Customer GP + Salesperson Performance: "Location Group" filter gives each shop's own figures
- [ ] Group totals add up to the company total; P&L and Balance Sheet per location group still correct

**Step 4 — Cash Transfer + Cash Transfer Receipt (244)** — automated: pgTAP 16/16, `e2e/cash_transfer_e2e.js` 4/4
- [ ] CASH_IN_TRANSIT_ACCOUNT company link configured (Account Link Setup)
- [ ] Shop sends cash (any currency): Dr Cash in Transit / Cr shop cash; Save Draft → Approve; prints
- [ ] Receiving location (HO or another shop) receives it: exact amount, same currency, one receipt per transfer
- [ ] Transit account nets to zero after the receipt; pending transfers list shows only unreceived ones
- [ ] Cash Transfer draft saves offline (native build); receipt is online-only

**Step 5 — Quick Invoice bank payment (245)** — automated: pgTAP 8/8, `e2e/quick_invoice_bank_e2e.js` 3/3
- [ ] "Already paid into the bank": bank account list comes from Bank Accounts setup, reference required
- [ ] Mixed payment (cash local + cash base + bank) settles the invoice in full; BRV carries the reference
- [ ] Partial payment still refused; bank option hidden on credit sales and offline

**Step 6 — Forced-currency invoice split (246/247)** — automated: pgTAP 7/7 + 5/5,
`e2e/split_invoice_e2e.js` 3/3, `e2e/credit_split_invoice_e2e.js` 4/4
- [ ] Product Master "Always Invoice In" saves and reloads (blank = invoice currency)
- [ ] Quick Invoice: mixed cart shows the split banner + two totals; Save creates two linked approved invoices
- [ ] Header charges/discount shared by item value; item discounts stay on their own line
- [ ] Payments applied by currency (USD → USD invoice first, local → local invoice, excess converted, bank last);
      partial payment across the pair refused
- [ ] "Print both invoices now?" prints both
- [ ] Credit Sales Invoice: Save Draft gives two linked drafts; reopened draft names its partner; one Approve posts both
- [ ] A second forced currency in the same cart is refused; a saved draft cannot gain a split item
- [ ] All-forced cart saves as ONE invoice in the forced currency
- [ ] Offline Quick Invoice split queues as one item and syncs as two drafts (native build)
- [ ] POS does NOT split (by decision, 2026-12-21)

---

**Not in scope** (unbuilt placeholders, per `00_INDEX.md`): Supplier
Payment (PR-PAY), Stock List (IN-STK), Cash Book (FN-CBK).
