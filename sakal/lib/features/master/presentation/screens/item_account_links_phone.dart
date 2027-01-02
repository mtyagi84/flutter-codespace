part of 'item_account_links_screen.dart';

class _ItemLinksPhone extends StatelessWidget {
  const _ItemLinksPhone(this.page);
  final _ItemAccountLinksScreenState page;

  Future<void> _pickCategory(BuildContext context) async {
    final options = page._categories.where((c) => c.id != null).toList();
    final c = await DocumentPicker<MapEntry<String?, String>>(rows: [
      const MapEntry(null, 'All categories'),
      for (final c in options) MapEntry(c.id, page._categoryPath(c)),
    ], title: 'Category', label: (e) => e.value)
        .pick(context);
    if (c == null || !context.mounted) return;
    page._updatePhone(() => page._categoryFilter = c.key);
  }

  @override
  Widget build(BuildContext context) {
    final rows = page._filteredProducts;
    final selected = page._categories.where((c) => c.id == page._categoryFilter).firstOrNull;
    return MasterRegister<Map<String, dynamic>>(
      search: page._searchCtrl,
      hint: 'Item code or name',
      header: DocumentPanel(
          MasterChoice('Category', selected == null ? 'All categories' : page._categoryPath(selected),
              () => _pickCategory(context),
              key: const Key('item_links_category')),
          outline: false),
      rows: rows,
      summary: "${rows.length} ${rows.length == 1 ? 'item' : 'items'}",
      empty: 'No items match this filter',
      emptyIcon: Icons.inventory_2_outlined,
      loading: page._loading,
      error: page._error,
      refresh: page._load,
      filtered: page._categoryFilter != null,
      reset: () {
        page._updatePhone(() => page._categoryFilter = null);
        page._searchCtrl.clear();
      },
      newLabel: '',
      create: null,
      item: (p) => MasterCard(
        key: ValueKey('item_link_${p['id']}'),
        title: p['product_name'] as String? ?? '',
        lines: [p['product_code'] as String? ?? ''],
        tap: () => page._openItem(p),
      ),
    );
  }
}
