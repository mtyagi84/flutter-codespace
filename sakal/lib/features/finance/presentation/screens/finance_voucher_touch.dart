part of 'finance_voucher_entry_screen.dart';

enum _VoucherAction { save, post, copy, print }

class _TouchVoucher extends StatelessWidget {
  const _TouchVoucher(this.form,
      {required this.format, required this.canSave, required this.canPost, required this.canCopy});
  final _FinanceVoucherEntryScreenState form;
  final String format;
  final bool canSave, canPost, canCopy;

  bool get receipt => isReceiptVoucher(form._voucherType ?? 'CRV');
  String get currency => form._transCurrency.isEmpty ? form._baseCurrency : form._transCurrency;
  String get partyCurrency => form._partyCurrency.isEmpty ? currency : form._partyCurrency;
  String money(double amount, [String? unit]) =>
      '${unit ?? currency} ${AppNumberFormat.amount(amount, format)}'.trim();
  String get total => money(form._totalTransAmount);
  String? get equivalent => !form._isOnAccount && partyCurrency != currency && form._totalTransAmount > 0
      ? money(form._payParty(form._totalTransAmount), partyCurrency)
      : null;
  String get title =>
      _FinanceVoucherEntryScreenState._typeLabels[form._voucherType]?.replaceFirst(' Voucher', '') ??
      'Voucher';
  String get partyLabel => receipt ? 'Customer' : 'Supplier';
  String get bankLabel => isCashVoucher(form._voucherType ?? 'CRV') ? 'Cash account' : 'Bank account';
  String get bankName =>
      form._cashBankId == null ? '' : form._findAccountDisplay(form._cashBankList, form._cashBankId!);
  String get modeName =>
      form._paymentModes
          .where((m) => m['payment_mode_code'] == form._paymentMode)
          .firstOrNull?['payment_mode_name'] as String? ??
      form._paymentMode ??
      '';
  String get locationName =>
      form._accessibleLocations.where((a) => a['id'] == form._locationId).firstOrNull?['location_name']
          as String? ??
      '';

  @override
  Widget build(BuildContext context) {
    final busy = form._saving || form._posting || form._printing || form._fetchingRates || form._loadingBills;
    final error = form._isOnAccount ? null : form._billError;
    final bills = form._bills.where((bill) =>
        (!form._isPosted || bill.payTrans > 0) && bill.invBillNo.toLowerCase().contains(form._billQuery));
    return FinanceForm(
        title: form._notice ?? (receipt ? 'Total received' : 'Total paid'),
        total: total,
        equivalent: equivalent,
        busy: busy,
        review: error != null ? null : () => form._review(this),
        children: [
          if (form._voucherNo != null && !form._isPosted)
            Align(
                alignment: Alignment.centerLeft,
                child: PendingSyncBadge(documentType: 'FINANCE_VOUCHER', documentId: form._voucherNo!)),
          _VoucherHeader(this),
          space,
          _SettlementSwitch(this),
          space,
          if (form._isOnAccount) ...[
            _AccountHeading(this),
            for (final line in form._accountLines) ...[
              _AccountAllocation(this, line, key: ObjectKey(line)),
              space,
            ],
          ] else ...[
            _Party(this),
            space,
            if (error != null)
              DocumentLoadProblem(
                  error, form._voucherNo != null ? form._init : () => form._loadPendingBills())
            else if (form._partyId != null && !form._loadingBills && form._bills.isEmpty)
              const DocumentNote('No pending bills for this account.')
            else if (form._bills.isNotEmpty) ...[
              _BillHeading(this),
              space,
              if (form._bills.length > 4) ...[_BillSearch(this), space],
              if (bills.isEmpty) const DocumentNote('No matching bills. Clear the search to see all bills.'),
              for (final bill in bills) ...[
                _BillAllocation(this, bill, key: ObjectKey(bill)),
                space,
              ],
            ]
          ],
          _Reference(this),
        ]);
  }
}

class _VoucherHeader extends StatelessWidget {
  const _VoucherHeader(this.view);
  final _TouchVoucher view;
  _FinanceVoucherEntryScreenState get f => view.form;

  Future<void> _type(BuildContext context) async {
    final value = await DocumentPicker<String>(
        rows: _FinanceVoucherEntryScreenState._supportedTypes,
        title: 'Voucher type',
        label: (code) => _FinanceVoucherEntryScreenState._typeLabels[code]!,
        detail: (code) => code).pick(context);
    if (!context.mounted || value == null || value == f._voucherType) return;
    if (f._cashBankId != null ||
        f._partyId != null ||
        f._accountLines.any(
            (l) => l.accountId != null || l.amountCtrl.text.isNotEmpty || l.remarksCtrl.text.isNotEmpty)) {
      final confirm = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
                  scrollable: true,
                  title: const Text('Change voucher type?'),
                  content: const Text('This clears the selected accounts and allocations.'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(c), child: const Text('Keep editing')),
                    FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Change type')),
                  ]));
      if (!context.mounted || confirm != true) return;
    }
    f._applyVoucherType(value);
  }

  Future<void> _pick(BuildContext context, bool location) async {
    final name = location ? 'location_name' : 'payment_mode_name';
    final selected = await DocumentPicker<Map<String, dynamic>>(
        rows: location ? f._accessibleLocations : f._paymentModes,
        title: location ? 'Location' : 'Payment mode',
        label: (a) => a[name] as String? ?? '').pick(context);
    if (!context.mounted || selected == null) return;
    f._edit(() {
      if (location) {
        f._locationId = selected['id'] as String;
      } else {
        f._paymentMode = selected['payment_mode_code'] as String;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final locked = !view.canSave;
    final type = f._voucherType;
    final bank = type != null && isBankVoucher(type);
    final fx = f._baseCurrency.isNotEmpty && view.currency != f._baseCurrency;
    return DocumentPanel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FinancePair(
          FinanceField('Voucher type', type == null ? null : view.title,
              tap: locked ? null : () => _type(context)),
          _DateField(view, 'Date', f._transDate, (v) => f._transDate = v)),
      if (f._interLocationModel == 'INTER_ENTITY') ...[
        space,
        FinanceField('Location', view.locationName, tap: locked ? null : () => _pick(context, true)),
      ],
      if (type != null) ...[
        space,
        _AccountPicker(view,
            label: view.bankLabel,
            rows: f._cashBankList,
            id: f._cashBankId,
            select: f._selectCashBank,
            clear: () => f._edit(() {
                  f._cashBankId = null;
                  f._transCurrency = '';
                  f._rateCtrl.text = '1';
                })),
        if (bank || fx) ...[
          space,
          if (bank && fx)
            FinancePair(_PaymentMode(view, () => _pick(context, false)), _ExchangeRate(view))
          else if (bank)
            _PaymentMode(view, () => _pick(context, false))
          else
            _ExchangeRate(view),
        ],
        if (f._paymentMode == 'CHEQUE') ...[
          space,
          FinancePair(FinanceInput('Cheque no.', f._chequeNoCtrl, locked: locked, requiredValue: true),
              _DateField(view, 'Cheque date', f._chequeDate, (v) => f._chequeDate = v)),
        ]
      ]
    ]));
  }
}

class _PaymentMode extends StatelessWidget {
  const _PaymentMode(this.view, this.pick);
  final _TouchVoucher view;
  final VoidCallback pick;
  @override
  Widget build(BuildContext context) => FinanceField('Payment mode', view.modeName,
      tap: view.canSave && view.form._paymentModes.isNotEmpty ? pick : null);
}

class _ExchangeRate extends StatelessWidget {
  const _ExchangeRate(this.view);
  final _TouchVoucher view;
  @override
  Widget build(BuildContext context) =>
      FinanceInput('1 ${view.form._baseCurrency} in ${view.currency}', view.form._rateCtrl,
          number: true,
          focus: view.form._rateFocusNode,
          onDone: view.form._onRateConfirmed,
          locked: !view.canSave);
}

class _DateField extends StatelessWidget {
  const _DateField(this.view, this.label, this.date, this.change);
  final _TouchVoucher view;
  final String label;
  final DateTime? date;
  final ValueChanged<DateTime> change;
  @override
  Widget build(BuildContext context) =>
      FinanceField(label, date == null ? null : view.form._displayDate(date),
          icon: Icons.calendar_today_outlined,
          placeholder: 'Select date',
          tap: !view.canSave
              ? null
              : () => view.form._pickDate(date ?? view.form._transDate, (v) {
                    if (context.mounted) view.form._edit(() => change(v));
                  }));
}

class _AccountPicker extends StatelessWidget {
  const _AccountPicker(this.view,
      {required this.label, required this.rows, required this.id, required this.select, required this.clear});
  final _TouchVoucher view;
  final String label;
  final List<Map<String, dynamic>> rows;
  final String? id;
  final Future<void> Function(Map<String, dynamic>) select;
  final VoidCallback clear;

  Future<void> _open(BuildContext context) async {
    final f = view.form;
    final chosen = await DocumentPicker<Map<String, dynamic>>(
            title: label,
            rows: rows,
            label: f._displayAccount,
            detail: (a) =>
                [f._extractCurrency(a), f._extractParentName(a)].where((s) => s.isNotEmpty).join(' · '))
        .pick(context);
    if (!context.mounted || chosen == null || chosen['id'] == id) return;
    await f._withRates(() => select(chosen));
  }

  @override
  Widget build(BuildContext context) {
    final current = rows.where((a) => a['id'] == id).firstOrNull;
    final currency = current == null ? '' : view.form._extractCurrency(current);
    return FinanceField(currency.isEmpty ? label : '$label · $currency',
        current == null ? (id == null ? null : 'Account unavailable') : view.form._displayAccount(current),
        placeholder: 'Search by name or code',
        icon: Icons.search,
        tap: !view.canSave ? null : () => _open(context),
        clear: clear);
  }
}

class _SettlementSwitch extends StatelessWidget {
  const _SettlementSwitch(this.view);
  final _TouchVoucher view;
  @override
  Widget build(BuildContext context) {
    final f = view.form;
    if (!view.canSave) {
      return DocumentText(f._isOnAccount ? 'On account' : 'Against bill', bold: true, size: DocumentUi.title);
    }
    final fixed = !f._isOnAccount && f._bills.isNotEmpty;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SegmentedButton<bool>(
          showSelectedIcon: false,
          style: SegmentedButton.styleFrom(
              selectedBackgroundColor: green,
              selectedForegroundColor: Colors.white,
              backgroundColor: Colors.white,
              foregroundColor: green,
              minimumSize: const Size(0, DocumentUi.target),
              shape: DocumentUi.fieldShape,
              side: const BorderSide(color: border)),
          segments: [
            ButtonSegment(value: false, label: const Text('Against bill'), enabled: f._canAgainstBill),
            ButtonSegment(value: true, label: const Text('On account'), enabled: !fixed),
          ],
          selected: {f._isOnAccount},
          onSelectionChanged: (s) => f._edit(() => f._isOnAccount = s.single)),
      if (fixed)
        Padding(
            padding: const EdgeInsets.only(top: DocumentUi.xs),
            child: DocumentText('Clear the ${view.partyLabel.toLowerCase()} to switch to On account.',
                size: DocumentUi.label, color: muted)),
    ]);
  }
}

class _Party extends StatelessWidget {
  const _Party(this.view);
  final _TouchVoucher view;
  @override
  Widget build(BuildContext context) {
    final f = view.form;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _AccountPicker(view,
          label: f._voucherType == null ? 'Customer or supplier' : view.partyLabel,
          rows: f._eligiblePartyAccounts,
          id: f._partyId,
          select: f._onPartySelected,
          clear: f._clearParty),
      if (view.partyCurrency != view.currency)
        Padding(
            padding: const EdgeInsets.only(top: DocumentUi.xs),
            child: DocumentText('1 ${view.currency} = ${f._fmtRate(f._partyRate)} ${view.partyCurrency}',
                color: muted, size: DocumentUi.label)),
    ]);
  }
}

class _BillSearch extends StatelessWidget {
  const _BillSearch(this.view);
  final _TouchVoucher view;
  @override
  Widget build(BuildContext context) {
    final f = view.form;
    return TextField(
      controller: f._billSearch,
      onChanged: (_) => f._edit(() {}),
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: 'Find bill number',
        filled: true,
        fillColor: Colors.white,
        border: DocumentUi.input,
        enabledBorder: DocumentUi.input,
        prefixIcon: const Icon(Icons.search, color: green),
        suffixIcon: f._billSearch.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Show all bills',
                icon: const Icon(Icons.close),
                onPressed: () => f._edit(f._billSearch.clear)),
      ),
    );
  }
}

class _BillHeading extends StatelessWidget {
  const _BillHeading(this.view);
  final _TouchVoucher view;
  @override
  Widget build(BuildContext context) {
    final f = view.form;
    final n = f._bills.where((b) => b.payTrans > 0).length;
    return DocumentAmountRow(
        DocumentText(f._isPosted ? 'Settled bills' : 'Pending bills', bold: true, size: DocumentUi.title),
        f._isPosted ? '$n allocated' : '$n of ${f._bills.length} allocated',
        color: green,
        size: DocumentUi.label);
  }
}

class _BillAllocation extends StatelessWidget {
  const _BillAllocation(this.view, this.bill, {super.key});
  final _TouchVoucher view;
  final _BillRow bill;

  @override
  Widget build(BuildContext context) {
    final f = view.form;
    final currency = view.partyCurrency;
    final balance = f._balanceTrans(bill.balanceAmount);
    final fx = currency != view.currency;
    final date = DateTime.tryParse(bill.invBillDate?.isNotEmpty == true ? bill.invBillDate! : bill.transDate);
    final allocated = bill.payTrans > 0;
    final historical = f._isPosted;
    return DocumentPanel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      DocumentAmountRow(DocumentText(bill.invBillNo, size: DocumentUi.title, bold: true),
          date == null ? '' : f._displayDate(date),
          color: muted, size: DocumentUi.label),
      if (!historical) ...[
        const SizedBox(height: DocumentUi.xs),
        DocumentText(
            'Bill ${view.money(bill.billAmount, currency)} · Paid ${view.money(bill.settledAmount, currency)}',
            color: muted,
            size: DocumentUi.label),
      ],
      space,
      if (historical)
        DocumentAmountRow(const DocumentText('Applied'), view.money(bill.payTrans))
      else
        FinancePair(
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const DocumentText('Balance', size: DocumentUi.label, color: muted),
              DocumentText(view.money(balance), bold: true),
              if (fx)
                DocumentText(view.money(bill.balanceAmount, currency), size: DocumentUi.label, color: muted),
            ]),
            FinanceInput('${view.receipt ? 'Receive' : 'Pay'} ${view.currency}', bill.payTransCtrl,
                number: true, locked: !view.canSave, onChanged: (_) => f._edit(() {}))),
      if (fx && allocated)
        DocumentAmountRow(const DocumentText('Party amount', size: DocumentUi.label, color: muted),
            view.money(f._payParty(bill.payTrans), currency),
            color: green),
      if (!historical && bill.payTrans > balance)
        const DocumentText('Amount exceeds the balance.', color: DocumentUi.warning, size: DocumentUi.label),
    ]));
  }
}

class _AccountHeading extends StatelessWidget {
  const _AccountHeading(this.view);
  final _TouchVoucher view;
  @override
  Widget build(BuildContext context) {
    final f = view.form;
    return Padding(
        padding: const EdgeInsets.only(bottom: DocumentUi.sm),
        child: Row(children: [
          Expanded(
              child: DocumentText(view.receipt ? 'Credit accounts' : 'Debit accounts',
                  bold: true, size: DocumentUi.title)),
          if (view.canSave)
            TextButton.icon(
                onPressed: () => f._edit(() => f._accountLines.add(_AccountLine())),
                icon: const Icon(Icons.add),
                label: const Text('Add line')),
        ]));
  }
}

class _AccountAllocation extends StatelessWidget {
  const _AccountAllocation(this.view, this.line, {super.key});
  final _TouchVoucher view;
  final _AccountLine line;
  @override
  Widget build(BuildContext context) {
    final f = view.form;
    final occupied = f._accountLines.where((l) => l != line).map((l) => l.accountId).toSet();
    final currency = line.accountCurrency.isEmpty ? f._baseCurrency : line.accountCurrency;
    return DocumentPanel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
            child: _AccountPicker(view,
                label: 'Account',
                id: line.accountId,
                rows: f._otherAccounts.where((a) => !occupied.contains(a['id'])).toList(),
                select: (a) => f._selectLine(line, a),
                clear: () => f._edit(() {
                      line.accountId = null;
                      line.accountName = null;
                      line.accountCurrency = '';
                      line.partyRate = 1;
                    }))),
        if (view.canSave && f._accountLines.length > 1)
          IconButton(
              onPressed: () => f._removeLine(line),
              tooltip: 'Remove line',
              icon: const Icon(Icons.delete_outline, color: DocumentUi.warning)),
      ]),
      space,
      FinancePair(
          FinanceInput('Amount ${view.currency}', line.amountCtrl,
              number: true, locked: !view.canSave, onChanged: (_) => f._edit(() {})),
          FinanceField(
              'Party amount',
              line.amount <= 0 || line.accountId == null
                  ? null
                  : view.money(line.amount * line.partyRate, currency))),
      if (view.canSave || line.remarksCtrl.text.isNotEmpty) ...[
        space,
        FinanceInput('Line remarks', line.remarksCtrl, locked: !view.canSave),
      ],
    ]));
  }
}

class _Reference extends StatelessWidget {
  const _Reference(this.view);
  final _TouchVoucher view;
  @override
  Widget build(BuildContext context) {
    final f = view.form;
    return DocumentSection(
        Icons.description_outlined,
        'Reference & remarks',
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          FinancePair(
              FinanceInput('Reference no.', f._refNoCtrl,
                  locked: !view.canSave, onChanged: (_) => f._edit(() {})),
              _DateField(view, 'Reference date', f._refDate, (v) => f._refDate = v)),
          space,
          FinanceInput('Remarks', f._remarksCtrl, locked: !view.canSave, onChanged: (_) => f._edit(() {})),
        ]),
        note: [f._refNoCtrl.text, f._remarksCtrl.text].where((s) => s.isNotEmpty).join(' · '));
  }
}

class _ReviewVoucher extends StatelessWidget {
  const _ReviewVoucher(this.view, {required this.changed});
  final _TouchVoucher view;
  final bool changed;
  @override
  Widget build(BuildContext context) {
    final f = view.form;
    final actionLabel = f._voucherNo != null ? 'Post voucher' : 'Save & post';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FinanceReviewPanel(
          title: view.title, total: view.total, equivalent: view.equivalent, number: f._voucherNo),
      _ReviewDetails(view),
      const Divider(color: border),
      if (f._isOnAccount)
        for (final line in f._accountLines.where((l) => l.amount > 0)) ...[
          DocumentPair.amount(line.accountName ?? 'Missing account', view.money(line.amount)),
          if (line.accountCurrency.isNotEmpty && line.accountCurrency != view.currency)
            DocumentPair.amount(
                'Party amount', view.money(line.amount * line.partyRate, line.accountCurrency)),
          if (line.remarksCtrl.text.isNotEmpty)
            DocumentText(line.remarksCtrl.text, color: muted, size: DocumentUi.label),
        ]
      else
        for (final bill in f._bills.where((b) => b.payTrans > 0))
          DocumentPair.amount(bill.invBillNo, view.money(bill.payTrans)),
      if (changed && view.canPost) const DocumentNote('Save your changes before posting this draft.'),
      space,
      if (view.canSave)
        DocumentAction('Save draft', () => Navigator.pop(context, _VoucherAction.save),
            icon: Icons.save_outlined),
      if (view.canPost && !changed) ...[
        const SizedBox(height: DocumentUi.sm),
        OutlinedButton(
            style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, DocumentUi.target),
                shape: DocumentUi.fieldShape,
                side: const BorderSide(color: green)),
            onPressed: () => Navigator.pop(context, _VoucherAction.post),
            child: Text(actionLabel)),
      ],
      if (f._voucherNo != null)
        Wrap(alignment: WrapAlignment.spaceEvenly, children: [
          TextButton.icon(
              onPressed: () => Navigator.pop(context, _VoucherAction.print),
              icon: const Icon(Icons.print_outlined),
              label: const Text('Print / PDF')),
          if (view.canCopy)
            TextButton.icon(
                onPressed: () => Navigator.pop(context, _VoucherAction.copy),
                icon: const Icon(Icons.copy_outlined),
                label: const Text('Copy to new')),
        ]),
      TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(view.canSave ? 'Back to editing' : 'Close review')),
    ]);
  }
}

class _ReviewDetails extends StatelessWidget {
  const _ReviewDetails(this.view);
  final _TouchVoucher view;
  @override
  Widget build(BuildContext context) {
    final f = view.form;
    return Column(children: [
      DocumentPair('Date', f._displayDate(f._transDate)),
      if (view.locationName.isNotEmpty) DocumentPair('Location', view.locationName),
      DocumentPair(view.bankLabel, view.bankName.isEmpty ? 'Not selected' : view.bankName),
      if (view.modeName.isNotEmpty) DocumentPair('Mode', view.modeName),
      if (f._paymentMode == 'CHEQUE') ...[
        DocumentPair('Cheque no.', f._chequeNoCtrl.text),
        if (f._chequeDate != null) DocumentPair('Cheque date', f._displayDate(f._chequeDate)),
      ],
      if (f._baseCurrency.isNotEmpty && view.currency != f._baseCurrency)
        DocumentPair('1 ${f._baseCurrency}', '${f._rateCtrl.text} ${view.currency}'),
      DocumentPair('Settlement', f._isOnAccount ? 'On account' : 'Against bill'),
      if (!f._isOnAccount) DocumentPair(view.partyLabel, f._partyName ?? 'Not selected'),
      if (f._refNoCtrl.text.isNotEmpty) DocumentPair('Reference', f._refNoCtrl.text),
      if (f._refDate != null) DocumentPair('Reference date', f._displayDate(f._refDate)),
      if (f._remarksCtrl.text.isNotEmpty) DocumentPair('Remarks', f._remarksCtrl.text),
    ]);
  }
}
