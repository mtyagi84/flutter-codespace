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
import 'package:sakal/features/inventory/data/models/stock_adjustment_model.dart';
import 'package:sakal/features/inventory/domain/repositories/stock_adjustment_repository.dart';
import 'package:sakal/features/inventory/presentation/providers/stock_adjustment_providers.dart';
import 'package:sakal/features/inventory/presentation/screens/stock_adjustment_entry_screen.dart';
import 'package:sakal/features/inventory/presentation/screens/stock_adjustment_list_screen.dart';

import '../../test_helpers/pump_app.dart';

class _MockRepo extends Mock implements StockAdjustmentRepository {}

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
            ]);
    when(() => repo.getReasons(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId')))
        .thenAnswer((_) async => [
              {'id': 'reason-001', 'description': 'Damaged'},
              {'id': 'reason-002', 'description': 'Found in count'},
            ]);
    when(() => repo.getUsersForAutocomplete(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'))).thenAnswer((_) async => []);
    when(() => repo.getCurrentStock(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        locationId: any(named: 'locationId'),
        productId: any(named: 'productId'))).thenAnswer((_) async => 5);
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
            'product_code': 'RC',
            'product_name': 'Rice',
            'base_uom_id': 'pc',
            'tracking_type': 'BATCH',
            'matched_barcode': '00012',
            'matched_uom_id': 'case',
            'matched_uom_label': 'Case',
            'matched_uom_conversion_factor': 6,
          }
        ];
      }
      return [
        {
          'id': 'prod-002',
          'product_code': 'SG',
          'product_name': 'Sugar',
          'base_uom_id': 'pc',
          'tracking_type': 'NONE',
          'uom': {'description': 'Piece'},
        }
      ];
    });
    when(() => repo.save(
        header: any(named: 'header'),
        lines: any(named: 'lines'),
        batches: any(named: 'batches'),
        serials: any(named: 'serials'),
        userId: any(named: 'userId'))).thenAnswer((_) async => 'ADJ-010');
    when(() => repo.cacheAdjustmentLocally(
        effectiveAdjustmentNo: any(named: 'effectiveAdjustmentNo'),
        header: any(named: 'header'),
        lines: any(named: 'lines'),
        batches: any(named: 'batches'),
        serials: any(named: 'serials'))).thenAnswer((_) async {});
  });

  List<Override> overrides({bool approve = false}) => [
        accessibleLocationsProvider.overrideWith((ref) async => [
              {'id': 'loc-001', 'location_name': 'Main Warehouse'},
            ]),
        stockAdjustmentRepositoryProvider.overrideWithValue(repo),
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
                              'feature_code': 'IN-ADJ',
                              'feature_name': 'Stock Adjustment',
                              'screen_name': RouteNames.stockAdjustments,
                              'add_allowed': true,
                              'edit_allowed': true,
                              'approve_allowed': true,
                            }),
                          ]),
                    ]),
              ]),
      ];

  Future<void> chooseReason(WidgetTester t, String reason) async {
    await t.tap(find.byKey(const Key('adjustment_reason')));
    await t.pumpAndSettle();
    await t.tap(find.text(reason).last);
    await t.pumpAndSettle();
  }

  Future<void> scanRice(WidgetTester t) async {
    await t.tap(find.text('Find or add product'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('mobile_product_search')), '00012');
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.pumpAndSettle();
  }

  testWidgets(
      'phone increase adds a new batch of the scanned pack and saves it',
      (t) async {
    _phone(t, const Size(320, 640));
    await pumpApp(t, const StockAdjustmentEntryScreen(),
        overrides: overrides(),
        session: testSession().copyWith(enableBarcode: true));
    await t.pumpAndSettle();
    expect(find.text('Main Warehouse'), findsOneWidget);
    await chooseReason(t, 'Found in count');

    await scanRice(t);
    expect(find.text('Case · 6 base units · 00012'), findsOneWidget);
    await t.enterText(
        find.byKey(const ValueKey('adjustment_pack_prod-001')), '2');
    await t.pumpAndSettle();
    expect(find.text('In stock · 5 → 17 base units'), findsOneWidget);
    expect(find.text('New batches'), findsOneWidget);

    await t.enterText(
        find.byKey(const ValueKey('adjustment_batch_no_prod-001_0')), 'B9');
    await t.enterText(
        find.byKey(const ValueKey('adjustment_batch_pack_prod-001_0')), '2');
    await t.pumpAndSettle();
    expect(find.text('12 of 12'), findsOneWidget);

    await t.tap(find.byKey(const Key('save_adjustment')));
    await t.pumpAndSettle();
    final captured = verify(() => repo.save(
        header: captureAny(named: 'header'),
        lines: captureAny(named: 'lines'),
        batches: captureAny(named: 'batches'),
        serials: any(named: 'serials'),
        userId: any(named: 'userId'))).captured;
    final header = captured[0] as Map<String, dynamic>;
    final line = (captured[1] as List<Map<String, dynamic>>).single;
    final batch = (captured[2] as List<Map<String, dynamic>>).single;
    expect(header['reason_id'], 'reason-002');
    expect(line['adjust_flag'], '+');
    expect(line['uom_id'], 'case');
    expect(line['base_qty'], 12.0);
    expect(line['barcode'], '00012');
    expect(batch['batch_no'], 'B9');
    expect(batch['base_qty'], 12.0);
  });

  testWidgets('phone blocks a new batch with no batch number', (t) async {
    _phone(t);
    await pumpApp(t, const StockAdjustmentEntryScreen(),
        overrides: overrides(),
        session: testSession().copyWith(enableBarcode: true));
    await t.pumpAndSettle();
    await chooseReason(t, 'Found in count');
    await scanRice(t);
    await t.enterText(
        find.byKey(const ValueKey('adjustment_pack_prod-001')), '1');
    await t.enterText(
        find.byKey(const ValueKey('adjustment_batch_pack_prod-001_0')), '1');
    await t.pumpAndSettle();
    expect(
        find.text(
            'Enter a batch number for every new batch of "[RC] Rice".'),
        findsOneWidget);

    await t.tap(find.byKey(const Key('save_adjustment')));
    await t.pumpAndSettle();
    expect(find.text('Check stock adjustment'), findsOneWidget);
    verifyNever(() => repo.save(
        header: any(named: 'header'),
        lines: any(named: 'lines'),
        batches: any(named: 'batches'),
        serials: any(named: 'serials'),
        userId: any(named: 'userId')));
  });

  testWidgets('phone decrease shows the stock going down and needs a reason',
      (t) async {
    _phone(t);
    await pumpApp(t, const StockAdjustmentEntryScreen(),
        overrides: overrides(), session: testSession());
    await t.pumpAndSettle();
    await t.tap(find.text('Find or add product'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('mobile_product_search')), 'Sugar');
    await t.pump(const Duration(milliseconds: 350));
    await t.pumpAndSettle();
    await t.tap(find.text('Sugar').last);
    await t.pumpAndSettle();

    await t.tap(find.byKey(const ValueKey('adjustment_down_prod-002')));
    await t.pumpAndSettle();
    await t.enterText(
        find.byKey(const ValueKey('adjustment_pack_prod-002')), '3');
    await t.pumpAndSettle();
    expect(find.text('In stock · 5 → 2 base units'), findsOneWidget);

    await t.tap(find.byKey(const Key('save_adjustment')));
    await t.pumpAndSettle();
    expect(find.text('Select a Reason.'), findsOneWidget);
    await t.tap(find.text('Close'));
    await t.pumpAndSettle();

    await chooseReason(t, 'Damaged');
    await t.tap(find.byKey(const Key('save_adjustment')));
    await t.pumpAndSettle();
    final line = (verify(() => repo.save(
            header: any(named: 'header'),
            lines: captureAny(named: 'lines'),
            batches: any(named: 'batches'),
            serials: any(named: 'serials'),
            userId: any(named: 'userId'))).captured.single
        as List<Map<String, dynamic>>)
        .single;
    expect(line['adjust_flag'], '-');
    expect(line['base_qty'], 3.0);
    expect(line['system_qty'], 5.0);
  });

  testWidgets(
      'phone approval confirms the saved adjustment and blocks unsaved edits',
      (t) async {
    _phone(t, const Size(320, 640));
    when(() => repo.getHeader(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            adjustmentNo: any(named: 'adjustmentNo'),
            adjustmentDate: any(named: 'adjustmentDate')))
        .thenAnswer((_) async => {
              'adjustment_no': 'ADJ-001',
              'adjustment_date': '2026-07-05',
              'status': 'DRAFT',
              'location_id': 'loc-001',
              'reason_id': 'reason-001',
              'remarks': '',
            });
    when(() => repo.getLines(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            adjustmentNo: any(named: 'adjustmentNo'),
            adjustmentDate: any(named: 'adjustmentDate')))
        .thenAnswer((_) async => [
              {
                'serial_no': 1,
                'product_id': 'prod-002',
                'product': {
                  'product_code': 'SG',
                  'product_name': 'Sugar',
                  'tracking_type': 'NONE'
                },
                'uom_id': 'pc',
                'uom': {'description': 'Piece'},
                'uom_conversion_factor': 1,
                'qty_pack': 3,
                'qty_loose': 0,
                'adjust_flag': '-',
                'system_qty': 5,
                'reason_id': '',
                'remarks': '',
              },
            ]);
    await pumpApp(
        t,
        const StockAdjustmentEntryScreen(
            editAdjustmentNo: 'ADJ-001', editAdjustmentDate: '2026-07-05'),
        overrides: overrides(approve: true),
        session: testSession());
    await t.pumpAndSettle();
    expect(find.text('[SG] Sugar'), findsOneWidget);
    expect(find.text('Same as adjustment'), findsOneWidget);

    await t.tap(find.byKey(const Key('approve_adjustment')));
    await t.pumpAndSettle();
    expect(find.text('Approve adjustment'), findsOneWidget);
    expect(find.text('1 decrease'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();

    await t.enterText(
        find.byKey(const ValueKey('adjustment_pack_prod-002')), '4');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('approve_adjustment')));
    await t.pumpAndSettle();
    expect(find.text('Save your changes before approving this adjustment.'),
        findsOneWidget);
    verifyNever(() => repo.approve(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        adjustmentNo: any(named: 'adjustmentNo'),
        adjustmentDate: any(named: 'adjustmentDate'),
        approvedBy: any(named: 'approvedBy')));
  });

  testWidgets('phone list shows adjustment cards with location and reason',
      (t) async {
    _phone(t);
    when(() => repo.listAdjustments(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            status: any(named: 'status')))
        .thenAnswer((_) async => [
              StockAdjustmentHeader.fromJson({
                'adjustment_no': 'ADJ-001',
                'adjustment_date': '2026-07-05',
                'location_id': 'loc-001',
                'reason_id': 'reason-001',
                'status': 'APPROVED',
                'location': {'location_name': 'Main Warehouse'},
                'reason': {'description': 'Damaged'},
              }),
            ]);
    await pumpApp(t, const StockAdjustmentListScreen(),
        overrides: overrides(), session: testSession());
    await t.pumpAndSettle();
    expect(find.text('ADJ-001'), findsOneWidget);
    expect(find.text('Main Warehouse'), findsOneWidget);
    expect(find.text('Damaged'), findsOneWidget);
    expect(find.text('1 adjustment loaded'), findsOneWidget);

    await t.enterText(find.byKey(const Key('adjustment_search')), 'damaged');
    await t.pumpAndSettle();
    expect(find.text('ADJ-001'), findsOneWidget);
    await t.enterText(find.byKey(const Key('adjustment_search')), 'zzz');
    await t.pumpAndSettle();
    expect(find.text('No matching adjustments'), findsOneWidget);
  });
}
