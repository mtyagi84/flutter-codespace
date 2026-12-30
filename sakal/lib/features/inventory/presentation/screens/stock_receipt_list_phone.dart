part of 'stock_receipt_list_screen.dart';

const _receiptTabs = <String?, String>{
  null: 'All',
  'DRAFT': 'Draft',
  'APPROVED': 'Approved',
};

class _ReceiptList extends StatelessWidget {
  const _ReceiptList({required this.page, required this.rows});
  final _StockReceiptListScreenState page;
  final List<StockReceiptHeader> rows;

  @override
  Widget build(BuildContext context) {
    final count = page._rows.length;
    final filtered = page._filterStatus != null || page._searchText.isNotEmpty;
    final prefix = page._searchText.isEmpty ? '' : '${rows.length} of ';
    return DocumentWorkspace(
        child: MobileDocumentList(
      search: DocumentSearch(
          searchKey: const Key('receipt_search'),
          hint: 'Receipt, transfer or location',
          search: page._searchCtrl),
      tabs: DocumentStatusTabs(
          current: page._filterStatus,
          labels: _receiptTabs,
          change: page._loading
              ? null
              : (status) {
                  page._filterStatus = status;
                  page._load();
                }),
      newLabel: 'New receipt',
      newKey: const Key('new_receipt'),
      create: page.canAdd ? page._openNew : null,
      content: page._loading
          ? const DocumentLoading()
          : page._error != null
              ? DocumentLoadProblem(
                  'Couldn’t load receipts. Check your connection and try again.',
                  page._load)
              : DocumentResults<StockReceiptHeader>(
                  rows: rows,
                  summary:
                      "$prefix$count ${count == 1 ? 'receipt' : 'receipts'} loaded",
                  empty: filtered
                      ? 'No matching receipts'
                      : 'No stock receipts yet',
                  emptyIcon: Icons.move_to_inbox_outlined,
                  refresh: page._load,
                  clear: !filtered
                      ? null
                      : () {
                          page._searchCtrl.clear();
                          page._filterStatus = null;
                          page._load();
                        },
                  item: (row) => _ReceiptCard(
                      row: row,
                      date: page._displayDate(row.receiptDate),
                      pending: page._pendingIds.contains(row.receiptNo),
                      open: () => page._openEdit(row)),
                ),
    ));
  }
}

class _ReceiptCard extends StatelessWidget {
  const _ReceiptCard(
      {required this.row,
      required this.date,
      required this.pending,
      required this.open});
  final StockReceiptHeader row;
  final String date;
  final bool pending;
  final VoidCallback open;
  @override
  Widget build(BuildContext context) {
    final status = _receiptTabs[row.status] ?? row.status;
    return DocumentPanel(
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const DocumentMark(Icons.move_to_inbox_outlined),
            gap,
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  DocumentText(row.receiptNo,
                      bold: true, size: DocumentUi.title),
                  DocumentText(date, color: muted, size: DocumentUi.label),
                ])),
            const Icon(Icons.chevron_right_rounded, color: muted),
          ]),
          space,
          _ReceiptPath(from: row.fromLocationName, to: row.toLocationName),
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
                if (row.sourceTransferNo != null)
                  DocumentText('From ${row.sourceTransferNo}',
                      size: DocumentUi.label, color: muted),
              ])
        ]),
        tap: open);
  }
}

class _ReceiptPath extends StatelessWidget {
  const _ReceiptPath({required this.from, required this.to});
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
