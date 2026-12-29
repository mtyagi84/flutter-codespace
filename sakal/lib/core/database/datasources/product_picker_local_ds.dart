import 'package:drift/drift.dart';

import '../../utils/product_lookup.dart';
import '../app_database.dart';
import 'generic_lookup_local_ds.dart';

/// Both Direct entry screens use the same scoped master sync. Filter before
/// limiting the page so a scan can reach items outside the first 500 products.
class ProductPickerLocalDs {
  final AppDatabase _db;
  ProductPickerLocalDs(this._db);

  Future<List<ProductRow>> search({
    required String clientId,
    required String companyId,
    required bool purchase,
    String? search,
    ProductLookup? lookup,
  }) async {
    final query = search?.trim() ?? '';
    final p = _db.productsCache;
    final u = _db.productUomCache;
    final products = _db.select(p)
      ..where((t) =>
          t.clientId.equals(clientId) &
          t.companyId.equals(companyId) &
          t.isActive.equals(true) &
          t.isDeleted.equals(false))
      ..orderBy([(t) => OrderingTerm.asc(t.productCode)]);
    final packs = <String, List<ProductRow>>{};
    final exact = lookup?.exact == true;
    if (exact && (lookup?.barcodes != true || query.isEmpty)) return [];
    if (query.isNotEmpty) {
      Expression<bool> barcode(Expression<String> column) =>
          exact ? column.equals(query) : column.contains(query);
      Expression<bool> matches = const Constant(false);
      if (!exact) {
        matches = p.productCode.contains(query) | p.productName.contains(query);
        if (lookup?.partNumbers == true) {
          matches = matches | p.partNumber.contains(query);
        }
      }
      if (lookup?.barcodes == true) {
        final units = _db.selectOnly(u)
          ..addColumns([u.productId])
          ..where(barcode(u.barcode));
        matches = matches | barcode(p.barcode) | p.id.isInQuery(units);
      }
      products.where((_) => matches);
    }
    if (!exact) products.limit(500);
    final rows = await products.get();
    if (rows.isEmpty) return [];
    if (lookup?.barcodes == true && query.isNotEmpty) {
      final units = await (_db.select(u)
            ..where((t) => t.productId.isIn(rows.map((r) => r.id))))
          .get();
      for (final unit in units) {
        (packs[unit.productId] ??= []).add({
          'barcode': unit.barcode,
          'uom_id': unit.uomId,
          'conversion_factor': unit.conversionFactor,
          'uom': {'description': unit.uomDescription},
        });
      }
    }
    final units = await GenericLookupLocalDs(_db).getLookups(
      cacheKey: 'COMMON_MASTERS_UNIT',
      clientId: clientId,
      companyId: companyId,
    );
    final descriptions = {
      for (final unit in units) unit['id']: unit['description']
    };
    final result = <ProductRow>[
      for (final row in rows)
        {
          'id': row.id,
          'product_code': row.productCode,
          'product_name': row.productName,
          'base_uom_id': row.baseUomId,
          'tracking_type': row.trackingType,
          'uom': {
            'description': descriptions[row.baseUomId] ?? row.baseUomName
          },
          if (lookup?.partNumbers == true) 'part_number': row.partNumber,
          if (lookup?.barcodes == true) ...{
            'barcode': row.barcode,
            'uoms': packs[row.id]
          },
          if (purchase) ...{
            'purchase_tax_group_id': row.purchaseTaxGroupId,
            'last_purchase_cost': row.lastPurchaseCost,
            'standard_cost': row.standardCost,
            'allowed_cost_variance': row.allowedCostVariance,
          } else ...{
            'sales_tax_group_id': row.salesTaxGroupId,
            'cost_currency_id': row.costCurrencyId,
            'force_invoice_currency_id': row.forceInvoiceCurrencyId,
          },
        }
    ];
    return lookup?.matches(result, query) ?? result;
  }
}
