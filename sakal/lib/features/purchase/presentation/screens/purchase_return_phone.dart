part of 'purchase_return_entry_screen.dart';

extension _ReturnPhoneActions on _PurchaseReturnEntryScreenState {
  void _change([VoidCallback? update]) => _updatePhone(() {
        update?.call();
        _dirty = true;
      });

  /// A quantity edit: the suggested totals follow the returned quantity.
  void _qtyChanged() {
    _dirty = true;
    _recomputeTotals();
  }

  String _money(num value) => AppNumberFormat.amount(value.toDouble(),
      ref.read(sessionProvider)?.numberFormat ?? 'INTERNATIONAL');

  String _units(num value) => value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

  Future<void> _problem(String message) async {
    if (_alertOpen || !mounted) return;
    FocusScope.of(context).unfocus();
    _alertOpen = true;
    try {
      await showDialog<bool>(
          context: context,
          builder: (_) => DocumentProblemDialog(title: 'Check purchase return', message: message));
    } finally {
      _alertOpen = false;
    }
  }

  Future<bool?> _confirmApproval() async {
    if (_dirty && !_editable) {
      await _problem('Reopen the return to approve the saved version.');
      return false;
    }
    final items = _lines.where((l) => l.returnQty > 0).length;
    return drawer<bool>(
        context,
        'Approve purchase return',
        (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              DocumentPair('Return', _returnNo!),
              DocumentPair('Supplier', _supplierDisplay ?? ''),
              DocumentPair('Items', '$items'),
              DocumentPair.amount(
                  'Total', '${_returnCurrencyCode ?? ''} ${_money(_taxableAmount + _taxAmount)}'.trim()),
              space,
              DocumentNote(_dirty
                  ? 'Your changes are saved first. Approval takes the stock out and posts the supplier, accrual and VAT reversal to Finance; the return is then locked.'
                  : 'Approval takes the stock out and posts the supplier, accrual and VAT reversal to Finance; the return is then locked.'),
              space,
              DocumentAction('Approve return', () => Navigator.pop(c, true), icon: Icons.check),
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            ]));
  }

  Future<bool?> _askReopenPo() => drawer<bool>(
      context,
      'Reopen the purchase order?',
      (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            const DocumentNote(
                'Some returned items came from a purchase order. Reopen it so it can receive goods again? The received quantity is corrected either way.'),
            space,
            DocumentAction('Reopen the order', () => Navigator.pop(c, true), key: const Key('return_reopen_po')),
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Leave it closed')),
          ]));

  Future<void> _submit({bool approve = false}) async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    _actionError = null;
    if (approve) {
      await _approveReturn();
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

  Future<void> _pickReason() async {
    if (!_editable || _busy) return;
    final options = <String>{..._reasons, if (_reason != null && _reason!.isNotEmpty) _reason!}.toList();
    if (options.isEmpty) {
      await _problem('No return reasons are set up. Add them under Common Masters (Purchase Return Reason).');
      return;
    }
    final r = await DocumentPicker<String>(rows: options, title: 'Reason', label: (r) => r).pick(context);
    if (r != null && mounted) _change(() => _reason = r);
  }
}

String _lineId(_ReturnLineRow row) => '${row.sourceGrnNo}_${row.sourceGrnLineSerial}';

class _ReturnPhone extends StatelessWidget {
  const _ReturnPhone(
      {required this.page,
      required this.edit,
      required this.save,
      required this.approve,
      required this.offline,
      required this.loose});
  final _PurchaseReturnEntryScreenState page;
  final bool edit, save, approve, offline, loose;

  @override
  Widget build(BuildContext context) {
    final ready = !page._loading && page._error == null && !offline;
    return DocumentWorkspace(
        child: SafeArea(
            top: false,
            bottom: false,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(
                  child: offline
                      ? const Padding(
                          padding: EdgeInsets.all(DocumentUi.edge),
                          child: Center(
                              child: DocumentNote(
                                  'Purchase returns need a connection: they read the goods receipts and stock live. Reconnect to continue.')))
                      : page._loading
                          ? const DocumentLoading()
                          : page._error != null
                              ? DocumentLoadProblem(page._error!, page._init)
                              : _ReturnForm(page, edit, loose)),
              if (ready) _ReturnFooter(page, save, approve),
            ])));
  }
}

class _ReturnForm extends StatelessWidget {
  const _ReturnForm(this.page, this.edit, this.loose);
  final _PurchaseReturnEntryScreenState page;
  final bool edit, loose;

  @override
  Widget build(BuildContext context) {
    final lines = page._lines;
    return AbsorbPointer(
      absorbing: page._saving || page._approving,
      child: CustomScrollView(keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag, slivers: [
        SliverPadding(
          padding: DocumentUi.inset.copyWith(top: DocumentUi.md),
          sliver: SliverList.list(children: [
            _ReturnTop(page, edit),
            space,
            _ReturnGrns(page, edit),
            space,
            DocumentText('Items · ${lines.length}', bold: true, size: DocumentUi.title),
            if (page._ticking) const LinearProgressIndicator(),
            if (lines.isEmpty) ...[
              space,
              const DocumentNote('Tick a goods receipt above. Its items come in with the received quantity; lower or remove what is not going back.'),
            ],
          ]),
        ),
        SliverPadding(
          padding: DocumentUi.inset,
          sliver: SliverList.builder(
              itemCount: lines.length,
              itemBuilder: (context, i) => Padding(
                  padding: const EdgeInsets.only(top: DocumentUi.md),
                  child: _ReturnItem(page, lines[i], edit, loose, key: ObjectKey(lines[i])))),
        ),
        SliverPadding(
          padding: DocumentUi.inset.copyWith(top: DocumentUi.md, bottom: DocumentUi.xl),
          sliver: SliverList.list(children: [
            if (page._charges.isNotEmpty) ...[_ReturnCharges(page, edit), space],
            _ReturnAmounts(page, edit),
            if (page._status == 'APPROVED' && page._postedVouchers.isNotEmpty) ...[
              space,
              DocumentSection(Icons.account_balance_outlined, 'Posted journal entries', _ReturnPosted(page),
                  note: page._postedVouchers.map((v) => v['trans_no']).join(', ')),
            ],
          ]),
        ),
      ]),
    );
  }
}

class _ReturnChoice extends StatelessWidget {
  const _ReturnChoice(this.label, this.value, this.tap,
      {super.key, this.icon = Icons.expand_more, this.empty = 'Select'});
  final String label, value, empty;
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
              DocumentText(value.isEmpty ? (tap == null ? '—' : empty) : value,
                  bold: true, color: tap == null ? ink : green, lines: 3),
            ])),
            if (tap != null) Icon(icon, size: DocumentUi.smallIcon, color: green),
          ])));
}

class _ReturnInput extends StatelessWidget {
  const _ReturnInput(this.page, this.label, this.controller, this.edit,
      {super.key, this.numeric = true, this.lines = 1, this.changed});
  final _PurchaseReturnEntryScreenState page;
  final TextEditingController controller;
  final String label;
  final bool edit, numeric;
  final int lines;
  final VoidCallback? changed;
  @override
  Widget build(BuildContext context) => TextFormField(
        controller: controller,
        readOnly: !edit,
        maxLines: lines,
        keyboardType: numeric
            ? const TextInputType.numberWithOptions(decimal: true)
            : (lines > 1 ? TextInputType.multiline : TextInputType.text),
        textInputAction: lines > 1 ? TextInputAction.newline : TextInputAction.done,
        onChanged: (_) => changed == null ? page._change() : changed!(),
        decoration: InputDecoration(
            labelText: label,
            border: DocumentUi.input,
            floatingLabelBehavior: FloatingLabelBehavior.always,
            contentPadding: const EdgeInsets.all(DocumentUi.md)),
      );
}

/// Two fields side by side when there is room, otherwise stacked.
class _ReturnPair extends StatelessWidget {
  const _ReturnPair(this.fields);
  final List<Widget> fields;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final half = (box.maxWidth - DocumentUi.sm) / 2;
        final pair = fields.length == 2 && half >= MediaQuery.textScalerOf(context).scale(DocumentUi.target * 2);
        return Wrap(spacing: DocumentUi.sm, runSpacing: DocumentUi.md, children: [
          for (final field in fields) SizedBox(width: pair ? half : box.maxWidth, child: field),
        ]);
      });
}

/// An always-open panel for the parts of a return that must stay in view.
class _ReturnBlock extends StatelessWidget {
  const _ReturnBlock(this.icon, this.title, this.child, {this.note});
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

class _ReturnTop extends StatelessWidget {
  const _ReturnTop(this.page, this.edit);
  final _PurchaseReturnEntryScreenState page;
  final bool edit;

  @override
  Widget build(BuildContext context) {
    final supplierLocked = !edit || page._selectedGrnKeys.isNotEmpty;
    return DocumentPanel(
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _ReturnChoice('Supplier', page._supplierDisplay ?? '', supplierLocked ? null : page._pickSupplier,
              key: const Key('return_supplier')),
          if (edit && page._selectedGrnKeys.isNotEmpty)
            const DocumentText('Untick the goods receipts to change the supplier.',
                color: muted, size: DocumentUi.label),
          const Divider(),
          Row(children: [
            Expanded(
                child: _ReturnChoice(
                    'Return date',
                    page._displayDate(page._returnDate),
                    edit && page._returnNo == null
                        ? () => page._pickDate(page._returnDate, (d) => page._change(() => page._returnDate = d))
                        : null,
                    icon: Icons.calendar_today_outlined)),
            gap,
            Expanded(
                child: _ReturnChoice('Reason', page._reason ?? '', edit ? page._pickReason : null,
                    empty: 'Optional', key: const Key('return_reason'))),
          ]),
        ]),
        color: mint,
        outline: false);
  }
}

class _ReturnGrns extends StatelessWidget {
  const _ReturnGrns(this.page, this.edit);
  final _PurchaseReturnEntryScreenState page;
  final bool edit;

  @override
  Widget build(BuildContext context) {
    final rows = page._selectableGrns;
    final Widget content;
    if (page._supplierId == null) {
      content = const DocumentNote('Choose a supplier to see their approved goods receipts, billed or not.');
    } else if (page._loadingGrns) {
      content = const DocumentLoading();
    } else if (rows.isEmpty) {
      content = const DocumentNote('This supplier has no approved goods receipts.');
    } else {
      content = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (edit && page._returnCurrencyId == null && rows.length > 1)
          const Padding(
              padding: EdgeInsets.only(bottom: DocumentUi.sm),
              child: DocumentText('One return takes receipts in one currency; the first one you tick sets it.',
                  color: muted, size: DocumentUi.label)),
        for (final g in rows) _ReturnGrn(page, g, edit),
      ]);
    }
    final ticked = page._selectedGrnKeys.length;
    return _ReturnBlock(Icons.inventory_2_outlined, 'Goods receipts', content,
        note: ticked == 0 ? null : '$ticked ticked');
  }
}

class _ReturnGrn extends StatelessWidget {
  const _ReturnGrn(this.page, this.grn, this.edit);
  final _PurchaseReturnEntryScreenState page;
  final Map<String, dynamic> grn;
  final bool edit;

  @override
  Widget build(BuildContext context) {
    final key = page._grnKey(grn);
    final ticked = page._selectedGrnKeys.contains(key);
    // A fully returned receipt has nothing left, unless this return already holds it.
    final full = page._fullyReturnedGrnKeys.contains(key) && !ticked;
    final billed = grn['billed_invoice_no'] != null;
    final currency = (grn['currency'] as Map<String, dynamic>?)?['currency_id'] as String? ?? '';
    final date = page._displayDate(DateTime.tryParse(grn['grn_date'] as String? ?? ''));
    final canTap = edit && !full && !page._busy;
    return InkWell(
      key: ValueKey('return_grn_${grn['grn_no']}'),
      onTap: canTap ? () => page._toggleGrn(grn, !ticked) : null,
      borderRadius: BorderRadius.circular(DocumentUi.fieldRadius),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: DocumentUi.target),
        child: Row(children: [
          Icon(ticked ? Icons.check_box : Icons.check_box_outline_blank,
              color: edit && !full ? green : muted),
          gap,
          Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            DocumentText(grn['grn_no'] as String? ?? '', bold: true, color: full ? muted : ink),
            DocumentText([date, if (currency.isNotEmpty) currency].join('  ·  '),
                color: muted, size: DocumentUi.label),
            const SizedBox(height: DocumentUi.xs),
            Wrap(spacing: DocumentUi.xs, runSpacing: DocumentUi.xs, children: [
              billed
                  ? const DocumentBadge('Billed')
                  : const DocumentBadge('Not billed', fg: DocumentUi.amber, bg: DocumentUi.amberBg),
              if (full) const DocumentBadge('Fully returned', fg: DocumentUi.warning, bg: DocumentUi.warningBg),
            ]),
          ])),
        ]),
      ),
    );
  }
}

class _ReturnItem extends StatelessWidget {
  const _ReturnItem(this.page, this.row, this.edit, this.loose, {super.key});
  final _PurchaseReturnEntryScreenState page;
  final _ReturnLineRow row;
  final bool edit, loose;

  @override
  Widget build(BuildContext context) {
    final id = _lineId(row);
    final unit = row.uomLabel ?? '';
    final tax = row.suggestedTaxAmount > 0
        ? 'VAT ${page._money(row.suggestedTaxAmount)} comes back with this item'
        : (row.isBilled ? 'No VAT on this item' : 'Not billed yet — no VAT to reverse');
    return DocumentPanel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          DocumentText(row.productDisplay.isEmpty ? 'Item' : row.productDisplay,
              bold: true, size: DocumentUi.title, lines: 3),
          DocumentText('${row.sourceGrnNo} · received ${page._units(row.grnQty)} $unit'.trim(),
              color: muted, size: DocumentUi.label),
        ])),
        if (edit)
          IconButton(
              key: ValueKey('return_remove_$id'),
              tooltip: 'Remove item',
              icon: const Icon(Icons.close, color: muted),
              onPressed: () => page._removeLine(row)),
      ]),
      space,
      _ReturnPair([
        _ReturnInput(page, loose ? 'Return qty pack' : 'Return qty', row.qtyPackCtrl, edit,
            key: ValueKey('return_pack_$id'), changed: page._qtyChanged),
        if (loose)
          _ReturnInput(page, 'Return qty loose', row.qtyLooseCtrl, edit,
              key: ValueKey('return_loose_$id'), changed: page._qtyChanged),
      ]),
      space,
      DocumentPair.amount('Rate${unit.isEmpty ? '' : ' per $unit'}', page._money(row.rate)),
      DocumentPair.amount('Amount', page._money(row.grossAmount + row.suggestedTaxAmount)),
      DocumentText(tax, color: muted, size: DocumentUi.label),
      if (row.isBatchTracked || row.isSerialTracked) ...[space, _ReturnLots(page, row, edit)],
    ]));
  }
}

/// Which batches or serial numbers go back: only what this GRN line received.
class _ReturnLots extends StatelessWidget {
  const _ReturnLots(this.page, this.row, this.edit);
  final _PurchaseReturnEntryScreenState page;
  final _ReturnLineRow row;
  final bool edit;

  @override
  Widget build(BuildContext context) {
    final id = _lineId(row);
    final batch = row.isBatchTracked;
    final done = batch
        ? (row.batchQtySum - row.returnQty).abs() < 0.0001
        : row.selectedSerialCount == row.returnQty.round();
    final progress = batch
        ? '${page._units(row.batchQtySum)} of ${page._units(row.returnQty)}'
        : '${row.selectedSerialCount} of ${page._units(row.returnQty)}';
    final Widget body;
    if (!row.candidatesLoaded) {
      body = const LinearProgressIndicator();
    } else if (batch && row.batchCandidates.isEmpty) {
      body = const DocumentText('No batches were received on this GRN line.', color: DocumentUi.warning);
    } else if (!batch && row.serialCandidates.isEmpty) {
      body = const DocumentText('No serial numbers were received on this GRN line.', color: DocumentUi.warning);
    } else if (batch) {
      body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final b in row.batchCandidates) ...[
          _ReturnInput(page, 'Batch ${b.batchNo}', b.qtyCtrl, edit,
              key: ValueKey('return_batch_${id}_${b.batchNo}')),
          Padding(
              padding: const EdgeInsets.only(top: DocumentUi.xs, bottom: DocumentUi.sm),
              child: DocumentText(
                  [
                    'Received ${page._units(b.receivedQty)}',
                    b.balanceKnown ? 'in stock ${page._units(b.availableBalance)}' : 'stock checked online',
                    if (b.expiryDate != null) 'expires ${b.expiryDate}',
                  ].join('  ·  '),
                  color: muted,
                  size: DocumentUi.label)),
        ],
      ]);
    } else {
      body = Wrap(spacing: DocumentUi.sm, runSpacing: DocumentUi.sm, children: [
        for (final s in row.serialCandidates)
          FilterChip(
            key: ValueKey('return_serial_${id}_${s.serialNo}'),
            label: Text(s.serialNo),
            selected: s.selected,
            onSelected: !edit || s.status != 'IN_STOCK' ? null : (v) => page._change(() => s.selected = v),
            tooltip: s.status != 'IN_STOCK' ? 'Not in stock: already sold, moved or returned' : null,
          ),
      ]);
    }
    return DocumentPanel(
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
                child: DocumentText(batch ? 'Batches going back' : 'Serial numbers going back', bold: true)),
            DocumentText(progress, bold: true, color: done ? green : DocumentUi.warning),
          ]),
          space,
          body,
        ]),
        color: DocumentUi.faint,
        outline: false);
  }
}

class _ReturnCharges extends StatelessWidget {
  const _ReturnCharges(this.page, this.edit);
  final _PurchaseReturnEntryScreenState page;
  final bool edit;

  @override
  Widget build(BuildContext context) => _ReturnBlock(
      Icons.local_shipping_outlined,
      'Additional charges',
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (edit)
          const Padding(
              padding: EdgeInsets.only(bottom: DocumentUi.sm),
              child: DocumentText('Taken from the goods receipts. Lower one if this return does not carry the full charge.',
                  color: muted, size: DocumentUi.label)),
        for (final c in page._charges)
          Padding(
            padding: const EdgeInsets.only(bottom: DocumentUi.sm),
            child: _ReturnPair([
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                DocumentText(c.chargeName, bold: true),
                DocumentText('${c.sourceGrnNo} · ${c.nature == 'DEDUCT' ? 'deducted' : 'added'}',
                    color: muted, size: DocumentUi.label),
              ]),
              _ReturnInput(page, 'Amount', c.amountCtrl, edit, key: ObjectKey(c)),
            ]),
          ),
      ]));
}

class _ReturnAmounts extends StatelessWidget {
  const _ReturnAmounts(this.page, this.edit);
  final _PurchaseReturnEntryScreenState page;
  final bool edit;

  @override
  Widget build(BuildContext context) {
    final base = page.ref.read(baseCurrencyProvider).valueOrNull ?? 'base';
    final local = page.ref.read(localCurrencyProvider).valueOrNull ?? 'local';
    return _ReturnBlock(
        Icons.receipt_long_outlined,
        'Return amounts',
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          DocumentPair('Currency', page._returnCurrencyCode ?? 'Set by the first goods receipt'),
          if (page._returnCurrencyCode != null) ...[
            DocumentPair('Rate to $base', page._rateToBaseCtrl.text),
            DocumentPair('Rate to $local', page._rateToLocalCtrl.text),
          ],
          space,
          _ReturnPair([
            _ReturnInput(page, 'Taxable amount', page._taxableAmountCtrl, edit, key: const Key('return_taxable')),
            _ReturnInput(page, 'VAT / tax (billed only)', page._taxAmountCtrl, edit, key: const Key('return_tax')),
          ]),
          space,
          if (edit) ...[
            const DocumentNote(
                'Worked out from the items. Check them against the supplier’s debit note; a quantity change works them out again.'),
            space,
          ],
          _ReturnInput(page, 'Remarks', page._remarksCtrl, edit, numeric: false, lines: 2),
          if (page._preparedByName != null) DocumentPair('Prepared by', page._preparedByName!),
          if (page._authorisedByName != null) DocumentPair('Approved by', page._authorisedByName!),
        ]));
  }
}

class _ReturnPosted extends StatelessWidget {
  const _ReturnPosted(this.page);
  final _PurchaseReturnEntryScreenState page;
  @override
  Widget build(BuildContext context) {
    if (page._loadingVoucherLines) return const DocumentLoading();
    final rows = <Widget>[];
    for (final v in page._postedVouchers) {
      final no = v['trans_no'] as String;
      double debit = 0, credit = 0;
      rows.add(DocumentText(
          '${v['voucher_type_code'] == 'SDN' ? 'Supplier debit note' : 'Journal voucher'} · $no',
          bold: true));
      for (final line in page._voucherLines[no] ?? const <Map<String, dynamic>>[]) {
        final account = line['account'] as Map<String, dynamic>?;
        final value = (line['trans_amount'] as num? ?? 0).toDouble();
        final dr = line['trans_nature'] == 'DR';
        if (dr) {
          debit += value;
        } else {
          credit += value;
        }
        rows.add(DocumentPair.amount(
            account == null ? '—' : "[${account['account_code']}] ${account['account_name']}",
            "${dr ? 'Dr' : 'Cr'} ${page._money(value)}"));
      }
      rows.addAll([
        DocumentPair.amount('Debit', page._money(debit)),
        DocumentPair.amount('Credit', page._money(credit)),
        const Divider(color: border),
      ]);
    }
    return Padding(
        padding: DocumentUi.inset,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows));
  }
}

class _ReturnFooter extends StatelessWidget {
  const _ReturnFooter(this.page, this.save, this.approve);
  final _PurchaseReturnEntryScreenState page;
  final bool save, approve;

  @override
  Widget build(BuildContext context) {
    final busy = page._busy || page._printing;
    final amount = '${page._returnCurrencyCode ?? ''} ${page._money(page._taxableAmount + page._taxAmount)}'.trim();
    return DocumentBottom(Column(mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        if (page._returnNo != null) page._buildPrintButton(),
        const Expanded(child: DocumentText('Return total', color: muted, size: DocumentUi.label)),
        Flexible(
            child: FittedBox(
                fit: BoxFit.scaleDown,
                child: DocumentText(amount, key: const Key('return_total'), bold: true, size: DocumentUi.title))),
      ]),
      if (save || approve) ...[
        const SizedBox(height: DocumentUi.sm),
        Row(children: [
          if (save)
            Expanded(
                child: DocumentAction(page._saving ? 'Saving…' : 'Save Draft', busy ? null : () => page._submit(),
                    key: const Key('save_return'), icon: approve ? null : Icons.save_outlined, bright: !approve)),
          if (save && approve) gap,
          if (approve)
            Expanded(
                child: DocumentAction(page._approving ? 'Approving…' : 'Approve',
                    busy ? null : () => page._submit(approve: true),
                    key: const Key('approve_return'), bright: true)),
        ]),
      ],
    ]));
  }
}
