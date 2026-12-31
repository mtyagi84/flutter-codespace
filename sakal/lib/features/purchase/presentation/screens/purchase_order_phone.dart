part of 'purchase_order_entry_screen.dart';

extension _OrderPhoneActions on _PurchaseOrderEntryScreenState {
  void _change([VoidCallback? update]) => _updatePhone(() {
        update?.call();
        _dirty = true;
      });

  String _money(num value) => AppNumberFormat.amount(value.toDouble(),
      ref.read(sessionProvider)?.numberFormat ?? 'INTERNATIONAL');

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
              title: 'Check purchase order', message: message));
    } finally {
      _alertOpen = false;
    }
  }

  Future<bool?> _confirmApproval() async {
    if (_dirty && !_editable) {
      await _problem('Reopen the order to approve the saved version.');
      return false;
    }
    return drawer<bool>(
        context,
        'Approve purchase order',
        (c) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  DocumentPair('Order', _orderNo!),
                  DocumentPair('Supplier', _supplierDisplay ?? ''),
                  DocumentPair('Items',
                      '${_lines.where((l) => l.productId != null).length}'),
                  DocumentPair.amount('Total',
                      '${_poCurrencyCode ?? ''} ${_money(_grandTotal)}'.trim()),
                  space,
                  DocumentNote(_dirty
                      ? 'Your changes are saved first. After approval the order is locked; changes are made at the goods receipt.'
                      : 'After approval the order is locked; changes are made at the goods receipt.'),
                  space,
                  DocumentAction('Approve order', () => Navigator.pop(c, true),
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
      await _approveOrder();
    } else {
      await _saveDraft();
    }
    if (mounted && _actionError != null) await _problem(_actionError!);
  }

  Future<T?> _choose<T extends Object>(List<T> rows, String title, String Function(T) label,
      {String Function(T)? detail}) {
    if (!_editable || _busy) return Future.value();
    return DocumentPicker<T>(
            rows: rows, title: title, label: label, detail: detail)
        .pick(context);
  }

  Future<void> _pickProduct({bool camera = false}) async {
    if (!_editable || _busy) return;
    final session = ref.read(sessionProvider)!;
    final repository = _ds;
    _updatePhone(() => _picking = true);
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
      // Nothing is loading while the user looks at the result.
      if (mounted) _updatePhone(() => _picking = false);
    }
    final picked = product;
    if (!mounted || picked == null || !_editable) return;
    final id = picked['id'] as String;
    if (_lines.any((l) => l.productId == id)) {
      await _problem(
          'This product is already on the order. Edit that line instead.');
      return;
    }
    // A new order starts with one empty line; fill it before adding more.
    var row = _lines.where((l) => l.productId == null).firstOrNull;
    if (row == null) {
      _addLine();
      row = _lines.last;
    }
    _dirty = true;
    final scanned = picked['matched_barcode'] as String?;
    await _onProductSelected(row, picked, fromBarcode: scanned != null);
    if (!mounted || scanned == null || row.productId != id) return;
    // A scanned pack barcode fixes the unit and its size, as on desktop.
    await _loadUomOptionsForLine(row, id, resetSelection: false);
    if (!mounted) return;
    _updatePhone(() {
      row!.uomId = (picked['matched_uom_id'] ?? picked['base_uom_id']) as String?;
      row.convFactorCtrl.text =
          (picked['matched_uom_conversion_factor'] as num? ?? 1).toString();
      row.convFactorLocked = true;
      row.matchedBarcode = scanned;
    });
  }

  Future<void> _pickSupplier() async {
    final a = await _choose<Map<String, dynamic>>(_suppliers, 'Supplier',
        (a) => '[${a['account_code']}] ${a['account_name']}');
    if (a == null || !mounted) return;
    _dirty = true;
    await _onSupplierSelected(a);
  }

  Future<void> _pickCurrency() async {
    final currencies = await ref.read(currenciesProvider.future);
    if (!mounted) return;
    final c = await _choose<Map<String, dynamic>>(currencies, 'Currency',
        (c) => '${c['currency_id']} — ${c['currency_name']}');
    if (c == null || !mounted) return;
    _dirty = true;
    await _onCurrencySelected(c);
  }

  Future<void> _pickLocation() async {
    final l = await _choose<Map<String, dynamic>>(
        _locations, 'Location', (l) => l['location_name'] as String);
    if (l != null && mounted) _change(() => _locationId = l['id'] as String);
  }

  Future<void> _pickBuyer() async {
    final u = await _choose<Map<String, dynamic>>(
        _users, 'Buyer', (u) => u['full_name'] as String? ?? '');
    if (u != null && mounted) _change(() => _buyerId = u['id'] as String);
  }

  Future<void> _pickType() async {
    final t = await _choose<String>(
        const ['LOCAL', 'IMPORT'], 'PO type', (t) => t == 'LOCAL' ? 'Local' : 'Import');
    if (t != null && mounted) _change(() => _poType = t);
  }

  Future<void> _pickUnit(_POLineRow row) async {
    if (row.convFactorLocked) return;
    final u = await _choose<Map<String, dynamic>>(row.uomOptions, 'Unit',
        (u) => (u['uom'] as Map<String, dynamic>?)?['description'] as String? ?? '',
        detail: (u) => '${_units(u['conversion_factor'] as num? ?? 1)} base units');
    if (u == null || !mounted || !_lines.contains(row)) return;
    _change(() {
      row.uomId = u['uom_id'] as String?;
      row.convFactorCtrl.text = (u['conversion_factor'] as num? ?? 1).toString();
    });
  }

  Future<void> _pickTax(_POLineRow row) async {
    final g = await _choose<Map<String, dynamic>>(
        [const {'id': null, 'group_name': 'No tax'}, ..._taxGroups],
        'Tax group', (g) => g['group_name'] as String);
    if (g == null || !mounted || !_lines.contains(row)) return;
    _change(() => row.taxGroupId = g['id'] as String?);
  }

  Future<void> _clearTax(_POLineRow row) async =>
      _change(() => row.taxGroupId = null);

  Future<void> _pickMaster(_POLineRow row, bool department) async {
    final list = department ? _departments : _consumptionAreas;
    final m = await _choose<Map<String, dynamic>>(list,
        department ? 'Department' : 'Consumption area', (m) => m['description'] as String);
    if (m == null || !mounted || !_lines.contains(row)) return;
    _change(() {
      if (department) {
        row.departmentId = m['id'] as String;
      } else {
        row.consumptionAreaId = m['id'] as String;
      }
    });
  }

  Future<void> _pickCharge([_ChargeRow? row]) async {
    final c = await _choose<Map<String, dynamic>>(
        _additionalCharges, 'Charge', (c) => c['charge_name'] as String);
    if (c == null || !mounted) return;
    if (row == null) {
      _addCharge();
      row = _charges.last;
    }
    final target = row;
    _change(() {
      target.chargeId = c['id'] as String;
      target.chargeName = c['charge_name'] as String;
      target.isTaxable = c['is_taxable'] as bool? ?? false;
      target.taxId = c['tax_id'] as String?;
      target.nature = c['nature'] as String? ?? 'ADD';
      target.glAccountId = c['default_gl_account_id'] as String?;
      target.amountOrPercent = c['amount_or_percent'] as String? ?? 'AMOUNT';
    });
  }

  Future<void> _pickTerm([_PaymentTermRow? row]) async {
    final t = await _choose<Map<String, dynamic>>(
        _paymentTermMasters, 'Payment term', (t) => t['description'] as String);
    if (t == null || !mounted) return;
    if (row == null) {
      _addPaymentTerm();
      row = _paymentTerms.last;
    }
    final target = row;
    _change(() {
      target.termId = t['id'] as String;
      target.termName = t['description'] as String;
    });
  }

  String _label(List<Map<String, dynamic>> rows, String? id, String key) =>
      rows.where((r) => r['id'] == id).firstOrNull?[key] as String? ?? '';

  String _unitLabel(_POLineRow row) =>
      (row.uomOptions.where((u) => u['uom_id'] == row.uomId).firstOrNull?['uom']
              as Map<String, dynamic>?)?['description'] as String? ??
      _label(_uoms, row.uomId, 'description');
}

class _OrderPhone extends StatelessWidget {
  const _OrderPhone(
      {required this.page,
      required this.edit,
      required this.save,
      required this.approve});
  final _PurchaseOrderEntryScreenState page;
  final bool edit, save, approve;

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
                          : _OrderForm(page, edit)),
              if (ready) _OrderFooter(page, save, approve),
            ])));
  }
}

class _OrderForm extends StatelessWidget {
  const _OrderForm(this.page, this.edit);
  final _PurchaseOrderEntryScreenState page;
  final bool edit;

  @override
  Widget build(BuildContext context) {
    final lines = page._lines.where((l) => l.productId != null).toList();
    final barcode = page.ref.read(sessionProvider)?.enableBarcode ?? false;
    return AbsorbPointer(
      absorbing: page._busy,
      child: CustomScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverPadding(
              padding: DocumentUi.inset.copyWith(top: DocumentUi.md),
              sliver: SliverList.list(children: [
                _OrderTop(page, edit),
                space,
                if (edit) ...[
                  _OrderFind(page, barcode),
                  space,
                ],
                DocumentText('Items · ${lines.length}',
                    bold: true, size: DocumentUi.title),
                if (page._picking) const LinearProgressIndicator(),
                if (lines.isEmpty && edit) ...[
                  space,
                  const DocumentNote(
                      'Add the products to order. Each line takes its last purchase cost; change the rate if the supplier quoted another.'),
                ],
              ]),
            ),
            SliverPadding(
              padding: DocumentUi.inset,
              sliver: SliverList.builder(
                  itemCount: lines.length,
                  itemBuilder: (context, i) => Padding(
                      padding: const EdgeInsets.only(top: DocumentUi.md),
                      child: _OrderItem(page, lines[i], edit, barcode,
                          key: ObjectKey(lines[i])))),
            ),
            SliverPadding(
              padding: DocumentUi.inset
                  .copyWith(top: DocumentUi.md, bottom: DocumentUi.xl),
              sliver: SliverList.list(children: [
                _OrderCharges(page, edit),
                space,
                _OrderTerms(page, edit),
                space,
                _OrderDetails(page, edit),
                space,
                _OrderTotals(page),
              ]),
            ),
          ]),
    );
  }
}

class _OrderChoice extends StatelessWidget {
  const _OrderChoice(this.label, this.value, this.tap,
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

class _OrderTop extends StatelessWidget {
  const _OrderTop(this.page, this.edit);
  final _PurchaseOrderEntryScreenState page;
  final bool edit;

  @override
  Widget build(BuildContext context) {
    final buyer = page._label(page._users, page._buyerId, 'full_name');
    return Column(children: [
      Row(children: [
        Expanded(
            child: _OrderChoice(
                'Order date',
                page._displayDate(page._orderDate),
                edit && page._orderNo == null
                    ? () => page._pickDate(page._orderDate,
                        (d) => page._change(() => page._orderDate = d))
                    : null,
                icon: Icons.calendar_today_outlined)),
        gap,
        Expanded(
            child: _OrderChoice(
                'PO type',
                page._poType == 'LOCAL' ? 'Local' : 'Import',
                edit ? page._pickType : null)),
      ]),
      space,
      DocumentPanel(
          Column(children: [
            _OrderChoice('Supplier', page._supplierDisplay ?? '',
                edit ? page._pickSupplier : null,
                key: const Key('order_supplier')),
            const Divider(),
            _OrderChoice(
                'Location',
                page._label(page._locations, page._locationId, 'location_name'),
                edit ? page._pickLocation : null,
                key: const Key('order_location')),
          ]),
          color: mint,
          outline: false),
      space,
      DocumentPanel(
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
              child: _OrderChoice('Currency', page._poCurrencyCode ?? '',
                  edit ? page._pickCurrency : null,
                  key: const Key('order_currency'))),
          gap,
          Expanded(
              child: _OrderChoice('Buyer', buyer, edit ? page._pickBuyer : null,
                  empty: 'Optional')),
        ]),
        space,
        _OrderPair([
          _OrderInput(page, 'Rate to ${page._baseCurrency}',
              page._rateToBaseCtrl, edit,
              key: const Key('order_rate_base')),
          _OrderInput(page, 'Rate to ${page._localCurrency}',
              page._rateToLocalCtrl, edit),
        ]),
      ])),
    ]);
  }
}

class _OrderFind extends StatelessWidget {
  const _OrderFind(this.page, this.barcode);
  final _PurchaseOrderEntryScreenState page;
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
                  onPressed: () => page._pickProduct(camera: true)),
          ])),
      padding: const EdgeInsets.symmetric(
          horizontal: DocumentUi.sm, vertical: DocumentUi.xs),
      tap: () => page._pickProduct());
}

class _OrderItem extends StatelessWidget {
  const _OrderItem(this.page, this.row, this.edit, this.barcode, {super.key});
  final _PurchaseOrderEntryScreenState page;
  final _POLineRow row;
  final bool edit, barcode;

  @override
  Widget build(BuildContext context) {
    final loose = (page.ref.read(sessionProvider)?.qtyEntryMode ??
            'PACK_AND_LOOSE') !=
        'PACK_ONLY';
    final unit = page._unitLabel(row);
    final info = [
      if (row.convFactor != 1) '${page._units(row.convFactor)} base units',
      if (barcode && row.matchedBarcode?.isNotEmpty == true) row.matchedBarcode!,
      if (row.qtyReceived > 0) 'Received ${page._units(row.qtyReceived)}',
    ];
    final id = row.productId;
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
      _OrderChoice(
          'Unit',
          unit,
          edit && !row.convFactorLocked && row.uomOptions.isNotEmpty
              ? () => page._pickUnit(row)
              : null,
          key: ValueKey('order_unit_$id')),
      space,
      _OrderPair([
        _OrderInput(page, loose ? 'Qty pack' : 'Quantity', row.qtyPackCtrl,
            edit,
            key: ValueKey('order_pack_$id')),
        if (loose)
          _OrderInput(page, 'Qty loose', row.qtyLooseCtrl, edit,
              key: ValueKey('order_loose_$id')),
      ]),
      space,
      _OrderPair([
        _OrderInput(page, 'Rate', row.rateCtrl, edit,
            key: ValueKey('order_rate_$id')),
        _OrderInput(page, 'Discount %', row.discountPctCtrl, edit,
            key: ValueKey('order_discount_$id')),
      ]),
      space,
      Row(children: [
        Expanded(
            child: _OrderChoice(
                'Tax group',
                row.taxGroupId == null
                    ? 'No tax'
                    : page._label(page._taxGroups, row.taxGroupId, 'group_name'),
                edit ? () => page._pickTax(row) : null,
                key: ValueKey('order_tax_$id'))),
        if (edit && row.taxGroupId != null)
          IconButton(
              tooltip: 'No tax',
              onPressed: () => page._clearTax(row),
              icon: const Icon(Icons.clear, color: muted)),
      ]),
      _OrderAllocation(page, row, edit),
      const Divider(color: border),
      DocumentPair.amount('Line total', page._money(row.finalAmount)),
      if (row.chargeAmount != 0)
        DocumentPair.amount('With charges', page._money(row.landedAmount)),
    ]));
  }
}

/// Department, consumption area, description and stock at order — folded
/// away because most orders leave them alone.
class _OrderAllocation extends StatelessWidget {
  const _OrderAllocation(this.page, this.row, this.edit);
  final _PurchaseOrderEntryScreenState page;
  final _POLineRow row;
  final bool edit;

  @override
  Widget build(BuildContext context) => DocumentExpansionTile(
          dense: true,
          title: const DocumentText('Allocation & description',
              color: green, bold: true),
          children: [
            Row(children: [
              Expanded(
                  child: _OrderChoice(
                      'Department',
                      page._label(page._departments, row.departmentId, 'description'),
                      edit ? () => page._pickMaster(row, true) : null,
                      empty: 'Optional')),
              gap,
              Expanded(
                  child: _OrderChoice(
                      'Consumption area',
                      page._label(page._consumptionAreas, row.consumptionAreaId,
                          'description'),
                      edit ? () => page._pickMaster(row, false) : null,
                      empty: 'Optional')),
            ]),
            space,
            _OrderInput(page, 'Item description', row.descCtrl, edit,
                numeric: false),
            if (row.qtyOnHandAtOrder > 0) ...[
              space,
              DocumentText(
                  'In stock at order · ${page._units(row.qtyOnHandAtOrder)} (reorder at ${page._units(row.reorderLevelAtOrder)})',
                  color: muted),
            ],
            space,
          ]);
}

/// Two fields side by side when there is room, otherwise stacked.
class _OrderPair extends StatelessWidget {
  const _OrderPair(this.fields);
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

class _OrderInput extends StatelessWidget {
  const _OrderInput(this.page, this.label, this.controller, this.edit,
      {super.key, this.numeric = true, this.lines = 1});
  final _PurchaseOrderEntryScreenState page;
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

class _OrderCharges extends StatelessWidget {
  const _OrderCharges(this.page, this.edit);
  final _PurchaseOrderEntryScreenState page;
  final bool edit;

  @override
  Widget build(BuildContext context) => DocumentSection(
      Icons.local_shipping_outlined,
      'Additional charges',
      Padding(
          padding: DocumentUi.inset,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final c in page._charges) ...[
              Row(key: ObjectKey(c), children: [
                Expanded(
                    child: _OrderChoice('Charge', c.chargeName,
                        edit ? () => page._pickCharge(c) : null)),
                if (edit)
                  IconButton(
                      tooltip: 'Remove charge',
                      onPressed: () {
                        page._dirty = true;
                        page._removeCharge(c);
                      },
                      icon: const Icon(Icons.close, color: muted)),
              ]),
              _OrderInput(page,
                  c.amountOrPercent == 'PERCENT' ? 'Percent' : 'Amount', c.valueCtrl, edit,
                  key: ObjectKey(c.valueCtrl)),
              DocumentPair.amount(c.nature == 'DEDUCT' ? 'Deducted' : 'Added',
                  page._money(c.amount)),
              if (c.isTaxable) DocumentPair.amount('Tax', page._money(c.taxAmount)),
              const Divider(color: border),
            ],
            if (edit && page._additionalCharges.isNotEmpty)
              Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                      key: const Key('order_add_charge'),
                      onPressed: () => page._pickCharge(),
                      icon: const Icon(Icons.add),
                      label: const Text('Add charge'))),
          ])),
      note: page._charges.isEmpty ? null : page._money(page._chargesTotal));
}

class _OrderTerms extends StatelessWidget {
  const _OrderTerms(this.page, this.edit);
  final _PurchaseOrderEntryScreenState page;
  final bool edit;

  @override
  Widget build(BuildContext context) => DocumentSection(
      Icons.event_note_outlined,
      'Payment terms',
      Padding(
          padding: DocumentUi.inset,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final t in page._paymentTerms) ...[
              Row(key: ObjectKey(t), children: [
                Expanded(
                    child: _OrderChoice('Term', t.termName,
                        edit ? () => page._pickTerm(t) : null)),
                if (edit)
                  IconButton(
                      tooltip: 'Remove term',
                      onPressed: () {
                        page._dirty = true;
                        page._removePaymentTerm(t);
                      },
                      icon: const Icon(Icons.close, color: muted)),
              ]),
              _OrderInput(page, 'Description', t.descCtrl, edit,
                  numeric: false, key: ObjectKey(t.descCtrl)),
              space,
            ],
            if (edit && page._paymentTermMasters.isNotEmpty)
              Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                      onPressed: () => page._pickTerm(),
                      icon: const Icon(Icons.add),
                      label: const Text('Add payment term'))),
          ])),
      note: page._paymentTerms.isEmpty ? null : '${page._paymentTerms.length}');
}

class _OrderDetails extends StatelessWidget {
  const _OrderDetails(this.page, this.edit);
  final _PurchaseOrderEntryScreenState page;
  final bool edit;

  @override
  Widget build(BuildContext context) {
    Widget reference(String label, TextEditingController ctrl, DateTime? date,
            void Function(DateTime) set) =>
        Row(children: [
          Expanded(child: _OrderInput(page, '$label no', ctrl, edit, numeric: false)),
          gap,
          Expanded(
              child: _OrderChoice(
                  '$label date',
                  date == null ? '' : page._displayDate(date),
                  edit
                      ? () => page._pickDate(date, (d) => page._change(() => set(d)))
                      : null,
                  icon: Icons.calendar_today_outlined,
                  empty: 'Optional')),
        ]);
    return DocumentSection(
        Icons.notes_outlined,
        'Order details',
        Padding(
            padding: DocumentUi.inset,
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  reference('Supplier ref', page._supplierRefNoCtrl,
                      page._supplierRefDate, (d) => page._supplierRefDate = d),
                  space,
                  reference('Indent', page._indentNoCtrl, page._indentDate,
                      (d) => page._indentDate = d),
                  space,
                  reference('RFQ', page._rfqNoCtrl, page._rfqDate,
                      (d) => page._rfqDate = d),
                  space,
                  reference('Quotation', page._quotationNoCtrl,
                      page._quotationDate, (d) => page._quotationDate = d),
                  space,
                  _OrderInput(page, 'Subject', page._orderSubjectCtrl, edit,
                      numeric: false),
                  space,
                  _OrderInput(page, 'Bill to', page._billToCtrl, edit,
                      numeric: false, lines: 2),
                  space,
                  _OrderInput(page, 'Ship to', page._shipToCtrl, edit,
                      numeric: false, lines: 2),
                  space,
                  _OrderInput(page, 'Remarks', page._remarksCtrl, edit,
                      numeric: false, lines: 2),
                  if (page._preparedByName != null)
                    DocumentPair('Prepared by', page._preparedByName!),
                  if (page._authorisedByName != null)
                    DocumentPair('Approved by', page._authorisedByName!),
                  if (page._canCopy)
                    Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                            key: const Key('order_copy'),
                            onPressed: page._applyCopy,
                            icon: const Icon(Icons.copy_outlined),
                            label: const Text('Copy to a new order'))),
                ])),
        note: page._orderSubjectCtrl.text);
  }
}

class _OrderTotals extends StatelessWidget {
  const _OrderTotals(this.page);
  final _PurchaseOrderEntryScreenState page;

  @override
  Widget build(BuildContext context) => DocumentSection(
      Icons.receipt_long_outlined,
      'Order totals',
      Padding(
          padding: DocumentUi.inset,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            DocumentPair.amount('Gross', page._money(page._grossTotal)),
            if (page._discountTotal != 0)
              DocumentPair.amount('Discount', '−${page._money(page._discountTotal)}'),
            DocumentPair.amount('Item tax', page._money(page._itemTaxTotal)),
            if (page._charges.isNotEmpty) ...[
              DocumentPair.amount('Charges', page._money(page._chargesTotal)),
              DocumentPair.amount('Charge tax', page._money(page._chargeTaxTotal)),
            ],
            const Divider(color: border),
            DocumentPair.amount('Total',
                '${page._poCurrencyCode ?? ''} ${page._money(page._grandTotal)}'.trim()),
            space,
          ])));
}

class _OrderFooter extends StatelessWidget {
  const _OrderFooter(this.page, this.save, this.approve);
  final _PurchaseOrderEntryScreenState page;
  final bool save, approve;

  @override
  Widget build(BuildContext context) {
    final busy = page._busy || page._printing;
    final amount =
        '${page._poCurrencyCode ?? ''} ${page._money(page._grandTotal)}'.trim();
    return DocumentBottom(
        Column(mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        if (page._orderNo != null) page._buildPrintButton(),
        const Expanded(
            child: DocumentText('Order total', color: muted, size: DocumentUi.label)),
        Flexible(
            child: FittedBox(
                fit: BoxFit.scaleDown,
                child: DocumentText(amount,
                    key: const Key('order_total'),
                    bold: true,
                    size: DocumentUi.title))),
      ]),
      if (save || approve) ...[
        const SizedBox(height: DocumentUi.sm),
        Row(children: [
          if (save)
            Expanded(
                child: DocumentAction(page._saving ? 'Saving…' : 'Save Draft',
                    busy ? null : () => page._submit(),
                    key: const Key('save_order'),
                    icon: approve ? null : Icons.save_outlined,
                    bright: !approve)),
          if (save && approve) gap,
          if (approve)
            Expanded(
                child: DocumentAction(page._approving ? 'Approving…' : 'Approve',
                    busy ? null : () => page._submit(approve: true),
                    key: const Key('approve_order'),
                    bright: true)),
        ]),
      ],
    ]));
  }
}
