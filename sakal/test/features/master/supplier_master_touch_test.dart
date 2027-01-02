import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakal/core/network/dio_client.dart';
import 'package:sakal/core/providers/master_cache_providers.dart';
import 'package:sakal/features/master/presentation/screens/supplier_master_screen.dart';

import '../../test_helpers/pump_app.dart';

// The screen talks to DioClient.instance directly, so the HTTP adapter is
// swapped for a fake (same technique as print_template_list_screen_test).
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

void _phone(WidgetTester t, [Size size = const Size(390, 844)]) {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
}

Future<void> _settle(WidgetTester t, {int times = 12}) async {
  for (var i = 0; i < times; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

final _suppliers = [
  {
    'id': 'sup-1',
    'account_code': 'S001',
    'account_name': 'Kinshasa Wholesale',
    'parent_id': 'grp-1',
    'phone': '0991',
    'contact_person': 'Amani',
    'account_currency_id': 'ccy-usd',
    'credit_days': 30,
    'is_active': true,
    'is_credit_blocked': false,
  },
  {
    'id': 'sup-2',
    'account_code': 'S002',
    'account_name': 'Old Shop',
    'parent_id': 'grp-1',
    'is_active': false,
    'credit_days': 30,
  },
];

void main() {
  late HttpClientAdapter original;
  late _FakeAdapter fake;
  var hasTransactions = false;
  var std = 'OHADA';

  Object? route(RequestOptions o) {
    final q = o.queryParameters;
    switch (o.path) {
      case '/rim_accounts' when o.method == 'GET':
        return q['posting_allowed'] == 'eq.false'
            ? [
                {'id': 'grp-1', 'account_code': '401', 'account_name': 'Trade Creditors'},
              ]
            : _suppliers;
      case '/rid_finance_lines':
        return hasTransactions ? [{'id': 'x'}] : [];
      case '/rpc/fn_next_account_code':
        return 'S003';
      case '/rim_common_master_types':
        return [];
      default:
        return [];
    }
  }

  setUp(() {
    hasTransactions = false;
    std = 'OHADA';
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_secureStorage, (call) async => call.method == 'readAll' ? <String, String>{} : null);
    original = DioClient.instance.httpClientAdapter;
    fake = _FakeAdapter(route);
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

  List<Override> overrides() => [
        currenciesProvider.overrideWith((ref) async => [
              {'id': 'ccy-usd', 'currency_id': 'USD', 'currency_name': 'US Dollar'},
              {'id': 'ccy-cdf', 'currency_id': 'CDF', 'currency_name': 'Congolese Franc'},
            ]),
        countriesProvider.overrideWith((ref) async => [
              {'id': 'cd', 'country_code': 'CD', 'country_name': 'DR Congo', 'is_active': true},
            ]),
        baseCurrencyProvider.overrideWith((ref) async => 'USD'),
        accountingStdProvider.overrideWith((ref) async => std),
        accountsProvider.overrideWith((ref) async => []),
      ];

  Future<void> open(WidgetTester t) async {
    _phone(t);
    await pumpApp(t, const SupplierMasterScreen(), overrides: overrides(), session: testSession());
    await _settle(t);
  }

  List<RequestOptions> writes(String method) =>
      fake.requests.where((r) => r.method == method && r.path == '/rim_accounts').toList();

  testWidgets('phone list shows suppliers and filters to inactive ones', (t) async {
    await open(t);
    expect(find.byKey(const Key('supplier_search')), findsOneWidget);
    expect(find.byKey(const Key('new_supplier')), findsOneWidget);
    expect(find.text('Kinshasa Wholesale'), findsOneWidget);
    expect(find.text('Old Shop'), findsOneWidget);

    await t.tap(find.text('Inactive').first); // the tab; a card badge says it too
    await _settle(t);
    expect(find.text('Kinshasa Wholesale'), findsNothing);
    expect(find.text('Old Shop'), findsOneWidget);
  });

  testWidgets('phone adds a supplier under the group with the next code and base currency', (t) async {
    await open(t);
    await t.tap(find.byKey(const Key('new_supplier')));
    await _settle(t);
    expect(find.textContaining('USD — US Dollar'), findsOneWidget);

    await t.enterText(find.byKey(const Key('supplier_name')), 'Goma Imports');
    await t.tap(find.byKey(const Key('save_supplier')));
    await _settle(t);

    final post = writes('POST').single.data as Map<String, dynamic>;
    expect(post['account_name'], 'Goma Imports');
    expect(post['account_code'], 'S003');
    expect(post['parent_id'], 'grp-1');
    expect(post['account_currency_id'], 'ccy-usd');
    expect(post['account_nature'], 'Supplier');
    expect(find.text('Goma Imports added.'), findsOneWidget);
  });

  testWidgets('phone refuses credit days that are not a whole number', (t) async {
    await open(t);
    await t.tap(find.byKey(const Key('new_supplier')));
    await _settle(t);
    await t.enterText(find.byKey(const Key('supplier_name')), 'Goma Imports');
    await t.scrollUntilVisible(find.byKey(const Key('supplier_credit_days')), 200,
        scrollable: find.byType(Scrollable).first);
    await t.enterText(find.byKey(const Key('supplier_credit_days')), 'abc');
    await t.tap(find.byKey(const Key('save_supplier')));
    await _settle(t);

    expect(find.text('Check supplier'), findsOneWidget);
    expect(find.textContaining('Credit days must be a whole number'), findsOneWidget);
    expect(writes('POST'), isEmpty);
  });

  testWidgets('phone edit keeps the currency locked when the supplier has postings, and saves', (t) async {
    hasTransactions = true;
    await open(t);
    await t.tap(find.text('Kinshasa Wholesale'));
    await _settle(t);
    expect(find.text('Locked: this supplier already has posted transactions.'), findsOneWidget);

    await t.scrollUntilVisible(find.byKey(const Key('supplier_phone')), 200,
        scrollable: find.byType(Scrollable).first);
    await t.enterText(find.byKey(const Key('supplier_phone')), '0999');
    await t.tap(find.byKey(const Key('save_supplier')));
    await _settle(t);

    final patch = writes('PATCH').single;
    expect(patch.queryParameters['id'], 'eq.sup-1');
    expect((patch.data as Map<String, dynamic>)['phone'], '0999');
    expect((patch.data as Map<String, dynamic>)['account_currency_id'], 'ccy-usd');
  });

  testWidgets('closing an edited supplier asks before discarding', (t) async {
    await open(t);
    await t.tap(find.text('Kinshasa Wholesale'));
    await _settle(t);
    await t.enterText(find.byKey(const Key('supplier_name')), 'Kinshasa Wholesale Ltd');
    await t.tap(find.byKey(const Key('close_supplier')));
    await _settle(t);
    expect(find.text('Discard changes?'), findsOneWidget);

    await t.tap(find.text('Keep editing'));
    await _settle(t);
    expect(find.byKey(const Key('save_supplier')), findsOneWidget);

    await t.tap(find.byKey(const Key('close_supplier')));
    await _settle(t);
    await t.tap(find.byKey(const Key('supplier_discard')));
    await _settle(t);
    expect(find.byKey(const Key('new_supplier')), findsOneWidget);
    expect(writes('PATCH'), isEmpty);
  });

  testWidgets('a new supplier takes the company accounting standard, not always OHADA', (t) async {
    std = 'ZAMBIA';
    await open(t);
    await t.tap(find.byKey(const Key('new_supplier')));
    await _settle(t);
    await t.enterText(find.byKey(const Key('supplier_name')), 'Lusaka Supplies');
    await t.tap(find.byKey(const Key('save_supplier')));
    await _settle(t);
    final post = writes('POST').single.data as Map<String, dynamic>;
    expect(post['accounting_std'], 'ZAMBIA');
    expect(post['account_nature'], 'Supplier');
  });

  testWidgets('a credit limit that is not a number is refused, never saved as empty', (t) async {
    await open(t);
    await t.tap(find.text('Kinshasa Wholesale'));
    await _settle(t);
    await t.scrollUntilVisible(find.byKey(const Key('supplier_credit_limit')), 200,
        scrollable: find.byType(Scrollable).first);
    await t.enterText(find.byKey(const Key('supplier_credit_limit')), '12,500.50');
    await t.tap(find.byKey(const Key('save_supplier')));
    await _settle(t);
    expect(find.textContaining('is not a number'), findsOneWidget);
    expect(writes('PATCH'), isEmpty);
    await t.tap(find.text('Close').last);
    await _settle(t);
    await t.enterText(find.byKey(const Key('supplier_credit_limit')), '12500.50');
    await t.tap(find.byKey(const Key('save_supplier')));
    await _settle(t);
    expect((writes('PATCH').single.data as Map<String, dynamic>)['credit_limit'], 12500.5);
  });

  testWidgets('supplier phone has no delivery locations and fits 320 wide', (t) async {
    _phone(t, const Size(320, 640));
    await pumpApp(t, const SupplierMasterScreen(), overrides: overrides(), session: testSession());
    await _settle(t);
    await t.tap(find.text('Kinshasa Wholesale'));
    await _settle(t);
    expect(find.textContaining('Delivery locations'), findsNothing);
    expect(t.takeException(), isNull);
  });
}
