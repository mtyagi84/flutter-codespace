part of 'stock_receipt_entry_screen.dart';

extension _ReceiptPhoneActions on _StockReceiptEntryScreenState {
  void _change([VoidCallback? update]) => _updatePhone(() {
        update?.call();
        _dirty = true;
      });

  String _units(num value) =>
      value.toString().replaceFirst(RegExp(r'\.0$'), '');

  String _money(num value) => AppNumberFormat.amount(value.toDouble(),
      ref.read(sessionProvider)?.numberFormat ?? 'INTERNATIONAL');

  String _transferRoute(Map<String, dynamic> t) {
    final from = t['from_location'] as Map<String, dynamic>?;
    final to = t['to_location'] as Map<String, dynamic>?;
    return '${from?['location_name'] ?? '—'} → ${to?['location_name'] ?? '—'}';
  }

  Future<void> _problem(String message) async {
    if (_alertOpen || !mounted) return;
    FocusScope.of(context).unfocus();
    _alertOpen = true;
    try {
      await showDialog<bool>(
          context: context,
          builder: (_) => DocumentProblemDialog(
              title: 'Check stock receipt', message: message));
    } finally {
      _alertOpen = false;
    }
  }

  Future<void> _retryAllocation(_ReceiptLineRow row) async {
    if (_busy || !_lines.contains(row)) return;
    _updatePhone(() => row.candidatesFailed = false);
    final serial = row.savedLineSerial;
    if (serial != null && _receiptNo != null) {
      await _loadExistingCandidates(row, serial);
    } else {
      await _loadCandidatesForNewLine(row);
    }
  }

  Future<bool?> _confirmApproval(bool shortfall) async {
    if (_dirty) {
      await _problem('Save your changes before approving this receipt.');
      return false;
    }
    final short = _lines.where((l) => l.shortfallQty > 0.0001).length;
    return drawer<bool>(
        context,
        'Approve stock receipt',
        (c) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  DocumentPair('Receipt', _receiptNo!),
                  DocumentPair('Transfer', _sourceTransferNo ?? '—'),
                  DocumentPair('From', _fromLocationName ?? '—'),
                  DocumentPair('To', _toLocationName ?? '—'),
                  if (shortfall) DocumentPair('Items short', '$short'),
                  space,
                  DocumentNote(shortfall
                      ? 'Approval adds the received stock to the destination and closes the transfer. The missing quantity is written off to the Stock Transfer Loss account. You cannot edit the receipt afterwards.'
                      : 'Approval adds the stock to the destination and closes the transfer. You cannot edit the receipt afterwards.'),
                  space,
                  DocumentAction(
                      'Approve receipt', () => Navigator.pop(c, true),
                      icon: Icons.check),
                  TextButton(
                      onPressed: () => Navigator.pop(c, false),
                      child: const Text('Cancel')),
                ]));
  }

  Future<void> _submit({bool approve = false}) async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    _actionError = null;
    if (approve) {
      await _approveReceipt();
    } else {
      await _saveDraft();
    }
    if (mounted && _actionError != null) await _problem(_actionError!);
  }

  Future<void> _pickTransfer() async {
    if (!_editable || !_isNew || _busy || _loadingTransfers) return;
    if (_receivableTransfers.isEmpty) {
      await _loadReceivableTransfers();
      if (!mounted || _receivableTransfers.isEmpty) return;
    }
    final result = await DocumentPicker<Map<String, dynamic>>(
            rows: _receivableTransfers,
            title: 'Choose transfer',
            label: (t) => t['transfer_no'] as String,
            detail: (t) => '${t['transfer_date']} · ${_transferRoute(t)}',
            matches: (t, q) => [t['transfer_no'], _transferRoute(t)]
                .any((v) => '$v'.toLowerCase().contains(q.toLowerCase())))
        .pick(context);
    if (!mounted ||
        result == null ||
        !_editable ||
        !_isNew ||
        result['transfer_no'] == _sourceTransferNo) {
      return;
    }
    _updatePhone(() => _selecting = true);
    try {
      await _selectTransfer(result);
      if (mounted && _transferLocked) _dirty = true;
    } finally {
      if (mounted) _updatePhone(() => _selecting = false);
    }
  }
}

class _ReceiptPhone extends StatelessWidget {
  const _ReceiptPhone(
      {required this.page,
      required this.save,
      required this.approve,
      required this.loose});
  final _StockReceiptEntryScreenState page;
  final bool save, approve, loose;

  @override
  Widget build(BuildContext context) {
    final ready = !page._loading && page._error == null;
    return DocumentWorkspace(
        child: SafeArea(
            top: false,
            bottom: false,
            child: Column(children: [
              Expanded(
                  child: page._loading
                      ? const DocumentLoading()
                      : page._error != null
                          ? DocumentLoadProblem(page._error!, page._init)
                          : _ReceiptForm(page, save, loose)),
              if (ready) _ReceiptFooter(page, save, approve),
            ])));
  }
}

class _ReceiptForm extends StatelessWidget {
  const _ReceiptForm(this.page, this.edit, this.loose);
  final _StockReceiptEntryScreenState page;
  final bool edit, loose;

  @override
  Widget build(BuildContext context) {
    final compact =
        MediaQuery.sizeOf(context).height < DocumentUi.compactHeight;
    final short = page._lines.where((l) => l.shortfallQty > 0.0001).length;
    return AbsorbPointer(
      absorbing: page._busy,
      child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: DocumentUi.inset.copyWith(
              top: compact ? DocumentUi.xs : DocumentUi.md,
              bottom: DocumentUi.xl),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _ReceiptRoute(page, edit),
            space,
            _ReceiptTransfer(page, edit),
            if (page._selecting) ...[space, const LinearProgressIndicator()],
            if (page._lines.isNotEmpty) ...[
              space,
              Row(children: [
                Expanded(
                    child: DocumentText('Items · ${page._lines.length}',
                        bold: true, size: DocumentUi.title)),
                if (short > 0)
                  DocumentBadge('$short short',
                      fg: DocumentUi.warning, bg: DocumentUi.warningBg),
              ]),
              if (edit) ...[
                space,
                const DocumentNote(
                    'Everything dispatched is filled in as received. Lower a quantity to record what did not arrive.'),
              ],
            ],
            for (final row in page._lines) ...[
              space,
              _ReceiptItem(page, row, edit, loose, key: ObjectKey(row)),
            ],
            space,
            _ReceiptDetails(page, edit),
            if (page._loadingVoucherLines) ...[
              space,
              const LinearProgressIndicator()
            ],
            for (final voucher in page._postedVouchers) ...[
              space,
              _ReceiptVoucher(page, voucher),
            ],
          ])),
    );
  }
}

class _ReceiptFooter extends StatelessWidget {
  const _ReceiptFooter(this.page, this.save, this.approve);
  final _StockReceiptEntryScreenState page;
  final bool save, approve;

  @override
  Widget build(BuildContext context) {
    final count = page._lines.length;
    final busy = page._busy || page._printing;
    return DocumentBottom(Row(children: [
      if (!page._isNew) page._buildPrintButton(),
      if (!approve || !save) ...[
        Expanded(
            child: DocumentText(count == 1 ? '1 item' : '$count items',
                bold: true, lines: 2)),
        gap,
      ],
      if (save)
        Expanded(
            flex: 2,
            child: DocumentAction(page._saving ? 'Saving…' : 'Save Draft',
                busy ? null : () => page._submit(),
                key: const Key('save_receipt'),
                icon: approve ? null : Icons.save_outlined,
                bright: !approve)),
      if (save && approve) gap,
      if (approve)
        Expanded(
            flex: 2,
            child: DocumentAction(page._approving ? 'Approving…' : 'Approve',
                busy ? null : () => page._submit(approve: true),
                key: const Key('approve_receipt'), bright: true)),
    ]));
  }
}

class _ReceiptRoute extends StatelessWidget {
  const _ReceiptRoute(this.page, this.edit);
  final _StockReceiptEntryScreenState page;
  final bool edit;

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      _ReceiptChoice(
          'Receipt date',
          page._displayDate(page._receiptDate),
          edit && page._isNew
              ? () => page._pickDate(page._receiptDate, (date) {
                    if (page.mounted) {
                      page._change(() => page._receiptDate = date);
                    }
                  })
              : null,
          icon: Icons.calendar_today_outlined),
      space,
      DocumentPanel(
          Row(children: [
            Expanded(
                child: _ReceiptChoice(
                    'From', page._fromLocationName ?? '', null,
                    key: const Key('receipt_from'))),
            const Padding(
                padding: EdgeInsets.symmetric(horizontal: DocumentUi.sm),
                child: Icon(Icons.arrow_forward_rounded,
                    color: green, size: DocumentUi.icon)),
            Expanded(
                child: _ReceiptChoice('To', page._toLocationName ?? '', null,
                    key: const Key('receipt_to'))),
          ]),
          color: mint,
          outline: false),
    ]);
  }
}

class _ReceiptChoice extends StatelessWidget {
  const _ReceiptChoice(this.label, this.value, this.tap,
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
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  DocumentText(label, size: DocumentUi.label, color: muted),
                  DocumentText(value.isEmpty ? "—" : value,
                      bold: true, color: tap == null ? ink : green, lines: 3),
                ])),
            if (tap != null)
              Icon(icon, size: DocumentUi.smallIcon, color: green),
          ])));
}

class _ReceiptTransfer extends StatelessWidget {
  const _ReceiptTransfer(this.page, this.edit);
  final _StockReceiptEntryScreenState page;
  final bool edit;
  @override
  Widget build(BuildContext context) {
    if (page._loadingTransfers && !page._transferLocked) {
      return const LinearProgressIndicator();
    }
    final canPick = edit && page._isNew;
    final empty = page._receivableTransfers.isEmpty;
    final label = empty ? 'None awaiting receipt. Retry' : 'Choose transfer';
    return DocumentPanel(_ReceiptChoice(
        'Stock transfer',
        page._sourceTransferNo ?? (canPick ? label : ''),
        canPick ? page._pickTransfer : null,
        key: const Key('receipt_transfer'),
        icon: empty && !page._transferLocked
            ? Icons.refresh
            : Icons.expand_more));
  }
}

class _ReceiptItem extends StatelessWidget {
  const _ReceiptItem(this.page, this.row, this.edit, this.loose, {super.key});
  final _StockReceiptEntryScreenState page;
  final _ReceiptLineRow row;
  final bool edit, loose;

  @override
  Widget build(BuildContext context) {
    final info = [
      if (row.uomLabel?.isNotEmpty == true) row.uomLabel!,
      if (row.uomConversionFactor != 1)
        '${page._units(row.uomConversionFactor)} base units',
      // Still saved for traceability, shown only when barcodes are in use.
      if (row.barcode?.isNotEmpty == true &&
          (page.ref.read(sessionProvider)?.enableBarcode ?? false))
        row.barcode!,
    ];
    final qtyError = page._qtyError(row);
    final short = row.shortfallQty > 0.0001;
    return DocumentPanel(
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      DocumentText(row.productDisplay.isEmpty ? 'Item' : row.productDisplay,
          bold: true, size: DocumentUi.title),
      if (info.isNotEmpty) DocumentText(info.join(' · '), color: muted),
      DocumentText('Dispatched · ${page._units(row.dispatchedQty)} base units',
          color: green, bold: true),
      space,
      _ReceiptQuantity(page, row, edit, loose),
      if (qtyError != null) ...[
        space,
        DocumentText(qtyError, color: DocumentUi.warning),
      ] else if (short) ...[
        space,
        DocumentText(
            'Short · ${page._units(double.parse(row.shortfallQty.toStringAsFixed(4)))} base units will be written off',
            color: DocumentUi.warning,
            bold: true),
      ],
      if (row.isSerialTracked || row.isBatchTracked) ...[
        space,
        _ReceiptAllocation(page, row, edit),
      ],
      if (edit || row.remarksCtrl.text.isNotEmpty) ...[
        space,
        _ReceiptInput(page, 'Item remarks', row.remarksCtrl, edit,
            numeric: false),
      ],
    ]));
  }
}

class _ReceiptQuantity extends StatelessWidget {
  const _ReceiptQuantity(this.page, this.row, this.edit, this.loose);
  final _StockReceiptEntryScreenState page;
  final _ReceiptLineRow row;
  final bool edit, loose;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final fields = [
          _ReceiptInput(
              page, loose ? 'Received pack' : 'Received', row.qtyPackCtrl, edit,
              key: ValueKey('receipt_pack_${row.sourceTransferLineSerial}')),
          if (loose)
            _ReceiptInput(page, 'Received loose', row.qtyLooseCtrl, edit,
                key: ValueKey('receipt_loose_${row.sourceTransferLineSerial}')),
        ];
        final half = (box.maxWidth - DocumentUi.sm) / 2;
        final pair = fields.length > 1 &&
            half >=
                MediaQuery.textScalerOf(context).scale(DocumentUi.target * 2);
        return Wrap(
            spacing: DocumentUi.sm,
            runSpacing: DocumentUi.md,
            children: [
              for (final field in fields)
                SizedBox(width: pair ? half : box.maxWidth, child: field),
            ]);
      });
}

class _ReceiptInput extends StatelessWidget {
  const _ReceiptInput(this.page, this.label, this.controller, this.edit,
      {super.key, this.numeric = true});
  final _StockReceiptEntryScreenState page;
  final TextEditingController controller;
  final String label;
  final bool edit, numeric;
  @override
  Widget build(BuildContext context) => TextFormField(
        controller: controller,
        readOnly: !edit,
        keyboardType: numeric
            ? const TextInputType.numberWithOptions(decimal: true)
            : TextInputType.text,
        textInputAction: TextInputAction.done,
        onChanged: (_) => page._change(),
        decoration: InputDecoration(
            labelText: label,
            border: DocumentUi.input,
            floatingLabelBehavior: FloatingLabelBehavior.always,
            contentPadding: const EdgeInsets.all(DocumentUi.md)),
      );
}

class _ReceiptAllocation extends StatelessWidget {
  const _ReceiptAllocation(this.page, this.row, this.edit);
  final _StockReceiptEntryScreenState page;
  final _ReceiptLineRow row;
  final bool edit;
  @override
  Widget build(BuildContext context) {
    if (row.candidatesFailed) {
      return TextButton.icon(
          onPressed: () => page._retryAllocation(row),
          icon: const Icon(Icons.refresh),
          label: const Text('Retry allocation'));
    }
    if (!row.candidatesLoaded) return const LinearProgressIndicator();
    final error = page._batchSerialError(row);
    final batch = row.isBatchTracked;
    final progress = batch
        ? '${page._units(row.batchQtySum)} of ${page._units(row.receivedQty)}'
        : '${row.selectedSerialCount} of ${page._units(row.receivedQty)}';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
            child: DocumentText(
                batch ? 'Batches received' : 'Serial numbers received',
                bold: true,
                color: green)),
        DocumentText(progress,
            size: DocumentUi.label,
            bold: true,
            color: error == null ? green : DocumentUi.warning),
      ]),
      if (row.batchCandidates.isEmpty && row.serialCandidates.isEmpty)
        const DocumentText('Nothing was dispatched for this item',
            color: muted),
      for (final b in row.batchCandidates) ...[
        space,
        DocumentText(
            [b.batchNo, if (b.expiryDate != null) 'Expires ${b.expiryDate}']
                .join(' · '),
            bold: true),
        DocumentText('Dispatched · ${page._units(b.dispatchedQty)}',
            color: muted),
        space,
        _ReceiptInput(page, 'Received base quantity', b.qtyCtrl, edit,
            key: ObjectKey(b.qtyCtrl)),
      ],
      for (final serial in row.serialCandidates)
        CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: DocumentText(serial.serialNo),
            value: serial.selected,
            onChanged: edit
                ? (v) => page._change(() => serial.selected = v ?? false)
                : null),
      if (error != null) DocumentText(error, color: DocumentUi.warning),
    ]);
  }
}

class _ReceiptDetails extends StatelessWidget {
  const _ReceiptDetails(this.page, this.edit);
  final _StockReceiptEntryScreenState page;
  final bool edit;
  @override
  Widget build(BuildContext context) => DocumentSection(
      Icons.notes_outlined,
      'Receipt details',
      Padding(
          padding: DocumentUi.inset,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _ReceiptInput(page, 'Remarks', page._remarksCtrl, edit,
                numeric: false),
            if (page._preparedByName != null)
              DocumentPair('Prepared by', page._preparedByName!),
            if (page._authorisedByName != null)
              DocumentPair('Approved by', page._authorisedByName!),
          ])),
      note: page._remarksCtrl.text);
}

class _ReceiptVoucher extends StatelessWidget {
  const _ReceiptVoucher(this.page, this.voucher);
  final _StockReceiptEntryScreenState page;
  final Map<String, dynamic> voucher;
  @override
  Widget build(BuildContext context) {
    final number = voucher['trans_no'] as String;
    final lines = page._voucherLines[number] ?? const [];
    num total(String nature) => lines
        .where((l) => l['trans_nature'] == nature)
        .fold<num>(0, (s, l) => s + (l['trans_amount'] as num? ?? 0));
    return DocumentSection(
        Icons.receipt_long_outlined,
        'Voucher · $number',
        Padding(
            padding: DocumentUi.inset,
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final l in lines) ...[
                    DocumentText(
                        '[${l['account']?['account_code'] ?? '—'}] ${l['account']?['account_name'] ?? ''}',
                        bold: true),
                    DocumentPair.amount(
                        l['trans_nature'] == 'DR' ? 'Debit' : 'Credit',
                        page._money(l['trans_amount'] as num? ?? 0)),
                    const Divider(),
                  ],
                  DocumentPair.amount('Total debit', page._money(total('DR'))),
                  DocumentPair.amount('Total credit', page._money(total('CR'))),
                ])),
        note:
            '${voucher['voucher_type_code'] ?? ''} · ${voucher['trans_date'] ?? ''}');
  }
}
