import 'package:flutter/material.dart';
import '../../../../core/utils/product_lookup.dart';
import '../../../../core/widgets/mobile_product_picker.dart';

/// A scan of a source document locates a line. It never introduces a product
/// from the catalogue, changes the source unit or updates any quantity.
class SalesSourceItem<T extends Object> {
  const SalesSourceItem(this.line, this.product,
      {required this.serial,
      required this.unitId,
      required this.unit,
      required this.barcode,
      this.tracking = const []});
  final T line;
  final ProductRow product;
  final int serial;
  final String? unitId, unit, barcode;
  final Iterable<String> tracking;

  ProductRow? match(String text, ProductLookup lookup) {
    final query = text.trim().toLowerCase();
    bool matches(String value) => lookup.exact ? value == text.trim() : value.toLowerCase().contains(query);
    final codes = [
      if (barcode != null) barcode!,
      if (product['base_uom_id'] == unitId || unitId == null)
        if (product['barcode'] is String) product['barcode'] as String,
      for (final u in (product['uoms'] as List? ?? const []).whereType<ProductRow>())
        if (u['uom_id'] == unitId && u['barcode'] is String) u['barcode'] as String,
      ...tracking,
    ];
    final code = lookup.barcodes && query.isNotEmpty ? codes.where(matches).firstOrNull : null;
    final name = !lookup.exact &&
        (query.isEmpty ||
            [
              product['product_code'],
              product['product_name'],
              if (lookup.partNumbers) product['part_number'],
            ].whereType<String>().any(matches));
    if (!name && code == null) return null;
    return {
      'id': serial,
      'line': line,
      'product_code': product['product_code'],
      'product_name': product['product_name'],
      if (lookup.partNumbers) 'part_number': product['part_number'],
      'matched_uom_label': ['Line $serial', if (unit != null) unit].join(' · '),
      if (code != null) 'matched_barcode': code,
    };
  }

  static Future<T?> locate<T extends Object>(
      BuildContext context, Iterable<SalesSourceItem<T>> items, ProductLookup lookup, bool camera) async {
    final result = await MobileProductPicker(
      lookup: lookup,
      startCamera: camera,
      load: (q, flags) async => items.map((item) => item.match(q, flags)).whereType<ProductRow>().toList(),
    ).open(context);
    return result?['line'] as T?;
  }
}
