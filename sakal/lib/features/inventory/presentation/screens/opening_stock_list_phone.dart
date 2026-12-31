part of 'opening_stock_list_screen.dart';

const _openingTabs = <String?, String>{
  null: 'All',
  'DRAFT': 'Draft',
  'APPROVED': 'Approved',
};

class _OpeningList extends StatelessWidget {
  const _OpeningList({required this.page, required this.rows});
  final _OpeningStockListScreenState page;
  final List<OpeningStockHeader> rows;

  @override
  Widget build(BuildContext context) {
    final count = page._rows.length;
    final filtered = page._filterStatus != null || page._searchText.isNotEmpty;
    final prefix = page._searchText.isEmpty ? '' : '${rows.length} of ';
    return DocumentWorkspace(
        child: MobileDocumentList(
      search: DocumentSearch(
          searchKey: const Key('opening_search'),
          hint: 'Number or location',
          search: page._searchCtrl),
      tabs: DocumentStatusTabs(
          current: page._filterStatus,
          labels: _openingTabs,
          change: page._loading
              ? null
              : (status) {
                  page._filterStatus = status;
                  page._load();
                }),
      newLabel: 'New opening stock',
      newKey: const Key('new_opening'),
      create: page.canAdd ? page._openNew : null,
      content: page._loading
          ? const DocumentLoading()
          : page._error != null
              ? DocumentLoadProblem(
                  'Couldn’t load opening stock. Check your connection and try again.',
                  page._load)
              : DocumentResults<OpeningStockHeader>(
                  rows: rows,
                  summary:
                      "$prefix$count ${count == 1 ? 'entry' : 'entries'} loaded",
                  empty: filtered
                      ? 'No matching entries'
                      : 'No opening stock yet',
                  emptyIcon: Icons.inventory_2_outlined,
                  refresh: page._load,
                  clear: !filtered
                      ? null
                      : () {
                          page._searchCtrl.clear();
                          page._filterStatus = null;
                          page._load();
                        },
                  item: (row) => _OpeningCard(
                      row: row,
                      date: page._displayDate(row.openingDate),
                      pending: page._pendingIds.contains(row.openingNo),
                      open: () => page._openEdit(row)),
                ),
    ));
  }
}

class _OpeningCard extends StatelessWidget {
  const _OpeningCard(
      {required this.row,
      required this.date,
      required this.pending,
      required this.open});
  final OpeningStockHeader row;
  final String date;
  final bool pending;
  final VoidCallback open;

  @override
  Widget build(BuildContext context) {
    final status = _openingTabs[row.status] ?? row.status;
    return DocumentPanel(
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const DocumentMark(Icons.inventory_2_outlined),
            gap,
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  DocumentText(row.openingNo,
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
                if (row.status == 'DRAFT')
                  DocumentBadge(status,
                      fg: DocumentUi.amber, bg: DocumentUi.amberBg)
                else
                  DocumentBadge(status),
                if (pending) const PendingSyncBadge.static(isPending: true),
              ])
        ]),
        tap: open);
  }
}
