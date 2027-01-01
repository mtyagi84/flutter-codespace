import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakal/core/models/menu_models.dart';
import 'package:sakal/core/providers/master_cache_providers.dart';
import 'package:sakal/core/providers/session_provider.dart';
import 'package:sakal/core/router/route_names.dart';
import 'package:sakal/core/sync/sync_engine.dart';
import 'package:sakal/core/theme/mobile_document_theme.dart';
import 'package:sakal/core/utils/responsive.dart';
import 'package:sakal/core/widgets/mobile_document_widgets.dart' show DocumentPanel;
import 'package:sakal/features/finance/data/models/finance_voucher_model.dart';
import 'package:sakal/features/finance/domain/repositories/finance_voucher_repository.dart';
import 'package:sakal/features/finance/presentation/providers/finance_voucher_providers.dart';
import 'package:sakal/features/finance/presentation/screens/finance_voucher_entry_screen.dart';
import 'package:sakal/features/finance/presentation/screens/finance_voucher_list_screen.dart';
import '../../test_helpers/pump_app.dart';

FinanceVoucherHeader _header(String type, {bool posted = false, bool onAccount = false, String note = ''}) =>
    FinanceVoucherHeader.fromJson({
      'trans_no': '$type-0108',
      'voucher_type_code': type,
      'trans_date': '2027-01-01',
      'is_posted': posted,
      'is_on_account': onAccount,
      'location_id': 'loc-001',
      'payment_mode_code': type.startsWith('B') ? 'CHEQUE' : 'CASH',
      'remarks': note
    });

class _Queue extends SyncEngine {
  _Queue() : super(null);
  final payloads = <Map<String, dynamic>>[];
  @override
  Future<void> enqueue(
      {required String documentType,
      required String documentId,
      required String endpoint,
      required Map<String, dynamic> payload}) async {
    expect(documentType, 'FINANCE_VOUCHER');
    expect(documentId, startsWith('LOCAL-'));
    expect(endpoint, '/rpc/fn_save_finance_voucher');
    payloads.add(payload);
  }

  @override
  Future<String> queueDraft(
      {required String documentType,
      required String numberField,
      required String endpoint,
      required Map<String, dynamic> payload,
      required Future<void> Function(String localId) cache}) async {
    final number = (payload['p_header'] as Map<String, dynamic>)[numberField] as String?;
    if (number != null && number.startsWith('LOCAL-')) {
      // Replaces the pending draft in place, as the real queue does.
      payloads[payloads.length - 1] = payload;
      await cache(number);
      return number;
    }
    const id = 'LOCAL-1-abcdef';
    await enqueue(documentType: documentType, documentId: id, endpoint: endpoint, payload: payload);
    await cache(id);
    return id;
  }
}

class _Repo extends Fake implements FinanceVoucherRepository {
  final queue = _Queue();
  String receiptRemark = 'Counter collection';
  bool manyBills = false;
  bool posted = false, onAccount = false, fail = false;
  int saves = 0, posts = 0, billReads = 0;
  bool? status;
  String? type;
  List<String>? types;
  Map<String, dynamic>? saved;
  List<Map<String, dynamic>>? allocations;

  @override
  Future<List<FinanceVoucherHeader>> listHeaders(
      {required String clientId,
      required String companyId,
      required String locationId,
      required String fromDate,
      required String toDate,
      String? voucherTypeCode,
      List<String>? voucherTypeCodes,
      bool? isPosted,
      String? search,
      int limit = 50,
      int offset = 0}) async {
    status = isPosted;
    type = voucherTypeCode;
    types = voucherTypeCodes;
    if (fail) throw Exception('test load failed');
    final all = [
      _header('CRV', note: receiptRemark),
      _header('BPV', onAccount: true, posted: true, note: 'Office maintenance'),
      _header('CPV', onAccount: true),
      _header('BRV', posted: true)
    ];
    return all
        .where((r) => (type == null || type == r.voucherTypeCode) && (status == null || status == r.isPosted))
        .toList();
  }

  @override
  Future<FinanceVoucherHeader?> getHeader(
          {required String clientId,
          required String companyId,
          required String transNo,
          String? transDate}) async =>
      _header('CRV', posted: posted, onAccount: onAccount);

  @override
  Future<List<FinanceVoucherLine>> getLines(
          {required String clientId,
          required String companyId,
          required String transNo,
          required String transDate}) async =>
      [
        for (final id in ['cash', onAccount ? 'fees' : 'customer'])
          FinanceVoucherLine.fromJson({
            'serial_no': id == 'cash' ? 1 : 2,
            'account_id': id,
            'trans_amount': 100,
            'trans_currency': 'USD',
            'party_currency': 'USD',
            'party_amount': 100,
            'inv_bill_no': id == 'customer' ? 'SI-406' : '',
            'inv_bill_date': '2026-12-24'
          }),
      ];

  @override
  Future<List<Map<String, dynamic>>> getPendingBills(
      {required String companyId, required String locationId, required String accountId}) async {
    billReads++;
    if (fail) throw Exception('test bill lookup failed');
    if (posted) return [];
    return [
      for (final id in [
        406,
        407,
        if (manyBills) ...[408, 409, 410, 411, 412]
      ])
        {
          'trans_no': 'doc-$id',
          'inv_bill_no': '${accountId == 'supplier' ? 'PI' : 'SI'}-$id',
          'inv_bill_date': '2026-12-24',
          'trans_date': '2026-12-24',
          'bill_amount': id == 406 ? 150.0 : 55.0,
          'settled_amount': id == 406 ? 50.0 : 0.0,
          'balance_amount': id == 406 ? 100.0 : 55.0,
          'party_currency': 'USD',
        }
    ];
  }

  @override
  Future<double?> fetchExchangeRate(
          {required String companyId,
          required String locationId,
          required String fromCurrency,
          required String toCurrency,
          required String rateDate}) async =>
      fromCurrency == 'USD' ? 25 : .04;

  @override
  Future<String> save(
      {required Map<String, dynamic> header,
      required List<Map<String, dynamic>> lines,
      required String userId}) async {
    saves++;
    saved = header;
    allocations = lines;
    return '${header['voucher_type_code']}-0108';
  }

  @override
  Future<void> cacheVoucherLocally(
      {required String effectiveTransNo,
      required Map<String, dynamic> header,
      required List<Map<String, dynamic>> lines}) async {}

  @override
  Future<void> post(
      {required String clientId,
      required String companyId,
      required String locationId,
      required String transNo,
      required String transDate,
      required String postedBy}) async {
    posts++;
  }
}

List<Override> _fixtures(_Repo repo, {bool edit = true, bool approve = true, bool inter = false}) => [
      financeVoucherRepositoryProvider.overrideWithValue(repo),
      syncEngineProvider.overrideWithValue(repo.queue),
      menuProvider.overrideWith((ref) => [
            MenuModule(moduleCode: 'FIN', moduleName: 'Finance', serialNo: 1, groups: [
              MenuGroup(groupCode: 'FIN-VCH', groupName: 'Vouchers', serialNo: 1, features: [
                MenuFeature(
                    featureCode: 'FN-PRV',
                    featureName: 'Payment/Receipt Voucher',
                    screenName: RouteNames.voucherList,
                    serialNo: 1,
                    addAllowed: edit,
                    editAllowed: edit,
                    approveAllowed: approve,
                    copyAllowed: edit,
                    excelUploadAllowed: false)
              ])
            ])
          ]),
      interLocationModelProvider.overrideWith((_) async => inter ? 'INTER_ENTITY' : 'SIMPLE'),
      userAccessibleLocationsProvider.overrideWith((_) async => [
            {'id': 'loc-001', 'location_name': 'Central store'},
            {'id': 'loc-002', 'location_name': 'East store'}
          ]),
      accountsProvider.overrideWith((_) async => [
            for (final row in [
              ('cash', 'Cash', 'Main cash desk', 'USD'),
              ('bank', 'Bank', 'Business current account', 'ZMW'),
              ('customer', 'Customer', 'Green Street Stores', 'USD'),
              ('supplier', 'Supplier', 'Evergreen Trading', 'USD'),
              ('fees', 'Income', 'Service fees', 'USD'),
              ('rent', 'Expense', 'Office rent', 'USD')
            ])
              {
                'id': row.$1,
                'account_code': 'A-${row.$1.toUpperCase()}',
                'account_name': row.$3,
                'account_nature': row.$2,
                'posting_allowed': true,
                'rim_currencies': {'currency_id': row.$4}
              },
          ]),
      baseCurrencyProvider.overrideWith((_) async => 'USD'),
      localCurrencyProvider.overrideWith((_) async => 'USD'),
      paymentModesProvider.overrideWith((_) async => [
            {'payment_mode_code': 'CHEQUE', 'payment_mode_name': 'Cheque'},
            {'payment_mode_code': 'CASH', 'payment_mode_name': 'Cash'},
          ]),
    ];

Future<void> _start(WidgetTester t, _Repo repo,
    {String type = 'CRV',
    bool register = false,
    bool saved = false,
    bool edit = true,
    bool approve = true,
    bool offline = false,
    bool inter = false,
    Size size = const Size(390, 844)}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  addTearDown(t.view.reset);
  final page = register
      ? const FinanceVoucherListScreen()
      : FinanceVoucherEntryScreen(
          initialVoucherType: saved ? null : type,
          editTransNo: saved ? 'CRV-0108' : null,
          editTransDate: saved ? '2027-01-01' : null);
  await pumpApp(t, TouchLayoutScope(enabled: true, child: MobileDocumentTheme(enabled: true, child: page)),
      overrides: _fixtures(repo, edit: edit, approve: approve, inter: inter),
      session: testSession(offlineMode: offline));
  await t.pumpAndSettle();
}

Future<void> _tap(WidgetTester t, String label) async {
  final f = find.text(label).last;
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

Finder _field(String name) =>
    find.byWidgetPredicate((w) => w is TextField && w.decoration?.labelText == name);
Future<void> _enter(WidgetTester t, String field, String value) async {
  if (_field(field).evaluate().isEmpty) {
    await t.scrollUntilVisible(_field(field), 160, scrollable: find.byType(Scrollable).first);
  }
  final f = _field(field).first;
  await t.ensureVisible(f);
  await t.enterText(f, value);
  await t.testTextInput.receiveAction(TextInputAction.done);
  await t.pumpAndSettle();
}

const _choose = 'Search by name or code';

void main() {
  testWidgets('short voucher remarks share the settlement row under the status', (t) async {
    await _start(t, _Repo()..receiptRemark = 'Deposit', register: true);
    final settlement = t.getRect(find.text('Against bill').first);
    final remark = t.getRect(find.text('Deposit'));
    expect(remark.top, settlement.top);
    expect(remark.left, greaterThan(settlement.right));
    expect(remark.right, closeTo(t.getRect(find.text('01 Jan 2027').first).right, 1));
    final cards = find.byType(DocumentPanel);
    // CRV has a short remark and CPV has none. Neither needs an extra row.
    expect(t.getSize(cards.at(0)).height, t.getSize(cards.at(2)).height);
  });

  testWidgets('long voucher remarks wrap at the full card width on narrow phones', (t) async {
    const note = 'Balance received for the equipment order and delivery to the central warehouse.';
    await _start(t, _Repo()..receiptRemark = note, register: true, size: const Size(320, 740));
    final settlement = t.getRect(find.text('Against bill').first);
    final remark = t.getRect(find.text(note));
    expect(remark.top, greaterThan(settlement.bottom));
    expect(remark.left, settlement.left);
    expect(remark.right, closeTo(t.getRect(find.text('01 Jan 2027').first).right, 1));
    expect(t.widget<Text>(find.text(note)).maxLines, 2);
    expect(t.takeException(), isNull);
  });

  testWidgets('bill lookup preserves hidden allocations during review and save', (t) async {
    final repo = _Repo()..manyBills = true;
    await _start(t, repo, saved: true);
    final search =
        find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'Find bill number');
    await t.enterText(search, '412');
    await t.pumpAndSettle();
    expect(find.text('SI-406'), findsNothing);
    await _enter(t, 'Receive USD', '15');
    await _tap(t, 'Review');
    expect(find.text('SI-406'), findsOneWidget);
    expect(find.text('USD 115.00'), findsWidgets);
    await _tap(t, 'Save draft');
    expect(repo.allocations!.skip(1).map((r) => r['inv_bill_no']), ['SI-406', 'SI-412']);
    expect(repo.allocations!.first['trans_amount'], 115);
  });

  testWidgets('offline cash payment queues one draft and never posts', (t) async {
    final repo = _Repo();
    await _start(t, repo, type: 'CPV', offline: true);
    await t.tap(find.text(_choose).first);
    await t.pumpAndSettle();
    await _tap(t, '[A-CASH] Main cash desk');
    await _tap(t, 'On account');
    await _tap(t, _choose);
    await _tap(t, '[A-RENT] Office rent');
    await _enter(t, 'Amount USD', '80');
    await _tap(t, 'Review');
    await _tap(t, 'Save draft');
    expect(repo.queue.payloads, hasLength(1));
    expect(repo.queue.payloads.single['p_header']['is_on_account'], true);
    expect(repo.queue.payloads.single['p_lines'][1]['trans_nature'], 'DR');
    expect(repo.queue.payloads.single['p_lines'][1]['trans_amount'], 80);
    await _enter(t, 'Amount USD', '90');
    await _tap(t, 'Review');
    await _tap(t, 'Save draft');
    expect(repo.queue.payloads, hasLength(1), reason: 'a re-save replaces the pending draft');
    expect(repo.queue.payloads.single['p_lines'][1]['trans_amount'], 90);
    expect(repo.saves + repo.posts, 0);
  });

  testWidgets('approver without edit rights can cancel posting without saving', (t) async {
    final repo = _Repo();
    await _start(t, repo, saved: true, edit: false);
    expect(find.text('Add line'), findsNothing);
    await _tap(t, 'Review');
    expect(find.text('Save draft'), findsNothing);
    await _tap(t, 'Post voucher');
    await _tap(t, 'Cancel');
    expect(repo.saves + repo.posts, 0);
  });

  testWidgets('mobile reference and line remarks flow into separate fields', (t) async {
    final repo = _Repo()..onAccount = true;
    await _start(t, repo, saved: true, approve: false);
    await _enter(t, 'Line remarks', 'Client account');
    await _tap(t, 'Reference & remarks');
    await _enter(t, 'Reference no.', 'R-610');
    await _enter(t, 'Remarks', 'Counter');
    await _tap(t, 'Review');
    expect(find.text('Post voucher'), findsNothing);
    await _tap(t, 'Save draft');
    expect(repo.saved?['reference_no'], 'R-610');
    expect(repo.saved?['remarks'], 'Counter');
    expect(repo.allocations!.last['line_remarks'], 'Client account');
  });

  testWidgets('narrow phone at larger text retains entry and review', (t) async {
    t.platformDispatcher.textScaleFactorTestValue = 1.45;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await _start(t, _Repo(), saved: true, size: const Size(320, 640));
    await _tap(t, 'Review');
    await _tap(t, 'Back to editing');
    expect(t.takeException(), isNull);
  });
  testWidgets('register limits, search, status, type, clear and create menu', (t) async {
    final repo = _Repo();
    await _start(t, repo, register: true, size: const Size(320, 640));
    expect(repo.types, ['CRV', 'BRV', 'CPV', 'BPV']);
    await t.enterText(find.byKey(const Key('finance-search')), 'maintenance');
    await t.pumpAndSettle();
    expect(find.text('BPV-0108'), findsOneWidget);
    expect(find.text('CRV-0108'), findsNothing);
    await _tap(t, 'Clear all');
    await t.tap(find.text('Posted').first);
    await t.pumpAndSettle();
    expect(repo.status, true);
    await t.tap(find.byTooltip('Filter vouchers'));
    await t.pumpAndSettle();
    await _tap(t, 'Bank Payment');
    await _tap(t, 'Apply filters');
    expect(repo.type, 'BPV');
    await _tap(t, 'New voucher');
    for (final name in ['Cash Receipt', 'Bank Receipt', 'Cash Payment', 'Bank Payment']) {
      expect(find.text(name), findsWidgets);
    }
  });

  testWidgets('register failure recovers without granting create', (t) async {
    final repo = _Repo()..fail = true;
    await _start(t, repo, register: true, edit: false);
    expect(find.text('New voucher'), findsNothing);
    repo.fail = false;
    await _tap(t, 'Retry');
    expect(find.text('CRV-0108'), findsOneWidget);
  });

  testWidgets('receipt keeps allocations on rotation and saves only after review', (t) async {
    final repo = _Repo();
    await _start(t, repo, size: const Size(320, 650));
    await t.tap(find.text(_choose).first);
    await t.pumpAndSettle();
    await _tap(t, '[A-CASH] Main cash desk');
    await _tap(t, _choose);
    expect(find.textContaining('Evergreen'), findsNothing);
    await _tap(t, '[A-CUSTOMER] Green Street Stores');
    await _enter(t, 'Receive USD', '66.50');
    expect(find.text('USD 66.50'), findsOneWidget);
    t.view.physicalSize = const Size(844, 390);
    await t.pumpAndSettle();
    await _tap(t, 'Review');
    expect(repo.saves, 0);
    await _tap(t, 'Save draft');
    expect(repo.saved?['voucher_type_code'], 'CRV');
    expect(repo.allocations!.first['trans_nature'], 'DR');
    expect(repo.allocations!.last['inv_bill_no'], 'SI-406');
    expect(repo.allocations!.last['trans_amount'], 66.5);
    expect(repo.posts, 0);
  });

  testWidgets('bank payment preserves cheque, location, party currency and base rate', (t) async {
    final repo = _Repo();
    await _start(t, repo, type: 'BPV', inter: true);
    await _tap(t, 'Central store');
    await _tap(t, 'East store');
    await t.tap(find.text(_choose).first);
    await t.pumpAndSettle();
    await _tap(t, '[A-BANK] Business current account');
    await _tap(t, 'Select');
    await _tap(t, 'Cheque');
    await _enter(t, 'Cheque no. *', '0037');
    await _tap(t, _choose);
    expect(find.textContaining('Green Street'), findsNothing);
    await _tap(t, '[A-SUPPLIER] Evergreen Trading');
    await _enter(t, 'Pay ZMW', '250');
    await _tap(t, 'Review');
    await _tap(t, 'Save draft');
    expect(repo.saved?['cheque_no'], '0037');
    expect(repo.saved?['location_id'], 'loc-002');
    expect(repo.allocations!.first['trans_nature'], 'CR');
    expect(repo.allocations!.last['party_amount'], 10);
    expect(repo.allocations!.last['base_rate'], .04);
  });

  testWidgets('draft edits require resaving, posting needs separate confirmation', (t) async {
    final repo = _Repo()..onAccount = true;
    await _start(t, repo, saved: true);
    await _enter(t, 'Amount USD', '45');
    await _tap(t, 'Review');
    expect(find.text('Post voucher'), findsNothing);
    await _tap(t, 'Save draft');
    expect(repo.allocations!.last['account_id'], 'fees');
    expect(repo.allocations!.last['trans_amount'], 45);
    await _tap(t, 'Review');
    await _tap(t, 'Post voucher');
    expect(repo.posts, 0);
    await _tap(t, 'Post');
    expect(repo.posts, 1);
    expect(find.text('Add line'), findsNothing);
  });

  testWidgets('posted receipt shows saved bills even after settlement and stays read only', (t) async {
    final repo = _Repo()..posted = true;
    await _start(t, repo, saved: true);
    expect(repo.billReads, 0);
    expect(find.text('SI-406'), findsOneWidget);
    await _tap(t, 'Review');
    expect(find.text('Save draft'), findsNothing);
    expect(find.text('Print / PDF'), findsOneWidget);
    expect(find.text('Copy to new'), findsNothing);
    expect(find.text('Post voucher'), findsNothing);
  });

  testWidgets('tablet supports copy, add, remove and excludes duplicate accounts', (t) async {
    final repo = _Repo()
      ..posted = true
      ..onAccount = true;
    await _start(t, repo, saved: true, size: const Size(1280, 850));
    await _tap(t, 'Review');
    await _tap(t, 'Copy to new');
    await _tap(t, 'Add line');
    await _tap(t, _choose);
    expect(find.textContaining('Service fees').hitTestable(), findsNothing);
    await _tap(t, '[A-RENT] Office rent');
    await t.tap(find.byTooltip('Remove line').first);
    await t.pumpAndSettle();
    expect(find.textContaining('Office rent'), findsOneWidget);
    expect(find.textContaining('Service fees'), findsNothing);
  });

  testWidgets('offline payment offers draft only and yields to the keyboard', (t) async {
    await _start(t, _Repo(), type: 'CPV', offline: true, size: const Size(760, 360));
    await _tap(t, 'On account');
    t.view.viewInsets = const FakeViewPadding(bottom: 210);
    await t.pumpAndSettle();
    expect(find.text('Review'), findsNothing);
    t.view.resetViewInsets();
    await t.pumpAndSettle();
    await _tap(t, 'Review');
    expect(find.text('Save & post'), findsNothing);
    await _tap(t, 'Save draft');
    expect(find.text('Check voucher'), findsOneWidget);
    await _tap(t, 'Close');
  });

  testWidgets('bank receipt supports phone landscape and cancels type change', (t) async {
    await _start(t, _Repo(), type: 'BRV', size: const Size(760, 360));
    await t.tap(find.text(_choose).first);
    await t.pumpAndSettle();
    await _tap(t, '[A-BANK] Business current account');
    await _tap(t, 'Bank Receipt');
    await _tap(t, 'Cash Receipt Voucher');
    await _tap(t, 'Keep editing');
    expect(find.textContaining('Business current account'), findsOneWidget);
  });

  testWidgets('failed bill lookup is distinct from an empty account and can retry', (t) async {
    final repo = _Repo()..fail = true;
    await _start(t, repo);
    await _tap(t, _choose);
    await _tap(t, '[A-CUSTOMER] Green Street Stores');
    expect(find.text('Review'), findsNothing);
    repo.fail = false;
    await _tap(t, 'Retry');
    expect(find.text('SI-406'), findsOneWidget);
  });
}
