part of 'stock_transfer_request_list_screen.dart';

const _requestTabs = <String?, String>{
  null: 'All',
  'DRAFT': 'Draft',
  'APPROVED': 'Approved',
  'PARTIALLY_TRANSFERRED': 'Partial',
  'CLOSED': 'Closed',
};

class _RequestList extends StatelessWidget {
  const _RequestList({required this.page, required this.rows});
  final _StockTransferRequestListScreenState page;
  final List<StockTransferRequestHeader> rows;

  @override
  Widget build(BuildContext context) {
    final count = page._rows.length;
    final filtered = page._filterStatus != null || page._searchText.isNotEmpty;
    final prefix = page._searchText.isEmpty ? '' : '${rows.length} of ';
    return DocumentWorkspace(
        child: MobileDocumentList(
      search: DocumentSearch(
          searchKey: const Key('request_search'),
          hint: 'Request or location',
          search: page._searchCtrl),
      tabs: DocumentStatusTabs(
          current: page._filterStatus,
          labels: _requestTabs,
          change: page._loading
              ? null
              : (status) {
                  page._filterStatus = status;
                  page._load();
                }),
      newLabel: 'New request',
      newKey: const Key('new_request'),
      create: page.canAdd ? page._openNew : null,
      content: page._loading
          ? const DocumentLoading()
          : page._error != null
              ? DocumentLoadProblem(
                  'Couldn’t load requests. Check your connection and try again.',
                  page._load)
              : DocumentResults<StockTransferRequestHeader>(
                  rows: rows,
                  summary:
                      "$prefix$count ${count == 1 ? 'request' : 'requests'} loaded",
                  empty: filtered
                      ? 'No matching requests'
                      : 'No transfer requests yet',
                  emptyIcon: Icons.swap_horiz_rounded,
                  refresh: page._load,
                  clear: !filtered
                      ? null
                      : () {
                          page._searchCtrl.clear();
                          page._filterStatus = null;
                          page._load();
                        },
                  item: (row) => _RequestCard(
                      row: row,
                      status: page._statusLabel(row.status),
                      date: page._displayDate(row.requestDate),
                      pending: page._pendingIds.contains(row.requestNo),
                      open: () => page._openEdit(row)),
                ),
    ));
  }
}

class _RequestCard extends StatelessWidget {
  const _RequestCard(
      {required this.row,
      required this.status,
      required this.date,
      required this.pending,
      required this.open});
  final StockTransferRequestHeader row;
  final String status, date;
  final bool pending;
  final VoidCallback open;

  @override
  Widget build(BuildContext context) {
    return DocumentPanel(
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const DocumentMark(Icons.swap_horiz_rounded),
            gap,
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  DocumentText(row.requestNo,
                      bold: true, size: DocumentUi.title),
                  DocumentText(date, color: muted, size: DocumentUi.label),
                ])),
            const Icon(Icons.chevron_right_rounded, color: muted),
          ]),
          space,
          _RequestPath(from: row.fromLocationName, to: row.toLocationName),
          space,
          Wrap(
              spacing: DocumentUi.sm,
              runSpacing: DocumentUi.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                switch (row.status) {
                  'DRAFT' || 'PARTIALLY_TRANSFERRED' => DocumentBadge(status,
                      fg: DocumentUi.amber, bg: DocumentUi.amberBg),
                  'CLOSED' => DocumentBadge(status,
                      fg: muted, bg: DocumentUi.faint),
                  _ => DocumentBadge(status),
                },
                if (pending) const PendingSyncBadge.static(isPending: true),
              ])
        ]),
        tap: open);
  }
}

class _RequestPath extends StatelessWidget {
  const _RequestPath({required this.from, required this.to});
  final String from, to;

  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(
            child:
                DocumentText(from.isEmpty ? '—' : from, bold: true, lines: 3)),
        const Padding(
            padding: EdgeInsets.symmetric(horizontal: DocumentUi.sm),
            child: Icon(Icons.arrow_forward_rounded,
                color: green, size: DocumentUi.icon)),
        Expanded(
            child: DocumentText(to.isEmpty ? '—' : to,
                bold: true, lines: 3, align: TextAlign.end)),
      ]);
}
