typedef ProductRow = Map<String, dynamic>;

/// Search and scanning have different semantics. Scans must resolve the
/// exact packaging unit. A part number is never a recorded barcode.
class ProductLookup {
  const ProductLookup({required this.barcodes, required this.partNumbers, this.exact = false});
  final bool barcodes, partNumbers, exact;

  String get hint => [
        'Name',
        'code',
        if (partNumbers) 'part no.',
        if (barcodes) 'barcode',
      ].join(', ');

  ProductLookup get scan => ProductLookup(barcodes: barcodes, partNumbers: partNumbers, exact: true);

  List<ProductRow> matches(Iterable<ProductRow> products, String query) {
    final q = query.trim();
    final lower = q.toLowerCase();
    bool contains(Object? value) => value is String && value.toLowerCase().contains(lower);
    bool barcode(Object? value) => barcodes && q.isNotEmpty && (exact ? value == q : contains(value));
    final results = <ProductRow>[];
    final seen = <(Object?, Object?, Object?)>{};
    for (final p in products) {
      final base = barcode(p['barcode']);
      final manual = !exact &&
          (q.isEmpty ||
              contains(p['product_code']) ||
              contains(p['product_name']) ||
              (partNumbers && contains(p['part_number'])));
      if ((base || manual) && seen.add((p['id'], p['base_uom_id'], null))) {
        results.add({
          ...p,
          if (base && (exact || !manual)) 'matched_barcode': p['barcode'],
        });
      }
      if (!barcodes || q.isEmpty) continue;
      for (final u in (p['uoms'] as List? ?? const []).whereType<ProductRow>()) {
        if (!barcode(u['barcode']) || u['uom_id'] == null || u['conversion_factor'] == null) continue;
        if (base && u['uom_id'] == p['base_uom_id'] && p['barcode'] == u['barcode']) continue;
        if (!seen.add((p['id'], u['uom_id'], u['barcode']))) continue;
        results.add({
          ...p,
          'matched_barcode': u['barcode'],
          'matched_uom_id': u['uom_id'],
          'matched_uom_label': u['uom']?['description'],
          'matched_uom_conversion_factor': u['conversion_factor'],
        });
      }
    }
    return results;
  }
}
