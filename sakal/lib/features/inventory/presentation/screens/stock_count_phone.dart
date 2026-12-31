part of 'stock_count_entry_screen.dart';

extension _CountPhoneActions on _StockCountEntryScreenState {
  void _change([VoidCallback? update]) => _updatePhone(() {
        update?.call();
        _dirty = true;
      });

  String _units(num value) =>
      value.toString().replaceFirst(RegExp(r'\.0+$'), '');

  Future<void> _problem(String message) async {
    if (_alertOpen || !mounted) return;
    FocusScope.of(context).unfocus();
    _alertOpen = true;
    try {
      await showDialog<bool>(
          context: context,
          builder: (_) => DocumentProblemDialog(
              title: 'Check stock count', message: message));
    } finally {
      _alertOpen = false;
    }
  }

  int get _countedCount => _lines.where((l) => l.isCounted).length;

  List<_WorksheetRow> get _phoneRows {
    final focus = _focusRow;
    if (focus != null && _lines.contains(focus)) return [focus];
    return _filteredLines.where((l) => switch (_phoneFilter) {
          'TODO' => !l.isCounted,
          'DONE' => l.isCounted,
          _ => true,
        }).toList();
  }

  Future<bool?> _confirmSubmit() {
    final left = _lines.length - _countedCount;
    return drawer<bool>(
        context,
        'Submit stock count',
        (c) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_countNo != null) DocumentPair('Count', _countNo!),
                  DocumentPair('Location', _locationLabel(_locationId)),
                  DocumentPair('Counted', '$_countedCount of ${_lines.length}'),
                  space,
                  DocumentNote(left == 0
                      ? 'A manager reviews this count with any other counts of this location. You cannot edit it afterwards.'
                      : '$left ${left == 1 ? 'product is' : 'products are'} not counted. They stay marked as not counted and are never treated as zero. You cannot edit the count afterwards.'),
                  space,
                  DocumentAction('Submit count', () => Navigator.pop(c, true),
                      icon: Icons.task_alt),
                  TextButton(
                      onPressed: () => Navigator.pop(c, false),
                      child: const Text('Cancel')),
                ]));
  }

  Future<void> _submitPhone({bool submit = false}) async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    _actionError = null;
    if (submit) {
      await _submitCount();
    } else {
      await _saveDraft();
    }
    if (mounted && _actionError != null) await _problem(_actionError!);
  }

  Future<void> _startPhone() async {
    if (_busy || !_editable || _hasStarted) return;
    await _startCount();
    if (mounted) _updatePhone(() => _dirty = false);
  }

  /// Finds a product inside this count only — never the full catalogue, and
  /// never a server call, so it works offline and keeps the count blind.
  Future<void> _findInCount({bool camera = false}) async {
    if (_busy || !_hasStarted) return;
    final session = ref.read(sessionProvider)!;
    final rows = [
      for (final l in _lines)
        <String, dynamic>{
          'id': l.productId,
          'product_code': l.productCode,
          'product_name': l.productName,
          'barcode': l.catalogBarcode,
          'part_number': l.catalogPartNumber,
          'base_uom_id': l.uomId,
          'uom': {'description': l.uomLabel},
        },
    ];
    _updatePhone(() => _selecting = true);
    try {
      final picked = await MobileProductPicker(
              lookup: ProductLookup(
                  barcodes: session.enableBarcode,
                  partNumbers: session.enablePartNumber),
              load: (q, lookup) async {
                final found = lookup.matches(rows, q);
                if (found.isNotEmpty || !lookup.exact || !lookup.partNumbers) {
                  return found;
                }
                // A scanned part number reaches its product too.
                return [
                  for (final r in rows)
                    if (r['part_number'] == q.trim())
                      {...r, 'matched_barcode': r['part_number']},
                ];
              },
              startCamera: camera)
          .open(context);
      if (!mounted || picked == null) return;
      final row = _lines.where((l) => l.productId == picked['id']).firstOrNull;
      if (row == null) return;
      final scanned = picked['matched_barcode'] as String?;
      _updatePhone(() {
        _focusRow = row;
        if (scanned != null && _editable) row.scannedCode = scanned;
      });
    } finally {
      if (mounted) _updatePhone(() => _selecting = false);
    }
  }

  Future<void> _pickLocation() async {
    if (!_editable || _busy || _hasStarted) return;
    final result = await DocumentPicker<Map<String, dynamic>>(
        rows: _locations,
        title: 'Location',
        label: (l) => l['location_name'] as String).pick(context);
    if (!mounted || result == null || _hasStarted) return;
    _change(() => _locationId = result['id'] as String);
  }

  Future<void> _pickCategory() async {
    if (!_editable || _busy || _hasStarted) return;
    final rows = [
      <String, dynamic>{'id': null, 'label': 'All categories'},
      for (final c in _categories)
        if (c.id != null)
          {'id': c.id, 'label': _categoryPaths[c.id] ?? c.categoryName},
    ];
    final result = await DocumentPicker<Map<String, dynamic>>(
        rows: rows,
        title: 'Category',
        label: (r) => r['label'] as String).pick(context);
    if (!mounted || result == null || _hasStarted) return;
    _change(() {
      _categoryId = result['id'] as String?;
      _categoryDisplay = _categoryId == null ? '' : result['label'] as String;
    });
  }

  Future<void> _pickNature() async {
    if (!_editable || _busy || _hasStarted) return;
    final rows = [
      const MapEntry<String?, String>(null, 'All item types'),
      ...ProductModel.natureLabels.entries
          .map((e) => MapEntry<String?, String>(e.key, e.value)),
    ];
    final result = await DocumentPicker<MapEntry<String?, String>>(
        rows: rows, title: 'Item type', label: (e) => e.value).pick(context);
    if (!mounted || result == null || _hasStarted) return;
    _change(() => _natureFilter = result.key);
  }

  void _typed(_WorksheetRow row) => _change(() => row.isCounted = true);
}

class _CountPhone extends StatelessWidget {
  const _CountPhone(
      {required this.page,
      required this.save,
      required this.submit,
      required this.loose,
      required this.scan});
  final _StockCountEntryScreenState page;
  final bool save, submit, loose, scan;

  @override
  Widget build(BuildContext context) {
    final ready = !page._loading && page._error == null;
    final edit = save && page._status == 'DRAFT';
    final Widget body;
    if (page._loading) {
      body = const DocumentLoading();
    } else if (page._error != null) {
      body = DocumentLoadProblem(page._error!, page._init);
    } else if (!page._hasStarted) {
      body = _CountSetup(page, edit);
    } else {
      body = _CountSheet(page, edit, loose, scan);
    }
    return DocumentWorkspace(
        child: SafeArea(
            top: false,
            bottom: false,
            child: Column(children: [
              Expanded(child: body),
              if (ready && page._hasStarted) _CountFooter(page, save, submit),
            ])));
  }
}

class _CountSetup extends StatelessWidget {
  const _CountSetup(this.page, this.edit);
  final _StockCountEntryScreenState page;
  final bool edit;

  @override
  Widget build(BuildContext context) {
    final nature = page._natureFilter == null
        ? 'All item types'
        : ProductModel.natureLabels[page._natureFilter] ?? page._natureFilter!;
    return AbsorbPointer(
      absorbing: page._busy,
      child: SingleChildScrollView(
          padding: DocumentUi.inset
              .copyWith(top: DocumentUi.md, bottom: DocumentUi.xl),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _CountChoice(
                'Count date',
                page._displayDate(page._countDate),
                edit
                    ? () => page._pickDate(page._countDate, (date) {
                          if (page.mounted) {
                            page._change(() => page._countDate = date);
                          }
                        })
                    : null,
                icon: Icons.calendar_today_outlined),
            space,
            DocumentPanel(
                _CountChoice('Location', page._locationLabel(page._locationId),
                    edit ? page._pickLocation : null,
                    key: const Key('count_location')),
                color: mint,
                outline: false),
            space,
            DocumentPanel(Column(children: [
              _CountChoice(
                  'Category',
                  page._categoryDisplay.isEmpty
                      ? 'All categories'
                      : page._categoryDisplay,
                  edit ? page._pickCategory : null,
                  key: const Key('count_category')),
              const Divider(),
              _CountChoice('Item type', nature, edit ? page._pickNature : null,
                  key: const Key('count_nature')),
            ])),
            space,
            const DocumentNote(
                'The worksheet lists every product in this scope. Count what is on the shelf; the system stock is not shown.'),
            space,
            if (edit)
              DocumentAction(page._starting ? 'Starting…' : 'Start count',
                  page._busy ? null : page._startPhone,
                  key: const Key('start_count'),
                  icon: Icons.play_arrow,
                  bright: true),
          ])),
    );
  }
}

class _CountSheet extends StatelessWidget {
  const _CountSheet(this.page, this.edit, this.loose, this.scan);
  final _StockCountEntryScreenState page;
  final bool edit, loose, scan;

  @override
  Widget build(BuildContext context) {
    final rows = page._phoneRows;
    final focus = page._focusRow;
    final total = page._lines.length;
    final counted = page._countedCount;
    return AbsorbPointer(
      absorbing: page._busy && !page._selecting,
      child: CustomScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          SliverPadding(
            padding: DocumentUi.inset.copyWith(top: DocumentUi.md),
            sliver: SliverList.list(children: [
              DocumentPanel(
                  Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        DocumentText(
                            [
                              page._locationLabel(page._locationId),
                              page._displayDate(page._countDate),
                            ].join(' · '),
                            bold: true),
                        DocumentText(
                            [
                              page._categoryDisplay.isEmpty
                                  ? 'All categories'
                                  : page._categoryDisplay,
                              if (page._natureFilter != null)
                                ProductModel.natureLabels[page._natureFilter] ??
                                    page._natureFilter!,
                            ].join(' · '),
                            color: muted),
                        space,
                        Row(children: [
                          const Expanded(
                              child: DocumentText('Counted',
                                  color: muted, size: DocumentUi.label)),
                          if (page._dirty) ...[
                            const DocumentBadge('Not saved',
                                fg: DocumentUi.amber, bg: DocumentUi.amberBg),
                            gap,
                          ],
                          DocumentText('$counted of $total',
                              key: const Key('count_progress'),
                              bold: true,
                              color: green),
                        ]),
                        const SizedBox(height: DocumentUi.xs),
                        LinearProgressIndicator(
                            value: total == 0 ? 0 : counted / total,
                            color: green,
                            backgroundColor: DocumentUi.faint),
                      ]),
                  color: mint,
                  outline: false),
              space,
              DocumentPanel(
                  ConstrainedBox(
                      constraints:
                          const BoxConstraints(minHeight: DocumentUi.target),
                      child: Row(children: [
                        gap,
                        const Icon(Icons.search, color: green),
                        gap,
                        const Expanded(
                            child: DocumentText('Find a product in this count',
                                color: green, bold: true)),
                        if (scan)
                          IconButton(
                              tooltip: 'Scan barcode',
                              icon: const Icon(Icons.qr_code_scanner,
                                  color: green),
                              onPressed: () => page._findInCount(camera: true)),
                      ])),
                  key: const Key('count_find'),
                  padding: const EdgeInsets.symmetric(
                      horizontal: DocumentUi.sm, vertical: DocumentUi.xs),
                  tap: () => page._findInCount()),
              space,
              if (focus != null && page._lines.contains(focus))
                Wrap(
                    spacing: DocumentUi.sm,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const DocumentText('Showing one product', color: muted),
                      TextButton.icon(
                          key: const Key('count_show_all'),
                          onPressed: () =>
                              page._updatePhone(() => page._focusRow = null),
                          icon: const Icon(Icons.list),
                          label: const Text('Show all')),
                    ])
              else
                Wrap(spacing: DocumentUi.sm, runSpacing: DocumentUi.xs, children: [
                  for (final (key, label) in [
                    ('ALL', 'All · $total'),
                    ('TODO', 'Not counted · ${total - counted}'),
                    ('DONE', 'Counted · $counted'),
                  ])
                    ChoiceChip(
                        key: ValueKey('count_filter_$key'),
                        label: Text(label),
                        selected: page._phoneFilter == key,
                        onSelected: (_) =>
                            page._updatePhone(() => page._phoneFilter = key)),
                ]),
              if (page._selecting) const LinearProgressIndicator(),
              if (rows.isEmpty) ...[
                space,
                DocumentText(
                    page._phoneFilter == 'TODO'
                        ? 'Every product is counted.'
                        : 'Nothing counted yet.',
                    color: muted,
                    align: TextAlign.center),
              ],
            ]),
          ),
          SliverPadding(
            padding: DocumentUi.inset,
            sliver: SliverList.builder(
                itemCount: rows.length,
                itemBuilder: (context, i) => Padding(
                    padding: const EdgeInsets.only(top: DocumentUi.md),
                    child: _CountItem(page, rows[i], edit, loose,
                        key: ObjectKey(rows[i])))),
          ),
          SliverPadding(
            padding: DocumentUi.inset
                .copyWith(top: DocumentUi.md, bottom: DocumentUi.xl),
            sliver: SliverToBoxAdapter(child: _CountDetails(page, edit)),
          ),
        ],
      ),
    );
  }
}

class _CountFooter extends StatelessWidget {
  const _CountFooter(this.page, this.save, this.submit);
  final _StockCountEntryScreenState page;
  final bool save, submit;

  @override
  Widget build(BuildContext context) {
    final busy = page._busy || page._printing;
    final canSave = save && page._status == 'DRAFT';
    return DocumentBottom(Row(children: [
      if (!page._isNew) page._buildPrintButton(),
      if (!canSave || !submit) ...[
        Expanded(
            child: DocumentText(
                '${page._countedCount} of ${page._lines.length} counted',
                bold: true,
                lines: 2)),
        gap,
      ],
      if (canSave)
        Expanded(
            flex: 2,
            child: DocumentAction(page._saving ? 'Saving…' : 'Save Draft',
                busy ? null : () => page._submitPhone(),
                key: const Key('save_count'),
                icon: submit ? null : Icons.save_outlined,
                bright: !submit)),
      if (canSave && submit) gap,
      if (submit)
        Expanded(
            flex: 2,
            child: DocumentAction(page._submitting ? 'Submitting…' : 'Submit',
                busy ? null : () => page._submitPhone(submit: true),
                key: const Key('submit_count'),
                bright: true)),
    ]));
  }
}

class _CountChoice extends StatelessWidget {
  const _CountChoice(this.label, this.value, this.tap,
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

class _CountItem extends StatelessWidget {
  const _CountItem(this.page, this.row, this.edit, this.loose, {super.key});
  final _StockCountEntryScreenState page;
  final _WorksheetRow row;
  final bool edit, loose;

  @override
  Widget build(BuildContext context) {
    final tracked = row.isBatchTracked || row.isSerialTracked;
    final info = [
      if (row.uomLabel?.isNotEmpty == true) row.uomLabel!,
      if (row.scannedCode?.isNotEmpty == true) row.scannedCode!,
    ];
    return DocumentPanel(
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
            child: DocumentText('[${row.productCode}] ${row.productName}',
                bold: true, size: DocumentUi.title)),
        gap,
        row.isCounted
            ? const DocumentBadge('Counted')
            : const DocumentBadge('Not counted',
                fg: DocumentUi.amber, bg: DocumentUi.amberBg),
      ]),
      if (info.isNotEmpty) DocumentText(info.join(' · '), color: muted),
      space,
      if (!tracked)
        _CountPair([
          _CountInput(page, loose ? 'Qty pack' : 'Quantity', row.qtyPackCtrl,
              edit,
              key: ValueKey('count_pack_${row.productId}'),
              changed: () => page._typed(row)),
          if (loose)
            _CountInput(page, 'Qty loose', row.qtyLooseCtrl, edit,
                key: ValueKey('count_loose_${row.productId}'),
                changed: () => page._typed(row)),
        ])
      else
        _CountLots(page, row, edit, loose),
      if (edit && !row.isCounted)
        Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
                key: ValueKey('count_none_${row.productId}'),
                onPressed: () {
                  page._dirty = true;
                  page._markCountedNoneFound(row);
                },
                icon: const Icon(Icons.block),
                label: const Text('None found'))),
    ]));
  }
}

class _CountLots extends StatelessWidget {
  const _CountLots(this.page, this.row, this.edit, this.loose);
  final _StockCountEntryScreenState page;
  final _WorksheetRow row;
  final bool edit, loose;

  @override
  Widget build(BuildContext context) {
    final batch = row.isBatchTracked;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
            child: DocumentText(batch ? 'Batches found' : 'Serial numbers found',
                bold: true, color: green)),
        DocumentText(
            batch
                ? '${page._units(row.baseQty)} base units'
                : '${row.serials.length}',
            bold: true),
      ]),
      if (batch)
        for (final (i, b) in row.batches.indexed) ...[
          space,
          DocumentPanel(
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Expanded(
                      child: _CountInput(
                          page, 'Batch number', b.batchNoCtrl, edit,
                          key: ValueKey('count_batch_no_${row.productId}_$i'),
                          numeric: false)),
                  if (edit)
                    IconButton(
                        tooltip: 'Remove batch',
                        onPressed: () {
                          page._dirty = true;
                          page._removeNewBatch(row, b);
                        },
                        icon: const Icon(Icons.close, color: muted)),
                ]),
                space,
                Row(children: [
                  Expanded(
                      child: _CountChoice(
                          'Expiry date',
                          b.expiryDate == null
                              ? ''
                              : page._displayDate(b.expiryDate),
                          edit
                              ? () => _pick(context, b.expiryDate,
                                  (d) => b.expiryDate = d,
                                  future: true)
                              : null,
                          icon: Icons.calendar_today_outlined,
                          empty: 'Optional')),
                  gap,
                  Expanded(
                      child: _CountChoice(
                          'Made on',
                          b.manufacturingDate == null
                              ? ''
                              : page._displayDate(b.manufacturingDate),
                          edit
                              ? () => _pick(context, b.manufacturingDate,
                                  (d) => b.manufacturingDate = d)
                              : null,
                          icon: Icons.calendar_today_outlined,
                          empty: 'Optional')),
                ]),
                space,
                _CountPair([
                  _CountInput(page, loose ? 'Qty pack' : 'Quantity',
                      b.qtyPackCtrl, edit,
                      key: ValueKey('count_batch_pack_${row.productId}_$i')),
                  if (loose)
                    _CountInput(page, 'Qty loose', b.qtyLooseCtrl, edit),
                ]),
              ]),
              key: ObjectKey(b),
              color: DocumentUi.faint,
              outline: false),
        ]
      else
        for (final (i, s) in row.serials.indexed)
          Padding(
              key: ObjectKey(s),
              padding: const EdgeInsets.only(top: DocumentUi.md),
              child: Row(children: [
                Expanded(
                    child: _CountInput(page, 'Serial number', s.serialCtrl, edit,
                        key: ValueKey('count_serial_${row.productId}_$i'),
                        numeric: false)),
                if (edit)
                  IconButton(
                      tooltip: 'Remove serial',
                      onPressed: () {
                        page._dirty = true;
                        page._removeNewSerial(row, s);
                      },
                      icon: const Icon(Icons.close, color: muted)),
              ])),
      if (edit)
        Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
                key: ValueKey(
                    'count_add_${batch ? 'batch' : 'serial'}_${row.productId}'),
                onPressed: () {
                  page._dirty = true;
                  batch ? page._addNewBatch(row) : page._addNewSerial(row);
                },
                icon: const Icon(Icons.add),
                label: Text(batch ? 'Add batch' : 'Add serial'))),
    ]);
  }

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

/// Two fields side by side when there is room, otherwise stacked.
class _CountPair extends StatelessWidget {
  const _CountPair(this.fields);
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

class _CountInput extends StatelessWidget {
  const _CountInput(this.page, this.label, this.controller, this.edit,
      {super.key, this.numeric = true, this.changed});
  final _StockCountEntryScreenState page;
  final TextEditingController controller;
  final String label;
  final bool edit, numeric;
  final VoidCallback? changed;
  @override
  Widget build(BuildContext context) => TextFormField(
        controller: controller,
        readOnly: !edit,
        keyboardType: numeric
            ? const TextInputType.numberWithOptions(decimal: true)
            : TextInputType.text,
        textInputAction: TextInputAction.done,
        onChanged: (_) => changed != null ? changed!() : page._change(),
        decoration: InputDecoration(
            labelText: label,
            border: DocumentUi.input,
            floatingLabelBehavior: FloatingLabelBehavior.always,
            contentPadding: const EdgeInsets.all(DocumentUi.md)),
      );
}

class _CountDetails extends StatelessWidget {
  const _CountDetails(this.page, this.edit);
  final _StockCountEntryScreenState page;
  final bool edit;
  @override
  Widget build(BuildContext context) => DocumentSection(
      Icons.notes_outlined,
      'Count details',
      Padding(
          padding: DocumentUi.inset,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _CountInput(page, 'Remarks', page._remarksCtrl, edit,
                numeric: false),
            if (page._preparedByName != null)
              DocumentPair('Counted by', page._preparedByName!),
            if (page._authorisedByName != null)
              DocumentPair('Submitted by', page._authorisedByName!),
          ])),
      note: page._remarksCtrl.text);
}
