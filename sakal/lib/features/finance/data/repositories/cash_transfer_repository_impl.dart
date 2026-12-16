import '../../domain/repositories/cash_transfer_repository.dart';
import '../datasources/cash_transfer_local_ds.dart';
import '../datasources/cash_transfer_remote_ds.dart';
import '../models/cash_transfer_model.dart';

class CashTransferRepositoryImpl implements CashTransferRepository {
  final CashTransferRemoteDs _remote;
  final CashTransferLocalDs? _local; // null on Flutter Web (no Drift)
  final bool _isOffline;

  CashTransferRepositoryImpl(this._remote, this._local, this._isOffline);

  @override
  Future<List<CashTransferHeader>> listTransfers({
    required String clientId,
    required String companyId,
    String? search,
    String? status,
    int limit = 50,
    int offset = 0,
  }) {
    if (_isOffline && _local != null) {
      return _local.listTransfers(clientId: clientId, companyId: companyId, search: search, status: status, limit: limit, offset: offset);
    }
    return _remote.listTransfers(clientId: clientId, companyId: companyId, search: search, status: status, limit: limit, offset: offset);
  }

  @override
  Future<Map<String, dynamic>?> getTransfer({
    required String clientId,
    required String companyId,
    required String transferNo,
  }) {
    if (_isOffline && _local != null) {
      return _local.getTransfer(clientId: clientId, companyId: companyId, transferNo: transferNo);
    }
    return _remote.getTransfer(clientId: clientId, companyId: companyId, transferNo: transferNo);
  }

  @override
  Future<void> cacheTransferLocally({required String effectiveTransferNo, required Map<String, dynamic> header}) =>
      _local?.cacheFromMap(effectiveTransferNo, header) ?? Future.value();

  // Everything below is online-only: approval and the receiving side need the
  // live ledger and live list of pending transfers.
  @override
  Future<List<Map<String, dynamic>>> getReceivableTransfers({
    required String clientId,
    required String companyId,
    required List<String> toLocationIds,
  }) => _remote.getReceivableTransfers(clientId: clientId, companyId: companyId, toLocationIds: toLocationIds);

  @override
  Future<String> saveTransfer({required Map<String, dynamic> header, required String userId}) =>
      _remote.saveTransfer(header: header, userId: userId);

  @override
  Future<void> approveTransfer({
    required String clientId,
    required String companyId,
    required String transferNo,
    required String transferDate,
    required String approvedBy,
  }) => _remote.approveTransfer(clientId: clientId, companyId: companyId, transferNo: transferNo, transferDate: transferDate, approvedBy: approvedBy);

  @override
  Future<List<TransferReceiptHeader>> listReceipts({
    required String clientId,
    required String companyId,
    String? search,
    String? status,
    int limit = 50,
    int offset = 0,
  }) => _remote.listReceipts(clientId: clientId, companyId: companyId, search: search, status: status, limit: limit, offset: offset);

  @override
  Future<Map<String, dynamic>?> getReceipt({
    required String clientId,
    required String companyId,
    required String receiptNo,
  }) => _remote.getReceipt(clientId: clientId, companyId: companyId, receiptNo: receiptNo);

  @override
  Future<String> saveReceipt({required Map<String, dynamic> header, required String userId}) =>
      _remote.saveReceipt(header: header, userId: userId);

  @override
  Future<void> approveReceipt({
    required String clientId,
    required String companyId,
    required String receiptNo,
    required String receiptDate,
    required String approvedBy,
  }) => _remote.approveReceipt(clientId: clientId, companyId: companyId, receiptNo: receiptNo, receiptDate: receiptDate, approvedBy: approvedBy);

  @override
  Future<double?> getExchangeRate({
    required String companyId,
    required String locationId,
    required String fromCurrency,
    required String toCurrency,
    required String rateDate,
  }) => _remote.getExchangeRate(companyId: companyId, locationId: locationId, fromCurrency: fromCurrency, toCurrency: toCurrency, rateDate: rateDate);
}
