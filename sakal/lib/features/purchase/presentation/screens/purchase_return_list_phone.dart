part of 'purchase_return_list_screen.dart';

class _ReturnList extends StatelessWidget {
  const _ReturnList({required this.page, required this.rows, required this.format, required this.offline});
  final _PurchaseReturnListScreenState page;
  final List<PurchaseReturnModel> rows;
  final String format;
  final bool offline;

  @override
  Widget build(BuildContext context) {
    final count = page._returns.length;
    final prefix = page._searchText.isEmpty ? '' : '${rows.length} of ';
    final filtered = page._filterStatus != null || page._searchText.isNotEmpty;
    return DocumentWorkspace(
        child: MobileDocumentList(
      search: DocumentSearch(
        searchKey: const Key('return_search'),
        hint: 'Return no., supplier or reason',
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
      newKey: const Key('new_return'),
      newLabel: 'New purchase return',
      // A return reads the goods receipts live, so it is not started offline.
      create: page.canAdd && !offline ? page._openNew : null,
      content: page._loading
          ? const DocumentLoading()
          : page._error != null
              ? DocumentLoadProblem(
                  'Couldn’t load purchase returns. Check your connection and try again.', page._load)
              : DocumentResults<PurchaseReturnModel>(
                  rows: rows,
                  summary: "$prefix$count ${count == 1 ? 'return' : 'returns'} loaded",
                  empty: filtered ? 'No matching returns' : 'No purchase returns yet',
                  emptyIcon: Icons.assignment_return_outlined,
                  refresh: page._load,
                  clear: !filtered
                      ? null
                      : () {
                          page._searchCtrl.clear();
                          page._filterStatus = null;
                          page._load();
                        },
                  item: (row) => _ReturnCard(
                    row: row,
                    date: page._displayDate(row.returnDate),
                    amount: "${row.returnCurrencyCode ?? ''} ${AppNumberFormat.amount(row.returnTotal, format)}"
                        .trim(),
                    status: page._statusLabel(row.status),
                    pending: page._pendingIds.contains(row.returnNo),
                    open: () => page._openEdit(row),
                  ),
                ),
    ));
  }
}

class _ReturnCard extends StatelessWidget {
  const _ReturnCard(
      {required this.row,
      required this.date,
      required this.amount,
      required this.status,
      required this.pending,
      required this.open});
  final PurchaseReturnModel row;
  final String date, amount, status;
  final bool pending;
  final VoidCallback open;

  @override
  Widget build(BuildContext context) {
    final code = row.supplierCode;
    final supplier = row.supplierName ?? code ?? 'Supplier unavailable';
    final reason = row.reason ?? '';
    return DocumentPanel(
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const DocumentMark(Icons.assignment_return_outlined),
          gap,
          Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            DocumentText(supplier, bold: true, lines: 2, size: DocumentUi.title),
            const SizedBox(height: DocumentUi.xs),
            DocumentText('${row.returnNo}  ·  $date', color: muted, size: DocumentUi.label),
            if (reason.isNotEmpty) DocumentText(reason, color: muted, size: DocumentUi.label, lines: 2),
          ])),
          const Icon(Icons.chevron_right_rounded, color: muted),
        ]),
        space,
        DocumentAmountRow(
            Wrap(spacing: DocumentUi.sm, runSpacing: DocumentUi.xs, children: [
              row.status == 'APPROVED'
                  ? DocumentBadge(status)
                  : DocumentBadge(status, fg: DocumentUi.amber, bg: DocumentUi.amberBg),
              if (pending) const PendingSyncBadge.static(isPending: true),
            ]),
            amount,
            size: DocumentUi.title),
      ]),
      tap: open,
    );
  }
}
