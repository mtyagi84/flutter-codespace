part of 'expense_voucher_entry_screen.dart';

enum _ExpenseAction { save, approve, print, copy, reverse }

class _TouchExpense extends StatelessWidget {
  const _TouchExpense(this.form,
      {required this.format,
      required this.canSave,
      required this.canApprove,
      required this.canCopy,
      required this.canReverse});
  final _ExpenseVoucherEntryScreenState form;
  final String format;
  final bool canSave, canApprove, canCopy, canReverse;

  String money(double v, [String? unit]) => '${unit ?? form._currencyCode} ${AppNumberFormat.amount(v, format)}'.trim();

  @override
  Widget build(BuildContext context) {
    final f = form;
    return FinanceForm(
        title: f._notice ?? (f._locked ? 'Net payable' : 'Net payable · preview'),
        total: money(f._netPayable),
        equivalent: f._totalAdd > 0 || f._totalDeduct > 0 ? 'Expenses ${money(f._totalExpense)}' : null,
        busy: f._saving || f._approving || f._printing || f._reversing || f._resolving,
        review: () => f._reviewTouch(this),
        children: [
          if (f._transNo != null && !f._locked)
            Align(
                alignment: Alignment.centerLeft,
                child: PendingSyncBadge(documentType: 'EXPENSE_VOUCHER', documentId: f._transNo!)),
          _ExpenseHeader(this),
          space,
          Row(children: [
            const Expanded(child: DocumentText('Expense lines', bold: true, size: DocumentUi.title)),
            if (canSave)
              TextButton.icon(onPressed: f._addTouchLine, icon: const Icon(Icons.add), label: const Text('Add line')),
          ]),
          for (var i = 0; i < f._lines.length; i++) ...[
            _ExpenseLine(this, f._lines[i], i, key: ObjectKey(f._lines[i])),
            space,
          ],
          _ExpenseTotals(this),
          space,
          DocumentSection(
              Icons.description_outlined,
              'Remarks',
              FinanceInput('Remarks', f._remarksCtrl, locked: !canSave, onChanged: (_) => f._edit(() {})),
              note: f._remarksCtrl.text),
        ]);
  }
}

class _ExpenseHeader extends StatelessWidget {
  const _ExpenseHeader(this.view);
  final _TouchExpense view;

  Future<void> _supplier(BuildContext context) async {
    final f = view.form;
    final chosen = await DocumentPicker<Map<String, dynamic>>(
            rows: f._supplierAccounts,
            title: 'Supplier',
            label: FinanceAccountPicker.displayString,
            detail: (a) => (a['rim_currencies'] as Map<String, dynamic>?)?['currency_id'] as String? ?? '')
        .pick(context);
    if (!context.mounted || chosen == null || chosen['id'] == f._supplierId) return;
    await f._whileResolving(() => f._onSupplierSelected(chosen));
  }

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
            rows: f._accessibleLocations, title: 'Location', label: (l) => l['location_name'] as String? ?? '')
        .pick(context);
    if (!context.mounted || chosen == null) return;
    f._edit(() => f._locationId = chosen['id'] as String);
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
      FinanceField('Supplier', f._supplierDisplay.isEmpty ? null : f._supplierDisplay,
          placeholder: 'Search by name or code', icon: Icons.search, tap: locked ? null : () => _supplier(context)),
      space,
      FinancePair(
          FinanceInput('Supplier bill no.', f._billNoCtrl,
              locked: locked, requiredValue: true, onChanged: (_) => f._edit(() {})),
          FinanceField('Bill date', f._billDate == null ? null : f._displayDate(f._billDate),
              icon: Icons.calendar_today_outlined,
              placeholder: 'Select date',
              tap: locked ? null : f._pickBillDate)),
      space,
      FinancePair(
          FinanceField('Voucher date', f._displayDate(f._transDate),
              icon: Icons.calendar_today_outlined, tap: locked ? null : () => f._whileResolving(f._pickDate)),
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

class _ExpenseLine extends StatelessWidget {
  const _ExpenseLine(this.view, this.line, this.index, {super.key});
  final _TouchExpense view;
  final _ExpenseLineRow line;
  final int index;

  Future<void> _account(BuildContext context) async {
    final f = view.form;
    final chosen = await DocumentPicker<Map<String, dynamic>>(
            rows: f._expenseAccounts,
            title: 'Expense account',
            label: FinanceAccountPicker.displayString,
            detail: (a) => (a['parent'] as Map<String, dynamic>?)?['account_name'] as String? ?? '')
        .pick(context);
    if (!context.mounted || chosen == null || chosen['id'] == line.accountId) return;
    await f._whileResolving(() => f._onLineAccountSelected(line, chosen));
  }

  Future<void> _tax(BuildContext context) async {
    final f = view.form;
    final chosen = await DocumentPicker<Map<String, dynamic>>(
            rows: [const {'id': ''}, ...f._taxGroups],
            title: 'Tax group',
            label: (g) => g['id'] == '' ? 'No tax' : '${g['group_code']} — ${g['group_name']}')
        .pick(context);
    if (!context.mounted || chosen == null) return;
    if (chosen['id'] == '') {
      f._clearLineTaxGroup(line);
    } else if (chosen['id'] != line.taxGroupId) {
      await f._whileResolving(() => f._onLineTaxGroupSelected(line, chosen));
    }
  }

  @override
  Widget build(BuildContext context) {
    final f = view.form;
    final locked = !view.canSave;
    final add = f._lineAddAmount(line), deduct = f._lineDeductAmount(line);
    return DocumentPanel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: DocumentText('Line ${index + 1}', bold: true)),
        if (!locked && f._lines.length > 1)
          IconButton(
              tooltip: 'Remove line',
              onPressed: () => f._removeLine(line),
              icon: const Icon(Icons.delete_outline, color: DocumentUi.warning)),
      ]),
      FinanceField('Expense account', line.accountDisplay.isEmpty ? null : line.accountDisplay,
          placeholder: 'Search by name or code', icon: Icons.search, tap: locked ? null : () => _account(context)),
      space,
      FinancePair(
          FinanceInput('Amount ${f._currencyCode}'.trim(), line.amountCtrl,
              number: true, focus: line.amountFocusNode, locked: locked, onChanged: (_) => f._edit(() {})),
          FinanceField('Tax group', line.taxGroupDisplay.isEmpty ? (locked ? null : 'No tax') : line.taxGroupDisplay,
              tap: locked ? null : () => _tax(context))),
      if (add > 0 || deduct > 0)
        Padding(
            padding: const EdgeInsets.only(top: DocumentUi.xs),
            child: DocumentText(
                [if (add > 0) 'Tax + ${view.money(add)}', if (deduct > 0) 'Withheld − ${view.money(deduct)}'].join(' · '),
                color: muted,
                size: DocumentUi.label)),
      if (!locked || line.remarksCtrl.text.isNotEmpty) ...[
        space,
        FinanceInput('Line remarks', line.remarksCtrl, locked: locked),
      ],
    ]));
  }
}

class _ExpenseTotals extends StatelessWidget {
  const _ExpenseTotals(this.view);
  final _TouchExpense view;
  @override
  Widget build(BuildContext context) {
    final f = view.form;
    return DocumentPanel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      DocumentPair.amount('Expenses', view.money(f._totalExpense)),
      if (f._totalAdd > 0) DocumentPair.amount('Tax added', view.money(f._totalAdd)),
      if (f._totalDeduct > 0) DocumentPair.amount('Tax withheld', '− ${view.money(f._totalDeduct)}'),
      const Divider(color: border),
      DocumentPair.amount('Net payable', view.money(f._netPayable)),
      if (!f._locked)
        const DocumentText('Tax is a preview. The server confirms it at approval.', color: muted, size: DocumentUi.label),
    ]));
  }
}

class _ExpenseReview extends StatelessWidget {
  const _ExpenseReview(this.view, {required this.changed, required this.online});
  final _TouchExpense view;
  final bool changed, online;

  @override
  Widget build(BuildContext context) {
    final f = view.form;
    final approvable = view.canApprove && online && (f._transNo == null ? view.canSave : !changed);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FinanceReviewPanel(
          title: 'Expense voucher',
          total: view.money(f._netPayable),
          equivalent: f._locked ? 'Net payable' : 'Net payable · preview',
          number: f._transNo),
      DocumentPair('Supplier', f._supplierDisplay.isEmpty ? 'Not selected' : f._supplierDisplay),
      DocumentPair('Bill', [f._billNoCtrl.text, if (f._billDate != null) f._displayDate(f._billDate)].where((s) => s.isNotEmpty).join(' · ')),
      DocumentPair('Voucher date', f._displayDate(f._transDate)),
      if (f._currencyCode.isNotEmpty && f._currencyCode != f._baseCcy)
        DocumentPair('1 ${f._currencyCode}', '${f._baseRateCtrl.text} ${f._baseCcy}'),
      if (f._remarksCtrl.text.isNotEmpty) DocumentPair('Remarks', f._remarksCtrl.text),
      const Divider(color: border),
      for (final l in f._lines.where((l) => l.amount > 0)) ...[
        DocumentPair.amount(l.accountDisplay.isEmpty ? 'Missing account' : l.accountDisplay, view.money(l.amount)),
        if (l.taxGroupDisplay.isNotEmpty) DocumentText(l.taxGroupDisplay, color: muted, size: DocumentUi.label),
      ],
      DocumentPair.amount('Expenses', view.money(f._totalExpense)),
      if (f._totalAdd > 0) DocumentPair.amount('Tax added', view.money(f._totalAdd)),
      if (f._totalDeduct > 0) DocumentPair.amount('Tax withheld', '− ${view.money(f._totalDeduct)}'),
      DocumentPair.amount('Net payable', view.money(f._netPayable)),
      if (changed && view.canApprove) const DocumentNote('Save your changes before approving this draft.'),
      if (!online && view.canApprove && !f._locked) const DocumentNote('Approval needs an online connection.'),
      if (f._locked && f._postedVoucherNo != null) DocumentPair('Posted as', f._postedVoucherNo!),
      space,
      if (view.canSave)
        DocumentAction('Save draft', () => Navigator.pop(context, _ExpenseAction.save), icon: Icons.save_outlined),
      if (approvable) ...[
        const SizedBox(height: DocumentUi.sm),
        OutlinedButton(
            style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, DocumentUi.target),
                shape: DocumentUi.fieldShape,
                side: const BorderSide(color: green)),
            onPressed: () => Navigator.pop(context, _ExpenseAction.approve),
            child: Text(f._transNo == null ? 'Save & approve' : 'Approve voucher')),
      ],
      Wrap(alignment: WrapAlignment.spaceEvenly, children: [
        if (f._transNo != null)
          TextButton.icon(
              onPressed: () => Navigator.pop(context, _ExpenseAction.print),
              icon: const Icon(Icons.print_outlined),
              label: const Text('Print / PDF')),
        if (view.canCopy)
          TextButton.icon(
              onPressed: () => Navigator.pop(context, _ExpenseAction.copy),
              icon: const Icon(Icons.copy_outlined),
              label: const Text('Copy to new')),
        if (view.canReverse)
          TextButton.icon(
              onPressed: () => Navigator.pop(context, _ExpenseAction.reverse),
              icon: const Icon(Icons.undo),
              label: const Text('Reverse')),
      ]),
      TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(view.canSave ? 'Back to editing' : 'Close review')),
    ]);
  }
}
