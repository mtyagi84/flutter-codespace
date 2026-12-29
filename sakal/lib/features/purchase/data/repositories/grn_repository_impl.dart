import '../../../../core/database/datasources/offline_pricing_local_ds.dart';
import '../../../../core/utils/product_lookup.dart';
import 'dart:async';
import '../../../../core/database/datasources/generic_lookup_local_ds.dart';
import '../../../../core/database/datasources/tax_group_members_local_ds.dart';
import '../../../../core/database/datasources/tax_rates_local_ds.dart';
import '../../domain/repositories/grn_repository.dart';
import '../datasources/grn_remote_ds.dart';
import '../datasources/grn_local_ds.dart';
import '../models/grn_charge_line_model.dart';
import '../models/grn_line_model.dart';
import '../models/grn_model.dart';

class GrnRepositoryImpl implements GrnRepository {
  final OfflinePricingLocalDs? _pricing;
  final GrnRemoteDs             _remote;
  final GrnLocalDs?             _local;               // null on Flutter Web (no Drift)
  final GenericLookupLocalDs?   _lookupLocal;          // null on Flutter Web (no Drift)
  final TaxGroupMembersLocalDs? _taxGroupMembersLocal; // null on Flutter Web (no Drift)
  final TaxRatesLocalDs?        _taxRatesLocal;        // null on Flutter Web (no Drift)
  final bool                    _isOffline;
  final String                  _clientId;
  final String                  _companyId;

  GrnRepositoryImpl(
    this._remote,
    this._local,
    this._lookupLocal,
    this._isOffline,
    this._clientId,
    this._companyId, {
    OfflinePricingLocalDs? pricing,
    TaxGroupMembersLocalDs? taxGroupMembersLocal,
    TaxRatesLocalDs? taxRatesLocal,
  })  : _pricing = pricing,
        _taxGroupMembersLocal = taxGroupMembersLocal,
        _taxRatesLocal = taxRatesLocal;

  Future<List<Map<String, dynamic>>> _cachedLookup({
    required String cacheKey,
    required Future<List<Map<String, dynamic>>> Function() fetchRemote,
  }) async {
    if (_isOffline && _lookupLocal != null) {
      // Offline Data populates shared keys even if GRN was never opened online.
      final synced = await _lookupLocal.getLookups(
        cacheKey: cacheKey.replaceFirst('GRN_', ''), clientId: _clientId, companyId: _companyId,
      );
      if (synced.isNotEmpty) return synced;
      return _lookupLocal.getLookups(cacheKey: cacheKey, clientId: _clientId, companyId: _companyId);
    }
    final rows = await fetchRemote();
    if (_lookupLocal != null) {
      unawaited(_lookupLocal.upsertLookups(
        cacheKey: cacheKey,
        rows: rows,
        idOf: (r) => r['id'] as String,
        clientId: _clientId,
        companyId: _companyId,
      ));
    }
    return rows;
  }

  @override
  Future<List<GrnModel>> listGrns({
    required String clientId,
    required String companyId,
    String? search,
    String? status,
    int     limit  = 50,
    int     offset = 0,
  }) {
    if (_isOffline && _local != null) {
      return _local.listGrns(
        clientId: clientId, companyId: companyId,
        search: search, status: status, limit: limit, offset: offset,
      );
    }
    return _remote.listGrns(
      clientId: clientId, companyId: companyId,
      search: search, status: status, limit: limit, offset: offset,
    );
  }

  @override
  Future<GrnModel?> getHeader({
    required String clientId,
    required String companyId,
    required String grnNo,
    String? grnDate,
  }) async {
    if (_isOffline && _local != null) {
      return _local.getHeader(clientId: clientId, companyId: companyId, grnNo: grnNo, grnDate: grnDate);
    }
    final header = await _remote.getHeader(clientId: clientId, companyId: companyId, grnNo: grnNo, grnDate: grnDate);
    if (header != null && _local != null) unawaited(_local.cacheHeader(header));
    return header;
  }

  @override
  Future<List<GrnLineModel>> getLines({
    required String clientId,
    required String companyId,
    required String grnNo,
    required String grnDate,
  }) async {
    if (_isOffline && _local != null) {
      return _local.getLines(clientId: clientId, companyId: companyId, grnNo: grnNo, grnDate: grnDate);
    }
    final lines = await _remote.getLines(clientId: clientId, companyId: companyId, grnNo: grnNo, grnDate: grnDate);
    if (_local != null) unawaited(_local.cacheLines(clientId, companyId, grnNo, grnDate, lines));
    return lines;
  }

  @override
  Future<List<GrnChargeLineModel>> getCharges({
    required String clientId,
    required String companyId,
    required String grnNo,
    required String grnDate,
  }) async {
    if (_isOffline && _local != null) {
      return _local.getCharges(clientId: clientId, companyId: companyId, grnNo: grnNo, grnDate: grnDate);
    }
    final charges = await _remote.getCharges(clientId: clientId, companyId: companyId, grnNo: grnNo, grnDate: grnDate);
    if (_local != null) unawaited(_local.cacheCharges(clientId, companyId, grnNo, grnDate, charges));
    return charges;
  }

  @override
  Future<List<Map<String, dynamic>>> getPostedVoucherLines({
    required String clientId,
    required String companyId,
    required String voucherNo,
    required String voucherDate,
  }) => _remote.getPostedVoucherLines(
        clientId: clientId, companyId: companyId, voucherNo: voucherNo, voucherDate: voucherDate);

  @override
  Future<String> save({
    required Map<String, dynamic> header,
    required List<Map<String, dynamic>> lines,
    required List<Map<String, dynamic>> batches,
    required List<Map<String, dynamic>> serials,
    required List<Map<String, dynamic>> charges,
    required String userId,
  }) => _remote.save(header: header, lines: lines, batches: batches, serials: serials, charges: charges, userId: userId);

  @override
  Future<void> cacheGrnLocally({
    required String effectiveGrnNo,
    required Map<String, dynamic> header,
    required List<Map<String, dynamic>> lines,
    required List<Map<String, dynamic>> batches,
    required List<Map<String, dynamic>> serials,
    required List<Map<String, dynamic>> charges,
  }) => _local?.cacheFromMaps(effectiveGrnNo, header, lines, batches, serials, charges) ?? Future.value();

  @override
  Future<void> approve({
    required String clientId,
    required String companyId,
    required String grnNo,
    required String grnDate,
    required String approvedBy,
  }) => _remote.approve(clientId: clientId, companyId: companyId, grnNo: grnNo, grnDate: grnDate, approvedBy: approvedBy);

  @override
  Future<List<Map<String, dynamic>>> getSuppliersWithOpenPos({
    required String clientId,
    required String companyId,
  }) => _remote.getSuppliersWithOpenPos(clientId: clientId, companyId: companyId);

  @override
  Future<List<Map<String, dynamic>>> getOpenPurchaseOrdersForSupplier({
    required String clientId,
    required String companyId,
    required String supplierId,
  }) => _remote.getOpenPurchaseOrdersForSupplier(clientId: clientId, companyId: companyId, supplierId: supplierId);

  @override
  Future<List<Map<String, dynamic>>> getPendingPoLines({
    required String clientId,
    required String companyId,
    required String orderNo,
    required String orderDate,
    String? excludeGrnNo,
  }) => _remote.getPendingPoLines(
        clientId: clientId, companyId: companyId, orderNo: orderNo, orderDate: orderDate, excludeGrnNo: excludeGrnNo);

  @override
  Future<List<Map<String, dynamic>>> getPoChargeLinesForOrder({
    required String clientId,
    required String companyId,
    required String orderNo,
    required String orderDate,
  }) => _remote.getPoChargeLinesForOrder(clientId: clientId, companyId: companyId, orderNo: orderNo, orderDate: orderDate);

  @override
  Future<List<Map<String, dynamic>>> getAdditionalCharges({
    required String clientId,
    required String companyId,
  }) => _cachedLookup(
        cacheKey: 'GRN_ADDITIONAL_CHARGES',
        fetchRemote: () => _remote.getAdditionalCharges(clientId: clientId, companyId: companyId),
      );

  @override
  Future<List<Map<String, dynamic>>> getProductsForPicker({
    required String clientId,
    required String companyId,
    String? search,
    ProductLookup? lookup,
  }) async {
    // Prefer the complete master sync. A previous online GRN can still
    // provide a small picker on devices without a synced catalog.
    if (_isOffline && _local != null && await _local.hasCatalog(clientId, companyId)) {
      return _local.getProductsForPicker(
        clientId: clientId, companyId: companyId, search: search, lookup: lookup,
      );
    }
    if (_isOffline && _lookupLocal != null) {
      final all = await _lookupLocal.getLookups(cacheKey: 'GRN_PRODUCT_PICKER', clientId: clientId, companyId: companyId);
      if (lookup != null) return lookup.matches(all, search ?? "");
      if (search == null || search.isEmpty) return all;
      final s = search.toLowerCase();
      return all.where((p) =>
          (p['product_code'] as String? ?? '').toLowerCase().contains(s) ||
          (p['product_name'] as String? ?? '').toLowerCase().contains(s)).toList();
    }
    final rows = await _remote.getProductsForPicker(clientId: clientId, companyId: companyId, search: search, lookup: lookup);
    if (lookup == null && _lookupLocal != null && (search == null || search.isEmpty)) {
      unawaited(_lookupLocal.upsertLookups(
        cacheKey: 'GRN_PRODUCT_PICKER', rows: rows, idOf: (r) => r['id'] as String,
        clientId: clientId, companyId: companyId,
      ));
    }
    return rows;
  }

  @override
  Future<Map<String, dynamic>?> getProductByBarcode({
    required String clientId,
    required String companyId,
    required String barcode,
  }) async {
    if (_isOffline && _local != null) {
      final rows = await getProductsForPicker(
        clientId: clientId, companyId: companyId, search: barcode,
        lookup: const ProductLookup(barcodes: true, partNumbers: false, exact: true),
      );
      return rows.singleOrNull;
    }
    return _remote.getProductByBarcode(clientId: clientId, companyId: companyId, barcode: barcode);
  }

  @override
  Future<List<Map<String, dynamic>>> getProductUoms(String productId) =>
      _isOffline && _local != null ? _local.getProductUoms(productId) : _remote.getProductUoms(productId);

  @override
  Future<List<Map<String, dynamic>>> getCommonMastersByType({
    required String clientId,
    required String companyId,
    required String typeKey,
  }) => _cachedLookup(
        cacheKey: 'GRN_COMMON_MASTERS_$typeKey',
        fetchRemote: () => _remote.getCommonMastersByType(clientId: clientId, companyId: companyId, typeKey: typeKey),
      );

  @override
  Future<List<Map<String, dynamic>>> getTaxGroups({
    required String clientId,
    required String companyId,
  }) => _cachedLookup(
        cacheKey: 'GRN_TAX_GROUPS',
        fetchRemote: () => _remote.getTaxGroups(clientId: clientId, companyId: companyId),
      );

  // Genuine offline gap (same class of bug found in Sales Invoice, migration
  // 088/089 session) — these two were remote-only with no cache branch at
  // all, unlike this repository's other lookups, which already go through
  // _cachedLookup. Now served from the shared TaxGroupMembersCache/
  // TaxRatesCache (core/sync/master_data_modules.dart's Products & Pricing
  // module) when the new local-ds instances are supplied.
  @override
  Future<Map<String, List<String>>> getTaxGroupMemberTaxIds(List<String> groupIds) async {
    if (_isOffline && _taxGroupMembersLocal != null) {
      return _taxGroupMembersLocal.getMemberTaxIds(groupIds);
    }
    return _remote.getTaxGroupMemberTaxIds(groupIds);
  }

  @override
  Future<Map<String, double>> getTaxRatesByIds({
    required List<String> taxIds,
    required String asOfDate,
  }) async {
    if (_isOffline && _taxRatesLocal != null) {
      return _taxRatesLocal.getRatesByIds(taxIds: taxIds, asOfDate: asOfDate);
    }
    return _remote.getTaxRatesByIds(taxIds: taxIds, asOfDate: asOfDate);
  }

  @override
  Future<double?> getExchangeRate({
    required String companyId,
    required String locationId,
    required String fromCurrency,
    required String toCurrency,
    required String rateDate,
  }) async {
    if (_isOffline) {
      return _pricing?.rate(
        companyId: companyId, locationId: locationId,
        fromCurrency: fromCurrency, toCurrency: toCurrency, rateDate: rateDate,
      );
    }
    return _remote.getExchangeRate(
        companyId: companyId, locationId: locationId,
        fromCurrency: fromCurrency, toCurrency: toCurrency, rateDate: rateDate,
    );
  }

  @override
  Future<double?> getProductLastCostPrice({
    required String productId,
    required String locationId,
  }) async {
    // The moving-average reference is advisory and only available online.
    if (_isOffline) return null;
    return _remote.getProductLastCostPrice(productId: productId, locationId: locationId);
  }

  @override
  Future<List<Map<String, dynamic>>> getUsers({
    required String clientId,
    required String companyId,
  }) => _cachedLookup(
        cacheKey: 'GRN_USERS',
        fetchRemote: () => _remote.getUsers(clientId: clientId, companyId: companyId),
      );
}
