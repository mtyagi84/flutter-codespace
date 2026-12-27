part of 'sales_invoice_list_screen.dart';

extension _PhoneFilters on _SalesInvoiceListScreenState {
  Future<void> _chooseType() async {
    final choice = await drawer<String>(
        context,
        'Sale type',
        (c) => Column(mainAxisSize: MainAxisSize.min, children: [
              for (final t in ['ALL', 'CASH', 'CREDIT'])
                SalesChoice(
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

class _PhoneList extends StatelessWidget {
  const _PhoneList(
      {required this.search,
      required this.tabs,
      required this.content,
      required this.create});
  final Widget search, tabs, content;
  final VoidCallback? create;

  factory _PhoneList.fromList(_SalesInvoiceListScreenState page,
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
    return _PhoneList(
        search: _InvoiceSearch(
            search: page._searchCtrl,
            filtered: type != null,
            filter: page._chooseType),
        tabs: _StatusTabs(
            current: page._filterStatus,
            change: page._loading ? null : page._changeStatus),
        create: page.canAdd ? page._openNew : null,
        content: page._loading
            ? const SalesLoading()
            : page._error != null
                ? SalesLoadProblem(page._error!, page._load)
                : _InvoiceResults(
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

  @override
  Widget build(BuildContext context) => ColoredBox(
      color: SalesUi.canvas,
      child: SafeArea(
          top: false,
          bottom: false,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(child: LayoutBuilder(builder: (context, box) {
              // A landscape keyboard can leave less than two rows. Let the
              // header scroll in that space while keeping the input mounted.
              final headerHeight = box.maxHeight >= SalesUi.target * 4
                  ? box.maxHeight - SalesUi.target
                  : box.maxHeight * 2 / 3;
              return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: headerHeight),
                      child: SingleChildScrollView(
                        primary: false,
                        child: Column(children: [search, tabs]),
                      ),
                    ),
                    Expanded(child: content),
                  ]);
            })),
            if (create != null)
              SalesBottom(SalesAction('New invoice', create,
                  icon: Icons.add, key: const Key('new_invoice')))
          ])));
}

class _InvoiceSearch extends StatelessWidget {
  const _InvoiceSearch(
      {required this.search, required this.filtered, required this.filter});
  final TextEditingController search;
  final bool filtered;
  final VoidCallback filter;
  @override
  Widget build(BuildContext context) => ColoredBox(
      color: pine,
      child: Padding(
          padding: SalesUi.inset.copyWith(top: SalesUi.sm, bottom: SalesUi.md),
          child: Row(children: [
            Expanded(
                child: TextField(
                    key: const Key('invoice_search'),
                    controller: search,
                    style: Theme.of(context)
                        .textTheme
                        .bodyMedium
                        ?.copyWith(color: ink),
                    decoration: InputDecoration(
                        fillColor: Colors.white,
                        filled: true,
                        border: SalesUi.input,
                        enabledBorder: SalesUi.input,
                        hintText: 'Invoice no. or customer',
                        prefixIcon: const Icon(Icons.search, color: muted),
                        contentPadding:
                            const EdgeInsets.symmetric(vertical: SalesUi.md),
                        suffixIcon: search.text.isEmpty
                            ? null
                            : IconButton(
                                tooltip: 'Clear search',
                                onPressed: search.clear,
                                icon: const Icon(Icons.close,
                                    size: SalesUi.icon))))),
            gap,
            IconButton.filled(
                tooltip: 'Filter sale type',
                onPressed: filter,
                icon: const Icon(Icons.tune),
                style: IconButton.styleFrom(
                    minimumSize: const Size.square(SalesUi.target),
                    backgroundColor: filtered ? lime : SalesUi.filter,
                    foregroundColor: filtered ? pine : Colors.white,
                    shape: SalesUi.fieldShape))
          ])));
}

class _StatusTabs extends StatelessWidget {
  const _StatusTabs({required this.current, required this.change});
  final String? current;
  final ValueChanged<String?>? change;
  static const labels = <String?, String>{
    null: 'All',
    'APPROVED': 'Approved',
    'DRAFT': 'Draft',
    'CANCELLED': 'Cancelled'
  };
  @override
  Widget build(BuildContext context) => Material(
      color: Colors.white,
      child: Row(children: [
        for (final status in labels.keys)
          Expanded(
              flex: status == null
                  ? 6
                  : status == 'DRAFT'
                      ? 8
                      : 12,
              child: Semantics(
                  selected: current == status,
                  button: true,
                  child: InkWell(
                      onTap: change == null ? null : () => change!(status),
                      child: AnimatedContainer(
                          duration: SalesUi.transition,
                          alignment: Alignment.center,
                          height: SalesUi.target,
                          decoration: BoxDecoration(
                              border: Border(
                                  bottom: BorderSide(
                                      color: current == status
                                          ? green
                                          : Colors.transparent,
                                      width: 2))),
                          child: SalesText(labels[status]!,
                              bold: status == current,
                              size: SalesUi.label,
                              lines: 1,
                              color: current == status ? green : muted))))),
      ]));
}

class _InvoiceResults extends StatelessWidget {
  const _InvoiceResults(
      {required this.rows,
      required this.summary,
      required this.clear,
      required this.refresh,
      required this.item});
  final List<SalesInvoiceHeader> rows;
  final String summary;
  final VoidCallback? clear;
  final Future<void> Function() refresh;
  final Widget Function(SalesInvoiceHeader) item;
  @override
  Widget build(BuildContext context) => RefreshIndicator(
      onRefresh: refresh,
      color: green,
      child: ListView.builder(
          padding: SalesUi.inset,
          physics: const AlwaysScrollableScrollPhysics(),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          itemCount: rows.isEmpty ? 2 : rows.length + 1,
          itemBuilder: (c, i) {
            if (i == 0) {
              return Row(children: [
                Expanded(
                    child: SalesText(summary,
                        color: muted, size: SalesUi.label, lines: 2)),
                if (clear != null)
                  TextButton(onPressed: clear, child: const Text('Clear all')),
                IconButton(
                    tooltip: 'Refresh',
                    onPressed: refresh,
                    icon: const Icon(Icons.refresh,
                        color: green, size: SalesUi.icon))
              ]);
            }
            if (rows.isEmpty) {
              return const Padding(
                  padding: EdgeInsets.all(SalesUi.xl),
                  child: Column(children: [
                    SalesMark(Icons.receipt_long_outlined),
                    space,
                    SalesText('No invoices found',
                        bold: true, align: TextAlign.center)
                  ]));
            }
            return Padding(
                padding: const EdgeInsets.only(bottom: SalesUi.sm),
                child: item(rows[i - 1]));
          }));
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
    return SalesPanel(
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SalesMark(credit ? Icons.person_outline : Icons.payments_outlined,
              blue: credit),
          gap,
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                SalesAmountRow(
                    SalesText(party.isEmpty ? '—' : party,
                        bold: true, lines: 2),
                    amount),
                const SizedBox(height: SalesUi.xs),
                SalesText(
                    "${row.invoiceNo}  ·  ${credit ? 'Credit' : 'Cash'}  ·  $date",
                    size: SalesUi.label,
                    color: muted,
                    lines: 2),
                const SizedBox(height: SalesUi.sm),
                Wrap(spacing: SalesUi.xs, runSpacing: SalesUi.xs, children: [
                  if (row.status == 'APPROVED')
                    SalesBadge(status)
                  else if (row.status == 'DRAFT')
                    SalesBadge(status, bg: SalesUi.amberBg, fg: SalesUi.amber)
                  else
                    SalesBadge(status,
                        bg: SalesUi.warningBg, fg: SalesUi.warning),
                  if (pending) const PendingSyncBadge.static(isPending: true),
                  if (delivery != null)
                    SalesBadge(
                        delivery == 'DELIVERED'
                            ? 'Delivered'
                            : delivery == 'PARTIALLY_DELIVERED'
                                ? 'Partially delivered'
                                : 'Pending delivery',
                        fg: muted,
                        bg: SalesUi.faint),
                ]),
              ])),
        ]),
        tap: tap);
  }
}
