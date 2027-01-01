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
import 'package:sakal/features/finance/presentation/screens/journal_voucher_entry_screen.dart';
import 'package:sakal/features/finance/presentation/screens/journal_voucher_list_screen.dart';

import 'finance_touch_helpers.dart';

FinanceVoucherHeader _header(String no, {bool posted = false}) => FinanceVoucherHeader.fromJson({
      'trans_no': no,
      'voucher_type_code': 'JV',
      'trans_date': '2027-01-01',
      'is_posted': posted,
      'is_on_account': true,
      'location_id': 'loc-001',
      'remarks': 'Accrual $no',
    });

FinanceVoucherLine _line(int serial, String account, String nature, double amount) => FinanceVoucherLine(
    serialNo: serial,
    accountId: account,
    transNature: nature,
    transAmount: amount,
    transCurrency: 'USD',
    baseAmount: amount,
    baseRate: 1,
    localAmount: amount,
    localRate: 1,
    partyAmount: amount,
    partyCurrency: 'USD',
    partyRate: 1,
    invBillNo: '',
    invBillDate: '',
    lineRemarks: '');

class _Repo extends Fake implements FinanceVoucherRepository {
  final queue = TouchQueue();
  final saved = <({Map<String, dynamic> header, List<Map<String, dynamic>> lines})>[];
  int posts = 0;
  bool posted = false;
  int pages = 1;
  final offsets = <int>[];
  bool? status;
  String? search;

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
    expect(voucherTypeCode, 'JV');
    offsets.add(offset);
    status = isPosted;
    this.search = search;
    final total = pages * limit - (pages > 1 ? 10 : 0);
    return [
      for (var i = offset; i < total && i < offset + limit; i++) _header('JV-${i + 1}', posted: i.isOdd)
    ].where((h) => isPosted == null || h.isPosted == isPosted).toList();
  }

  @override
  Future<FinanceVoucherHeader?> getHeader(
          {required String clientId, required String companyId, required String transNo, String? transDate}) async =>
      _header('JV-7', posted: posted);

  @override
  Future<List<FinanceVoucherLine>> getLines(
          {required String clientId,
          required String companyId,
          required String transNo,
          required String transDate}) async =>
      [_line(1, 'rent', 'DR', 120), _line(2, 'fees', 'CR', 120)];

  @override
  Future<String> save(
      {required Map<String, dynamic> header,
      required List<Map<String, dynamic>> lines,
      required String userId}) async {
    saved.add((header: header, lines: lines));
    return 'JV-9';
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
      2800;
}

List<Override> _fixtures(_Repo repo, {bool add = true, bool edit = true, bool approve = true}) => [
      financeVoucherRepositoryProvider.overrideWithValue(repo),
      syncEngineProvider.overrideWithValue(repo.queue),
      touchMenu(RouteNames.journalEntry, add: add, edit: edit, approve: approve),
      interLocationModelProvider.overrideWith((_) async => 'SIMPLE'),
      accountsProvider.overrideWith((_) async => [
            for (final row in [
              ('cash', 'Cash', 'Main cash desk'),
              ('rent', 'General', 'Office rent'),
              ('fees', 'General', 'Service fees'),
            ])
              {
                'id': row.$1,
                'account_code': 'A-${row.$1.toUpperCase()}',
                'account_name': row.$3,
                'account_nature': row.$2,
                'posting_allowed': true,
                'parent': {'account_name': 'Ledger'},
                'rim_currencies': {'currency_id': 'USD'}
              },
          ]),
      currenciesProvider.overrideWith((_) async => [
            {'id': 'ccy-usd', 'currency_id': 'USD', 'currency_name': 'US Dollar'},
            {'id': 'ccy-zmw', 'currency_id': 'ZMW', 'currency_name': 'Kwacha'},
          ]),
      baseCurrencyProvider.overrideWith((_) async => 'USD'),
      localCurrencyProvider.overrideWith((_) async => 'USD'),
    ];

Future<void> _entry(WidgetTester t, _Repo repo,
        {bool saved = false, bool add = true, bool edit = true, bool approve = true, bool offline = false}) =>
    startTouch(
        t,
        saved
            ? const JournalVoucherEntryScreen(editTransNo: 'JV-7', editTransDate: '2027-01-01')
            : const JournalVoucherEntryScreen(),
        _fixtures(repo, add: add, edit: edit, approve: approve),
        offline: offline);

Future<void> _pickAccount(WidgetTester t, int line, String name) async {
  final fields = find.text('Search by name or code');
  await t.ensureVisible(fields.at(line));
  await t.pumpAndSettle();
  await t.tap(fields.at(line));
  await t.pumpAndSettle();
  await tapText(t, name);
}

Future<void> _fillBalanced(WidgetTester t) async {
  await tapText(t, 'Select currency');
  await tapText(t, 'USD');
  await _pickAccount(t, 0, '[A-RENT] Office rent');
  await enterLabelled(t, 'Amount USD', '150');
  await tapText(t, 'Add line');
  await _pickAccount(t, 0, '[A-FEES] Service fees');
  await tapText(t, 'Credit');
  await enterLabelled(t, 'Amount USD', '150', index: 1);
}

void main() {
  testWidgets('new journal balances debit and credit before saving a draft', (t) async {
    final repo = _Repo();
    await _entry(t, repo);
    expect(find.text('Enter debit and credit amounts'), findsOneWidget);
    // Cash and bank accounts belong to Payment/Receipt and are not offered.
    await tapText(t, 'Select currency');
    await tapText(t, 'USD');
    await t.tap(find.text('Search by name or code').first);
    await t.pumpAndSettle();
    expect(find.text('[A-CASH] Main cash desk'), findsNothing);
    await tapText(t, '[A-RENT] Office rent');
    await enterLabelled(t, 'Amount USD', '150');
    expect(find.textContaining('Difference USD 150.00 more debit'), findsOneWidget);
    await tapText(t, 'Add line');
    await _pickAccount(t, 0, '[A-FEES] Service fees');
    await tapText(t, 'Credit');
    await enterLabelled(t, 'Amount USD', '150', index: 1);
    expect(find.text('Balanced'), findsOneWidget);
    await tapText(t, 'Review');
    expect(find.text('Save & approve'), findsOneWidget);
    await tapText(t, 'Save draft');
    expect(repo.saved, hasLength(1));
    final lines = repo.saved.single.lines;
    expect([for (final l in lines) (l['account_id'], l['trans_nature'], l['trans_amount'])],
        [('rent', 'DR', 150.0), ('fees', 'CR', 150.0)]);
    expect(repo.posts, 0);
  });

  testWidgets('an unbalanced journal cannot be saved from review', (t) async {
    final repo = _Repo();
    await _entry(t, repo);
    await tapText(t, 'Select currency');
    await tapText(t, 'USD');
    await _pickAccount(t, 0, '[A-RENT] Office rent');
    await enterLabelled(t, 'Amount USD', '90');
    await tapText(t, 'Review');
    expect(find.text('Debit and credit totals must match before saving.'), findsOneWidget);
    expect(find.text('Save & approve'), findsNothing);
    final save = t.widget<DocumentAction>(find.widgetWithText(DocumentAction, 'Save draft'));
    expect(save.tap, isNull);
  });

  testWidgets('an invalid amount stops review with a message', (t) async {
    final repo = _Repo();
    await _entry(t, repo);
    await _pickAccount(t, 0, '[A-RENT] Office rent');
    await enterLabelled(t, 'Amount', '1.2.3');
    await tapText(t, 'Review');
    expect(find.textContaining('Check the amount on line 1'), findsOneWidget);
    expect(repo.saved, isEmpty);
  });

  testWidgets('a changed saved draft must be saved before approval', (t) async {
    final repo = _Repo();
    await _entry(t, repo, saved: true);
    await tapText(t, 'Review');
    expect(find.text('Approve voucher'), findsOneWidget);
    await tapText(t, 'Back to editing');
    await enterLabelled(t, 'Amount USD', '130');
    await enterLabelled(t, 'Amount USD', '130', index: 1);
    await tapText(t, 'Review');
    expect(find.text('Save your changes before approving this draft.'), findsOneWidget);
    expect(find.text('Approve voucher'), findsNothing);
    await tapText(t, 'Save draft');
    await tapText(t, 'Review');
    await tapText(t, 'Approve voucher');
    await tapText(t, 'Approve');
    expect(repo.posts, 1);
    expect(find.text('Reverse'), findsNothing, reason: 'review closed after approval');
  });

  testWidgets('an approver without edit rights can approve a saved draft but not change it', (t) async {
    final repo = _Repo();
    await _entry(t, repo, saved: true, add: false, edit: false);
    expect(find.text('Add line'), findsNothing);
    expect(labelled('Amount USD'), findsNothing);
    await tapText(t, 'Review');
    expect(find.text('Save draft'), findsNothing);
    expect(find.text('Copy to new'), findsNothing);
    await tapText(t, 'Approve voucher');
    await tapText(t, 'Cancel');
    expect(repo.posts, 0);
    await tapText(t, 'Review');
    await tapText(t, 'Approve voucher');
    await tapText(t, 'Approve');
    expect(repo.posts, 1);
  });

  testWidgets('a posted journal offers reverse into a flipped unsaved draft', (t) async {
    final repo = _Repo()..posted = true;
    await _entry(t, repo, saved: true);
    expect(labelled('Amount USD'), findsNothing);
    await tapText(t, 'Review');
    await tapText(t, 'Reverse');
    await tapText(t, 'Reverse', first: false);
    expect(find.textContaining('Reversal of JV-7'), findsWidgets);
    await tapText(t, 'Review');
    await tapText(t, 'Save draft');
    final lines = repo.saved.single.lines;
    expect([for (final l in lines) l['trans_nature']], ['CR', 'DR']);
    expect(repo.saved.single.header['reversal_of_trans_no'], 'JV-7');
  });

  testWidgets('offline saves replace one pending draft and never approve', (t) async {
    final repo = _Repo();
    await _entry(t, repo, offline: true);
    await _fillBalanced(t);
    await tapText(t, 'Review');
    expect(find.text('Approval needs an online connection.'), findsOneWidget);
    expect(find.text('Save & approve'), findsNothing);
    await tapText(t, 'Save draft');
    await enterLabelled(t, 'Amount USD', '175');
    await enterLabelled(t, 'Amount USD', '175', index: 1);
    await tapText(t, 'Review');
    await tapText(t, 'Save draft');
    expect(repo.queue.payloads, hasLength(1));
    expect((repo.queue.payloads.single['p_lines'] as List).first['trans_amount'], 175);
    expect(repo.saved, isEmpty);
    expect(repo.posts, 0);
  });

  testWidgets('lines and amounts survive rotation and a tablet width', (t) async {
    final repo = _Repo();
    await _entry(t, repo);
    await _fillBalanced(t);
    await rotateTouch(t);
    expect(find.text('Balanced'), findsOneWidget);
    expect(t.widget<TextField>(labelled('Amount USD').at(1)).controller!.text, '150');
  });

  testWidgets('register pages, filters by status and keeps search', (t) async {
    final repo = _Repo()..pages = 2;
    await startTouch(t, const JournalVoucherListScreen(), _fixtures(repo));
    expect(find.text('JV-1'), findsOneWidget);
    expect(find.textContaining('50+ loaded'), findsOneWidget);
    await t.scrollUntilVisible(find.byKey(const Key('finance-load-more')), 400,
        scrollable: find.byType(Scrollable).last);
    await t.tap(find.byKey(const Key('finance-load-more')));
    await t.pumpAndSettle();
    expect(repo.offsets, [0, 50]);
    await t.scrollUntilVisible(find.text('JV-90'), 400, scrollable: find.byType(Scrollable).last);
    expect(find.byKey(const Key('finance-load-more')), findsNothing, reason: 'the last page was short');
    await t.enterText(find.byKey(const Key('finance-search')), 'JV-3');
    await t.pump(const Duration(milliseconds: 400));
    await t.pumpAndSettle();
    expect(repo.search, 'JV-3');
    await tapText(t, 'Posted', first: true);
    expect(repo.status, true);
    expect(repo.search, 'JV-3');
    await rotateTouch(t);
    expect(t.widget<TextField>(find.byKey(const Key('finance-search'))).controller!.text, 'JV-3');
  });

  testWidgets('register hides New for users without add rights', (t) async {
    final repo = _Repo();
    await startTouch(t, const JournalVoucherListScreen(), _fixtures(repo, add: false));
    expect(find.byKey(const Key('finance-new')), findsNothing);
    expect(find.byType(DocumentPanel), findsWidgets);
  });
}
