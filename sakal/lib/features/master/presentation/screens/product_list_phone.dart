part of 'product_list_screen.dart';

class _ProductsPhone extends StatelessWidget {
  const _ProductsPhone(this.page);
  final _ProductListScreenState page;

  static const _statuses = {null: 'All', 'ACTIVE': 'Active', 'INACTIVE': 'Inactive'};

  Future<void> _pickNature(BuildContext context) async {
    final choice = await DocumentPicker<MapEntry<String?, String>>(
            rows: [const MapEntry(null, 'All types'), ...ProductModel.natureLabels.entries],
            title: 'Product type',
            label: (e) => e.value)
        .pick(context);
    if (choice == null || choice.key == page._nature) return;
    page._nature = choice.key;
    page._reload();
  }

  @override
  Widget build(BuildContext context) {
    final session = page.ref.read(sessionProvider);
    final offline = session?.offlineMode ?? false;
    final hint = [
      'Code, name',
      if (session?.enableBarcode ?? false) 'barcode',
      if (session?.enablePartNumber ?? false) 'part number',
    ].join(', ');
    final status = switch (page._activeFilter) { true => 'ACTIVE', false => 'INACTIVE', _ => null };
    final n = page._products.length;
    return MasterRegister<ProductModel>(
      search: page._searchCtrl,
      hint: hint,
      rows: page._products,
      summary: page._hasMore ? '$n products loaded' : "$n ${n == 1 ? 'product' : 'products'}",
      empty: page._search.isNotEmpty || page._nature != null || page._activeFilter != null
          ? 'No products match'
          : 'No products yet',
      emptyIcon: Icons.inventory_2_outlined,
      loading: page._loading,
      error: page._error,
      refresh: page._reload,
      statuses: _statuses,
      status: status,
      onStatus: (s) {
        page._activeFilter = switch (s) { 'ACTIVE' => true, 'INACTIVE' => false, _ => null };
        page._reload();
      },
      filter: () => _pickNature(context),
      filtered: page._nature != null,
      reset: () {
        page._nature = null;
        page._activeFilter = null;
        if (page._searchCtrl.text.isEmpty) {
          page._reload();
        } else {
          page._searchCtrl.clear();
        }
      },
      header: page._nature == null
          ? null
          : Align(
              alignment: Alignment.centerLeft,
              child: InputChip(
                  key: const Key('product_nature_chip'),
                  label: Text(ProductModel.natureLabels[page._nature] ?? page._nature!),
                  onDeleted: () {
                    page._nature = null;
                    page._reload();
                  })),
      newLabel: 'New product',
      create: page.canAdd && !offline ? () => page._openEntry() : null,
      footer: page._hasMore && !page._loading
          ? Padding(
              padding: const EdgeInsets.only(top: DocumentUi.sm),
              child: page._loadingMore
                  ? const Center(child: CircularProgressIndicator(color: green))
                  : DocumentAction('Load more', page._loadMore, key: const Key('products_more')))
          : null,
      item: (p) => MasterCard(
        key: ValueKey('product_${p.id}'),
        title: p.productName,
        lines: [
          [p.productCode, ProductModel.natureLabels[p.productNature] ?? p.productNature, if (p.baseUomName != null) p.baseUomName!]
              .join('  ·  '),
          p.categoryName ?? '',
        ],
        inactive: !p.isActive,
        tap: () => page._openEntry(productId: p.id),
      ),
    );
  }
}
