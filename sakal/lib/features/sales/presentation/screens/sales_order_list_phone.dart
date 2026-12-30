part of 'sales_order_list_screen.dart';

const _modes = <String, String>{
  'ALL': 'All modes',
  'DIRECT': 'Direct',
  'AGAINST_QUOTATION': 'Against quotation'
};

extension _OrderListActions on _SalesOrderListScreenState {
  Future<String?> _newOrderMode() {
    final online = ref.read(sessionProvider)?.offlineMode == false;
    return drawer<String>(
        context,
        'New sales order',
        (c) => Column(mainAxisSize: MainAxisSize.min, children: [
              DocumentChoice(Icons.edit_note, 'Direct order', () => Navigator.pop(c, 'DIRECT')),
              if (online)
                DocumentChoice(Icons.request_quote_outlined, 'Against quotation',
                    () => Navigator.pop(c, 'AGAINST_QUOTATION'))
              else
                const DocumentNote('Connect to the internet to convert a quotation.'),
            ]));
  }

  Future<Map<String, dynamic>?> _chooseQuotation(List<Map<String, dynamic>> rows,
      {required bool failed}) async {
    if (failed || rows.isEmpty) {
      await showDialog<bool>(
          context: context,
          builder: (_) => DocumentProblemDialog(
              title: failed ? 'Couldn’t load quotations' : 'No quotations available',
              message: failed
                  ? 'Check your connection and try again.'
                  : 'Check that a quotation is approved, still valid and has quantity remaining.'));
      return null;
    }
    return DocumentPicker<Map<String, dynamic>>(
        rows: rows,
        title: 'Choose quotation',
        label: (q) => q['quotation_no'] as String,
        detail: (q) {
          final name = q['customer_type'] == 'PROSPECT'
              ? '${q['party_name'] ?? ''} (prospect)'
              : q['customer']?['account_name'] ?? '';
          return [
            name,
            if (q['valid_until_date'] != null) 'Valid until ${_displayDate(q['valid_until_date'] as String)}',
            if (q['status'] != null) (q['status'] as String).replaceAll('_', ' ').toLowerCase()
          ].join(' · ');
        }).pick(context);
  }

  Future<void> _chooseModeFilter() async {
    final choice = await drawer<String>(
        context,
        'Order mode',
        (c) => Column(mainAxisSize: MainAxisSize.min, children: [
              for (final m in _modes.entries)
                DocumentChoice(m.key == (_filterMode ?? 'ALL') ? Icons.check_circle : Icons.circle_outlined,
                    m.value, () => Navigator.pop(c, m.key)),
            ]));
    if (!mounted || choice == null) return;
    _filterMode = choice == 'ALL' ? null : choice;
    await _load();
  }

  void _resetFilters() {
    _filterStatus = null;
    _filterMode = null;
    _searchCtrl.clear();
    _load();
  }
}

class _OrdersPhone extends StatelessWidget {
  const _OrdersPhone(this.page, this.rows, this.format);
  final _SalesOrderListScreenState page;
  final List<SalesOrderHeader> rows;
  final String format;
  @override
  Widget build(BuildContext context) {
    final total = page._rows.length;
    final mode = page._filterMode;
    final search = page._searchText.isNotEmpty;
    final filter = mode != null || page._filterStatus != null || search;
    final count = search ? '${rows.length} of $total' : '$total';
    return DocumentWorkspace(
        child: MobileDocumentList(
      newLabel: 'New order',
      newKey: const Key('new_order'),
      create: page.canAdd && !page._choosing ? page._openNew : null,
      search: DocumentSearch(
          searchKey: const Key('order_search'),
          search: page._searchCtrl,
          hint: 'Order, customer or PO',
          filtered: mode != null,
          filter: page._chooseModeFilter,
          filterLabel: 'Filter order mode'),
      tabs: _OrderStatuses(page),
      content: page._loading || page._choosing
          ? const DocumentLoading()
          : page._error != null
              ? DocumentLoadProblem(
                  'Couldn’t load sales orders. Check your connection and try again.', page._load)
              : DocumentResults<SalesOrderHeader>(
                  rows: rows,
                  refresh: page._load,
                  clear: filter ? page._resetFilters : null,
                  summary: "$count ${total == 1 ? 'order' : 'orders'} loaded · ${_modes[mode ?? 'ALL']}",
                  empty: filter ? 'No matching orders' : 'No sales orders yet',
                  emptyIcon: Icons.assignment_outlined,
                  item: (row) => _OrderCard(
                      row,
                      format,
                      page._displayDate(row.orderDate),
                      page._statusLabel(row.status),
                      page._pendingIds.contains(row.orderNo),
                      () => page._openEdit(row))),
    ));
  }
}

class _OrderStatuses extends StatelessWidget {
  const _OrderStatuses(this.page);
  final _SalesOrderListScreenState page;
  @override
  Widget build(BuildContext context) {
    const states = [null, 'DRAFT', 'APPROVED', 'PARTIALLY_DELIVERED', 'DELIVERED', 'CANCELLED'];
    return Material(
        color: Colors.white,
        child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final status in states)
                Semantics(
                    button: true,
                    selected: status == page._filterStatus,
                    child: InkWell(
                        onTap: page._loading
                            ? null
                            : () {
                                page._filterStatus = status;
                                page._load();
                              },
                        child: AnimatedContainer(
                            duration: DocumentUi.transition,
                            alignment: Alignment.center,
                            constraints: const BoxConstraints(
                                minWidth: DocumentUi.target, minHeight: DocumentUi.target),
                            padding: const EdgeInsets.symmetric(horizontal: DocumentUi.lg),
                            decoration: BoxDecoration(
                                border: Border(
                                    bottom: BorderSide(
                                        width: DocumentUi.xs,
                                        color: status == page._filterStatus ? green : Colors.transparent))),
                            child: DocumentText(status == null ? 'All' : page._statusLabel(status),
                                bold: status == page._filterStatus,
                                color: status == page._filterStatus ? green : muted)))),
            ])));
  }
}

class _OrderCard extends StatelessWidget {
  const _OrderCard(this.order, this.format, this.date, this.status, this.pending, this.open);
  final SalesOrderHeader order;
  final String format, date, status;
  final bool pending;
  final VoidCallback open;
  @override
  Widget build(BuildContext context) {
    final direct = order.orderMode == 'DIRECT';
    final amount = '${order.currencyId} ${AppNumberFormat.amount(order.grandTotal, format)}'.trim();
    return DocumentPanel(
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        DocumentMark(direct ? Icons.assignment_outlined : Icons.request_quote_outlined, blue: !direct),
        gap,
        Expanded(child: LayoutBuilder(builder: (context, box) {
          final details = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            DocumentText(order.customerName.isEmpty ? '—' : order.customerName,
                bold: true, size: DocumentUi.title),
            DocumentText('${order.orderNo} · $date', color: muted, size: DocumentUi.label),
            if (order.customerPoRef.isNotEmpty)
              DocumentText('PO · ${order.customerPoRef}', size: DocumentUi.label, lines: 2),
            if (pending)
              const FittedBox(fit: BoxFit.scaleDown, child: PendingSyncBadge.static(isPending: true)),
          ]);
          final price = DocumentText(amount, bold: true, align: TextAlign.end);
          final summary = Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            FittedBox(fit: BoxFit.scaleDown, child: price),
            const SizedBox(height: DocumentUi.xs),
            _OrderStatus(order, status),
          ]);
          // Reserve space for both columns. Give unusually wide amounts the
          // full row before shrinking the currency and digits.
          final scale = MediaQuery.textScalerOf(context);
          final maxRight = (box.maxWidth - DocumentUi.sm) / 2;
          final measure = TextPainter(
            text: TextSpan(text: amount, style: price.styleOf(context)),
            textScaler: scale,
            textDirection: Directionality.of(context),
            maxLines: 1,
          )..layout();
          final stack = measure.width > maxRight;
          measure.dispose();
          if (stack) {
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              details,
              const SizedBox(height: DocumentUi.xs),
              summary,
            ]);
          }
          return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(child: details),
            gap,
            ConstrainedBox(constraints: BoxConstraints(maxWidth: maxRight), child: summary),
          ]);
        })),
      ]),
      tap: open,
    );
  }
}

class _OrderStatus extends StatelessWidget {
  const _OrderStatus(this.order, this.status);
  final SalesOrderHeader order;
  final String status;
  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (order.status) {
      'DRAFT' => (DocumentUi.amberBg, DocumentUi.amber),
      'CANCELLED' => (DocumentUi.warningBg, DocumentUi.warning),
      'PARTIALLY_DELIVERED' => (DocumentUi.blueBg, DocumentUi.blue),
      'DELIVERED' => (DocumentUi.faint, muted),
      _ => (mint, green),
    };
    return Wrap(
      alignment: WrapAlignment.end,
      spacing: DocumentUi.sm,
      runSpacing: DocumentUi.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        DocumentBadge(status, bg: bg, fg: fg),
        DocumentText(order.orderMode == 'DIRECT' ? 'Direct' : order.sourceQuotationNo ?? 'Against quotation',
            color: muted, size: DocumentUi.label, align: TextAlign.end),
      ],
    );
  }
}
