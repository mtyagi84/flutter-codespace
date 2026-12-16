class RouteNames {
  static const String landing   = '/';
  static const String login     = '/login';
  static const String register  = '/register';
  static const String dashboard = '/dashboard';

  // Group landing — dynamic, pass groupCode to groupPath()
  static const String group = '/group/:groupCode';
  static String groupPath(String groupCode) => '/group/$groupCode';

  // Module landing — dynamic, pass moduleCode to modulePath()
  static const String module = '/module/:moduleCode';
  static String modulePath(String moduleCode) => '/module/$moduleCode';

  // Auth (inside shell)
  static const String changePassword = '/auth/change-password';

  // Setup / Admin
  static const String masterMenu  = '/setup/master-menu';
  static const String company     = '/setup/company';
  static const String locations   = '/setup/locations';
  static const String locationGroups = '/setup/location-groups';
  static const String currencies  = '/setup/currencies';
  static const String countries   = '/setup/countries';
  static const String divisions   = '/setup/divisions';
  static const String cities      = '/setup/cities';
  static const String users       = '/setup/users';
  static const String userLocationAccess = '/setup/user-location-access';
  static const String permissions = '/setup/permissions';
  static const String quickInvoiceSetup = '/setup/quick-invoice-setup';
  static const String offlineSettings = '/setup/offline-settings';
  static const String appLogs = '/setup/app-logs';
  static const String periodClose = '/setup/period-close';
  static const String backdatedEntryControl = '/setup/backdated-entry-control';
  static const String printTemplates = '/setup/print-templates';
  static const String printTemplateDesigner = '/setup/print-templates/designer';

  // Sales — screen_names must match ric_master_menus seeds
  static const String salesQuotations    = '/sales/quotations';
  static const String salesQuotationEntry = '/sales/quotation-entry';
  static const String salesPriceMaster      = '/sales/price-master';
  static const String salesPriceMasterEntry = '/sales/price-master-entry';
  static const String salesExecutives       = '/sales/sales-executives';
  static const String salesOrders     = '/sales/orders';
  static const String salesOrderEntry = '/sales/order-entry';
  static const String salesInvoices = '/sales/invoices';
  static const String salesInvoiceEntry = '/sales/invoice-entry';
  static const String creditSalesInvoices = '/sales/credit-invoices';
  static const String creditSalesInvoiceEntry = '/sales/credit-invoice-entry';
  // Repurposed from the old Sales-Invoice-only Manager Review screen —
  // now a unified screen showing DRAFT Invoices/Returns/Deliveries
  // together. Route/screen_name kept as '/sales/pending-approvals'
  // matching the SL-INR menu feature's own updated screen_name
  // (migration 102) so existing user permission grants carry over.
  static const String salesPendingApprovals = '/sales/pending-approvals';
  static const String salesReturns  = '/sales/returns';
  static const String salesReturnEntry = '/sales/return-entry';
  static const String salesDeliveries = '/sales/deliveries';
  static const String salesDeliveryEntry = '/sales/delivery-entry';
  static const String salesReceipts = '/sales/receipts';
  static const String cashReceiptEntry = '/sales/receipt-entry';

  // Purchase
  static const String purchaseOrders   = '/purchase/orders';
  static const String purchaseOrderEntry = '/purchase/order-entry';
  static const String goodsReceipt     = '/purchase/grn';
  static const String grnEntry         = '/purchase/grn-entry';
  static const String purchaseInvoices = '/purchase/invoices';
  static const String purchaseInvoiceEntry = '/purchase/invoice-entry';
  static const String purchaseReturns = '/purchase/returns';
  static const String purchaseReturnEntry = '/purchase/return-entry';

  // Inventory
  static const String stockTransfers  = '/inventory/transfers';
  static const String stockTransferEntry = '/inventory/transfer-entry';
  static const String stockAdjustments = '/inventory/adjustments';
  static const String stockAdjustmentEntry = '/inventory/adjustment-entry';
  static const String departmentConsumptionAreas = '/inventory/department-consumption-areas';
  static const String materialRequisitions      = '/inventory/requisitions';
  static const String materialRequisitionEntry  = '/inventory/requisition-entry';
  static const String materialIssues            = '/inventory/material-issue';
  static const String materialIssueEntry        = '/inventory/material-issue-entry';
  static const String stockTransferRequests     = '/inventory/stock-transfer-requests';
  static const String stockTransferRequestEntry = '/inventory/stock-transfer-request-entry';
  static const String openingStock              = '/inventory/opening-stock';
  static const String openingStockEntry         = '/inventory/opening-stock-entry';
  static const String stockCount                = '/inventory/stock-count';
  static const String stockCountEntry           = '/inventory/stock-count-entry';
  static const String stockCountReview          = '/inventory/stock-count-review';
  static const String stockCountReviewEntry     = '/inventory/stock-count-review-entry';
  static const String stockReceipts             = '/inventory/stock-receipts';
  static const String stockReceiptEntry         = '/inventory/stock-receipt-entry';

  // Accounting admin (Setup group)
  static const String accountingSetup  = '/setup/accounting';

  // Master data
  static const String chartOfAccounts  = '/master/accounts';
  static const String coaImport        = '/master/coa-import';
  static const String customerMaster   = '/master/customers';
  static const String supplierMaster   = '/master/suppliers';
  static const String commonMasters    = '/master/common-masters';
  static const String categoryLevels   = '/setup/category-levels';
  static const String productFlagTypes = '/setup/product-flag-types';
  static const String itemCategories   = '/master/item-categories';
  static const String taxMaster        = '/master/tax-master';
  static const String taxGroups        = '/master/tax-groups';
  static const String additionalCharges = '/master/additional-charges';
  static const String paymentTerms      = '/master/payment-terms';
  static const String productMaster    = '/master/products';
  static const String productEntry     = '/master/product-entry';
  static const String bulkUploadProducts = '/master/bulk-upload-products';
  static const String accountLinkSetup     = '/master/account-link-setup';
  static const String accountLinkConfigure = '/master/account-link-configure';
  static const String itemAccountLinks     = '/master/item-account-links';
  static const String openingBalances      = '/master/opening-balances';

  // Finance
  static const String exchangeRates  = '/finance/exchange-rates';
  static const String paymentReceipt = '/finance/payment-receipt';
  static const String voucherList    = '/finance/voucher-list';
  static const String journalEntry   = '/finance/journal';
  static const String journalVoucherEntry = '/finance/journal-entry';
  static const String contraVoucherList  = '/finance/contra';
  static const String contraVoucherEntry = '/finance/contra-entry';
  static const String expenseVoucherList  = '/finance/expense-vouchers';
  static const String expenseVoucherEntry = '/finance/expense-voucher-entry';
  static const String cashTransferList    = '/finance/cash-transfers';
  static const String cashTransferEntry   = '/finance/cash-transfer-entry';
  static const String cashTransferReceiptList  = '/finance/cash-transfer-receipts';
  static const String cashTransferReceiptEntry = '/finance/cash-transfer-receipt-entry';
  static const String bankStatementFormats = '/finance/bank-statement-formats';
  static const String bankAccounts         = '/finance/bank-accounts';
  static const String bankStatements       = '/finance/bank-statements';
  static const String bankStatementEntry   = '/finance/bank-statements/entry';
  static const String bankReconciliation   = '/finance/bank-reconciliation';

  // Reporting Engine — ONE parameterized route serves every report; a
  // report's own ric_master_menus row points its screen_name at
  // reportPath(reportKey) so no new route/screen is needed per report.
  // See sakal/docs/reporting_engine_design.md.
  static const String report = '/reports/:reportKey';
  static String reportPath(String reportKey) => '/reports/$reportKey';

  // Offline sync — shown once after online login when pending docs exist
  static const String sync = '/sync';

  // Point of Sale — a separate, kiosk-style surface from the rest of the app
  // (PIN login, no sidebar shell). screen_names must match ric_master_menus
  // seeds in backend/migrations/205_pos_foundation.sql. See
  // sakal/docs/pos/ for the full design.
  static const String posDeviceSetup = '/pos/device-setup';
  static const String posLogin       = '/pos/login';
  static const String posHome        = '/pos/home';
  static const String posSale        = '/pos/sale';
  static const String posHold        = '/pos/hold';
  static const String posReturn      = '/pos/return';
  static const String posPriceCheck  = '/pos/price-check';
  static const String posShift       = '/pos/shift';
  static const String posPayout      = '/pos/payout';
  static const String posApprovals   = '/pos/approvals';
  static const String posAdmin       = '/pos/admin';
  static const String posReports     = '/pos/reports';
}
