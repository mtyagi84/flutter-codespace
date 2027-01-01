import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakal/core/providers/master_cache_providers.dart';
import 'package:sakal/core/router/route_names.dart';
import 'package:sakal/core/sync/sync_engine.dart';
import 'package:sakal/core/widgets/mobile_document_widgets.dart';
import 'package:sakal/features/finance/data/models/finance_voucher_model.dart';
import 'package:sakal/features/finance/domain/repositories/finance_voucher_repository.dart';
import 'package:sakal/features/finance/presentation/providers/finance_voucher_providers.dart';
import 'package:sakal/features/finance/presentation/screens/contra_voucher_entry_screen.dart';
import 'package:sakal/features/finance/presentation/screens/contra_voucher_list_screen.dart';

import 'finance_touch_helpers.dart';

FinanceVoucherHeader _header(String no, {bool posted = false}) => FinanceVoucherHeader.fromJson({
      'trans_no': no,
      'voucher_type_code': 'CTR',
      'trans_date': '2027-01-01',
      'is_posted': posted,
      'is_on_account': true,
      'location_id': 'loc-001',
      'remarks': 'Float $no',
    });

FinanceVoucherLine _line(int serial, String account, String nature, double amount, double party, String ccy) =>
    FinanceVoucherLine(
        serialNo: serial,
        accountId: account,
        transNature: nature,
        transAmount: amount,
        transCurrency: 'USD',
        baseAmount: amount,
        baseRate: 1,
        localAmount: amount,
        localRate: 1,
        partyAmount: party,
        partyCurrency: ccy,
        partyRate: party / amount,
        invBillNo: '',
        invBillDate: '',
        lineRemarks: '');

class _Repo extends Fake implements FinanceVoucherRepository {
  final queue = TouchQueue();
  final saved = <({Map<String, dynamic> header, List<Map<String, dynamic>> lines})>[];
  int posts = 0;
  bool posted = false;
  bool? status;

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
    expect(voucherTypeCode, 'CTR');
    status = isPosted;
    return [_header('CTR-1'), _header('CTR-2', posted: true), _header('CTR-3')]
        .where((h) => isPosted == null || h.isPosted == isPosted)
        .toList();
  }

  @override
  Future<FinanceVoucherHeader?> getHeader(
          {required String clientId, required String companyId, required String transNo, String? transDate}) async =>
      _header('CTR-7', posted: posted);

  @override
  Future<List<FinanceVoucherLine>> getLines(
          {required String clientId,
          required String companyId,
          required String transNo,
          required String transDate}) async =>
      [_line(1, 'cash', 'CR', 100, 100, 'USD'), _line(2, 'bank', 'DR', 100, 100, 'USD')];

  @override
  Future<String> save(
      {required Map<String, dynamic> header,
      required List<Map<String, dynamic>> lines,
      required String userId}) async {
    saved.add((header: header, lines: lines));
    return 'CTR-9';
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
    posted = true;
  }

  @override
  Future<double?> fetchExchangeRate(
          {required String companyId,
          required String locationId,
          required String fromCurrency,
          required String toCurrency,
          required String rateDate}) async =>
      fromCurrency == toCurrency ? 1 : (toCurrency == 'ZMW' ? 25 : 0.04);

  @override
  Future<String?> resolveCompanyAccountLink(
          {required String clientId, required String companyId, required String linkKey}) async =>
      'fx';
}

List<Override> _fixtures(_Repo repo, {bool add = true, bool edit = true, bool approve = true}) => [
      financeVoucherRepositoryProvider.overrideWithValue(repo),
      syncEngineProvider.overrideWithValue(repo.queue),
      touchMenu(RouteNames.contraVoucherList, add: add, edit: edit, approve: approve),
      interLocationModelProvider.overrideWith((_) async => 'SIMPLE'),
      accountsProvider.overrideWith((_) async => [
            for (final row in [
              ('cash', 'Cash', 'Main cash desk', 'USD'),
              ('bank', 'Bank', 'Business current account', 'USD'),
              ('kwacha', 'Bank', 'Kwacha account', 'ZMW'),
              ('fees', 'General', 'Bank charges', 'USD'),
              ('fx', 'General', 'Exchange gain or loss', 'USD'),
            ])
              {
                'id': row.$1,
                'account_code': 'A-${row.$1.toUpperCase()}',
                'account_name': row.$3,
                'account_nature': row.$2,
                'posting_allowed': true,
                'parent': {'account_name': 'Ledger'},
                'rim_currencies': {'currency_id': row.$4}
              },
          ]),
      baseCurrencyProvider.overrideWith((_) async => 'USD'),
      localCurrencyProvider.overrideWith((_) async => 'USD'),
    ];

Future<void> _entry(WidgetTester t, _Repo repo,
        {bool saved = false, bool add = true, bool edit = true, bool approve = true, bool offline = false}) =>
    startTouch(
        t,
        saved
            ? const ContraVoucherEntryScreen(editTransNo: 'CTR-7', editTransDate: '2027-01-01')
            : const ContraVoucherEntryScreen(),
        _fixtures(repo, add: add, edit: edit, approve: approve),
        offline: offline);

Future<void> _pick(WidgetTester t, int index, String name) async {
  final fields = find.text('Search by name or code');
  await t.ensureVisible(fields.at(index));
  await t.pumpAndSettle();
  await t.tap(fields.at(index));
  await t.pumpAndSettle();
  await tapText(t, name);
}

void main() {
  testWidgets('cash deposit suggests the received amount and saves both sides', (t) async {
    final repo = _Repo();
    await _entry(t, repo);
    await _pick(t, 0, '[A-CASH] Main cash desk');
    await enterLabelled(t, 'Amount paid USD', '400');
    await _pick(t, 0, '[A-BANK] Business current account');
    expect(t.widget<TextField>(labelled('Amount received USD')).controller!.text, '400');
    expect(find.text('Deposit'), findsOneWidget);
    await tapText(t, 'Review');
    await tapText(t, 'Save draft');
    final lines = repo.saved.single.lines;
    expect([for (final l in lines) (l['account_id'], l['trans_nature'], l['trans_amount'])],
        [('cash', 'CR', 400.0), ('bank', 'DR', 400.0)]);
    expect(repo.posts, 0);
  });

  testWidgets('the same account is not offered on both sides', (t) async {
    final repo = _Repo();
    await _entry(t, repo);
    await _pick(t, 0, '[A-CASH] Main cash desk');
    await t.tap(find.text('Search by name or code').first);
    await t.pumpAndSettle();
    expect(find.text('[A-CASH] Main cash desk'), findsOneWidget, reason: 'only the selected From field');
    expect(find.text('[A-FEES] Bank charges'), findsNothing, reason: 'only cash and bank accounts');
  });

  testWidgets('a short receipt needs an account for the difference before saving', (t) async {
    final repo = _Repo();
    await _entry(t, repo);
    await _pick(t, 0, '[A-CASH] Main cash desk');
    await enterLabelled(t, 'Amount paid USD', '400');
    await _pick(t, 0, '[A-BANK] Business current account');
    await enterLabelled(t, 'Amount received USD', '395');
    expect(find.textContaining('Transfer Charge'), findsOneWidget);
    await tapText(t, 'Review');
    await tapText(t, 'Save draft');
    expect(find.textContaining('pick an account for the Transfer Charge'), findsOneWidget);
    expect(repo.saved, isEmpty);
    await tapText(t, 'Close');
    await _pick(t, 0, '[A-FEES] Bank charges');
    await tapText(t, 'Review');
    await tapText(t, 'Save draft');
    expect(repo.saved.single.lines.last['account_id'], 'fees');
    expect(repo.saved.single.lines.last['trans_amount'], closeTo(5, 0.001));
  });

  testWidgets('a foreign-currency transfer shows the system and actual rates', (t) async {
    final repo = _Repo();
    await _entry(t, repo);
    await _pick(t, 0, '[A-CASH] Main cash desk');
    await enterLabelled(t, 'Amount paid USD', '100');
    await _pick(t, 0, '[A-KWACHA] Kwacha account');
    expect(t.widget<TextField>(labelled('Amount received ZMW')).controller!.text, '2500');
    expect(find.text('System rate'), findsOneWidget);
    await enterLabelled(t, 'Amount received ZMW', '2000');
    expect(find.textContaining('differ from the system rate'), findsOneWidget);
    await rotateTouch(t);
    expect(t.widget<TextField>(labelled('Amount received ZMW')).controller!.text, '2000');
  });

  testWidgets('a changed saved draft must be saved before approval', (t) async {
    final repo = _Repo();
    await _entry(t, repo, saved: true);
    await enterLabelled(t, 'Amount paid USD', '120');
    await enterLabelled(t, 'Amount received USD', '120');
    await tapText(t, 'Review');
    expect(find.text('Save your changes before approving this draft.'), findsOneWidget);
    expect(find.text('Approve voucher'), findsNothing);
    await tapText(t, 'Save draft');
    await tapText(t, 'Review');
    await tapText(t, 'Approve voucher');
    await tapText(t, 'Approve');
    expect(repo.posts, 1);
  });

  testWidgets('an approver without edit rights approves without editing', (t) async {
    final repo = _Repo();
    await _entry(t, repo, saved: true, add: false, edit: false);
    expect(labelled('Amount paid USD'), findsNothing);
    expect(find.text('Swap from and to'), findsNothing);
    await tapText(t, 'Review');
    expect(find.text('Save draft'), findsNothing);
    await tapText(t, 'Approve voucher');
    await tapText(t, 'Approve');
    expect(repo.posts, 1);
  });

  testWidgets('offline re-save replaces one pending draft', (t) async {
    final repo = _Repo();
    await _entry(t, repo, offline: true);
    await _pick(t, 0, '[A-CASH] Main cash desk');
    await enterLabelled(t, 'Amount paid USD', '50');
    await _pick(t, 0, '[A-BANK] Business current account');
    await tapText(t, 'Review');
    expect(find.text('Save & approve'), findsNothing);
    await tapText(t, 'Save draft');
    await enterLabelled(t, 'Amount paid USD', '60');
    await enterLabelled(t, 'Amount received USD', '60');
    await tapText(t, 'Review');
    await tapText(t, 'Save draft');
    expect(repo.queue.payloads, hasLength(1));
    expect((repo.queue.payloads.single['p_lines'] as List).first['trans_amount'], 60);
    expect(repo.saved, isEmpty);
  });

  testWidgets('register filters by status and keeps search', (t) async {
    final repo = _Repo();
    await startTouch(t, const ContraVoucherListScreen(), _fixtures(repo));
    expect(find.text('CTR-1'), findsOneWidget);
    await t.enterText(find.byKey(const Key('finance-search')), 'CTR-3');
    await t.pumpAndSettle();
    expect(find.text('CTR-1'), findsNothing);
    expect(find.widgetWithText(DocumentPanel, 'CTR-3'), findsOneWidget);
    await tapText(t, 'Draft', first: true);
    expect(repo.status, false);
    expect(find.widgetWithText(DocumentPanel, 'CTR-3'), findsOneWidget);
    await rotateTouch(t);
    expect(t.widget<TextField>(find.byKey(const Key('finance-search'))).controller!.text, 'CTR-3');
  });
}
