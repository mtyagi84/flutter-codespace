part of 'journal_voucher_entry_screen.dart';

enum _JournalAction { save, approve, print, copy, reverse }

class _TouchJournal extends StatelessWidget {
  const _TouchJournal(this.form,
      {required this.format, required this.canSave, required this.canApprove, required this.canCopy});
  final _JournalVoucherEntryScreenState form;
  final String format;
  final bool canSave, canApprove, canCopy;

  String amount(double v) => AppNumberFormat.amount(v, format);
  String money(double v, [String? unit]) => '${unit ?? form._currencyCode} ${amount(v)}'.trim();
  double get difference => form._totalDr - form._totalCr;
  String get balance => form._isBalanced
      ? 'Balanced'
      : form._totalDr == 0 && form._totalCr == 0
          ? 'Enter debit and credit amounts'
          : 'Difference ${money(difference.abs())} ${difference > 0 ? 'more debit' : 'more credit'}';

  @override
  Widget build(BuildContext context) {
    final f = form;
    return FinanceForm(
        title: f._notice ?? balance,
        total: 'Dr ${amount(f._totalDr)} · Cr ${amount(f._totalCr)}',
        equivalent: f._currencyCode.isEmpty ? null : f._currencyCode,
        busy: f._saving || f._approving || f._printing || f._resolving,
        review: () => f._reviewTouch(this),
        children: [
          if (f._transNo != null && !f._isPosted)
            Align(
                alignment: Alignment.centerLeft,
                child: PendingSyncBadge(documentType: 'FINANCE_VOUCHER', documentId: f._transNo!)),
          if (f._reversalOfTransNo != null) ...[
            DocumentNote('Reversal of ${f._reversalOfTransNo}. Check the date and lines before saving.'),
            space,
          ],
          _JournalHeader(this),
          space,
          Row(children: [
            const Expanded(child: DocumentText('Account lines', bold: true, size: DocumentUi.title)),
            if (canSave)
              TextButton.icon(
                  onPressed: () => f._addLine(focusAccount: false),
                  icon: const Icon(Icons.add),
                  label: const Text('Add line')),
          ]),
          for (var i = 0; i < f._lines.length; i++) ...[
            _JournalLine(this, f._lines[i], i, key: ObjectKey(f._lines[i])),
            space,
          ],
          _JournalReference(this),
        ]);
  }
}

class _JournalHeader extends StatelessWidget {
  const _JournalHeader(this.view);
  final _TouchJournal view;

  Future<void> _currency(BuildContext context) async {
    final f = view.form;
    final chosen = await DocumentPicker<Map<String, dynamic>>(
            rows: f._currencies,
            title: 'Currency',
            label: (c) => c['currency_id'] as String? ?? '',
            detail: (c) => c['currency_name'] as String? ?? '')
        .pick(context);
    if (!context.mounted || chosen == null || chosen['id'] == f._currencyId) return;
    await f._whileResolving(() => f._onCurrencySelected(chosen));
  }

  Future<void> _location(BuildContext context) async {
    final f = view.form;
    final chosen = await DocumentPicker<Map<String, dynamic>>(
            rows: f._accessibleLocations,
            title: 'Location',
            label: (l) => l['location_name'] as String? ?? '')
        .pick(context);
    if (!context.mounted || chosen == null) return;
    f._edit(() => f._locationId = chosen['id'] as String);
    await f._whileResolving(f._resolveRates);
  }

  @override
  Widget build(BuildContext context) {
    final f = view.form;
    final locked = !view.canSave;
    final location = f._accessibleLocations.where((l) => l['id'] == f._locationId).firstOrNull;
    final toBase = f._currencyCode.isNotEmpty && f._currencyCode != f._baseCcy;
    final toLocal = f._currencyCode.isNotEmpty && f._currencyCode != f._localCcy && f._localCcy != f._baseCcy;
    Widget rate(String to, TextEditingController c) => FinanceInput('1 ${f._currencyCode} = ? $to', c,
        number: true, locked: locked, onChanged: (_) => f._edit(() {}));
    return DocumentPanel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FinancePair(
          FinanceField('Date', f._displayDate(f._transDate),
              icon: Icons.calendar_today_outlined,
              tap: locked ? null : () => f._whileResolving(f._pickDate)),
          FinanceField('Currency', f._currencyCode.isEmpty ? null : f._currencyCode,
              placeholder: 'Select currency', tap: locked ? null : () => _currency(context))),
      if (f._interLocationModel == 'INTER_ENTITY') ...[
        space,
        FinanceField('Location', location?['location_name'] as String? ?? (f._locationId == null ? null : '—'),
            tap: locked ? null : () => _location(context)),
      ],
      if (toBase || toLocal) ...[
        space,
        if (toBase && toLocal)
          FinancePair(rate(f._baseCcy, f._baseRateCtrl), rate(f._localCcy, f._localRateCtrl))
        else if (toBase)
          rate(f._baseCcy, f._baseRateCtrl)
        else
          rate(f._localCcy, f._localRateCtrl),
      ],
    ]));
  }
}

class _JournalLine extends StatelessWidget {
  const _JournalLine(this.view, this.line, this.index, {super.key});
  final _TouchJournal view;
  final _JVLineRow line;
  final int index;

  Future<void> _account(BuildContext context) async {
    final f = view.form;
    final chosen = await DocumentPicker<Map<String, dynamic>>(
            rows: f._pickableAccounts,
            title: 'Account',
            label: FinanceAccountPicker.displayString,
            detail: (a) => [
                  (a['parent'] as Map<String, dynamic>?)?['account_name'] as String? ?? '',
                  (a['rim_currencies'] as Map<String, dynamic>?)?['currency_id'] as String? ?? '',
                ].where((s) => s.isNotEmpty).join(' · '))
        .pick(context);
    if (!context.mounted || chosen == null || chosen['id'] == line.accountId) return;
    await f._whileResolving(() => f._onAccountSelected(line, chosen));
  }

  @override
  Widget build(BuildContext context) {
    final f = view.form;
    final locked = !view.canSave;
    final party = line.accountCurrency.isNotEmpty && line.accountCurrency != f._currencyCode;
    return DocumentPanel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: DocumentText('Line ${index + 1}', bold: true)),
        if (!locked && f._lines.length > 1)
          IconButton(
              tooltip: 'Remove line',
              onPressed: () => f._removeLine(line),
              icon: const Icon(Icons.delete_outline, color: DocumentUi.warning)),
      ]),
      FinanceField(
          line.accountCurrency.isEmpty ? 'Account' : 'Account · ${line.accountCurrency}',
          line.accountDisplay.isEmpty ? null : line.accountDisplay,
          placeholder: 'Search by name or code',
          icon: Icons.search,
          tap: locked ? null : () => _account(context)),
      if (line.parentName.isNotEmpty)
        Padding(
            padding: const EdgeInsets.only(top: DocumentUi.xs),
            child: DocumentText(line.parentName, color: muted, size: DocumentUi.label)),
      space,
      if (locked)
        DocumentText(line.natureDrCr == 'DR' ? 'Debit' : 'Credit', bold: true)
      else
        SegmentedButton<String>(
            showSelectedIcon: false,
            style: SegmentedButton.styleFrom(
                selectedBackgroundColor: green,
                selectedForegroundColor: Colors.white,
                backgroundColor: Colors.white,
                foregroundColor: green,
                minimumSize: const Size(0, DocumentUi.target),
                shape: DocumentUi.fieldShape,
                side: const BorderSide(color: border)),
            segments: const [
              ButtonSegment(value: 'DR', label: Text('Debit')),
              ButtonSegment(value: 'CR', label: Text('Credit')),
            ],
            selected: {line.natureDrCr},
            onSelectionChanged: (s) => f._edit(() => line.natureDrCr = s.single)),
      space,
      FinancePair(
          FinanceInput('Amount ${f._currencyCode}'.trim(), line.amountCtrl,
              number: true, focus: line.amountFocusNode, locked: locked, onChanged: (_) => f._edit(() {})),
          FinanceField(party ? 'Party amount' : 'Base amount',
              line.amount <= 0
                  ? null
                  : party
                      ? view.money(line.amount * f._partyRateFor(line), line.accountCurrency)
                      : view.money(line.amount * f._baseRate, f._baseCcy))),
      if (line.autoCreatesBill) ...[
        const SizedBox(height: DocumentUi.xs),
        DocumentText(
            line.accountNature == 'Customer'
                ? 'Creates a new receivable for this customer.'
                : 'Creates a new payable for this supplier.',
            color: muted,
            size: DocumentUi.label),
      ],
      if (line.canOptIntoSettlement) ...[
        SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: line.settleAgainstBill,
            title: const DocumentText('Settle against an existing bill'),
            onChanged: locked
                ? null
                : (v) => f._edit(() {
                      line.settleAgainstBill = v;
                      if (!v) line.selectedBill = null;
                    })),
        if (line.settleAgainstBill)
          FinanceField('Bill', line.selectedBill?['trans_no'] as String?,
              placeholder: 'Choose a bill',
              icon: Icons.search,
              tap: locked ? null : () => f._whileResolving(() => f._pickBillTouch(line))),
      ],
      if (!locked || line.remarksCtrl.text.isNotEmpty) ...[
        space,
        FinanceInput('Line remarks', line.remarksCtrl, locked: locked),
      ],
    ]));
  }
}

class _JournalReference extends StatelessWidget {
  const _JournalReference(this.view);
  final _TouchJournal view;
  @override
  Widget build(BuildContext context) {
    final f = view.form;
    final locked = !view.canSave;
    return DocumentSection(
        Icons.description_outlined,
        'Reference & remarks',
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          FinancePair(
              FinanceInput('Reference no.', f._refNoCtrl, locked: locked, onChanged: (_) => f._edit(() {})),
              FinanceField('Reference date', f._refDate == null ? null : f._displayDate(f._refDate),
                  icon: Icons.calendar_today_outlined,
                  placeholder: 'Select date',
                  tap: locked ? null : f._pickRefDate,
                  clear: () => f._edit(() => f._refDate = null))),
          space,
          FinanceInput('Remarks', f._remarksCtrl, locked: locked, onChanged: f._onHeaderRemarks),
        ]),
        note: [f._refNoCtrl.text, f._remarksCtrl.text].where((s) => s.isNotEmpty).join(' · '));
  }
}

class _JournalReview extends StatelessWidget {
  const _JournalReview(this.view, {required this.changed, required this.online});
  final _TouchJournal view;
  final bool changed, online;

  @override
  Widget build(BuildContext context) {
    final f = view.form;
    final lines = f._lines.where((l) => l.amount > 0).toList();
    final approvable = view.canApprove && online && f._isBalanced && (f._transNo == null ? view.canSave : !changed);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FinanceReviewPanel(
          title: 'Journal voucher',
          total: view.money(f._totalDr),
          equivalent: view.balance,
          number: f._transNo),
      DocumentPair('Date', f._displayDate(f._transDate)),
      if (f._currencyCode.isNotEmpty && f._currencyCode != f._baseCcy)
        DocumentPair('1 ${f._currencyCode}', '${f._baseRateCtrl.text} ${f._baseCcy}'),
      if (f._refNoCtrl.text.isNotEmpty) DocumentPair('Reference', f._refNoCtrl.text),
      if (f._refDate != null) DocumentPair('Reference date', f._displayDate(f._refDate)),
      if (f._remarksCtrl.text.isNotEmpty) DocumentPair('Remarks', f._remarksCtrl.text),
      const Divider(color: border),
      for (final l in lines) ...[
        DocumentPair.amount('${l.natureDrCr == 'DR' ? 'Dr' : 'Cr'} ${l.accountDisplay.isEmpty ? 'Missing account' : l.accountDisplay}',
            view.money(l.amount)),
        if (l.settleAgainstBill && l.selectedBill != null)
          DocumentText('Settles bill ${l.selectedBill!['trans_no']}', color: muted, size: DocumentUi.label),
      ],
      DocumentPair.amount('Total debit', view.money(f._totalDr)),
      DocumentPair.amount('Total credit', view.money(f._totalCr)),
      if (!f._isBalanced) const DocumentNote('Debit and credit totals must match before saving.'),
      if (changed && view.canApprove) const DocumentNote('Save your changes before approving this draft.'),
      if (!online && view.canApprove && !f._isPosted) const DocumentNote('Approval needs an online connection.'),
      space,
      if (view.canSave)
        DocumentAction('Save draft', f._isBalanced ? () => Navigator.pop(context, _JournalAction.save) : null,
            icon: Icons.save_outlined),
      if (approvable) ...[
        const SizedBox(height: DocumentUi.sm),
        OutlinedButton(
            style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, DocumentUi.target),
                shape: DocumentUi.fieldShape,
                side: const BorderSide(color: green)),
            onPressed: () => Navigator.pop(context, _JournalAction.approve),
            child: Text(f._transNo == null ? 'Save & approve' : 'Approve voucher')),
      ],
      Wrap(alignment: WrapAlignment.spaceEvenly, children: [
        if (f._transNo != null)
          TextButton.icon(
              onPressed: () => Navigator.pop(context, _JournalAction.print),
              icon: const Icon(Icons.print_outlined),
              label: const Text('Print / PDF')),
        if (view.canCopy)
          TextButton.icon(
              onPressed: () => Navigator.pop(context, _JournalAction.copy),
              icon: const Icon(Icons.copy_outlined),
              label: const Text('Copy to new')),
        if (f._isPosted && view.canApprove)
          TextButton.icon(
              onPressed: () => Navigator.pop(context, _JournalAction.reverse),
              icon: const Icon(Icons.undo),
              label: const Text('Reverse')),
      ]),
      TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(view.canSave ? 'Back to editing' : 'Close review')),
    ]);
  }
}
