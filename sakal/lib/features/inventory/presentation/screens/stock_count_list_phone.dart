part of 'stock_count_list_screen.dart';

const _countTabs = <String?, String>{
  null: 'All',
  'DRAFT': 'Draft',
  'SUBMITTED': 'Submitted',
  'CONSOLIDATED': 'Consolidated',
};

class _CountList extends StatelessWidget {
  const _CountList({required this.page, required this.rows});
  final _StockCountListScreenState page;
  final List<StockCountHeader> rows;

  @override
  Widget build(BuildContext context) {
    final count = page._rows.length;
    final filtered = page._filterStatus != null || page._searchText.isNotEmpty;
    final prefix = page._searchText.isEmpty ? '' : '${rows.length} of ';
    return DocumentWorkspace(
        child: MobileDocumentList(
      search: DocumentSearch(
          searchKey: const Key('count_search'),
          hint: 'Count number or location',
          search: page._searchCtrl),
      tabs: DocumentStatusTabs(
          current: page._filterStatus,
          labels: _countTabs,
          change: page._loading
              ? null
              : (status) {
                  page._filterStatus = status;
                  page._load();
                }),
      newLabel: 'New count',
      newKey: const Key('new_count'),
      create: page.canAdd ? page._openNew : null,
      content: page._loading
          ? const DocumentLoading()
          : page._error != null
              ? DocumentLoadProblem(
                  'Couldn’t load stock counts. Check your connection and try again.',
                  page._load)
              : DocumentResults<StockCountHeader>(
                  rows: rows,
                  summary:
                      "$prefix$count ${count == 1 ? 'count' : 'counts'} loaded",
                  empty: filtered
                      ? 'No matching counts'
                      : 'No stock counts yet',
                  emptyIcon: Icons.fact_check_outlined,
                  refresh: page._load,
                  clear: !filtered
                      ? null
                      : () {
                          page._searchCtrl.clear();
                          page._filterStatus = null;
                          page._load();
                        },
                  item: (row) => _CountCard(
                      row: row,
                      date: page._displayDate(row.countDate),
                      pending: page._pendingIds.contains(row.countNo),
                      open: () => page._openEdit(row)),
                ),
    ));
  }
}

class _CountCard extends StatelessWidget {
  const _CountCard(
      {required this.row,
      required this.date,
      required this.pending,
      required this.open});
  final StockCountHeader row;
  final String date;
  final bool pending;
  final VoidCallback open;

  @override
  Widget build(BuildContext context) {
    final status = _countTabs[row.status] ?? row.status;
    return DocumentPanel(
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const DocumentMark(Icons.fact_check_outlined),
            gap,
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  DocumentText(row.countNo,
                      bold: true, size: DocumentUi.title),
                  DocumentText(date, color: muted, size: DocumentUi.label),
                ])),
            const Icon(Icons.chevron_right_rounded, color: muted),
          ]),
          space,
          DocumentText(row.locationName.isEmpty ? '—' : row.locationName,
              bold: true, lines: 2),
          space,
          Wrap(
              spacing: DocumentUi.sm,
              runSpacing: DocumentUi.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                switch (row.status) {
                  'DRAFT' => DocumentBadge(status,
                      fg: DocumentUi.amber, bg: DocumentUi.amberBg),
                  'SUBMITTED' => DocumentBadge(status,
                      fg: DocumentUi.blue, bg: DocumentUi.blueBg),
                  _ => DocumentBadge(status),
                },
                if (pending) const PendingSyncBadge.static(isPending: true),
              ])
        ]),
        tap: open);
  }
}
