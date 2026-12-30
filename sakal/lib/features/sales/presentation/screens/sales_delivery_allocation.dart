part of 'sales_delivery_entry_screen.dart';

class _LotDates extends StatelessWidget {
  const _LotDates(this.page, this.row, this.lot, {this.compact = false});
  final _DeliveryPage page;
  final _SDLineRow row;
  final _SDBatchCandidate lot;
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final expiry = DateTime.tryParse(lot.expiryDate ?? '');
    final mfg = DateTime.tryParse(lot.manufacturingDate ?? '');
    final expired = expiry?.isBefore(DateUtils.dateOnly(page._deliveryDate)) ?? false;
    final missing = expiry == null && row.trackingType == 'BATCH_WITH_EXPIRY';
    final description = [
      if (compact) '${lot.batchNo} × ${_qty(lot.allocatedQty)}',
      if (!compact && mfg != null) 'Made ${page._displayDate(mfg)}',
      if (expiry != null) '${expired ? 'Expired' : 'Expiry'} ${page._displayDate(expiry)}',
      if (missing) 'Expiry missing',
    ].join(' · ');
    if (description.isEmpty) return const SizedBox.shrink();
    return DocumentText(description,
        size: DocumentUi.label,
        bold: expired || missing,
        color: expired || missing ? DocumentUi.warning : muted);
  }
}

class _DeliveryAllocation extends StatefulWidget {
  const _DeliveryAllocation(this.page, this.row, {required this.barcode});
  final _DeliveryPage page;
  final _SDLineRow row;
  final bool barcode;
  @override
  State<_DeliveryAllocation> createState() => _AllocationState();
}

class _AllocationState extends State<_DeliveryAllocation> {
  final _search = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  _DeliveryPage get page => widget.page;
  _SDLineRow get row => widget.row;
  bool get edit => page._editable;
  late final _taken = page._usedSerials(row);
  bool _exact = false;
  bool _matches(String value) => _exact ? value == _search.text : value.toLowerCase().contains(_query);
  String get _query => _search.text.trim().toLowerCase();

  @override
  void dispose() {
    _search.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void refresh() => setState(() {});

  void _filter(String text) {
    setState(() {
      _search.text = text;
      _exact = text.isNotEmpty;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _scan() async {
    final match = await _scanDeliveryCode(
        context,
        (code) =>
            row.batchCandidates.any((b) => b.batchNo == code) ||
            row.serialCandidates.any((s) => s.serialNo == code));
    if (match == null || !mounted) return;
    _filter(match);
    if (match.isEmpty) {
      _focus.requestFocus();
      return;
    }
    // Show the precise match before the operator changes its allocation.
    // Scans never toggle an existing selection or increase the delivery quantity.
  }

  void _reset(bool automatic) {
    setState(() {
      row.manualAllocation = !automatic;
      if (automatic) {
        page._autoAllocateFefo(row);
      } else {
        for (final s in row.serialCandidates) {
          s.selected = false;
        }
        for (final b in row.batchCandidates) {
          b.qtyCtrl.text = '0';
        }
      }
    });
    _filter('');
  }

  @override
  Widget build(BuildContext context) {
    final batch = row.isBatchTracked;
    final serials = row.serialCandidates.where((s) => _matches(s.serialNo)).toList();
    final lots = row.batchCandidates.where((b) => _matches(b.batchNo)).toList();
    final count = batch ? lots.length : serials.length;
    return Scaffold(
      backgroundColor: DocumentUi.canvas,
      appBar: AppBar(
          backgroundColor: pine,
          foregroundColor: Colors.white,
          title: Text(batch ? 'Batches' : 'Serial numbers'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const DocumentText('Done', color: Colors.white, bold: true)),
          ]),
      body: SafeArea(
          child: DocumentWorkspace(
              child: ListView.builder(
        controller: _scroll,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: DocumentUi.inset,
        itemCount: 1 + (count == 0 ? 1 : count),
        itemBuilder: (context, i) {
          if (i == 0) return _AllocationHeader(this);
          if (count == 0) {
            return DocumentNote(_query.isNotEmpty
                ? 'No matching numbers.'
                : page._status == 'APPROVED'
                    ? 'No saved allocations.'
                    : 'No stock found at this location.');
          }
          if (batch) {
            final b = lots[i - 1];
            return _BatchTile(this, b, key: ObjectKey(b));
          }
          final s = serials[i - 1];
          return _SerialTile(this, s, key: ObjectKey(s));
        },
      ))),
    );
  }
}

class _AllocationHeader extends StatelessWidget {
  const _AllocationHeader(this.editor);
  final _AllocationState editor;
  @override
  Widget build(BuildContext context) {
    final row = editor.row;
    final batch = row.isBatchTracked;
    final amount = batch ? _qty(row.batchQtySum) : '${row.selectedSerialCount}';
    final invalid = editor.page._status == 'DRAFT' && editor.page._batchSerialError(row) != null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      space,
      DocumentText(row.productDisplay, bold: true, size: DocumentUi.title),
      DocumentPair('Allocated · base units', '$amount / ${_qty(row.deliveryQty)}'),
      if (invalid) const DocumentText('Check selected stock and quantities.', color: DocumentUi.warning),
      if (editor.edit)
        Wrap(alignment: WrapAlignment.spaceBetween, children: [
          TextButton.icon(
              onPressed: () => editor._reset(true),
              icon: const Icon(Icons.auto_fix_high),
              label: Text(batch ? 'Earliest expiry first' : 'Auto select')),
          TextButton(onPressed: () => editor._reset(false), child: const Text('Clear all')),
        ]),
      space,
      Row(children: [
        Expanded(
            child: TextField(
                controller: editor._search,
                focusNode: editor._focus,
                onChanged: (_) {
                  editor._exact = false;
                  editor.refresh();
                },
                decoration: InputDecoration(
                    border: DocumentUi.input,
                    filled: true,
                    fillColor: Colors.white,
                    prefixIcon: const Icon(Icons.search, color: green),
                    suffixIcon: editor._query.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear search',
                            onPressed: () => editor._filter(''),
                            icon: const Icon(Icons.close)),
                    hintText: batch ? 'Find batch' : 'Find serial number'))),
        if (editor.widget.barcode) ...[
          gap,
          IconButton.filled(
              onPressed: editor._scan,
              tooltip: batch ? 'Scan batch' : 'Scan serial number',
              icon: const Icon(Icons.qr_code_scanner))
        ],
      ]),
      space,
    ]);
  }
}

class _BatchTile extends StatelessWidget {
  const _BatchTile(this.editor, this.batch, {super.key});
  final _AllocationState editor;
  final _SDBatchCandidate batch;
  @override
  Widget build(BuildContext context) {
    final page = editor.page;
    final available = page._remaining(editor.row, batch);
    final saved = page._status == 'APPROVED';
    final error = !saved &&
        (!_validQty(batch.qtyCtrl.text) ||
            batch.allocatedQty > 0 && batch.allocatedQty > available + 0.00001);
    return Column(children: [
      DocumentPanel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        DocumentText(batch.batchNo, bold: true, size: DocumentUi.title),
        _LotDates(page, editor.row, batch),
        if (!saved)
          DocumentText('Available · ${_qty(available < 0 ? 0 : available)} base units', color: muted),
        space,
        _DeliveryField('Allocated units', batch.qtyCtrl, enabled: editor.edit, numeric: true, change: (_) {
          editor.row.manualAllocation = true;
          editor.refresh();
        }),
        if (error) const DocumentText('Check available quantity.', color: DocumentUi.warning),
      ])),
      space,
    ]);
  }
}

class _SerialTile extends StatelessWidget {
  const _SerialTile(this.editor, this.serial, {super.key});
  final _AllocationState editor;
  final _SDSerialCandidate serial;
  @override
  Widget build(BuildContext context) {
    final taken = editor._taken.contains(serial.serialNo);
    final unavailable = !serial.available && editor.page._status == 'DRAFT';
    final enabled = editor.edit && (serial.selected || (!taken && !unavailable));
    return Column(children: [
      DocumentPanel(
          CheckboxListTile(
            value: serial.selected,
            title: DocumentText(serial.serialNo, bold: true),
            subtitle: taken || unavailable
                ? DocumentText(taken ? 'On another line' : 'Unavailable', color: DocumentUi.warning)
                : null,
            activeColor: green,
            onChanged: enabled
                ? (v) {
                    serial.selected = v == true;
                    editor.row.manualAllocation = true;
                    editor.refresh();
                  }
                : null,
          ),
          padding: EdgeInsets.zero),
      space,
    ]);
  }
}
