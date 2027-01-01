import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakal/core/network/dio_client.dart';
import 'package:sakal/core/router/route_names.dart';
import 'package:sakal/core/widgets/mobile_document_widgets.dart';
import 'package:sakal/features/finance/presentation/screens/bank_accounts_screen.dart';
import 'package:sakal/features/finance/presentation/screens/bank_statement_format_screen.dart';

import '../../test_helpers/pump_app.dart';
import 'finance_touch_helpers.dart';

const _secureStorage = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);
  final Object? Function(RequestOptions o) handler;
  final requests = <RequestOptions>[];
  int? failStatus;

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? body, Future<void>? cancel) async {
    requests.add(o);
    if (failStatus != null && o.method != 'GET') {
      return ResponseBody.fromString(jsonEncode({'message': 'DUPLICATE', 'details': 'This bank account is already set up.'}),
          failStatus!, headers: {Headers.contentTypeHeader: [Headers.jsonContentType]});
    }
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
          '/rim_bank_accounts' when o.method == 'GET' => [
              {
                'id': 'ba-1',
                'account_id': 'bank-1',
                'account': {'account_code': 'B01', 'account_name': 'Current account'},
                'bank_name': 'Rawbank',
                'account_number': '0042',
                'is_active': true,
              },
              {
                'id': 'ba-2',
                'account_id': 'bank-2',
                'account': {'account_code': 'B02', 'account_name': 'Savings'},
                'bank_name': 'Equity',
                'is_active': false,
              },
            ],
          '/rim_accounts' => [
              {'id': 'bank-1', 'account_code': 'B01', 'account_name': 'Current account'},
              {'id': 'bank-3', 'account_code': 'B03', 'account_name': 'Dollar account'},
            ],
          '/rim_bank_statement_formats' when o.method == 'GET' => [
              {'id': 'f-1', 'format_name': 'Rawbank CSV', 'file_type': 'CSV', 'header_skip_rows': 1, 'is_active': true},
            ],
          _ => [],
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

  List<RequestOptions> writes(String path, String method) =>
      fake.requests.where((r) => r.method == method && r.path == path).toList();

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await _settle(t);
    await t.tap(f);
    await _settle(t);
  }

  Future<void> start(WidgetTester t, Widget page, String route, {bool edit = true}) async {
    await startTouch(t, page, [touchMenu(route, add: edit, edit: edit)]);
    await _settle(t);
  }

  testWidgets('bank accounts: search and status tabs filter the list', (t) async {
    await start(t, const BankAccountsScreen(), RouteNames.bankAccounts);
    expect(find.widgetWithText(DocumentPanel, 'Rawbank'), findsOneWidget);
    expect(find.text('A/c 0042 · Format chosen on upload'), findsOneWidget);
    await t.enterText(find.byKey(const Key('finance-search')), 'savings');
    await _settle(t);
    expect(find.widgetWithText(DocumentPanel, 'Rawbank'), findsNothing);
    expect(find.widgetWithText(DocumentPanel, 'Equity'), findsOneWidget);
    await t.enterText(find.byKey(const Key('finance-search')), '');
    await t.tap(find.text('Active').first);
    await _settle(t);
    expect(find.widgetWithText(DocumentPanel, 'Equity'), findsNothing);
  });

  testWidgets('bank accounts: the editor stays open until valid, then saves', (t) async {
    await start(t, const BankAccountsScreen(), RouteNames.bankAccounts);
    await t.tap(find.byKey(const Key('finance-new')));
    await _settle(t);
    await t.enterText(labelled('Bank Name *'), 'Trust Merchant');
    await t.tap(find.text('Save'));
    await _settle(t);
    expect(find.text('Select a bank ledger account and enter the bank name.'), findsOneWidget);
    expect(writes('/rim_bank_accounts', 'POST'), isEmpty);
    await t.tap(find.text('Search by name or code'));
    await _settle(t);
    await t.tap(find.text('[B03] Dollar account'));
    await _settle(t);
    await t.tap(find.text('Save'));
    await _settle(t);
    final post = writes('/rim_bank_accounts', 'POST').single.data as Map<String, dynamic>;
    expect([post['account_id'], post['bank_name'], post['account_number']], ['bank-3', 'Trust Merchant', null]);
    expect(find.text('Save'), findsNothing, reason: 'the editor closed after a successful save');
    expect(t.takeException(), isNull);
  });

  testWidgets('bank accounts: a server error keeps the editor and its input', (t) async {
    await start(t, const BankAccountsScreen(), RouteNames.bankAccounts);
    fake.failStatus = 409;
    await t.tap(find.widgetWithText(DocumentPanel, 'Rawbank'));
    await _settle(t);
    await t.enterText(labelled('Branch'), 'Gombe');
    await t.tap(find.text('Save'));
    await _settle(t);
    expect(find.textContaining('already set up'), findsOneWidget);
    expect(t.widget<TextField>(labelled('Branch')).controller!.text, 'Gombe');
    await t.tap(find.text('Cancel'));
    await _settle(t);
    expect(t.takeException(), isNull, reason: 'controllers outlive the closing sheet');
  });

  testWidgets('bank accounts: deactivating asks first and is separate from editing', (t) async {
    await start(t, const BankAccountsScreen(), RouteNames.bankAccounts);
    await t.tap(find.text('Deactivate').first);
    await _settle(t);
    await t.tap(find.text('Cancel'));
    await _settle(t);
    expect(writes('/rim_bank_accounts', 'PATCH'), isEmpty);
    await t.tap(find.text('Deactivate').first);
    await _settle(t);
    await t.tap(find.widgetWithText(FilledButton, 'Deactivate'));
    await _settle(t);
    expect((writes('/rim_bank_accounts', 'PATCH').single.data as Map)['is_active'], false);
  });

  testWidgets('bank accounts: read-only users get no editor or toggle', (t) async {
    await start(t, const BankAccountsScreen(), RouteNames.bankAccounts, edit: false);
    expect(find.byKey(const Key('finance-new')), findsNothing);
    expect(find.text('Deactivate'), findsNothing);
    await t.tap(find.widgetWithText(DocumentPanel, 'Rawbank'));
    await _settle(t);
    expect(find.text('Save'), findsNothing);
  });

  testWidgets('statement formats: a blank name or bad PDF column is caught in place', (t) async {
    await start(t, const BankStatementFormatScreen(), RouteNames.bankStatementFormats);
    expect(find.widgetWithText(DocumentPanel, 'Rawbank CSV'), findsOneWidget);
    await t.tap(find.byKey(const Key('finance-new')));
    await _settle(t);
    await tap(t, find.text('Save'));
    expect(find.text('Enter a format name.'), findsOneWidget);
    await t.ensureVisible(labelled('Format Name * (e.g. HDFC Bank)'));
    await t.enterText(labelled('Format Name * (e.g. HDFC Bank)'), 'Equity PDF');
    await tap(t, find.text('CSV'));
    await tap(t, find.text('PDF').last);
    await t.ensureVisible(labelled('Transaction Date'));
    await t.enterText(labelled('Transaction Date'), '2.5');
    await tap(t, find.text('Save'));
    expect(find.textContaining('position: 1, 2, 3'), findsOneWidget);
    await t.enterText(labelled('Transaction Date'), '2');
    await tap(t, find.text('Save'));
    final post = writes('/rim_bank_statement_formats', 'POST').single.data as Map<String, dynamic>;
    expect(post['format_name'], 'Equity PDF');
    expect(post['file_type'], 'PDF');
    expect(post['column_mapping'], {'txn_date': '2'});
    expect(t.takeException(), isNull);
  });

  testWidgets('desktop dialog keeps input on a blank bank name and closes cleanly', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1280, 900);
    addTearDown(t.view.reset);
    await pumpApp(t, const BankAccountsScreen(), overrides: [touchMenu(RouteNames.bankAccounts)], session: testSession());
    await _settle(t);
    await t.tap(find.text('New Bank Account'));
    await _settle(t);
    expect(find.byType(AlertDialog), findsOneWidget);
    await t.enterText(find.widgetWithText(TextField, 'Branch'), 'Gombe');
    await t.tap(find.text('Save'));
    await _settle(t);
    expect(find.text('Select a bank ledger account and enter the bank name.'), findsOneWidget);
    expect(find.byType(AlertDialog), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await _settle(t);
    expect(find.byType(AlertDialog), findsNothing);
    expect(t.takeException(), isNull);
  });
}
