part of 'finance_voucher_list_screen.dart';

typedef _Filter = ({DateTime from, DateTime to, String? type});

class _VoucherRegister extends StatelessWidget {
  const _VoucherRegister(this.form, this.rows, {required this.canAdd});
  final _FinanceVoucherListScreenState form;
  final List<FinanceVoucherHeader> rows;
  final bool canAdd;

  @override
  Widget build(BuildContext context) {
    final customDates = form._fromDate != form._defaultFrom || form._toDate != form._defaultTo;
    final range =
        '${form._displayDate(form._fmtDate(form._fromDate))} – ${form._displayDate(form._fmtDate(form._toDate))}';
    final type = form._filterType;
    final posted = form._filterPosted;
    final count = form._searchText.isEmpty
        ? '${rows.length} loaded'
        : '${rows.length} of ${form._vouchers.length} loaded';
    return FinanceRegister<FinanceVoucherHeader>(
        search: form._searchCtrl,
        rows: rows,
        summary: [count, if (type != null) type, range].join(' · '),
        status: posted == null
            ? null
            : posted
                ? 'POSTED'
                : 'DRAFT',
        onStatus: form._refreshStatus,
        filtered: customDates || type != null,
        onFilters: form._showFilters,
        reset: () => form._refreshStatus(null, reset: true),
        loading: form._loading,
        error: form._error,
        refresh: form._load,
        create: canAdd ? () => form._openTouch() : null,
        item: (v) => _VoucherCard(v,
            date: form._displayDate(v.transDate),
            pending: form._pendingIds.contains(v.transNo),
            open: () => form._openTouch(v)));
  }
}

class _VoucherCard extends StatelessWidget {
  const _VoucherCard(this.v, {required this.date, required this.pending, required this.open});
  final FinanceVoucherHeader v;
  final String date;
  final bool pending;
  final VoidCallback open;

  @override
  Widget build(BuildContext context) {
    final receipt = v.voucherTypeCode.endsWith('RV');
    final type = _FinanceVoucherListScreenState._typeLabels[v.voucherTypeCode] ?? v.voucherTypeCode;
    final remarks = v.remarks.trim();
    final details = [
      v.isOnAccount ? 'On account' : 'Against bill',
      if (v.paymentModeCode.isNotEmpty && v.paymentModeCode != 'CASH') v.paymentModeCode,
      if (v.referenceNo.isNotEmpty) 'Ref ${v.referenceNo}'
    ];
    return DocumentPanel(
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            DocumentMark(receipt ? Icons.south_west : Icons.north_east, blue: !receipt),
            gap,
            Expanded(
                flex: 3,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  DocumentText(type, bold: true, size: DocumentUi.title),
                  DocumentText(v.transNo, color: muted, size: DocumentUi.label),
                ])),
            gap,
            Expanded(
                flex: 2,
                child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  DocumentText(date, color: muted, size: DocumentUi.label, align: TextAlign.end),
                  const SizedBox(height: DocumentUi.xs),
                  v.isPosted
                      ? const DocumentBadge('Posted')
                      : const DocumentBadge('Draft', bg: DocumentUi.amberBg, fg: DocumentUi.amber)
                ])),
          ]),
          const SizedBox(height: DocumentUi.sm),
          // Share the row when both labels fit. A longer remark gets the
          // full card width on the next line, even with enlarged text.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: DocumentUi.md,
            runSpacing: DocumentUi.xs,
            children: [
              DocumentText(details.join(' · '), size: DocumentUi.label),
              if (remarks.isNotEmpty) DocumentText(remarks, color: muted, lines: 2, size: DocumentUi.label),
            ],
          ),
          if (pending)
            const Align(alignment: Alignment.centerRight, child: PendingSyncBadge.static(isPending: true)),
        ]),
        tap: open);
  }
}

class _VoucherTypes extends StatelessWidget {
  const _VoucherTypes();

  @override
  Widget build(BuildContext context) => Column(children: [
        for (final t in _FinanceVoucherListScreenState._types)
          DocumentChoice(t.startsWith('C') ? Icons.payments_outlined : Icons.account_balance_outlined,
              _FinanceVoucherListScreenState._typeLabels[t]!, () => Navigator.pop(context, t))
      ]);
}

class _VoucherFilters extends StatefulWidget {
  const _VoucherFilters({required this.initial, required this.defaults, required this.display});
  final _Filter initial, defaults;
  final String Function(DateTime) display;
  @override
  State<_VoucherFilters> createState() => _VoucherFiltersState();
}

class _VoucherFiltersState extends State<_VoucherFilters> {
  late _Filter value = widget.initial;

  Future<void> _date(bool start) async {
    final date = await showDatePicker(
        context: context,
        initialDate: start ? value.from : value.to,
        firstDate: DateTime(2020),
        lastDate: DateTime(2099));
    if (!mounted || date == null) return;
    setState(() => value = (from: start ? date : value.from, to: start ? value.to : date, type: value.type));
  }

  @override
  Widget build(BuildContext context) {
    final invalid = DateUtils.dateOnly(value.from).isAfter(DateUtils.dateOnly(value.to));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FinancePair(
          FinanceField('From', widget.display(value.from),
              tap: () => _date(true), icon: Icons.calendar_today_outlined),
          FinanceField('To', widget.display(value.to),
              tap: () => _date(false), icon: Icons.calendar_today_outlined)),
      if (invalid)
        const DocumentText('Choose an end date on or after the start date.', color: DocumentUi.warning),
      space,
      const DocumentText('Voucher type', bold: true),
      Wrap(spacing: DocumentUi.sm, children: [
        for (final type in <String?>[null, ..._FinanceVoucherListScreenState._types])
          ChoiceChip(
              label: Text(_FinanceVoucherListScreenState._typeLabels[type] ?? 'All types'),
              selected: value.type == type,
              onSelected: (_) => setState(() => value = (from: value.from, to: value.to, type: type)))
      ]),
      space,
      DocumentAction('Apply filters', invalid ? null : () => Navigator.pop(context, value)),
      TextButton(
          onPressed: () => setState(() => value = widget.defaults),
          child: const Text('Reset dates and type')),
    ]);
  }
}
