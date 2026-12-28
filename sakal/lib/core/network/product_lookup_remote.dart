import 'package:dio/dio.dart';
import '../utils/product_lookup.dart';

/// Reuse the document's existing active-product scope and pricing/tax fields.
/// Apply filters before limiting results, including separate packaging matches.
Future<List<ProductRow>> lookupProducts(
  Dio dio,
  ProductRow scope,
  ProductLookup lookup,
  String? search,
) async {
  final query = search?.trim() ?? '';
  if (lookup.exact && (!lookup.barcodes || query.isEmpty)) return [];
  final fields = (scope['select'] as String).replaceFirst(',uoms:rim_product_uom(barcode)', '');
  final select = lookup.partNumbers ? '$fields,part_number' : fields;
  Future<List<ProductRow>> fetch(ProductRow filters) async {
    final response = await dio.get('/rim_products', queryParameters: {
      ...scope,
      'select': select,
      ...filters,
    });
    return List<ProductRow>.from(response.data as List);
  }

  if (query.isEmpty) return fetch({});
  // Quote a single literal in PostgREST's OR expression, even for a
  // manufacturer's code containing commas, parentheses, quotes or slashes.
  final pattern = query.replaceAll('\\', '\\\\').replaceAll('%', r'\%').replaceAll('_', r'\_');
  final literal = pattern.replaceAll('\\', '\\\\').replaceAll('"', r'\"');
  final filter = <String, dynamic>{};
  if (lookup.exact) {
    filter['barcode'] = 'eq.$query';
  } else {
    final columns = [
      'product_code',
      'product_name',
      if (lookup.partNumbers) 'part_number',
      if (lookup.barcodes) 'barcode'
    ];
    final clauses = columns.map((field) => '$field.ilike."*$literal*"').join(',');
    filter['or'] = '($clauses)';
  }
  final groups = await Future.wait([
    fetch(filter),
    if (lookup.barcodes)
      fetch({
        'select': '$select,uoms:rim_product_uom!inner(uom_id,conversion_factor,barcode,'
            'uom:rim_common_masters!uom_id(description))',
        'uoms.barcode': lookup.exact ? 'eq.$query' : 'ilike.*$pattern*',
      }),
  ]);
  return lookup.matches(groups.expand((group) => group), query);
}
