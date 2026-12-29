import '../../providers/session_provider.dart';
import '../app_database.dart';
import 'generic_lookup_local_ds.dart';

/// Read-only inputs to Direct draft entry. Mirrors the as-of selection in
/// migration 179. Approval and final posting still belong to the server.
class OfflinePricingLocalDs {
  final GenericLookupLocalDs _cache;
  final UserSession _session;
  OfflinePricingLocalDs(AppDatabase db, this._session)
      : _cache = GenericLookupLocalDs(db);

  String _key(String kind) =>
      'DIRECT_$kind.${_session.clientId}.${_session.companyId}.${_session.userId}';

  Future<void> replacePrices(List<Map<String, dynamic>> prices) =>
      _cache.replaceLookups(
        cacheKey: _key('PRICES'),
        clientId: _session.clientId,
        companyId: _session.companyId,
        rows: prices,
        parentIdOf: (row) => row['product_id'] as String,
      );

  Future<void> replaceRates(List<Map<String, dynamic>> rates) =>
      _cache.replaceLookups(
        cacheKey: _key('RATES'),
        clientId: _session.clientId,
        companyId: _session.companyId,
        rows: rates,
        parentIdOf: (row) => row['location_id'] as String,
      );

  Future<double?> rate({
    required String companyId,
    required String locationId,
    required String fromCurrency,
    required String toCurrency,
    required String rateDate,
  }) async {
    if (companyId != _session.companyId ||
        fromCurrency.isEmpty ||
        toCurrency.isEmpty) {
      return null;
    }
    if (fromCurrency == toCurrency) return 1;
    final config = await _cache.getLookupById(
        cacheKey: 'COMPANY_CURRENCY_CONFIG',
        id: companyId,
        clientId: _session.clientId,
        companyId: companyId);
    final base = config?['base_currency'] as String?;
    if (base == null || base.isEmpty) return null;
    final rates = await _cache.getLookups(
        cacheKey: _key('RATES'),
        clientId: _session.clientId,
        companyId: companyId,
        parentId: locationId);

    double? leg(String currency) {
      if (currency == base) return 1;
      // Sync preserves rate_date descending. Dates are ISO calendar dates.
      final row = rates
          .where((r) =>
              r['from_currency'] == base &&
              r['to_currency'] == currency &&
              (r['rate_date'] as String).compareTo(rateDate) <= 0)
          .firstOrNull;
      final value = (row?['exchange_rate'] as num?)?.toDouble();
      return value != null && value.isFinite && value > 0 ? value : null;
    }

    final from = leg(fromCurrency);
    final to = leg(toCurrency);
    return from == null || to == null ? null : to / from;
  }

  Future<Map<String, dynamic>?> activePrice({
    required String clientId,
    required String companyId,
    required String locationId,
    required String productId,
    required String uomId,
    required String? customerId,
    required String asOfDate,
    required String currencyCode,
  }) async {
    if (companyId != _session.companyId || clientId != _session.clientId) {
      return null;
    }
    final rows = await _cache.getLookups(
        cacheKey: _key('PRICES'),
        clientId: clientId,
        companyId: companyId,
        parentId: productId);
    // The server returns only approved, undeleted rows, already ordered by
    // effective_date then created_at descending. A customer price wins even
    // if the generic price is newer.
    final eligible = rows.where((r) =>
        r['location_id'] == locationId &&
        r['uom_id'] == uomId &&
        (r['effective_date'] as String).compareTo(asOfDate) <= 0);
    final specific = customerId == null || customerId.isEmpty
        ? null
        : eligible
            .where((r) =>
                r['price_type'] == 'CUSTOMER' && r['customer_id'] == customerId)
            .firstOrNull;
    final price = specific ??
        eligible
            .where(
                (r) => r['price_type'] == 'GENERIC' && r['customer_id'] == null)
            .firstOrNull;
    if (price == null) return null;
    final native = price['header']?['currency']?['currency_id'] as String?;
    if (native == null) return null;
    final conversion = await rate(
        companyId: companyId,
        locationId: locationId,
        fromCurrency: native,
        toCurrency: currencyCode,
        rateDate: asOfDate);
    if (conversion == null) return null;
    return {
      'selling_price': (price['selling_price'] as num) * conversion,
      'entry_no': price['entry_no'],
      'effective_date': price['effective_date'],
      'price_type': price['price_type'],
      'is_tax_inclusive': price['is_tax_inclusive'],
    };
  }
}
