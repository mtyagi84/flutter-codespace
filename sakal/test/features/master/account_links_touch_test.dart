import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakal/core/providers/master_cache_providers.dart';
import 'package:sakal/core/router/route_names.dart';
import 'package:sakal/features/master/data/models/item_category_model.dart';
import 'package:sakal/features/master/domain/repositories/item_categories_repository.dart';
import 'package:sakal/features/master/presentation/providers/item_categories_providers.dart';
import 'package:sakal/features/master/presentation/screens/account_link_configure_screen.dart';
import 'package:sakal/features/master/presentation/screens/account_link_setup_screen.dart';
import 'package:sakal/features/master/presentation/screens/item_account_links_screen.dart';

import '../../test_helpers/fake_dio.dart';
import '../../test_helpers/pump_app.dart';
import '../finance/finance_touch_helpers.dart' show touchMenu;

class _Categories extends Fake implements ItemCategoriesRepository {
  @override
  Future<List<ItemCategoryModel>> getCategories({required String clientId, required String companyId}) async => const [
        ItemCategoryModel(id: 'c1', clientId: 'c', companyId: 'co', levelNo: 1, categoryName: 'Food', sortOrder: 1, isActive: true, isDeleted: false),
        ItemCategoryModel(id: 'c2', clientId: 'c', companyId: 'co', levelNo: 1, categoryName: 'Drinks', sortOrder: 2, isActive: true, isDeleted: false),
      ];
}

void main() {
  late FakeDio dio;

  Future<void> open(WidgetTester t, Widget screen, String route, {Size size = const Size(390, 844), double text = 1}) async {
    dio = installFakeDio((o) {
      switch (o.path) {
        case '/rim_account_link_types':
          return [
            {'id': 'lt1', 'link_key': 'SALES_ACCOUNT', 'link_name': 'Sales account', 'sort_order': 1},
            {'id': 'lt2', 'link_key': 'STOCK_ACCOUNT', 'link_name': 'Stock account', 'sort_order': 2},
          ];
        case '/rim_account_link_setup':
          return [{'id': 's1', 'link_type_id': 'lt1', 'link_type': 'CATEGORY'}];
        case '/rim_account_link_defaults':
          return [{'id': 'd1', 'link_type_id': 'lt1', 'link_key_id': 'c1', 'account_id': 'a1'}];
        case '/rim_products':
          return [
            {'id': 'p1', 'product_code': 'RICE', 'product_name': 'Rice 5kg', 'category_id': 'c1'},
            {'id': 'p2', 'product_code': 'COLA', 'product_name': 'Cola', 'category_id': 'c2'},
          ];
      }
      return null;
    });
    phoneView(t, size: size, text: text);
    await pumpApp(t, screen,
        overrides: [
          touchMenu(route),
          itemCategoriesRepositoryProvider.overrideWithValue(_Categories()),
          accountsProvider.overrideWith((ref) async => [
                {'id': 'a1', 'account_code': '701', 'account_name': 'Sales of goods', 'posting_allowed': true},
              ]),
        ],
        session: testSession());
    await settle(t);
  }

  testWidgets('account link setup lists each posting type with its level', (t) async {
    await open(t, const AccountLinkSetupScreen(), RouteNames.accountLinkSetup);
    expect(find.text('Sales account'), findsOneWidget);
    expect(find.text('Category-wise'), findsOneWidget);
    expect(find.text('1 assigned'), findsOneWidget);
    expect(find.text('Not set'), findsOneWidget);
  });

  testWidgets('switching the level says how many assignments it removes', (t) async {
    await open(
        t,
        const AccountLinkConfigureScreen(linkTypeId: 'lt1', linkKey: 'SALES_ACCOUNT', linkName: 'Sales account'),
        RouteNames.accountLinkSetup,
        size: const Size(320, 640),
        text: 1.4);
    expect(t.takeException(), isNull);
    await tapOn(t, find.byKey(const ValueKey('link_level_COMPANY')));
    expect(find.textContaining('remove the 1 existing assignment'), findsOneWidget);
    await tapOn(t, find.text('Cancel'));
    expect(dio.calls('PATCH', '/rim_account_link_defaults'), isEmpty);
  });

  testWidgets('item account links filter by category', (t) async {
    await open(t, const ItemAccountLinksScreen(), RouteNames.itemAccountLinks);
    expect(find.text('Rice 5kg'), findsOneWidget);
    expect(find.text('Cola'), findsOneWidget);
    await tapOn(t, find.byKey(const Key('item_links_category')));
    await tapOn(t, find.text('Drinks').last);
    expect(find.text('Rice 5kg'), findsNothing);
    expect(find.text('Cola'), findsOneWidget);
  });
}
