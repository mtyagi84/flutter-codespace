part of 'sales_delivery_list_screen.dart';

class _DeliveryList extends StatelessWidget {
  const _DeliveryList(this.page);
  final _SalesDeliveryListScreenState page;
  @override
  Widget build(BuildContext context) {
    final query = page._searchText;
    final rows = query.isEmpty
        ? page._deliveries
        : page._deliveries
            .where((delivery) => [
                  delivery.deliveryNo,
                  delivery.invoiceNo,
                  delivery.customerCode,
                  delivery.customerName,
                  delivery.locationName
                ].any((s) => s?.toLowerCase().contains(query) == true))
            .toList();
    final filtered = query.isNotEmpty || page._filterStatus != null;
    return DocumentWorkspace(
        child: MobileDocumentList(
      newLabel: 'New delivery',
      newKey: const Key('new_delivery'),
      create: page.canAdd ? page._openNew : null,
      search: DocumentSearch(
          searchKey: const Key('delivery_search'),
          search: page._searchCtrl,
          hint: 'Delivery, invoice or customer'),
      tabs: DocumentStatusTabs(
          current: page._filterStatus,
          change: page._changeStatus,
          labels: const {null: 'All', 'DRAFT': 'Draft', 'APPROVED': 'Approved'}),
      content: page._loading
          ? const DocumentLoading()
          : page._error != null
              ? DocumentLoadProblem(
                  'Couldn’t load deliveries. Check your connection and try again.', page._load)
              : DocumentResults<SalesDeliveryHeader>(
                  rows: rows,
                  refresh: page._load,
                  summary: '${rows.length} ${rows.length == 1 ? 'delivery' : 'deliveries'} loaded',
                  empty: filtered ? 'No matching deliveries' : 'No sales deliveries yet',
                  emptyIcon: Icons.local_shipping_outlined,
                  clear: filtered ? () => page._changeStatus(null, clear: true) : null,
                  item: (r) => _DeliveryListCard(r, page),
                ),
    ));
  }
}

class _DeliveryListCard extends StatelessWidget {
  const _DeliveryListCard(this.row, this.page);
  final SalesDeliveryHeader row;
  final _SalesDeliveryListScreenState page;
  @override
  Widget build(BuildContext context) {
    final draft = row.status == 'DRAFT';
    return DocumentPanel(
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          DocumentMark(Icons.local_shipping_outlined, blue: draft),
          gap,
          Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            DocumentText(row.customerName ?? '—', bold: true, size: DocumentUi.title),
            DocumentText('${row.deliveryNo} · ${page._displayDate(row.deliveryDate)}',
                color: muted, size: DocumentUi.label),
            const SizedBox(height: DocumentUi.xs),
            OverflowBar(
                alignment: MainAxisAlignment.spaceBetween,
                overflowAlignment: OverflowBarAlignment.end,
                spacing: DocumentUi.sm,
                overflowSpacing: DocumentUi.xs,
                children: [
                  DocumentText('Invoice · ${row.invoiceNo ?? '—'}', size: DocumentUi.label),
                  DocumentBadge(page._statusLabel(row.status),
                      bg: draft ? DocumentUi.amberBg : mint, fg: draft ? DocumentUi.amber : green),
                ]),
            Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (row.locationName?.isNotEmpty == true)
                    DocumentText(row.locationName!, color: muted, size: DocumentUi.label),
                  if (page._pendingIds.contains(row.deliveryNo))
                    const PendingSyncBadge.static(isPending: true),
                ]),
          ])),
        ]),
        tap: () => page._openEdit(row));
  }
}
