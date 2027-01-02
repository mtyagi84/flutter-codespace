import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakal/core/models/menu_models.dart';
import 'package:sakal/core/network/dio_client.dart';
import 'package:sakal/core/providers/session_provider.dart';
import 'package:sakal/core/router/route_names.dart';
import 'package:sakal/features/finance/presentation/screens/bank_reconciliation_matching_screen.dart';

import 'finance_touch_helpers.dart';

const _secureStorage = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);
  final Object? Function(RequestOptions o) handler;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? body, Future<void>? cancel) async {
    requests.add(o);
    return ResponseBody.fromString(jsonEncode(handler(o) ?? []), 200, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }

  @override
  void close({bool force = false}) {}
}

Future<void> _settle(WidgetTester t, {int times = 12}) async {
  for (var i = 0; i < times; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  late HttpClientAdapter original;
  late _FakeAdapter fake;

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_secureStorage, (call) async => call.method == 'readAll' ? <String, String>{} : null);
    original = DioClient.instance.httpClientAdapter;
    fake = _FakeAdapter((o) => switch (o.path) {
          '/rim_bank_accounts' => [
              {
                'id': 'ba-1',
                'bank_name': 'Rawbank',
                'account_id': 'bank-ledger',
                'account': {'account_code': 'B01', 'account_name': 'Current account'},
              },
            ],
          '/ric_companies' => [
              {'base_currency': 'USD'}
            ],
          '/v_bank_reconciliation_book_lines' => [
              {'finance_line_id': 'fl-1', 'trans_no': 'BRV-1', 'trans_date': '2026-12-05', 'voucher_type_code': 'BRV', 'trans_nature': 'DR', 'base_amount': 60},
              {'finance_line_id': 'fl-2', 'trans_no': 'BPV-2', 'trans_date': '2026-12-07', 'voucher_type_code': 'BPV', 'trans_nature': 'CR', 'base_amount': 25},
            ],
          '/v_bank_reconciliation_statement_lines' => [
              {'bank_statement_line_id': 'sl-1', 'statement_no': 'BS-1', 'txn_no': 'T1', 'txn_date': '2026-12-05', 'credit_amount': 60},
              {'bank_statement_line_id': 'sl-2', 'statement_no': 'BS-1', 'txn_no': 'T2', 'txn_date': '2026-12-09', 'debit_amount': 4, 'remarks': 'Bank fee'},
            ],
          '/rpc/fn_bank_reconciliation_summary' => [
              {'adjusted_book_balance': 500, 'adjusted_bank_balance': 496, 'reconciliation_diff': 4}
            ],
          '/rpc/fn_auto_match_bank_statement' => [
              {'matched_pairs': 1}
            ],
          '/rim_accounts' => [
              {'id': 'fees', 'account_code': 'E01', 'account_name': 'Bank charges'}
            ],
          '/rpc/fn_save_finance_voucher' => 'JV-9',
          _ => null,
        });
    DioClient.instance.httpClientAdapter = fake;
    DioClient.instance.options
      ..connectTimeout = null
      ..receiveTimeout = null
      ..sendTimeout = null;
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_secureStorage, null);
    DioClient.instance.httpClientAdapter = original;
  });

  List<RequestOptions> posts(String path) => fake.requests.where((r) => r.method == 'POST' && r.path == path).toList();

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await _settle(t);
    await t.tap(f);
    await _settle(t);
  }

  MenuFeature feature(String route, {bool add = true, bool edit = true, bool approve = false}) => MenuFeature(
        featureCode: route, featureName: route, screenName: route, serialNo: 1,
        addAllowed: add, editAllowed: edit, approveAllowed: approve,
        copyAllowed: false, excelUploadAllowed: false,
      );

  Override menu(List<MenuFeature> features) => menuProvider.overrideWith((ref) => [
        MenuModule(moduleCode: 'FIN', moduleName: 'Finance', serialNo: 1, groups: [
          MenuGroup(groupCode: 'BANK', groupName: 'Bank', serialNo: 1, features: features),
        ]),
      ]);

  Future<void> loaded(WidgetTester t,
      {bool add = true, bool edit = true, bool journal = true, List<MenuFeature>? features}) async {
    await startTouch(t, const BankReconciliationMatchingScreen(), [
      menu(features ??
          [
            feature(RouteNames.bankReconciliation, add: add, edit: edit),
            if (journal) feature(RouteNames.journalEntry, approve: true),
          ]),
    ]);
    await _settle(t);
    await tap(t, find.text('Select bank account'));
    await tap(t, find.text('Rawbank'));
    await tap(t, find.text('Load entries'));
  }

  testWidgets('selections persist across the two views and the footer shows the difference', (t) async {
    await loaded(t);
    expect(find.text('Difference'), findsOneWidget, reason: 'the summary is not yet reconciled');
    await tap(t, find.text('BRV-1 · 2026-12-05'));
    expect(find.text('Difference 60.00'), findsOneWidget);
    await tap(t, find.text('Bank · 2'));
    await tap(t, find.text('T1 · 2026-12-05'));
    expect(find.text('Selections agree'), findsOneWidget);
    await tap(t, find.text('Book · 2'));
    expect(t.widget<Checkbox>(find.byType(Checkbox).first).value, true);
    await rotateTouch(t);
    expect(find.text('Selections agree'), findsOneWidget);
    await tap(t, find.text('Review'));
    await tap(t, find.text('Confirm match'));
    final body = posts('/rpc/fn_create_reconciliation_match').single.data as Map<String, dynamic>;
    expect(body['p_finance_line_ids'], ['fl-1']);
    expect(body['p_statement_line_ids'], ['sl-1']);
  });

  testWidgets('a mismatched selection can be reviewed but not confirmed', (t) async {
    await loaded(t);
    await tap(t, find.text('BPV-2 · 2026-12-07'));
    await tap(t, find.text('Bank · 2'));
    await tap(t, find.text('T1 · 2026-12-05'));
    await tap(t, find.text('Review'));
    expect(find.text('Confirm match'), findsNothing);
    expect(find.textContaining('totals agree'), findsOneWidget);
  });

  testWidgets('booking a bank fee needs an account and posts a journal', (t) async {
    await loaded(t);
    await tap(t, find.text('Bank · 2'));
    await tap(t, find.text('Book this').last);
    await tap(t, find.text('Post'));
    expect(find.text('Select the counterpart account.'), findsOneWidget);
    expect(posts('/rpc/fn_save_finance_voucher'), isEmpty);
    await tap(t, find.text('Search by name or code'));
    await tap(t, find.text('[E01] Bank charges'));
    await tap(t, find.text('Post'));
    final lines = (posts('/rpc/fn_save_finance_voucher').single.data as Map)['p_lines'] as List;
    expect([for (final l in lines) (l['account_id'], l['trans_nature'], l['trans_amount'])],
        [('bank-ledger', 'CR', 4.0), ('fees', 'DR', 4.0)]);
    expect(posts('/rpc/fn_post_finance_voucher'), hasLength(1));
    expect(t.takeException(), isNull);
  });

  testWidgets('read-only users can view but not match or book', (t) async {
    await loaded(t, add: false, edit: false);
    expect(find.text('Auto-match'), findsNothing);
    await tap(t, find.text('Bank · 2'));
    expect(find.text('Book this'), findsNothing);
    await tap(t, find.text('T1 · 2026-12-05'));
    expect(t.widget<Checkbox>(find.byType(Checkbox).first).value, false);
  });

  testWidgets('auto-match runs for the loaded period', (t) async {
    await loaded(t);
    await tap(t, find.text('Auto-match'));
    expect((posts('/rpc/fn_auto_match_bank_statement').single.data as Map)['p_bank_account_id'], 'ba-1');
  });

  Future<List<int>> actionCounts(WidgetTester t) async {
    final autoMatch = find.text('Auto-match').evaluate().length;
    await tap(t, find.text('Bank · 2'));
    return [autoMatch, find.text('Book this').evaluate().length];
  }

  testWidgets('statement edits do not grant reconciliation actions', (t) async {
    await loaded(t, features: [
      feature(RouteNames.bankStatements),
      feature(RouteNames.bankReconciliation, add: false, edit: false),
      feature(RouteNames.journalEntry, approve: true),
    ]);
    expect(await actionCounts(t), [0, 0], reason: 'reconciliation is read-only even for a statement editor');
  });

  testWidgets('a reconciler without statement rights can match and book', (t) async {
    await loaded(t, features: [
      feature(RouteNames.bankStatements, add: false, edit: false),
      feature(RouteNames.bankReconciliation),
      feature(RouteNames.journalEntry, approve: true),
    ]);
    expect(await actionCounts(t), [1, 2]);
  });

  testWidgets('matching without journal rights hides Book this', (t) async {
    await loaded(t, journal: false);
    expect(await actionCounts(t), [1, 0]);
  });

  testWidgets('journal add rights without approve cannot book', (t) async {
    await loaded(t, features: [
      feature(RouteNames.bankReconciliation),
      feature(RouteNames.journalEntry),
    ]);
    expect(await actionCounts(t), [1, 0], reason: 'posting a journal needs approve rights on the server');
  });

  testWidgets('a missing reconciliation feature grants nothing', (t) async {
    await loaded(t, features: [feature(RouteNames.journalEntry, approve: true)]);
    expect(await actionCounts(t), [0, 0]);
  });
}
