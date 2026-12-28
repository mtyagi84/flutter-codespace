part of 'grn_list_screen.dart';

class _ReceiptList extends StatelessWidget {
  const _ReceiptList({required this.page, required this.rows, required this.format});
  final _GrnListScreenState page;
  final List<GrnModel> rows;
  final String format;

  @override
  Widget build(BuildContext context) {
    final count = page._grns.length;
    final prefix = page._searchText.isEmpty ? '' : '${rows.length} of ';
    final filtered = page._filterStatus != null || page._searchText.isNotEmpty;
    return DocumentWorkspace(
        child: MobileDocumentList(
      search: DocumentSearch(
        searchKey: const Key('grn_search'),
        hint: 'GRN no. or supplier',
        search: page._searchCtrl,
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
      newKey: const Key('new_grn'),
      newLabel: 'New goods receipt',
      create: page.canAdd ? page._openNew : null,
      content: page._loading
          ? const DocumentLoading()
          : page._error != null
              ? DocumentLoadProblem(
                  'Couldn’t load goods receipts. Check your connection and try again.', page._load)
              : DocumentResults<GrnModel>(
                  rows: rows,
                  summary: "$prefix$count ${count == 1 ? 'receipt' : 'receipts'} loaded",
                  empty: filtered ? 'No matching receipts' : 'No goods receipts yet',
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
                    date: page._displayDate(row.grnDate),
                    amount: "${row.grnCurrencyCode ?? ''} ${AppNumberFormat.amount(row.grandTotal, format)}"
                        .trim(),
                    status: page._statusLabel(row.status),
                    pending: page._pendingIds.contains(row.grnNo),
                    open: () => page._openEdit(row),
                  ),
                ),
    ));
  }
}

class _ReceiptCard extends StatelessWidget {
  const _ReceiptCard(
      {required this.row,
      required this.date,
      required this.amount,
      required this.status,
      required this.pending,
      required this.open});
  final GrnModel row;
  final String date, amount, status;
  final bool pending;
  final VoidCallback open;

  @override
  Widget build(BuildContext context) {
    final code = row.supplierCode;
    final order = row.receiptMode == 'AGAINST_PO';
    final supplier = row.supplierName ?? code ?? 'Supplier unavailable';
    return DocumentPanel(
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          DocumentMark(order ? Icons.shopping_cart_outlined : Icons.move_to_inbox_outlined, blue: order),
          gap,
          Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            DocumentText(supplier, bold: true, lines: 2, size: DocumentUi.title),
            const SizedBox(height: DocumentUi.xs),
            DocumentText('${row.grnNo}  ·  $date', color: muted, size: DocumentUi.label),
            DocumentText(
                [if (code != null && code != supplier) code, order ? 'Against PO' : 'Direct'].join('  ·  '),
                color: muted,
                size: DocumentUi.label),
          ])),
          const Icon(Icons.chevron_right_rounded, color: muted),
        ]),
        space,
        DocumentAmountRow(
            Wrap(spacing: DocumentUi.sm, runSpacing: DocumentUi.xs, children: [
              if (row.status == 'DRAFT')
                DocumentBadge(status, fg: DocumentUi.amber, bg: DocumentUi.amberBg)
              else if (row.status == 'APPROVED')
                DocumentBadge(status)
              else
                DocumentBadge(status, fg: muted, bg: DocumentUi.faint),
              if (pending) const PendingSyncBadge.static(isPending: true),
            ]),
            amount,
            size: DocumentUi.title),
      ]),
      tap: open,
    );
  }
}
