import '../../data/models/cash_transfer_model.dart';

/// Cash Transfer (offline-capable DRAFT save) and Cash Transfer Receipt
/// (online-only) — migration 244.
abstract class CashTransferRepository {
  Future<List<CashTransferHeader>> listTransfers({
    required String clientId,
    required String companyId,
    String? search,
    String? status,
    int limit = 50,
    int offset = 0,
  });

  Future<Map<String, dynamic>?> getTransfer({
    required String clientId,
    required String companyId,
    required String transferNo,
  });

  Future<List<Map<String, dynamic>>> getReceivableTransfers({
    required String clientId,
    required String companyId,
    required List<String> toLocationIds,
  });

  Future<String> saveTransfer({required Map<String, dynamic> header, required String userId});

  Future<void> approveTransfer({
    required String clientId,
    required String companyId,
    required String transferNo,
    required String transferDate,
    required String approvedBy,
  });

  Future<void> cacheTransferLocally({required String effectiveTransferNo, required Map<String, dynamic> header});

  Future<List<TransferReceiptHeader>> listReceipts({
    required String clientId,
    required String companyId,
    String? search,
    String? status,
    int limit = 50,
    int offset = 0,
  });

  Future<Map<String, dynamic>?> getReceipt({
    required String clientId,
    required String companyId,
    required String receiptNo,
  });

  Future<String> saveReceipt({required Map<String, dynamic> header, required String userId});

  Future<void> approveReceipt({
    required String clientId,
    required String companyId,
    required String receiptNo,
    required String receiptDate,
    required String approvedBy,
  });

  Future<double?> getExchangeRate({
    required String companyId,
    required String locationId,
    required String fromCurrency,
    required String toCurrency,
    required String rateDate,
  });
}
