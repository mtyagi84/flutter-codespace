part of 'stock_transfer_entry_screen.dart';

extension _TransferPhoneActions on _StockTransferEntryScreenState {
  void _change([VoidCallback? update]) => _updatePhone(() {
        update?.call();
        _dirty = true;
        _recalculateChargeApportionment();
      });

  String _units(num value) =>
      value.toString().replaceFirst(RegExp(r'\.0$'), '');

  String _money(num value) => AppNumberFormat.amount(value.toDouble(),
      ref.read(sessionProvider)?.numberFormat ?? 'INTERNATIONAL');

  Future<void> _retryAllocation(_TransferLineRow row) async {
    if (_busy || !_lines.contains(row)) return;
    _updatePhone(() => row.candidatesFailed = false);
    final serial = row.savedLineSerial;
    if (serial != null) {
      await _loadExistingCandidates(row, serial);
    } else {
      await _loadCandidatesForNewLine(row);
    }
  }

  Future<void> _restoreRequestLimits() async {
    final session = ref.read(sessionProvider)!;
    final lines = await _ds.getRequestLines(
        clientId: session.clientId,
        companyId: session.companyId,
        requestNo: _sourceRequestNo!,
        requestDate: _sourceRequestDate!);
    if (!mounted) return;
    for (final row in _lines) {
      final source = lines
          .where((l) =>
              l['serial_no'].toString() == row.sourceRequestLineSerial &&
              l['product_id'] == row.productId)
          .firstOrNull;
      if (source != null) {
        row.requestRemainingQty = ((source['base_qty'] as num? ?? 0) -
                (source['transferred_qty'] as num? ?? 0))
            .toDouble();
      }
    }
  }

  Future<void> _problem(String message) async {
    if (_alertOpen || !mounted) return;
    FocusScope.of(context).unfocus();
    _alertOpen = true;
    try {
      await showDialog<bool>(
          context: context,
          builder: (_) => DocumentProblemDialog(
              title: 'Check stock transfer', message: message));
    } finally {
      _alertOpen = false;
    }
  }

  bool _canSubmitPhone() {
    if (!_editable) return false;
    if (_mode == 'AGAINST_REQUEST' &&
        (!_requestLocked ||
            _sourceRequestDate == null ||
            _lines.any((l) => l.sourceRequestLineSerial == null))) {
      unawaited(
          _problem('Choose a request to load its items and destination.'));
      return false;
    }
    if (_lines.any((l) => l.productId == null)) {
      unawaited(_problem('Check the products on this transfer.'));
      return false;
    }
    return true;
  }

  Future<bool?> _confirmApproval() async {
    if (_dirty) {
      await _problem('Save your changes before approving this transfer.');
      return false;
    }
    return drawer<bool>(
        context,
        'Approve stock transfer',
        (c) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  DocumentPair('Transfer', _transferNo!),
                  DocumentPair('From', _locationLabel(_fromLocationId)),
                  DocumentPair('To', _locationLabel(_toLocationId)),
                  space,
                  const DocumentNote(
                      'Approval moves stock out of the source location and posts the journal entries. You cannot edit the transfer afterwards.'),
                  space,
                  DocumentAction(
                      'Approve transfer', () => Navigator.pop(c, true),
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
      await _approveTransfer();
    } else {
      await _saveDraft();
    }
    if (mounted && _actionError != null) await _problem(_actionError!);
  }

  Future<void> _pickTransferProduct({bool camera = false}) async {
    if (_mode != 'DIRECT' || !_editable || _busy) return;
    if (_fromLocationId == null) {
      await _problem('Choose the From location first.');
      return;
    }
    final session = ref.read(sessionProvider)!;
    final repository = _ds;
    _updatePhone(() => _selecting = true);
    try {
      final product = await MobileProductPicker(
              lookup: ProductLookup(
                  barcodes: session.enableBarcode,
                  partNumbers: session.enablePartNumber),
              load: (q, o) => repository.getProductsForPicker(
                  clientId: session.clientId,
                  companyId: session.companyId,
                  search: q,
                  lookup: o),
              startCamera: camera)
          .open(context);
      if (!mounted ||
          product == null ||
          _mode != 'DIRECT' ||
          !_editable ||
          ref.read(sessionProvider) != session) {
        return;
      }
      if (_isDuplicateProduct(product['id'] as String)) {
        await _problem(
            'This product is already on the transfer. Edit its quantity instead.');
        return;
      }
      _dirty = true;
      _addDirectLine();
      await _onProductSelected(_lines.last, product);
    } finally {
      if (mounted) _updatePhone(() => _selecting = false);
    }
  }

  Future<void> _pickLocation(bool from) async {
    if (!_editable || _busy || (from ? _lines.isNotEmpty : _mode != 'DIRECT')) {
      return;
    }
    final result = await DocumentPicker<Map<String, dynamic>>(
        rows: from
            ? _fromLocations
            : _locations.where((l) => l['id'] != _fromLocationId).toList(),
        title: from ? 'From location' : 'To location',
        label: (l) => l['location_name'] as String).pick(context);
    if (!mounted || result == null || !_editable) return;
    final id = result['id'] as String;
    if (from) {
      if (_lines.isNotEmpty || id == _fromLocationId) return;
      if (id == _toLocationId || _mode != 'DIRECT') _toLocationId = null;
      _dirty = true;
      await _onFromLocationChanged(id);
    } else if (_mode == 'DIRECT' && id != _toLocationId) {
      _change(() => _toLocationId = id);
    }
  }

  Future<void> _chooseMode() async {
    if (!_editable || _busy || _lines.isNotEmpty) {
      return;
    }
    final mode = await drawer<String>(
        context,
        'Transfer mode',
        (c) => Column(mainAxisSize: MainAxisSize.min, children: [
              DocumentChoice(
                  Icons.swap_horiz, 'Direct', () => Navigator.pop(c, 'DIRECT')),
              DocumentChoice(Icons.assignment_outlined, 'Against request',
                  () => Navigator.pop(c, 'AGAINST_REQUEST')),
            ]));
    if (!mounted ||
        mode == null ||
        mode == _mode ||
        !_editable ||
        _lines.isNotEmpty) {
      return;
    }
    _dirty = true;
    _toLocationId = null;
    _fulfillableRequests = [];
    await _onModeChanged(mode);
  }

  Future<void> _pickRequest() async {
    if (!_editable ||
        _busy ||
        _mode != 'AGAINST_REQUEST' ||
        _lines.isNotEmpty ||
        _loadingRequests) {
      return;
    }
    if (_fromLocationId == null) return _pickLocation(true);
    if (_fulfillableRequests.isEmpty) {
      await _loadFulfillableRequests();
      if (!mounted || _fulfillableRequests.isEmpty) return;
    }
    final result = await DocumentPicker<Map<String, dynamic>>(
            rows: _fulfillableRequests,
            title: 'Choose request',
            label: (r) => r['request_no'] as String,
            detail: (r) =>
                '${_locationLabel(r['to_location_id'] as String?)} · ${r['request_date']}')
        .pick(context);
    if (!mounted ||
        result == null ||
        !_editable ||
        _mode != 'AGAINST_REQUEST') {
      return;
    }
    _updatePhone(() => _selecting = true);
    try {
      await _selectRequest(result);
      if (mounted && _requestLocked) _dirty = true;
    } finally {
      if (mounted) _updatePhone(() => _selecting = false);
    }
  }

  Future<void> _pickCharge([_TransferChargeRow? row]) async {
    if (!_editable || _busy) return;
    final result = await DocumentPicker<Map<String, dynamic>>(
        rows: _additionalCharges,
        title: 'Choose charge',
        label: (c) => c['charge_name'] as String).pick(context);
    if (!mounted || result == null || !_editable) return;
    if (row == null) _addCharge();
    final target = row ?? _charges.last;
    _change(() {
      target.chargeId = result['id'] as String;
      target.chargeName = result['charge_name'] as String;
      target.nature = result['nature'] as String? ?? 'ADD';
      target.glAccountId = result['default_gl_account_id'] as String?;
    });
  }
}

class _TransferPhone extends StatelessWidget {
  const _TransferPhone(
      {required this.page,
      required this.save,
      required this.approve,
      required this.loose,
      required this.barcode});
  final _StockTransferEntryScreenState page;
  final bool save, approve, loose, barcode;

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
                          : _TransferForm(page, save, loose, barcode)),
              if (ready) _TransferFooter(page, save, approve),
            ])));
  }
}

class _TransferForm extends StatelessWidget {
  const _TransferForm(this.page, this.edit, this.loose, this.barcode);
  final _StockTransferEntryScreenState page;
  final bool edit, loose, barcode;

  @override
  Widget build(BuildContext context) {
    final compact =
        MediaQuery.sizeOf(context).height < DocumentUi.compactHeight;
    final items = DocumentText('Items · ${page._lines.length}',
        bold: true, size: DocumentUi.title);
    final direct = page._mode == 'DIRECT';
    final sideBySide = compact &&
        direct &&
        edit &&
        MediaQuery.sizeOf(context).width >= DocumentUi.minInvoiceWidth * 2;
    return AbsorbPointer(
      absorbing: page._busy,
      child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: DocumentUi.inset.copyWith(
              top: compact ? DocumentUi.xs : DocumentUi.md,
              bottom: DocumentUi.xl),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _TransferRoute(page, edit),
            space,
            if (sideBySide)
              Row(children: [
                items,
                gap,
                Expanded(child: _FindProduct(page, barcode))
              ])
            else ...[
              if (!direct)
                _TransferRequest(page, edit)
              else if (edit)
                _FindProduct(page, barcode),
              space,
              items,
            ],
            if (page._selecting) const LinearProgressIndicator(),
            for (final row in page._lines) ...[
              space,
              _TransferItem(page, row, edit, loose, barcode,
                  key: ObjectKey(row)),
            ],
            space,
            _TransferDetails(page, edit),
            if (page._additionalCharges.isNotEmpty ||
                page._charges.isNotEmpty) ...[
              space,
              _TransferCharges(page, edit),
            ],
            if (page._loadingVoucherLines) const LinearProgressIndicator(),
            for (final voucher in page._postedVouchers) ...[
              space,
              _TransferVoucher(page, voucher),
            ],
          ])),
    );
  }
}

class _TransferFooter extends StatelessWidget {
  const _TransferFooter(this.page, this.save, this.approve);
  final _StockTransferEntryScreenState page;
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
                key: const Key('save_transfer'),
                icon: approve ? null : Icons.save_outlined,
                bright: !approve)),
      if (save && approve) gap,
      if (approve)
        Expanded(
            flex: 2,
            child: DocumentAction(page._approving ? 'Approving…' : 'Approve',
                busy ? null : () => page._submit(approve: true),
                bright: true)),
    ]));
  }
}

class _TransferRoute extends StatelessWidget {
  const _TransferRoute(this.page, this.edit);
  final _StockTransferEntryScreenState page;
  final bool edit;

  @override
  Widget build(BuildContext context) {
    final direct = page._mode == 'DIRECT';
    final canChange = edit && page._lines.isEmpty;
    return Column(children: [
      Row(children: [
        Expanded(
            child: _TransferChoice(
                'Mode',
                direct ? 'Direct' : 'Against request',
                canChange ? page._chooseMode : null)),
        gap,
        Expanded(
            child: _TransferChoice(
                'Transfer date',
                page._displayDate(page._transferDate),
                edit && page._isNew
                    ? () => page._pickDate(page._transferDate, (date) {
                          if (page.mounted) {
                            page._change(() => page._transferDate = date);
                          }
                        })
                    : null,
                icon: Icons.calendar_today_outlined)),
      ]),
      space,
      DocumentPanel(
          Row(children: [
            Expanded(
                child: _TransferChoice(
                    'From',
                    page._locationLabel(page._fromLocationId),
                    canChange ? () => page._pickLocation(true) : null,
                    key: const Key('transfer_from'))),
            const Padding(
                padding: EdgeInsets.symmetric(horizontal: DocumentUi.sm),
                child: Icon(Icons.arrow_forward_rounded,
                    color: green, size: DocumentUi.icon)),
            Expanded(
                child: _TransferChoice(
                    'To',
                    page._toLocationId == null && !direct
                        ? 'From request'
                        : page._locationLabel(page._toLocationId),
                    edit && direct ? () => page._pickLocation(false) : null,
                    key: const Key('transfer_to'))),
          ]),
          color: mint,
          outline: false),
    ]);
  }
}

class _TransferChoice extends StatelessWidget {
  const _TransferChoice(this.label, this.value, this.tap,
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
                  DocumentText(value.isEmpty ? 'Select' : value,
                      bold: true, color: tap == null ? ink : green, lines: 3),
                ])),
            if (tap != null)
              Icon(icon, size: DocumentUi.smallIcon, color: green),
          ])));
}

class _FindProduct extends StatelessWidget {
  const _FindProduct(this.page, this.barcode);
  final _StockTransferEntryScreenState page;
  final bool barcode;

  @override
  Widget build(BuildContext context) => DocumentPanel(
      ConstrainedBox(
          constraints: const BoxConstraints(minHeight: DocumentUi.target),
          child: Row(children: [
            gap,
            const Icon(Icons.search, color: green),
            gap,
            const Expanded(
                child: DocumentText('Find or add product',
                    color: green, bold: true)),
            if (barcode)
              IconButton(
                  tooltip: 'Scan barcode',
                  icon: const Icon(Icons.qr_code_scanner, color: green),
                  onPressed: () => page._pickTransferProduct(camera: true)),
          ])),
      padding: const EdgeInsets.symmetric(
          horizontal: DocumentUi.sm, vertical: DocumentUi.xs),
      tap: () => page._pickTransferProduct());
}

class _TransferRequest extends StatelessWidget {
  const _TransferRequest(this.page, this.edit);
  final _StockTransferEntryScreenState page;
  final bool edit;
  @override
  Widget build(BuildContext context) {
    if (page._loadingRequests && !page._requestLocked) {
      return const LinearProgressIndicator();
    }
    final empty = page._fulfillableRequests.isEmpty;
    final canPick = edit && page._lines.isEmpty;
    final label = page._fromLocationId == null
        ? 'Select From location'
        : empty
            ? 'No open requests. Retry'
            : 'Choose request';
    return DocumentPanel(_TransferChoice('Stock request',
        page._sourceRequestNo ?? label, canPick ? page._pickRequest : null,
        icon: empty ? Icons.refresh : Icons.expand_more));
  }
}

class _TransferItem extends StatelessWidget {
  const _TransferItem(this.page, this.row, this.edit, this.loose, this.barcode,
      {super.key});
  final _StockTransferEntryScreenState page;
  final _TransferLineRow row;
  final bool edit, loose, barcode;

  @override
  Widget build(BuildContext context) {
    final info = [
      if (row.uomLabel?.isNotEmpty == true) row.uomLabel!,
      if (row.uomConversionFactor != 1)
        '${page._units(row.uomConversionFactor)} base units',
      if (barcode && row.matchedBarcode?.isNotEmpty == true)
        row.matchedBarcode!,
    ];
    return DocumentPanel(
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
            child: DocumentText(row.productDisplay,
                bold: true, size: DocumentUi.title)),
        if (edit && page._mode == 'DIRECT')
          IconButton(
              tooltip: 'Remove item',
              onPressed: () {
                page._dirty = true;
                page._removeLine(row);
              },
              icon: const Icon(Icons.close, color: muted)),
      ]),
      if (info.isNotEmpty) DocumentText(info.join(' · '), color: muted),
      if (page._requestLocked && page._status == 'DRAFT')
        DocumentText(
            'Remaining · ${page._units(row.requestRemainingQty)} base units',
            color: green,
            bold: true),
      space,
      _TransferQuantity(page, row, edit, loose),
      if (row.costPriceHint > 0 || row.chargeAmount != 0) space,
      if (row.costPriceHint > 0)
        DocumentPair.amount('Cost', page._money(row.costPriceHint)),
      if (row.chargeAmount != 0)
        DocumentPair.amount('Charges', page._money(row.chargeAmount)),
      if (row.isSerialTracked || row.isBatchTracked) ...[
        space,
        _TransferAllocation(page, row, edit),
      ],
      if (edit || row.remarksCtrl.text.isNotEmpty) ...[
        space,
        _TransferInput(page, 'Item remarks', row.remarksCtrl, edit,
            numeric: false),
      ],
    ]));
  }
}

class _TransferQuantity extends StatelessWidget {
  const _TransferQuantity(this.page, this.row, this.edit, this.loose);
  final _StockTransferEntryScreenState page;
  final _TransferLineRow row;
  final bool edit, loose;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final fields = [
          _TransferInput(
              page, loose ? 'Qty pack' : 'Quantity', row.qtyPackCtrl, edit,
              key: ValueKey('transfer_pack_${row.productId}')),
          if (loose) _TransferInput(page, 'Qty loose', row.qtyLooseCtrl, edit),
          if (page._isLikelyInterEntity)
            _TransferInput(page, 'Sales price', row.salesPriceCtrl, edit),
        ];
        final half = (box.maxWidth - DocumentUi.sm) / 2;
        final pair = half >=
            MediaQuery.textScalerOf(context).scale(DocumentUi.target * 2);
        return Wrap(
            spacing: DocumentUi.sm,
            runSpacing: DocumentUi.md,
            children: [
              for (var i = 0; i < fields.length; i++)
                SizedBox(
                    width: pair && (i.isOdd || i + 1 < fields.length)
                        ? half
                        : box.maxWidth,
                    child: fields[i]),
            ]);
      });
}

class _TransferInput extends StatelessWidget {
  const _TransferInput(this.page, this.label, this.controller, this.edit,
      {super.key, this.numeric = true});
  final _StockTransferEntryScreenState page;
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

class _TransferAllocation extends StatelessWidget {
  const _TransferAllocation(this.page, this.row, this.edit);
  final _StockTransferEntryScreenState page;
  final _TransferLineRow row;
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
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      DocumentText(row.isBatchTracked ? 'Batches' : 'Serial numbers',
          bold: true, color: green),
      if (row.batchCandidates.isEmpty && row.serialCandidates.isEmpty)
        const DocumentText('No available stock', color: muted),
      for (final batch in row.batchCandidates) ...[
        space,
        DocumentText(
            [
              batch.batchNo,
              if (batch.expiryDate != null) 'Expires ${batch.expiryDate}'
            ].join(' · '),
            bold: true),
        DocumentText('Available · ${batch.availableBalance}', color: muted),
        space,
        _TransferInput(page, 'Base quantity', batch.qtyCtrl, edit),
      ],
      for (final serial in row.serialCandidates)
        CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: DocumentText(serial.serialNo),
            value: serial.selected,
            onChanged: edit
                ? (v) => page._change(() => serial.selected = v ?? false)
                : null),
      if (error != null) DocumentText(error, color: DocumentUi.warning),
    ]);
  }
}

class _TransferDetails extends StatelessWidget {
  const _TransferDetails(this.page, this.edit);
  final _StockTransferEntryScreenState page;
  final bool edit;
  @override
  Widget build(BuildContext context) => DocumentSection(
      Icons.notes_outlined,
      'Transfer details',
      Padding(
          padding: DocumentUi.inset,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _TransferInput(page, 'Remarks', page._remarksCtrl, edit,
                numeric: false),
            if (page._preparedByName != null)
              DocumentPair('Prepared by', page._preparedByName!),
            if (page._authorisedByName != null)
              DocumentPair('Approved by', page._authorisedByName!),
          ])),
      note: page._remarksCtrl.text);
}

class _TransferCharges extends StatelessWidget {
  const _TransferCharges(this.page, this.edit);
  final _StockTransferEntryScreenState page;
  final bool edit;
  @override
  Widget build(BuildContext context) => DocumentSection(
      Icons.payments_outlined,
      'Additional charges',
      Padding(
          padding: DocumentUi.inset,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            DocumentText(
                page._isLikelyInterEntity
                    ? 'Charges post when the receiving group records the purchase.'
                    : 'Charges post with the transfer journal.',
                color: muted),
            for (final row in page._charges) ...[
              Row(key: ObjectKey(row), children: [
                Expanded(
                    child: _TransferChoice('Charge type', row.chargeName,
                        edit ? () => page._pickCharge(row) : null)),
                if (edit)
                  IconButton(
                      tooltip: 'Remove charge',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () {
                        page._dirty = true;
                        page._removeCharge(row);
                      }),
              ]),
              space,
              _TransferInput(
                  page,
                  row.nature == 'DEDUCT' ? 'Deduct amount' : 'Add amount',
                  row.amountCtrl,
                  edit,
                  key: ObjectKey(row.amountCtrl)),
              space,
            ],
            if (edit && page._additionalCharges.isNotEmpty)
              TextButton.icon(
                  onPressed: () => page._pickCharge(),
                  icon: const Icon(Icons.add),
                  label: const Text('Add charge')),
            DocumentPair.amount(
                'Total charges', page._money(page._chargesTotal)),
          ])),
      note: page._charges.isEmpty ? null : page._money(page._chargesTotal));
}

class _TransferVoucher extends StatelessWidget {
  const _TransferVoucher(this.page, this.voucher);
  final _StockTransferEntryScreenState page;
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
