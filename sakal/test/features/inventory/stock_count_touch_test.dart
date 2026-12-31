import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sakal/core/models/menu_models.dart';
import 'package:sakal/core/providers/master_cache_providers.dart';
import 'package:sakal/core/providers/session_provider.dart';
import 'package:sakal/core/router/route_names.dart';
import 'package:sakal/core/sync/sync_engine.dart';
import 'package:sakal/features/inventory/data/models/stock_count_model.dart';
import 'package:sakal/features/inventory/domain/repositories/stock_count_repository.dart';
import 'package:sakal/features/inventory/presentation/providers/stock_count_providers.dart';
import 'package:sakal/features/inventory/presentation/screens/stock_count_entry_screen.dart';
import 'package:sakal/features/inventory/presentation/screens/stock_count_list_screen.dart';
import 'package:sakal/features/master/domain/repositories/item_categories_repository.dart';
import 'package:sakal/features/master/presentation/providers/item_categories_providers.dart';

import '../../test_helpers/pump_app.dart';

class _MockRepo extends Mock implements StockCountRepository {}

class _MockCategories extends Mock implements ItemCategoriesRepository {}

class _FakeMap extends Fake implements Map<String, dynamic> {}

class _FakeMapList extends Fake implements List<Map<String, dynamic>> {}

void _phone(WidgetTester t, [Size size = const Size(390, 844)]) {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
}

void main() {
  late _MockRepo repo;
  late _MockCategories categories;

  setUpAll(() {
    registerFallbackValue(_FakeMap());
    registerFallbackValue(_FakeMapList());
  });

  setUp(() {
    repo = _MockRepo();
    categories = _MockCategories();
    when(() => categories.getCategories(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'))).thenAnswer((_) async => []);
    when(() => repo.getLocations(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId')))
        .thenAnswer((_) async => [
              {'id': 'loc-001', 'location_name': 'Main Warehouse'},
            ]);
    when(() => repo.getUsers(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'))).thenAnswer((_) async => []);
    when(() => repo.getEligibleProducts(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            categoryId: any(named: 'categoryId'),
            nature: any(named: 'nature')))
        .thenAnswer((_) async => [
              {
                'product_id': 'p-sugar',
                'product_code': 'SG',
                'product_name': 'Sugar',
                'tracking_type': 'NONE',
                'base_uom_id': 'pc',
                'uom_label': 'Piece',
                'barcode': '111',
              },
              {
                'product_id': 'p-rice',
                'product_code': 'RC',
                'product_name': 'Rice',
                'tracking_type': 'BATCH',
                'base_uom_id': 'pc',
                'uom_label': 'Bag',
              },
              {
                'product_id': 'p-phone',
                'product_code': 'PH',
                'product_name': 'Phone',
                'tracking_type': 'SERIAL',
                'base_uom_id': 'pc',
                'uom_label': 'Unit',
                'barcode': '333',
              },
            ]);
    when(() => repo.save(
        header: any(named: 'header'),
        lines: any(named: 'lines'),
        batches: any(named: 'batches'),
        serials: any(named: 'serials'),
        userId: any(named: 'userId'))).thenAnswer((_) async => 'CNT-010');
    when(() => repo.cacheStockCountLocally(
        effectiveCountNo: any(named: 'effectiveCountNo'),
        header: any(named: 'header'),
        lines: any(named: 'lines'),
        batches: any(named: 'batches'),
        serials: any(named: 'serials'))).thenAnswer((_) async {});
    when(() => repo.submit(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        countNo: any(named: 'countNo'),
        countDate: any(named: 'countDate'),
        userId: any(named: 'userId'))).thenAnswer((_) async {});
  });

  List<Override> overrides({bool submit = false, bool edit = true}) => [
        accessibleLocationsProvider.overrideWith((ref) async => [
              {'id': 'loc-001', 'location_name': 'Main Warehouse'},
            ]),
        stockCountRepositoryProvider.overrideWithValue(repo),
        itemCategoriesRepositoryProvider.overrideWithValue(categories),
        syncEngineProvider.overrideWithValue(SyncEngine(null)),
        if (submit)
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
                              'feature_code': 'IN-CNT',
                              'feature_name': 'Stock Count',
                              'screen_name': RouteNames.stockCount,
                              'add_allowed': edit,
                              'edit_allowed': edit,
                              'approve_allowed': true,
                            }),
                          ]),
                    ]),
              ]),
      ];

  List<Map<String, dynamic>> savedLines() => verify(() => repo.save(
          header: any(named: 'header'),
          lines: captureAny(named: 'lines'),
          batches: any(named: 'batches'),
          serials: any(named: 'serials'),
          userId: any(named: 'userId'))).captured.last
      as List<Map<String, dynamic>>;

  Future<void> tapVisible(WidgetTester t, Finder f) async {
    await t.scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).first);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  Future<void> start(WidgetTester t, {bool barcode = false, bool submit = false}) async {
    await pumpApp(t, const StockCountEntryScreen(),
        overrides: overrides(submit: submit),
        session: testSession().copyWith(enableBarcode: barcode));
    await t.pumpAndSettle();
    expect(find.text('Main Warehouse'), findsOneWidget);
    expect(find.text('All categories'), findsOneWidget);
    await t.tap(find.byKey(const Key('start_count')));
    await t.pumpAndSettle();
  }

  testWidgets(
      'phone starts a blind worksheet, counts, finds by scan and saves',
      (t) async {
    _phone(t, const Size(320, 640));
    await start(t, barcode: true);

    // Starting saves the worksheet straight away.
    verify(() => repo.save(
        header: any(named: 'header'),
        lines: any(named: 'lines'),
        batches: any(named: 'batches'),
        serials: any(named: 'serials'),
        userId: any(named: 'userId'))).called(1);
    expect(find.byKey(const Key('count_progress')), findsOneWidget);
    expect(find.text('0 of 3'), findsOneWidget);
    // The unit comes from the server's uom_label; it used to show "—".
    expect(find.text('Piece'), findsOneWidget);

    await t.enterText(find.byKey(const ValueKey('count_pack_p-sugar')), '7');
    await t.pumpAndSettle();
    expect(find.text('1 of 3'), findsOneWidget);
    expect(find.text('Not saved'), findsOneWidget);

    await tapVisible(t, find.byKey(const ValueKey('count_none_p-rice')));
    await t.scrollUntilVisible(find.byKey(const Key('count_progress')), -200,
        scrollable: find.byType(Scrollable).first);
    await t.pumpAndSettle();
    expect(find.text('2 of 3'), findsOneWidget);

    await t.scrollUntilVisible(find.byKey(const ValueKey('count_filter_TODO')), -200,
        scrollable: find.byType(Scrollable).first);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('count_filter_TODO')));
    await t.pumpAndSettle();
    expect(find.text('[PH] Phone'), findsOneWidget);
    expect(find.text('[SG] Sugar'), findsNothing);

    // Scanning finds the product inside this count only.
    await t.scrollUntilVisible(find.text('Find a product in this count'), -200,
        scrollable: find.byType(Scrollable).first);
    await t.pumpAndSettle();
    await t.tap(find.text('Find a product in this count'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const Key('mobile_product_search')), '333');
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.pumpAndSettle();
    expect(find.text('Showing one product'), findsOneWidget);
    expect(find.text('Unit · 333'), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('count_add_serial_p-phone')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('count_serial_p-phone_0')), 'S1');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('count_show_all')));
    await t.pumpAndSettle();
    expect(find.text('3 of 3'), findsOneWidget);

    await t.tap(find.byKey(const Key('save_count')));
    await t.pumpAndSettle();
    final lines = savedLines();
    final sugar = lines.firstWhere((l) => l['product_id'] == 'p-sugar');
    final rice = lines.firstWhere((l) => l['product_id'] == 'p-rice');
    final phone = lines.firstWhere((l) => l['product_id'] == 'p-phone');
    expect(sugar['is_counted'], true);
    expect(sugar['counted_base_qty'], 7.0);
    expect(rice['is_counted'], true);
    expect(rice['counted_base_qty'], 0.0);
    expect(phone['counted_base_qty'], 1.0);
    expect(phone['barcode'], '333');
    expect(find.text('Not saved'), findsNothing);
  });

  testWidgets('phone blocks a found batch with no batch number', (t) async {
    _phone(t);
    await start(t);
    await tapVisible(t, find.byKey(const ValueKey('count_add_batch_p-rice')));
    await t.scrollUntilVisible(find.byKey(const ValueKey('count_batch_pack_p-rice_0')), 200,
        scrollable: find.byType(Scrollable).first);
    await t.enterText(
        find.byKey(const ValueKey('count_batch_pack_p-rice_0')), '4');
    await t.pumpAndSettle();

    await t.tap(find.byKey(const Key('save_count')));
    await t.pumpAndSettle();
    expect(find.text('Check stock count'), findsOneWidget);
    expect(find.text('Enter a batch number for every batch of "[RC] Rice".'),
        findsOneWidget);
    // Only the save made by Start count happened.
    verify(() => repo.save(
        header: any(named: 'header'),
        lines: any(named: 'lines'),
        batches: any(named: 'batches'),
        serials: any(named: 'serials'),
        userId: any(named: 'userId'))).called(1);
  });

  testWidgets(
      'phone submit confirms first and says uncounted items are not zero',
      (t) async {
    _phone(t, const Size(320, 640));
    when(() => repo.getHeader(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            countNo: any(named: 'countNo'),
            countDate: any(named: 'countDate')))
        .thenAnswer((_) async => null);
    await start(t, submit: true);
    await t.enterText(find.byKey(const ValueKey('count_pack_p-sugar')), '2');
    await t.pumpAndSettle();

    await t.tap(find.byKey(const Key('submit_count')));
    await t.pumpAndSettle();
    expect(find.text('Submit stock count'), findsOneWidget);
    expect(find.textContaining('2 products are not counted'), findsOneWidget);
    expect(find.textContaining('never treated as zero'), findsOneWidget);
    await t.tap(find.text('Submit count'));
    await t.pumpAndSettle();
    verify(() => repo.submit(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        countNo: 'CNT-010',
        countDate: any(named: 'countDate'),
        userId: any(named: 'userId'))).called(1);
    expect(savedLines().firstWhere((l) => l['product_id'] == 'p-sugar')
        ['counted_base_qty'], 2.0);
  });

  testWidgets('phone hides Submit while offline', (t) async {
    _phone(t);
    await pumpApp(t, const StockCountEntryScreen(),
        overrides: overrides(submit: true),
        session: testSession(offlineMode: true));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('start_count')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('save_count')), findsOneWidget);
    expect(find.byKey(const Key('submit_count')), findsNothing);
  });

  testWidgets('phone list shows count cards with location and status',
      (t) async {
    _phone(t);
    when(() => repo.listStockCounts(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            status: any(named: 'status')))
        .thenAnswer((_) async => [
              StockCountHeader.fromJson({
                'count_no': 'CNT-001',
                'count_date': '2026-07-05',
                'location_id': 'loc-001',
                'status': 'SUBMITTED',
                'location': {'location_name': 'Main Warehouse'},
              }),
            ]);
    await pumpApp(t, const StockCountListScreen(),
        overrides: overrides(), session: testSession());
    await t.pumpAndSettle();
    expect(find.text('CNT-001'), findsOneWidget);
    expect(find.text('Main Warehouse'), findsOneWidget);
    expect(find.text('Submitted'), findsWidgets);
    expect(find.text('1 count loaded'), findsOneWidget);

    await t.enterText(find.byKey(const Key('count_search')), 'zzz');
    await t.pumpAndSettle();
    expect(find.text('No matching counts'), findsOneWidget);
  });

  // Review 2026-12-31, finding 02.
  testWidgets('an empty serial row is refused instead of counting as one',
      (t) async {
    _phone(t);
    await start(t);
    await tapVisible(t, find.byKey(const ValueKey('count_add_serial_p-phone')));
    await t.tap(find.byKey(const Key('save_count')));
    await t.pumpAndSettle();
    expect(
        find.text(
            'Enter a serial number in every serial row of "[PH] Phone", or remove the empty row.'),
        findsOneWidget);
    // Only the save made by Start count happened.
    verify(() => repo.save(
        header: any(named: 'header'),
        lines: any(named: 'lines'),
        batches: any(named: 'batches'),
        serials: any(named: 'serials'),
        userId: any(named: 'userId'))).called(1);
  });

  // Review 2026-12-31, finding 03.
  testWidgets('a user who may submit but not edit submits the saved count',
      (t) async {
    _phone(t);
    when(() => repo.getHeader(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            countNo: any(named: 'countNo'),
            countDate: any(named: 'countDate')))
        .thenAnswer((_) async => {
              'count_no': 'CNT-001',
              'count_date': '2026-07-05',
              'status': 'DRAFT',
              'location_id': 'loc-001',
              'remarks': '',
            });
    when(() => repo.getLines(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            countNo: any(named: 'countNo'),
            countDate: any(named: 'countDate')))
        .thenAnswer((_) async => [
              {
                'serial_no': 1,
                'product_id': 'p-sugar',
                'product': {'product_code': 'SG', 'product_name': 'Sugar', 'tracking_type': 'NONE'},
                'uom_id': 'pc',
                'uom': {'description': 'Piece'},
                'uom_conversion_factor': 1,
                'is_counted': true,
                'counted_qty_pack': 7,
                'counted_qty_loose': 0,
              },
            ]);
    await pumpApp(
        t,
        const StockCountEntryScreen(
            editCountNo: 'CNT-001', editCountDate: '2026-07-05'),
        overrides: overrides(submit: true, edit: false),
        session: testSession());
    await t.pumpAndSettle();
    expect(find.byKey(const Key('save_count')), findsNothing);

    await t.tap(find.byKey(const Key('submit_count')));
    await t.pumpAndSettle();
    await t.tap(find.text('Submit count'));
    await t.pumpAndSettle();
    verify(() => repo.submit(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'),
        countNo: 'CNT-001',
        countDate: any(named: 'countDate'),
        userId: any(named: 'userId'))).called(1);
    verifyNever(() => repo.save(
        header: any(named: 'header'),
        lines: any(named: 'lines'),
        batches: any(named: 'batches'),
        serials: any(named: 'serials'),
        userId: any(named: 'userId')));
  });

  // Review 2026-12-31, finding 05.
  testWidgets('with part numbers but no barcodes there is no camera button',
      (t) async {
    _phone(t);
    await pumpApp(t, const StockCountEntryScreen(),
        overrides: overrides(),
        session: testSession().copyWith(enablePartNumber: true));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('start_count')));
    await t.pumpAndSettle();
    expect(find.text('Find a product in this count'), findsOneWidget);
    expect(find.byTooltip('Scan barcode'), findsNothing);
  });

  // Recheck 159ed77, finding A: an explicit "None found" stays counted.
  testWidgets('None found survives adding and removing a serial row',
      (t) async {
    _phone(t);
    await start(t);
    await tapVisible(t, find.byKey(const ValueKey('count_none_p-phone')));
    await tapVisible(t, find.byKey(const ValueKey('count_add_serial_p-phone')));
    await tapVisible(t, find.byTooltip('Remove serial'));
    await t.tap(find.byKey(const Key('save_count')));
    await t.pumpAndSettle();
    final phone = savedLines().firstWhere((l) => l['product_id'] == 'p-phone');
    expect(phone['is_counted'], isTrue);
    expect(phone['counted_base_qty'], 0.0);
  });
}
