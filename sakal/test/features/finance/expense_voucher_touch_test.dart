import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakal/core/providers/master_cache_providers.dart';
import 'package:sakal/core/router/route_names.dart';
import 'package:sakal/core/sync/sync_engine.dart';
import 'package:sakal/core/widgets/mobile_document_widgets.dart';
import 'package:sakal/features/finance/data/models/expense_voucher_model.dart';
import 'package:sakal/features/finance/domain/repositories/expense_voucher_repository.dart';
import 'package:sakal/features/finance/presentation/providers/expense_voucher_providers.dart';
import 'package:sakal/features/finance/presentation/screens/expense_voucher_entry_screen.dart';
import 'package:sakal/features/finance/presentation/screens/expense_voucher_list_screen.dart';

import 'finance_touch_helpers.dart';

class _Repo extends Fake implements ExpenseVoucherRepository {
  final queue = TouchQueue();
  final saved = <({Map<String, dynamic> header, List<Map<String, dynamic>> lines})>[];
  int approvals = 0;
  String status = 'DRAFT';
  String? filter;
  final offsets = <int>[];
  int rows = 3;

  @override
  Future<List<ExpenseVoucherHeader>> listVouchers(
      {required String clientId,
      required String companyId,
      String? search,
      String? status,
      int limit = 50,
      int offset = 0}) async {
    filter = status;
    offsets.add(offset);
    return [
      for (var i = offset; i < rows && i < offset + limit; i++)
        ExpenseVoucherHeader.fromJson({
          'trans_no': 'EXV-${i + 1}',
          'trans_date': '2027-01-01',
          'supplier_name': 'Power utility',
          'bill_no': 'B-${i + 1}',
          'status': i.isOdd ? 'APPROVED' : 'DRAFT',
        })
    ].where((h) => status == null || h.status == status).toList();
  }

  @override
  Future<Map<String, dynamic>?> getHeader(
          {required String clientId, required String companyId, required String transNo}) async =>
      {
        'trans_no': 'EXV-7',
        'trans_date': '2027-01-01',
        'status': status,
        'location_id': 'loc-001',
        'supplier_id': 'power',
        'supplier': {'account_code': 'S-POWER', 'account_name': 'Power utility'},
        'currency_id': 'ccy-usd',
        'currency': {'currency_id': 'USD'},
        'rate_to_base': 1,
        'rate_to_local': 1,
        'bill_no': 'B-77',
        'bill_date': '2026-12-31',
        'posted_voucher_no': status == 'APPROVED' ? 'EXP-7' : null,
        'posted_voucher_date': status == 'APPROVED' ? '2027-01-01' : null,
      };

  @override
  Future<List<Map<String, dynamic>>> getLines(
          {required String clientId,
          required String companyId,
          required String transNo,
          required String transDate}) async =>
      [
        {
          'account_id': 'power-exp',
          'account': {'account_code': 'E-POWER', 'account_name': 'Electricity'},
          'amount': 200,
          'tax_group_id': 'vat',
          'tax_group': {'group_code': 'VAT', 'group_name': 'VAT 16%'},
        }
      ];

  @override
  Future<double?> getExchangeRate(
          {required String companyId,
          required String locationId,
          required String fromCurrency,
          required String toCurrency,
          required String rateDate}) async =>
      1;

  @override
  Future<Map<String, List<String>>> getTaxGroupMemberTaxIds(List<String> groupIds) async => {
        for (final g in groupIds) g: g == 'vat' ? ['t-vat'] : ['t-wht']
      };

  @override
  Future<Map<String, double>> getTaxRatesByIds({required List<String> taxIds, required String asOfDate}) async =>
      {'t-vat': 16, 't-wht': 5};

  @override
  Future<Map<String, bool>> getTaxWithholdingFlags(List<String> taxIds) async => {'t-vat': false, 't-wht': true};

  @override
  Future<String> save(
      {required Map<String, dynamic> header,
      required List<Map<String, dynamic>> lines,
      required String userId}) async {
    saved.add((header: header, lines: lines));
    return 'EXV-7';
  }

  @override
  Future<void> cacheVoucherLocally(
      {required String effectiveTransNo,
      required Map<String, dynamic> header,
      required List<Map<String, dynamic>> lines}) async {}

  @override
  Future<void> approve(
      {required String clientId,
      required String companyId,
      required String locationId,
      required String transNo,
      required String transDate,
      required String approvedBy}) async {
    approvals++;
    status = 'APPROVED';
  }
}

List<Override> _fixtures(_Repo repo, {bool add = true, bool edit = true, bool approve = true}) => [
      expenseVoucherRepositoryProvider.overrideWithValue(repo),
      syncEngineProvider.overrideWithValue(repo.queue),
      touchMenu(RouteNames.expenseVoucherList, add: add, edit: edit, approve: approve),
      interLocationModelProvider.overrideWith((_) async => 'SIMPLE'),
      accountsProvider.overrideWith((_) async => [
            for (final row in [
              ('power', 'Supplier', 'Power utility', null),
              ('cash', 'Cash', 'Main cash desk', null),
              ('power-exp', 'General', 'Electricity', 'vat'),
              ('rent', 'General', 'Office rent', null),
            ])
              {
                'id': row.$1,
                'account_code': 'A-${row.$1.toUpperCase()}',
                'account_name': row.$3,
                'account_nature': row.$2,
                'posting_allowed': true,
                'default_tax_group_id': row.$4,
                'parent': {'account_name': 'Ledger'},
                'rim_currencies': {'currency_id': 'USD'}
              },
          ]),
      currenciesProvider.overrideWith((_) async => [
            {'id': 'ccy-usd', 'currency_id': 'USD', 'currency_name': 'US Dollar'},
          ]),
      taxGroupsProvider.overrideWith((_) async => [
            {'id': 'vat', 'group_code': 'VAT', 'group_name': 'VAT 16%'},
            {'id': 'wht', 'group_code': 'WHT', 'group_name': 'Withholding 5%'},
          ]),
      baseCurrencyProvider.overrideWith((_) async => 'USD'),
      localCurrencyProvider.overrideWith((_) async => 'USD'),
    ];

Future<void> _entry(WidgetTester t, _Repo repo,
        {bool saved = false, bool add = true, bool edit = true, bool approve = true, bool offline = false}) =>
    startTouch(t, saved ? const ExpenseVoucherEntryScreen(editTransNo: 'EXV-7') : const ExpenseVoucherEntryScreen(),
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

Future<void> _fill(WidgetTester t) async {
  await _pick(t, 0, '[A-POWER] Power utility');
  await enterLabelled(t, 'Supplier bill no. *', 'B-1');
  await tapText(t, 'Select date');
  await tapText(t, 'OK');
  await _pick(t, 0, '[A-POWER-EXP] Electricity');
  await enterLabelled(t, 'Amount USD', '100');
}

void main() {
  testWidgets('supplier, bill and a taxed line preview the net payable and save', (t) async {
    final repo = _Repo();
    await _entry(t, repo);
    await _pick(t, 0, '[A-POWER] Power utility');
    expect(find.text('USD'), findsWidgets, reason: 'the supplier currency is applied');
    await enterLabelled(t, 'Supplier bill no. *', 'B-1');
    await tapText(t, 'Select date');
    await tapText(t, 'OK');
    await _pick(t, 0, '[A-POWER-EXP] Electricity');
    expect(find.text('VAT — VAT 16%'), findsOneWidget, reason: 'the account default tax group');
    await enterLabelled(t, 'Amount USD', '100');
    expect(find.text('USD 116.00'), findsWidgets);
    await tapText(t, 'Add line');
    await _pick(t, 0, '[A-RENT] Office rent');
    await enterLabelled(t, 'Amount USD', '50', index: 1);
    await tapText(t, 'No tax');
    await tapText(t, 'WHT — Withholding 5%');
    expect(find.text('USD 163.50'), findsWidgets);
    await tapText(t, 'Review');
    await tapText(t, 'Save draft');
    final saved = repo.saved.single;
    expect(saved.header['supplier_id'], 'power');
    expect(saved.header['bill_no'], 'B-1');
    expect([for (final l in saved.lines) (l['account_id'], l['amount'], l['tax_group_id'])],
        [('power-exp', 100.0, 'vat'), ('rent', 50.0, 'wht')]);
    expect(repo.approvals, 0);
  });

  testWidgets('the expense account list excludes cash and parties', (t) async {
    final repo = _Repo();
    await _entry(t, repo);
    await t.tap(find.text('Search by name or code').at(1));
    await t.pumpAndSettle();
    expect(find.text('[A-CASH] Main cash desk'), findsNothing);
    expect(find.text('[A-POWER] Power utility'), findsNothing);
    expect(find.text('[A-RENT] Office rent'), findsOneWidget);
  });

  testWidgets('a missing bill number stops the save with a message', (t) async {
    final repo = _Repo();
    await _entry(t, repo);
    await _pick(t, 0, '[A-POWER] Power utility');
    await _pick(t, 0, '[A-RENT] Office rent');
    await enterLabelled(t, 'Amount USD', '40');
    await tapText(t, 'Review');
    await tapText(t, 'Save draft');
    expect(find.textContaining('Bill No and Bill Date'), findsOneWidget);
    expect(repo.saved, isEmpty);
  });

  testWidgets('a changed saved draft must be saved before approval', (t) async {
    final repo = _Repo();
    await _entry(t, repo, saved: true);
    expect(find.text('USD 232.00'), findsWidgets);
    await enterLabelled(t, 'Amount USD', '250');
    await tapText(t, 'Review');
    expect(find.text('Save your changes before approving this draft.'), findsOneWidget);
    expect(find.text('Approve voucher'), findsNothing);
    await tapText(t, 'Save draft');
    await tapText(t, 'Review');
    await tapText(t, 'Approve voucher');
    await tapText(t, 'Approve');
    expect(repo.approvals, 1);
  });

  testWidgets('an approver without edit rights can only approve', (t) async {
    final repo = _Repo();
    await _entry(t, repo, saved: true, add: false, edit: false);
    expect(labelled('Amount USD'), findsNothing);
    expect(find.text('Add line'), findsNothing);
    await tapText(t, 'Review');
    expect(find.text('Save draft'), findsNothing);
    await tapText(t, 'Approve voucher');
    await tapText(t, 'Approve');
    expect(repo.approvals, 1);
  });

  testWidgets('offline re-save replaces one pending draft and never approves', (t) async {
    final repo = _Repo();
    await _entry(t, repo, offline: true);
    await _fill(t);
    await tapText(t, 'Review');
    expect(find.text('Save & approve'), findsNothing);
    await tapText(t, 'Save draft');
    await enterLabelled(t, 'Amount USD', '120');
    await tapText(t, 'Review');
    await tapText(t, 'Save draft');
    expect(repo.queue.payloads, hasLength(1));
    expect((repo.queue.payloads.single['p_lines'] as List).single['amount'], 120);
    expect(repo.saved, isEmpty);
    await rotateTouch(t);
    expect(t.widget<TextField>(labelled('Amount USD')).controller!.text, '120');
  });

  testWidgets('register filters by posted status and loads more', (t) async {
    final repo = _Repo()..rows = 60;
    await startTouch(t, const ExpenseVoucherListScreen(), _fixtures(repo));
    expect(find.widgetWithText(DocumentPanel, 'EXV-1'), findsOneWidget);
    expect(find.text('Power utility'), findsWidgets);
    await t.scrollUntilVisible(find.byKey(const Key('finance-load-more')), 400,
        scrollable: find.byType(Scrollable).last);
    await t.tap(find.byKey(const Key('finance-load-more')));
    await t.pumpAndSettle();
    expect(repo.offsets, [0, 50]);
    await tapText(t, 'Posted', first: true);
    expect(repo.filter, 'APPROVED');
  });
}
