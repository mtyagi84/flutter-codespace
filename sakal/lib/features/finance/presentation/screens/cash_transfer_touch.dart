part of 'cash_transfer_entry_screen.dart';

enum _TransferAction { save, approve, print }

class _TouchTransfer extends StatelessWidget {
  const _TouchTransfer(this.form, {required this.format, required this.canSave, required this.canApprove});
  final _CashTransferEntryScreenState form;
  final String format;
  final bool canSave, canApprove;

  String get amount => '${form._currencyCode} ${AppNumberFormat.amount(form._amount, format)}'.trim();
  String get route => [
        form._locationName(form._fromLocationId),
        form._locationName(form._toLocationId),
      ].map((s) => s.isEmpty ? '—' : s).join(' → ');

  @override
  Widget build(BuildContext context) {
    final f = form;
    final locked = !canSave;
    final currencyLocked = locked || f._accountCurrencyCode.isNotEmpty;
    final toBase = f._currencyCode.isNotEmpty && f._currencyCode != f._baseCcy;
    final toLocal = f._currencyCode.isNotEmpty && f._currencyCode != f._localCcy && f._localCcy != f._baseCcy;
    Widget rate(String to, TextEditingController c) =>
        FinanceInput('1 ${f._currencyCode} = ? $to', c, number: true, locked: locked, onChanged: (_) => f._edit(() {}));
    return FinanceForm(
        title: f._notice ?? 'Amount sent',
        total: amount,
        equivalent: route,
        busy: f._saving || f._approving || f._printing || f._resolving,
        review: () => f._reviewTouch(this),
        children: [
          if (f._transferNo != null && f._status == 'DRAFT')
            Align(
                alignment: Alignment.centerLeft,
                child: PendingSyncBadge(documentType: 'CASH_TRANSFER', documentId: f._transferNo!)),
          if (f._status == 'APPROVED') ...[
            const DocumentNote('Approved. The money is in transit until the receiving location records a receipt.'),
            space,
          ],
          if (f._status == 'RECEIVED' && f._receiptNo != null) ...[
            DocumentNote('Received with cash transfer receipt ${f._receiptNo}.'),
            space,
          ],
          DocumentPanel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            FinanceField('Date', f._displayDate(f._transferDate),
                icon: Icons.calendar_today_outlined, tap: locked ? null : () => f._whileResolving(f._pickDate)),
            space,
            FinanceField('Sending location', f._locationName(f._fromLocationId),
                placeholder: 'Select location', tap: locked ? null : () => f._pickLocation(context, from: true)),
            space,
            FinanceField('Receiving location', f._locationName(f._toLocationId),
                placeholder: 'Select location', tap: locked ? null : () => f._pickLocation(context, from: false)),
          ])),
          space,
          DocumentPanel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            FinanceField(
                f._accountCurrencyCode.isEmpty ? 'Paid from (cash or bank)' : 'Paid from · ${f._accountCurrencyCode}',
                f._accountDisplay.isEmpty ? null : f._accountDisplay,
                placeholder: 'Search by name or code',
                icon: Icons.search,
                tap: locked ? null : () => f._pickAccount(context)),
            space,
            FinancePair(
                FinanceInput('Amount sent ${f._currencyCode}'.trim(), f._amountCtrl,
                    number: true, locked: locked, onChanged: (_) => f._edit(() {})),
                FinanceField('Currency', f._currencyCode.isEmpty ? null : f._currencyCode,
                    placeholder: 'Select currency', tap: currencyLocked ? null : () => f._pickCurrency(context))),
            if (toBase || toLocal) ...[
              space,
              if (toBase && toLocal)
                FinancePair(rate(f._baseCcy, f._baseRateCtrl), rate(f._localCcy, f._localRateCtrl))
              else if (toBase)
                rate(f._baseCcy, f._baseRateCtrl)
              else
                rate(f._localCcy, f._localRateCtrl),
            ],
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
        ]);
  }
}

class _TransferReview extends StatelessWidget {
  const _TransferReview(this.view, {required this.changed, required this.online});
  final _TouchTransfer view;
  final bool changed, online;

  @override
  Widget build(BuildContext context) {
    final f = view.form;
    final local = f._transferNo?.startsWith('LOCAL-') ?? false;
    final approvable =
        view.canApprove && online && !local && f._status == 'DRAFT' && (f._transferNo == null ? view.canSave : !changed);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FinanceReviewPanel(title: 'Cash transfer', total: view.amount, equivalent: view.route, number: f._transferNo),
      DocumentPair('Date', f._displayDate(f._transferDate)),
      DocumentPair('Status', f._statusLabel),
      DocumentPair('Paid from', f._accountDisplay.isEmpty ? 'Not selected' : f._accountDisplay),
      if (f._currencyCode.isNotEmpty && f._currencyCode != f._baseCcy)
        DocumentPair('1 ${f._currencyCode}', '${f._baseRateCtrl.text} ${f._baseCcy}'),
      if (f._referenceCtrl.text.isNotEmpty) DocumentPair('Reference', f._referenceCtrl.text),
      if (f._remarksCtrl.text.isNotEmpty) DocumentPair('Remarks', f._remarksCtrl.text),
      if (changed && view.canApprove) const DocumentNote('Save your changes before approving this draft.'),
      if (local && view.canApprove) const DocumentNote('This draft was saved offline. Sync it before approving.'),
      if (!online && view.canApprove && f._status == 'DRAFT') const DocumentNote('Approval needs an online connection.'),
      space,
      if (view.canSave)
        DocumentAction('Save draft', () => Navigator.pop(context, _TransferAction.save), icon: Icons.save_outlined),
      if (approvable) ...[
        const SizedBox(height: DocumentUi.sm),
        OutlinedButton(
            style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, DocumentUi.target),
                shape: DocumentUi.fieldShape,
                side: const BorderSide(color: green)),
            onPressed: () => Navigator.pop(context, _TransferAction.approve),
            child: Text(f._transferNo == null ? 'Save & approve' : 'Approve transfer')),
      ],
      if (f._transferNo != null && !local)
        TextButton.icon(
            onPressed: () => Navigator.pop(context, _TransferAction.print),
            icon: const Icon(Icons.print_outlined),
            label: const Text('Print / PDF')),
      TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(view.canSave ? 'Back to editing' : 'Close review')),
    ]);
  }
}
