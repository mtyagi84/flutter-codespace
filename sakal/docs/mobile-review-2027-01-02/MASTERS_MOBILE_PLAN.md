# LiteLink ERP · Mobile design for Masters

**Proposal for owner and developer review · 2 January 2027 · main `db67631`**

[Try the phone designs](Masters-mobile.html) · [Finance review](FINANCE_REVIEW_db67631.md) · [Developer handoff](README.md)

## Recommendation

Start with **Suppliers and Common Masters**, then do **Products**. A supplier has the real complexity of ledger creation and credit settings, with the existing Customer screen available for comparison. A brand needs only a small editor. Together they establish how much interface a task deserves. Products will exercise both patterns plus units, identifier settings, tracking and media.

Keep the existing menu and permissions. People should still open a supplier from Purchase or Settings wherever their company exposes it. A grouped Masters view, if adopted, would be a filtered view of the same authorized routes. Avoid a second menu configuration. A transaction picker should only offer creation where the ERP already supports it and the user has permission. No change to invoice review, GRN order restrictions, desktop workflows, posting, synchronization or offline rights is part of this proposal.

## What was checked

The inventory links every screen to its Flutter implementation. I matched route declarations in [route_names.dart](../../lib/core/router/route_names.dart) to builders and touch registration in [app_router.dart](../../lib/core/router/app_router.dart#L304). I reviewed the screens, forms, related dialogs, configuration dependencies and test coverage in the checkout. The count includes adjacent setup tools so they do not disappear from planning.

| Area | Route screens | In the shared touch theme | Work for review or design |
| --- | ---: | ---: | ---: |
| Master feature | 18 | 2 | 16 |
| Setup and administration | 21 | 0 | 21 |
| Sales price list and entry | 2 | 2 | 0 |
| Inventory consumption areas | 1 | 1 | 0 |
| Finance bank accounts, statement formats and rates | 3 | 3 | 0 |
| POS administration and device setup | 2 | 0 | 2 |
| **Total** | **47** | **8** | **39** |

These are route screens, including list, entry, setup and utilities. There are fewer business masters. The eight already styled routes need regression checks. Some of the remaining 39 have adaptive lists or narrow-screen branches. They need a parity review before estimating effort. This is a source inventory and a proposed backlog. Physical acceptance is still open. The report viewer, ordinary transaction lists, sign-in and the separate Retail app are outside this inventory. Opening Stock remains under Inventory. Opening Balance is included because it lives under Master.

### Findings to settle before reusing the code

1. **Supplier accounting standard.** [Supplier creation](../../lib/features/master/presentation/screens/supplier_master_screen.dart#L419) obtains the selected accounting standard, but [the create payload](../../lib/features/master/presentation/screens/supplier_master_screen.dart#L473) always sends `OHADA`. [Customer](../../lib/features/master/presentation/screens/customer_master_screen.dart#L827) uses the selected value. Zambia and OHADA are both offered in setup. Check the request body for both companies and the stored result on a test backend. Treat a correction as an explicit functional fix, separate from layout changes.
2. **Product flag test.** [The model](../../lib/features/master/data/models/product_flag_type_model.dart#L70) has nine defaults including `is_age_restricted`, added by POS commit `872992c`. [The existing test](../../test/features/master/product_flag_type_model_test.dart#L94) expects eight. Verify the intended default keys and update the test to assert the set and defaults. Preserve the age flag. Drive the UI from the returned configuration, including additional flags.
3. **Product save has several stages.** [Product entry](../../lib/features/master/presentation/screens/product_entry_screen.dart#L351) creates an ID and saves product, UOM and media sequentially. Check what persists when the second or third step fails, including a repeated tap on Save. Keep the form and any confirmed identity. Never blindly create a second product. Verify partial-save behavior separately before describing recovery as guaranteed.
4. **Permissions and scope.** [ScreenPermissionMixin](../../lib/core/utils/screen_permission_mixin.dart#L36) defaults add and edit to true when a feature is missing. Resolve the actual feature owning each child form, check the permitted menu before offering deep links, and test missing as well as read-only roles. A visible control does not establish backend authorization. Resolve [Finance F1 and F2](FINANCE_REVIEW_db67631.md) before copying those flows.

### Product picker test and phone layout

Of 158 existing tests across Master, Setup and the three Price Master files, 157 passed. The flag count above was the one failure. The category test also printed a missed tap warning. [Its final assertion](../../test/features/master/product_entry_screen_test.dart#L335) can still find the label in the options overlay. In a separate run, asserting the selected category ID failed at the original tap position. With Roboto and the field positioned in view, selection passed at 390 × 844. At 320 × 844 and 1.4× text the [section heading Row](../../lib/features/master/presentation/screens/product_entry_screen.dart#L1866) overflowed by up to 44 logical pixels. Allow the title to wrap inside the remaining width. Retest by selecting and saving the actual category ID. This evidence concerns widget simulations.

### Common masters are data driven

[CommonMastersScreen](../../lib/features/master/presentation/screens/common_masters_screen.dart#L104) calls `getTypes()` and loads rows by the selected ID. The following 13 type keys occur in checked-in inserts into `rim_common_master_types`. The enabled list for a specific company must come from the repository at runtime.

| Seed migration | Type keys |
| --- | --- |
| 022 | BRAND, UNIT, ITEM_SIZE, COLOR |
| 031, 040 | DEPARTMENT, CONSUMPTION_AREA, PAYMENT_TERMS |
| 064, 076, 083 | PURCHASE_RETURN_REASON, STOCK_ADJUSTMENT_REASON, PRICE_BELOW_COST_REASON |
| 086, 094 | INCOTERM, CUSTOMER_CATEGORY, SUPPLIER_CATEGORY |

Treat the simple Payment Terms type and the scheduled Payment Terms editor as distinct paths until the consuming field is verified. Apply the same check to Consumption Area and its department and expense mapping. Preserve the source IDs and existing query filters. Never merge records by display text.

## How the phone should work

- **Find first.** One pine header with the current screen name, then a full-width search and filter action. Keep the keyboard closed until requested. Show the active filters and a clear action. Return to the same tab, scroll position and edited row. Prefer the actual loaded count over an invented catalog total.
- **Read a record in two rows.** The first row uses available width for the name and a compact state on the right. The second carries code and one useful attribute, such as unit or currency. An optional third row carries contact, path or an exception. Omit absent attributes. Allow long names to wrap and make the full value available on open. Keep currency values and unit quantities legible.
- **Edit according to complexity.** A short lookup opens in a bottom sheet. A supplier opens a full page. Categories and accounts open one branch at a time with a breadcrumb and search across paths. Mappings show one scope and one target at a time. Imports show a summary and an error queue instead of shrinking a spreadsheet.
- **Match the cost of a mistake.** Simple master edits get one Save. Keep the action visible above safe areas and make it yield when the keyboard covers the form. Show a change summary for sensitive operations such as switching scope, replacing records, granting all permissions, locking a period or changing posting links. Preserve existing confirmation, approval and lock requirements.
- **Handle failure in place.** Expand the first invalid section and bring the field into view. Keep the entered values on server failure. Show the reason beside the affected field and a visible retry action. On context changes block saving stale data until the latest load succeeds. Show a discard decision for dirty forms. Keep unavailable fields visible with the reason when useful.
- **Use the ERP components.** Start with [MobileDocumentTheme](../../lib/core/theme/mobile_document_theme.dart), [document widgets](../../lib/core/widgets/mobile_document_widgets.dart), [list](../../lib/core/widgets/mobile_document_list.dart), [picker](../../lib/core/widgets/mobile_document_picker.dart) and [responsive rules](../../lib/core/utils/responsive.dart). Reuse data providers, parsers and validation. Extract small named Flutter widgets for register, record, sections and actions where shared. Avoid a universal schema-driven editor.
- **Layout contract.** Use the existing mobile palette, typography and 4-unit spacing scale. Aim for 20 logical pixels at the edges, 12 for control radius, 16 for cards, 24 for sheets and 48 minimum tap targets. Pair only two short inputs. Stack for larger text. Phone rotation keeps touch controls. Tablets keep touch controls and may use a split list and detail when space permits. Keep laptop and desktop unchanged, including dialogs.

## First two deliveries

**Pilot A · Supplier.** Start from [Customer phone](../../lib/features/master/presentation/screens/customer_master_phone.dart) and the current Supplier payload. Search name, code, phone or contact. Put name, parent group and ledger currency first. Keep code generation with the ERP. Provide separate contact and address, tax and category, and credit sections with useful summaries. A posted ledger shows the locked currency and reason. Do not expose Customer delivery addresses or customer-only controls on Supplier. Confirm that the same party reopens from the Purchase picker after save and refresh, with the expected company and currency.

**Pilot B · Common Masters.** Select a type and search its records. Tap a record or Add brand to open the same sheet. Validate description, short name, order and status through the existing logic. Save once and return to the filtered list. Test no assigned types, inactive records, rapid type changes, duplicate names and denied edits. A missing type should produce an actionable setup message for the user.

**Product follow-up.** Complete category levels, categories and flag editors alongside Product list and entry. Keep all ten areas from [the existing form](../../lib/features/master/presentation/screens/product_entry_screen.dart#L625). Group them into essentials, codes and classification, units and tracking, cost and tax, dimensions, packs, flags and images. Keep code and name, required category levels and base unit within quick reach. Show optional summaries rather than empty sections.

| Company configuration | Search and entry proposal |
| --- | --- |
| Both off | Always allow manual product code and name lookup. Hide scanner and part-number actions. |
| Part number only | Add part-number search and field. Keep manual lookup. |
| Barcode only | Add optional single camera scan and typed or external barcode input. Keep manual lookup. |
| Both on | Show both supported paths. Disambiguate code, part and pack matches before choosing. |

The existing list advertises code and name. Additional search paths and a camera action here are proposals. Check [the shared picker](../../lib/core/widgets/mobile_product_picker.dart) and [scanner](../../lib/core/widgets/mobile_product_scanner.dart) for lookup coverage, source restrictions, exact matches, leading zeros and cancellation. Scanning into an editor should populate only the intended writable field. A directory scan should open the matching product or ask which pack. Never add a transaction line, silently create a record or unlock an existing barcode. Verify pack barcode visibility independently in the existing [pack editor](../../lib/features/master/presentation/screens/product_entry_screen.dart#L1649). Keep tracking modes None, Batch, Serial and Batch with expiry independent of both switches. Test the base-unit lock, conversion, forced invoice currency, cost visibility and media retries. No new rule to auto-generate or require barcodes is proposed.

## Route-by-route plan

Each link goes to the existing implementation. Wave numbers indicate the recommended design sequence. An existing dependency can still be selected before its own screen receives the new design. For a fresh company, complete its prerequisite business setup in the existing supported order.

### 0 · Retest the eight current touch routes

| Current screen and route | Proposed pattern | Preserve and test |
| --- | --- | --- |
| [Customers](../../lib/features/master/presentation/screens/customer_master_screen.dart) <br> `/master/customers` | Directory | Use the current phone list and form as the party reference. Check delivery locations, defaults, credit blocks, category, tax ID and locked currency. |
| [Sales executives](../../lib/features/master/presentation/screens/sales_executive_master_screen.dart) <br> `/sales/sales-executives` | Directory | Keep employee code distinct from name. Check optional system user, phone and inactive state. |
| [Price batches](../../lib/features/sales/presentation/screens/price_master_list_screen.dart) <br> `/sales/price-master` | Register | Preserve dates, customer or generic scope, status and location. Check draft reopen and allowed actions. |
| [Price batch entry](../../lib/features/sales/presentation/screens/price_master_entry_screen.dart) <br> `/sales/price-master-entry` | Document | Keep UOM, effective date, currency, cost visibility, margin, customer, scanner flags, below-cost reasons and approval. Recheck lookup after a product change. |
| [Department consumption areas](../../lib/features/inventory/presentation/screens/department_consumption_area_screen.dart) <br> `/inventory/department-consumption-areas` | Mapping | Select department, edit area and expense ledger per row. Test discard when switching department and restrict accounts. |
| [Bank accounts](../../lib/features/finance/presentation/screens/bank_accounts_screen.dart) <br> `/finance/bank-accounts` | Directory | Keep the ledger picker, bank identity and default format. Separate deactivate from edit. Check duplicate and network errors inside the open editor. |
| [Statement formats](../../lib/features/finance/presentation/screens/bank_statement_format_screen.dart) <br> `/finance/bank-statement-formats` | Mapping | Keep file type and column mapping together. Validate PDF columns and preserve mappings when correcting errors. |
| [Exchange rates](../../lib/features/finance/presentation/screens/exchange_rate_screen.dart) <br> `/finance/exchange-rates` | Dated form | Resolve Finance F1 before using this screen as a pattern. Location and date must match the successfully loaded values. Test copy and permission combinations. |

### 1 · Prove the two reusable editors

| Current screen and route | Proposed pattern | Preserve and test |
| --- | --- | --- |
| [Suppliers](../../lib/features/master/presentation/screens/supplier_master_screen.dart) <br> `/master/suppliers` | Directory | First build. Preserve generated ledger code, parent, currency lock, category, address, contact, tax, credit and active status. Test Zambia and OHADA create requests. |
| [Common masters](../../lib/features/master/presentation/screens/common_masters_screen.dart) <br> `/master/common-masters` | Quick editor | Pick type before search. Show type in Add. Keep description, short name, sort order and active state. Test a type change with pending edits and slow search. |

### 2 · Products and configuration

| Current screen and route | Proposed pattern | Preserve and test |
| --- | --- | --- |
| [Category levels](../../lib/features/setup/presentation/screens/category_levels_screen.dart) <br> `/setup/category-levels` | Ordered list | Preserve sequence and mandatory-on-product flag. Check deletion of a level already in use. |
| [Item categories](../../lib/features/master/presentation/screens/item_categories_screen.dart) <br> `/master/item-categories` | Tree | Show the current parent and path. Add within a branch. Confirm separately before applying changes to children. Keep inactive state visible. |
| [Product flag types](../../lib/features/setup/presentation/screens/product_flag_types_screen.dart) <br> `/setup/product-flag-types` | Quick editor | Keep key, label, default, description and order. Preview the impact of Load defaults. Resolve the eight-versus-nine test before rollout. |
| [Products](../../lib/features/master/presentation/screens/product_list_screen.dart) <br> `/master/products` | Directory | Search code and name. Preserve type filters, loading more and selection on return. Pilot conditional part and barcode lookup with exact UOM handling. |
| [Product editor](../../lib/features/master/presentation/screens/product_entry_screen.dart) <br> `/master/product-entry` | Sectioned form | Make identity and base UOM immediately visible. Keep all ten existing sections reachable, tracking independent of identifiers, used units locked and scanner access conditional. |

### 3 · Ledgers, tax and posting setup

| Current screen and route | Proposed pattern | Preserve and test |
| --- | --- | --- |
| [Accounting setup](../../lib/features/setup/presentation/screens/accounting_setup_screen.dart) <br> `/setup/accounting` | Guarded setup | Show the current standard, a summary before seeding and the read-only reason afterward. No shortcut around the seed lock. |
| [Chart of accounts](../../lib/features/master/presentation/screens/chart_of_accounts_screen.dart) <br> `/master/accounts` | Tree | Distinguish group from posting ledger. Keep parent, nature, party details, default tax, fixed accounts, currency lock and permitted imports. |
| [Taxes](../../lib/features/master/presentation/screens/tax_master_screen.dart) <br> `/master/tax-master` | Dated form | Keep percentage or fixed method, scope, compound, inclusive and reverse-charge choices, posting ledgers and dated rates. Check a changed rate on both sides of its effective date. |
| [Tax groups](../../lib/features/master/presentation/screens/tax_groups_screen.dart) <br> `/master/tax-groups` | Ordered list | Group code, scope and active state above the tax members. Search members, preserve order and check duplicates. |
| [Additional charges](../../lib/features/master/presentation/screens/additional_charges_screen.dart) <br> `/master/additional-charges` | Quick editor | Keep sales, purchase or both, rebate versus addition, default GL and tax settings. Verify both signs with a sample line. |
| [Payment terms](../../lib/features/master/presentation/screens/payment_terms_screen.dart) <br> `/master/payment-terms` | Ordered list | Keep the printable description and due schedule. Show the running percentage for all-percent terms. Check due days, end of month, mixed lines and totals. |
| [Account link setup](../../lib/features/master/presentation/screens/account_link_setup_screen.dart) <br> `/master/account-link-setup` | Mapping | Keep the list of posting purposes. One purpose opens its own configuration. Show current scope before changing it. |
| [Configure links](../../lib/features/master/presentation/screens/account_link_configure_screen.dart) <br> `/master/account-link-configure` | Mapping | Company, category, location and item scopes need different pickers. Show the number of defaults a scope change will remove before confirming. |
| [Item account links](../../lib/features/master/presentation/screens/item_account_links_screen.dart) <br> `/master/item-account-links` | Mapping | Search products and filter by category. Show unconfigured links and edit accounts by purpose for the selected item. Verify the effective assignment after reopening. |

### 4 · Business and location references

| Current screen and route | Proposed pattern | Preserve and test |
| --- | --- | --- |
| [Currencies](../../lib/features/setup/presentation/screens/currencies_screen.dart) <br> `/setup/currencies` | Reference | Search code and name. Keep activation and active-only filter. Preserve the existing catalog without inventing a currency creation flow. |
| [Countries](../../lib/features/setup/presentation/screens/countries_screen.dart) <br> `/setup/countries` | Reference | Search name and two- or three-letter code. Preserve activation and filter behavior. |
| [Divisions](../../lib/features/setup/presentation/screens/divisions_screen.dart) <br> `/setup/divisions` | Directory | Keep country context and distinguish standard records from custom ones. Only expose supported edits to code, type and name. |
| [Cities](../../lib/features/setup/presentation/screens/cities_screen.dart) <br> `/setup/cities` | Directory | Country first, then optional division. Clear incompatible choices when country changes. Preserve active state and deletion checks. |
| [Company](../../lib/features/setup/presentation/screens/company_screen.dart) <br> `/setup/company` | Guarded setup | Split identity, contacts, tax, coding, inter-location model, quantity and number formatting, decimal settings and invoice defaults. Preserve first-use warnings and locks. |
| [Location groups](../../lib/features/setup/presentation/screens/location_groups_screen.dart) <br> `/setup/location-groups` | Directory | Keep responsible user and separate receivable and payable ledgers. Confirm state changes explicitly. |
| [Locations](../../lib/features/setup/presentation/screens/locations_screen.dart) <br> `/setup/locations` | Directory | Show group and type on each card. Full editor for user, address, contact and registration. Check the dependency on company and location group. |
| [Quick Invoice setup](../../lib/features/setup/presentation/screens/quick_invoice_setup_screen.dart) <br> `/setup/quick-invoice-setup` | Mapping | Show user and location above the default cash customer, local and base accounts and optional salesperson. Test account currency and changing user mid-edit. |

### 5 · Access, controls and POS

| Current screen and route | Proposed pattern | Preserve and test |
| --- | --- | --- |
| [Users](../../lib/features/setup/presentation/screens/users_screen.dart) <br> `/setup/users` | Directory | Separate profile, language and theme, access and default location. Protect credential reset and deletion with distinct confirmation flows. |
| [User location access](../../lib/features/setup/presentation/screens/user_location_access_screen.dart) <br> `/setup/user-location-access` | Mapping | One user per screen. Filter locations, show selected count, keep hidden selections and verify all-location rules. |
| [User permissions](../../lib/features/setup/presentation/screens/permissions_screen.dart) <br> `/setup/permissions` | Mapping | Drill from user to module and feature. Preserve distinct operation permissions and sales overrides. Review copy, grant all and revoke all, then reload effective rights. |
| [Master menu](../../lib/features/setup/presentation/screens/master_menu_screen.dart) <br> `/setup/master-menu` | Tree | Module, group and feature hierarchy. Show exact code and route on edit. Preserve ordering and allowed operation flags. Treat as administration. |
| [Period close](../../lib/features/setup/presentation/screens/period_close_screen.dart) <br> `/setup/period-close` | Guarded setup | Show company, interval and state. Separate lock and reopen with a required reason. Verify history. |
| [Backdated entry](../../lib/features/setup/presentation/screens/backdated_entry_control_screen.dart) <br> `/setup/backdated-entry-control` | Guarded setup | Keep each existing control, distinguish zero from unlimited days and summarize changed limits before save. |
| [Offline settings](../../lib/features/setup/presentation/screens/offline_settings_screen.dart) <br> `/setup/offline-settings` | Device | Keep this device’s enablement, refresh and progress. Distinguish cached availability from successful synchronization. |
| [Application logs](../../lib/features/setup/presentation/screens/log_viewer_screen.dart) <br> `/setup/app-logs` | Device | Readable event detail and deliberate copy. Keep support data out of the master search. Avoid automatic sharing. |
| [POS administration](../../lib/features/pos/presentation/screens/pos_setup_screen.dart) <br> `/pos/admin` | Sections | Cover all six tabs. Separate terminal and printer setup, device binding and block, user access and PIN, schemes, loyalty and bundles. Verify each subeditor and role. |
| [Till setup](../../lib/features/pos/presentation/screens/pos_device_setup_screen.dart) <br> `/pos/device-setup` | Device | Preserve the standalone sign-in, store, existing or new terminal and exit flow. Verify binding on test hardware. |

### 6 · Imports, openings and print tools

| Current screen and route | Proposed pattern | Preserve and test |
| --- | --- | --- |
| [Product upload](../../lib/features/master/presentation/screens/bulk_upload_products_screen.dart) <br> `/master/bulk-upload-products` | Import | Template, file or manual rows, validation and error list. Make replacement and deletion separate explicit decisions. Test skipped rows, unknown tax groups and partial failure. |
| [Account import](../../lib/features/master/presentation/screens/coa_import_screen.dart) <br> `/master/coa-import` | Import | Preserve parent and group resolution, party details, manual correction, template, upload and final confirmation. Verify hierarchy after import. |
| [Opening balances](../../lib/features/master/presentation/screens/opening_balance_entry_screen.dart) <br> `/master/opening-balances` | Document | Keep year and location group pinned. Only the earliest year is editable with permission. Preserve bill references, currency amounts, manual lines and Excel. |
| [Print templates](../../lib/features/setup/presentation/screens/print_template_list_screen.dart) <br> `/setup/print-templates` | Register | Filter by document and preserve existing template actions. Keep preview and design distinct. |
| [Print template designer](../../lib/features/setup/presentation/screens/print_template_designer_screen.dart) <br> `/setup/print-templates/designer` | Canvas | Propose a paper preview and selected-row inspector. Test order, sizing, text, watermarks and output parity. Keep the existing full canvas reachable until mobile editing is proven. |

## Handoff and acceptance

1. **Establish a baseline.** For each route, capture current desktop actions, modal dialogs, required fields, permission source, offline behavior and a synthetic successful request. Confirm the record's company, location and current permissions. For unauthorized and offline users, verify the same restrictions at every entry point.
2. **Build one complete flow at a time.** Add only that route to the existing shared touch registration. Keep the current screen as state owner. Use the same repository, validations and request fields. Include add, edit, search, inactive, delete or deactivate where supported, error recovery, dependent pickers and return to the original list.
3. **Prove parity before repeating.** Compare request bodies with desktop for the same valid example, excluding generated identifiers and timestamps. Verify no new fields, missing children or accidental changes to hidden options. Test denial, duplicate and interrupted save, stale responses, switching company or user and rapid taps. A denied save must never show success.
4. **Use realistic sizes.** Simulate 320 × 640, 390 × 844, 844 × 390, landscape with keyboard, 1280 × 850 touch and 1440 × 900 desktop. Repeat at 1.4× text. Check long names, large currency values, zero results, loading, pagination, full keyboard focus, safe areas, nested sheets and in-place errors. Confirm actual selected IDs and saved payloads, beyond visible labels.
5. **Physical QA per delivery.** On an approved test build verify Android touch and scanner, iPhone Safari rotation and keyboard, and tablet with keyboard attached. Check laptop parity, role boundaries and a non-production round-trip. Record commit, device, configuration, pass or fail, and any reproduction steps. Do not use real customer details in evidence.

**Recommended review order.** Review Supplier and Common Masters with the owner first. Then validate Product with both identifiers off, each alone and both on. Once these are accepted, split the remaining work by the waves above. One developer should own shared navigation and theme changes while screen owners work in separate files. Recheck GitHub before starting each handoff. No implementation, release or database change is authorized by this design document.
