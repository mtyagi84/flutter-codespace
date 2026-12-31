part of 'purchase_invoice_entry_screen.dart';

extension _BillPhoneActions on _PurchaseInvoiceEntryScreenState {
  void _change([VoidCallback? update]) => _updatePhone(() {
        update?.call();
        _dirty = true;
      });

  String _money(num value) => AppNumberFormat.amount(value.toDouble(),
      ref.read(sessionProvider)?.numberFormat ?? 'INTERNATIONAL');

  Future<void> _problem(String message) async {
    if (_alertOpen || !mounted) return;
    FocusScope.of(context).unfocus();
    _alertOpen = true;
    try {
      await showDialog<bool>(
          context: context,
          builder: (_) => DocumentProblemDialog(title: 'Check purchase bill', message: message));
    } finally {
      _alertOpen = false;
    }
  }

  Future<bool?> _confirmApproval() async {
    if (_dirty && !_editable) {
      await _problem('Reopen the bill to approve the saved version.');
      return false;
    }
    return drawer<bool>(
        context,
        'Approve purchase bill',
        (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              DocumentPair('Bill', _invoiceNo!),
              DocumentPair('Supplier', _supplierDisplay ?? ''),
              DocumentPair('Supplier invoice', _supplierInvoiceNoCtrl.text.trim()),
              DocumentPair('Goods receipts', '${_selectedGrnKeys.length}'),
              DocumentPair.amount(
                  'Total', '${_invoiceCurrencyCode ?? ''} ${_money(_taxableAmount + _taxAmount)}'.trim()),
              space,
              DocumentNote(_dirty
                  ? 'Your changes are saved first. Approval clears the purchase accrual, posts input VAT and the supplier payable to Finance, and locks the bill.'
                  : 'Approval clears the purchase accrual, posts input VAT and the supplier payable to Finance, and locks the bill.'),
              space,
              DocumentAction('Approve bill', () => Navigator.pop(c, true), icon: Icons.check),
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            ]));
  }

  Future<void> _submit({bool approve = false}) async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    _actionError = null;
    if (approve) {
      await _approveInvoice();
    } else {
      await _saveDraft();
    }
    if (mounted && _actionError != null) await _problem(_actionError!);
  }

  Future<void> _pickSupplier() async {
    if (!_editable || _busy) return;
    if (_selectedGrnKeys.isNotEmpty) {
      await _problem('Untick the goods receipts before changing the supplier.');
      return;
    }
    final s = await DocumentPicker<Map<String, dynamic>>(
      rows: _suppliers,
      title: 'Supplier',
      label: (s) => '[${s['account_code']}] ${s['account_name']}',
    ).pick(context);
    if (s == null || !mounted || s['id'] == _supplierId) return;
    await _onSupplierSelected(s);
  }
}

class _BillPhone extends StatelessWidget {
  const _BillPhone(
      {required this.page, required this.edit, required this.save, required this.approve, required this.offline});
  final _PurchaseInvoiceEntryScreenState page;
  final bool edit, save, approve, offline;

  @override
  Widget build(BuildContext context) {
    final ready = !page._loading && page._error == null && !offline;
    return DocumentWorkspace(
        child: SafeArea(
            top: false,
            bottom: false,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(
                  child: page._loading
                      ? const DocumentLoading()
                      : page._error != null
                          ? DocumentLoadProblem(page._error!, page._init)
                          : offline
                              ? const Padding(
                                  padding: EdgeInsets.all(DocumentUi.edge),
                                  child: Center(
                                      child: DocumentNote(
                                          'Purchase bills need a connection: they check each goods receipt’s billing status live. Reconnect to continue.')))
                              : _BillForm(page, edit)),
              if (ready) _BillFooter(page, save, approve),
            ])));
  }
}

class _BillForm extends StatelessWidget {
  const _BillForm(this.page, this.edit);
  final _PurchaseInvoiceEntryScreenState page;
  final bool edit;

  @override
  Widget build(BuildContext context) => AbsorbPointer(
        absorbing: page._saving || page._approving,
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: DocumentUi.inset.copyWith(top: DocumentUi.md, bottom: DocumentUi.xl),
          children: [
            _BillTop(page, edit),
            space,
            _BillGrns(page, edit),
            space,
            _BillAmounts(page, edit),
            if (page._status == 'APPROVED' && page._postedVoucherNo != null) ...[
              space,
              DocumentSection(Icons.account_balance_outlined, 'Posted journal entries', _BillPosted(page),
                  note: page._postedVoucherNo),
            ],
          ],
        ),
      );
}

class _BillChoice extends StatelessWidget {
  const _BillChoice(this.label, this.value, this.tap,
      {super.key, this.icon = Icons.expand_more});
  final String label, value;
  final VoidCallback? tap;
  final IconData icon;
  @override
  Widget build(BuildContext context) => InkWell(
      onTap: tap,
      borderRadius: BorderRadius.circular(DocumentUi.fieldRadius),
      child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: DocumentUi.target),
          child: Row(children: [
            Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              DocumentText(label, size: DocumentUi.label, color: muted),
              DocumentText(value.isEmpty ? (tap == null ? '—' : 'Select') : value,
                  bold: true, color: tap == null ? ink : green, lines: 3),
            ])),
            if (tap != null) Icon(icon, size: DocumentUi.smallIcon, color: green),
          ])));
}

class _BillInput extends StatelessWidget {
  const _BillInput(this.page, this.label, this.controller, this.edit,
      {super.key, this.numeric = true, this.lines = 1});
  final _PurchaseInvoiceEntryScreenState page;
  final TextEditingController controller;
  final String label;
  final bool edit, numeric;
  final int lines;
  @override
  Widget build(BuildContext context) => TextFormField(
        controller: controller,
        readOnly: !edit,
        maxLines: lines,
        keyboardType: numeric
            ? const TextInputType.numberWithOptions(decimal: true)
            : (lines > 1 ? TextInputType.multiline : TextInputType.text),
        textInputAction: lines > 1 ? TextInputAction.newline : TextInputAction.done,
        onChanged: (_) => page._change(),
        decoration: InputDecoration(
            labelText: label,
            border: DocumentUi.input,
            floatingLabelBehavior: FloatingLabelBehavior.always,
            contentPadding: const EdgeInsets.all(DocumentUi.md)),
      );
}

/// Two fields side by side when there is room, otherwise stacked.
class _BillPair extends StatelessWidget {
  const _BillPair(this.fields);
  final List<Widget> fields;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final half = (box.maxWidth - DocumentUi.sm) / 2;
        final pair = half >= MediaQuery.textScalerOf(context).scale(DocumentUi.target * 2);
        return Wrap(spacing: DocumentUi.sm, runSpacing: DocumentUi.md, children: [
          for (final field in fields) SizedBox(width: pair ? half : box.maxWidth, child: field),
        ]);
      });
}

class _BillTop extends StatelessWidget {
  const _BillTop(this.page, this.edit);
  final _PurchaseInvoiceEntryScreenState page;
  final bool edit;

  @override
  Widget build(BuildContext context) {
    final supplierLocked = !edit || page._selectedGrnKeys.isNotEmpty;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      DocumentPanel(
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _BillChoice('Supplier', page._supplierDisplay ?? '', supplierLocked ? null : page._pickSupplier,
                key: const Key('bill_supplier')),
            if (edit && page._selectedGrnKeys.isNotEmpty)
              const DocumentText('Untick the goods receipts to change the supplier.',
                  color: muted, size: DocumentUi.label),
            const Divider(),
            _BillChoice(
                'Bill date',
                page._displayDate(page._invoiceDate),
                edit && page._invoiceNo == null
                    ? () => page._pickDate(page._invoiceDate, (d) => page._change(() => page._invoiceDate = d))
                    : null,
                icon: Icons.calendar_today_outlined),
          ]),
          color: mint,
          outline: false),
      space,
      DocumentPanel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const DocumentText('Supplier’s invoice', bold: true),
        space,
        _BillPair([
          _BillInput(page, 'Invoice no', page._supplierInvoiceNoCtrl, edit,
              numeric: false, key: const Key('bill_supplier_invoice_no')),
          _BillChoice(
              'Invoice date',
              page._supplierInvoiceDate == null ? '' : page._displayDate(page._supplierInvoiceDate),
              edit
                  ? () => page._pickDate(
                      page._supplierInvoiceDate, (d) => page._change(() => page._supplierInvoiceDate = d))
                  : null,
              icon: Icons.calendar_today_outlined,
              key: const Key('bill_supplier_invoice_date')),
        ]),
      ])),
    ]);
  }
}

class _BillGrns extends StatelessWidget {
  const _BillGrns(this.page, this.edit);
  final _PurchaseInvoiceEntryScreenState page;
  final bool edit;

  @override
  Widget build(BuildContext context) {
    final rows = page._selectableGrns;
    final Widget content;
    if (page._supplierId == null) {
      content = const DocumentNote('Choose a supplier to see their approved goods receipts that are not billed yet.');
    } else if (page._loadingGrns) {
      content = const DocumentLoading();
    } else if (rows.isEmpty) {
      content = const DocumentNote('This supplier has no goods receipts waiting for a bill.');
    } else {
      content = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (edit && page._invoiceCurrencyId == null && rows.length > 1)
          const Padding(
              padding: EdgeInsets.only(bottom: DocumentUi.sm),
              child: DocumentText('One bill takes receipts in one currency; the first one you tick sets it.',
                  color: muted, size: DocumentUi.label)),
        for (final g in rows) _BillGrn(page, g, edit),
      ]);
    }
    final ticked = page._selectedGrnKeys.length;
    return _BillBlock(Icons.inventory_2_outlined, 'Goods receipts to bill', content,
        note: ticked == 0 ? null : '$ticked ticked');
  }
}

class _BillGrn extends StatelessWidget {
  const _BillGrn(this.page, this.grn, this.edit);
  final _PurchaseInvoiceEntryScreenState page;
  final Map<String, dynamic> grn;
  final bool edit;

  @override
  Widget build(BuildContext context) {
    final key = page._grnKey(grn);
    final ticked = page._selectedGrnKeys.contains(key);
    final currency = (grn['currency'] as Map<String, dynamic>?)?['currency_id'] as String? ?? '';
    final date = page._displayDate(DateTime.tryParse(grn['grn_date'] as String? ?? ''));
    final busy = page._saving || page._approving || page._loadingGrns;
    return InkWell(
      key: ValueKey('bill_grn_${grn['grn_no']}'),
      onTap: edit && !busy ? () => page._toggleGrn(grn, !ticked) : null,
      borderRadius: BorderRadius.circular(DocumentUi.fieldRadius),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: DocumentUi.target),
        child: Row(children: [
          Icon(ticked ? Icons.check_box : Icons.check_box_outline_blank, color: edit ? green : muted),
          gap,
          Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            DocumentText(grn['grn_no'] as String? ?? '', bold: true),
            DocumentText([date, if (currency.isNotEmpty) currency].join('  ·  '),
                color: muted, size: DocumentUi.label),
          ])),
        ]),
      ),
    );
  }
}

class _BillAmounts extends StatelessWidget {
  const _BillAmounts(this.page, this.edit);
  final _PurchaseInvoiceEntryScreenState page;
  final bool edit;

  @override
  Widget build(BuildContext context) {
    final base = page.ref.read(baseCurrencyProvider).valueOrNull ?? 'base';
    final local = page.ref.read(localCurrencyProvider).valueOrNull ?? 'local';
    return _BillBlock(
        Icons.receipt_long_outlined,
        'Bill amounts',
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              DocumentPair('Currency', page._invoiceCurrencyCode ?? 'Set by the first goods receipt'),
              space,
              _BillPair([
                _BillInput(page, 'Rate to $base', page._rateToBaseCtrl, edit, key: const Key('bill_rate_base')),
                _BillInput(page, 'Rate to $local', page._rateToLocalCtrl, edit),
              ]),
              space,
              if (page._recomputing) ...[const LinearProgressIndicator(), space],
              _BillPair([
                _BillInput(page, 'Taxable amount', page._taxableAmountCtrl, edit, key: const Key('bill_taxable')),
                _BillInput(page, 'VAT / tax', page._taxAmountCtrl, edit, key: const Key('bill_tax')),
              ]),
              space,
              if (edit) ...[
                const DocumentNote(
                    'Filled from the ticked goods receipts. Check them against the supplier’s invoice and change them only if it differs.'),
                space,
              ],
              _BillInput(page, 'Remarks', page._remarksCtrl, edit, numeric: false, lines: 2),
              if (page._preparedByName != null) DocumentPair('Prepared by', page._preparedByName!),
              if (page._authorisedByName != null) DocumentPair('Approved by', page._authorisedByName!),
            ]));
  }
}

/// An always-open panel: what is billed and for how much must stay in view.
class _BillBlock extends StatelessWidget {
  const _BillBlock(this.icon, this.title, this.child, {this.note});
  final IconData icon;
  final String title;
  final String? note;
  final Widget child;
  @override
  Widget build(BuildContext context) => DocumentPanel(Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Icon(icon, color: green, size: DocumentUi.icon),
            gap,
            Expanded(child: DocumentText(title, bold: true)),
            if (note != null) DocumentText(note!, color: muted, size: DocumentUi.label),
          ]),
          space,
          child,
        ],
      ));
}

class _BillPosted extends StatelessWidget {
  const _BillPosted(this.page);
  final _PurchaseInvoiceEntryScreenState page;
  @override
  Widget build(BuildContext context) {
    if (page._loadingVoucherLines) return const DocumentLoading();
    if (page._voucherLines.isEmpty) {
      return const Padding(
          padding: DocumentUi.inset, child: DocumentText('No journal entry lines found for this voucher.'));
    }
    double debit = 0, credit = 0;
    final rows = <Widget>[];
    for (final line in page._voucherLines) {
      final account = line['account'] as Map<String, dynamic>?;
      final value = (line['trans_amount'] as num? ?? 0).toDouble();
      final dr = line['trans_nature'] == 'DR';
      if (dr) {
        debit += value;
      } else {
        credit += value;
      }
      rows.addAll([
        DocumentText("${line['trans_no']} · ${line['serial_no']}", color: muted, size: DocumentUi.label),
        DocumentPair.amount(account == null ? '—' : "[${account['account_code']}] ${account['account_name']}",
            "${dr ? 'Dr' : 'Cr'} ${page._money(value)}"),
        const Divider(color: border),
      ]);
    }
    return Padding(
        padding: DocumentUi.inset,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ...rows,
          DocumentPair.amount('Debit', page._money(debit)),
          DocumentPair.amount('Credit', page._money(credit)),
        ]));
  }
}

class _BillFooter extends StatelessWidget {
  const _BillFooter(this.page, this.save, this.approve);
  final _PurchaseInvoiceEntryScreenState page;
  final bool save, approve;

  @override
  Widget build(BuildContext context) {
    final busy = page._busy || page._printing;
    final amount = '${page._invoiceCurrencyCode ?? ''} ${page._money(page._taxableAmount + page._taxAmount)}'.trim();
    return DocumentBottom(Column(mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        if (page._invoiceNo != null) page._buildPrintButton(),
        const Expanded(child: DocumentText('Bill total', color: muted, size: DocumentUi.label)),
        Flexible(
            child: FittedBox(
                fit: BoxFit.scaleDown,
                child: DocumentText(amount, key: const Key('bill_total'), bold: true, size: DocumentUi.title))),
      ]),
      if (save || approve) ...[
        const SizedBox(height: DocumentUi.sm),
        Row(children: [
          if (save)
            Expanded(
                child: DocumentAction(page._saving ? 'Saving…' : 'Save Draft', busy ? null : () => page._submit(),
                    key: const Key('save_bill'), icon: approve ? null : Icons.save_outlined, bright: !approve)),
          if (save && approve) gap,
          if (approve)
            Expanded(
                child: DocumentAction(page._approving ? 'Approving…' : 'Approve',
                    busy ? null : () => page._submit(approve: true),
                    key: const Key('approve_bill'), bright: true)),
        ]),
      ],
    ]));
  }
}
