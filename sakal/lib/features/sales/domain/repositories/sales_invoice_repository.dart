import '../../../../core/utils/product_lookup.dart';
import '../../data/models/sales_invoice_header.dart';

abstract class SalesInvoiceRepository {
  Future<List<SalesInvoiceHeader>> listInvoices({
    required String clientId,
    required String companyId,
    String? search,
    String? status,
    String? saleType,
    int     limit  = 50,
    int     offset = 0,
  });

  Future<Map<String, dynamic>?> getHeader({
    required String clientId,
    required String companyId,
    required String invoiceNo,
    String? invoiceDate,
  });

  Future<List<Map<String, dynamic>>> getLines({
    required String clientId,
    required String companyId,
    required String invoiceNo,
    required String invoiceDate,
  });

  Future<List<Map<String, dynamic>>> getCharges({
    required String clientId,
    required String companyId,
    required String invoiceNo,
    required String invoiceDate,
  });

  Future<List<Map<String, dynamic>>> getAdditionalCharges({
    required String clientId,
    required String companyId,
  });

  Future<List<Map<String, dynamic>>> getQuotationCharges({
    required String clientId,
    required String companyId,
    required String quotationNo,
    required String quotationDate,
  });

  Future<List<Map<String, dynamic>>> getOrderCharges({
    required String clientId,
    required String companyId,
    required String orderNo,
    required String orderDate,
  });

  Future<List<Map<String, dynamic>>> getLineBatchAllocations({
    required String clientId,
    required String companyId,
    required String invoiceNo,
    required String invoiceDate,
  });

  Future<List<Map<String, dynamic>>> getLineSerialAllocations({
    required String clientId,
    required String companyId,
    required String invoiceNo,
    required String invoiceDate,
  });

  /// The GL lines for ONE of this invoice's own posted vouchers (sales,
  /// cost-of-sales, or either cash receipt) — see the remote datasource's
  /// own doc comment for why this fetches one voucher at a time rather
  /// than merging all of an invoice's vouchers into one query.
  Future<List<Map<String, dynamic>>> getPostedVoucherLines({
    required String clientId,
    required String companyId,
    required String voucherNo,
    required String voucherDate,
  });

  // ── Manager Review — online-only, no local fallback ───────────────────────

  Future<List<Map<String, dynamic>>> listDraftInvoicesForReview({
    required String clientId,
    required String companyId,
    required String locationId,
  });

  Future<Map<String, dynamic>?> getStockPreview({
    required String clientId,
    required String companyId,
    required String locationId,
    required String productId,
  });

  Future<List<Map<String, dynamic>>> getBatchStockBalance({
    required String clientId,
    required String companyId,
    required String locationId,
    required String productId,
  });

  Future<List<Map<String, dynamic>>> getSerialStockStatus({
    required String clientId,
    required String companyId,
    required String locationId,
    required String productId,
  });

  // ── Against-Quotation / Against-Order — online-only ───────────────────────

  Future<List<Map<String, dynamic>>> getInvoiceableQuotations({
    required String clientId,
    required String companyId,
    String? search,
  });

  Future<List<Map<String, dynamic>>> getInvoiceableOrders({
    required String clientId,
    required String companyId,
    String? search,
  });

  Future<Map<String, dynamic>?> getQuotationHeader({
    required String clientId,
    required String companyId,
    required String quotationNo,
    required String quotationDate,
  });

  Future<List<Map<String, dynamic>>> getQuotationLines({
    required String clientId,
    required String companyId,
    required String quotationNo,
    required String quotationDate,
  });

  Future<Map<String, dynamic>?> getOrderHeader({
    required String clientId,
    required String companyId,
    required String orderNo,
    required String orderDate,
  });

  Future<List<Map<String, dynamic>>> getOrderLines({
    required String clientId,
    required String companyId,
    required String orderNo,
    required String orderDate,
  });

  // ── Direct mode: price/discount governance ───────────────────────────────

  Future<Map<String, dynamic>?> getActivePrice({
    required String clientId,
    required String companyId,
    required String locationId,
    required String productId,
    required String uomId,
    String? customerId,
    required String asOfDate,
    required String currencyCode,
  });

  Future<Map<String, dynamic>?> getUserSalesControls({
    required String clientId,
    required String companyId,
    required String userId,
  });

  /// Which POS tender types have a configured settlement account link —
  /// 'CASH' always included, each of CARD/MOBILE_MONEY/VOUCHER/GIFT_CARD/
  /// STORE_CREDIT only if its own clearing/liability account is set up in
  /// Account Link Setup. See the datasource's own doc comment for why.
  Future<Set<String>> getConfiguredPosTenderTypes({
    required String clientId,
    required String companyId,
  });

  Future<Map<String, dynamic>?> getQuickInvoiceSetup({
    required String clientId,
    required String companyId,
    required String userId,
  });

  Future<Map<String, dynamic>?> getProductLocationCost({
    required String clientId,
    required String companyId,
    required String locationId,
    required String productId,
  });

  /// Online-only — verifies a supervisor's credentials + discount
  /// eligibility server-side in one atomic call.
  Future<Map<String, dynamic>> verifyDiscountOverride({
    required String clientId,
    required String companyId,
    required String username,
    required String password,
    required double requestedDiscountPercent,
  });

  /// PIN-based twin for POS — no password typed on the till.
  Future<Map<String, dynamic>> verifyDiscountOverridePin({
    required String clientId,
    required String companyId,
    required String pin,
    required double requestedDiscountPercent,
  });

  // ── POS schemes / loyalty (migrations 212-215) ──────────────────────────────

  /// Preview-only resolution of the best-matching scheme for one cart line —
  /// mirrors what fn_save_sales_invoice independently resolves server-side
  /// as a snapshot; the client still sends its own computed final amounts.
  Future<Map<String, dynamic>?> resolvePosSchemeForLine({
    required String clientId,
    required String companyId,
    required String locationId,
    required String productId,
    String? categoryId,
    required double qty,
    required double grossAmount,
    required String transDate,
  });

  /// Whole-bill BILL_THRESHOLD/COUPON resolution (migration 231) — sibling
  /// to resolvePosSchemeForLine, but against the bill subtotal. Throws on an
  /// invalid/expired/exhausted coupon code (never swallowed, unlike the
  /// line-scheme preview above — see the remote datasource's own comment).
  Future<Map<String, dynamic>?> resolvePosBillSchemes({
    required String clientId,
    required String companyId,
    required String locationId,
    String? customerId,
    required double subtotal,
    required String transDate,
    String? couponCode,
  });

  Future<Map<String, dynamic>> getOrCreateLoyaltyProfile({
    required String clientId,
    required String companyId,
    required String mobileNumber,
    String? displayName,
  });

  Future<void> setInvoiceLoyalty({
    required String clientId,
    required String companyId,
    required String invoiceNo,
    required String invoiceDate,
    required String loyaltyProfileId,
    double pointsRedeemed = 0,
    double redeemValueAmount = 0,
  });

  Future<void> postLoyaltyForInvoice({
    required String clientId,
    required String companyId,
    required String invoiceNo,
    required String invoiceDate,
    required String userId,
  });

  // ── Shared pickers ────────────────────────────────────────────────────────

  Future<Map<String, dynamic>?> getCustomerDetails({required String customerId});

  Future<List<Map<String, dynamic>>> getUsersForAutocomplete({
    required String clientId,
    required String companyId,
  });

  Future<List<Map<String, dynamic>>> getSalesExecutivesForPicker({
    required String clientId,
    required String companyId,
  });

  Future<List<Map<String, dynamic>>> getProductsForPicker({
    required String clientId,
    required String companyId,
    String? search,
    ProductLookup? lookup,
  });

  Future<Map<String, dynamic>?> getProductByCode({
    required String clientId,
    required String companyId,
    required String code,
    required bool tryPartNumber,
  });

  Future<List<Map<String, dynamic>>> getProductUoms(String productId);

  Future<List<Map<String, dynamic>>> getTaxGroups({
    required String clientId,
    required String companyId,
  });

  Future<Map<String, List<String>>> getTaxGroupMemberTaxIds(List<String> groupIds);

  Future<Map<String, double>> getTaxRatesByIds({
    required List<String> taxIds,
    required String asOfDate,
  });

  Future<double?> getExchangeRate({
    required String companyId,
    required String locationId,
    required String fromCurrency,
    required String toCurrency,
    required String rateDate,
  });

  Future<String> save({
    required Map<String, dynamic> header,
    required List<Map<String, dynamic>> lines,
    required List<Map<String, dynamic>> charges,
    required List<Map<String, dynamic>> batches,
    required List<Map<String, dynamic>> serials,
    required String userId,
    bool creditInvoiceScreen = false,
  });

  /// Saves (and, when [approve], approves) two or more invoices for one
  /// cart that had to split by currency (migration 246), in one database
  /// transaction. Each entry: {header, lines, charges, batches, serials,
  /// bank}. Returns [{invoice_no, invoice_date}] in the same order.
  Future<List<Map<String, dynamic>>> saveSplit({
    required List<Map<String, dynamic>> invoices,
    required String userId,
    bool approve = true,
    bool enforceCostCheck = true,
    bool creditInvoiceScreen = false,
  });

  /// Approves every DRAFT invoice of one split sale together (migration 247).
  Future<List<Map<String, dynamic>>> approveSplit({
    required String clientId,
    required String companyId,
    required String splitGroupId,
    required String approvedBy,
  });

  /// The invoices of one split sale: invoice_no, invoice_date, status and
  /// currency code, in invoice-number order.
  Future<List<Map<String, dynamic>>> getSplitInvoices({
    required String clientId,
    required String companyId,
    required String splitGroupId,
  });

  /// Caches an invoice locally for offline read-back/print. Called after
  /// every online save and on every offline save (Direct mode only —
  /// before enqueue).
  Future<void> cacheInvoiceLocally({
    required String effectiveInvoiceNo,
    required Map<String, dynamic> header,
    required List<Map<String, dynamic>> lines,
  });

  Future<void> approve({
    required String clientId,
    required String companyId,
    required String invoiceNo,
    required String invoiceDate,
    required String approvedBy,
  });

  /// Online-only (migration 245).
  Future<List<Map<String, dynamic>>> getBankAccounts({
    required String clientId,
    required String companyId,
  });

  /// Online-only (migration 245): a DRAFT cash sale's bank payment; amount 0 clears it.
  Future<void> setBankCollection({
    required String clientId,
    required String companyId,
    required String invoiceNo,
    required String invoiceDate,
    required String? bankAccountId,
    required double amount,
    required String reference,
    required String userId,
  });

  Future<void> cancel({
    required String clientId,
    required String companyId,
    required String invoiceNo,
    required String invoiceDate,
    required String reason,
    required String userId,
  });
}
