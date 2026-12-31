part of 'purchase_order_list_screen.dart';

class _OrderList extends StatelessWidget {
  const _OrderList({required this.page, required this.rows, required this.format});
  final _PurchaseOrderListScreenState page;
  final List<PurchaseOrderModel> rows;
  final String format;

  @override
  Widget build(BuildContext context) {
    final count = page._orders.length;
    final prefix = page._searchText.isEmpty ? '' : '${rows.length} of ';
    final filtered = page._filterStatus != null || page._searchText.isNotEmpty;
    return DocumentWorkspace(
        child: MobileDocumentList(
      search: DocumentSearch(
        searchKey: const Key('po_search'),
        hint: 'Order no. or supplier',
        search: page._searchCtrl,
      ),
      tabs: DocumentStatusTabs(
        current: page._filterStatus,
        labels: const {
          null: 'All',
          'DRAFT': 'Draft',
          'APPROVED': 'Approved',
          'PARTIALLY_RECEIVED': 'Partial',
          'CLOSED': 'Closed',
          'CANCELLED': 'Cancelled',
        },
        change: page._loading
            ? null
            : (value) {
                page._filterStatus = value;
                page._load();
              },
      ),
      newKey: const Key('new_po'),
      newLabel: 'New purchase order',
      create: page.canAdd ? page._openNew : null,
      content: page._loading
          ? const DocumentLoading()
          : page._error != null
              ? DocumentLoadProblem(
                  'Couldn’t load purchase orders. Check your connection and try again.', page._load)
              : DocumentResults<PurchaseOrderModel>(
                  rows: rows,
                  summary: "$prefix$count ${count == 1 ? 'order' : 'orders'} loaded",
                  empty: filtered ? 'No matching orders' : 'No purchase orders yet',
                  emptyIcon: Icons.shopping_cart_outlined,
                  refresh: page._load,
                  clear: !filtered
                      ? null
                      : () {
                          page._searchCtrl.clear();
                          page._filterStatus = null;
                          page._load();
                        },
                  item: (row) => _OrderCard(
                    row: row,
                    date: page._displayDate(row.orderDate),
                    amount: "${row.poCurrencyCode ?? ''} ${AppNumberFormat.amount(row.grandTotal, format)}"
                        .trim(),
                    status: page._statusLabel(row.status),
                    pending: page._pendingIds.contains(row.orderNo),
                    open: () => page._openEdit(row),
                  ),
                ),
    ));
  }
}

class _OrderCard extends StatelessWidget {
  const _OrderCard(
      {required this.row,
      required this.date,
      required this.amount,
      required this.status,
      required this.pending,
      required this.open});
  final PurchaseOrderModel row;
  final String date, amount, status;
  final bool pending;
  final VoidCallback open;

  @override
  Widget build(BuildContext context) {
    final code = row.supplierCode;
    final supplier = row.supplierName ?? code ?? 'Supplier unavailable';
    final import = row.poType == 'IMPORT';
    return DocumentPanel(
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          DocumentMark(Icons.shopping_cart_outlined, blue: import),
          gap,
          Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            DocumentText(supplier, bold: true, lines: 2, size: DocumentUi.title),
            const SizedBox(height: DocumentUi.xs),
            DocumentText('${row.orderNo}  ·  $date', color: muted, size: DocumentUi.label),
            DocumentText(
                [if (code != null && code != supplier) code, import ? 'Import' : 'Local'].join('  ·  '),
                color: muted,
                size: DocumentUi.label),
          ])),
          const Icon(Icons.chevron_right_rounded, color: muted),
        ]),
        space,
        DocumentAmountRow(
            Wrap(spacing: DocumentUi.sm, runSpacing: DocumentUi.xs, children: [
              switch (row.status) {
                'DRAFT' || 'PARTIALLY_RECEIVED' =>
                  DocumentBadge(status, fg: DocumentUi.amber, bg: DocumentUi.amberBg),
                'APPROVED' => DocumentBadge(status),
                'CANCELLED' => DocumentBadge(status, fg: DocumentUi.warning, bg: DocumentUi.warningBg),
                _ => DocumentBadge(status, fg: muted, bg: DocumentUi.faint),
              },
              if (pending) const PendingSyncBadge.static(isPending: true),
            ]),
            amount,
            size: DocumentUi.title),
      ]),
      tap: open,
    );
  }
}
