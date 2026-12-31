import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sakal/core/models/menu_models.dart';
import 'package:sakal/core/providers/master_cache_providers.dart';
import 'package:sakal/core/providers/session_provider.dart';
import 'package:sakal/core/router/route_names.dart';
import 'package:sakal/core/sync/sync_engine.dart';
import 'package:sakal/features/inventory/domain/repositories/stock_count_repository.dart';
import 'package:sakal/features/inventory/presentation/providers/stock_count_providers.dart';
import 'package:sakal/features/inventory/presentation/screens/stock_count_entry_screen.dart';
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
    when(() =>
        repo.getLocations(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'))).thenAnswer((_) async => [
          {'id': 'loc-001', 'location_name': 'Main Warehouse'},
        ]);
    when(() => repo.getUsers(
        clientId: any(named: 'clientId'),
        companyId: any(named: 'companyId'))).thenAnswer((_) async => []);
    when(() =>
        repo.getEligibleProducts(
            clientId: any(named: 'clientId'),
            companyId: any(named: 'companyId'),
            categoryId: any(named: 'categoryId'),
            nature: any(named: 'nature'))).thenAnswer((_) async => [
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

  List<Override> overrides({bool submit = false}) => [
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
                              'add_allowed': true,
                              'edit_allowed': true,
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
    await t.scrollUntilVisible(f, 200,
        scrollable: find.byType(Scrollable).first);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  Future<void> start(WidgetTester t,
      {bool barcode = false, bool submit = false}) async {
    await pumpApp(t, const StockCountEntryScreen(),
        overrides: overrides(submit: submit),
        session: testSession().copyWith(enableBarcode: barcode));
    await t.pumpAndSettle();
    expect(find.text('Main Warehouse'), findsOneWidget);
    expect(find.text('All categories'), findsOneWidget);
    await t.tap(find.byKey(const Key('start_count')));
    await t.pumpAndSettle();
  }

  for (final (kind, id) in [('serial', 'p-phone'), ('batch', 'p-rice')]) {
    testWidgets(
        'removing a new blank $kind keeps an untouched product uncounted',
        (t) async {
      _phone(t, const Size(390, 844));
      await start(t);
      // Ignore the initial automatic save.
      clearInteractions(repo);
      await tapVisible(t, find.byKey(ValueKey('count_add_${kind}_$id')));
      final remove = find.byTooltip('Remove $kind');
      await t.ensureVisible(remove);
      await t.pumpAndSettle();
      expect(remove.hitTestable(), findsOneWidget);
      await t.tap(remove);
      await t.pumpAndSettle();
      expect(remove, findsNothing);
      await t.tap(find.byKey(const Key('save_count')));
      await t.pumpAndSettle();
      final row = savedLines().firstWhere((l) => l['product_id'] == id);
      expect(row['is_counted'], isFalse,
          reason: 'The operator never selected None found');
      expect(row['counted_base_qty'], isNull);
    });
  }
}
