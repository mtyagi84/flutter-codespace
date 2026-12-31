part of 'opening_stock_entry_screen.dart';

extension _OpeningPhoneActions on _OpeningStockEntryScreenState {
  void _change([VoidCallback? update]) => _updatePhone(() {
        update?.call();
        _dirty = true;
      });

  String _units(num value) =>
      value.toString().replaceFirst(RegExp(r'\.0+$'), '');

  String _money(num value) => AppNumberFormat.amount(value.toDouble(),
      ref.read(sessionProvider)?.numberFormat ?? 'INTERNATIONAL');

  double get _totalValue =>
      _lines.fold(0.0, (s, l) => s + l.baseQty * l.unitCost);

  Future<void> _problem(String message) async {
    if (_alertOpen || !mounted) return;
    FocusScope.of(context).unfocus();
    _alertOpen = true;
    try {
      await showDialog<bool>(
          context: context,
          builder: (_) => DocumentProblemDialog(
              title: 'Check opening stock', message: message));
    } finally {
      _alertOpen = false;
    }
  }

  bool _canSubmitPhone() {
    if (!_editable) return false;
    if (_lines.isEmpty) {
      unawaited(_problem('Add at least one product to the opening stock.'));
      return false;
    }
    if (_lines.any((l) => l.productId == null)) {
      unawaited(_problem('Check the products on this opening stock.'));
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

  Future<bool?> _confirmApproval() async {
    if (_dirty) {
      await _problem('Save your changes before approving this opening stock.');
      return false;
    }
    return drawer<bool>(
        context,
        'Approve opening stock',
        (c) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  DocumentPair('Opening stock', _openingNo!),
                  DocumentPair('Location', _locationLabel(_locationId)),
                  DocumentPair('Lines', '${_lines.length}'),
                  DocumentPair.amount('Total value', _money(_totalValue)),
                  space,
                  DocumentNote(_postGl
                      ? 'Approval sets the stock and cost of every line and posts a journal: each product’s stock account against the opening stock equity account. It cannot be undone.'
                      : 'Approval sets the stock and cost of every line. It posts no accounting entry and cannot be undone.'),
                  space,
                  DocumentAction(
                      'Approve opening stock', () => Navigator.pop(c, true),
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
      await _approveOpeningStock();
    } else {
      if (!_canSubmitPhone()) return;
      await _saveDraft();
    }
    if (mounted && _actionError != null) await _problem(_actionError!);
  }

  Future<void> _pickOpeningProduct({bool camera = false}) async {
    if (!_editable || _busy) return;
    if (_locationId == null) {
      await _problem('Choose the location first.');
      return;
    }
    final session = ref.read(sessionProvider)!;
    final repository = _ds;
    _updatePhone(() => _selecting = true);
    final Map<String, dynamic>? product;
    try {
      product = await MobileProductPicker(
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
    } finally {
      // Nothing is loading while the user decides below.
      if (mounted) _updatePhone(() => _selecting = false);
    }
    final picked = product;
    if (!mounted || picked == null || !_editable) return;
    {
      final tracked = picked['tracking_type'] == 'BATCH' ||
          picked['tracking_type'] == 'BATCH_WITH_EXPIRY' ||
          picked['tracking_type'] == 'SERIAL';
      final existing =
          _lines.where((l) => l.productId == picked['id']).lastOrNull;
      // A batch or serial product takes one line per lot; anything else is
      // usually one line, so a second pick asks first.
      if (existing != null && !tracked) {
        final choice = await drawer<String>(
            context,
            'Already on the list',
            (c) => Column(mainAxisSize: MainAxisSize.min, children: [
                  DocumentText(existing.productDisplay, bold: true),
                  space,
                  DocumentChoice(Icons.edit_outlined, 'Edit the existing line',
                      () => Navigator.pop(c, 'edit')),
                  DocumentChoice(Icons.add, 'Add another line',
                      () => Navigator.pop(c, 'new')),
                ]));
        if (!mounted || choice != 'new') return;
      }
      _dirty = true;
      final row = _addLineFromProduct(picked,
          matchedCode: picked['matched_barcode'] as String?);
      row.uomId = (picked['matched_uom_id'] ?? row.uomId) as String?;
      row.uomConversionFactor =
          (picked['matched_uom_conversion_factor'] as num? ?? 1).toDouble();
      row.uomLabel = (picked['matched_uom_label'] ?? row.uomLabel) as String?;
      unawaited(_refreshAllAlreadyEstablished());
    }
  }

  Future<void> _pickLocation() async {
    if (!_editable || _busy) return;
    final result = await DocumentPicker<Map<String, dynamic>>(
        rows: _locations,
        title: 'Location',
        label: (l) => l['location_name'] as String).pick(context);
    if (!mounted || result == null || !_editable) return;
    final id = result['id'] as String;
    if (id == _locationId) return;
    _change(() => _locationId = id);
    unawaited(_refreshAllAlreadyEstablished());
  }

  Future<void> _pickLineDate(DateTime? current, void Function(DateTime) set,
      {bool future = false}) async {
    final now = DateTime.now();
    final d = await showDatePicker(
        context: context,
        initialDate: current ?? now,
        firstDate: DateTime(2000),
        lastDate: future ? DateTime(now.year + 30) : now);
    if (d != null && mounted) _change(() => set(d));
  }
}

class _OpeningPhone extends StatelessWidget {
  const _OpeningPhone(
      {required this.page,
      required this.save,
      required this.approve,
      required this.loose,
      required this.scan});
  final _OpeningStockEntryScreenState page;
  final bool save, approve, loose, scan;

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
                          : _OpeningForm(page, save, loose, scan)),
              if (ready) _OpeningFooter(page, save, approve),
            ])));
  }
}

class _OpeningForm extends StatelessWidget {
  const _OpeningForm(this.page, this.edit, this.loose, this.scan);
  final _OpeningStockEntryScreenState page;
  final bool edit, loose, scan;

  @override
  Widget build(BuildContext context) {
    final lines = page._lines;
    return AbsorbPointer(
      absorbing: page._busy,
      child: CustomScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverPadding(
              padding: DocumentUi.inset.copyWith(top: DocumentUi.md),
              sliver: SliverList.list(children: [
                _OpeningTop(page, edit),
                space,
                if (edit) ...[
                  DocumentPanel(
                      ConstrainedBox(
                          constraints: const BoxConstraints(
                              minHeight: DocumentUi.target),
                          child: Row(children: [
                            gap,
                            const Icon(Icons.search, color: green),
                            gap,
                            const Expanded(
                                child: DocumentText('Find or add product',
                                    color: green, bold: true)),
                            if (scan)
                              IconButton(
                                  tooltip: 'Scan barcode',
                                  icon: const Icon(Icons.qr_code_scanner,
                                      color: green),
                                  onPressed: () =>
                                      page._pickOpeningProduct(camera: true)),
                          ])),
                      padding: const EdgeInsets.symmetric(
                          horizontal: DocumentUi.sm, vertical: DocumentUi.xs),
                      tap: () => page._pickOpeningProduct()),
                  if (page.canExcelUpload) ...[
                    space,
                    Wrap(spacing: DocumentUi.sm, children: [
                      OutlinedButton.icon(
                          key: const Key('opening_upload'),
                          onPressed: page._busy ? null : page._uploadExcel,
                          icon: const Icon(Icons.upload_file),
                          label: const Text('Upload Excel')),
                      TextButton.icon(
                          onPressed: page._downloadTemplate,
                          icon: const Icon(Icons.download),
                          label: const Text('Template')),
                    ]),
                  ],
                  space,
                ],
                Row(children: [
                  Expanded(
                      child: DocumentText('Lines · ${lines.length}',
                          bold: true, size: DocumentUi.title)),
                  DocumentText(page._money(page._totalValue),
                      key: const Key('opening_total'),
                      bold: true,
                      color: green),
                ]),
                if (page._selecting ||
                    page._uploadingExcel ||
                    page._checkingExisting)
                  const LinearProgressIndicator(),
                if (lines.isEmpty && edit) ...[
                  space,
                  const DocumentNote(
                      'Add each product with its quantity and cost. A batch or serial product takes one line per batch or serial number.'),
                ],
              ]),
            ),
            SliverPadding(
              padding: DocumentUi.inset,
              sliver: SliverList.builder(
                  itemCount: lines.length,
                  itemBuilder: (context, i) => Padding(
                      padding: const EdgeInsets.only(top: DocumentUi.md),
                      child: _OpeningItem(page, lines[i], i, edit, loose,
                          key: ObjectKey(lines[i])))),
            ),
            SliverPadding(
              padding: DocumentUi.inset
                  .copyWith(top: DocumentUi.md, bottom: DocumentUi.xl),
              sliver: SliverToBoxAdapter(child: _OpeningDetails(page, edit)),
            ),
          ]),
    );
  }
}

class _OpeningTop extends StatelessWidget {
  const _OpeningTop(this.page, this.edit);
  final _OpeningStockEntryScreenState page;
  final bool edit;

  @override
  Widget build(BuildContext context) => Column(children: [
        _OpeningChoice(
            'Opening date',
            page._displayDate(page._openingDate),
            edit && !page._postGl
                ? () => page._pickDate(page._openingDate,
                    (d) => page._change(() => page._openingDate = d))
                : null,
            icon: Icons.calendar_today_outlined),
        space,
        DocumentPanel(
            _OpeningChoice('Location', page._locationLabel(page._locationId),
                edit ? page._pickLocation : null,
                key: const Key('opening_location')),
            color: mint,
            outline: false),
        space,
        DocumentPanel(
            SwitchListTile(
                key: const Key('opening_post_gl'),
                contentPadding: EdgeInsets.zero,
                value: page._postGl,
                onChanged: edit
                    ? (v) {
                        page._dirty = true;
                        page._onPostGlChanged(v);
                      }
                    : null,
                title: const DocumentText('Post to the ledger', bold: true),
                subtitle: const DocumentText(
                    'Posts the stock value against the opening stock equity account, dated the start of the financial year.',
                    color: muted,
                    size: DocumentUi.label)),
            padding: const EdgeInsets.symmetric(horizontal: DocumentUi.md)),
      ]);
}

class _OpeningChoice extends StatelessWidget {
  const _OpeningChoice(this.label, this.value, this.tap,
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

class _OpeningItem extends StatelessWidget {
  const _OpeningItem(this.page, this.row, this.index, this.edit, this.loose,
      {super.key});
  final _OpeningStockEntryScreenState page;
  final _OpeningLineRow row;
  final int index;
  final bool edit, loose;

  @override
  Widget build(BuildContext context) {
    final id = '${row.productId}_$index';
    final info = [
      if (row.uomLabel?.isNotEmpty == true) row.uomLabel!,
      if (row.uomConversionFactor != 1)
        '${page._units(row.uomConversionFactor)} base units',
      if (row.matchedBarcode?.isNotEmpty == true &&
          (page.ref.read(sessionProvider)?.enableBarcode ?? false))
        row.matchedBarcode!,
    ];
    return DocumentPanel(
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
            child: DocumentText(row.productDisplay,
                bold: true, size: DocumentUi.title)),
        if (edit)
          IconButton(
              tooltip: 'Remove line',
              onPressed: () {
                page._dirty = true;
                page._removeLine(row);
              },
              icon: const Icon(Icons.close, color: muted)),
      ]),
      if (info.isNotEmpty) DocumentText(info.join(' · '), color: muted),
      if (row.alreadyEstablished)
        const DocumentText(
            'Already has stock or cost here, so approval will be refused.',
            color: DocumentUi.warning,
            bold: true),
      _OpeningLot(page, row, id, edit),
      space,
      _OpeningPair([
        _OpeningInput(
            page, loose ? 'Qty pack' : 'Quantity', row.qtyPackCtrl, edit,
            key: ValueKey('opening_pack_$id')),
        if (loose)
          _OpeningInput(page, 'Qty loose', row.qtyLooseCtrl, edit,
              key: ValueKey('opening_loose_$id')),
      ]),
      space,
      _OpeningCost(page, row, id, edit),
      if (edit || row.remarksCtrl.text.isNotEmpty) ...[
        space,
        _OpeningInput(page, 'Line remarks', row.remarksCtrl, edit,
            numeric: false),
      ],
    ]));
  }
}

/// Batch number and dates, or the serial number — one lot per line.
class _OpeningLot extends StatelessWidget {
  const _OpeningLot(this.page, this.row, this.id, this.edit);
  final _OpeningStockEntryScreenState page;
  final _OpeningLineRow row;
  final String id;
  final bool edit;

  @override
  Widget build(BuildContext context) {
    if (row.isSerialTracked) {
      return Padding(
          padding: const EdgeInsets.only(top: DocumentUi.md),
          child: _OpeningInput(page, 'Serial number', row.serialNoCtrl, edit,
              key: ValueKey('opening_serial_$id'), numeric: false));
    }
    if (!row.isBatchTracked) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: DocumentUi.md),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _OpeningInput(page, 'Batch number', row.batchNoCtrl, edit,
            key: ValueKey('opening_batch_$id'), numeric: false),
        space,
        Row(children: [
          Expanded(
              child: _OpeningChoice(
                  'Expiry date',
                  row.expiryDate == null
                      ? ''
                      : page._displayDate(row.expiryDate),
                  edit
                      ? () => page._pickLineDate(
                          row.expiryDate, (d) => row.expiryDate = d,
                          future: true)
                      : null,
                  icon: Icons.calendar_today_outlined,
                  empty: 'Optional')),
          gap,
          Expanded(
              child: _OpeningChoice(
                  'Made on',
                  row.manufacturingDate == null
                      ? ''
                      : page._displayDate(row.manufacturingDate),
                  edit
                      ? () => page._pickLineDate(row.manufacturingDate,
                          (d) => row.manufacturingDate = d)
                      : null,
                  icon: Icons.calendar_today_outlined,
                  empty: 'Optional')),
        ]),
      ]),
    );
  }
}

/// Unit cost, cost in the product's currency and the line value. Stacked so
/// "cost in product currency" is never cut off on a narrow phone.
class _OpeningCost extends StatelessWidget {
  const _OpeningCost(this.page, this.row, this.id, this.edit);
  final _OpeningStockEntryScreenState page;
  final _OpeningLineRow row;
  final String id;
  final bool edit;

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _OpeningInput(page, 'Unit cost', row.unitCostCtrl, edit,
            key: ValueKey('opening_cost_$id')),
        space,
        _OpeningInput(
            page, 'Cost in product currency', row.unitCostSpecificCtrl, edit),
        if (row.baseQty > 0 && row.unitCost > 0)
          DocumentPair.amount('Value', page._money(row.baseQty * row.unitCost)),
      ]);
}

/// Two fields side by side when there is room, otherwise stacked.
class _OpeningPair extends StatelessWidget {
  const _OpeningPair(this.fields);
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

class _OpeningInput extends StatelessWidget {
  const _OpeningInput(this.page, this.label, this.controller, this.edit,
      {super.key, this.numeric = true});
  final _OpeningStockEntryScreenState page;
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

class _OpeningDetails extends StatelessWidget {
  const _OpeningDetails(this.page, this.edit);
  final _OpeningStockEntryScreenState page;
  final bool edit;
  @override
  Widget build(BuildContext context) => DocumentSection(
      Icons.notes_outlined,
      'Opening stock details',
      Padding(
          padding: DocumentUi.inset,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _OpeningInput(page, 'Remarks', page._remarksCtrl, edit,
                numeric: false),
            if (page._preparedByName != null)
              DocumentPair('Prepared by', page._preparedByName!),
            if (page._authorisedByName != null)
              DocumentPair('Approved by', page._authorisedByName!),
          ])),
      note: page._remarksCtrl.text);
}

class _OpeningFooter extends StatelessWidget {
  const _OpeningFooter(this.page, this.save, this.approve);
  final _OpeningStockEntryScreenState page;
  final bool save, approve;

  @override
  Widget build(BuildContext context) {
    final busy = page._busy || page._printing;
    return DocumentBottom(Row(children: [
      if (!page._isNew) page._buildPrintButton(),
      if (!approve || !save) ...[
        Expanded(
            child: DocumentText(
                page._lines.length == 1
                    ? '1 line'
                    : '${page._lines.length} lines',
                bold: true,
                lines: 2)),
        gap,
      ],
      if (save)
        Expanded(
            flex: 2,
            child: DocumentAction(page._saving ? 'Saving…' : 'Save Draft',
                busy ? null : () => page._submit(),
                key: const Key('save_opening'),
                icon: approve ? null : Icons.save_outlined,
                bright: !approve)),
      if (save && approve) gap,
      if (approve)
        Expanded(
            flex: 2,
            child: DocumentAction(page._approving ? 'Approving…' : 'Approve',
                busy ? null : () => page._submit(approve: true),
                key: const Key('approve_opening'), bright: true)),
    ]));
  }
}
