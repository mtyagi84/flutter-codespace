import 'dart:convert';
import 'package:drift/drift.dart';
import '../app_database.dart';

/// Local datasource for [GenericLookupCache] — the shared cache table for
/// simple reference-data picker lists (Currencies, Locations, Countries, PO
/// tax groups, etc). See generic_lookup_cache_table.dart for why this is one
/// shared table instead of a dedicated one per lookup.
class GenericLookupLocalDs {
  final AppDatabase _db;
  GenericLookupLocalDs(this._db);

  Future<List<Map<String, dynamic>>> getLookups({
    required String cacheKey,
    String? clientId,
    String? companyId,
    String? parentId,
  }) async {
    final q = _db.select(_db.genericLookupCache)
      ..where((t) => t.cacheKey.equals(cacheKey))
      ..orderBy([(t) => OrderingTerm.asc(t.sortOrder), (t) => OrderingTerm.asc(t.label)]);
    if (clientId != null) q.where((t) => t.clientId.equals(clientId));
    if (companyId != null) q.where((t) => t.companyId.equals(companyId));
    if (parentId != null) q.where((t) => t.parentId.equals(parentId));
    final rows = await q.get();
    return rows.map((r) => jsonDecode(r.dataJson) as Map<String, dynamic>).toList();
  }

  /// Single-row-by-PK read — for per-user rows like a Quick Invoice Setup
  /// entry or sales-controls row, where `getLookups`' client/company/parent
  /// filters aren't precise enough (id IS the discriminator).
  Future<Map<String, dynamic>?> getLookupById({
    required String cacheKey,
    required String id,
    String? clientId,
    String? companyId,
  }) async {
    final row = await (_db.select(_db.genericLookupCache)
          ..where((t) => t.cacheKey.equals(cacheKey))
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    if (row == null || (clientId != null && row.clientId != clientId) ||
        (companyId != null && row.companyId != companyId)) {
      return null;
    }
    return jsonDecode(row.dataJson) as Map<String, dynamic>;
  }

  /// Replace a complete scoped result, including empty lists after revocation.
  Future<void> replaceLookups({
    required String cacheKey,
    required String clientId,
    required String companyId,
    required List<Map<String, dynamic>> rows,
    String Function(Map<String, dynamic>)? parentIdOf,
  }) => _db.transaction(() async {
    await (_db.delete(_db.genericLookupCache)
          ..where((t) => t.cacheKey.equals(cacheKey))
          ..where((t) => t.clientId.equals(clientId))
          ..where((t) => t.companyId.equals(companyId)))
        .go();
    final now = DateTime.now();
    await _db.batch((batch) {
      for (final (index, row) in rows.indexed) {
        batch.insert(_db.genericLookupCache, GenericLookupCacheCompanion.insert(
          cacheKey: cacheKey, id: row['id'] as String,
          clientId: Value(clientId), companyId: Value(companyId),
          parentId: Value(parentIdOf?.call(row) ?? ''), sortOrder: Value(index),
          dataJson: Value(jsonEncode(row)), cachedAt: Value(now),
        ));
      }
    });
  });

  /// A complete per-user read may be empty if the assignment was removed.
  Future<void> replaceUserLookup({
    required String cacheKey, required String userId, required String clientId,
    required String companyId, required Map<String, dynamic>? row,
  }) async {
    if (row != null) {
      return upsertLookups(cacheKey: cacheKey, clientId: clientId,
        companyId: companyId, rows: [row], idOf: (_) => userId);
    }
    await (_db.delete(_db.genericLookupCache)
      ..where((t) => t.cacheKey.equals(cacheKey) & t.id.equals(userId)
        & t.clientId.equals(clientId) & t.companyId.equals(companyId))).go();
  }

  Future<void> upsertLookups({
    required String cacheKey,
    required List<Map<String, dynamic>> rows,
    required String Function(Map<String, dynamic>) idOf,
    String Function(Map<String, dynamic>)? labelOf,
    String Function(Map<String, dynamic>)? parentIdOf,
    int Function(Map<String, dynamic>)? sortOrderOf,
    String clientId = '',
    String companyId = '',
  }) async {
    final now = DateTime.now();
    for (final row in rows) {
      await _db.into(_db.genericLookupCache).insertOnConflictUpdate(
            GenericLookupCacheCompanion.insert(
              cacheKey:  cacheKey,
              id:        idOf(row),
              clientId:  Value(clientId),
              companyId: Value(companyId),
              label:     Value(labelOf?.call(row) ?? ''),
              parentId:  Value(parentIdOf?.call(row) ?? ''),
              sortOrder: Value(sortOrderOf?.call(row) ?? 0),
              dataJson:  Value(jsonEncode(row)),
              cachedAt:  Value(now),
            ),
          );
    }
  }
}
