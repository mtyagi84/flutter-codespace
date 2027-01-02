import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../theme/mobile_document_theme.dart';
import '../../features/auth/presentation/screens/change_password_screen.dart';
import '../../features/auth/presentation/screens/landing_screen.dart';
import '../../features/auth/presentation/screens/login_screen.dart';
import '../../features/auth/presentation/screens/register_screen.dart';
import '../../features/auth/presentation/screens/sync_screen.dart';
import '../../features/dashboard/presentation/screens/dashboard_screen.dart';
import '../reporting/sakal_report_screen.dart';
import '../../features/setup/presentation/screens/company_screen.dart';
import '../../features/setup/presentation/screens/cities_screen.dart';
import '../../features/setup/presentation/screens/countries_screen.dart';
import '../../features/setup/presentation/screens/currencies_screen.dart';
import '../../features/setup/presentation/screens/divisions_screen.dart';
import '../../features/setup/presentation/screens/locations_screen.dart';
import '../../features/setup/presentation/screens/location_groups_screen.dart';
import '../../features/setup/presentation/screens/master_menu_screen.dart';
import '../../features/setup/presentation/screens/permissions_screen.dart';
import '../../features/setup/presentation/screens/quick_invoice_setup_screen.dart';
import '../../features/setup/presentation/screens/offline_settings_screen.dart';
import '../../features/setup/presentation/screens/log_viewer_screen.dart';
import '../../features/setup/presentation/screens/users_screen.dart';
import '../../features/setup/presentation/screens/user_location_access_screen.dart';
import '../../features/setup/presentation/screens/accounting_setup_screen.dart';
import '../../features/setup/presentation/screens/period_close_screen.dart';
import '../../features/setup/presentation/screens/backdated_entry_control_screen.dart';
import '../../features/setup/presentation/screens/print_template_list_screen.dart';
import '../../features/setup/presentation/screens/print_template_designer_screen.dart';
import '../../features/master/presentation/screens/chart_of_accounts_screen.dart';
import '../../features/master/presentation/screens/coa_import_screen.dart';
import '../../features/master/presentation/screens/common_masters_screen.dart';
import '../../features/master/presentation/screens/customer_master_screen.dart';
import '../../features/master/presentation/screens/item_categories_screen.dart';
import '../../features/master/presentation/screens/supplier_master_screen.dart';
import '../../features/master/presentation/screens/tax_master_screen.dart';
import '../../features/master/presentation/screens/tax_groups_screen.dart';
import '../../features/master/presentation/screens/additional_charges_screen.dart';
import '../../features/master/presentation/screens/payment_terms_screen.dart';
import '../../features/master/presentation/screens/account_link_setup_screen.dart';
import '../../features/master/presentation/screens/account_link_configure_screen.dart';
import '../../features/master/presentation/screens/item_account_links_screen.dart';
import '../../features/master/presentation/screens/opening_balance_entry_screen.dart';
import '../../features/master/presentation/screens/bulk_upload_products_screen.dart';
import '../../features/inventory/presentation/screens/department_consumption_area_screen.dart';
import '../../features/inventory/presentation/screens/material_requisition_list_screen.dart';
import '../../features/inventory/presentation/screens/material_requisition_entry_screen.dart';
import '../../features/inventory/presentation/screens/material_issue_list_screen.dart';
import '../../features/inventory/presentation/screens/material_issue_entry_screen.dart';
import '../../features/inventory/presentation/screens/stock_adjustment_list_screen.dart';
import '../../features/inventory/presentation/screens/stock_adjustment_entry_screen.dart';
import '../../features/inventory/presentation/screens/stock_transfer_request_list_screen.dart';
import '../../features/inventory/presentation/screens/stock_transfer_request_entry_screen.dart';
import '../../features/inventory/presentation/screens/stock_transfer_list_screen.dart';
import '../../features/inventory/presentation/screens/stock_transfer_entry_screen.dart';
import '../../features/inventory/presentation/screens/stock_receipt_list_screen.dart';
import '../../features/inventory/presentation/screens/stock_receipt_entry_screen.dart';
import '../../features/inventory/presentation/screens/opening_stock_list_screen.dart';
import '../../features/inventory/presentation/screens/opening_stock_entry_screen.dart';
import '../../features/inventory/presentation/screens/stock_count_list_screen.dart';
import '../../features/inventory/presentation/screens/stock_count_entry_screen.dart';
import '../../features/inventory/presentation/screens/stock_count_review_list_screen.dart';
import '../../features/inventory/presentation/screens/stock_count_review_entry_screen.dart';
import '../../features/sales/presentation/screens/sales_quotation_list_screen.dart';
import '../../features/sales/presentation/screens/sales_quotation_entry_screen.dart';
import '../../features/sales/presentation/screens/price_master_list_screen.dart';
import '../../features/master/presentation/screens/sales_executive_master_screen.dart';
import '../../features/sales/presentation/screens/price_master_entry_screen.dart';
import '../../features/sales/presentation/screens/sales_order_list_screen.dart';
import '../../features/sales/presentation/screens/sales_order_entry_screen.dart';
import '../../features/sales/presentation/screens/sales_invoice_list_screen.dart';
import '../../features/sales/presentation/screens/sales_invoice_entry_screen.dart';
import '../../features/sales/presentation/screens/credit_sales_invoice_list_screen.dart';
import '../../features/sales/presentation/screens/credit_sales_invoice_entry_screen.dart';
import '../../features/sales/presentation/screens/sales_pending_approvals_screen.dart';
import '../../features/sales/presentation/screens/sales_return_list_screen.dart';
import '../../features/sales/presentation/screens/sales_return_entry_screen.dart';
import '../../features/sales/presentation/screens/sales_delivery_list_screen.dart';
import '../../features/sales/presentation/screens/sales_delivery_entry_screen.dart';
import '../../features/sales/presentation/screens/cash_receipt_list_screen.dart';
import '../../features/sales/presentation/screens/cash_receipt_entry_screen.dart';
import '../../features/purchase/presentation/screens/purchase_order_list_screen.dart';
import '../../features/purchase/presentation/screens/purchase_order_entry_screen.dart';
import '../../features/purchase/presentation/screens/grn_list_screen.dart';
import '../../features/purchase/presentation/screens/grn_entry_screen.dart';
import '../../features/purchase/presentation/screens/purchase_invoice_list_screen.dart';
import '../../features/purchase/presentation/screens/purchase_invoice_entry_screen.dart';
import '../../features/purchase/presentation/screens/purchase_return_list_screen.dart';
import '../../features/purchase/presentation/screens/purchase_return_entry_screen.dart';
import '../../features/master/presentation/screens/product_list_screen.dart';
import '../../features/master/presentation/screens/product_entry_screen.dart';
import '../../features/setup/presentation/screens/category_levels_screen.dart';
import '../../features/setup/presentation/screens/product_flag_types_screen.dart';
import '../../features/finance/presentation/screens/exchange_rate_screen.dart';
import '../../features/finance/presentation/screens/finance_voucher_entry_screen.dart';
import '../../features/finance/presentation/screens/finance_voucher_list_screen.dart';
import '../../features/finance/presentation/screens/journal_voucher_entry_screen.dart';
import '../../features/finance/presentation/screens/journal_voucher_list_screen.dart';
import '../../features/finance/presentation/screens/contra_voucher_entry_screen.dart';
import '../../features/finance/presentation/screens/contra_voucher_list_screen.dart';
import '../../features/finance/presentation/screens/expense_voucher_entry_screen.dart';
import '../../features/finance/presentation/screens/expense_voucher_list_screen.dart';
import '../../features/finance/presentation/screens/cash_transfer_entry_screen.dart';
import '../../features/finance/presentation/screens/cash_transfer_list_screen.dart';
import '../../features/finance/presentation/screens/cash_transfer_receipt_entry_screen.dart';
import '../../features/finance/presentation/screens/cash_transfer_receipt_list_screen.dart';
import '../../features/finance/presentation/screens/bank_statement_format_screen.dart';
import '../../features/finance/presentation/screens/bank_accounts_screen.dart';
import '../../features/finance/presentation/screens/bank_statement_list_screen.dart';
import '../../features/finance/presentation/screens/bank_statement_entry_screen.dart';
import '../../features/finance/presentation/screens/bank_reconciliation_matching_screen.dart';
import '../layout/app_shell.dart';
import '../utils/responsive.dart';
import '../layout/group_landing_screen.dart';
import '../layout/module_landing_screen.dart';
import '../providers/session_provider.dart';
import '../layout/screen_header.dart' show routeObserver;
import '../services/local_storage.dart';
import 'route_names.dart';
import '../../features/pos/presentation/screens/pos_device_setup_screen.dart';
import '../../features/pos/presentation/screens/pos_pin_login_screen.dart';
import '../../features/pos/presentation/screens/pos_new_sale_screen.dart';
import '../../features/pos/presentation/screens/pos_hold_sales_screen.dart';
import '../../features/pos/presentation/screens/pos_price_check_screen.dart';
import '../../features/pos/presentation/screens/pos_return_screen.dart';
import '../../features/pos/presentation/screens/pos_manager_review_screen.dart';
import '../../features/pos/presentation/screens/pos_reports_screen.dart';
import '../../features/pos/presentation/screens/pos_setup_screen.dart';
import '../../features/pos/presentation/screens/pos_shift_screen.dart';

// Mirrors sessionProvider state so GoRouter can listen and re-evaluate redirects
// whenever the user logs in, logs out, or the session is restored on page refresh.
final sessionNotifier = ValueNotifier<UserSession?>(null);

// Real race found live 2026-10-15: LoginScreen used to call an explicit
// context.go() override (to /setup/company on first login, or /sync when
// offline docs are pending) right after assigning sessionProvider's state.
// That lost the race against THIS redirect callback's own default
// session!=null -> /dashboard behavior every time — ref.listen(sessionProvider)
// in app.dart fires synchronously within the same call stack as the state
// assignment, so sessionNotifier.value is updated (and this redirect
// re-evaluated, navigating to /dashboard and disposing LoginScreen) before
// LoginScreen's own deferred context.go() ever got a chance to run against
// a State that was already unmounted. Fix: the override decision now lives
// HERE, inside the one redirect pass that actually decides the post-login
// destination, instead of as a second navigation call racing against it.
// LoginScreen calls setPendingPostLoginRoute(...) BEFORE assigning
// sessionProvider's state; this redirect consumes (and clears) it the one
// time it next evaluates /login or /landing with a non-null session.
String? _pendingPostLoginRoute;
bool _pendingFirstLoginFlag = false;

void setPendingPostLoginRoute(String route, {bool firstLogin = false}) {
  _pendingPostLoginRoute = route;
  _pendingFirstLoginFlag = firstLogin;
}

/// Consumed once by CompanyScreen's own GoRoute builder — true only on the
/// one build that follows a first-login override, false on every other
/// navigation to this route (including a user manually revisiting it later).
bool consumeFirstLoginFlag() {
  final v = _pendingFirstLoginFlag;
  _pendingFirstLoginFlag = false;
  return v;
}

// Explicit, stable identities for the root Navigator and each nested
// ShellRoute's own Navigator. Without these, go_router can end up
// ambiguous about a nested Navigator's identity across a route-table
// swap as dramatic as a full logout->login cycle (tear down the entire
// authenticated shell, show /login, then rebuild the shell again) —
// reproduced live as a "Duplicate GlobalKey"/Element-reactivation crash
// on relogin. A prior fix (removing a redundant explicit context.go()
// that raced against this redirect callback) was a real, separate bug
// but did not resolve this — stable navigatorKeys are the documented
// mitigation for this class of nested-ShellRoute bug.
final _rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');
final _outerShellNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'outerShell-selectionArea');
final _appShellNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'appShell-authenticated');

final appRouter = GoRouter(
  navigatorKey: _rootNavigatorKey,
  initialLocation: RouteNames.landing,
  refreshListenable: sessionNotifier,
  debugLogDiagnostics: true,
  // Lets ScreenHeaderMixin (screen_header.dart) know when a screen becomes
  // visible again after a pushed screen on top of it is popped, so it can
  // re-post its own title instead of leaving the popped screen's title
  // stuck in the shared TopBar. GoRouter's own constructor param for this
  // is `observers`, not Flutter's Navigator-widget-style
  // `navigatorObservers` — verified against the pinned go_router-14.8.1
  // source after flutter analyze caught the first (wrong) name.
  observers: [routeObserver],
  redirect: (context, state) {
    final loc       = state.matchedLocation;
    final hasClient = LocalStorage.clientNo != null;
    final session   = sessionNotifier.value;

    // Always allow registration and sync routes regardless of auth state.
    if (loc == RouteNames.register) return null;
    if (loc == RouteNames.sync)     return null;

    // POS is a separate, chrome-less surface with its own PIN-based sign-in
    // (see docs/pos/06_access_security.md §4) — it must never be pulled into
    // the regular username/password redirect below.
    if (loc == RouteNames.posDeviceSetup || loc == RouteNames.posLogin) {
      return null; // always reachable, with or without a session — see note above
    }

    // Real bug found live 2026-10-11, via a genuinely fresh browser/till
    // that had only ever done PIN login, never a regular back-office
    // login: every OTHER POS route (New Sale, Shift, Reports, ...) fell
    // through to the `!hasClient` check below, which reads
    // `LocalStorage.clientNo` — a back-office-only value PosPinLoginScreen
    // never sets (`UserSession.clientNo` is hardcoded `''` there, "the
    // till never types/shows a Client No. at all"). A successful PIN
    // login would set a real `session`, call `context.go(posSale)`, and
    // then get immediately bounced straight back to the landing page by
    // this very check — making POS completely unusable past the PIN
    // screen on any till whose browser never separately did a back-office
    // login. Any POS route's own access requirement is simply "is there a
    // session" (set by either PosPinLoginScreen or the regular
    // LoginScreen — a back-office user can legitimately reach POS too,
    // per the comment below) — it must never be routed through the
    // back-office-specific `hasClient` check at all.
    if (loc.startsWith('/pos/')) {
      return session == null ? RouteNames.posLogin : null;
    }

    // No cached client → allow landing and login (login screen shows Client ID field).
    // Blocks everything else until the user either registers or signs in.
    if (!hasClient) {
      if (loc == RouteNames.landing || loc == RouteNames.login) return null;
      return RouteNames.landing;
    }

    // Client registered but not logged in → force login.
    if (session == null) {
      return loc == RouteNames.login ? null : RouteNames.login;
    }

    // Logged in — don't let them land on login/landing again.
    if (loc == RouteNames.login || loc == RouteNames.landing) {
      final override = _pendingPostLoginRoute;
      if (override != null) {
        _pendingPostLoginRoute = null;
        return override;
      }
      return RouteNames.dashboard;
    }

    return null;
  },
  routes: [
    // Outer shell — only purpose is SelectionArea for app-wide text selection.
    // Must be inside a route (i.e., inside the Navigator) so that the Overlay
    // ancestor required by SelectionArea already exists.
    ShellRoute(
      navigatorKey: _outerShellNavigatorKey,
      builder: (context, state, child) => SelectionArea(child: child),
      routes: [

    // Public routes
    GoRoute(path: RouteNames.landing, builder: (c, s) =>
        const TouchLayoutScope(enabled: true, child: LandingScreen())),
    GoRoute(path: RouteNames.login, builder: (c, s) =>
        const TouchLayoutScope(enabled: true, child: LoginScreen())),
    GoRoute(path: RouteNames.register, builder: (c, s) =>
        const TouchLayoutScope(enabled: true, child: RegisterScreen())),
    GoRoute(path: RouteNames.sync, builder: (c, s) =>
        const TouchLayoutScope(enabled: true, child: SyncScreen())),

    // Point of Sale — deliberately OUTSIDE the AppShell ShellRoute below:
    // a till has no sidebar/topbar, only its own full-screen Scaffolds. See
    // sakal/docs/pos/ for the design; screens are added one phase at a time
    // per docs/pos/10_phase_plan.md's recommended build order.
    GoRoute(path: RouteNames.posDeviceSetup, builder: (c, s) => const PosDeviceSetupScreen()),
    GoRoute(path: RouteNames.posLogin,       builder: (c, s) => const PosPinLoginScreen()),
    GoRoute(
      path: RouteNames.posSale,
      builder: (c, s) {
        final extra = s.extra as Map<String, dynamic>?;
        return PosNewSaleScreen(
          editInvoiceNo: extra?['invoiceNo'] as String?,
          editInvoiceDate: extra?['invoiceDate'] as String?,
          exchangeCreditAmount: (extra?['exchangeCreditAmount'] as num?)?.toDouble(),
        );
      },
    ),
    GoRoute(path: RouteNames.posHold,         builder: (c, s) => const PosHoldSalesScreen()),
    GoRoute(path: RouteNames.posPriceCheck,   builder: (c, s) => const PosPriceCheckScreen()),
    GoRoute(path: RouteNames.posReturn,       builder: (c, s) => const PosReturnScreen()),
    GoRoute(path: RouteNames.posApprovals,    builder: (c, s) => const PosManagerReviewScreen()),
    GoRoute(path: RouteNames.posReports,      builder: (c, s) => const PosReportsScreen()),
    GoRoute(path: RouteNames.posShift,       builder: (c, s) => const PosShiftScreen()),

    // POS Setup is an admin screen (back-office density) and so DOES live
    // inside the normal AppShell/sidebar below, unlike the till screens
    // above — see pos_setup_screen.dart's own doc comment. Its own route
    // entry is added inside the AppShell ShellRoute's routes list further
    // down (search for RouteNames.posAdmin).

    // Authenticated routes — all wrapped in AppShell (sidebar + topbar)
    ShellRoute(
      navigatorKey: _appShellNavigatorKey,
      builder: (context, state, child) {
        final path = state.topRoute?.path ?? state.uri.path;
        final directory = path == RouteNames.dashboard || path == RouteNames.module || path == RouteNames.group;
        final document = path == RouteNames.salesInvoices || path == RouteNames.salesInvoiceEntry ||
            path == RouteNames.voucherList || path == RouteNames.paymentReceipt ||
            path == RouteNames.journalEntry || path == RouteNames.journalVoucherEntry ||
            path == RouteNames.contraVoucherList || path == RouteNames.contraVoucherEntry ||
            path == RouteNames.expenseVoucherList || path == RouteNames.expenseVoucherEntry ||
            path == RouteNames.cashTransferList || path == RouteNames.cashTransferEntry ||
            path == RouteNames.cashTransferReceiptList || path == RouteNames.cashTransferReceiptEntry ||
            path == RouteNames.bankAccounts || path == RouteNames.bankStatementFormats ||
            path == RouteNames.bankStatements || path == RouteNames.bankStatementEntry ||
            path == RouteNames.bankReconciliation ||
            path == RouteNames.exchangeRates ||
            path == RouteNames.salesQuotations || path == RouteNames.salesQuotationEntry ||
            path == RouteNames.creditSalesInvoices || path == RouteNames.creditSalesInvoiceEntry ||
            path == RouteNames.salesReturns || path == RouteNames.salesReturnEntry ||
            path == RouteNames.salesReceipts || path == RouteNames.cashReceiptEntry ||
            path == RouteNames.salesPendingApprovals ||
            path == RouteNames.purchaseOrders || path == RouteNames.purchaseOrderEntry ||
            path == RouteNames.purchaseInvoices || path == RouteNames.purchaseInvoiceEntry ||
            path == RouteNames.purchaseReturns || path == RouteNames.purchaseReturnEntry ||
            path == RouteNames.customerMaster ||
            path == RouteNames.supplierMaster || path == RouteNames.commonMasters ||
            path == RouteNames.bulkUploadProducts || path == RouteNames.coaImport ||
            path == RouteNames.openingBalances ||
            path == RouteNames.chartOfAccounts ||
            path == RouteNames.accountLinkSetup || path == RouteNames.accountLinkConfigure || path == RouteNames.itemAccountLinks ||
            path == RouteNames.taxMaster ||
            path == RouteNames.paymentTerms ||
            path == RouteNames.additionalCharges ||
            path == RouteNames.taxGroups ||
            path == RouteNames.productMaster || path == RouteNames.productEntry ||
            path == RouteNames.categoryLevels || path == RouteNames.productFlagTypes || path == RouteNames.itemCategories ||
            path == RouteNames.salesExecutives ||
            path == RouteNames.salesPriceMaster || path == RouteNames.salesPriceMasterEntry ||
            path == RouteNames.goodsReceipt || path == RouteNames.grnEntry ||
            path == RouteNames.salesOrders || path == RouteNames.salesOrderEntry ||
            path == RouteNames.salesDeliveries || path == RouteNames.salesDeliveryEntry ||
            path == RouteNames.stockTransfers || path == RouteNames.stockTransferEntry ||
            path == RouteNames.stockReceipts || path == RouteNames.stockReceiptEntry ||
            path == RouteNames.stockTransferRequests || path == RouteNames.stockTransferRequestEntry ||
            path == RouteNames.materialRequisitions || path == RouteNames.materialRequisitionEntry ||
            path == RouteNames.materialIssues || path == RouteNames.materialIssueEntry ||
            path == RouteNames.stockAdjustments || path == RouteNames.stockAdjustmentEntry ||
            path == RouteNames.stockCount || path == RouteNames.stockCountEntry ||
            path == RouteNames.stockCountReview || path == RouteNames.stockCountReviewEntry ||
            path == RouteNames.openingStock || path == RouteNames.openingStockEntry ||
            path == RouteNames.departmentConsumptionAreas;
        return TouchLayoutScope(
          enabled: directory || document,
          child: MobileDocumentTheme(
            enabled: document,
            child: AppShell(directory: directory, child: child),
          ),
        );
      },
      routes: [
        GoRoute(
          path: RouteNames.dashboard,
          builder: (c, s) => const DashboardScreen(),
        ),

        // Group landing — dynamic, used by the collapsed icon-only rail's flyout
        GoRoute(
          path: RouteNames.group,
          builder: (c, s) => GroupLandingScreen(
              groupCode: s.pathParameters['groupCode']!),
        ),

        // Module landing — dynamic, used by the Dashboard's module tiles
        GoRoute(
          path: RouteNames.module,
          builder: (c, s) => ModuleLandingScreen(
              moduleCode: s.pathParameters['moduleCode']!),
        ),

        // Auth (inside shell)
        GoRoute(path: RouteNames.changePassword, builder: (c, s) => const ChangePasswordScreen()),

        // Administration
        GoRoute(path: RouteNames.masterMenu,  builder: (c, s) => const MasterMenuScreen()),
        GoRoute(path: RouteNames.company,     builder: (c, s) => CompanyScreen(firstLogin: consumeFirstLoginFlag())),
        GoRoute(path: RouteNames.locations,   builder: (c, s) => const LocationsScreen()),
        GoRoute(path: RouteNames.locationGroups, builder: (c, s) => const LocationGroupsScreen()),
        GoRoute(path: RouteNames.currencies,  builder: (c, s) => const CurrenciesScreen()),
        GoRoute(path: RouteNames.countries,   builder: (c, s) => const CountriesScreen()),
        GoRoute(path: RouteNames.divisions,   builder: (c, s) => const DivisionsScreen()),
        GoRoute(path: RouteNames.cities,      builder: (c, s) => const CitiesScreen()),
        GoRoute(path: RouteNames.users,          builder: (c, s) => const UsersScreen()),
        GoRoute(path: RouteNames.userLocationAccess, builder: (c, s) => const UserLocationAccessScreen()),
        GoRoute(path: RouteNames.posAdmin, builder: (c, s) => const PosSetupScreen()),
        GoRoute(path: RouteNames.permissions,    builder: (c, s) => const PermissionsScreen()),
        GoRoute(path: RouteNames.quickInvoiceSetup, builder: (c, s) => const QuickInvoiceSetupScreen()),
        GoRoute(path: RouteNames.offlineSettings, builder: (c, s) => const OfflineSettingsScreen()),
        GoRoute(path: RouteNames.appLogs, builder: (c, s) => const LogViewerScreen()),
        GoRoute(path: RouteNames.accountingSetup,builder: (c, s) => const AccountingSetupScreen()),
        GoRoute(path: RouteNames.periodClose,    builder: (c, s) => const PeriodCloseScreen()),
        GoRoute(path: RouteNames.backdatedEntryControl, builder: (c, s) => const BackdatedEntryControlScreen()),
        GoRoute(path: RouteNames.printTemplates, builder: (c, s) => const PrintTemplateListScreen()),
        GoRoute(
          path: RouteNames.printTemplateDesigner,
          builder: (c, s) {
            final extra = s.extra as Map<String, dynamic>?;
            return PrintTemplateDesignerScreen(
              templateId:  extra?['templateId'] as String?,
              documentType: extra?['documentType'] as String?,
            );
          },
        ),

        // Master data
        GoRoute(path: RouteNames.chartOfAccounts,builder: (c, s) => const ChartOfAccountsScreen()),
        GoRoute(path: RouteNames.coaImport,      builder: (c, s) => const CoaImportScreen()),
        GoRoute(path: RouteNames.customerMaster, builder: (c, s) => const CustomerMasterScreen()),
        GoRoute(path: RouteNames.supplierMaster, builder: (c, s) => const SupplierMasterScreen()),
        GoRoute(path: RouteNames.commonMasters,  builder: (c, s) => const CommonMastersScreen()),
        GoRoute(path: RouteNames.itemCategories, builder: (c, s) => const ItemCategoriesScreen()),
        GoRoute(path: RouteNames.taxMaster,      builder: (c, s) => const TaxMasterScreen()),
        GoRoute(path: RouteNames.taxGroups,      builder: (c, s) => const TaxGroupsScreen()),
        GoRoute(path: RouteNames.additionalCharges, builder: (c, s) => const AdditionalChargesScreen()),
        GoRoute(path: RouteNames.paymentTerms,   builder: (c, s) => const PaymentTermsScreen()),
        GoRoute(path: RouteNames.accountLinkSetup, builder: (c, s) => const AccountLinkSetupScreen()),
        GoRoute(
          path: RouteNames.accountLinkConfigure,
          builder: (c, s) {
            final extra = s.extra as Map<String, dynamic>?;
            return AccountLinkConfigureScreen(
              linkTypeId: extra?['linkTypeId'] as String? ?? '',
              linkKey:    extra?['linkKey']    as String? ?? '',
              linkName:   extra?['linkName']   as String? ?? '',
            );
          },
        ),
        GoRoute(path: RouteNames.itemAccountLinks, builder: (c, s) => const ItemAccountLinksScreen()),
        GoRoute(path: RouteNames.openingBalances, builder: (c, s) => const OpeningBalanceEntryScreen()),
        GoRoute(path: RouteNames.productMaster,  builder: (c, s) => const ProductListScreen()),
        GoRoute(path: RouteNames.bulkUploadProducts, builder: (c, s) => const BulkUploadProductsScreen()),
        GoRoute(
          path: RouteNames.productEntry,
          builder: (c, s) {
            final extra = s.extra as Map<String, dynamic>?;
            return ProductEntryScreen(
              productId: extra?['productId'] as String?,
            );
          },
        ),

        // Setup additions
        GoRoute(path: RouteNames.categoryLevels,   builder: (c, s) => const CategoryLevelsScreen()),
        GoRoute(path: RouteNames.productFlagTypes, builder: (c, s) => const ProductFlagTypesScreen()),

        // Sales
        GoRoute(path: RouteNames.salesQuotations, builder: (c, s) => const SalesQuotationListScreen()),
        GoRoute(
          path: RouteNames.salesQuotationEntry,
          builder: (c, s) {
            final extra = s.extra as Map<String, dynamic>?;
            return SalesQuotationEntryScreen(
              editQuotationNo:   extra?['quotationNo']   as String?,
              editQuotationDate: extra?['quotationDate'] as String?,
            );
          },
        ),
        GoRoute(path: RouteNames.salesPriceMaster, builder: (c, s) => const PriceMasterListScreen()),
        GoRoute(path: RouteNames.salesExecutives, builder: (c, s) => const SalesExecutiveMasterScreen()),
        GoRoute(
          path: RouteNames.salesPriceMasterEntry,
          builder: (c, s) {
            final extra = s.extra as Map<String, dynamic>?;
            return PriceMasterEntryScreen(
              editEntryNo:   extra?['entryNo']   as String?,
              editEntryDate: extra?['entryDate'] as String?,
            );
          },
        ),
        GoRoute(path: RouteNames.salesOrders, builder: (c, s) => const SalesOrderListScreen()),
        GoRoute(
          path: RouteNames.salesOrderEntry,
          builder: (c, s) {
            final extra = s.extra as Map<String, dynamic>?;
            return SalesOrderEntryScreen(
              editOrderNo:         extra?['orderNo'] as String?,
              editOrderDate:       extra?['orderDate'] as String?,
              newOrderMode:        extra?['newOrderMode'] as String?,
              sourceQuotationNo:   extra?['sourceQuotationNo'] as String?,
              sourceQuotationDate: extra?['sourceQuotationDate'] as String?,
            );
          },
        ),
        GoRoute(path: RouteNames.salesInvoices, builder: (c, s) => const SalesInvoiceListScreen()),
        GoRoute(
          path: RouteNames.salesInvoiceEntry,
          builder: (c, s) {
            final extra = s.extra as Map<String, dynamic>?;
            return SalesInvoiceEntryScreen(
              editInvoiceNo:       extra?['invoiceNo'] as String?,
              editInvoiceDate:     extra?['invoiceDate'] as String?,
              newInvoiceMode:      extra?['newInvoiceMode'] as String?,
              sourceQuotationNo:   extra?['sourceQuotationNo'] as String?,
              sourceQuotationDate: extra?['sourceQuotationDate'] as String?,
              sourceOrderNo:       extra?['sourceOrderNo'] as String?,
              sourceOrderDate:     extra?['sourceOrderDate'] as String?,
            );
          },
        ),
        GoRoute(path: RouteNames.creditSalesInvoices, builder: (c, s) => const CreditSalesInvoiceListScreen()),
        GoRoute(
          path: RouteNames.creditSalesInvoiceEntry,
          builder: (c, s) {
            final extra = s.extra as Map<String, dynamic>?;
            return CreditSalesInvoiceEntryScreen(
              editInvoiceNo:       extra?['invoiceNo'] as String?,
              editInvoiceDate:     extra?['invoiceDate'] as String?,
              newInvoiceMode:      extra?['newInvoiceMode'] as String?,
              sourceQuotationNo:   extra?['sourceQuotationNo'] as String?,
              sourceQuotationDate: extra?['sourceQuotationDate'] as String?,
              sourceOrderNo:       extra?['sourceOrderNo'] as String?,
              sourceOrderDate:     extra?['sourceOrderDate'] as String?,
            );
          },
        ),
        GoRoute(path: RouteNames.salesPendingApprovals, builder: (c, s) => const SalesPendingApprovalsScreen()),
        GoRoute(path: RouteNames.salesReturns, builder: (c, s) => const SalesReturnListScreen()),
        GoRoute(
          path: RouteNames.salesReturnEntry,
          builder: (c, s) {
            final extra = s.extra as Map<String, dynamic>?;
            return SalesReturnEntryScreen(
              editReturnNo:   extra?['returnNo'] as String?,
              editReturnDate: extra?['returnDate'] as String?,
            );
          },
        ),
        GoRoute(path: RouteNames.salesDeliveries, builder: (c, s) => const SalesDeliveryListScreen()),
        GoRoute(
          path: RouteNames.salesDeliveryEntry,
          builder: (c, s) {
            final extra = s.extra as Map<String, dynamic>?;
            return SalesDeliveryEntryScreen(
              editDeliveryNo:   extra?['deliveryNo'] as String?,
              editDeliveryDate: extra?['deliveryDate'] as String?,
            );
          },
        ),
        GoRoute(path: RouteNames.salesReceipts, builder: (c, s) => const CashReceiptListScreen()),
        GoRoute(
          path: RouteNames.cashReceiptEntry,
          builder: (c, s) {
            final extra = s.extra as Map<String, dynamic>?;
            return CashReceiptEntryScreen(editReceiptNo: extra?['receiptNo'] as String?);
          },
        ),

        // Purchase
        GoRoute(path: RouteNames.purchaseOrders, builder: (c, s) => const PurchaseOrderListScreen()),
        GoRoute(
          path: RouteNames.purchaseOrderEntry,
          builder: (c, s) {
            final extra = s.extra as Map<String, dynamic>?;
            return PurchaseOrderEntryScreen(
              editOrderNo:   extra?['orderNo']   as String?,
              editOrderDate: extra?['orderDate'] as String?,
            );
          },
        ),
        GoRoute(path: RouteNames.goodsReceipt, builder: (c, s) => const GrnListScreen()),
        GoRoute(
          path: RouteNames.grnEntry,
          builder: (c, s) {
            final extra = s.extra as Map<String, dynamic>?;
            return GrnEntryScreen(
              editGrnNo:   extra?['grnNo']   as String?,
              editGrnDate: extra?['grnDate'] as String?,
            );
          },
        ),
        GoRoute(path: RouteNames.purchaseInvoices, builder: (c, s) => const PurchaseInvoiceListScreen()),
        GoRoute(
          path: RouteNames.purchaseInvoiceEntry,
          builder: (c, s) {
            final extra = s.extra as Map<String, dynamic>?;
            return PurchaseInvoiceEntryScreen(
              editInvoiceNo:   extra?['invoiceNo']   as String?,
              editInvoiceDate: extra?['invoiceDate'] as String?,
            );
          },
        ),
        GoRoute(path: RouteNames.purchaseReturns, builder: (c, s) => const PurchaseReturnListScreen()),
        GoRoute(
          path: RouteNames.purchaseReturnEntry,
          builder: (c, s) {
            final extra = s.extra as Map<String, dynamic>?;
            return PurchaseReturnEntryScreen(
              editReturnNo:   extra?['returnNo']   as String?,
              editReturnDate: extra?['returnDate'] as String?,
            );
          },
        ),

        // Inventory
        GoRoute(path: RouteNames.stockTransfers,   builder: (c, s) => const StockTransferListScreen()),
        GoRoute(
          path: RouteNames.stockTransferEntry,
          builder: (c, s) {
            final extra = s.extra as Map<String, dynamic>?;
            return StockTransferEntryScreen(
              editTransferNo:   extra?['transferNo']   as String?,
              editTransferDate: extra?['transferDate'] as String?,
            );
          },
        ),
        GoRoute(path: RouteNames.stockAdjustments, builder: (c, s) => const StockAdjustmentListScreen()),
        GoRoute(
          path: RouteNames.stockAdjustmentEntry,
          builder: (c, s) {
            final extra = s.extra as Map<String, dynamic>?;
            return StockAdjustmentEntryScreen(
              editAdjustmentNo:   extra?['adjustmentNo']   as String?,
              editAdjustmentDate: extra?['adjustmentDate'] as String?,
            );
          },
        ),
        GoRoute(path: RouteNames.departmentConsumptionAreas, builder: (c, s) => const DepartmentConsumptionAreaScreen()),
        GoRoute(path: RouteNames.materialRequisitions, builder: (c, s) => const MaterialRequisitionListScreen()),
        GoRoute(
          path: RouteNames.materialRequisitionEntry,
          builder: (c, s) {
            final extra = s.extra as Map<String, dynamic>?;
            return MaterialRequisitionEntryScreen(
              editRequisitionNo:   extra?['requisitionNo']   as String?,
              editRequisitionDate: extra?['requisitionDate'] as String?,
            );
          },
        ),
        GoRoute(path: RouteNames.materialIssues, builder: (c, s) => const MaterialIssueListScreen()),
        GoRoute(
          path: RouteNames.materialIssueEntry,
          builder: (c, s) {
            final extra = s.extra as Map<String, dynamic>?;
            return MaterialIssueEntryScreen(
              editIssueNo:   extra?['issueNo']   as String?,
              editIssueDate: extra?['issueDate'] as String?,
            );
          },
        ),
        GoRoute(path: RouteNames.stockTransferRequests, builder: (c, s) => const StockTransferRequestListScreen()),
        GoRoute(
          path: RouteNames.stockTransferRequestEntry,
          builder: (c, s) {
            final extra = s.extra as Map<String, dynamic>?;
            return StockTransferRequestEntryScreen(
              editRequestNo:   extra?['requestNo']   as String?,
              editRequestDate: extra?['requestDate'] as String?,
            );
          },
        ),
        GoRoute(path: RouteNames.stockReceipts, builder: (c, s) => const StockReceiptListScreen()),
        GoRoute(
          path: RouteNames.stockReceiptEntry,
          builder: (c, s) {
            final extra = s.extra as Map<String, dynamic>?;
            return StockReceiptEntryScreen(
              editReceiptNo:   extra?['receiptNo']   as String?,
              editReceiptDate: extra?['receiptDate'] as String?,
            );
          },
        ),
        GoRoute(path: RouteNames.openingStock, builder: (c, s) => const OpeningStockListScreen()),
        GoRoute(
          path: RouteNames.openingStockEntry,
          builder: (c, s) {
            final extra = s.extra as Map<String, dynamic>?;
            return OpeningStockEntryScreen(
              editOpeningNo:   extra?['openingNo']   as String?,
              editOpeningDate: extra?['openingDate'] as String?,
            );
          },
        ),
        GoRoute(path: RouteNames.stockCount, builder: (c, s) => const StockCountListScreen()),
        GoRoute(
          path: RouteNames.stockCountEntry,
          builder: (c, s) {
            final extra = s.extra as Map<String, dynamic>?;
            return StockCountEntryScreen(
              editCountNo:   extra?['countNo']   as String?,
              editCountDate: extra?['countDate'] as String?,
            );
          },
        ),
        GoRoute(path: RouteNames.stockCountReview, builder: (c, s) => const StockCountReviewListScreen()),
        GoRoute(
          path: RouteNames.stockCountReviewEntry,
          builder: (c, s) {
            final extra = s.extra as Map<String, dynamic>?;
            return StockCountReviewEntryScreen(
              editReviewNo:   extra?['reviewNo']   as String?,
              editReviewDate: extra?['reviewDate'] as String?,
            );
          },
        ),

        // Finance
        GoRoute(path: RouteNames.exchangeRates, builder: (c, s) => const ExchangeRateScreen()),
        GoRoute(path: RouteNames.bankStatementFormats, builder: (c, s) => const BankStatementFormatScreen()),
        GoRoute(path: RouteNames.bankAccounts, builder: (c, s) => const BankAccountsScreen()),
        GoRoute(path: RouteNames.bankStatements, builder: (c, s) => const BankStatementListScreen()),
        GoRoute(
          path: RouteNames.bankStatementEntry,
          builder: (c, s) {
            final extra = s.extra as Map<String, dynamic>?;
            return BankStatementEntryScreen(
              statementNo:   extra?['statementNo']   as String?,
              statementDate: extra?['statementDate'] as String?,
            );
          },
        ),
        GoRoute(path: RouteNames.bankReconciliation, builder: (c, s) => const BankReconciliationMatchingScreen()),
        GoRoute(
          path: RouteNames.paymentReceipt,
          builder: (c, s) {
            final extra = s.extra as Map<String, dynamic>?;
            return FinanceVoucherEntryScreen(
              initialVoucherType: extra?['voucherType'] as String?,
              editTransNo:        extra?['transNo']     as String?,
              editTransDate:      extra?['transDate']   as String?,
            );
          },
        ),
        GoRoute(path: RouteNames.voucherList,   builder: (c, s) => const FinanceVoucherListScreen()),
        GoRoute(path: RouteNames.journalEntry,  builder: (c, s) => const JournalVoucherListScreen()),
        GoRoute(
          path: RouteNames.journalVoucherEntry,
          builder: (c, s) {
            final extra = s.extra as Map<String, dynamic>?;
            return JournalVoucherEntryScreen(
              editTransNo:   extra?['transNo'] as String?,
              editTransDate: extra?['transDate'] as String?,
            );
          },
        ),
        GoRoute(path: RouteNames.contraVoucherList, builder: (c, s) => const ContraVoucherListScreen()),
        GoRoute(
          path: RouteNames.contraVoucherEntry,
          builder: (c, s) {
            final extra = s.extra as Map<String, dynamic>?;
            return ContraVoucherEntryScreen(
              editTransNo:   extra?['transNo'] as String?,
              editTransDate: extra?['transDate'] as String?,
            );
          },
        ),
        GoRoute(path: RouteNames.expenseVoucherList, builder: (c, s) => const ExpenseVoucherListScreen()),
        GoRoute(
          path: RouteNames.expenseVoucherEntry,
          builder: (c, s) {
            final extra = s.extra as Map<String, dynamic>?;
            return ExpenseVoucherEntryScreen(
              editTransNo: extra?['transNo'] as String?,
            );
          },
        ),
        GoRoute(path: RouteNames.cashTransferList, builder: (c, s) => const CashTransferListScreen()),
        GoRoute(
          path: RouteNames.cashTransferEntry,
          builder: (c, s) => CashTransferEntryScreen(
            editTransferNo: (s.extra as Map<String, dynamic>?)?['transferNo'] as String?,
          ),
        ),
        GoRoute(path: RouteNames.cashTransferReceiptList, builder: (c, s) => const CashTransferReceiptListScreen()),
        GoRoute(
          path: RouteNames.cashTransferReceiptEntry,
          builder: (c, s) => CashTransferReceiptEntryScreen(
            editReceiptNo: (s.extra as Map<String, dynamic>?)?['receiptNo'] as String?,
          ),
        ),
        GoRoute(
          path: RouteNames.report,
          // key: ValueKey(reportKey) — every report shares this ONE route
          // (path param only differs), so without a key that changes with
          // reportKey, GoRouter/Flutter reuses the same ReportScreen
          // element across navigations between two reports instead of
          // rebuilding it, and initState() (which is what triggers _load())
          // never re-fires for the new reportKey. Caught live: clicking
          // Trial Balance while Supplier Ageing was open left Supplier
          // Ageing's content showing with no navigation appearing to happen.
          builder: (c, s) => ReportScreen(
            key: ValueKey('${s.pathParameters['reportKey']}-${s.uri.queryParameters['job_id']}'),
            reportKey: s.pathParameters['reportKey']!,
            jobId: s.uri.queryParameters['job_id'],
          ),
        ),
      ],
    ),

      ]), // outer SelectionArea ShellRoute
  ],
);
