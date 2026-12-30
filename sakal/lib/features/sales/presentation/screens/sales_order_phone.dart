part of 'sales_order_entry_screen.dart';

extension _OrderActions on _SalesOrderEntryScreenState {
  // Approval posts the saved order. Ignore asynchronous stock and cost hints.
  List<Object?> _formValues() => [
        _orderDate,
        _locationId,
        _customerId,
        _customerPoRefCtrl.text,
        _salesPersonId,
        _orderCurrencyId,
        _rateToBaseCtrl.text,
        _rateToLocalCtrl.text,
        _paymentTermId,
        _incotermId,
        _shipToCtrl.text,
        _billToCtrl.text,
        _expectedDeliveryDate,
        _deliveryInstructionsCtrl.text,
        _remarksCtrl.text,
        for (final l in _lines)
          (
            l.productId,
            l.uomId,
            l.matchedBarcode,
            l.qtyPackCtrl.text,
            l.qtyLooseCtrl.text,
            l.rateCtrl.text,
            l.discountPctCtrl.text,
            l.taxGroupId,
            l.priceSource,
            l.overrideReasonCtrl.text,
            l.sourceQuotationLineSerial,
            l.descCtrl.text,
            l.remarksCtrl.text
          ),
        for (final c in _charges) (c.chargeId, c.amountOrPercent, c.valueCtrl.text),
      ];

  Future<void> _restoreQuotationLimits() async {
    final session = ref.read(sessionProvider)!;
    final source = await _ds.getQuotationLines(
        clientId: session.clientId,
        companyId: session.companyId,
        quotationNo: _sourceQuotationNo!,
        quotationDate: _sourceQuotationDate!);
    if (!mounted) return;
    for (final line in _lines) {
      final match = source
          .where((q) =>
              line.sourceQuotationLineSerial != null &&
              q['serial_no'] == line.sourceQuotationLineSerial &&
              q['product_id'] == line.productId)
          .firstOrNull;
      if (match == null) {
        continue; // A missing source line retains its zero ceiling.
      }
      line.sourceRemainingQty =
          ((match['base_qty'] as num? ?? 0) - (match['converted_qty'] as num? ?? 0)).toDouble();
    }
  }

  String _amount(num value) =>
      AppNumberFormat.amount(value.toDouble(), ref.read(sessionProvider)?.numberFormat ?? 'INTERNATIONAL');
  String _money(num value) => '${_orderCurrencyCode ?? ''} ${_amount(value == 0 ? 0 : value)}'.trim();
  String _locationName() =>
      _locations.where((l) => l['id'] == _locationId).firstOrNull?['location_name'] as String? ?? '';
  bool get _pricing => _lines.any((l) => l.priceLoading);

  Future<void> _problem(String message) async {
    if (!mounted || _showingError) return;
    _showingError = true;
    FocusScope.of(context).unfocus();
    try {
      await showDialog<bool>(
          context: context,
          builder: (_) => DocumentProblemDialog(title: 'Check sales order', message: message));
    } finally {
      _showingError = false;
    }
  }

  bool _validateOrder() {
    String? message;
    if (_pricing || _lines.any((l) => l.priceFailed)) {
      message = 'Check product prices before saving. Retry any failed price lookup.';
    } else if (_isAgainstQuotation &&
        (ref.read(sessionProvider)?.offlineMode != false ||
            _sourceQuotationNo == null ||
            _sourceQuotationDate == null ||
            _lines.any((l) => l.sourceQuotationLineSerial == null))) {
      message = 'Reconnect and select the source quotation again.';
    } else if (_locationId != null && !_locations.any((l) => l['id'] == _locationId)) {
      message = 'Select an accessible location for the order.';
    } else if (_lines.any((l) => l.qtyPack < 0 || l.qtyLoose < 0)) {
      message = 'Check the item quantities. They cannot be negative.';
    } else if (!_isAgainstQuotation && _lines.any((l) => l.productId != null && l.baseQty == 0)) {
      message = 'Enter a quantity for each product or remove unused items.';
    }
    if (message == null) return true;
    unawaited(_problem(message));
    return false;
  }

  Future<void> _runOrderAction(Future<void> Function() action) async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    _actionError = null;
    await action();
    if (mounted && _actionError != null) await _problem(_actionError!);
  }

  Future<void> _savePhone() => _runOrderAction(() async {
        await _saveDraft();
      });
  Future<bool?> _reviewApproval() async {
    if (!listEquals(_savedValues, _formValues())) {
      await _problem('Save your changes before approving this sales order.');
      return false;
    }
    return _reviewOrder(approve: true);
  }

  Future<bool?> _reviewOrder({bool approve = false}) => drawer<bool>(
      context, approve ? 'Approve sales order' : 'Order totals', (c) => _OrderReview(this, approve));

  Future<String?> _cancelReason() =>
      drawer<String>(context, 'Cancel sales order', (c) => _OrderCancel(_orderNo!));

  Future<void> _chooseProduct({bool camera = false}) async {
    if (_isAgainstQuotation || !_canEditOrder || _busy) return;
    if (_customerId == null) {
      await _chooseCustomer();
      return;
    }
    final session = ref.read(sessionProvider)!;
    final repository = _ds;
    final product = await MobileProductPicker(
            lookup: ProductLookup(barcodes: session.enableBarcode, partNumbers: session.enablePartNumber),
            load: (q, flags) => repository.getProductsForPicker(
                clientId: session.clientId, companyId: session.companyId, search: q, lookup: flags),
            startCamera: camera)
        .open(context);
    if (!mounted ||
        product == null ||
        !_canEditOrder ||
        _isAgainstQuotation ||
        _busy ||
        ref.read(sessionProvider) != session) {
      return;
    }
    if (_isDuplicateProduct(product['id'] as String)) {
      await _problem('This product is already on the order. Edit its quantity instead.');
      return;
    }
    final row = _newLineRow();
    _updatePhone(() => _lines.add(row));
    // The search control sits above all lines. Bring the new quantity into
    // view even when this order already fills several screens.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = GlobalObjectKey(row).currentContext;
      if (!mounted || target == null) return;
      Scrollable.ensureVisible(target,
          duration: DocumentUi.transition,
          curve: Curves.easeOut,
          alignmentPolicy:
              target.size!.height > MediaQuery.sizeOf(target).height - DocumentUi.reviewHeight * 2
                  ? ScrollPositionAlignmentPolicy.explicit
                  : ScrollPositionAlignmentPolicy.keepVisibleAtEnd);
    });
    await _onProductSelected(row, product);
  }

  Future<void> _chooseCustomer() async {
    if (_isAgainstQuotation || !_canEditOrder || _busy) return;
    final result = await DocumentPicker<Map<String, dynamic>>.lookup(
        title: 'Select customer',
        initialQuery: '',
        label: (a) => '[${a['account_code']}] ${a['account_name']}',
        lookup: (value) async {
          final rows = await ref.read(accountsProvider.future);
          final query = value.text.toLowerCase().trim();
          return rows.where((a) =>
              a['account_nature'] == 'Customer' &&
              a['posting_allowed'] == true &&
              [a['account_code'], a['account_name']].any((s) => s.toString().toLowerCase().contains(query)));
        }).pick(context);
    if (!mounted || result == null || _isAgainstQuotation || result['id'] == _customerId) {
      return;
    }
    await _resolveChanges(() => _onCustomerSelected(result));
  }

  Future<void> _resolveChanges(Future<void> Function() action) async {
    if (_busy || !_canEditOrder) return;
    _updatePhone(() => _resolving = true);
    try {
      await action();
    } catch (e) {
      if (mounted) {
        await _problem(ErrorPresenter.format(e, action: 'update the order'));
      }
    } finally {
      if (mounted) _updatePhone(() => _resolving = false);
    }
  }

  Future<void> _select(String label, List<Map<String, dynamic>> rows, String field,
      ValueChanged<Map<String, dynamic>> onSelected) async {
    if (!_canEditOrder || _busy) return;
    final selected = await DocumentPicker<Map<String, dynamic>>(
        rows: rows, title: label, label: (v) => v[field] as String? ?? '—').pick(context);
    if (mounted && selected != null && _canEditOrder && !_busy) {
      onSelected(selected);
    }
  }

  Future<void> _locationOrDateChanged() async {
    if (!_isAgainstQuotation) {
      for (final line in _lines) {
        if (line.priceSource == 'PRICE_MASTER') unawaited(_resolvePrice(line));
        unawaited(_refreshLineStockInfo(line));
      }
    }
    await _fetchRates();
  }

  void _chooseLocation() => _select('Location', _locations, 'location_name', (value) {
        if (value['id'] == _locationId) return;
        _updatePhone(() => _locationId = value['id'] as String);
        unawaited(_resolveChanges(_locationOrDateChanged));
      });
  void _chooseDate() => _pickDate(_orderDate, (date) {
        if (!_isNew || !_canEditOrder || date == _orderDate) return;
        _updatePhone(() => _orderDate = date);
        unawaited(_resolveChanges(_locationOrDateChanged));
      });
  void _chooseCurrency() => _select('Currency', _currencies, 'currency_id', (value) {
        if (_isAgainstQuotation || value['id'] == _orderCurrencyId) return;
        unawaited(_resolveChanges(() => _onCurrencySelected(value)));
      });
  void _chooseSalesperson() => _select(
      'Salesperson',
      _salesExecutives,
      'full_name',
      (v) => _updatePhone(() {
            _salesPersonId = v['id'] as String;
            _salesPersonDisplay = v['full_name'] as String;
          }));
  void _chooseTerm() => _select(
      'Payment term',
      _paymentTerms,
      'term_name',
      (v) => _updatePhone(() {
            _paymentTermId = v['id'] as String;
            _paymentTermDisplay = v['term_name'] as String;
          }));
  void _chooseIncoterm() => _select(
      'Incoterm',
      _incoterms,
      'description',
      (v) => _updatePhone(() {
            _incotermId = v['id'] as String;
            _incotermDisplay = v['description'] as String;
          }));
  void _chooseCharge([_OrderChargeRow? row]) =>
      _select('Choose charge', _additionalCharges, 'charge_name', (v) {
        if (row == null) _addCharge();
        _onChargeSelected(row ?? _charges.last, v);
      });
}

class _OrderPhone extends StatelessWidget {
  const _OrderPhone(this.page,
      {required this.edit,
      required this.approve,
      required this.cancel,
      required this.barcode,
      required this.offline,
      required this.items});
  final _SalesOrderEntryScreenState page;
  final bool edit, approve, cancel, barcode, offline;
  final List<Widget> items;

  @override
  Widget build(BuildContext context) {
    if (page._loading) return const DocumentLoading();
    if (page._error != null) {
      return DocumentLoadProblem(page._error!, page._init);
    }
    return DocumentWorkspace(
        child: SafeArea(
            top: false,
            bottom: false,
            child: Column(children: [
              Expanded(
                  child: AbsorbPointer(
                      absorbing: page._busy,
                      child: SingleChildScrollView(
                          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                          padding: DocumentUi.inset.copyWith(top: DocumentUi.md, bottom: DocumentUi.xl),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            _OrderHeader(page, edit),
                            if (page._resolving) const LinearProgressIndicator(),
                            if (page._isAgainstQuotation) ...[
                              space,
                              DocumentNote(offline
                                  ? 'Connect to edit a quotation order.'
                                  : 'Quotation ${page._sourceQuotationNo} · ${page._status == 'DRAFT' ? 'Enter the quantity to convert in base units.' : 'Quoted prices and discounts apply.'}'),
                            ] else if (edit && page._customerId != null) ...[
                              space,
                              _ProductSearch(page, barcode),
                            ],
                            if (items.isNotEmpty) ...[
                              space,
                              DocumentText('Items · ${items.length}', bold: true, size: DocumentUi.title),
                              for (final item in items) ...[space, item],
                            ] else if (page._isAgainstQuotation) ...[
                              space,
                              const DocumentText('No items remaining on this quotation.', color: muted),
                            ],
                            space,
                            _OrderTerms(page, edit),
                            space,
                            _OrderDelivery(page, edit),
                            if ((edit && page._additionalCharges.isNotEmpty) || page._charges.isNotEmpty) ...[
                              space,
                              _OrderCharges(page, edit),
                            ],
                          ])))),
              _OrderFooter(page, edit, approve, cancel),
            ])));
  }
}

class _OrderHeader extends StatelessWidget {
  const _OrderHeader(this.page, this.edit);
  final _SalesOrderEntryScreenState page;
  final bool edit;
  @override
  Widget build(BuildContext context) {
    final direct = !page._isAgainstQuotation;
    final details = page._customerInfo;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _OrderFields([
        _OrderChoice(
            'Order date', page._displayDate(page._orderDate), edit && page._isNew ? page._chooseDate : null,
            icon: Icons.calendar_today_outlined),
        _OrderChoice('Location', page._locationName(), edit ? page._chooseLocation : null,
            key: const Key('order_location')),
      ]),
      space,
      DocumentPanel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _OrderChoice('Customer', page._customerDisplay, edit && direct ? page._chooseCustomer : null,
            key: const Key('order_customer'), placeholder: 'Select customer', icon: Icons.search),
        if (details != null) ...[
          DocumentText(
              "Credit limit · ${details['credit_limit'] == null ? '—' : page._amount(details['credit_limit'] as num)}   Days · ${details['credit_days'] ?? '—'}",
              color: muted,
              size: DocumentUi.label),
          if (details['is_credit_blocked'] == true)
            const DocumentText('Credit blocked', color: DocumentUi.warning, bold: true),
        ],
        const Divider(),
        _OrderFields([
          _OrderChoice(
              'Currency', page._orderCurrencyCode ?? '', edit && direct ? page._chooseCurrency : null,
              key: const Key('order_currency')),
          _OrderChoice('Salesperson', page._salesPersonDisplay, edit ? page._chooseSalesperson : null),
        ]),
        if (page._orderCurrencyCode != null && page._baseCurrency != page._orderCurrencyCode) ...[
          space,
          _OrderInput('Rate to base (${page._baseCurrency})', page._rateToBaseCtrl, edit && direct,
              numeric: true),
        ],
      ])),
    ]);
  }
}

class _OrderChoice extends StatelessWidget {
  const _OrderChoice(this.title, this.value, this.choose,
      {super.key, this.icon = Icons.expand_more, this.placeholder = 'Select'});
  final String title, value, placeholder;
  final VoidCallback? choose;
  final IconData icon;
  @override
  Widget build(BuildContext context) => InkWell(
      onTap: choose,
      borderRadius: BorderRadius.circular(DocumentUi.fieldRadius),
      child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: DocumentUi.target),
          child: Row(children: [
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                  DocumentText(title, size: DocumentUi.label, color: muted),
                  DocumentText(value.isEmpty ? (choose == null ? '—' : placeholder) : value,
                      bold: true, lines: 3, color: choose == null ? ink : green),
                ])),
            if (choose != null) Icon(icon, size: DocumentUi.icon, color: green),
          ])));
}

class _OrderInput extends StatelessWidget {
  const _OrderInput(this.label, this.controller, this.edit, {this.numeric = false, this.changed});
  final String label;
  final TextEditingController controller;
  final bool edit, numeric;
  final ValueChanged<String>? changed;
  @override
  Widget build(BuildContext context) => TextFormField(
      controller: controller,
      readOnly: !edit,
      onChanged: changed,
      maxLines: numeric ? 1 : null,
      keyboardType: numeric ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
      textInputAction: TextInputAction.done,
      decoration: InputDecoration(
          labelText: label,
          border: DocumentUi.input,
          floatingLabelBehavior: FloatingLabelBehavior.always,
          contentPadding: const EdgeInsets.all(DocumentUi.md)));
}

class _OrderFields extends StatelessWidget {
  const _OrderFields(this.fields);
  final List<Widget> fields;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final half = (box.maxWidth - DocumentUi.sm) / 2;
        final pair = half >= MediaQuery.textScalerOf(context).scale(DocumentUi.minField);
        return Wrap(spacing: DocumentUi.sm, runSpacing: DocumentUi.md, children: [
          for (final (i, field) in fields.indexed)
            SizedBox(width: pair && (i.isOdd || i + 1 < fields.length) ? half : box.maxWidth, child: field),
        ]);
      });
}

class _ProductSearch extends StatelessWidget {
  const _ProductSearch(this.page, this.barcode);
  final _SalesOrderEntryScreenState page;
  final bool barcode;
  @override
  Widget build(BuildContext context) => DocumentPanel(
      ConstrainedBox(
          constraints: const BoxConstraints(minHeight: DocumentUi.target),
          child: Row(children: [
            gap,
            const Icon(Icons.search, color: green),
            gap,
            const Expanded(child: DocumentText('Find or add product', color: green, bold: true)),
            if (barcode)
              IconButton(
                  tooltip: 'Scan barcode',
                  onPressed: () => page._chooseProduct(camera: true),
                  icon: const Icon(Icons.qr_code_scanner, color: green)),
          ])),
      padding: const EdgeInsets.symmetric(horizontal: DocumentUi.sm, vertical: DocumentUi.xs),
      tap: () => page._chooseProduct());
}

class _OrderItem extends StatelessWidget {
  const _OrderItem(this.page, this.line,
      {super.key, required this.locked, required this.showLoose, required this.barcode});
  final _SalesOrderEntryScreenState page;
  final _OrderLineRow line;
  final bool locked, barcode, showLoose;

  @override
  Widget build(BuildContext context) {
    final quoted = page._isAgainstQuotation;
    return DocumentPanel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: DocumentText(line.productDisplay, bold: true, size: DocumentUi.title)),
        if (!locked && !quoted)
          IconButton(
              tooltip: 'Remove item',
              icon: const Icon(Icons.close, color: muted),
              onPressed: () => page._removeLine(line)),
      ]),
      Wrap(spacing: DocumentUi.sm, children: [
        if (quoted && line.uomConversionFactor != 1)
          DocumentText('Base units · ${line.uomLabel ?? 'Pack'} × ${line.uomConversionFactor}', color: muted)
        else if (line.uomLabel != null)
          DocumentText(line.uomLabel!, color: muted),
        if (!quoted && line.uomConversionFactor != 1)
          DocumentText('× ${line.uomConversionFactor}', color: muted),
        if (barcode && line.matchedBarcode?.isNotEmpty == true)
          DocumentText(line.matchedBarcode!, color: muted),
      ]),
      if (quoted && page._status == 'DRAFT' && !page.ref.read(sessionProvider)!.offlineMode)
        DocumentText('Remaining · ${line.sourceRemainingQty.toStringAsFixed(2)}', color: green, bold: true),
      if (line.deliveredQty > 0) DocumentText('Delivered · ${line.deliveredQty}', color: muted),
      space,
      _OrderLineFields(page, line, locked, showLoose),
      space,
      if (line.discountAmount != 0) DocumentPair.amount('Discount', page._money(line.discountAmount)),
      if (line.taxAmount != 0) DocumentPair.amount('Tax', page._money(line.taxAmount)),
      DocumentAmountRow(const DocumentText('Amount', bold: true), page._money(line.finalAmount)),
      if (line.chargeAmount != 0) DocumentPair.amount('Landed', page._money(line.landedAmount)),
    ]));
  }
}

class _OrderLineFields extends StatelessWidget {
  const _OrderLineFields(this.page, this.line, this.locked, this.showLoose);
  final _SalesOrderEntryScreenState page;
  final _OrderLineRow line;
  final bool locked, showLoose;

  void _changed(String _) => page._updatePhone(() {});

  @override
  Widget build(BuildContext context) {
    if (page._isAgainstQuotation) {
      return _OrderFields([
        _OrderInput('Qty to convert', line.qtyPackCtrl, !locked, numeric: true, changed: _changed),
        _OrderChoice('Quoted rate', line.rate.toStringAsFixed(2), null),
        if (line.discountPct > 0) _OrderChoice('Quoted discount', '${line.discountPct}%', null),
      ]);
    }
    final manual = line.priceSource == 'MANUAL_OVERRIDE';
    final editRate = !locked && page._canOverridePrice && line.overrideEnabled && !line.priceLoading;
    final tax = page._taxGroups.where((g) => g['id'] == line.taxGroupId).firstOrNull;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _OrderFields([
        _OrderInput(showLoose ? 'Qty pack' : 'Quantity', line.qtyPackCtrl, !locked,
            numeric: true, changed: _changed),
        if (showLoose) _OrderInput('Qty loose', line.qtyLooseCtrl, !locked, numeric: true, changed: _changed),
        _OrderInput('Rate', line.rateCtrl, editRate, numeric: true, changed: _changed),
        if (page._canGiveDiscount || line.discountPct > 0)
          _OrderInput('Discount %', line.discountPctCtrl, !locked && page._canGiveDiscount,
              numeric: true, changed: _changed),
        _OrderChoice(
            'Tax group',
            tax?['group_name'] as String? ?? '',
            locked || page._taxGroups.isEmpty
                ? null
                : () => page._select('Tax group', page._taxGroups, 'group_name',
                    (value) => page._updatePhone(() => line.taxGroupId = value['id'] as String))),
      ]),
      _OrderPriceInfo(page, line, locked),
      if (manual && (page._canOverridePrice || line.overrideReasonCtrl.text.isNotEmpty)) ...[
        space,
        _OrderInput('Override reason *', line.overrideReasonCtrl, !locked && page._canOverridePrice),
      ],
    ]);
  }
}

class _OrderPriceInfo extends StatelessWidget {
  const _OrderPriceInfo(this.page, this.line, this.locked);
  final _SalesOrderEntryScreenState page;
  final _OrderLineRow line;
  final bool locked;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        space,
        if (line.costLoading)
          const LinearProgressIndicator()
        else
          Wrap(spacing: DocumentUi.lg, runSpacing: DocumentUi.xs, children: [
            DocumentText('Stock · ${line.availableStock.toStringAsFixed(2)}',
                color: muted, size: DocumentUi.label),
            if (page._canViewCostPrice)
              DocumentText('Cost · ${page._amount(line.costPrice)}', color: muted, size: DocumentUi.label),
          ]),
        if (!locked && !line.priceLoading) ...[
          if (line.priceFailed)
            TextButton.icon(
                onPressed: () => page._resolvePrice(line),
                icon: const Icon(Icons.refresh),
                label: const Text('Retry price lookup'))
          else if (page._orderCurrencyCode == null || page._locationId == null)
            const DocumentText('Choose the currency and location to load the price.', color: muted)
          else if (!line.priceResolved && !page._canOverridePrice)
            const DocumentText('No active price. Contact your administrator.', color: DocumentUi.warning)
          else if (page._canOverridePrice && line.priceResolved && !line.overrideEnabled)
            Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                    icon: const Icon(Icons.edit_outlined, size: DocumentUi.smallIcon),
                    onPressed: () => page._onToggleOverride(line),
                    label: const Text('Override price'))),
        ],
      ]);
}

class _OrderTerms extends StatelessWidget {
  const _OrderTerms(this.page, this.edit);
  final _SalesOrderEntryScreenState page;
  final bool edit;
  @override
  Widget build(BuildContext context) {
    final description = page._paymentTerms
        .where((t) => t['id'] == page._paymentTermId)
        .firstOrNull?['description'] as String?;
    return DocumentSection(
        Icons.description_outlined,
        'Order details',
        Padding(
            padding: DocumentUi.inset,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _OrderInput('Customer PO ref', page._customerPoRefCtrl, edit),
              space,
              _OrderFields([
                _OrderChoice('Payment term', page._paymentTermDisplay, edit ? page._chooseTerm : null),
                _OrderChoice('Incoterm', page._incotermDisplay, edit ? page._chooseIncoterm : null),
              ]),
              if (description?.trim().isNotEmpty == true) DocumentText(description!, color: muted),
              space,
              _OrderInput('Remarks', page._remarksCtrl, edit),
              if (page._preparedByName != null) ...[
                space,
                DocumentPair('Prepared by', page._preparedByName!)
              ],
              space,
            ])));
  }
}

class _OrderDelivery extends StatelessWidget {
  const _OrderDelivery(this.page, this.edit);
  final _SalesOrderEntryScreenState page;
  final bool edit;
  @override
  Widget build(BuildContext context) => DocumentSection(
      Icons.local_shipping_outlined,
      'Delivery',
      Padding(
          padding: DocumentUi.inset,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _OrderChoice(
                'Expected delivery',
                page._displayDate(page._expectedDeliveryDate),
                edit
                    ? () => page._pickDate(page._expectedDeliveryDate,
                        (d) => page._updatePhone(() => page._expectedDeliveryDate = d))
                    : null,
                icon: Icons.calendar_today_outlined),
            space,
            _OrderInput('Ship to', page._shipToCtrl, edit),
            space,
            _OrderInput('Bill to', page._billToCtrl, edit),
            space,
            _OrderInput('Delivery instructions', page._deliveryInstructionsCtrl, edit),
            space,
          ])));
}

class _OrderCharges extends StatelessWidget {
  const _OrderCharges(this.page, this.edit);
  final _SalesOrderEntryScreenState page;
  final bool edit;
  @override
  Widget build(BuildContext context) => DocumentSection(
      Icons.add_card_outlined,
      'Additional charges',
      Padding(
          padding: DocumentUi.inset,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final row in page._charges)
              Column(key: ObjectKey(row), children: [
                Row(children: [
                  Expanded(
                      child: _OrderChoice(
                          'Charge', row.chargeName, edit ? () => page._chooseCharge(row) : null)),
                  if (edit)
                    IconButton(
                        tooltip: 'Remove charge',
                        onPressed: () => page._removeCharge(row),
                        icon: const Icon(Icons.close)),
                ]),
                space,
                _OrderInput(row.amountOrPercent == 'PERCENT' ? 'Percent' : 'Amount', row.valueCtrl, edit,
                    numeric: true, changed: (_) => page._updatePhone(() {})),
                space,
                DocumentPair.amount(row.nature == 'DEDUCT' ? 'Deduction' : 'Charge', page._money(row.amount)),
                if (row.taxAmount != 0) DocumentPair.amount('Tax', page._money(row.taxAmount)),
                const Divider(),
              ]),
            if (edit && page._additionalCharges.isNotEmpty)
              TextButton.icon(
                  onPressed: () => page._chooseCharge(),
                  icon: const Icon(Icons.add),
                  label: const Text('Add charge')),
            space,
          ])),
      note: page._charges.isEmpty ? null : page._money(page._chargesTotal));
}

class _OrderFooter extends StatelessWidget {
  const _OrderFooter(this.page, this.edit, this.approve, this.cancel);
  final _SalesOrderEntryScreenState page;
  final bool edit, approve, cancel;
  @override
  Widget build(BuildContext context) => DocumentBottom(Column(mainAxisSize: MainAxisSize.min, children: [
        if (page._busy || page._pricing) const LinearProgressIndicator(),
        Row(children: [
          Expanded(
              child: InkWell(
                  onTap: page._busy ? null : () => page._reviewOrder(),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Row(children: [
                      Flexible(child: DocumentText('Order total', size: DocumentUi.label, color: muted)),
                      Icon(Icons.expand_less, size: DocumentUi.smallIcon, color: muted),
                    ]),
                    FittedBox(
                        fit: BoxFit.scaleDown,
                        child:
                            DocumentText(page._money(page._grandTotal), size: DocumentUi.price, bold: true)),
                  ]))),
          if (!page._isNew) page._buildPrintButton(),
          if (cancel)
            IconButton(
                tooltip: 'Cancel order',
                onPressed: page._busy ? null : () => page._runOrderAction(page._cancel),
                icon: const Icon(Icons.cancel_outlined, color: DocumentUi.warning)),
          if (edit && !approve) ...[
            gap,
            Expanded(
                child: DocumentAction('Save Draft', page._busy || page._pricing ? null : page._savePhone,
                    key: const Key('save_order'), icon: Icons.save_outlined, bright: true))
          ],
        ]),
        if (approve) ...[
          const SizedBox(height: DocumentUi.sm),
          Row(children: [
            if (edit) ...[
              Expanded(
                  child: DocumentAction('Save Draft', page._busy || page._pricing ? null : page._savePhone,
                      key: const Key('save_order'), icon: Icons.save_outlined)),
              gap
            ],
            Expanded(
                child: DocumentAction(
                    'Approve', page._busy || page._pricing ? null : () => page._runOrderAction(page._approve),
                    bright: true, icon: Icons.check)),
          ]),
        ],
      ]));
}

class _OrderReview extends StatelessWidget {
  const _OrderReview(this.page, this.approve);
  final _SalesOrderEntryScreenState page;
  final bool approve;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (approve) ...[
          const DocumentNote('Approval locks this order for editing. Check the details before continuing.'),
          space
        ],
        if (!page._isNew) DocumentPair('Order', page._orderNo!),
        if (page._isAgainstQuotation) DocumentPair('Quotation', page._sourceQuotationNo ?? '—'),
        DocumentPair('Customer', page._customerDisplay),
        DocumentPair('Location', page._locationName()),
        const Divider(),
        for (final line in page._lines)
          if (line.qtyPack > 0 || line.qtyLoose > 0) ...[
            DocumentAmountRow(
                DocumentText(
                    '${line.qtyPackCtrl.text} ${page._isAgainstQuotation && line.uomConversionFactor != 1 ? 'base units' : line.uomLabel ?? ''}${line.qtyLoose > 0 ? ' + ${line.qtyLoose} loose' : ''} × ${line.productDisplay}'),
                page._money(line.finalAmount)),
            space,
          ],
        DocumentPanel(
            Column(children: [
              DocumentPair.amount('Subtotal', page._money(page._grossTotal)),
              DocumentPair.amount('Discount', page._money(-page._discountTotal)),
              DocumentPair.amount('Tax', page._money(page._itemTaxTotal + page._chargeTaxTotal)),
              DocumentPair.amount('Charges', page._money(page._chargesTotal)),
              const Divider(),
              DocumentAmountRow(const DocumentText('Order total', bold: true), page._money(page._grandTotal)),
            ]),
            color: DocumentUi.soft),
        space,
        if (approve) DocumentAction('Approve order', () => Navigator.pop(context, true), icon: Icons.check),
        TextButton(
            onPressed: () => Navigator.pop(context, false), child: Text(approve ? 'Back to order' : 'Done')),
      ]);
}

class _OrderCancel extends StatefulWidget {
  const _OrderCancel(this.orderNo);
  final String orderNo;
  @override
  State<_OrderCancel> createState() => _OrderCancelState();
}

class _OrderCancelState extends State<_OrderCancel> {
  String reason = '';
  bool invalid = false;

  void _confirm() {
    if (reason.trim().isEmpty) {
      setState(() => invalid = true);
      return;
    }
    Navigator.pop(context, reason.trim());
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        DocumentText('Cancel order ${widget.orderNo}?'),
        space,
        TextFormField(
            maxLines: 2,
            textInputAction: TextInputAction.done,
            onChanged: (text) {
              reason = text;
              if (invalid) setState(() => invalid = false);
            },
            decoration: InputDecoration(
                labelText: 'Reason',
                border: DocumentUi.input,
                errorText: invalid ? 'Enter a cancellation reason.' : null)),
        space,
        DocumentAction('Cancel order', _confirm),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Keep order')),
      ]);
}
