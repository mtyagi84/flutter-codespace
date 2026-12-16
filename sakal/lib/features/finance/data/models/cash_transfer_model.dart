/// List row for Cash Transfer (244_cash_transfer_receipt.sql). Reads both the
/// remote shape (PostgREST embeds) and the local cache's flat columns.
class CashTransferHeader {
  final String transferNo;
  final String transferDate;
  final String fromLocationName;
  final String toLocationName;
  final String currencyCode;
  final double amount;
  final String status;
  final String receiptNo;

  const CashTransferHeader({
    required this.transferNo,
    required this.transferDate,
    required this.fromLocationName,
    required this.toLocationName,
    required this.currencyCode,
    required this.amount,
    required this.status,
    required this.receiptNo,
  });

  factory CashTransferHeader.fromJson(Map<String, dynamic> j) {
    final from = j['from_location'] as Map<String, dynamic>?;
    final to = j['to_location'] as Map<String, dynamic>?;
    final ccy = j['currency'] as Map<String, dynamic>?;
    return CashTransferHeader(
      transferNo:       j['transfer_no'] as String? ?? '',
      transferDate:     j['transfer_date'] as String? ?? '',
      fromLocationName: from?['location_name'] as String? ?? j['from_location_name'] as String? ?? '',
      toLocationName:   to?['location_name'] as String? ?? j['to_location_name'] as String? ?? '',
      currencyCode:     ccy?['currency_id'] as String? ?? j['currency_code'] as String? ?? '',
      amount:           (j['amount'] as num? ?? 0).toDouble(),
      status:           j['status'] as String? ?? 'DRAFT',
      receiptNo:        j['receipt_no'] as String? ?? '',
    );
  }
}

/// List row for Cash Transfer Receipt.
class TransferReceiptHeader {
  final String receiptNo;
  final String receiptDate;
  final String sourceTransferNo;
  final String fromLocationName;
  final String toLocationName;
  final String currencyCode;
  final double amount;
  final String status;

  const TransferReceiptHeader({
    required this.receiptNo,
    required this.receiptDate,
    required this.sourceTransferNo,
    required this.fromLocationName,
    required this.toLocationName,
    required this.currencyCode,
    required this.amount,
    required this.status,
  });

  factory TransferReceiptHeader.fromJson(Map<String, dynamic> j) {
    final from = j['from_location'] as Map<String, dynamic>?;
    final to = j['to_location'] as Map<String, dynamic>?;
    final ccy = j['currency'] as Map<String, dynamic>?;
    return TransferReceiptHeader(
      receiptNo:        j['receipt_no'] as String? ?? '',
      receiptDate:      j['receipt_date'] as String? ?? '',
      sourceTransferNo: j['source_transfer_no'] as String? ?? '',
      fromLocationName: from?['location_name'] as String? ?? '',
      toLocationName:   to?['location_name'] as String? ?? '',
      currencyCode:     ccy?['currency_id'] as String? ?? '',
      amount:           (j['amount'] as num? ?? 0).toDouble(),
      status:           j['status'] as String? ?? 'DRAFT',
    );
  }
}
