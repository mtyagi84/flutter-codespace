part of 'contra_voucher_entry_screen.dart';

enum _ContraAction { save, approve, print, copy, reverse }

class _TouchContra extends StatelessWidget {
  const _TouchContra(this.form,
      {required this.format, required this.canSave, required this.canApprove, required this.canCopy});
  final _ContraVoucherEntryScreenState form;
  final String format;
  final bool canSave, canApprove, canCopy;

  String money(double v, String unit) => '$unit ${AppNumberFormat.amount(v, format)}'.trim();
  String get from => money(form._fromAmount, form._fromCurrency);
  String? get received => form._toAccountId == null || form._toAmountEntered <= 0
      ? null
      : 'Receives ${money(form._toAmountEntered, form._toCurrency)}';

  @override
  Widget build(BuildContext context) {
    final f = form;
    return FinanceForm(
        title: f._notice ?? f._flavorLabel,
        total: from,
        equivalent: received,
        busy: f._saving || f._approving || f._printing || f._resolving,
        review: () => f._reviewTouch(this),
        children: [
          if (f._transNo != null && !f._isPosted)
            Align(
                alignment: Alignment.centerLeft,
                child: PendingSyncBadge(documentType: 'FINANCE_VOUCHER', documentId: f._transNo!)),
          if (f._reversalOfTransNo != null) ...[
            DocumentNote('Reversal of ${f._reversalOfTransNo}. Check the date and amounts before saving.'),
            space,
          ],
          _ContraHeader(this),
          space,
          _ContraSide(this, from: true),
          if (canSave && f._fromAccountId != null && f._toAccountId != null)
            Center(
                child: TextButton.icon(
                    onPressed: () => f._whileResolving(f._swapFromTo),
                    icon: const Icon(Icons.swap_vert),
                    label: const Text('Swap from and to')))
          else
            space,
          _ContraSide(this, from: false),
          _ContraRates(this),
          if (f._gapExists) ...[space, _ContraDifference(this)],
          space,
          DocumentSection(
              Icons.description_outlined,
              'Remarks',
              FinanceInput('Remarks', f._remarksCtrl, locked: !canSave, onChanged: (_) => f._edit(() {})),
              note: f._remarksCtrl.text),
        ]);
  }
}

class _ContraHeader extends StatelessWidget {
  const _ContraHeader(this.view);
  final _TouchContra view;

  Future<void> _location(BuildContext context) async {
    final f = view.form;
    final chosen = await DocumentPicker<Map<String, dynamic>>(
            rows: f._accessibleLocations, title: 'Location', label: (l) => l['location_name'] as String? ?? '')
        .pick(context);
    if (!context.mounted || chosen == null) return;
    f._edit(() => f._locationId = chosen['id'] as String);
    await f._whileResolving(f._refreshRates);
  }

  @override
  Widget build(BuildContext context) {
    final f = view.form;
    final locked = !view.canSave;
    final location = f._accessibleLocations.where((l) => l['id'] == f._locationId).firstOrNull;
    return DocumentPanel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FinancePair(
          FinanceField('Date', f._displayDate(f._transDate),
              icon: Icons.calendar_today_outlined, tap: locked ? null : () => f._whileResolving(f._pickDate)),
          FinanceInput('Reference no.', f._refNoCtrl, locked: locked, onChanged: (_) => f._edit(() {}))),
      space,
      FinanceField('Reference date', f._refDate == null ? null : f._displayDate(f._refDate),
          icon: Icons.calendar_today_outlined,
          placeholder: 'Select date',
          tap: locked ? null : f._pickRefDate,
          clear: () => f._edit(() => f._refDate = null)),
      if (f._interLocationModel == 'INTER_ENTITY') ...[
        space,
        FinanceField('Location', location?['location_name'] as String? ?? (f._locationId == null ? null : '—'),
            tap: locked ? null : () => _location(context)),
      ],
    ]));
  }
}

class _ContraSide extends StatelessWidget {
  const _ContraSide(this.view, {required this.from});
  final _TouchContra view;
  final bool from;

  Future<void> _account(BuildContext context) async {
    final f = view.form;
    final other = from ? f._toAccountId : f._fromAccountId;
    final chosen = await DocumentPicker<Map<String, dynamic>>(
            rows: f._cashBankAccounts.where((a) => a['id'] != other).toList(),
            title: from ? 'Pay out from' : 'Receive into',
            label: FinanceAccountPicker.displayString,
            detail: (a) => [
                  a['account_nature'] as String? ?? '',
                  (a['rim_currencies'] as Map<String, dynamic>?)?['currency_id'] as String? ?? '',
                ].where((s) => s.isNotEmpty).join(' · '))
        .pick(context);
    if (!context.mounted || chosen == null) return;
    if (chosen['id'] == (from ? f._fromAccountId : f._toAccountId)) return;
    await f._whileResolving(() => from ? f._onFromSelected(chosen) : f._onToSelected(chosen));
  }

  @override
  Widget build(BuildContext context) {
    final f = view.form;
    final locked = !view.canSave;
    final display = from ? f._fromAccountDisplay : f._toAccountDisplay;
    final currency = from ? f._fromCurrency : f._toCurrency;
    return DocumentPanel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Icon(from ? Icons.north_east : Icons.south_west, color: green, size: DocumentUi.icon),
        gap,
        Expanded(child: DocumentText(from ? 'From · pays out' : 'To · receives', bold: true)),
      ]),
      space,
      FinanceField(currency.isEmpty ? 'Cash or bank account' : 'Cash or bank account · $currency',
          display.isEmpty ? null : display,
          placeholder: 'Search by name or code',
          icon: Icons.search,
          tap: locked ? null : () => _account(context)),
      space,
      FinanceInput(from ? 'Amount paid $currency'.trim() : 'Amount received $currency'.trim(),
          from ? f._fromAmountCtrl : f._toAmountCtrl,
          number: true,
          focus: from ? f._fromAmountFocusNode : f._toAmountFocusNode,
          locked: locked,
          onChanged: from ? f._onFromAmountChanged : f._onToAmountChanged),
      if (!from &&
          !locked &&
          f._toAmountManuallyEdited &&
          f._fromAccountId != null &&
          f._toAccountId != null &&
          f._fromAmount > 0)
        Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
                onPressed: f._resetToSystemRate,
                icon: const Icon(Icons.restart_alt),
                label: Text(f._fromCurrency == f._toCurrency ? 'Match the amount paid' : 'Use the system rate'))),
    ]));
  }
}

class _ContraRates extends StatelessWidget {
  const _ContraRates(this.view);
  final _TouchContra view;
  @override
  Widget build(BuildContext context) {
    final f = view.form;
    if (f._fromAccountId == null || f._toAccountId == null || f._fromCurrency == f._toCurrency) {
      return const SizedBox.shrink();
    }
    final err = f._locked ? null : f._rateError;
    if (err != null) {
      return Padding(
          padding: const EdgeInsets.only(top: DocumentUi.md),
          child: DocumentLoadProblem(err, () => f._whileResolving(f._refreshRates)));
    }
    final rate = f._fromToRate;
    if (rate == null) return const SizedBox.shrink();
    final disp = ContraMath.displayRate(fromCcy: f._fromCurrency, toCcy: f._toCurrency, rate: rate);
    final hasAmounts = f._fromAmount > 0 && f._toAmountEntered > 0;
    String? actual;
    var deviation = 0.0;
    if (hasAmounts) {
      final a = ContraMath.actualRate(from: f._fromAmount, to: f._toAmountEntered);
      final shown = disp.base == f._fromCurrency ? a : 1 / a;
      actual = '1 ${disp.base} = ${AppNumberFormat.amount(shown, view.format)} ${disp.quote}';
      deviation = ContraMath.deviationPercent(from: f._fromAmount, to: f._toAmountEntered, rate: rate);
    }
    return Padding(
        padding: const EdgeInsets.only(top: DocumentUi.md),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          FinancePair(
              FinanceField('System rate', '1 ${disp.base} = ${AppNumberFormat.amount(disp.value, view.format)} ${disp.quote}'),
              FinanceField('Rate from amounts', actual)),
          if (hasAmounts && deviation.abs() > 5)
            Padding(
                padding: const EdgeInsets.only(top: DocumentUi.xs),
                child: DocumentText(
                    'The amounts differ from the system rate by ${deviation.abs().toStringAsFixed(1)}%. Check for a typing mistake.',
                    color: DocumentUi.warning,
                    size: DocumentUi.label)),
        ]));
  }
}

class _ContraDifference extends StatelessWidget {
  const _ContraDifference(this.view);
  final _TouchContra view;

  Future<void> _account(BuildContext context) async {
    final f = view.form;
    final chosen = await DocumentPicker<Map<String, dynamic>>(
            rows: f._chargeAccounts,
            title: 'Book the difference to',
            label: FinanceAccountPicker.displayString,
            detail: (a) => (a['parent'] as Map<String, dynamic>?)?['account_name'] as String? ?? '')
        .pick(context);
    if (!context.mounted || chosen == null) return;
    await f._whileResolving(() => f._onChargeSelected(chosen));
  }

  @override
  Widget build(BuildContext context) {
    final f = view.form;
    return DocumentPanel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      DocumentAmountRow(DocumentText('${f._differenceTitle} · ${f._gap > 0 ? 'Debit' : 'Credit'}', bold: true), '',
          color: muted),
      DocumentText(f._differenceAmountText(), size: DocumentUi.label, color: muted),
      const SizedBox(height: DocumentUi.xs),
      const DocumentText('The amounts paid and received do not match at the system rate. Book the difference to an account.',
          size: DocumentUi.label, color: muted),
      space,
      FinanceField('Book to account', f._chargeAccountDisplay.isEmpty ? null : f._chargeAccountDisplay,
          placeholder: 'Search by name or code',
          icon: Icons.search,
          tap: view.canSave ? () => _account(context) : null),
    ]));
  }
}

class _ContraReview extends StatelessWidget {
  const _ContraReview(this.view, {required this.changed, required this.online});
  final _TouchContra view;
  final bool changed, online;

  @override
  Widget build(BuildContext context) {
    final f = view.form;
    final approvable = view.canApprove && online && (f._transNo == null ? view.canSave : !changed);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FinanceReviewPanel(title: f._flavorLabel, total: view.from, equivalent: view.received, number: f._transNo),
      DocumentPair('Date', f._displayDate(f._transDate)),
      DocumentPair('From', f._fromAccountDisplay.isEmpty ? 'Not selected' : f._fromAccountDisplay),
      DocumentPair('To', f._toAccountDisplay.isEmpty ? 'Not selected' : f._toAccountDisplay),
      DocumentPair.amount('Paid', view.money(f._fromAmount, f._fromCurrency)),
      DocumentPair.amount('Received', view.money(f._toAmountEntered, f._toCurrency)),
      if (f._gapExists) ...[
        DocumentPair.amount(f._differenceTitle, f._differenceAmountText()),
        DocumentPair('Booked to', f._chargeAccountDisplay.isEmpty ? 'Not selected' : f._chargeAccountDisplay),
      ],
      if (f._refNoCtrl.text.isNotEmpty) DocumentPair('Reference', f._refNoCtrl.text),
      if (f._refDate != null) DocumentPair('Reference date', f._displayDate(f._refDate)),
      if (f._remarksCtrl.text.isNotEmpty) DocumentPair('Remarks', f._remarksCtrl.text),
      if (changed && view.canApprove) const DocumentNote('Save your changes before approving this draft.'),
      if (!online && view.canApprove && !f._isPosted) const DocumentNote('Approval needs an online connection.'),
      space,
      if (view.canSave)
        DocumentAction('Save draft', () => Navigator.pop(context, _ContraAction.save), icon: Icons.save_outlined),
      if (approvable) ...[
        const SizedBox(height: DocumentUi.sm),
        OutlinedButton(
            style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, DocumentUi.target),
                shape: DocumentUi.fieldShape,
                side: const BorderSide(color: green)),
            onPressed: () => Navigator.pop(context, _ContraAction.approve),
            child: Text(f._transNo == null ? 'Save & approve' : 'Approve voucher')),
      ],
      Wrap(alignment: WrapAlignment.spaceEvenly, children: [
        if (f._transNo != null)
          TextButton.icon(
              onPressed: () => Navigator.pop(context, _ContraAction.print),
              icon: const Icon(Icons.print_outlined),
              label: const Text('Print / PDF')),
        if (view.canCopy)
          TextButton.icon(
              onPressed: () => Navigator.pop(context, _ContraAction.copy),
              icon: const Icon(Icons.copy_outlined),
              label: const Text('Copy to new')),
        if (f._isPosted && view.canApprove)
          TextButton.icon(
              onPressed: () => Navigator.pop(context, _ContraAction.reverse),
              icon: const Icon(Icons.undo),
              label: const Text('Reverse')),
      ]),
      TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(view.canSave ? 'Back to editing' : 'Close review')),
    ]);
  }
}
