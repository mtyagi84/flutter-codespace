part of 'price_master_list_screen.dart';

extension _PriceListActions on _PriceMasterListScreenState {
  /// Price type and location filters, in a bottom sheet on the phone.
  Future<void> _openFilters() async {
    final picked = await drawer<String>(
        context,
        'Filter price batches',
        (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              DocumentChoice(Icons.sell_outlined,
                  'Price for: ${switch (_filterPriceType) { 'GENERIC' => 'All customers', 'CUSTOMER' => 'One customer', _ => 'Any' }}',
                  () => Navigator.pop(c, 'type')),
              DocumentChoice(Icons.store_outlined,
                  'Location: ${_locations.where((l) => l['id'] == _filterLocationId).firstOrNull?['location_name'] ?? 'All'}',
                  () => Navigator.pop(c, 'location')),
              if (_filterPriceType != null || _filterLocationId != null)
                TextButton(onPressed: () => Navigator.pop(c, 'clear'), child: const Text('Clear filters')),
            ]));
    if (!mounted || picked == null) return;
    switch (picked) {
      case 'type':
        final t = await DocumentPicker<String>(
                rows: const ['', 'GENERIC', 'CUSTOMER'],
                title: 'Price for',
                label: (t) => switch (t) { 'GENERIC' => 'All customers', 'CUSTOMER' => 'One customer', _ => 'Any' })
            .pick(context);
        if (t == null || !mounted) return;
        _filterPriceType = t.isEmpty ? null : t; // _load() below rebuilds
      case 'location':
        final l = await DocumentPicker<Map<String, dynamic>>(
                rows: [const {'id': '', 'location_name': 'All locations'}, ..._locations],
                title: 'Location',
                label: (l) => l['location_name'] as String? ?? '')
            .pick(context);
        if (l == null || !mounted) return;
        _filterLocationId = l['id'] == '' ? null : l['id'] as String;
      case 'clear':
        _filterPriceType = null;
        _filterLocationId = null;
    }
    await _load();
  }
}

class _PriceList extends StatelessWidget {
  const _PriceList({required this.page, required this.rows});
  final _PriceMasterListScreenState page;
  final List<PriceMasterHeader> rows;

  @override
  Widget build(BuildContext context) {
    final filtered = page._filterStatus != null ||
        page._filterPriceType != null ||
        page._filterLocationId != null ||
        page._searchText.isNotEmpty;
    final count = page._rows.length;
    final prefix = page._searchText.isEmpty ? '' : '${rows.length} of ';
    return DocumentWorkspace(
        child: MobileDocumentList(
      search: DocumentSearch(
        searchKey: const Key('price_search'),
        hint: 'Entry no. or customer',
        search: page._searchCtrl,
        filter: page._openFilters,
        filtered: page._filterPriceType != null || page._filterLocationId != null,
      ),
      tabs: DocumentStatusTabs(
        current: page._filterStatus,
        labels: const {null: 'All', 'DRAFT': 'Draft', 'APPROVED': 'Approved'},
        change: page._loading
            ? null
            : (value) {
                page._filterStatus = value;
                page._load();
              },
      ),
      newKey: const Key('new_price_batch'),
      newLabel: 'New price batch',
      create: page.canAdd ? page._openNew : null,
      content: page._loading
          ? const DocumentLoading()
          : page._error != null
              ? DocumentLoadProblem(page._error!, page._load)
              : DocumentResults<PriceMasterHeader>(
                  rows: rows,
                  summary: "$prefix$count ${count == 1 ? 'batch' : 'batches'} loaded",
                  empty: filtered ? 'No matching batches' : 'No price batches yet',
                  emptyIcon: Icons.sell_outlined,
                  refresh: page._load,
                  clear: !filtered
                      ? null
                      : () {
                          page._searchCtrl.clear();
                          page._filterStatus = null;
                          page._filterPriceType = null;
                          page._filterLocationId = null;
                          page._load();
                        },
                  item: (r) => _PriceCard(page, r),
                ),
    ));
  }
}

class _PriceCard extends StatelessWidget {
  const _PriceCard(this.page, this.r);
  final _PriceMasterListScreenState page;
  final PriceMasterHeader r;

  @override
  Widget build(BuildContext context) {
    final customer = r.priceType == 'CUSTOMER' && r.customerName != null
        ? '[${r.customerCode}] ${r.customerName}'
        : 'All customers';
    final future = page._isFutureEffective(r);
    return DocumentPanel(
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const DocumentMark(Icons.sell_outlined),
          gap,
          Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            DocumentText(customer, bold: true, lines: 2, size: DocumentUi.title),
            const SizedBox(height: DocumentUi.xs),
            DocumentText('${r.entryNo}  ·  ${page._displayDate(r.entryDate)}', color: muted, size: DocumentUi.label),
            DocumentText(
                [r.locationName ?? '', r.currencyId ?? '', "${r.lineCount} ${r.lineCount == 1 ? 'price' : 'prices'}"]
                    .where((s) => s.isNotEmpty)
                    .join('  ·  '),
                color: muted,
                size: DocumentUi.label),
          ])),
          const Icon(Icons.chevron_right_rounded, color: muted),
        ]),
        space,
        Wrap(spacing: DocumentUi.sm, runSpacing: DocumentUi.xs, children: [
          r.status == 'APPROVED'
              ? const DocumentBadge('Approved')
              : const DocumentBadge('Draft', fg: DocumentUi.amber, bg: DocumentUi.amberBg),
          DocumentBadge('${future ? 'From' : 'Since'} ${page._displayDate(r.effectiveDate)}',
              fg: future ? DocumentUi.blue : muted, bg: future ? DocumentUi.blueBg : DocumentUi.faint),
          if (page._pendingIds.contains(r.entryNo)) const PendingSyncBadge.static(isPending: true),
        ]),
      ]),
      tap: () => page._openEdit(r),
    );
  }
}
