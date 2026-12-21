import '../../data/models/exchange_rate_model.dart';

abstract class ExchangeRateRepository {
  Future<List<ExchangeRateModel>> getRates({
    required String clientId,
    required String companyId,
    required String locationId,
    required String rateDate,
  });

  Future<List<ExchangeRateModel>> getPreviousRates({
    required String clientId,
    required String companyId,
    required String locationId,
    required String beforeDate,
  });

  Future<void> saveRates(List<Map<String, dynamic>> payload);

  /// Every live rate for [rateDate] across all locations — lets the copy
  /// dialog show what each location already has.
  Future<List<ExchangeRateModel>> getRatesForDate({
    required String clientId,
    required String companyId,
    required String rateDate,
  });

  /// Copies [fromLocationId]'s rates for [rateDate] to [toLocationIds]
  /// (migration 250). [skipExisting] leaves a pair the target already has.
  /// Returns {locations, written, skipped}.
  Future<Map<String, dynamic>> copyToLocations({
    required String clientId,
    required String companyId,
    required String fromLocationId,
    required String rateDate,
    required List<String> toLocationIds,
    required bool skipExisting,
    required String userId,
  });
}
