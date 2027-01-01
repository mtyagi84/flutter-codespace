import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakal/core/network/dio_client.dart';
import 'package:sakal/core/providers/master_cache_providers.dart';
import 'package:sakal/features/master/presentation/screens/customer_master_screen.dart';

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

final _customers = [
  {
    'id': 'cus-1',
    'account_code': 'C001',
    'account_name': 'Kivu Traders',
    'parent_id': 'grp-1',
    'phone': '0991',
    'contact_person': 'Amani',
    'account_currency_id': 'ccy-usd',
    'credit_days': 30,
    'is_active': true,
    'is_credit_blocked': false,
  },
  {
    'id': 'cus-2',
    'account_code': 'C002',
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
  var locations = <Map<String, dynamic>>[];

  Object? route(RequestOptions o) {
    final q = o.queryParameters;
    switch (o.path) {
      case '/rim_accounts' when o.method == 'GET':
        return q['posting_allowed'] == 'eq.false'
            ? [
                {'id': 'grp-1', 'account_code': '411', 'account_name': 'Trade Debtors'},
              ]
            : _customers;
      case '/rid_finance_lines':
        return hasTransactions ? [{'id': 'x'}] : [];
      case '/rpc/fn_next_account_code':
        return 'C003';
      case '/rim_customer_delivery_locations' when o.method == 'GET':
        return locations;
      case '/rim_common_master_types':
        return [];
      default:
        return [];
    }
  }

  setUp(() {
    hasTransactions = false;
    locations = [];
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
        accountingStdProvider.overrideWith((ref) async => 'OHADA'),
        accountsProvider.overrideWith((ref) async => []),
      ];

  Future<void> open(WidgetTester t) async {
    _phone(t);
    await pumpApp(t, const CustomerMasterScreen(), overrides: overrides(), session: testSession());
    await _settle(t);
  }

  List<RequestOptions> writes(String method) =>
      fake.requests.where((r) => r.method == method && r.path == '/rim_accounts').toList();

  testWidgets('phone list shows customers and filters to inactive ones', (t) async {
    await open(t);
    expect(find.byKey(const Key('customer_search')), findsOneWidget);
    expect(find.byKey(const Key('new_customer')), findsOneWidget);
    expect(find.text('Kivu Traders'), findsOneWidget);
    expect(find.text('Old Shop'), findsOneWidget);

    await t.tap(find.text('Inactive').first); // the tab; a card badge says it too
    await _settle(t);
    expect(find.text('Kivu Traders'), findsNothing);
    expect(find.text('Old Shop'), findsOneWidget);
  });

  testWidgets('phone adds a customer under the group with the next code and base currency', (t) async {
    await open(t);
    await t.tap(find.byKey(const Key('new_customer')));
    await _settle(t);
    expect(find.textContaining('USD — US Dollar'), findsOneWidget);

    await t.enterText(find.byKey(const Key('customer_name')), 'Lubumbashi Mart');
    await t.tap(find.byKey(const Key('save_customer')));
    await _settle(t);

    final post = writes('POST').single.data as Map<String, dynamic>;
    expect(post['account_name'], 'Lubumbashi Mart');
    expect(post['account_code'], 'C003');
    expect(post['parent_id'], 'grp-1');
    expect(post['account_currency_id'], 'ccy-usd');
    expect(post['account_nature'], 'Customer');
    expect(find.text('Lubumbashi Mart added.'), findsOneWidget);
  });

  testWidgets('phone refuses credit days that are not a whole number', (t) async {
    await open(t);
    await t.tap(find.byKey(const Key('new_customer')));
    await _settle(t);
    await t.enterText(find.byKey(const Key('customer_name')), 'Lubumbashi Mart');
    await t.scrollUntilVisible(find.byKey(const Key('customer_credit_days')), 200,
        scrollable: find.byType(Scrollable).first);
    await t.enterText(find.byKey(const Key('customer_credit_days')), 'abc');
    await t.tap(find.byKey(const Key('save_customer')));
    await _settle(t);

    expect(find.text('Check customer'), findsOneWidget);
    expect(find.textContaining('Credit days must be a whole number'), findsOneWidget);
    expect(writes('POST'), isEmpty);
  });

  testWidgets('phone edit keeps the currency locked when the customer has postings, and saves', (t) async {
    hasTransactions = true;
    await open(t);
    await t.tap(find.text('Kivu Traders'));
    await _settle(t);
    expect(find.text('Locked: this customer already has posted transactions.'), findsOneWidget);

    await t.scrollUntilVisible(find.byKey(const Key('customer_phone')), 200,
        scrollable: find.byType(Scrollable).first);
    await t.enterText(find.byKey(const Key('customer_phone')), '0999');
    await t.tap(find.byKey(const Key('save_customer')));
    await _settle(t);

    final patch = writes('PATCH').single;
    expect(patch.queryParameters['id'], 'eq.cus-1');
    expect((patch.data as Map<String, dynamic>)['phone'], '0999');
    expect((patch.data as Map<String, dynamic>)['account_currency_id'], 'ccy-usd');
  });

  testWidgets('closing an edited customer asks before discarding', (t) async {
    await open(t);
    await t.tap(find.text('Kivu Traders'));
    await _settle(t);
    await t.enterText(find.byKey(const Key('customer_name')), 'Kivu Traders Ltd');
    await t.tap(find.byKey(const Key('close_customer')));
    await _settle(t);
    expect(find.text('Discard changes?'), findsOneWidget);

    await t.tap(find.text('Keep editing'));
    await _settle(t);
    expect(find.byKey(const Key('save_customer')), findsOneWidget);

    await t.tap(find.byKey(const Key('close_customer')));
    await _settle(t);
    await t.tap(find.byKey(const Key('customer_discard')));
    await _settle(t);
    expect(find.byKey(const Key('new_customer')), findsOneWidget);
    expect(writes('PATCH'), isEmpty);
  });

  testWidgets('deleting a delivery location asks first', (t) async {
    locations = [
      {'id': 'loc-1', 'location_name': 'Warehouse gate', 'is_default': true, 'is_active': true},
    ];
    await open(t);
    await t.tap(find.text('Kivu Traders'));
    await _settle(t);
    await t.scrollUntilVisible(find.byKey(const ValueKey('customer_location_delete_loc-1')), 200,
        scrollable: find.byType(Scrollable).first);
    await t.ensureVisible(find.byKey(const ValueKey('customer_location_delete_loc-1')));
    await _settle(t);
    await t.tap(find.byKey(const ValueKey('customer_location_delete_loc-1')));
    await _settle(t);
    expect(find.text('Delete delivery location'), findsOneWidget);
    expect(fake.requests.where((r) => r.method == 'PATCH'), isEmpty);

    await t.tap(find.byKey(const Key('customer_location_delete_confirm')));
    await _settle(t);
    final patch = fake.requests.singleWhere((r) => r.method == 'PATCH');
    expect(patch.path, '/rim_customer_delivery_locations');
    expect((patch.data as Map<String, dynamic>)['is_deleted'], true);
  });
}
