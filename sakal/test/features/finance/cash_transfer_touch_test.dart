import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakal/core/providers/master_cache_providers.dart';
import 'package:sakal/core/router/route_names.dart';
import 'package:sakal/core/sync/sync_engine.dart';
import 'package:sakal/core/widgets/mobile_document_widgets.dart';
import 'package:sakal/features/finance/data/models/cash_transfer_model.dart';
import 'package:sakal/features/finance/domain/repositories/cash_transfer_repository.dart';
import 'package:sakal/features/finance/presentation/providers/cash_transfer_providers.dart';
import 'package:sakal/features/finance/presentation/screens/cash_transfer_entry_screen.dart';
import 'package:sakal/features/finance/presentation/screens/cash_transfer_list_screen.dart';
import 'package:sakal/features/finance/presentation/screens/cash_transfer_receipt_entry_screen.dart';
import 'package:sakal/features/finance/presentation/screens/cash_transfer_receipt_list_screen.dart';

import 'finance_touch_helpers.dart';

Map<String, dynamic> _transfer(String no, {String status = 'DRAFT'}) => {
      'transfer_no': no,
      'transfer_date': '2027-01-01',
      'status': status,
      'from_location_id': 'loc-001',
      'to_location_id': 'loc-002',
      'from_location': {'location_name': 'Central store'},
      'to_location': {'location_name': 'East store'},
      'from_account_id': 'cash',
      'from_account': {'account_code': 'A-CASH', 'account_name': 'Main cash desk'},
      'currency_id': 'ccy-usd',
      'currency': {'currency_id': 'USD'},
      'amount': 300,
      'rate_to_base': 1,
      'rate_to_local': 1,
    };

class _Repo extends Fake implements CashTransferRepository {
  final queue = TouchQueue();
  final transfers = <Map<String, dynamic>>[];
  final receipts = <Map<String, dynamic>>[];
  int approvals = 0, receiptApprovals = 0;
  String status = 'DRAFT';
  String? filter;

  @override
  Future<List<CashTransferHeader>> listTransfers(
      {required String clientId,
      required String companyId,
      String? search,
      String? status,
      int limit = 50,
      int offset = 0}) async {
    filter = status;
    return [
      CashTransferHeader.fromJson(_transfer('CT-1')),
      CashTransferHeader.fromJson(_transfer('CT-2', status: 'APPROVED')),
    ].where((t) => status == null || t.status == status).toList();
  }

  @override
  Future<Map<String, dynamic>?> getTransfer(
          {required String clientId, required String companyId, required String transferNo}) async =>
      _transfer('CT-7', status: status);

  @override
  Future<String> saveTransfer({required Map<String, dynamic> header, required String userId}) async {
    transfers.add(header);
    return 'CT-7';
  }

  @override
  Future<void> cacheTransferLocally({required String effectiveTransferNo, required Map<String, dynamic> header}) async {}

  @override
  Future<void> approveTransfer(
      {required String clientId,
      required String companyId,
      required String transferNo,
      required String transferDate,
      required String approvedBy}) async {
    approvals++;
    status = 'APPROVED';
  }

  @override
  Future<double?> getExchangeRate(
          {required String companyId,
          required String locationId,
          required String fromCurrency,
          required String toCurrency,
          required String rateDate}) async =>
      1;

  @override
  Future<List<Map<String, dynamic>>> getReceivableTransfers(
          {required String clientId, required String companyId, required List<String> toLocationIds}) async =>
      [_transfer('CT-5', status: 'APPROVED')];

  @override
  Future<List<TransferReceiptHeader>> listReceipts(
      {required String clientId,
      required String companyId,
      String? search,
      String? status,
      int limit = 50,
      int offset = 0}) async {
    filter = status;
    return [
      TransferReceiptHeader.fromJson({
        'receipt_no': 'CTR-R1',
        'receipt_date': '2027-01-02',
        'source_transfer_no': 'CT-5',
        'from_location': {'location_name': 'Central store'},
        'to_location': {'location_name': 'East store'},
        'currency': {'currency_id': 'USD'},
        'amount': 300,
        'status': 'DRAFT',
      })
    ];
  }

  @override
  Future<String> saveReceipt({required Map<String, dynamic> header, required String userId}) async {
    receipts.add(header);
    return 'CTR-R9';
  }

  @override
  Future<Map<String, dynamic>?> getReceipt(
          {required String clientId, required String companyId, required String receiptNo}) async =>
      {
        ..._transfer('CT-5', status: 'APPROVED'),
        'receipt_no': 'CTR-R9',
        'receipt_date': '2027-01-02',
        'status': receiptApprovals > 0 ? 'APPROVED' : 'DRAFT',
        'source_transfer_no': 'CT-5',
        'source_transfer_date': '2027-01-01',
        'to_account_id': 'east',
        'to_account': {'account_code': 'A-EAST', 'account_name': 'East cash desk'},
      };

  @override
  Future<void> approveReceipt(
      {required String clientId,
      required String companyId,
      required String receiptNo,
      required String receiptDate,
      required String approvedBy}) async {
    receiptApprovals++;
  }
}

List<Override> _fixtures(_Repo repo, String route, {bool add = true, bool edit = true, bool approve = true}) => [
      cashTransferRepositoryProvider.overrideWithValue(repo),
      syncEngineProvider.overrideWithValue(repo.queue),
      touchMenu(route, add: add, edit: edit, approve: approve),
      locationsProvider.overrideWith((_) async => [
            {'id': 'loc-001', 'location_name': 'Central store'},
            {'id': 'loc-002', 'location_name': 'East store'},
          ]),
      accessibleLocationsProvider.overrideWith((_) async => [
            {'id': 'loc-001', 'location_name': 'Central store'},
            {'id': 'loc-002', 'location_name': 'East store'},
          ]),
      currenciesProvider.overrideWith((_) async => [
            {'id': 'ccy-usd', 'currency_id': 'USD', 'currency_name': 'US Dollar'},
          ]),
      accountsProvider.overrideWith((_) async => [
            for (final row in [('cash', 'Cash', 'Main cash desk'), ('east', 'Cash', 'East cash desk'), ('rent', 'General', 'Rent')])
              {
                'id': row.$1,
                'account_code': 'A-${row.$1.toUpperCase()}',
                'account_name': row.$3,
                'account_nature': row.$2,
                'posting_allowed': true,
                'rim_currencies': {'currency_id': 'USD'}
              },
          ]),
      baseCurrencyProvider.overrideWith((_) async => 'USD'),
      localCurrencyProvider.overrideWith((_) async => 'USD'),
    ];

Future<void> _transferEntry(WidgetTester t, _Repo repo,
        {bool saved = false, bool add = true, bool edit = true, bool offline = false}) =>
    startTouch(t, saved ? const CashTransferEntryScreen(editTransferNo: 'CT-7') : const CashTransferEntryScreen(),
        _fixtures(repo, RouteNames.cashTransferList, add: add, edit: edit),
        offline: offline);

Future<void> _fill(WidgetTester t) async {
  await tapText(t, 'Select location');
  await tapText(t, 'East store');
  await tapText(t, 'Search by name or code');
  await tapText(t, '[A-CASH] Main cash desk');
  await enterLabelled(t, 'Amount sent USD', '300');
}

void main() {
  testWidgets('a new transfer needs both locations and saves the amount sent', (t) async {
    final repo = _Repo();
    await _transferEntry(t, repo);
    expect(find.text('Central store'), findsOneWidget, reason: 'the session location sends by default');
    await tapText(t, 'Select location');
    expect(find.text('Central store'), findsNWidgets(1), reason: 'the sending location is not offered');
    await tapText(t, 'East store');
    await tapText(t, 'Search by name or code');
    await tapText(t, '[A-CASH] Main cash desk');
    expect(find.text('USD'), findsWidgets, reason: 'the account currency is applied');
    await enterLabelled(t, 'Amount sent USD', '300');
    expect(find.text('Central store → East store'), findsOneWidget);
    await tapText(t, 'Review');
    await tapText(t, 'Save draft');
    final h = repo.transfers.single;
    expect([h['from_location_id'], h['to_location_id'], h['from_account_id'], h['amount']],
        ['loc-001', 'loc-002', 'cash', 300.0]);
    expect(repo.approvals, 0);
  });

  testWidgets('a changed saved transfer must be saved before approval', (t) async {
    final repo = _Repo();
    await _transferEntry(t, repo, saved: true);
    await enterLabelled(t, 'Amount sent USD', '320');
    await tapText(t, 'Review');
    expect(find.text('Save your changes before approving this draft.'), findsOneWidget);
    expect(find.text('Approve transfer'), findsNothing);
    await tapText(t, 'Save draft');
    await tapText(t, 'Review');
    await tapText(t, 'Approve transfer');
    await tapText(t, 'Approve');
    expect(repo.approvals, 1);
    expect(find.textContaining('in transit'), findsWidgets);
    expect(labelled('Amount sent USD'), findsNothing, reason: 'an approved transfer is read-only');
  });

  testWidgets('offline re-save replaces one pending transfer and offers no approval', (t) async {
    final repo = _Repo();
    await _transferEntry(t, repo, offline: true);
    await _fill(t);
    await tapText(t, 'Review');
    expect(find.text('Save & approve'), findsNothing);
    await tapText(t, 'Save draft');
    await enterLabelled(t, 'Amount sent USD', '310');
    await tapText(t, 'Review');
    expect(find.text('This draft was saved offline. Sync it before approving.'), findsOneWidget);
    expect(find.text('Approve transfer'), findsNothing);
    await tapText(t, 'Save draft');
    expect(repo.queue.payloads, hasLength(1));
    expect((repo.queue.payloads.single['p_header'] as Map)['amount'], 310);
    expect(repo.transfers, isEmpty);
    await rotateTouch(t);
    expect(t.widget<TextField>(labelled('Amount sent USD')).controller!.text, '310');
  });

  testWidgets('transfer register shows the route and amount, and filters in transit', (t) async {
    final repo = _Repo();
    await startTouch(t, const CashTransferListScreen(), _fixtures(repo, RouteNames.cashTransferList));
    expect(find.widgetWithText(DocumentPanel, 'CT-1'), findsOneWidget);
    expect(find.text('USD 300.00'), findsWidgets);
    await tapText(t, 'In transit', first: true);
    expect(repo.filter, 'APPROVED');
    expect(find.widgetWithText(DocumentPanel, 'CT-1'), findsNothing);
  });

  testWidgets('a receipt starts from a transfer awaiting receipt and saves the account', (t) async {
    final repo = _Repo();
    await startTouch(t, const CashTransferReceiptEntryScreen(),
        _fixtures(repo, RouteNames.cashTransferReceiptList));
    expect(find.text('Review'), findsNothing, reason: 'nothing to review before a transfer is chosen');
    await tapText(t, 'Choose a transfer to receive');
    await tapText(t, 'CT-5');
    expect(find.text('USD 300.00'), findsWidgets);
    await tapText(t, 'Search by name or code');
    expect(find.text('[A-RENT] Rent'), findsNothing);
    await tapText(t, '[A-EAST] East cash desk');
    await tapText(t, 'Review');
    await tapText(t, 'Save draft');
    expect(repo.receipts.single['source_transfer_no'], 'CT-5');
    expect(repo.receipts.single['to_account_id'], 'east');
  });

  testWidgets('an approver can approve a saved receipt without editing it', (t) async {
    final repo = _Repo();
    await startTouch(t, const CashTransferReceiptEntryScreen(editReceiptNo: 'CTR-R9'),
        _fixtures(repo, RouteNames.cashTransferReceiptList, add: false, edit: false));
    expect(labelled('Remarks'), findsNothing);
    await tapText(t, 'Review');
    expect(find.text('Save draft'), findsNothing);
    await tapText(t, 'Approve receipt');
    await tapText(t, 'Approve');
    expect(repo.receiptApprovals, 1);
  });

  testWidgets('receipts need a connection', (t) async {
    final repo = _Repo();
    await startTouch(t, const CashTransferReceiptEntryScreen(), _fixtures(repo, RouteNames.cashTransferReceiptList),
        offline: true);
    expect(find.textContaining('need an online connection'), findsOneWidget);
  });

  testWidgets('receipt register lists receipts with their transfer', (t) async {
    final repo = _Repo();
    await startTouch(t, const CashTransferReceiptListScreen(), _fixtures(repo, RouteNames.cashTransferReceiptList));
    expect(find.widgetWithText(DocumentPanel, 'CTR-R1'), findsOneWidget);
    expect(find.text('Transfer CT-5'), findsOneWidget);
    await tapText(t, 'Approved', first: true);
    expect(repo.filter, 'APPROVED');
  });
}
