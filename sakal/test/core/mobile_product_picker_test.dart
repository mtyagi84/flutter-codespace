import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakal/core/utils/product_lookup.dart';
import 'package:sakal/core/network/product_lookup_remote.dart';
import 'package:sakal/core/widgets/mobile_product_picker.dart';
import 'package:sakal/core/widgets/mobile_product_scanner.dart';

const lookup = ProductLookup(barcodes: true, partNumbers: true);
const fixture = <String, dynamic>{
  'id': 'p',
  'product_code': 'WIRE-A',
  'product_name': 'Red cable',
  'barcode': '00123',
  'part_number': 'XX-900',
  'base_uom_id': 'piece',
  'uom': {'description': 'Piece'},
  'uoms': [
    {
      'barcode': '9900123',
      'uom_id': 'box',
      'conversion_factor': 12,
      'uom': {'description': 'Box'}
    },
  ],
};

void main() {
  for (final barcode in [false, true]) {
    for (final part in [false, true]) {
      final config = ProductLookup(barcodes: barcode, partNumbers: part);
      testWidgets('manual lookup when barcode=$barcode, part=$part', (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(320, 640);
        addTearDown(t.view.reset);
        await t.pumpWidget(MaterialApp(
            home: MobileProductPicker(
          lookup: config,
          load: (q, options) async => options.matches([fixture], q),
        )));
        await t.pumpAndSettle();
        expect(find.byTooltip('Scan barcode'), barcode ? findsOneWidget : findsNothing);
        expect(find.textContaining('XX-900'), part ? findsOneWidget : findsNothing);
        for (final text in ['WIRE', 'cable', 'xx-90', '9900123']) {
          await t.enterText(find.byKey(const Key('mobile_product_search')), text);
          await t.pump(const Duration(milliseconds: 300));
          await t.pumpAndSettle();
          final visible = text == 'xx-90'
              ? part
              : text == '9900123'
                  ? barcode
                  : true;
          expect(find.text('Red cable'), visible ? findsOneWidget : findsNothing);
        }
        expect(t.takeException(), isNull);
      });
    }
  }

  test('exact lookup preserves leading zeros, refuses parts, handles base and pack units', () {
    final scan = lookup.scan;
    expect(scan.matches([fixture], '123'), isEmpty);
    expect(scan.matches([fixture], 'XX-900'), isEmpty);
    expect(lookup.matches([fixture], 'XX-900').single['matched_barcode'], isNull);
    expect(scan.matches([fixture], '00123').single['matched_barcode'], '00123');
    final box = scan.matches([fixture], '9900123').single;
    expect(box['matched_uom_id'], 'box');
    expect(box['matched_uom_conversion_factor'], 12);
    expect(box['matched_uom_label'], 'Box');
    expect(
        scan.matches([
          fixture,
          {...fixture, 'id': 'other'}
        ], '00123'),
        hasLength(2));
  });

  test('remote search filters before limiting and restricts both queries to one company', () async {
    final dio = Dio();
    final requests = <Map<String, dynamic>>[];
    dio.interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      requests.add(request.queryParameters);
      handler.resolve(Response(requestOptions: request, data: [fixture]));
    }));
    final scope = <String, dynamic>{
      'company_id': 'eq.shop',
      'client_id': 'eq.tenant',
      'is_active': 'eq.true',
      'is_deleted': 'eq.false',
      'select': 'product_code,product_name,barcode',
      'limit': '500',
    };
    await lookupProducts(dio, scope, const ProductLookup(barcodes: false, partNumbers: true), 'A,B (12)');
    expect(requests.single['or'], contains('part_number.ilike."*A,B (12)*"'));
    expect(requests.single['or'], isNot(contains('barcode.ilike')));
    requests.clear();
    final rows = await lookupProducts(dio, scope, lookup.scan, '9900123');
    expect(rows.single['matched_uom_id'], 'box');
    expect(requests, hasLength(2));
    for (final query in requests) {
      expect(query['company_id'], 'eq.shop');
      expect(query['client_id'], 'eq.tenant');
      expect(query['is_deleted'], 'eq.false');
      expect(query['is_active'], 'eq.true');
    }
    expect(requests.last['uoms.barcode'], 'eq.9900123');
  });

  testWidgets('single defaults on, unknown and ambiguous codes never add, manual fallback available',
      (t) async {
    late ValueChanged<String> read;
    var manual = false;
    var choices = 0;
    await t.pumpWidget(MaterialApp(
        home: MobileProductScanner(
      resolve: (q) async => q == 'dup' ? [fixture, fixture] : [],
      choose: (_, rows) => choices = rows.length,
      manual: () => manual = true,
      preview: (capture) {
        read = capture;
        return const SizedBox();
      },
    )));
    expect(find.text('Continuous scanning'), findsNothing);
    read('123');
    await t.pumpAndSettle();
    expect(find.textContaining('No match'), findsOneWidget);
    read('dup');
    await t.pumpAndSettle();
    expect(choices, 2);
    await t.tap(find.text('Search manually'));
    expect(manual, true);
  });

  testWidgets('single scan returns the selected pack without a continuous addition', (t) async {
    late ValueChanged<String> read;
    ProductRow? result;
    await t.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => TextButton(
                onPressed: () async {
                  result = await Navigator.push<ProductRow>(
                      context,
                      MaterialPageRoute(
                        builder: (_) => MobileProductScanner(
                            resolve: (q) async => lookup.scan.matches([fixture], q),
                            add: (_) => throw StateError('single scan'),
                            manual: () {},
                            choose: (_, __) {},
                            preview: (capture) {
                              read = capture;
                              return const SizedBox();
                            }),
                      ));
                },
                child: const Text('Open')))));
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
    expect(t.widget<SwitchListTile>(find.byType(SwitchListTile)).value, isFalse);
    read('9900123');
    await t.pumpAndSettle();
    expect(result?['matched_uom_conversion_factor'], 12);
    expect(find.text('Open'), findsOneWidget);
  });

  testWidgets('continuous scanning ignores repeat frames and serializes invoice changes', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(640, 320);
    addTearDown(t.view.reset);
    late ValueChanged<String> read;
    final first = Completer<bool>();
    final added = <String>[];
    await t.pumpWidget(MaterialApp(
        home: MobileProductScanner(
      resolve: (q) async => lookup.scan.matches([fixture], q),
      manual: () {},
      choose: (_, __) {},
      add: (p) async {
        added.add(p['matched_barcode'] as String);
        if (added.length == 1) return first.future;
        return true;
      },
      preview: (capture) {
        read = capture;
        return const SizedBox();
      },
    )));
    await t.tap(find.text('Continuous scanning'));
    await t.pumpAndSettle();
    read('00123');
    read('00123');
    await t.pump();
    read('9900123');
    first.complete(true);
    await t.pumpAndSettle();
    read('00123');
    expect(added, ['00123']);
    await t.tap(find.text('Scan same code again'));
    await t.pumpAndSettle();
    read('00123');
    await t.pumpAndSettle();
    read('9900123');
    await t.pumpAndSettle();
    expect(added, ['00123', '00123', '9900123']);
    expect(find.text('Scanned · 3'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
