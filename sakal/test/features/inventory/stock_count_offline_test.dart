import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakal/core/database/app_database.dart';
import 'package:sakal/core/database/datasources/generic_lookup_local_ds.dart';
import 'package:sakal/features/inventory/data/datasources/stock_count_local_ds.dart';
import 'package:sakal/features/master/data/datasources/products_local_ds.dart';
import 'package:sakal/features/master/data/models/product_model.dart';

void main() {
  late AppDatabase db;
  late StockCountLocalDs local;
  const client = 'client-001', company = 'company-001';

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    local = StockCountLocalDs(db);
    final lookups = GenericLookupLocalDs(db);
    await lookups.replaceLookups(
      cacheKey: 'ITEM_CATEGORIES',
      clientId: client,
      companyId: company,
      rows: [
        {'id': 'food', 'category_name': 'Food'},
        {'id': 'dry', 'category_name': 'Dry goods', 'parent_id': 'food'},
        {'id': 'rice', 'category_name': 'Rice', 'parent_id': 'dry'},
        {'id': 'tools', 'category_name': 'Tools'},
      ],
    );
    await lookups.upsertLookups(
      cacheKey: 'COMMON_MASTERS_UNIT',
      rows: [
        {'id': 'bag', 'description': 'Bag'},
      ],
      idOf: (r) => r['id'] as String,
    );
    ProductModel product(String id, String category,
            {String nature = 'TRADING', bool active = true}) =>
        ProductModel(
          id: id,
          clientId: client,
          companyId: company,
          productCode: id.toUpperCase(),
          productName: 'Product $id',
          categoryId: category,
          productNature: nature,
          baseUomId: 'bag',
          barcode: '$id-code',
          isActive: active,
        );
    await ProductsLocalDs(db).upsertProducts([
      product('a', 'rice'),
      product('b', 'tools'),
      product('c', 'food', nature: 'CONSUMABLE'),
      product('d', 'food', active: false),
    ]);
  });

  tearDown(() => db.close());

  Future<List<String>> ids({String? category, String? nature}) async =>
      (await local.getEligibleProducts(
              clientId: client,
              companyId: company,
              categoryId: category,
              nature: nature))
          .map((p) => p['product_id'] as String)
          .toList();

  test('offline count scope includes every category below the chosen one',
      () async {
    expect(await ids(category: 'food'), ['a', 'c']);
    expect(await ids(category: 'dry'), ['a']);
    expect(await ids(category: 'tools'), ['b']);
  });

  test('offline count scope applies the item type and skips inactive products',
      () async {
    expect(await ids(), ['a', 'b', 'c']);
    expect(await ids(nature: 'CONSUMABLE'), ['c']);
  });

  test('offline count rows carry the unit, barcode and tracking', () async {
    final rows = await local.getEligibleProducts(
        clientId: client, companyId: company, categoryId: 'dry');
    expect(rows.single['uom_label'], 'Bag');
    expect(rows.single['barcode'], 'a-code');
    expect(rows.single['tracking_type'], 'NONE');
  });
}
