part of 'stock_transfer_request_entry_screen.dart';

extension _RequestPhoneActions on _StockTransferRequestEntryScreenState {
  void _change([VoidCallback? update]) => _updatePhone(() {
        update?.call();
        _dirty = true;
      });

  String _units(num value) =>
      value.toString().replaceFirst(RegExp(r'\.0$'), '');

  Future<void> _problem(String message) async {
    if (_alertOpen || !mounted) return;
    FocusScope.of(context).unfocus();
    _alertOpen = true;
    try {
      await showDialog<bool>(
          context: context,
          builder: (_) => DocumentProblemDialog(
              title: 'Check transfer request', message: message));
    } finally {
      _alertOpen = false;
    }
  }

  bool _canSubmitPhone() {
    if (!_editable) return false;
    if (_lines.isEmpty) {
      unawaited(_problem('Add at least one product to this request.'));
      return false;
    }
    final missing = _lines.where((l) => l.productId == null).firstOrNull;
    if (missing != null) {
      unawaited(_problem('Check the products on this request.'));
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
      await _problem('Save your changes before approving this request.');
      return false;
    }
    return drawer<bool>(
        context,
        'Approve transfer request',
        (c) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  DocumentPair('Request', _requestNo!),
                  DocumentPair('From', _locationLabel(_fromLocationId)),
                  DocumentPair('To', _locationLabel(_toLocationId)),
                  DocumentPair('Items', '${_lines.length}'),
                  space,
                  const DocumentNote(
                      'Approval makes this request available for a stock transfer. You cannot edit it afterwards.'),
                  space,
                  DocumentAction(
                      'Approve request', () => Navigator.pop(c, true),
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
      await _approve();
    } else {
      if (!_canSubmitPhone()) return;
      await _saveDraft();
    }
    if (mounted && _actionError != null) await _problem(_actionError!);
  }

  Future<void> _pickRequestProduct({bool camera = false}) async {
    if (!_editable || _busy) return;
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
            'This product is already on the request. Edit its quantity instead.');
        return;
      }
      _dirty = true;
      _addLine();
      await _onProductSelected(_lines.last, product);
    } finally {
      if (mounted) _updatePhone(() => _selecting = false);
    }
  }

  Future<void> _pickLocation(bool from) async {
    if (!_editable || _busy) return;
    final other = from ? _toLocationId : _fromLocationId;
    final result = await DocumentPicker<Map<String, dynamic>>(
        rows: _locations.where((l) => l['id'] != other).toList(),
        title: from ? 'From location' : 'To location',
        label: (l) => l['location_name'] as String).pick(context);
    if (!mounted || result == null || !_editable) return;
    final id = result['id'] as String;
    if (id == (from ? _fromLocationId : _toLocationId)) return;
    _change(() {
      if (from) {
        _fromLocationId = id;
      } else {
        _toLocationId = id;
      }
    });
  }
}

class _RequestPhone extends StatelessWidget {
  const _RequestPhone(
      {required this.page,
      required this.save,
      required this.approve,
      required this.loose,
      required this.barcode});
  final _StockTransferRequestEntryScreenState page;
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
                          : _RequestForm(page, save, loose, barcode)),
              if (ready) _RequestFooter(page, save, approve),
            ])));
  }
}

class _RequestForm extends StatelessWidget {
  const _RequestForm(this.page, this.edit, this.loose, this.barcode);
  final _StockTransferRequestEntryScreenState page;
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
            _RequestRoute(page, edit),
            space,
            if (edit) ...[
              _FindRequestProduct(page, barcode),
              space,
            ],
            DocumentText('Items · ${page._lines.length}',
                bold: true, size: DocumentUi.title),
            if (page._selecting) const LinearProgressIndicator(),
            if (page._lines.isEmpty && edit) ...[
              space,
              const DocumentNote(
                  'Add the products and quantities you need from the other location.'),
            ],
            for (final row in page._lines) ...[
              space,
              _RequestItem(page, row, edit, loose, barcode,
                  key: ObjectKey(row)),
            ],
            space,
            _RequestDetails(page, edit),
          ])),
    );
  }
}

class _RequestFooter extends StatelessWidget {
  const _RequestFooter(this.page, this.save, this.approve);
  final _StockTransferRequestEntryScreenState page;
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
                key: const Key('save_request'),
                icon: approve ? null : Icons.save_outlined,
                bright: !approve)),
      if (save && approve) gap,
      if (approve)
        Expanded(
            flex: 2,
            child: DocumentAction(page._approving ? 'Approving…' : 'Approve',
                busy ? null : () => page._submit(approve: true),
                key: const Key('approve_request'),
                bright: true)),
    ]));
  }
}

class _RequestRoute extends StatelessWidget {
  const _RequestRoute(this.page, this.edit);
  final _StockTransferRequestEntryScreenState page;
  final bool edit;

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      _RequestChoice(
          'Request date',
          page._displayDate(page._requestDate),
          edit && page._isNew
              ? () => page._pickDate(page._requestDate, (date) {
                    if (page.mounted) {
                      page._change(() => page._requestDate = date);
                    }
                  })
              : null,
          icon: Icons.calendar_today_outlined),
      space,
      DocumentPanel(
          Row(children: [
            Expanded(
                child: _RequestChoice(
                    'From',
                    page._locationLabel(page._fromLocationId),
                    edit ? () => page._pickLocation(true) : null,
                    key: const Key('request_from'))),
            const Padding(
                padding: EdgeInsets.symmetric(horizontal: DocumentUi.sm),
                child: Icon(Icons.arrow_forward_rounded,
                    color: green, size: DocumentUi.icon)),
            Expanded(
                child: _RequestChoice(
                    'To',
                    page._locationLabel(page._toLocationId),
                    edit ? () => page._pickLocation(false) : null,
                    key: const Key('request_to'))),
          ]),
          color: mint,
          outline: false),
    ]);
  }
}

class _RequestChoice extends StatelessWidget {
  const _RequestChoice(this.label, this.value, this.tap,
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
                  DocumentText(
                      value.isEmpty ? (tap == null ? '—' : 'Select') : value,
                      bold: true,
                      color: tap == null ? ink : green,
                      lines: 3),
                ])),
            if (tap != null)
              Icon(icon, size: DocumentUi.smallIcon, color: green),
          ])));
}

class _FindRequestProduct extends StatelessWidget {
  const _FindRequestProduct(this.page, this.barcode);
  final _StockTransferRequestEntryScreenState page;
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
                  onPressed: () => page._pickRequestProduct(camera: true)),
          ])),
      key: const Key('request_find_product'),
      padding: const EdgeInsets.symmetric(
          horizontal: DocumentUi.sm, vertical: DocumentUi.xs),
      tap: () => page._pickRequestProduct());
}

class _RequestItem extends StatelessWidget {
  const _RequestItem(this.page, this.row, this.edit, this.loose, this.barcode,
      {super.key});
  final _StockTransferRequestEntryScreenState page;
  final _RequestLineRow row;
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
      if (row.transferredQty > 0)
        DocumentText(
            'Transferred · ${page._units(row.transferredQty)} base units',
            color: green,
            bold: true),
      space,
      _RequestQuantity(page, row, edit, loose),
      if (edit || row.remarksCtrl.text.isNotEmpty) ...[
        space,
        _RequestInput(page, 'Item remarks', row.remarksCtrl, edit,
            numeric: false),
      ],
    ]));
  }
}

class _RequestQuantity extends StatelessWidget {
  const _RequestQuantity(this.page, this.row, this.edit, this.loose);
  final _StockTransferRequestEntryScreenState page;
  final _RequestLineRow row;
  final bool edit, loose;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final fields = [
          _RequestInput(
              page, loose ? 'Qty pack' : 'Quantity', row.qtyPackCtrl, edit,
              key: ValueKey('request_pack_${row.productId}')),
          if (loose)
            _RequestInput(page, 'Qty loose', row.qtyLooseCtrl, edit,
                key: ValueKey('request_loose_${row.productId}')),
        ];
        final half = (box.maxWidth - DocumentUi.sm) / 2;
        final pair = fields.length == 2 &&
            half >= MediaQuery.textScalerOf(context).scale(DocumentUi.target * 2);
        return Wrap(
            spacing: DocumentUi.sm,
            runSpacing: DocumentUi.md,
            children: [
              for (final field in fields)
                SizedBox(width: pair ? half : box.maxWidth, child: field),
            ]);
      });
}

class _RequestInput extends StatelessWidget {
  const _RequestInput(this.page, this.label, this.controller, this.edit,
      {super.key, this.numeric = true});
  final _StockTransferRequestEntryScreenState page;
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

class _RequestDetails extends StatelessWidget {
  const _RequestDetails(this.page, this.edit);
  final _StockTransferRequestEntryScreenState page;
  final bool edit;
  @override
  Widget build(BuildContext context) => DocumentSection(
      Icons.notes_outlined,
      'Request details',
      Padding(
          padding: DocumentUi.inset,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _RequestInput(page, 'Remarks', page._remarksCtrl, edit,
                numeric: false),
            if (page._preparedByName != null)
              DocumentPair('Prepared by', page._preparedByName!),
            if (page._authorisedByName != null)
              DocumentPair('Approved by', page._authorisedByName!),
          ])),
      note: page._remarksCtrl.text);
}
