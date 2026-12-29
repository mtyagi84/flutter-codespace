import 'package:drift/drift.dart';
import '../app_database.dart';
import 'generic_lookup_local_ds.dart';

/// Local datasource for [AccountsCache]. Extracted from the inline Drift
/// code that used to live directly in `accountsProvider`
/// (core/providers/master_cache_providers.dart) so the same read/write
/// logic can be reused by the new Customers/Suppliers master-data sync
/// module and by Sales Invoice's `getCustomerDetails` offline fallback,
/// without duplicating the query shape a second time.
class AccountsLocalDs {
  final AppDatabase _db;
  AccountsLocalDs(this._db);

  Future<List<Map<String, dynamic>>> getAccounts({
    required String clientId,
    required String companyId,
  }) async {
    final rows = await (_db.select(_db.accountsCache)
          ..where((t) => t.clientId.equals(clientId))
          ..where((t) => t.companyId.equals(companyId))
          ..where((t) => t.isActive.equals(true)))
        .get();
    final permissions = await GenericLookupLocalDs(_db).getLookups(
      cacheKey: 'ACCOUNT_POSTING_FLAGS', clientId: clientId, companyId: companyId,
    );
    final allowed = {for (final r in permissions) if (r['posting_allowed'] == true) r['id']};
    return [
      for (final row in rows) {..._toPickerMap(row), 'posting_allowed': allowed.contains(row.id)},
    ];
  }

  /// Full detail read for one account — backs Sales Invoice's
  /// `getCustomerDetails` offline fallback.
  Future<Map<String, dynamic>?> getById(String id) async {
    final row = await (_db.select(_db.accountsCache)..where((t) => t.id.equals(id))).getSingleOrNull();
    if (row == null) return null;
    return {
      'id': row.id,
      'account_code': row.accountCode,
      'account_name': row.accountName,
      'credit_limit': row.creditLimit,
      'credit_days': row.creditDays,
      'is_credit_blocked': row.isCreditBlocked,
      'phone': row.phone,
      'email': row.email,
      'address_line1': row.addressLine1,
      'address_line2': row.addressLine2,
      'rim_currencies': {'currency_id': row.accountCurrency},
    };
  }

  Future<void> upsertAccounts(List<Map<String, dynamic>> accounts, {required String clientId, required String companyId}) async {
    // Both callers supply a full snapshot. Keep posting eligibility in the
    // existing lookup table. Old caches without this flag fail closed.
    await _db.transaction(() async {
      await GenericLookupLocalDs(_db).replaceLookups(
        cacheKey: 'ACCOUNT_POSTING_FLAGS', clientId: clientId, companyId: companyId,
        rows: [
          for (final a in accounts)
            if (a['posting_allowed'] == true) {'id': a['id'], 'posting_allowed': true},
        ],
      );
      await _writeAccounts(accounts, clientId, companyId);
    });
  }

  Future<void> _writeAccounts(List<Map<String, dynamic>> accounts, String clientId, String companyId) async {
    final now = DateTime.now();
    await _db.batch((batch) {
      for (final a in accounts) {
        final parentRel = a['parent'];
        final currRel = a['rim_currencies'];
        batch.insert(
          _db.accountsCache,
          AccountsCacheCompanion.insert(
            id: a['id'] as String,
            clientId: clientId,
            companyId: companyId,
            accountCode: a['account_code'] as String? ?? '',
            accountName: a['account_name'] as String? ?? '',
            accountNature: a['account_nature'] as String? ?? '',
            parentName: Value(parentRel is Map ? (parentRel['account_name'] as String? ?? '') : ''),
            accountCurrency: Value(currRel is Map ? (currRel['currency_id'] as String? ?? '') : ''),
            creditLimit: Value((a['credit_limit'] as num?)?.toDouble()),
            creditDays: Value(a['credit_days'] as int?),
            isCreditBlocked: Value(a['is_credit_blocked'] as bool?),
            phone: Value(a['phone'] as String?),
            email: Value(a['email'] as String?),
            addressLine1: Value(a['address_line1'] as String?),
            addressLine2: Value(a['address_line2'] as String?),
            cachedAt: Value(now),
          ),
          mode: InsertMode.insertOrReplace,
        );
      }
    });
  }

  Map<String, dynamic> _toPickerMap(AccountsCacheEntry r) => {
        'id': r.id,
        'account_code': r.accountCode,
        'account_name': r.accountName,
        'account_nature': r.accountNature,
        'parent': {'account_name': r.parentName},
        'rim_currencies': {'currency_id': r.accountCurrency},
      };
}
