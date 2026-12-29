part of 'stock_transfer_list_screen.dart';

const _transferTabs = <String?, String>{
  null: 'All',
  'DRAFT': 'Draft',
  'APPROVED': 'Approved',
  'CLOSED': 'Closed',
};

class _TransferList extends StatelessWidget {
  const _TransferList({required this.page, required this.rows});
  final _StockTransferListScreenState page;
  final List<StockTransferHeader> rows;

  @override
  Widget build(BuildContext context) {
    final count = page._rows.length;
    final filtered = page._filterStatus != null || page._searchText.isNotEmpty;
    final prefix = page._searchText.isEmpty ? '' : '${rows.length} of ';
    return DocumentWorkspace(
        child: MobileDocumentList(
      search: DocumentSearch(
          searchKey: const Key('transfer_search'),
          hint: 'Transfer no. or location',
          search: page._searchCtrl),
      tabs: DocumentStatusTabs(
          current: page._filterStatus,
          labels: _transferTabs,
          change: page._loading
              ? null
              : (status) {
                  page._filterStatus = status;
                  page._load();
                }),
      newLabel: 'New transfer',
      newKey: const Key('new_transfer'),
      create: page.canAdd ? page._openNew : null,
      content: page._loading
          ? const DocumentLoading()
          : page._error != null
              ? DocumentLoadProblem(
                  'Couldn’t load transfers. Check your connection and try again.',
                  page._load)
              : DocumentResults<StockTransferHeader>(
                  rows: rows,
                  summary:
                      "$prefix$count ${count == 1 ? 'transfer' : 'transfers'} loaded",
                  empty: filtered
                      ? 'No matching transfers'
                      : 'No stock transfers yet',
                  emptyIcon: Icons.local_shipping_outlined,
                  refresh: page._load,
                  clear: !filtered
                      ? null
                      : () {
                          page._searchCtrl.clear();
                          page._filterStatus = null;
                          page._load();
                        },
                  item: (row) => _TransferCard(
                      row: row,
                      date: page._displayDate(row.transferDate),
                      pending: page._pendingIds.contains(row.transferNo),
                      open: () => page._openEdit(row)),
                ),
    ));
  }
}

class _TransferCard extends StatelessWidget {
  const _TransferCard(
      {required this.row,
      required this.date,
      required this.pending,
      required this.open});
  final StockTransferHeader row;
  final String date;
  final bool pending;
  final VoidCallback open;
  @override
  Widget build(BuildContext context) {
    final status = _transferTabs[row.status] ?? row.status;
    return DocumentPanel(
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            DocumentMark(
                row.againstRequest
                    ? Icons.assignment_outlined
                    : Icons.local_shipping_outlined,
                blue: row.againstRequest),
            gap,
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  DocumentText(row.transferNo,
                      bold: true, size: DocumentUi.title),
                  DocumentText(date, color: muted, size: DocumentUi.label),
                ])),
            const Icon(Icons.chevron_right_rounded, color: muted),
          ]),
          space,
          _TransferPath(from: row.fromLocationName, to: row.toLocationName),
          space,
          Wrap(
              spacing: DocumentUi.sm,
              runSpacing: DocumentUi.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (row.status == 'DRAFT')
                  DocumentBadge(status,
                      fg: DocumentUi.amber, bg: DocumentUi.amberBg)
                else if (row.status == 'APPROVED')
                  DocumentBadge(status)
                else
                  DocumentBadge(status, fg: muted, bg: DocumentUi.faint),
                if (pending) const PendingSyncBadge.static(isPending: true),
                DocumentText(row.againstRequest ? 'Against request' : 'Direct',
                    size: DocumentUi.label, color: muted),
              ])
        ]),
        tap: open);
  }
}

class _TransferPath extends StatelessWidget {
  const _TransferPath({required this.from, required this.to});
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
