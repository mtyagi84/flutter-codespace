import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakal/core/network/dio_client.dart';
import 'package:sakal/features/master/presentation/screens/sales_executive_master_screen.dart';

import '../../test_helpers/pump_app.dart';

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

void _phone(WidgetTester t) {
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
}

Future<void> _settle(WidgetTester t, {int times = 12}) async {
  for (var i = 0; i < times; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

const _executives = [
  {
    'id': 'ex-1',
    'employee_code': 'E01',
    'full_name': 'Grace Mbuyi',
    'phone': '0811',
    'linked_user_id': 'usr-gone',
    'linked_user': {'full_name': 'Grace M'},
    'is_active': true,
  },
  {'id': 'ex-2', 'employee_code': 'E02', 'full_name': 'Paul Kasongo', 'is_active': false},
];

void main() {
  late HttpClientAdapter original;
  late _FakeAdapter fake;

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_secureStorage, (call) async => call.method == 'readAll' ? <String, String>{} : null);
    original = DioClient.instance.httpClientAdapter;
    fake = _FakeAdapter((o) => switch (o.path) {
          '/rim_sales_executives' when o.method == 'GET' => _executives,
          // The linked user of E01 is no longer an active user.
          '/rim_users' => [
              {'id': 'usr-1', 'full_name': 'Admin'},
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

  List<RequestOptions> writes(String method) =>
      fake.requests.where((r) => r.method == method && r.path == '/rim_sales_executives').toList();

  testWidgets('phone list shows executives and filters by status', (t) async {
    _phone(t);
    await pumpApp(t, const SalesExecutiveMasterScreen(), session: testSession());
    await _settle(t);
    expect(find.byKey(const Key('executive_search')), findsOneWidget);
    expect(find.text('Grace Mbuyi'), findsOneWidget);
    expect(find.text('Logs in as Grace M'), findsOneWidget);

    await t.tap(find.text('Inactive').first);
    await _settle(t);
    expect(find.text('Grace Mbuyi'), findsNothing);
    expect(find.text('Paul Kasongo'), findsOneWidget);
  });

  testWidgets('phone editor stays open on a blank name, then saves', (t) async {
    _phone(t);
    await pumpApp(t, const SalesExecutiveMasterScreen(), session: testSession());
    await _settle(t);
    await t.tap(find.byKey(const Key('new_executive')));
    await _settle(t);

    await t.enterText(find.byKey(const Key('executive_code')), 'E03');
    await t.tap(find.byKey(const Key('executive_save')));
    await _settle(t);
    expect(find.text('Enter the full name.'), findsOneWidget);
    expect(find.byKey(const Key('executive_code')), findsOneWidget); // still open, code kept
    expect(writes('POST'), isEmpty);

    await t.enterText(find.byKey(const Key('executive_name')), 'Joel Ilunga');
    await t.tap(find.byKey(const Key('executive_save')));
    await _settle(t);
    final post = writes('POST').single.data as Map<String, dynamic>;
    expect(post['employee_code'], 'E03');
    expect(post['full_name'], 'Joel Ilunga');
    expect(post['linked_user_id'], isNull);
  });

  testWidgets('phone edit can deactivate an executive whose linked user is inactive', (t) async {
    _phone(t);
    await pumpApp(t, const SalesExecutiveMasterScreen(), session: testSession());
    await _settle(t);
    await t.tap(find.text('Grace Mbuyi'));
    await _settle(t);
    expect(find.text('Grace M (inactive)'), findsOneWidget);

    await t.tap(find.byKey(const Key('executive_active')));
    await _settle(t);
    await t.tap(find.byKey(const Key('executive_save')));
    await _settle(t);
    final patch = writes('PATCH').single;
    expect(patch.queryParameters['id'], 'eq.ex-1');
    expect((patch.data as Map<String, dynamic>)['is_active'], false);
    expect((patch.data as Map<String, dynamic>)['linked_user_id'], 'usr-gone');
  });

  testWidgets('desktop edit dialog opens for an executive whose linked user is inactive', (t) async {
    await pumpApp(t, const SalesExecutiveMasterScreen(), session: testSession());
    await _settle(t);
    await t.tap(find.text('Grace Mbuyi'));
    await _settle(t);
    expect(t.takeException(), isNull);
    expect(find.text('Edit Sales Executive'), findsOneWidget);
    expect(find.text('Grace M (inactive)'), findsOneWidget);
  });
}
