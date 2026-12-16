import 'package:dio/dio.dart';
import '../../../../core/network/dio_client.dart';
import '../models/cash_transfer_model.dart';

class CashTransferRemoteDs {
  final Dio _dio = DioClient.instance;

  static const _transferSelect = '*,'
      'from_location:ric_locations!from_location_id(location_name),'
      'to_location:ric_locations!to_location_id(location_name),'
      'from_account:rim_accounts!from_account_id(account_code,account_name),'
      'currency:rim_currencies!currency_id(currency_id),'
      'created_by_user:rim_users!created_by(full_name),'
      'approved_by_user:rim_users!approved_by(full_name)';

  static const _receiptSelect = '*,'
      'from_location:ric_locations!from_location_id(location_name),'
      'to_location:ric_locations!to_location_id(location_name),'
      'to_account:rim_accounts!to_account_id(account_code,account_name),'
      'currency:rim_currencies!currency_id(currency_id),'
      'created_by_user:rim_users!created_by(full_name),'
      'approved_by_user:rim_users!approved_by(full_name)';

  // ── Cash Transfer ─────────────────────────────────────────────────────────

  Future<List<CashTransferHeader>> listTransfers({
    required String clientId,
    required String companyId,
    String? search,
    String? status,
    int limit = 50,
    int offset = 0,
  }) async {
    final params = <String, dynamic>{
      'client_id': 'eq.$clientId',
      'company_id': 'eq.$companyId',
      'is_deleted': 'eq.false',
      'select': _transferSelect,
      'order': 'transfer_date.desc,transfer_no.desc',
      'limit': '$limit',
      'offset': '$offset',
    };
    if (status != null && status.isNotEmpty) params['status'] = 'eq.$status';
    if (search != null && search.isNotEmpty) {
      params['or'] = '(transfer_no.ilike.*$search*,reference_no.ilike.*$search*)';
    }
    final res = await _dio.get('/rih_cash_transfers', queryParameters: params);
    return (res.data as List).map((j) => CashTransferHeader.fromJson(j as Map<String, dynamic>)).toList();
  }

  Future<Map<String, dynamic>?> getTransfer({
    required String clientId,
    required String companyId,
    required String transferNo,
  }) async {
    final res = await _dio.get('/rih_cash_transfers', queryParameters: {
      'client_id': 'eq.$clientId', 'company_id': 'eq.$companyId',
      'transfer_no': 'eq.$transferNo', 'is_deleted': 'eq.false',
      'select': _transferSelect, 'order': 'transfer_date.desc', 'limit': '1',
    });
    final list = res.data as List;
    return list.isNotEmpty ? list.first as Map<String, dynamic> : null;
  }

  /// Approved transfers addressed to [toLocationIds] that have no receipt yet.
  Future<List<Map<String, dynamic>>> getReceivableTransfers({
    required String clientId,
    required String companyId,
    required List<String> toLocationIds,
  }) async {
    if (toLocationIds.isEmpty) return const [];
    final res = await _dio.get('/rih_cash_transfers', queryParameters: {
      'client_id': 'eq.$clientId', 'company_id': 'eq.$companyId',
      'status': 'eq.APPROVED', 'is_deleted': 'eq.false',
      'to_location_id': 'in.(${toLocationIds.join(',')})',
      'select': _transferSelect, 'order': 'transfer_date.asc,transfer_no.asc',
    });
    final transfers = List<Map<String, dynamic>>.from(res.data as List);
    if (transfers.isEmpty) return transfers;
    // A transfer with a draft receipt is still APPROVED; leave those out.
    final taken = await _dio.get('/rih_cash_transfer_receipts', queryParameters: {
      'client_id': 'eq.$clientId', 'company_id': 'eq.$companyId', 'is_deleted': 'eq.false',
      'source_transfer_no': 'in.(${transfers.map((t) => '"${t['transfer_no']}"').join(',')})',
      'select': 'source_transfer_no,source_transfer_date',
    });
    final takenKeys = (taken.data as List)
        .map((r) => '${(r as Map)['source_transfer_no']}|${r['source_transfer_date']}')
        .toSet();
    return transfers.where((t) => !takenKeys.contains('${t['transfer_no']}|${t['transfer_date']}')).toList();
  }

  Future<String> saveTransfer({required Map<String, dynamic> header, required String userId}) async {
    final res = await _dio.post('/rpc/fn_save_cash_transfer', data: {'p_header': header, 'p_user_id': userId});
    return res.data as String;
  }

  Future<void> approveTransfer({
    required String clientId,
    required String companyId,
    required String transferNo,
    required String transferDate,
    required String approvedBy,
  }) async {
    await _dio.post('/rpc/fn_approve_cash_transfer', data: {
      'p_client_id': clientId, 'p_company_id': companyId,
      'p_transfer_no': transferNo, 'p_transfer_date': transferDate, 'p_approved_by': approvedBy,
    });
  }

  // ── Cash Transfer Receipt ─────────────────────────────────────────────────

  Future<List<TransferReceiptHeader>> listReceipts({
    required String clientId,
    required String companyId,
    String? search,
    String? status,
    int limit = 50,
    int offset = 0,
  }) async {
    final params = <String, dynamic>{
      'client_id': 'eq.$clientId',
      'company_id': 'eq.$companyId',
      'is_deleted': 'eq.false',
      'select': _receiptSelect,
      'order': 'receipt_date.desc,receipt_no.desc',
      'limit': '$limit',
      'offset': '$offset',
    };
    if (status != null && status.isNotEmpty) params['status'] = 'eq.$status';
    if (search != null && search.isNotEmpty) {
      params['or'] = '(receipt_no.ilike.*$search*,source_transfer_no.ilike.*$search*,reference_no.ilike.*$search*)';
    }
    final res = await _dio.get('/rih_cash_transfer_receipts', queryParameters: params);
    return (res.data as List).map((j) => TransferReceiptHeader.fromJson(j as Map<String, dynamic>)).toList();
  }

  Future<Map<String, dynamic>?> getReceipt({
    required String clientId,
    required String companyId,
    required String receiptNo,
  }) async {
    final res = await _dio.get('/rih_cash_transfer_receipts', queryParameters: {
      'client_id': 'eq.$clientId', 'company_id': 'eq.$companyId',
      'receipt_no': 'eq.$receiptNo', 'is_deleted': 'eq.false',
      'select': _receiptSelect, 'order': 'receipt_date.desc', 'limit': '1',
    });
    final list = res.data as List;
    return list.isNotEmpty ? list.first as Map<String, dynamic> : null;
  }

  Future<String> saveReceipt({required Map<String, dynamic> header, required String userId}) async {
    final res = await _dio.post('/rpc/fn_save_cash_transfer_receipt', data: {'p_header': header, 'p_user_id': userId});
    return res.data as String;
  }

  Future<void> approveReceipt({
    required String clientId,
    required String companyId,
    required String receiptNo,
    required String receiptDate,
    required String approvedBy,
  }) async {
    await _dio.post('/rpc/fn_approve_cash_transfer_receipt', data: {
      'p_client_id': clientId, 'p_company_id': companyId,
      'p_receipt_no': receiptNo, 'p_receipt_date': receiptDate, 'p_approved_by': approvedBy,
    });
  }

  // ── Shared ────────────────────────────────────────────────────────────────

  Future<double?> getExchangeRate({
    required String companyId,
    required String locationId,
    required String fromCurrency,
    required String toCurrency,
    required String rateDate,
  }) async {
    try {
      final res = await _dio.post('/rpc/fn_get_exchange_rate', data: {
        'p_company_id': companyId, 'p_location_id': locationId,
        'p_from_currency': fromCurrency, 'p_to_currency': toCurrency,
        'p_rate_date': rateDate, 'p_rate_type': 'MID',
      });
      return (res.data as num?)?.toDouble();
    } on DioException {
      return null;
    }
  }
}
