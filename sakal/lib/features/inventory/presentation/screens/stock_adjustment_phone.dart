part of 'stock_adjustment_entry_screen.dart';

extension _AdjustmentPhoneActions on _StockAdjustmentEntryScreenState {
  void _change([VoidCallback? update]) => _updatePhone(() {
        update?.call();
        _dirty = true;
      });

  String _units(num value) =>
      value.toString().replaceFirst(RegExp(r'\.0+$'), '');

  String _money(num value) => AppNumberFormat.amount(value.toDouble(),
      ref.read(sessionProvider)?.numberFormat ?? 'INTERNATIONAL');

  Future<void> _problem(String message) async {
    if (_alertOpen || !mounted) return;
    FocusScope.of(context).unfocus();
    _alertOpen = true;
    try {
      await showDialog<bool>(
          context: context,
          builder: (_) => DocumentProblemDialog(
              title: 'Check stock adjustment', message: message));
    } finally {
      _alertOpen = false;
    }
  }

  bool _canSubmitPhone() {
    if (!_editable) return false;
    if (_lines.isEmpty) {
      unawaited(_problem('Add at least one product to this adjustment.'));
      return false;
    }
    final empty = _lines
        .where((l) => l.qtyPack < 0 || l.qtyLoose < 0 || l.baseQty <= 0)
        .firstOrNull;
    if (empty != null) {
      unawaited(_problem('Enter a quantity for ${empty.productDisplay}.'));
      return false;
    }
    return true;
  }

  Future<void> _retryAllocation(_AdjLineRow row) async {
    if (_busy || !_lines.contains(row)) return;
    _updatePhone(() => row.candidatesFailed = false);
    final serial = row.savedLineSerial;
    if (serial != null) {
      await _loadSavedBatchSerial(row, serial);
    } else {
      await _onDirectionChanged(row);
    }
  }

  Future<bool?> _confirmApproval() async {
    if (_dirty) {
      await _problem('Save your changes before approving this adjustment.');
      return false;
    }
    final up = _lines.where((l) => l.isIncrease).length;
    final down = _lines.length - up;
    return drawer<bool>(
        context,
        'Approve stock adjustment',
        (c) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  DocumentPair('Adjustment', _adjustmentNo!),
                  DocumentPair('Location', _locationLabel(_locationId)),
                  DocumentPair('Reason', _reasonLabel(_reasonId)),
                  DocumentPair('Items', [
                    if (up > 0) '$up increase',
                    if (down > 0) '$down decrease',
                  ].join(' · ')),
                  space,
                  const DocumentNote(
                      'Approval changes stock at this location at its current cost and posts the adjustment journal. You cannot edit it afterwards.'),
                  space,
                  DocumentAction(
                      'Approve adjustment', () => Navigator.pop(c, true),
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
      await _approveAdjustment();
    } else {
      if (!_canSubmitPhone()) return;
      await _saveDraft();
    }
    if (mounted && _actionError != null) await _problem(_actionError!);
  }

  Future<void> _pickAdjustmentProduct({bool camera = false}) async {
    if (!_editable || _busy) return;
    if (_locationId == null) {
      await _problem('Choose the location first.');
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
          !_editable ||
          ref.read(sessionProvider) != session) {
        return;
      }
      if (_isDuplicateProduct(product['id'] as String)) {
        await _problem(
            'This product is already on the adjustment. Edit that item instead.');
        return;
      }
      _dirty = true;
      _addLine();
      await _onProductSelected(_lines.last, product);
    } finally {
      if (mounted) _updatePhone(() => _selecting = false);
    }
  }

  Future<void> _pickLocation() async {
    if (!_editable || _busy || _lines.isNotEmpty) return;
    final result = await DocumentPicker<Map<String, dynamic>>(
        rows: _locations,
        title: 'Location',
        label: (l) => l['location_name'] as String).pick(context);
    if (!mounted || result == null || !_editable || _lines.isNotEmpty) return;
    final id = result['id'] as String;
    if (id != _locationId) _change(() => _locationId = id);
  }

  Future<String?> _pickReason(String title, {bool allowNone = false}) async {
    final rows = [
      if (allowNone) <String, dynamic>{'id': '', 'description': 'Same as adjustment'},
      ..._reasons,
    ];
    final result = await DocumentPicker<Map<String, dynamic>>(
        rows: rows,
        title: title,
        label: (r) => r['description'] as String).pick(context);
    return result?['id'] as String?;
  }

  Future<void> _pickHeaderReason() async {
    if (!_editable || _busy) return;
    final id = await _pickReason('Reason');
    if (mounted && id != null && _editable) _change(() => _reasonId = id);
  }

  Future<void> _pickLineReason(_AdjLineRow row) async {
    if (!_editable || _busy) return;
    final id = await _pickReason('Reason for this item', allowNone: true);
    if (mounted && id != null && _editable && _lines.contains(row)) {
      _change(() => row.reasonId = id.isEmpty ? null : id);
    }
  }

  void _setDirection(_AdjLineRow row, String flag) {
    if (!_editable || _busy || row.adjustFlag == flag) return;
    _change(() => row.adjustFlag = flag);
    unawaited(_onDirectionChanged(row));
  }
}

class _AdjustmentPhone extends StatelessWidget {
  const _AdjustmentPhone(
      {required this.page,
      required this.save,
      required this.approve,
      required this.loose,
      required this.barcode});
  final _StockAdjustmentEntryScreenState page;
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
                          : _AdjustmentForm(page, save, loose, barcode)),
              if (ready) _AdjustmentFooter(page, save, approve),
            ])));
  }
}

class _AdjustmentForm extends StatelessWidget {
  const _AdjustmentForm(this.page, this.edit, this.loose, this.barcode);
  final _StockAdjustmentEntryScreenState page;
  final bool edit, loose, barcode;

  @override
  Widget build(BuildContext context) {
    final compact =
        MediaQuery.sizeOf(context).height < DocumentUi.compactHeight;
    return AbsorbPointer(
      absorbing: page._busy,
      child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: DocumentUi.inset.copyWith(
              top: compact ? DocumentUi.xs : DocumentUi.md,
              bottom: DocumentUi.xl),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _AdjustmentTop(page, edit),
            space,
            if (edit) ...[
              _FindAdjustmentProduct(page, barcode),
              space,
            ],
            DocumentText('Items · ${page._lines.length}',
                bold: true, size: DocumentUi.title),
            if (page._selecting) const LinearProgressIndicator(),
            if (page._lines.isEmpty && edit) ...[
              space,
              const DocumentNote(
                  'Add each product to correct, then choose whether the stock goes up or down.'),
            ],
            for (final row in page._lines) ...[
              space,
              _AdjustmentItem(page, row, edit, loose, barcode,
                  key: ObjectKey(row)),
            ],
            space,
            _AdjustmentDetails(page, edit),
            if (page._loadingVoucherLines) const LinearProgressIndicator(),
            for (final voucher in page._postedVouchers) ...[
              space,
              _AdjustmentVoucher(page, voucher),
            ],
          ])),
    );
  }
}

class _AdjustmentFooter extends StatelessWidget {
  const _AdjustmentFooter(this.page, this.save, this.approve);
  final _StockAdjustmentEntryScreenState page;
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
                key: const Key('save_adjustment'),
                icon: approve ? null : Icons.save_outlined,
                bright: !approve)),
      if (save && approve) gap,
      if (approve)
        Expanded(
            flex: 2,
            child: DocumentAction(page._approving ? 'Approving…' : 'Approve',
                busy ? null : () => page._submit(approve: true),
                key: const Key('approve_adjustment'),
                bright: true)),
    ]));
  }
}

class _AdjustmentTop extends StatelessWidget {
  const _AdjustmentTop(this.page, this.edit);
  final _StockAdjustmentEntryScreenState page;
  final bool edit;

  @override
  Widget build(BuildContext context) => Column(children: [
        Row(children: [
          Expanded(
              child: _AdjustmentChoice(
                  'Adjustment date',
                  page._displayDate(page._adjustmentDate),
                  edit && page._isNew
                      ? () => page._pickDate(page._adjustmentDate, (date) {
                            if (page.mounted) {
                              page._change(() => page._adjustmentDate = date);
                            }
                          })
                      : null,
                  icon: Icons.calendar_today_outlined)),
          gap,
          Expanded(
              child: _AdjustmentChoice(
                  'Reason',
                  page._reasonLabel(page._reasonId),
                  edit ? page._pickHeaderReason : null,
                  key: const Key('adjustment_reason'))),
        ]),
        space,
        DocumentPanel(
            _AdjustmentChoice(
                'Location',
                page._locationLabel(page._locationId),
                edit && page._lines.isEmpty ? page._pickLocation : null,
                key: const Key('adjustment_location')),
            color: mint,
            outline: false),
      ]);
}

class _AdjustmentChoice extends StatelessWidget {
  const _AdjustmentChoice(this.label, this.value, this.tap,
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
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  DocumentText(label, size: DocumentUi.label, color: muted),
                  DocumentText(
                      value.isEmpty ? (tap == null ? '—' : empty) : value,
                      bold: true,
                      color: tap == null ? ink : green,
                      lines: 3),
                ])),
            if (tap != null)
              Icon(icon, size: DocumentUi.smallIcon, color: green),
          ])));
}

class _FindAdjustmentProduct extends StatelessWidget {
  const _FindAdjustmentProduct(this.page, this.barcode);
  final _StockAdjustmentEntryScreenState page;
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
                  onPressed: () => page._pickAdjustmentProduct(camera: true)),
          ])),
      padding: const EdgeInsets.symmetric(
          horizontal: DocumentUi.sm, vertical: DocumentUi.xs),
      tap: () => page._pickAdjustmentProduct());
}

class _AdjustmentItem extends StatelessWidget {
  const _AdjustmentItem(
      this.page, this.row, this.edit, this.loose, this.barcode,
      {super.key});
  final _StockAdjustmentEntryScreenState page;
  final _AdjLineRow row;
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
    final system = row.systemQty;
    final after = system == null
        ? null
        : row.isIncrease
            ? system + row.baseQty
            : system - row.baseQty;
    final id = row.productId ?? '${row.hashCode}';
    return DocumentPanel(
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
            child: DocumentText(row.productDisplay,
                bold: true, size: DocumentUi.title)),
        if (edit)
          IconButton(
              tooltip: 'Remove item',
              onPressed: () {
                page._dirty = true;
                page._removeLine(row);
              },
              icon: const Icon(Icons.close, color: muted)),
      ]),
      if (info.isNotEmpty) DocumentText(info.join(' · '), color: muted),
      space,
      if (edit)
        Wrap(spacing: DocumentUi.sm, runSpacing: DocumentUi.xs, children: [
          ChoiceChip(
              key: ValueKey('adjustment_up_$id'),
              avatar: const Icon(Icons.add, size: DocumentUi.smallIcon),
              label: const Text('Increase'),
              selected: row.isIncrease,
              onSelected: (_) => page._setDirection(row, '+')),
          ChoiceChip(
              key: ValueKey('adjustment_down_$id'),
              avatar: const Icon(Icons.remove, size: DocumentUi.smallIcon),
              label: const Text('Decrease'),
              selected: !row.isIncrease,
              onSelected: (_) => page._setDirection(row, '-')),
        ])
      else
        row.isIncrease
            ? const DocumentBadge('Increase')
            : const DocumentBadge('Decrease',
                fg: DocumentUi.amber, bg: DocumentUi.amberBg),
      if (system != null && edit) ...[
        space,
        DocumentText(
            'In stock · ${page._units(system)} → ${page._units(after!)} base units',
            color: after < 0 ? DocumentUi.warning : green,
            bold: true),
      ],
      space,
      _AdjustmentQuantity(page, row, edit, loose),
      if (row.isBatchTracked || row.isSerialTracked) ...[
        space,
        row.isIncrease
            ? _AdjustmentNewLots(page, row, edit, loose)
            : _AdjustmentExisting(page, row, edit),
      ],
      space,
      _AdjustmentChoice(
          'Reason for this item',
          row.reasonId == null
              ? 'Same as adjustment'
              : page._reasonLabel(row.reasonId),
          edit ? () => page._pickLineReason(row) : null,
          key: ValueKey('adjustment_line_reason_$id')),
      if (edit || row.remarksCtrl.text.isNotEmpty) ...[
        space,
        _AdjustmentInput(page, 'Item remarks', row.remarksCtrl, edit,
            numeric: false),
      ],
    ]));
  }
}

class _AdjustmentQuantity extends StatelessWidget {
  const _AdjustmentQuantity(this.page, this.row, this.edit, this.loose);
  final _StockAdjustmentEntryScreenState page;
  final _AdjLineRow row;
  final bool edit, loose;
  @override
  Widget build(BuildContext context) {
    final id = row.productId ?? '${row.hashCode}';
    return _AdjustmentPair([
      _AdjustmentInput(
          page, loose ? 'Qty pack' : 'Quantity', row.qtyPackCtrl, edit,
          key: ValueKey('adjustment_pack_$id')),
      if (loose)
        _AdjustmentInput(page, 'Qty loose', row.qtyLooseCtrl, edit,
            key: ValueKey('adjustment_loose_$id')),
    ]);
  }
}

/// Two fields side by side when there is room, otherwise stacked.
class _AdjustmentPair extends StatelessWidget {
  const _AdjustmentPair(this.fields);
  final List<Widget> fields;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final half = (box.maxWidth - DocumentUi.sm) / 2;
        final pair = fields.length == 2 &&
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

class _AdjustmentInput extends StatelessWidget {
  const _AdjustmentInput(this.page, this.label, this.controller, this.edit,
      {super.key, this.numeric = true});
  final _StockAdjustmentEntryScreenState page;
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

/// '+' lines: the new batches or serial numbers being added.
class _AdjustmentNewLots extends StatelessWidget {
  const _AdjustmentNewLots(this.page, this.row, this.edit, this.loose);
  final _StockAdjustmentEntryScreenState page;
  final _AdjLineRow row;
  final bool edit, loose;

  @override
  Widget build(BuildContext context) {
    final batch = row.isBatchTracked;
    final entered = batch
        ? row.newBatchQtySum
        : row.newSerialRows
            .where((s) => s.serialCtrl.text.trim().isNotEmpty)
            .length;
    final done = batch
        ? (entered - row.baseQty).abs() < 0.0001
        : entered == row.baseQty.round();
    final error = edit ? page._batchSerialError(row) : null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
            child: DocumentText(batch ? 'New batches' : 'New serial numbers',
                bold: true, color: green)),
        DocumentText('${page._units(entered)} of ${page._units(row.baseQty)}',
            bold: true, color: done ? green : DocumentUi.warning),
      ]),
      if (batch)
        for (final (i, b) in row.newBatchRows.indexed) ...[
          space,
          _AdjustmentNewBatch(page, row, b, edit, loose, i, key: ObjectKey(b)),
        ]
      else
        for (final s in row.newSerialRows) ...[
          space,
          Row(key: ObjectKey(s), children: [
            Expanded(
                child: _AdjustmentInput(page, 'Serial number', s.serialCtrl,
                    edit,
                    numeric: false)),
            if (edit)
              IconButton(
                  tooltip: 'Remove serial',
                  onPressed: () => page._change(() {
                        row.newSerialRows.remove(s);
                        page.deferRowDisposal(s);
                      }),
                  icon: const Icon(Icons.close, color: muted)),
          ]),
        ],
      if (edit)
        Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
                key: ValueKey(
                    'adjustment_add_${batch ? 'batch' : 'serial'}_${row.productId}'),
                onPressed: () => page._change(() => batch
                    ? row.newBatchRows.add(_AdjNewBatchRow())
                    : row.newSerialRows.add(_AdjNewSerialRow())),
                icon: const Icon(Icons.add),
                label: Text(batch ? 'Add batch' : 'Add serial'))),
      if (error != null) DocumentText(error, color: DocumentUi.warning),
    ]);
  }
}

class _AdjustmentNewBatch extends StatelessWidget {
  const _AdjustmentNewBatch(this.page, this.row, this.batch, this.edit,
      this.loose, this.index,
      {super.key});
  final _StockAdjustmentEntryScreenState page;
  final _AdjLineRow row;
  final _AdjNewBatchRow batch;
  final bool edit, loose;
  final int index;

  @override
  Widget build(BuildContext context) => DocumentPanel(
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
              child: _AdjustmentInput(
                  page, 'Batch number', batch.batchNoCtrl, edit,
                  key: ValueKey('adjustment_batch_no_${row.productId}_$index'),
                  numeric: false)),
          if (edit)
            IconButton(
                tooltip: 'Remove batch',
                onPressed: () => page._change(() {
                      row.newBatchRows.remove(batch);
                      page.deferRowDisposal(batch);
                    }),
                icon: const Icon(Icons.close, color: muted)),
        ]),
        space,
        Row(children: [
          Expanded(
              child: _AdjustmentChoice(
                  'Expiry date',
                  batch.expiryDate == null
                      ? ''
                      : page._displayDate(batch.expiryDate),
                  edit
                      ? () => _pick(context, batch.expiryDate,
                          (d) => batch.expiryDate = d,
                          future: true)
                      : null,
                  icon: Icons.calendar_today_outlined,
                  empty: 'Optional')),
          gap,
          Expanded(
              child: _AdjustmentChoice(
                  'Made on',
                  batch.manufacturingDate == null
                      ? ''
                      : page._displayDate(batch.manufacturingDate),
                  edit
                      ? () => _pick(context, batch.manufacturingDate,
                          (d) => batch.manufacturingDate = d)
                      : null,
                  icon: Icons.calendar_today_outlined,
                  empty: 'Optional')),
        ]),
        space,
        _AdjustmentPair([
          _AdjustmentInput(
              page, loose ? 'Qty pack' : 'Quantity', batch.qtyPackCtrl, edit,
              key: ValueKey('adjustment_batch_pack_${row.productId}_$index')),
          if (loose)
            _AdjustmentInput(page, 'Qty loose', batch.qtyLooseCtrl, edit,
                key: ValueKey('adjustment_batch_loose_${row.productId}_$index')),
        ]),
      ]),
      color: DocumentUi.faint,
      outline: false);

  // An expiry date is normally in the future, so it is not capped at today.
  Future<void> _pick(BuildContext context, DateTime? current,
      void Function(DateTime) set,
      {bool future = false}) async {
    final now = DateTime.now();
    final d = await showDatePicker(
        context: context,
        initialDate: current ?? now,
        firstDate: DateTime(2000),
        lastDate: future ? DateTime(now.year + 30) : now);
    if (d != null && page.mounted) page._change(() => set(d));
  }
}

/// '-' lines: the batches or serial numbers on hand to take out.
class _AdjustmentExisting extends StatelessWidget {
  const _AdjustmentExisting(this.page, this.row, this.edit);
  final _StockAdjustmentEntryScreenState page;
  final _AdjLineRow row;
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
    final batch = row.isBatchTracked;
    final chosen = batch
        ? row.existingBatchQtySum
        : row.selectedExistingSerialCount.toDouble();
    final done = batch
        ? (chosen - row.baseQty).abs() < 0.0001
        : chosen.round() == row.baseQty.round();
    final error = edit ? page._batchSerialError(row) : null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
            child: DocumentText(
                batch ? 'Batches to take out' : 'Serial numbers to take out',
                bold: true,
                color: green)),
        DocumentText('${page._units(chosen)} of ${page._units(row.baseQty)}',
            bold: true, color: done ? green : DocumentUi.warning),
      ]),
      if (row.batchCandidates.isEmpty && row.serialCandidates.isEmpty)
        const DocumentText('Nothing in stock at this location', color: muted),
      for (final b in row.batchCandidates) ...[
        space,
        DocumentText(
            [b.batchNo, if (b.expiryDate != null) 'Expires ${b.expiryDate}']
                .join(' · '),
            bold: true),
        if (edit)
          DocumentText('In stock · ${page._units(b.availableBalance)}',
              color: muted),
        space,
        _AdjustmentInput(page, 'Base quantity', b.qtyCtrl, edit,
            key: ValueKey('adjustment_batch_${row.productId}_${b.batchNo}')),
      ],
      for (final s in row.serialCandidates)
        CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: DocumentText(s.serialNo),
            value: s.selected,
            onChanged: edit
                ? (v) => page._change(() => s.selected = v ?? false)
                : null),
      if (error != null) DocumentText(error, color: DocumentUi.warning),
    ]);
  }
}

class _AdjustmentDetails extends StatelessWidget {
  const _AdjustmentDetails(this.page, this.edit);
  final _StockAdjustmentEntryScreenState page;
  final bool edit;
  @override
  Widget build(BuildContext context) => DocumentSection(
      Icons.notes_outlined,
      'Adjustment details',
      Padding(
          padding: DocumentUi.inset,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _AdjustmentInput(page, 'Remarks', page._remarksCtrl, edit,
                numeric: false),
            if (page._preparedByName != null)
              DocumentPair('Prepared by', page._preparedByName!),
            if (page._authorisedByName != null)
              DocumentPair('Approved by', page._authorisedByName!),
          ])),
      note: page._remarksCtrl.text);
}

class _AdjustmentVoucher extends StatelessWidget {
  const _AdjustmentVoucher(this.page, this.voucher);
  final _StockAdjustmentEntryScreenState page;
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
