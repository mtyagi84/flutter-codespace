import 'package:drift/drift.dart';

/// Offline cache for Cash Transfers (244_cash_transfer_receipt.sql) — a shop
/// can save its day-close transfer as a DRAFT without a connection; Approve
/// and the receiving side (Cash Transfer Receipt) stay online-only.
/// Offline-created rows use a generateLocalId() placeholder transferNo until
/// SyncEngine renames it to the server-assigned number.
@DataClassName('CashTransferCacheEntry')
class CashTransfersCache extends Table {
  TextColumn get clientId => text()();
  TextColumn get companyId => text()();
  TextColumn get transferNo => text()();
  TextColumn get transferDate => text()(); // 'YYYY-MM-DD'
  TextColumn get fromLocationId => text()();
  TextColumn get fromLocationName => text().withDefault(const Constant(''))();
  TextColumn get toLocationId => text()();
  TextColumn get toLocationName => text().withDefault(const Constant(''))();
  TextColumn get fromAccountId => text()();
  TextColumn get fromAccountCode => text().withDefault(const Constant(''))();
  TextColumn get fromAccountName => text().withDefault(const Constant(''))();
  TextColumn get currencyId => text()();
  TextColumn get currencyCode => text().withDefault(const Constant(''))();
  RealColumn get amount => real().withDefault(const Constant(0.0))();
  RealColumn get rateToBase => real().withDefault(const Constant(1.0))();
  RealColumn get rateToLocal => real().withDefault(const Constant(1.0))();
  TextColumn get referenceNo => text().withDefault(const Constant(''))();
  TextColumn get remarks => text().withDefault(const Constant(''))();
  TextColumn get status => text().withDefault(const Constant('DRAFT'))();
  BoolColumn get isDeleted => boolean().withDefault(const Constant(false))();
  DateTimeColumn get cachedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {clientId, companyId, transferNo, transferDate};
}
