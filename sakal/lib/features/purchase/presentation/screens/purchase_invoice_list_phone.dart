part of 'purchase_invoice_list_screen.dart';

class _BillList extends StatelessWidget {
  const _BillList({required this.page, required this.rows, required this.format, required this.offline});
  final _PurchaseInvoiceListScreenState page;
  final List<PurchaseInvoiceModel> rows;
  final String format;
  final bool offline;

  @override
  Widget build(BuildContext context) {
    final count = page._invoices.length;
    final prefix = page._searchText.isEmpty ? '' : '${rows.length} of ';
    final filtered = page._filterStatus != null || page._searchText.isNotEmpty;
    return DocumentWorkspace(
        child: MobileDocumentList(
      search: DocumentSearch(
        searchKey: const Key('bill_search'),
        hint: 'Bill no., supplier invoice or supplier',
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
      newKey: const Key('new_bill'),
      newLabel: 'New purchase bill',
      // A bill checks GRN billing status live, so it is never started offline.
      create: page.canAdd && !offline ? page._openNew : null,
      content: page._loading
          ? const DocumentLoading()
          : page._error != null
              ? DocumentLoadProblem(
                  'Couldn’t load purchase bills. Check your connection and try again.', page._load)
              : DocumentResults<PurchaseInvoiceModel>(
                  rows: rows,
                  summary: "$prefix$count ${count == 1 ? 'bill' : 'bills'} loaded",
                  empty: filtered ? 'No matching bills' : 'No purchase bills yet',
                  emptyIcon: Icons.receipt_long_outlined,
                  refresh: page._load,
                  clear: !filtered
                      ? null
                      : () {
                          page._searchCtrl.clear();
                          page._filterStatus = null;
                          page._load();
                        },
                  item: (row) => _BillCard(
                    row: row,
                    date: page._displayDate(row.invoiceDate),
                    amount: "${row.invoiceCurrencyCode ?? ''} ${AppNumberFormat.amount(row.invoiceTotal, format)}"
                        .trim(),
                    status: page._statusLabel(row.status),
                    open: () => page._openEdit(row),
                  ),
                ),
    ));
  }
}

class _BillCard extends StatelessWidget {
  const _BillCard(
      {required this.row, required this.date, required this.amount, required this.status, required this.open});
  final PurchaseInvoiceModel row;
  final String date, amount, status;
  final VoidCallback open;

  @override
  Widget build(BuildContext context) {
    final code = row.supplierCode;
    final supplier = row.supplierName ?? code ?? 'Supplier unavailable';
    return DocumentPanel(
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const DocumentMark(Icons.receipt_long_outlined),
          gap,
          Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            DocumentText(supplier, bold: true, lines: 2, size: DocumentUi.title),
            const SizedBox(height: DocumentUi.xs),
            DocumentText('${row.invoiceNo}  ·  $date', color: muted, size: DocumentUi.label),
            DocumentText('Supplier invoice ${row.supplierInvoiceNo}', color: muted, size: DocumentUi.label),
          ])),
          const Icon(Icons.chevron_right_rounded, color: muted),
        ]),
        space,
        DocumentAmountRow(
            row.status == 'APPROVED'
                ? DocumentBadge(status)
                : DocumentBadge(status, fg: DocumentUi.amber, bg: DocumentUi.amberBg),
            amount,
            size: DocumentUi.title),
      ]),
      tap: open,
    );
  }
}
