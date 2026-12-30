part of 'stock_adjustment_list_screen.dart';

const _adjustmentTabs = <String?, String>{
  null: 'All',
  'DRAFT': 'Draft',
  'APPROVED': 'Approved',
};

class _AdjustmentList extends StatelessWidget {
  const _AdjustmentList({required this.page, required this.rows});
  final _StockAdjustmentListScreenState page;
  final List<StockAdjustmentHeader> rows;

  @override
  Widget build(BuildContext context) {
    final count = page._rows.length;
    final filtered = page._filterStatus != null || page._searchText.isNotEmpty;
    final prefix = page._searchText.isEmpty ? '' : '${rows.length} of ';
    return DocumentWorkspace(
        child: MobileDocumentList(
      search: DocumentSearch(
          searchKey: const Key('adjustment_search'),
          hint: 'Number, location or reason',
          search: page._searchCtrl),
      tabs: DocumentStatusTabs(
          current: page._filterStatus,
          labels: _adjustmentTabs,
          change: page._loading
              ? null
              : (status) {
                  page._filterStatus = status;
                  page._load();
                }),
      newLabel: 'New adjustment',
      newKey: const Key('new_adjustment'),
      create: page.canAdd ? page._openNew : null,
      content: page._loading
          ? const DocumentLoading()
          : page._error != null
              ? DocumentLoadProblem(
                  'Couldn’t load adjustments. Check your connection and try again.',
                  page._load)
              : DocumentResults<StockAdjustmentHeader>(
                  rows: rows,
                  summary:
                      "$prefix$count ${count == 1 ? 'adjustment' : 'adjustments'} loaded",
                  empty: filtered
                      ? 'No matching adjustments'
                      : 'No stock adjustments yet',
                  emptyIcon: Icons.tune,
                  refresh: page._load,
                  clear: !filtered
                      ? null
                      : () {
                          page._searchCtrl.clear();
                          page._filterStatus = null;
                          page._load();
                        },
                  item: (row) => _AdjustmentCard(
                      row: row,
                      date: page._displayDate(row.adjustmentDate),
                      pending: page._pendingIds.contains(row.adjustmentNo),
                      open: () => page._openEdit(row)),
                ),
    ));
  }
}

class _AdjustmentCard extends StatelessWidget {
  const _AdjustmentCard(
      {required this.row,
      required this.date,
      required this.pending,
      required this.open});
  final StockAdjustmentHeader row;
  final String date;
  final bool pending;
  final VoidCallback open;

  @override
  Widget build(BuildContext context) {
    final status = _adjustmentTabs[row.status] ?? row.status;
    return DocumentPanel(
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const DocumentMark(Icons.tune),
            gap,
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  DocumentText(row.adjustmentNo,
                      bold: true, size: DocumentUi.title),
                  DocumentText(date, color: muted, size: DocumentUi.label),
                ])),
            const Icon(Icons.chevron_right_rounded, color: muted),
          ]),
          space,
          DocumentText(row.locationName.isEmpty ? '—' : row.locationName,
              bold: true, lines: 2),
          if (row.reasonLabel.isNotEmpty)
            DocumentText(row.reasonLabel, color: muted, lines: 2),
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
