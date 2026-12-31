import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sakal/core/models/menu_models.dart';
import 'package:sakal/core/providers/master_cache_providers.dart';
import 'package:sakal/core/providers/session_provider.dart';
import 'package:sakal/core/router/route_names.dart';
import 'package:sakal/core/sync/sync_engine.dart';
import 'package:sakal/core/utils/product_lookup.dart';
import 'package:sakal/features/inventory/data/models/opening_stock_model.dart';
import 'package:sakal/features/inventory/domain/repositories/opening_stock_repository.dart';
import 'package:sakal/features/inventory/presentation/providers/opening_stock_providers.dart';
import 'package:sakal/features/inventory/presentation/screens/opening_stock_entry_screen.dart';
import 'package:sakal/features/inventory/presentation/screens/opening_stock_list_screen.dart';

import '../../test_helpers/pump_app.dart';

class _MockRepo extends Mock implements OpeningStockRepository {}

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
    registerFallbackValue(<String>{});
  });

  setUp(() {
    repo = _MockRepo();
    when(() => repo.getLocations(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId')))
        .thenAnswer((_) async => [
              {'id': 'loc-001', 'location_name': 'Main Warehouse'},
            ]);
    when(() => repo.getUsers(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'))).thenAnswer((_) async => []);
    when(() => repo.getAllProducts(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'))).thenAnswer((_) async => []);
    when(() => repo.getStockAndCostByProduct(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            locationId: any(named: 'locationId'),
            productIds: any(named: 'productIds')))
        .thenAnswer((_) async => {
              'p-old': {'product_id': 'p-old', 'current_stock': 3, 'cost_price': 2},
            });
    when(() => repo.getProductsForPicker(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            search: any(named: 'search'),
            lookup: any(named: 'lookup')))
        .thenAnswer((call) async {
      final q = (call.namedArguments[#search] as String? ?? '').toLowerCase();
      return [
        {
          'id': 'p-sugar',
          'product_code': 'SG',
          'product_name': 'Sugar',
          'base_uom_id': 'pc',
          'tracking_type': 'NONE',
          'uom': {'description': 'Piece'},
        },
        {
          'id': 'p-phone',
          'product_code': 'PH',
          'product_name': 'Phone',
          'base_uom_id': 'pc',
          'tracking_type': 'SERIAL',
          'uom': {'description': 'Unit'},
        },
        {
          'id': 'p-old',
          'product_code': 'OL',
          'product_name': 'Oil',
          'base_uom_id': 'pc',
          'tracking_type': 'NONE',
          'uom': {'description': 'Litre'},
        },
      ].where((p) => (p['product_name'] as String).toLowerCase().contains(q)).toList();
    });
    when(() => repo.save(
        header: any(named: 'header'),
        lines: any(named: 'lines'),
        userId: any(named: 'userId'))).thenAnswer((_) async => 'OPST-010');
    when(() => repo.cacheOpeningStockLocally(
        effectiveOpeningNo: any(named: 'effectiveOpeningNo'),
        header: any(named: 'header'),
        lines: any(named: 'lines'))).thenAnswer((_) async {});
  });

  List<Override> overrides({bool approve = false}) => [
        accessibleLocationsProvider.overrideWith((ref) async => [
              {'id': 'loc-001', 'location_name': 'Main Warehouse'},
            ]),
        financialYearsProvider.overrideWith((ref) async => []),
        openingStockRepositoryProvider.overrideWithValue(repo),
        syncEngineProvider.overrideWithValue(SyncEngine(null)),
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
                              'feature_code': 'IN-OPN',
                              'feature_name': 'Opening Stock',
                              'screen_name': RouteNames.openingStock,
                              'add_allowed': true,
                              'edit_allowed': true,
                              'approve_allowed': true,
                            }),
                          ]),
                    ]),
              ]),
      ];

  Future<void> pick(WidgetTester t, String name) async {
    await t.scrollUntilVisible(find.text('Find or add product'), -200,
        scrollable: find.byType(Scrollable).first);
    await t.tap(find.text('Find or add product'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('mobile_product_search')), name);
    await t.pump(const Duration(milliseconds: 350));
    await t.pumpAndSettle();
    await t.tap(find.text(name).last);
    await t.pumpAndSettle();
  }

  testWidgets('phone adds lines with cost, totals the value and saves',
      (t) async {
    _phone(t, const Size(320, 640));
    await pumpApp(t, const OpeningStockEntryScreen(),
        overrides: overrides(), session: testSession());
    await t.pumpAndSettle();
    expect(find.text('Main Warehouse'), findsOneWidget);

    await pick(t, 'Sugar');
    await t.enterText(find.byKey(const ValueKey('opening_pack_p-sugar_0')), '10');
    await t.enterText(find.byKey(const ValueKey('opening_cost_p-sugar_0')), '2.5');
    await t.pumpAndSettle();
    await pick(t, 'Phone');
    await t.scrollUntilVisible(find.byKey(const ValueKey('opening_serial_p-phone_1')), 200,
        scrollable: find.byType(Scrollable).first);
    await t.enterText(find.byKey(const ValueKey('opening_serial_p-phone_1')), 'IMEI-1');
    await t.enterText(find.byKey(const ValueKey('opening_pack_p-phone_1')), '1');
    await t.enterText(find.byKey(const ValueKey('opening_cost_p-phone_1')), '100');
    await t.pumpAndSettle();

    await t.scrollUntilVisible(find.byKey(const Key('opening_total')), -200,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('125.00'), findsOneWidget);

    await t.tap(find.byKey(const Key('save_opening')));
    await t.pumpAndSettle();
    final lines = verify(() => repo.save(
        header: any(named: 'header'),
        lines: captureAny(named: 'lines'),
        userId: any(named: 'userId'))).captured.single as List<Map<String, dynamic>>;
    expect(lines, hasLength(2));
    expect(lines.first['base_qty'], 10.0);
    expect(lines.first['unit_cost'], 2.5);
    expect(lines.last['serial_no'], 'IMEI-1');
  });

  testWidgets('phone blocks the same serial number on two lines', (t) async {
    _phone(t);
    await pumpApp(t, const OpeningStockEntryScreen(),
        overrides: overrides(), session: testSession());
    await t.pumpAndSettle();
    for (var i = 0; i < 2; i++) {
      await pick(t, 'Phone');
      final serial = find.byKey(ValueKey('opening_serial_p-phone_$i'));
      await t.scrollUntilVisible(serial, 200,
          scrollable: find.byType(Scrollable).first);
      await t.enterText(serial, 'IMEI-1');
      await t.enterText(find.byKey(ValueKey('opening_pack_p-phone_$i')), '1');
      await t.enterText(find.byKey(ValueKey('opening_cost_p-phone_$i')), '100');
      await t.pumpAndSettle();
    }
    await t.tap(find.byKey(const Key('save_opening')));
    await t.pumpAndSettle();
    expect(find.text('Check opening stock'), findsOneWidget);
    expect(find.text('Serial number IMEI-1 of "[PH] Phone" is entered twice.'),
        findsOneWidget);
    verifyNever(() => repo.save(
        header: any(named: 'header'),
        lines: any(named: 'lines'),
        userId: any(named: 'userId')));
  });

  testWidgets(
      'phone warns when a product already has stock and asks before a second line',
      (t) async {
    _phone(t);
    await pumpApp(t, const OpeningStockEntryScreen(),
        overrides: overrides(), session: testSession());
    await t.pumpAndSettle();
    await pick(t, 'Oil');
    expect(find.text('Already has stock or cost here, so approval will be refused.'),
        findsOneWidget);

    await pick(t, 'Oil');
    expect(find.text('Already on the list'), findsOneWidget);
    await t.tap(find.text('Edit the existing line'));
    await t.pumpAndSettle();
    expect(find.text('Lines · 1'), findsOneWidget);
  });

  testWidgets(
      'phone approval confirms the saved entry and blocks unsaved edits',
      (t) async {
    _phone(t, const Size(320, 640));
    when(() => repo.getHeader(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            openingNo: any(named: 'openingNo'),
            openingDate: any(named: 'openingDate')))
        .thenAnswer((_) async => {
              'opening_no': 'OPST-001',
              'opening_date': '2026-07-01',
              'status': 'DRAFT',
              'location_id': 'loc-001',
              'post_gl': false,
              'remarks': '',
            });
    when(() => repo.getLines(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            openingNo: any(named: 'openingNo'),
            openingDate: any(named: 'openingDate')))
        .thenAnswer((_) async => [
              {
                'product_id': 'p-sugar',
                'product': {
                  'product_code': 'SG',
                  'product_name': 'Sugar',
                  'tracking_type': 'NONE'
                },
                'uom_id': 'pc',
                'uom': {'description': 'Piece'},
                'uom_conversion_factor': 1,
                'pack_qty': 4,
                'loose_qty': 0,
                'unit_cost': 3,
                'remarks': '',
              },
            ]);
    await pumpApp(
        t,
        const OpeningStockEntryScreen(
            editOpeningNo: 'OPST-001', editOpeningDate: '2026-07-01'),
        overrides: overrides(approve: true),
        session: testSession());
    await t.pumpAndSettle();
    expect(find.text('[SG] Sugar'), findsOneWidget);

    await t.tap(find.byKey(const Key('approve_opening')));
    await t.pumpAndSettle();
    expect(find.text('Approve opening stock'), findsWidgets);
    expect(find.textContaining('posts no accounting entry'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();

    await t.enterText(find.byKey(const ValueKey('opening_pack_p-sugar_0')), '5');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('approve_opening')));
    await t.pumpAndSettle();
    expect(find.text('Save your changes before approving this opening stock.'),
        findsOneWidget);
    verifyNever(() => repo.approve(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        openingNo: any(named: 'openingNo'),
        openingDate: any(named: 'openingDate'),
        approvedBy: any(named: 'approvedBy')));
  });

  testWidgets('phone list shows opening stock cards', (t) async {
    _phone(t);
    when(() => repo.listOpeningStocks(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            status: any(named: 'status')))
        .thenAnswer((_) async => [
              OpeningStockHeader.fromJson({
                'opening_no': 'OPST-001',
                'opening_date': '2026-07-01',
                'location_id': 'loc-001',
                'status': 'DRAFT',
                'location': {'location_name': 'Main Warehouse'},
              }),
            ]);
    await pumpApp(t, const OpeningStockListScreen(),
        overrides: overrides(), session: testSession());
    await t.pumpAndSettle();
    expect(find.text('OPST-001'), findsOneWidget);
    expect(find.text('Main Warehouse'), findsOneWidget);
    expect(find.text('1 entry loaded'), findsOneWidget);
    await t.enterText(find.byKey(const Key('opening_search')), 'zzz');
    await t.pumpAndSettle();
    expect(find.text('No matching entries'), findsOneWidget);
  });

  // Review 2026-12-31, finding 05.
  testWidgets('with part numbers but no barcodes there is no camera button',
      (t) async {
    _phone(t);
    await pumpApp(t, const OpeningStockEntryScreen(),
        overrides: overrides(),
        session: testSession().copyWith(enablePartNumber: true));
    await t.pumpAndSettle();
    expect(find.text('Find or add product'), findsOneWidget);
    expect(find.byTooltip('Scan barcode'), findsNothing);
  });
}
