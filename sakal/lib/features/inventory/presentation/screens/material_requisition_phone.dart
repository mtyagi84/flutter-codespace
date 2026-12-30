part of 'material_requisition_entry_screen.dart';

extension _RequisitionPhoneActions on _MaterialRequisitionEntryScreenState {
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
              title: 'Check requisition', message: message));
    } finally {
      _alertOpen = false;
    }
  }

  bool _canSubmitPhone() {
    if (!_editable) return false;
    if (_lines.isEmpty) {
      unawaited(_problem('Add at least one product to this requisition.'));
      return false;
    }
    if (_lines.any((l) => l.productId == null)) {
      unawaited(_problem('Check the products on this requisition.'));
      return false;
    }
    final empty = _lines
        .where((l) => l.qtyPack < 0 || l.qtyLoose < 0 || l.baseQty <= 0)
        .firstOrNull;
    if (empty != null) {
      unawaited(_problem('Enter a quantity for ${empty.productDisplay}.'));
      return false;
    }
    final unassigned = _lines
        .where((l) => l.departmentId == null || l.consumptionAreaId == null)
        .firstOrNull;
    if (unassigned != null) {
      unawaited(_problem(
          'Choose a department and consumption area for ${unassigned.productDisplay}.'));
      return false;
    }
    return true;
  }

  Future<bool?> _confirmApproval() async {
    if (_dirty) {
      await _problem('Save your changes before approving this requisition.');
      return false;
    }
    return drawer<bool>(
        context,
        'Approve material requisition',
        (c) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  DocumentPair('Requisition', _requisitionNo!),
                  DocumentPair('Location', _locationLabel(_locationId)),
                  if (_requestedByCtrl.text.trim().isNotEmpty)
                    DocumentPair('Requested by', _requestedByCtrl.text.trim()),
                  DocumentPair('Items', '${_lines.length}'),
                  space,
                  const DocumentNote(
                      'Approval makes this requisition available for a material issue. You cannot edit it afterwards.'),
                  space,
                  DocumentAction(
                      'Approve requisition', () => Navigator.pop(c, true),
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

  Future<void> _pickRequisitionProduct({bool camera = false}) async {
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
            'This product is already on the requisition. Edit its quantity instead.');
        return;
      }
      final previous = _lines.lastOrNull;
      _dirty = true;
      _addLine();
      final row = _lines.last;
      await _onProductSelected(row, product);
      // Most requisitions charge every item to the same place, so a new item
      // starts with the previous item's department and area.
      if (mounted && previous?.departmentId != null && row.departmentId == null) {
        _updatePhone(() {
          row.departmentId = previous!.departmentId;
          row.consumptionAreaId = previous.consumptionAreaId;
          row.areaOptions = previous.areaOptions;
        });
      }
    } finally {
      if (mounted) _updatePhone(() => _selecting = false);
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
    if (id != _locationId) _change(() => _locationId = id);
  }

  Future<void> _pickRequester() async {
    if (!_editable || _busy || _users.isEmpty) return;
    final result = await DocumentPicker<Map<String, dynamic>>(
        rows: _users,
        title: 'Requested by',
        label: (u) => u['full_name'] as String? ?? '').pick(context);
    if (!mounted || result == null || !_editable) return;
    _change(() => _requestedByCtrl.text = result['full_name'] as String? ?? '');
  }

  Future<void> _pickDepartment(_RequisitionLineRow row) async {
    if (!_editable || _busy) return;
    final result = await DocumentPicker<Map<String, dynamic>>(
        rows: _departments,
        title: 'Department',
        label: (d) => d['description'] as String).pick(context);
    if (!mounted || result == null || !_editable || !_lines.contains(row)) {
      return;
    }
    final id = result['id'] as String;
    if (id == row.departmentId) return;
    _change(() {
      row.departmentId = id;
      row.consumptionAreaId = null;
      row.areaOptions = [];
    });
    await _loadAreasFor(row);
  }

  Future<void> _pickArea(_RequisitionLineRow row) async {
    if (!_editable || _busy || row.departmentId == null) return;
    if (row.areaOptions.isEmpty) {
      await _loadAreasFor(row);
      if (!mounted) return;
      if (row.areaOptions.isEmpty) {
        await _problem('This department has no consumption areas set up.');
        return;
      }
    }
    final result = await DocumentPicker<Map<String, dynamic>>(
        rows: row.areaOptions,
        title: 'Consumption area',
        label: (a) => a['description'] as String).pick(context);
    if (!mounted || result == null || !_editable || !_lines.contains(row)) {
      return;
    }
    _change(() => row.consumptionAreaId = result['id'] as String);
  }
}

class _RequisitionPhone extends StatelessWidget {
  const _RequisitionPhone(
      {required this.page,
      required this.save,
      required this.approve,
      required this.loose,
      required this.barcode});
  final _MaterialRequisitionEntryScreenState page;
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
                          : _RequisitionForm(page, save, loose, barcode)),
              if (ready) _RequisitionFooter(page, save, approve),
            ])));
  }
}

class _RequisitionForm extends StatelessWidget {
  const _RequisitionForm(this.page, this.edit, this.loose, this.barcode);
  final _MaterialRequisitionEntryScreenState page;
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
            _RequisitionTop(page, edit),
            space,
            if (edit) ...[
              _FindRequisitionProduct(page, barcode),
              space,
            ],
            DocumentText('Items · ${page._lines.length}',
                bold: true, size: DocumentUi.title),
            if (page._selecting) const LinearProgressIndicator(),
            if (page._lines.isEmpty && edit) ...[
              space,
              const DocumentNote(
                  'Add the products needed, then choose where each one will be used.'),
            ],
            for (final row in page._lines) ...[
              space,
              _RequisitionItem(page, row, edit, loose, barcode,
                  key: ObjectKey(row)),
            ],
            space,
            _RequisitionDetails(page, edit),
          ])),
    );
  }
}

class _RequisitionFooter extends StatelessWidget {
  const _RequisitionFooter(this.page, this.save, this.approve);
  final _MaterialRequisitionEntryScreenState page;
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
                key: const Key('save_requisition'),
                icon: approve ? null : Icons.save_outlined,
                bright: !approve)),
      if (save && approve) gap,
      if (approve)
        Expanded(
            flex: 2,
            child: DocumentAction(page._approving ? 'Approving…' : 'Approve',
                busy ? null : () => page._submit(approve: true),
                key: const Key('approve_requisition'),
                bright: true)),
    ]));
  }
}

class _RequisitionTop extends StatelessWidget {
  const _RequisitionTop(this.page, this.edit);
  final _MaterialRequisitionEntryScreenState page;
  final bool edit;

  @override
  Widget build(BuildContext context) => Column(children: [
        _RequisitionChoice(
            'Requisition date',
            page._displayDate(page._requisitionDate),
            edit && page._isNew
                ? () => page._pickDate(page._requisitionDate, (date) {
                      if (page.mounted) {
                        page._change(() => page._requisitionDate = date);
                      }
                    })
                : null,
            icon: Icons.calendar_today_outlined),
        space,
        DocumentPanel(
            _RequisitionChoice(
                'Location',
                page._locationLabel(page._locationId),
                edit ? page._pickLocation : null,
                key: const Key('requisition_location')),
            color: mint,
            outline: false),
      ]);
}

class _RequisitionChoice extends StatelessWidget {
  const _RequisitionChoice(this.label, this.value, this.tap,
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

class _FindRequisitionProduct extends StatelessWidget {
  const _FindRequisitionProduct(this.page, this.barcode);
  final _MaterialRequisitionEntryScreenState page;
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
                  onPressed: () =>
                      page._pickRequisitionProduct(camera: true)),
          ])),
      padding: const EdgeInsets.symmetric(
          horizontal: DocumentUi.sm, vertical: DocumentUi.xs),
      tap: () => page._pickRequisitionProduct());
}

class _RequisitionItem extends StatelessWidget {
  const _RequisitionItem(
      this.page, this.row, this.edit, this.loose, this.barcode,
      {super.key});
  final _MaterialRequisitionEntryScreenState page;
  final _RequisitionLineRow row;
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
    final key = row.productId ?? '${row.hashCode}';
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
      if (row.issuedQty > 0)
        DocumentText('Issued · ${page._units(row.issuedQty)} base units',
            color: green, bold: true),
      space,
      _RequisitionQuantity(page, row, edit, loose),
      space,
      DocumentPanel(
          Row(children: [
            Expanded(
                child: _RequisitionChoice(
                    'Department',
                    page._deptLabel(row.departmentId),
                    edit ? () => page._pickDepartment(row) : null,
                    key: ValueKey('requisition_department_$key'))),
            gap,
            Expanded(
                child: _RequisitionChoice(
                    'Consumption area',
                    row.departmentId == null && edit
                        ? 'Choose department first'
                        : page._areaLabel(row),
                    edit && row.departmentId != null
                        ? () => page._pickArea(row)
                        : null,
                    key: ValueKey('requisition_area_$key'))),
          ]),
          color: mint,
          outline: false,
          padding: const EdgeInsets.symmetric(
              horizontal: DocumentUi.md, vertical: DocumentUi.xs)),
      if (edit || row.remarksCtrl.text.isNotEmpty) ...[
        space,
        _RequisitionInput(page, 'Item remarks', row.remarksCtrl, edit,
            numeric: false),
      ],
    ]));
  }
}

class _RequisitionQuantity extends StatelessWidget {
  const _RequisitionQuantity(this.page, this.row, this.edit, this.loose);
  final _MaterialRequisitionEntryScreenState page;
  final _RequisitionLineRow row;
  final bool edit, loose;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final fields = [
          _RequisitionInput(
              page, loose ? 'Qty pack' : 'Quantity', row.qtyPackCtrl, edit,
              key: ValueKey('requisition_pack_${row.productId}')),
          if (loose)
            _RequisitionInput(page, 'Qty loose', row.qtyLooseCtrl, edit,
                key: ValueKey('requisition_loose_${row.productId}')),
        ];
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

class _RequisitionInput extends StatelessWidget {
  const _RequisitionInput(this.page, this.label, this.controller, this.edit,
      {super.key, this.numeric = true, this.suffix});
  final _MaterialRequisitionEntryScreenState page;
  final TextEditingController controller;
  final String label;
  final bool edit, numeric;
  final Widget? suffix;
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
            suffixIcon: suffix,
            border: DocumentUi.input,
            floatingLabelBehavior: FloatingLabelBehavior.always,
            contentPadding: const EdgeInsets.all(DocumentUi.md)),
      );
}

class _RequisitionDetails extends StatelessWidget {
  const _RequisitionDetails(this.page, this.edit);
  final _MaterialRequisitionEntryScreenState page;
  final bool edit;
  @override
  Widget build(BuildContext context) {
    final requester = page._requestedByCtrl.text.trim();
    final reason = page._reasonCtrl.text.trim();
    return DocumentSection(
        Icons.notes_outlined,
        'Requisition details',
        Padding(
            padding: DocumentUi.inset,
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _RequisitionInput(
                      page, 'Requested by', page._requestedByCtrl, edit,
                      key: const Key('requisition_requested_by'),
                      numeric: false,
                      suffix: edit && page._users.isNotEmpty
                          ? IconButton(
                              tooltip: 'Choose a user',
                              icon: const Icon(Icons.person_search_outlined,
                                  color: green),
                              onPressed: page._pickRequester)
                          : null),
                  space,
                  _RequisitionInput(page, 'Reason', page._reasonCtrl, edit,
                      key: const Key('requisition_reason'), numeric: false),
                  if (page._preparedByName != null)
                    DocumentPair('Prepared by', page._preparedByName!),
                  if (page._authorisedByName != null)
                    DocumentPair('Approved by', page._authorisedByName!),
                ])),
        note: [requester, reason].where((s) => s.isNotEmpty).join(' · '));
  }
}
