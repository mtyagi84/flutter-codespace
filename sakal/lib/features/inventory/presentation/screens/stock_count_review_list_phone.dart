part of 'stock_count_review_list_screen.dart';

const _reviewTabs = <String?, String>{
  null: 'All',
  'DRAFT': 'Draft',
  'APPROVED': 'Approved',
};

class _ReviewList extends StatelessWidget {
  const _ReviewList({required this.page, required this.rows});
  final _StockCountReviewListScreenState page;
  final List<StockCountReviewHeader> rows;

  @override
  Widget build(BuildContext context) {
    final count = page._rows.length;
    final filtered = page._filterStatus != null || page._searchText.isNotEmpty;
    final prefix = page._searchText.isEmpty ? '' : '${rows.length} of ';
    return DocumentWorkspace(
        child: MobileDocumentList(
      search: DocumentSearch(
          searchKey: const Key('review_search'),
          hint: 'Review, location or adjustment',
          search: page._searchCtrl),
      tabs: DocumentStatusTabs(
          current: page._filterStatus,
          labels: _reviewTabs,
          change: page._loading
              ? null
              : (status) {
                  page._filterStatus = status;
                  page._load();
                }),
      newLabel: 'New review',
      newKey: const Key('new_review'),
      create: page.canAdd ? page._openNew : null,
      content: page._loading
          ? const DocumentLoading()
          : page._error != null
              ? DocumentLoadProblem(
                  'Couldn’t load count reviews. Check your connection and try again.',
                  page._load)
              : DocumentResults<StockCountReviewHeader>(
                  rows: rows,
                  summary:
                      "$prefix$count ${count == 1 ? 'review' : 'reviews'} loaded",
                  empty: filtered
                      ? 'No matching reviews'
                      : 'No count reviews yet',
                  emptyIcon: Icons.rule,
                  refresh: page._load,
                  clear: !filtered
                      ? null
                      : () {
                          page._searchCtrl.clear();
                          page._filterStatus = null;
                          page._load();
                        },
                  item: (row) => _ReviewCard(
                      row: row,
                      date: page._displayDate(row.reviewDate),
                      open: () => page._openEdit(row)),
                ),
    ));
  }
}

class _ReviewCard extends StatelessWidget {
  const _ReviewCard(
      {required this.row,
      required this.date,
      required this.open});
  final StockCountReviewHeader row;
  final String date;
  final VoidCallback open;

  @override
  Widget build(BuildContext context) {
    final status = _reviewTabs[row.status] ?? row.status;
    return DocumentPanel(
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const DocumentMark(Icons.rule),
            gap,
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  DocumentText(row.reviewNo,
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
                if (row.postedAdjustmentNo != null)
                  DocumentText('Adjustment ${row.postedAdjustmentNo}',
                      size: DocumentUi.label, color: muted),
              ])
        ]),
        tap: open);
  }
}
