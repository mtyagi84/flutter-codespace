import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakal/core/network/dio_client.dart';

const _secureStorage = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

/// Answers DioClient.instance requests in tests. [reply] returns the JSON
/// body for a request (null = empty list), or throws a [DioException] to
/// simulate a failure.
class FakeDio implements HttpClientAdapter {
  FakeDio(this.reply);
  Object? Function(RequestOptions o) reply;
  final requests = <RequestOptions>[];

  List<RequestOptions> calls(String method, String path) =>
      requests.where((r) => r.method == method && r.path == path).toList();

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? body, Future<void>? cancel) async {
    requests.add(o);
    final data = reply(o);
    return ResponseBody.fromString(jsonEncode(data ?? []), 200, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }

  @override
  void close({bool force = false}) {}
}

/// Installs a [FakeDio] for the current test and restores the real adapter
/// afterwards.
FakeDio installFakeDio(Object? Function(RequestOptions o) reply) {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_secureStorage, (call) async => call.method == 'readAll' ? <String, String>{} : null);
  final original = DioClient.instance.httpClientAdapter;
  final fake = FakeDio(reply);
  DioClient.instance.httpClientAdapter = fake;
  DioClient.instance.options
    ..connectTimeout = null
    ..receiveTimeout = null
    ..sendTimeout = null;
  addTearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_secureStorage, null);
    DioClient.instance.httpClientAdapter = original;
  });
  return fake;
}

/// A server-side failure with a PostgREST-style body.
DioException serverError(RequestOptions o, String message, {int status = 400}) => DioException(
    requestOptions: o,
    response: Response(requestOptions: o, statusCode: status, data: {'message': message}),
    type: DioExceptionType.badResponse);

Future<void> settle(WidgetTester t, {int times = 12}) async {
  for (var i = 0; i < times; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

void phoneView(WidgetTester t, {Size size = const Size(390, 844), double text = 1}) {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  t.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
}

Future<void> tapOn(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await settle(t, times: 2);
  await t.tap(f);
  await settle(t);
}
