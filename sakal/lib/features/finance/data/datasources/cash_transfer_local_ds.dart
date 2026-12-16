import 'package:drift/drift.dart' show Value, OrderingTerm;
import '../../../../core/database/app_database.dart';
import '../models/cash_transfer_model.dart';

class CashTransferLocalDs {
  final AppDatabase _db;
  CashTransferLocalDs(this._db);

  Future<List<CashTransferHeader>> listTransfers({
    required String clientId,
    required String companyId,
    String? search,
    String? status,
    int limit = 50,
    int offset = 0,
  }) async {
    final q = _db.select(_db.cashTransfersCache)
      ..where((t) => t.clientId.equals(clientId))
      ..where((t) => t.companyId.equals(companyId))
      ..where((t) => t.isDeleted.equals(false))
      ..orderBy([(t) => OrderingTerm.desc(t.transferDate), (t) => OrderingTerm.desc(t.transferNo)]);
    if (status != null && status.isNotEmpty) q.where((t) => t.status.equals(status));
    var rows = (await q.get()).map((r) => CashTransferHeader.fromJson(_toMap(r))).toList();
    if (search != null && search.isNotEmpty) {
      final s = search.toLowerCase();
      rows = rows.where((r) => r.transferNo.toLowerCase().contains(s)).toList();
    }
    return rows.skip(offset).take(limit).toList();
  }

  Future<Map<String, dynamic>?> getTransfer({
    required String clientId,
    required String companyId,
    required String transferNo,
  }) async {
    final row = await (_db.select(_db.cashTransfersCache)
          ..where((t) => t.clientId.equals(clientId))
          ..where((t) => t.companyId.equals(companyId))
          ..where((t) => t.transferNo.equals(transferNo))
          ..where((t) => t.isDeleted.equals(false))
          ..limit(1))
        .getSingleOrNull();
    return row == null ? null : _toMap(row);
  }

  /// [header] is the save payload plus display-only keys (location/account/
  /// currency names) the screen adds so an offline list can show them.
  Future<void> cacheFromMap(String effectiveTransferNo, Map<String, dynamic> header) async {
    await _db.into(_db.cashTransfersCache).insertOnConflictUpdate(
          CashTransfersCacheCompanion.insert(
            clientId: header['client_id'] as String? ?? '',
            companyId: header['company_id'] as String? ?? '',
            transferNo: effectiveTransferNo,
            transferDate: header['transfer_date'] as String? ?? '',
            fromLocationId: header['from_location_id'] as String? ?? '',
            fromLocationName: Value(header['from_location_name'] as String? ?? ''),
            toLocationId: header['to_location_id'] as String? ?? '',
            toLocationName: Value(header['to_location_name'] as String? ?? ''),
            fromAccountId: header['from_account_id'] as String? ?? '',
            fromAccountCode: Value(header['from_account_code'] as String? ?? ''),
            fromAccountName: Value(header['from_account_name'] as String? ?? ''),
            currencyId: header['currency_id'] as String? ?? '',
            currencyCode: Value(header['currency_code'] as String? ?? ''),
            amount: Value((header['amount'] as num? ?? 0).toDouble()),
            rateToBase: Value((header['rate_to_base'] as num? ?? 1).toDouble()),
            rateToLocal: Value((header['rate_to_local'] as num? ?? 1).toDouble()),
            referenceNo: Value(header['reference_no'] as String? ?? ''),
            remarks: Value(header['remarks'] as String? ?? ''),
            status: const Value('DRAFT'),
            isDeleted: const Value(false),
            cachedAt: Value(DateTime.now()),
          ),
        );
  }

  Map<String, dynamic> _toMap(CashTransferCacheEntry r) => {
        'client_id': r.clientId,
        'company_id': r.companyId,
        'transfer_no': r.transferNo,
        'transfer_date': r.transferDate,
        'from_location_id': r.fromLocationId,
        'from_location': {'location_name': r.fromLocationName},
        'to_location_id': r.toLocationId,
        'to_location': {'location_name': r.toLocationName},
        'from_account_id': r.fromAccountId,
        'from_account': {'account_code': r.fromAccountCode, 'account_name': r.fromAccountName},
        'currency_id': r.currencyId,
        'currency': {'currency_id': r.currencyCode},
        'amount': r.amount,
        'rate_to_base': r.rateToBase,
        'rate_to_local': r.rateToLocal,
        'reference_no': r.referenceNo,
        'remarks': r.remarks,
        'status': r.status,
      };
}
