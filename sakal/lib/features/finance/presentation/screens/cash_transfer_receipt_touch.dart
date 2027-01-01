part of 'cash_transfer_receipt_entry_screen.dart';

enum _ReceiptAction { save, approve, print }

class _TouchReceipt extends StatelessWidget {
  const _TouchReceipt(this.form, {required this.format, required this.canSave, required this.canApprove});
  final _CashTransferReceiptEntryScreenState form;
  final String format;
  final bool canSave, canApprove;

  String money(double v, String unit) => '$unit ${AppNumberFormat.amount(v, format)}'.trim();
  String get amount => form._transfer == null ? '—' : money(form._amount, form._currencyCode);
  String? get route => form._transfer == null ? null : '${form._fromName} → ${form._toName}';

  Future<void> _transfer(BuildContext context) async {
    final f = form;
    final chosen = await DocumentPicker<Map<String, dynamic>>(
            rows: f._receivable,
            title: 'Transfer to receive',
            label: (t) => t['transfer_no'] as String? ?? '',
            detail: (t) => [
                  (t['from_location'] as Map<String, dynamic>?)?['location_name'] as String? ?? '',
                  money((t['amount'] as num? ?? 0).toDouble(),
                      (t['currency'] as Map<String, dynamic>?)?['currency_id'] as String? ?? ''),
                  t['transfer_date'] as String? ?? '',
                ].where((s) => s.isNotEmpty).join(' · '))
        .pick(context);
    if (!context.mounted || chosen == null) return;
    f._onTransferPicked(_CashTransferReceiptEntryScreenState._key(chosen));
  }

  Future<void> _account(BuildContext context) async {
    final f = form;
    final chosen = await DocumentPicker<Map<String, dynamic>>(
            rows: f._accountsForCurrency,
            title: 'Received into',
            label: FinanceAccountPicker.displayString,
            detail: (a) => a['account_nature'] as String? ?? '')
        .pick(context);
    if (!context.mounted || chosen == null) return;
    f._edit(() {
      f._accountId = chosen['id'] as String?;
      f._accountDisplay = FinanceAccountPicker.displayString(chosen);
    });
  }

  @override
  Widget build(BuildContext context) {
    final f = form;
    final locked = !canSave;
    final picking = f._isNew && !locked;
    return FinanceForm(
        title: f._notice ?? 'Amount received',
        total: amount,
        equivalent: route,
        busy: f._saving || f._approving || f._printing,
        review: f._transfer == null ? null : () => f._reviewTouch(this),
        children: [
          if (picking && f._receivable.isEmpty)
            const DocumentNote('No approved cash transfers are waiting to be received at your locations.')
          else
            DocumentPanel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              FinanceField('Transfer', f._sourceTransferNo.isEmpty ? null : f._sourceTransferNo,
                  placeholder: 'Choose a transfer to receive',
                  icon: Icons.search,
                  tap: picking ? () => _transfer(context) : null),
              if (f._transfer != null) ...[
                space,
                DocumentPair('From', f._fromName.isEmpty ? '—' : f._fromName),
                DocumentPair('To', f._toName.isEmpty ? '—' : f._toName),
                DocumentPair.amount('Amount', amount),
                if (f._sourceTransferDate.isNotEmpty) DocumentPair('Sent on', f._sourceTransferDate),
              ],
            ])),
          if (f._transfer != null) ...[
            space,
            DocumentPanel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              FinanceField('Date received', f._displayDate(f._receiptDate),
                  icon: Icons.calendar_today_outlined, tap: locked ? null : f._pickDate),
              space,
              FinanceField(
                  f._currencyCode.isEmpty ? 'Received into' : 'Received into · ${f._currencyCode}',
                  f._accountDisplay.isEmpty ? null : f._accountDisplay,
                  placeholder: 'Search by name or code',
                  icon: Icons.search,
                  tap: locked ? null : () => _account(context)),
            ])),
            space,
            DocumentSection(
                Icons.description_outlined,
                'Reference & remarks',
                Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  FinanceInput('Reference no.', f._referenceCtrl, locked: locked, onChanged: (_) => f._edit(() {})),
                  space,
                  FinanceInput('Remarks', f._remarksCtrl, locked: locked, onChanged: (_) => f._edit(() {})),
                ]),
                note: [f._referenceCtrl.text, f._remarksCtrl.text].where((s) => s.isNotEmpty).join(' · ')),
          ],
        ]);
  }
}

class _ReceiptReview extends StatelessWidget {
  const _ReceiptReview(this.view, {required this.changed});
  final _TouchReceipt view;
  final bool changed;

  @override
  Widget build(BuildContext context) {
    final f = view.form;
    final approvable = view.canApprove && !f._locked && (f._receiptNo == null ? view.canSave : !changed);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FinanceReviewPanel(title: 'Cash transfer receipt', total: view.amount, equivalent: view.route, number: f._receiptNo),
      DocumentPair('Transfer', f._sourceTransferNo),
      DocumentPair('Date received', f._displayDate(f._receiptDate)),
      DocumentPair('Received into', f._accountDisplay.isEmpty ? 'Not selected' : f._accountDisplay),
      if (f._referenceCtrl.text.isNotEmpty) DocumentPair('Reference', f._referenceCtrl.text),
      if (f._remarksCtrl.text.isNotEmpty) DocumentPair('Remarks', f._remarksCtrl.text),
      if (changed && view.canApprove) const DocumentNote('Save your changes before approving this draft.'),
      space,
      if (view.canSave)
        DocumentAction('Save draft', () => Navigator.pop(context, _ReceiptAction.save), icon: Icons.save_outlined),
      if (approvable) ...[
        const SizedBox(height: DocumentUi.sm),
        OutlinedButton(
            style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, DocumentUi.target),
                shape: DocumentUi.fieldShape,
                side: const BorderSide(color: green)),
            onPressed: () => Navigator.pop(context, _ReceiptAction.approve),
            child: Text(f._receiptNo == null ? 'Save & approve' : 'Approve receipt')),
      ],
      if (f._receiptNo != null)
        TextButton.icon(
            onPressed: () => Navigator.pop(context, _ReceiptAction.print),
            icon: const Icon(Icons.print_outlined),
            label: const Text('Print / PDF')),
      TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(view.canSave ? 'Back to editing' : 'Close review')),
    ]);
  }
}
