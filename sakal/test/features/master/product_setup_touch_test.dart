import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakal/core/router/route_names.dart';
import 'package:sakal/features/master/data/models/category_level_model.dart';
import 'package:sakal/features/master/data/models/item_category_model.dart';
import 'package:sakal/features/master/data/models/product_flag_type_model.dart';
import 'package:sakal/features/master/domain/repositories/item_categories_repository.dart';
import 'package:sakal/features/master/presentation/providers/item_categories_providers.dart';
import 'package:sakal/features/master/presentation/screens/item_categories_screen.dart';
import 'package:sakal/features/setup/presentation/screens/category_levels_screen.dart';
import 'package:sakal/features/setup/presentation/screens/product_flag_types_screen.dart';

import '../../test_helpers/pump_app.dart';
import '../finance/finance_touch_helpers.dart' show touchMenu;

class _Repo implements ItemCategoriesRepository {
  var levels = [
    const CategoryLevelModel(id: 'l1', clientId: 'c', companyId: 'co', levelNo: 1, levelLabel: 'Department', isMandatory: true, isActive: true),
    const CategoryLevelModel(id: 'l2', clientId: 'c', companyId: 'co', levelNo: 2, levelLabel: 'Category', isMandatory: false, isActive: true),
  ];
  var flags = [
    const ProductFlagTypeModel(id: 'f1', clientId: 'c', companyId: 'co', flagKey: 'is_saleable', flagLabel: 'Can be Sold', defaultValue: true, sortOrder: 1, isActive: true),
  ];
  var cats = [
    const ItemCategoryModel(id: 'd1', clientId: 'c', companyId: 'co', levelNo: 1, categoryName: 'Groceries', sortOrder: 1, isActive: true, isDeleted: false),
    const ItemCategoryModel(id: 'c1', clientId: 'c', companyId: 'co', parentId: 'd1', levelNo: 2, categoryName: 'Rice', sortOrder: 1, isActive: true, isDeleted: false),
  ];
  final savedLevels = <Map<String, dynamic>>[];
  final savedFlags = <Map<String, dynamic>>[];
  final savedCats = <Map<String, dynamic>>[];
  Object? failSave;
  var defaultsLoaded = 0;

  @override
  Future<List<CategoryLevelModel>> getLevels({required String clientId, required String companyId}) async => levels;
  @override
  Future<void> saveLevel(Map<String, dynamic> payload) async {
    if (failSave != null) throw failSave!;
    savedLevels.add(payload);
  }

  @override
  Future<void> deleteLevel(String id) async {}
  @override
  Future<List<ProductFlagTypeModel>> getFlagTypes({required String clientId, required String companyId}) async => flags;
  @override
  Future<void> saveFlagType(Map<String, dynamic> payload) async => savedFlags.add(payload);
  @override
  Future<void> deleteFlagType(String id) async {}
  @override
  Future<void> loadDefaultFlags({required String clientId, required String companyId}) async => defaultsLoaded++;
  @override
  Future<List<ItemCategoryModel>> getCategories({required String clientId, required String companyId}) async => cats;
  @override
  Future<void> saveCategory(Map<String, dynamic> payload) async {
    if (failSave != null) throw failSave!;
    savedCats.add(payload);
  }

  @override
  Future<void> softDeleteCategory({required String id, required String userId}) async {}
  @override
  Future<void> cascadeFlagsToChildren(
      {required List<String> childIds, required Map<String, dynamic> flags, required String userId}) async {}
  @override
  Future<bool> hasChildren(String categoryId) async => cats.any((c) => c.parentId == categoryId);
  @override
  Future<String?> canDeleteCategory({required String clientId, required String companyId, required String categoryId}) async =>
      null;
}

Future<void> _settle(WidgetTester t, {int times = 12}) async {
  for (var i = 0; i < times; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

Future<_Repo> _open(WidgetTester t, Widget screen, String route,
    {_Repo? repo, bool edit = true, Size size = const Size(390, 844), double text = 1}) async {
  final r = repo ?? _Repo();
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  t.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  await pumpApp(t, screen,
      overrides: [itemCategoriesRepositoryProvider.overrideWithValue(r), touchMenu(route, add: edit, edit: edit)],
      session: testSession());
  await _settle(t);
  return r;
}

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await _settle(t, times: 2);
  await t.tap(f);
  await _settle(t);
}

void main() {
  group('category levels', () {
    testWidgets('adds the next level from a sheet', (t) async {
      final repo = await _open(t, const CategoryLevelsScreen(), RouteNames.categoryLevels);
      expect(find.text('Department'), findsOneWidget);
      await _tap(t, find.text('Add level 3'));
      await t.enterText(find.byKey(const Key('level_label')), 'Sub-category');
      await _tap(t, find.byKey(const Key('master-save')));
      expect(repo.savedLevels.single['level_no'], 3);
      expect(repo.savedLevels.single['level_label'], 'Sub-category');
    });

    testWidgets('a failed save stays in the sheet with the reason', (t) async {
      final repo = _Repo()..failSave = Exception('network down');
      await _open(t, const CategoryLevelsScreen(), RouteNames.categoryLevels, repo: repo);
      await _tap(t, find.text('Category'));
      await t.enterText(find.byKey(const Key('level_label')), 'Group');
      await _tap(t, find.byKey(const Key('master-save')));
      expect(find.byKey(const Key('master-save')), findsOneWidget);
      expect(find.textContaining('save this level'), findsOneWidget);
    });

    testWidgets('read-only users cannot add or save', (t) async {
      await _open(t, const CategoryLevelsScreen(), RouteNames.categoryLevels, edit: false);
      expect(find.byKey(const Key('master-new')), findsNothing);
      await _tap(t, find.text('Department'));
      expect(find.byKey(const Key('master-save')), findsNothing);
    });
  });

  group('product flags', () {
    testWidgets('offers only the standard flags the company is missing', (t) async {
      final repo = await _open(t, const ProductFlagTypesScreen(), RouteNames.productFlagTypes);
      expect(find.text('Load 8 standard flags'), findsOneWidget);
      await _tap(t, find.byKey(const Key('flags_defaults')));
      expect(find.textContaining('Age-Restricted Sale'), findsOneWidget);
      expect(find.textContaining('• Can be Sold'), findsNothing);
      await _tap(t, find.text('Load'));
      expect(repo.defaultsLoaded, 1);
    });

    testWidgets('rejects a flag key with spaces and saves a valid one', (t) async {
      final repo = await _open(t, const ProductFlagTypesScreen(), RouteNames.productFlagTypes);
      await _tap(t, find.byKey(const Key('master-new')));
      await t.enterText(find.byKey(const Key('flag_key')), 'Is Fragile');
      await t.enterText(find.byKey(const Key('flag_label')), 'Fragile');
      await _tap(t, find.byKey(const Key('master-save')));
      expect(find.textContaining('lowercase letters'), findsOneWidget);
      expect(repo.savedFlags, isEmpty);
      await t.enterText(find.byKey(const Key('flag_key')), 'is_fragile');
      await _tap(t, find.byKey(const Key('master-save')));
      expect(repo.savedFlags.single['flag_key'], 'is_fragile');
    });
  });

  group('item categories', () {
    testWidgets('browses one branch at a time and adds inside it', (t) async {
      final repo = await _open(t, const ItemCategoriesScreen(), RouteNames.itemCategories);
      expect(find.text('Groceries'), findsOneWidget);
      expect(find.text('Rice'), findsNothing);
      await _tap(t, find.text('Groceries'));
      expect(find.text('Rice'), findsOneWidget);
      await _tap(t, find.text('Add category'));
      expect(find.textContaining('Groceries'), findsWidgets);
      await t.enterText(find.byKey(const Key('category_name')), 'Pasta');
      await _tap(t, find.byKey(const Key('master-save')));
      expect(repo.savedCats.single['category_name'], 'Pasta');
      expect(repo.savedCats.single['parent_id'], 'd1');
      expect(repo.savedCats.single['level_no'], 2);
    });

    testWidgets('search finds a category by its path', (t) async {
      await _open(t, const ItemCategoriesScreen(), RouteNames.itemCategories);
      await t.enterText(find.byKey(const Key('master-search')), 'rice');
      await _settle(t);
      expect(find.text('Groceries › Rice'), findsOneWidget);
    });

    testWidgets('closing an edited category asks first', (t) async {
      final repo = await _open(t, const ItemCategoriesScreen(), RouteNames.itemCategories);
      await _tap(t, find.byKey(const ValueKey('category_edit_d1')));
      await t.enterText(find.byKey(const Key('category_name')), 'Food');
      await _tap(t, find.byKey(const Key('category_close')));
      expect(find.text('Discard changes?'), findsOneWidget);
      await _tap(t, find.byKey(const Key('master-discard')));
      expect(find.text('Groceries'), findsOneWidget);
      expect(repo.savedCats, isEmpty);
    });

    testWidgets('fits 320 wide with large text', (t) async {
      await _open(t, const ItemCategoriesScreen(), RouteNames.itemCategories, size: const Size(320, 640), text: 1.4);
      await _tap(t, find.text('Groceries'));
      await _tap(t, find.text('Rice'));
      expect(find.byKey(const Key('category_name')), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  });
}
