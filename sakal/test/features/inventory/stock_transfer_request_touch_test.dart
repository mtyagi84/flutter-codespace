import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sakal/core/database/app_database.dart';
import 'package:sakal/core/models/menu_models.dart';
import 'package:sakal/core/providers/session_provider.dart';
import 'package:sakal/core/router/route_names.dart';
import 'package:sakal/core/sync/sync_engine.dart';
import 'package:sakal/core/utils/product_lookup.dart';
import 'package:sakal/features/inventory/data/datasources/stock_transfer_request_local_ds.dart';
import 'package:sakal/features/inventory/data/models/stock_transfer_request_model.dart';
import 'package:sakal/features/inventory/domain/repositories/stock_transfer_request_repository.dart';
import 'package:sakal/features/inventory/presentation/providers/stock_transfer_request_providers.dart';
import 'package:sakal/features/inventory/presentation/screens/stock_transfer_request_entry_screen.dart';
import 'package:sakal/features/inventory/presentation/screens/stock_transfer_request_list_screen.dart';

import '../../test_helpers/pump_app.dart';

class _MockRepo extends Mock implements StockTransferRequestRepository {}

class _FakeMap extends Fake implements Map<String, dynamic> {}

class _FakeMapList extends Fake implements List<Map<String, dynamic>> {}

void _phone(WidgetTester t, [Size size = const Size(390, 844)]) {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
}

void main() {
  late _MockRepo repo;

  setUpAll(() {
    registerFallbackValue(
        const ProductLookup(barcodes: false, partNumbers: false));
    registerFallbackValue(_FakeMap());
    registerFallbackValue(_FakeMapList());
  });

  setUp(() {
    repo = _MockRepo();
    when(() => repo.getLocations(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId')))
        .thenAnswer((_) async => [
              {'id': 'loc-001', 'location_name': 'Main Warehouse'},
              {'id': 'loc-002', 'location_name': 'Branch Store'},
            ]);
    when(() => repo.getUsersForAutocomplete(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'))).thenAnswer((_) async => []);
    when(() => repo.getProductsForPicker(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            search: any(named: 'search'),
            lookup: any(named: 'lookup')))
        .thenAnswer((call) async {
      final lookup = call.namedArguments[#lookup] as ProductLookup?;
      if (lookup?.exact == true) {
        if (call.namedArguments[#search] != '00012') return [];
        return [
          {
            'id': 'prod-001',
            'product_code': 'WA',
            'product_name': 'Widget A',
            'base_uom_id': 'pc',
            'matched_barcode': '00012',
            'matched_uom_id': 'case',
            'matched_uom_label': 'Case',
            'matched_uom_conversion_factor': 6,
          }
        ];
      }
      return [
        {
          'id': 'prod-001',
          'product_code': 'WA',
          'product_name': 'Widget A',
          'base_uom_id': 'pc',
          'uom': {'description': 'Piece'},
        }
      ];
    });
    when(() => repo.save(
        header: any(named: 'header'),
        lines: any(named: 'lines'),
        userId: any(named: 'userId'))).thenAnswer((_) async => 'STR-010');
    when(() => repo.cacheRequestLocally(
        effectiveRequestNo: any(named: 'effectiveRequestNo'),
        header: any(named: 'header'),
        lines: any(named: 'lines'))).thenAnswer((_) async {});
  });

  List<Override> overrides({bool approve = false, SyncEngine? engine}) => [
        stockTransferRequestRepositoryProvider.overrideWithValue(repo),
        syncEngineProvider.overrideWithValue(engine ?? SyncEngine(null)),
        if (approve)
          menuProvider.overrideWith((_) => [
                MenuModule(
                    moduleCode: 'IN',
                    moduleName: 'Inventory',
                    serialNo: 1,
                    groups: [
                      MenuGroup(
                          groupCode: 'T',
                          groupName: 'Transactions',
                          serialNo: 1,
                          features: [
                            MenuFeature.fromJson({
                              'feature_code': 'IN-STR',
                              'feature_name': 'Stock Transfer Request',
                              'screen_name': RouteNames.stockTransferRequests,
                              'add_allowed': true,
                              'edit_allowed': true,
                              'approve_allowed': true,
                            }),
                          ]),
                    ]),
              ]),
      ];

  Future<void> pickTo(WidgetTester t) async {
    await t.tap(find.byKey(const Key('request_to')));
    await t.pumpAndSettle();
    await t.tap(find.text('Branch Store').last);
    await t.pumpAndSettle();
  }

  testWidgets('phone scan adds the scanned pack unit and saves its barcode',
      (t) async {
    _phone(t, const Size(320, 640));
    await pumpApp(t, const StockTransferRequestEntryScreen(),
        overrides: overrides(),
        session: testSession().copyWith(enableBarcode: true));
    await t.pumpAndSettle();

    expect(find.text('Request date'), findsOneWidget);
    expect(find.text('Main Warehouse'), findsOneWidget);
    await pickTo(t);
    expect(find.text('Branch Store'), findsOneWidget);

    await t.tap(find.text('Find or add product'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('mobile_product_search')), '00012');
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.pumpAndSettle();

    expect(find.text('Items · 1'), findsOneWidget);
    expect(find.text('Case · 6 base units · 00012'), findsOneWidget);
    await t.enterText(
        find.byKey(const ValueKey('request_pack_prod-001')), '3');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('save_request')));
    await t.pumpAndSettle();

    final captured = verify(() => repo.save(
        header: captureAny(named: 'header'),
        lines: captureAny(named: 'lines'),
        userId: any(named: 'userId'))).captured;
    final header = captured[0] as Map<String, dynamic>;
    final line = (captured[1] as List<Map<String, dynamic>>).single;
    expect(header['from_location_id'], 'loc-001');
    expect(header['to_location_id'], 'loc-002');
    expect(line['uom_id'], 'case');
    expect(line['qty_pack'], 3.0);
    expect(line['base_qty'], 18.0);
    expect(line['barcode'], '00012');
  });

  testWidgets(
      'offline save keeps the product name, unit and scanned barcode in the local copy',
      (t) async {
    _phone(t, const Size(320, 640));
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final local = StockTransferRequestLocalDs(db);
    final engine = SyncEngine(db);
    when(() => repo.cacheRequestLocally(
            effectiveRequestNo: any(named: 'effectiveRequestNo'),
            header: any(named: 'header'),
            lines: any(named: 'lines')))
        .thenAnswer((call) => local.cacheFromMaps(
            call.namedArguments[#effectiveRequestNo] as String,
            call.namedArguments[#header] as Map<String, dynamic>,
            call.namedArguments[#lines] as List<Map<String, dynamic>>));
    when(() => repo.getHeader(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            requestNo: any(named: 'requestNo'),
            requestDate: any(named: 'requestDate')))
        .thenAnswer((call) => local.getHeader(
            clientId: 'client-001',
            companyId: 'company-001',
            requestNo: call.namedArguments[#requestNo] as String,
            requestDate: call.namedArguments[#requestDate] as String?));
    when(() => repo.getLines(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            requestNo: any(named: 'requestNo'),
            requestDate: any(named: 'requestDate')))
        .thenAnswer((call) => local.getLines(
            clientId: 'client-001',
            companyId: 'company-001',
            requestNo: call.namedArguments[#requestNo] as String,
            requestDate: call.namedArguments[#requestDate] as String));
    final session = testSession(offlineMode: true).copyWith(enableBarcode: true);

    await pumpApp(t, const StockTransferRequestEntryScreen(),
        overrides: overrides(engine: engine), session: session);
    await t.pumpAndSettle();
    await pickTo(t);
    await t.tap(find.text('Find or add product'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('mobile_product_search')), '00012');
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.pumpAndSettle();
    await t.enterText(
        find.byKey(const ValueKey('request_pack_prod-001')), '2');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('save_request')));
    await t.pumpAndSettle();

    expect(await db.select(db.pendingSyncQueue).get(), hasLength(1));
    final cached = await db.select(db.stockTransferRequestLinesCache).getSingle();
    expect(cached.productCode, 'WA');
    expect(cached.productName, 'Widget A');
    expect(cached.uomLabel, 'Case');
    expect(cached.barcode, '00012');
  });

  testWidgets('offline draft reopened offline keeps its barcode when saved again',
      (t) async {
    _phone(t, const Size(320, 640));
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final local = StockTransferRequestLocalDs(db);
    final engine = SyncEngine(db);
    const header = {
      'client_id': 'client-001',
      'company_id': 'company-001',
      'from_location_id': 'loc-001',
      'to_location_id': 'loc-002',
      'request_no': null,
      'request_date': '2026-07-05',
      'remarks': '',
    };
    const line = {
      'serial_no': 1,
      'product_id': 'prod-001',
      'uom_id': 'case',
      'uom_conversion_factor': 6,
      'qty_pack': 2,
      'qty_loose': 0,
      'base_qty': 12,
      'barcode': '00012',
      'remarks': '',
    };
    final localId = await engine.queueDraft(
      documentType: 'STOCK_TRANSFER_REQUEST',
      numberField: 'request_no',
      endpoint: '/rpc/fn_save_stock_transfer_request',
      payload: {'p_header': header, 'p_lines': [line], 'p_user_id': 'user-001'},
      cache: (id) => local.cacheFromMaps(id, header, [
        {...line, 'product_code': 'WA', 'product_name': 'Widget A', 'uom_label': 'Case'},
      ]),
    );
    when(() => repo.cacheRequestLocally(
            effectiveRequestNo: any(named: 'effectiveRequestNo'),
            header: any(named: 'header'),
            lines: any(named: 'lines')))
        .thenAnswer((call) => local.cacheFromMaps(
            call.namedArguments[#effectiveRequestNo] as String,
            call.namedArguments[#header] as Map<String, dynamic>,
            call.namedArguments[#lines] as List<Map<String, dynamic>>));
    when(() => repo.getHeader(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            requestNo: any(named: 'requestNo'),
            requestDate: any(named: 'requestDate')))
        .thenAnswer((call) => local.getHeader(
            clientId: 'client-001',
            companyId: 'company-001',
            requestNo: call.namedArguments[#requestNo] as String,
            requestDate: call.namedArguments[#requestDate] as String?));
    when(() => repo.getLines(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            requestNo: any(named: 'requestNo'),
            requestDate: any(named: 'requestDate')))
        .thenAnswer((call) => local.getLines(
            clientId: 'client-001',
            companyId: 'company-001',
            requestNo: call.namedArguments[#requestNo] as String,
            requestDate: call.namedArguments[#requestDate] as String));

    await pumpApp(
        t,
        StockTransferRequestEntryScreen(
            editRequestNo: localId, editRequestDate: '2026-07-05'),
        overrides: overrides(engine: engine),
        session: testSession(offlineMode: true).copyWith(enableBarcode: true));
    await t.pumpAndSettle();
    expect(find.text('[WA] Widget A'), findsOneWidget);
    expect(find.text('Case · 6 base units · 00012'), findsOneWidget);

    await t.enterText(
        find.byKey(const ValueKey('request_pack_prod-001')), '3');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('save_request')));
    await t.pumpAndSettle();
    final queued = await db.select(db.pendingSyncQueue).get();
    expect(queued, hasLength(1));
    final saved = (jsonDecode(queued.single.payload)['p_lines'] as List).single;
    expect(saved['barcode'], '00012');
    expect(saved['base_qty'], 18);
  });

  testWidgets('phone blocks saving an item with no quantity', (t) async {
    _phone(t);
    await pumpApp(t, const StockTransferRequestEntryScreen(),
        overrides: overrides(), session: testSession());
    await t.pumpAndSettle();
    await pickTo(t);
    await t.tap(find.text('Find or add product'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('mobile_product_search')), 'Widget');
    await t.pump(const Duration(milliseconds: 350));
    await t.pumpAndSettle();
    await t.tap(find.text('Widget A'));
    await t.pumpAndSettle();
    expect(find.text('Piece'), findsOneWidget);

    await t.tap(find.byKey(const Key('save_request')));
    await t.pumpAndSettle();
    expect(find.text('Check transfer request'), findsOneWidget);
    expect(find.text('Enter a quantity for [WA] Widget A.'), findsOneWidget);
    verifyNever(() => repo.save(
        header: any(named: 'header'),
        lines: any(named: 'lines'),
        userId: any(named: 'userId')));
  });

  testWidgets(
      'phone approval confirms the saved request and blocks unsaved edits',
      (t) async {
    _phone(t, const Size(320, 640));
    when(() => repo.getHeader(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            requestNo: any(named: 'requestNo'),
            requestDate: any(named: 'requestDate')))
        .thenAnswer((_) async => {
              'request_no': 'STR-001',
              'request_date': '2026-07-05',
              'status': 'DRAFT',
              'from_location_id': 'loc-001',
              'to_location_id': 'loc-002',
              'remarks': '',
            });
    when(() => repo.getLines(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            requestNo: any(named: 'requestNo'),
            requestDate: any(named: 'requestDate')))
        .thenAnswer((_) async => [
              {
                'serial_no': 1,
                'product_id': 'prod-001',
                'product': {'product_code': 'WA', 'product_name': 'Widget A'},
                'uom_id': 'pc',
                'uom': {'description': 'Piece'},
                'uom_conversion_factor': 1,
                'qty_pack': 4,
                'qty_loose': 0,
                'remarks': '',
              },
            ]);
    await pumpApp(
        t,
        const StockTransferRequestEntryScreen(
            editRequestNo: 'STR-001', editRequestDate: '2026-07-05'),
        overrides: overrides(approve: true),
        session: testSession());
    await t.pumpAndSettle();

    await t.tap(find.byKey(const Key('approve_request')));
    await t.pumpAndSettle();
    expect(find.text('Approve request'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();

    await t.enterText(
        find.byKey(const ValueKey('request_pack_prod-001')), '5');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('approve_request')));
    await t.pumpAndSettle();
    expect(find.text('Save your changes before approving this request.'),
        findsOneWidget);
    expect(find.text('Approve request'), findsNothing);
    verifyNever(() => repo.approve(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        requestNo: any(named: 'requestNo'),
        requestDate: any(named: 'requestDate'),
        approvedBy: any(named: 'approvedBy')));
  });

  testWidgets('phone list shows request cards with route and status',
      (t) async {
    _phone(t);
    when(() => repo.listRequests(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            status: any(named: 'status')))
        .thenAnswer((_) async => [
              StockTransferRequestHeader.fromJson({
                'request_no': 'STR-001',
                'request_date': '2026-07-05',
                'status': 'PARTIALLY_TRANSFERRED',
                'from_location_id': 'loc-001',
                'to_location_id': 'loc-002',
                'from_location': {'location_name': 'Main Warehouse'},
                'to_location': {'location_name': 'Branch Store'},
              }),
            ]);
    await pumpApp(t, const StockTransferRequestListScreen(),
        overrides: overrides(), session: testSession());
    await t.pumpAndSettle();
    expect(find.text('STR-001'), findsOneWidget);
    expect(find.text('Main Warehouse'), findsOneWidget);
    expect(find.text('Branch Store'), findsOneWidget);
    expect(find.text('Partially Transferred'), findsOneWidget);
    expect(find.text('1 request loaded'), findsOneWidget);

    await t.enterText(find.byKey(const Key('request_search')), 'branch');
    await t.pumpAndSettle();
    expect(find.text('STR-001'), findsOneWidget);
    await t.enterText(find.byKey(const Key('request_search')), 'zzz');
    await t.pumpAndSettle();
    expect(find.text('No matching requests'), findsOneWidget);
  });
}
