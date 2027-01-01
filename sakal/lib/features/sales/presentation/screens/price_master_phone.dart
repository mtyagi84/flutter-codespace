part of 'price_master_entry_screen.dart';

extension _PricePhoneActions on _PriceMasterEntryScreenState {
  void _change(VoidCallback update) => _updatePhone(() {
        update();
        _dirty = true;
      });

  String _money(num value) =>
      AppNumberFormat.amount(value.toDouble(), ref.read(sessionProvider)?.numberFormat ?? 'INTERNATIONAL');

  Future<void> _problem(String message) async {
    if (_alertOpen || !mounted) return;
    FocusScope.of(context).unfocus();
    _alertOpen = true;
    try {
      await showDialog<bool>(
          context: context,
          builder: (_) => DocumentProblemDialog(title: 'Check price batch', message: message));
    } finally {
      _alertOpen = false;
    }
  }

  Future<bool?> _confirmApproval() async {
    if (_dirty && !_editable) {
      await _problem('Reopen the batch to approve the saved version.');
      return false;
    }
    final prices = _lines.where((l) => l.productId != null && l.uomId != null).length;
    return drawer<bool>(
        context,
        'Approve price batch',
        (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              DocumentPair('Batch', _entryNo!),
              DocumentPair('Location', _locationLabel(_locationId)),
              DocumentPair('Price for', _priceType == 'CUSTOMER' ? _customerDisplay : 'All customers'),
              DocumentPair('Prices', '$prices'),
              DocumentPair('Effective from', _displayDate(_effectiveDate)),
              space,
              DocumentNote(_dirty
                  ? 'Your changes are saved first. The prices apply from the effective date, and the batch is then locked.'
                  : 'The prices apply from the effective date, and the batch is then locked.'),
              space,
              DocumentAction('Approve batch', () => Navigator.pop(c, true), icon: Icons.check),
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            ]));
  }

  Future<void> _submit({bool approve = false}) async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    _actionError = null;
    if (approve) {
      await _approve();
    } else {
      await _saveDraft();
    }
    if (mounted && _actionError != null) await _problem(_actionError!);
  }

  Future<T?> _choose<T extends Object>(List<T> rows, String title, String Function(T) label,
          {String Function(T)? detail}) =>
      !_editable || _busy
          ? Future.value()
          : DocumentPicker<T>(rows: rows, title: title, label: label, detail: detail).pick(context);

  Future<void> _pickLocation() async {
    if (_lines.isNotEmpty) {
      await _problem('Remove the prices to change the location; each cost comes from the location.');
      return;
    }
    final l = await _choose<Map<String, dynamic>>(_locations, 'Location', (l) => l['location_name'] as String);
    if (l == null || !mounted) return;
    _change(() => _locationId = l['id'] as String);
    unawaited(_fetchRates());
  }

  Future<void> _pickCurrency() async {
    final c = await _choose<Map<String, dynamic>>(
        _currencies, 'Currency', (c) => '${c['currency_id']} — ${c['currency_name'] ?? ''}');
    if (c == null || !mounted) return;
    _dirty = true;
    await _onCurrencySelected(c);
  }

  Future<void> _pickPriceFor() async {
    if (_lines.isNotEmpty) {
      await _problem('Remove the prices to change who they are for.');
      return;
    }
    final t = await _choose<String>(const ['GENERIC', 'CUSTOMER'], 'Price for',
        (t) => t == 'GENERIC' ? 'All customers' : 'One customer');
    if (t != null && mounted) {
      _dirty = true;
      _onPriceTypeChanged(t);
    }
  }

  Future<void> _pickCustomer() async {
    final List<Map<String, dynamic>> accounts;
    try {
      accounts = await ref.read(accountsProvider.future);
    } catch (e, st) {
      AppLogger.error('PriceMasterCustomers', e, st);
      if (mounted) await _problem(ErrorPresenter.format(e, action: 'load customers'));
      return;
    }
    if (!mounted) return;
    // posting_allowed=false rows are the customer group nodes, not customers.
    final customers =
        accounts.where((a) => a['account_nature'] == 'Customer' && a['posting_allowed'] == true).toList();
    final a = await _choose<Map<String, dynamic>>(
        customers, 'Customer', (a) => '[${a['account_code']}] ${a['account_name']}');
    if (a == null || !mounted) return;
    _change(() {
      _customerId = a['id'] as String;
      _customerDisplay = '[${a['account_code']}] ${a['account_name']}';
    });
  }

  Future<void> _pickEntryDate() => _pickDate(_entryDate, (d) {
        _change(() => _entryDate = d);
        unawaited(_fetchRates());
      });

  Future<void> _pickEffectiveDate() =>
      _pickDate(_effectiveDate, (d) => _change(() => _effectiveDate = d), bounded: false);

  Future<void> _pickProduct({bool camera = false}) async {
    if (!_editable || _busy) return;
    if (_locationId == null) {
      await _problem('Choose the location first.');
      return;
    }
    if (_priceType == 'CUSTOMER' && _customerId == null) {
      await _problem('Choose the customer first, or set the prices for all customers.');
      return;
    }
    final session = ref.read(sessionProvider)!;
    final repository = _ds;
    _updatePhone(() => _picking = true);
    final Map<String, dynamic>? picked;
    try {
      picked = await MobileProductPicker(
              lookup: ProductLookup(barcodes: session.enableBarcode, partNumbers: session.enablePartNumber),
              load: (q, o) => repository.getProductsForPicker(
                  clientId: session.clientId, companyId: session.companyId, search: q, lookup: o),
              startCamera: camera)
          .open(context);
    } finally {
      if (mounted) _updatePhone(() => _picking = false);
    }
    final product = picked;
    if (!mounted || product == null || !_editable) return;
    final id = product['id'] as String;
    final matchedUom = product['matched_uom_id'] as String?;
    final display = '[${product['product_code']}] ${product['product_name']}';
    if (matchedUom != null && _isDuplicatePair(id, matchedUom)) {
      await _problem('$display already has a price for this unit in the batch. Edit that line instead.');
      return;
    }
    final row = _PriceLineRow()
      ..productId = id
      ..productDisplay = display
      ..costCurrencyId = product['cost_currency_id'] as String?
      ..barcode = product['matched_barcode'] as String?;
    _change(() => _lines.add(row));
    await _loadUomOptions(row, id, resetSelection: matchedUom == null);
    if (!mounted || !_lines.contains(row)) return;
    if (matchedUom != null) {
      // A scanned pack barcode fixes the unit and its size.
      _updatePhone(() {
        row.uomId = matchedUom;
        row.uomLabel = product['matched_uom_label'] as String? ?? row.uomLabel;
        row.uomConversionFactor = (product['matched_uom_conversion_factor'] as num? ?? 1).toDouble();
      });
    } else if (row.uomId != null && _isDuplicatePair(id, row.uomId!, excluding: row)) {
      // The base unit is already priced; take the next unpriced unit.
      final free = row.uomOptions.where((u) => !_isDuplicatePair(id, u['uom_id'] as String, excluding: row)).firstOrNull;
      if (free == null) {
        _updatePhone(() => _lines.remove(row));
        deferRowDisposal(row);
        await _problem('Every unit of $display already has a price in this batch.');
        return;
      }
      _onUomSelected(row, free);
    }
    await _refreshLineCost(row);
  }

  Future<void> _pickUnit(_PriceLineRow row) async {
    if (row.uomOptions.isEmpty) {
      await _problem('${row.productDisplay} has no units set up.');
      return;
    }
    final u = await _choose<Map<String, dynamic>>(
        row.uomOptions,
        'Unit',
        (u) => (u['uom'] as Map<String, dynamic>?)?['description'] as String? ?? '',
        detail: (u) => '${(u['conversion_factor'] as num? ?? 1)} base units');
    if (u != null && mounted) _onUomSelected(row, u);
  }

  Future<void> _pickReason(_PriceLineRow row) async {
    if (_belowCostReasons.isEmpty) {
      await _problem('No below-cost reasons are set up. Add them under Common Masters first.');
      return;
    }
    final r = await _choose<Map<String, dynamic>>(
        _belowCostReasons, 'Reason for pricing below cost', (r) => r['description'] as String? ?? '');
    if (r != null && mounted) _change(() => row.belowCostReasonId = r['id'] as String);
  }

  String _unitLabel(_PriceLineRow row) =>
      row.uomLabel ??
      (row.uomOptions.where((u) => u['uom_id'] == row.uomId).firstOrNull?['uom'] as Map<String, dynamic>?)?['description']
          as String? ??
      '';
}

class _PricePhone extends StatelessWidget {
  const _PricePhone(
      {required this.page, required this.edit, required this.save, required this.approve, required this.scan});
  final _PriceMasterEntryScreenState page;
  final bool edit, save, approve, scan;

  @override
  Widget build(BuildContext context) {
    final ready = !page._loading && page._error == null;
    return DocumentWorkspace(
        child: SafeArea(
            top: false,
            bottom: false,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(
                  child: page._loading
                      ? const DocumentLoading()
                      : page._error != null
                          ? DocumentLoadProblem(page._error!, page._init)
                          : _PriceForm(page, edit, scan)),
              if (ready) _PriceFooter(page, save, approve),
            ])));
  }
}

class _PriceForm extends StatelessWidget {
  const _PriceForm(this.page, this.edit, this.scan);
  final _PriceMasterEntryScreenState page;
  final bool edit, scan;

  @override
  Widget build(BuildContext context) {
    final lines = page._lines;
    return AbsorbPointer(
      absorbing: page._saving || page._approving,
      child: CustomScrollView(keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag, slivers: [
        SliverPadding(
          padding: DocumentUi.inset.copyWith(top: DocumentUi.md),
          sliver: SliverList.list(children: [
            _PriceTop(page, edit),
            space,
            if (edit) ...[
              DocumentPanel(
                  ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: DocumentUi.target),
                      child: Row(children: [
                        gap,
                        const Icon(Icons.search, color: green),
                        gap,
                        const Expanded(child: DocumentText('Find or add product', color: green, bold: true)),
                        if (scan)
                          IconButton(
                              tooltip: 'Scan barcode',
                              icon: const Icon(Icons.qr_code_scanner, color: green),
                              onPressed: () => page._pickProduct(camera: true)),
                      ])),
                  padding: const EdgeInsets.symmetric(horizontal: DocumentUi.sm, vertical: DocumentUi.xs),
                  tap: () => page._pickProduct()),
              space,
            ],
            DocumentText('Prices · ${lines.length}', bold: true, size: DocumentUi.title),
            if (page._picking) const LinearProgressIndicator(),
            if (lines.isEmpty && edit) ...[
              space,
              const DocumentNote(
                  'Add the products to price. Each takes its current cost at the location; set the margin or the selling price.'),
            ],
          ]),
        ),
        SliverPadding(
          padding: DocumentUi.inset,
          sliver: SliverList.builder(
              itemCount: lines.length,
              itemBuilder: (context, i) => Padding(
                  padding: const EdgeInsets.only(top: DocumentUi.md),
                  child: _PriceItem(page, lines[i], i, edit, key: ObjectKey(lines[i])))),
        ),
        SliverPadding(
          padding: DocumentUi.inset.copyWith(top: DocumentUi.md, bottom: DocumentUi.xl),
          sliver: SliverList.list(children: [
            DocumentPanel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _PriceInput(page, 'Remarks', page._remarksCtrl, edit, numeric: false, lines: 2),
              if (page._preparedByName != null) ...[space, DocumentPair('Prepared by', page._preparedByName!)],
              if (page._authorisedByName != null) DocumentPair('Approved by', page._authorisedByName!),
            ])),
          ]),
        ),
      ]),
    );
  }
}

class _PriceChoice extends StatelessWidget {
  const _PriceChoice(this.label, this.value, this.tap,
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
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              DocumentText(label, size: DocumentUi.label, color: muted),
              DocumentText(value.isEmpty ? (tap == null ? '—' : 'Select') : value,
                  bold: true, color: tap == null ? ink : green, lines: 3),
            ])),
            if (tap != null) Icon(icon, size: DocumentUi.smallIcon, color: green),
          ])));
}

class _PriceInput extends StatelessWidget {
  const _PriceInput(this.page, this.label, this.controller, this.edit,
      {super.key, this.numeric = true, this.signed = false, this.lines = 1, this.changed});
  final _PriceMasterEntryScreenState page;
  final TextEditingController controller;
  final String label;
  final bool edit, numeric, signed;
  final int lines;
  final VoidCallback? changed;
  @override
  Widget build(BuildContext context) => TextFormField(
        controller: controller,
        readOnly: !edit,
        maxLines: lines,
        keyboardType: numeric
            ? TextInputType.numberWithOptions(decimal: true, signed: signed)
            : (lines > 1 ? TextInputType.multiline : TextInputType.text),
        textInputAction: lines > 1 ? TextInputAction.newline : TextInputAction.done,
        onChanged: (_) => changed == null ? page._change(() {}) : changed!(),
        decoration: InputDecoration(
            labelText: label,
            border: DocumentUi.input,
            floatingLabelBehavior: FloatingLabelBehavior.always,
            contentPadding: const EdgeInsets.all(DocumentUi.md)),
      );
}

/// Two fields side by side when there is room, otherwise stacked.
class _PricePair extends StatelessWidget {
  const _PricePair(this.fields);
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

class _PriceTop extends StatelessWidget {
  const _PriceTop(this.page, this.edit);
  final _PriceMasterEntryScreenState page;
  final bool edit;

  @override
  Widget build(BuildContext context) {
    final hasLines = page._lines.isNotEmpty;
    final foreign = page._priceCurrencyCode != null && page._priceCurrencyCode != page._baseCurrency;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _PricePair([
        _PriceChoice('Entry date', page._displayDate(page._entryDate), edit ? page._pickEntryDate : null,
            icon: Icons.calendar_today_outlined),
        _PriceChoice('Effective from', page._displayDate(page._effectiveDate), edit ? page._pickEffectiveDate : null,
            icon: Icons.event_outlined, key: const Key('price_effective')),
      ]),
      space,
      DocumentPanel(
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _PriceChoice('Location', page._locationLabel(page._locationId), edit ? page._pickLocation : null,
                key: const Key('price_location')),
            const Divider(),
            _PriceChoice('Price for', page._priceType == 'CUSTOMER' ? 'One customer' : 'All customers',
                edit ? page._pickPriceFor : null,
                key: const Key('price_for')),
            if (page._priceType == 'CUSTOMER') ...[
              const Divider(),
              _PriceChoice('Customer', page._customerDisplay, edit ? page._pickCustomer : null,
                  key: const Key('price_customer')),
            ],
            if (edit && hasLines)
              const DocumentText('Location and who the prices are for are fixed once a price is added.',
                  color: muted, size: DocumentUi.label),
          ]),
          color: mint,
          outline: false),
      space,
      DocumentPanel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _PriceChoice('Currency', page._priceCurrencyCode ?? '', edit ? page._pickCurrency : null,
            key: const Key('price_currency')),
        if (foreign) ...[
          space,
          _PriceInput(page, 'Rate to ${page._baseCurrency}', page._rateToBaseCtrl, edit,
              key: const Key('price_rate_base'), changed: () {
            page._change(() {});
            for (final row in page._lines) {
              if (row.productId != null) unawaited(page._refreshLineCost(row));
            }
          }),
        ],
      ])),
    ]);
  }
}

class _PriceItem extends StatelessWidget {
  const _PriceItem(this.page, this.row, this.index, this.edit, {super.key});
  final _PriceMasterEntryScreenState page;
  final _PriceLineRow row;
  final int index;
  final bool edit;

  @override
  Widget build(BuildContext context) {
    final cost = row.costLoading ? 'Checking…' : (row.costPrice > 0 ? page._money(row.costPrice) : 'No cost yet');
    final reason =
        page._belowCostReasons.where((r) => r['id'] == row.belowCostReasonId).firstOrNull?['description'] as String? ??
            '';
    return DocumentPanel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          DocumentText(row.productDisplay.isEmpty ? 'Product' : row.productDisplay,
              bold: true, size: DocumentUi.title, lines: 3),
          if (row.barcode?.isNotEmpty == true)
            DocumentText('Scanned ${row.barcode}', color: muted, size: DocumentUi.label),
        ])),
        if (edit)
          IconButton(
              key: ValueKey('price_remove_$index'),
              tooltip: 'Remove price',
              icon: const Icon(Icons.close, color: muted),
              onPressed: () => page._removeLine(row)),
      ]),
      space,
      _PricePair([
        _PriceChoice('Unit', row.uomLoading ? 'Loading…' : page._unitLabel(row),
            edit && row.productId != null && !row.uomLoading ? () => page._pickUnit(row) : null,
            key: ValueKey('price_unit_$index')),
        DocumentPair('Cost', cost),
      ]),
      space,
      _PricePair([
        _PriceInput(page, 'Margin %', row.marginPercentCtrl, edit && row.costPrice > 0,
            signed: true, key: ValueKey('price_margin_$index'), changed: () => page._onMarginChanged(row)),
        _PriceInput(page, 'Selling price', row.sellingPriceCtrl, edit,
            key: ValueKey('price_selling_$index'), changed: () => page._onSellingPriceChanged(row)),
      ]),
      if (row.costPrice <= 0 && !row.costLoading && edit)
        const Padding(
            padding: EdgeInsets.only(top: DocumentUi.xs),
            child: DocumentText('No cost at this location yet, so the margin cannot be worked out.',
                color: muted, size: DocumentUi.label)),
      if (row.isBelowCost) ...[
        space,
        const DocumentText('Below cost: a reason is needed.', color: DocumentUi.warning, bold: true),
        _PriceChoice('Reason', reason, edit ? () => page._pickReason(row) : null,
            key: ValueKey('price_reason_$index')),
      ],
      SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: const DocumentText('Price includes tax', bold: true),
          value: row.isTaxInclusive,
          onChanged: edit ? (v) => page._change(() => row.isTaxInclusive = v) : null),
    ]));
  }
}

class _PriceFooter extends StatelessWidget {
  const _PriceFooter(this.page, this.save, this.approve);
  final _PriceMasterEntryScreenState page;
  final bool save, approve;

  @override
  Widget build(BuildContext context) {
    final busy = page._busy || page._printing;
    final count = page._lines.where((l) => l.productId != null).length;
    return DocumentBottom(Column(mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        if (page._entryNo != null) page._buildPrintButton(),
        const Expanded(child: DocumentText('Prices in batch', color: muted, size: DocumentUi.label)),
        DocumentText('$count', key: const Key('price_count'), bold: true, size: DocumentUi.title),
      ]),
      if (save || approve) ...[
        const SizedBox(height: DocumentUi.sm),
        Row(children: [
          if (save)
            Expanded(
                child: DocumentAction(page._saving ? 'Saving…' : 'Save Draft', busy ? null : () => page._submit(),
                    key: const Key('save_price'), icon: approve ? null : Icons.save_outlined, bright: !approve)),
          if (save && approve) gap,
          if (approve)
            Expanded(
                child: DocumentAction(page._approving ? 'Approving…' : 'Approve',
                    busy ? null : () => page._submit(approve: true),
                    key: const Key('approve_price'), bright: true)),
        ]),
      ],
    ]));
  }
}
