part of 'sales_invoice_list_screen.dart';

extension _PhoneFilters on _SalesInvoiceListScreenState {
  Future<void> _chooseType() async {
    final choice = await drawer<String>(
        context,
        'Sale type',
        (c) => Column(mainAxisSize: MainAxisSize.min, children: [
              for (final t in ['ALL', 'CASH', 'CREDIT'])
                DocumentChoice(
                    t == 'ALL'
                        ? Icons.list
                        : t == 'CASH'
                            ? Icons.payments_outlined
                            : Icons.credit_card,
                    t == 'ALL'
                        ? 'All types'
                        : t == 'CASH'
                            ? 'Cash'
                            : 'Credit',
                    () => Navigator.pop(c, t))
            ]));
    if (!mounted || choice == null) return;
    _filterSaleType = choice == 'ALL' ? null : choice;
    await _load();
  }

  void _clearFilters() {
    _filterSaleType = null;
    _filterStatus = null;
    _searchCtrl.clear();
    _load();
  }

  void _changeStatus(String? value) {
    _filterStatus = value;
    _load();
  }
}

abstract final class _PhoneList {
  static MobileDocumentList fromList(_SalesInvoiceListScreenState page,
      List<SalesInvoiceHeader> rows, String format) {
    final type = page._filterSaleType;
    final filtered = type != null ||
        page._filterStatus != null ||
        page._searchText.isNotEmpty;
    final count = page._rows.length;
    final label = type == null
        ? 'All types'
        : type == 'CASH'
            ? 'Cash'
            : 'Credit';
    final prefix = page._searchText.isEmpty ? '' : '${rows.length} of ';
    return MobileDocumentList(newKey: const Key('new_invoice'),newLabel: 'New invoice',
        search: DocumentSearch(searchKey: const Key('invoice_search'),hint: 'Invoice no. or customer',filterLabel: 'Filter sale type',
            search: page._searchCtrl,
            filtered: type != null,
            filter: page._chooseType),
        tabs: DocumentStatusTabs(labels: const {null:'All','APPROVED':'Approved','DRAFT':'Draft','CANCELLED':'Cancelled'},
            current: page._filterStatus,
            change: page._loading ? null : page._changeStatus),
        create: page.canAdd ? page._openNew : null,
        content: page._loading
            ? const DocumentLoading()
            : page._error != null
                ? DocumentLoadProblem(page._error!, page._load)
                : DocumentResults<SalesInvoiceHeader>(empty: 'No invoices found',emptyIcon: Icons.receipt_long_outlined,
                    rows: rows,
                    summary:
                        "$prefix$count ${count == 1 ? 'invoice' : 'invoices'} · $label",
                    clear: filtered ? page._clearFilters : null,
                    refresh: page._load,
                    item: (row) => _ResultCard(
                        row: row,
                        amount:
                            '${row.currencyId} ${AppNumberFormat.amount(row.grandTotal, format)}',
                        date: page._displayDate(row.invoiceDate),
                        pending: page._pendingIds.contains(row.invoiceNo),
                        delivery: page._deliveryStatusByInvoice[row.invoiceNo],
                        status: page._statusLabel(row.status),
                        tap: () => page._openEdit(row))));
  }

}

class _ResultCard extends StatelessWidget {
  const _ResultCard(
      {required this.row,
      required this.amount,
      required this.date,
      required this.pending,
      required this.delivery,
      required this.status,
      required this.tap});
  final SalesInvoiceHeader row;
  final String amount, date, status;
  final bool pending;
  final String? delivery;
  final VoidCallback tap;
  @override
  Widget build(BuildContext context) {
    final credit = row.saleType == 'CREDIT';
    final party = !credit && row.partyName.isNotEmpty
        ? row.partyName
        : row.customerName.isNotEmpty
            ? row.customerName
            : row.partyName;
    return DocumentPanel(
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          DocumentMark(credit ? Icons.person_outline : Icons.payments_outlined,
              blue: credit),
          gap,
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                DocumentAmountRow(
                    DocumentText(party.isEmpty ? '—' : party,
                        bold: true, lines: 2),
                    amount),
                const SizedBox(height: DocumentUi.xs),
                DocumentText(
                    "${row.invoiceNo}  ·  ${credit ? 'Credit' : 'Cash'}  ·  $date",
                    size: DocumentUi.label,
                    color: muted,
                    lines: 2),
                const SizedBox(height: DocumentUi.sm),
                Wrap(spacing: DocumentUi.xs, runSpacing: DocumentUi.xs, children: [
                  if (row.status == 'APPROVED')
                    DocumentBadge(status)
                  else if (row.status == 'DRAFT')
                    DocumentBadge(status, bg: DocumentUi.amberBg, fg: DocumentUi.amber)
                  else
                    DocumentBadge(status,
                        bg: DocumentUi.warningBg, fg: DocumentUi.warning),
                  if (pending) const PendingSyncBadge.static(isPending: true),
                  if (delivery != null)
                    DocumentBadge(
                        delivery == 'DELIVERED'
                            ? 'Delivered'
                            : delivery == 'PARTIALLY_DELIVERED'
                                ? 'Partially delivered'
                                : 'Pending delivery',
                        fg: muted,
                        bg: DocumentUi.faint),
                ]),
              ])),
        ]),
        tap: tap);
  }
}
