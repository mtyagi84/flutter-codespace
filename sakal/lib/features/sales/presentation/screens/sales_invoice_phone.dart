part of 'sales_invoice_entry_screen.dart';

// The phone views share the ERP controllers, document state and repository.
extension _PhoneInvoiceActions on _SalesInvoiceEntryScreenState {
  DocumentPicker<Map<String, dynamic>> _sourcePicker(
      List<Map<String, dynamic>> rows,
      {required bool quotation}) {
    return DocumentPicker(
      title: quotation ? 'Select a Sales Quotation' : 'Select a Sales Order',
      rows: rows,
      label: (row) => "${row[quotation ? 'quotation_no' : 'order_no']}",
      detail: (row) {
        final customer = row['customer'] as Map<String, dynamic>?;
        final party = quotation && row['customer_type'] == 'PROSPECT'
            ? "${row['party_name'] ?? ''} (Prospect)"
            : customer?['account_name'] ?? '';
        return "$party · ${row['status']} · Grand Total ${row['grand_total']}";
      },
    );
  }

  String get _ccy => _invoiceCurrencyCode ?? '—';
  String get _sourceLabel => _sourceOrderNo ?? _sourceQuotationNo ?? 'Direct';
  bool get _cash => _saleType == 'CASH';
  bool get _waitingForCustomer => !_cash && _customerId == null;
  String get _customerLabel => _cash && _partyNameCtrl.text.trim().isNotEmpty
      ? _partyNameCtrl.text.trim()
      : _customerDisplay;
  String get _format =>
      ref.read(sessionProvider)?.numberFormat ?? 'INTERNATIONAL';
  String _amount(num value, [String? currency]) =>
      '${currency ?? _ccy} ${AppNumberFormat.amount(value, _format)}';
  String _lineAmount(_InvoiceLineRow line) => _amount(
      line.finalAmount, _isSplitLine(line) ? line.forcedCurrencyCode : null);
  double _input(TextEditingController field) =>
      double.tryParse(field.text) ?? 0;
  bool get _hasPayment => [
        _collectedBaseCtrl,
        _collectedLocalCtrl,
        _collectedBankCtrl
      ].any((c) => _input(c) != 0);
  String _units(_InvoiceLineRow row) {
    final loose = _input(row.qtyLooseCtrl);
    final pack = row.qtyPackCtrl.text;
    final unit = row.uomLabel ?? '';
    return loose == 0 ? '$pack $unit'.trim() : '$pack $unit + $loose loose';
  }

  Future<void> _loadPhoneShortcuts(
      SalesInvoiceRepository ds, UserSession session) async {
    try {
      final products = await ds.getProductsForPicker(
          clientId: session.clientId, companyId: session.companyId);
      if (!mounted) return;
      _shortcuts = products;
      _refreshPhone();
    } catch (_) {
      // Optional shortcuts must never prevent normal search or invoice entry.
    }
  }

  Future<void> _runSelection(Future<void> Function() task) async {
    if (!mounted) return;
    if (!Responsive.isMobile(context)) return task();
    if (_phoneBusy || _saving || _reviewing) return;
    _phoneBusy = true;
    _refreshPhone();
    try {
      await task();
    } catch (e) {
      if (mounted) {
        _showSnack(ErrorPresenter.format(e, action: 'update this invoice'),
            color: AppColors.negative);
      }
    } finally {
      _phoneBusy = false;
      _refreshPhone();
    }
  }

  Future<void> _selectSaleType(String next) async {
    if (_saleType == next || _isAgainstSource || !_isNew) return;
    if (_hasPayment) {
      _showSnack('Clear the collection before changing sale type.',
          color: AppColors.negative);
      return;
    }
    await _runSelection(() async {
      _saleType = next;
      _customerId = null;
      _customerDisplay = '';
      if (_cash) {
        final ds = ref.read(salesInvoiceRepositoryProvider);
        final session = ref.read(sessionProvider)!;
        await _applyCashCustomer(ds);
        for (final row in _lines.where((r) => r.productId != null)) {
          if (!mounted) return;
          await _resolvePrice(row, ds, session);
        }
      }
    });
    if (mounted && !_cash) _customerFocusNode.requestFocus();
  }

  Future<void> _selectSource(bool offline) async {
    final mode = await drawer<String>(
        context,
        'Invoice source',
        (c) => Column(mainAxisSize: MainAxisSize.min, children: [
              DocumentChoice(Icons.shopping_bag_outlined, 'Direct',
                  () => Navigator.pop(c, 'DIRECT')),
              if (!offline) ...[
                DocumentChoice(
                    Icons.request_quote_outlined,
                    'Against quotation',
                    () => Navigator.pop(c, 'AGAINST_QUOTATION')),
                DocumentChoice(Icons.receipt_long_outlined, 'Against order',
                    () => Navigator.pop(c, 'AGAINST_ORDER')),
              ] else
                const DocumentNote('Linked sales require an online session.'),
            ]));
    if (!mounted || mode == null) return;
    if (mode == _invoiceMode && !_isAgainstSource) return;
    await _runSelection(() =>
        mode == _invoiceMode ? _reselectSource() : _onModeSegmentChanged(mode));
  }

  Future<void> _findProduct(
      {bool barcode = false, _InvoiceLineRow? replace}) async {
    if (_isAgainstSource ||
        _status != 'DRAFT' ||
        _phoneBusy ||
        _saving ||
        _reviewing) {
      return;
    }
    final session = ref.read(sessionProvider)!;
    final ds = ref.read(salesInvoiceRepositoryProvider);
    bool currentCompany() {
      if (!mounted) return false;
      final active = ref.read(sessionProvider);
      return session.companyId == active?.companyId &&
          session.clientId == active?.clientId;
    }

    final choice = await MobileProductPicker(
      lookup: ProductLookup(
          barcodes: session.enableBarcode,
          partNumbers: session.enablePartNumber),
      startCamera: barcode,
      load: (query, options) => ds.getProductsForPicker(
          clientId: session.clientId,
          companyId: session.companyId,
          search: query,
          lookup: options),
      addWhileScanning: replace == null
          ? (product) async =>
              currentCompany() && await _addPhoneProduct(product)
          : null,
    ).open(context);
    if (choice != null && currentCompany()) {
      await _addPhoneProduct(choice, replace: replace);
    }
  }

  Future<bool> _addPhoneProduct(ProductRow choice,
      {_InvoiceLineRow? replace}) async {
    var added = false;
    await _runSelection(() async {
      if (_isAgainstSource ||
          _status != 'DRAFT' ||
          _waitingForCustomer ||
          (_cash && _cashSetupMissing) ||
          (replace != null && !_lines.contains(replace))) {
        return;
      }
      if (replace == null) {
        final existing = _lines
            .where((r) =>
                r.productId == choice['id'] &&
                r.matchedBarcode == choice['matched_barcode'] &&
                r.uomId ==
                    (choice['matched_uom_id'] ?? choice['base_uom_id']) &&
                r.uomConversionFactor ==
                    (choice['matched_uom_conversion_factor'] ?? 1) &&
                !r.isBatchTracked &&
                !r.isSerialTracked &&
                r.priceSource == 'PRICE_MASTER' &&
                _input(r.discountPctCtrl) == 0 &&
                _input(r.qtyLooseCtrl) == 0)
            .firstOrNull;
        if (existing != null) {
          _stepPhone(existing, 1);
          added = true;
          return;
        }
      }
      if (replace == null && !_lines.any((r) => r.productId == null)) {
        _addLine();
      }
      final row = replace ?? _lines.firstWhere((r) => r.productId == null);
      await _onProductSelected(row, choice);
      if (!mounted || row.productId != choice['id']) return;
      if (_input(row.discountPctCtrl) > 0) {
        await _onDiscountChanged(row, row.discountPctCtrl.text);
      }
      added = true;
    });
    return added;
  }

  void _stepPhone(_InvoiceLineRow row, int delta) {
    final qty = _input(row.qtyPackCtrl) + delta;
    if (qty < 0 || (qty == 0 && _input(row.qtyLooseCtrl) == 0)) return;
    row.qtyPackCtrl.text =
        qty == qty.truncateToDouble() ? qty.toInt().toString() : qty.toString();
    _onLineQtyChanged(row);
  }

  String get _phoneContext => [
        _locationName,
        _displayDate(_fmtDate(_invoiceDate))
      ].where((s) => s.isNotEmpty).join(' · ');
  String get _phoneDetails => [
        if (_cash) 'Walk-in customer',
        if (_salesPersonDisplay.isNotEmpty) _salesPersonDisplay,
        if (_discountTotal > 0) 'Discount ${_amount(_discountTotal)}',
        if (_remarksCtrl.text.isNotEmpty) 'Remarks',
      ].join(' · ');

  _InvoiceLineRow? _problemItem(String message) {
    final rows = _lines.where((r) => r.productId != null).toList();
    final line =
        RegExp(r'\bline\s+(\d+)\b', caseSensitive: false).firstMatch(message);
    final index = int.tryParse(line?.group(1) ?? '') ?? 0;
    if (index > 0 && index <= rows.length && !_hasSplit) {
      final candidate = rows[index - 1];
      final match = RegExp(r'\[[^\]]+\]').firstMatch(message)?.group(0);
      if (match == null || candidate.productDisplay.startsWith(match)) {
        return candidate;
      }
    }
    final named = rows.where((row) =>
        row.productDisplay.isNotEmpty && message.contains(row.productDisplay));
    return named.length == 1 ? named.first : null;
  }

  Future<void> _phoneProblem(String message,
      {String title = 'Check invoice'}) async {
    if (!mounted || _phoneAlertOpen) return;
    final target = _problemItem(message);
    _phoneAlertOpen = true;
    FocusManager.instance.primaryFocus?.unfocus();
    try {
      final jump = await showDialog<bool>(
          context: context,
          builder: (_) => DocumentProblemDialog(
              title: title, message: message, hasItem: target != null));
      if (!mounted || jump != true || target == null) return;
      final anchor = target.phoneAnchor.currentContext;
      if (anchor != null && anchor.mounted) {
        await Scrollable.ensureVisible(anchor,
            alignment: 0.15,
            duration: DocumentUi.transition,
            curve: Curves.easeOutCubic);
      }
    } finally {
      _phoneAlertOpen = false;
    }
  }

  Future<void> _currencyInfo() async {
    await drawer<void>(
        context,
        'Invoice currency',
        (c) => Column(mainAxisSize: MainAxisSize.min, children: [
              DocumentPair('Shop', _locationName),
              DocumentPair('Date', _displayDate(_fmtDate(_invoiceDate))),
              DocumentPair(
                  'Currency', _waitingForCustomer ? 'Choose customer' : _ccy),
              DocumentNote(_isAgainstSource
                  ? 'Inherited from $_sourceLabel.'
                  : _cash
                      ? 'Cash uses the location currency.'
                      : 'The customer account determines the currency.'),
              if (!_waitingForCustomer) ...[
                if (_ccy != _baseCurrency)
                  DocumentPair('Rate to $_baseCurrency', _rateToBaseCtrl.text),
                if (_ccy != _localCurrency)
                  DocumentPair(
                      'Rate to $_localCurrency', _rateToLocalCtrl.text),
              ]
            ]));
  }

  Future<bool> _reviewPhoneInvoice() async {
    final offline = ref.read(sessionProvider)?.offlineMode ?? false;
    final lines = _lines.where((r) => r.productId != null).toList();
    final summary = _buildTotalsCard();
    final bank =
        _bankAccounts.where((a) => a['id'] == _bankAccountId).firstOrNull;
    final confirmed = await drawer<bool>(
        context,
        'Review invoice',
        (c) => Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DocumentNote(offline
                      ? 'This will queue a draft for synchronization.'
                      : 'Check the customer, quantities and collection before saving.'),
                  DocumentPair(
                      _cash ? 'Cash sale' : 'Credit sale', _customerLabel),
                  DocumentPair('Location', _locationName),
                  DocumentPair(
                      _displayDate(_fmtDate(_invoiceDate)), _sourceLabel),
                  if (_remarksCtrl.text.trim().isNotEmpty)
                    DocumentPair('Remarks', _remarksCtrl.text),
                  const Divider(),
                  for (final row in lines)
                    DocumentPair.amount(
                        '${_units(row)} × ${row.productDisplay}',
                        _lineAmount(row)),
                  if (_hasSplit) _buildSplitBanner(),
                  summary,
                  if (_collectCash) ...[
                    if (!_hasPayment)
                      const DocumentPair('Collection', 'Deferred'),
                    if (_input(_collectedLocalCtrl) > 0)
                      DocumentPair.amount('Local cash',
                          _amount(_input(_collectedLocalCtrl), _localCurrency)),
                    if (_input(_collectedBaseCtrl) > 0)
                      DocumentPair.amount('Base cash',
                          _amount(_input(_collectedBaseCtrl), _baseCurrency)),
                    if (_input(_collectedBankCtrl) > 0) ...[
                      DocumentPair.amount(
                          bank?['bank_name'] as String? ?? 'Bank',
                          _amount(_input(_collectedBankCtrl),
                              _bankCurrency(_bankAccountId))),
                      DocumentPair('Reference', _bankReferenceCtrl.text),
                    ]
                  ],
                  space,
                  DocumentAction(offline ? 'Confirm & queue' : 'Confirm & save',
                      () => Navigator.pop(c, true),
                      key: const Key('confirm_invoice'), icon: Icons.check),
                  TextButton(
                      onPressed: () => Navigator.pop(c, false),
                      child: const Text('Back to editing')),
                ]));
    return mounted &&
        confirmed == true &&
        _status == 'DRAFT' &&
        (_isNew ? canAdd : canEdit) &&
        (ref.read(sessionProvider)?.offlineMode ?? false) == offline;
  }
}

class _PhoneInvoice extends StatelessWidget {
  const _PhoneInvoice(
      {required this.onKey,
      required this.busy,
      required this.sale,
      required this.lines,
      required this.sections,
      required this.footer});

  factory _PhoneInvoice.fromInvoice(_SalesInvoiceEntryScreenState invoice,
      {required bool locked,
      required bool canSave,
      required bool showCancel,
      required bool offline,
      required bool showLoose,
      required bool showBarcode}) {
    final direct = !locked && !invoice._isAgainstSource;
    final problem = invoice._actionError;
    final failedLine = problem == null ? null : invoice._problemItem(problem);
    return _PhoneInvoice(
        onKey: invoice._handleSaveShortcut,
        busy: invoice._phoneBusy || invoice._saving || invoice._cancelling,
        sale: _SaleSetup.fromInvoice(invoice,
            locked: locked,
            showCancel: showCancel,
            direct: direct,
            offline: offline,
            showBarcode: showBarcode),
        lines: [
          for (final (index, row) in invoice._lines.indexed)
            if (row.productId != null && invoice._isAgainstSource)
              DocumentPanel(
                  invoice._buildLineTile(row, index, locked, showLoose,
                      showBarcode, true, invoice._showOverrideReasonColumn),
                  key: row.phoneAnchor,
                  padding: EdgeInsets.zero)
            else if (row.productId != null)
              _InvoiceItem.fromRow(invoice, row,
                  fields: invoice._buildLineTile(row, index, locked, showLoose,
                      showBarcode, true, invoice._showOverrideReasonColumn),
                  editable: direct,
                  issue: failedLine == row)
        ],
        sections: [
          if (invoice._hasSplit) invoice._buildSplitBanner(),
          DocumentSection(Icons.tune, 'Details',
              invoice._buildHeaderCard(locked, true, offline),
              note: invoice._phoneDetails),
          if (invoice._isAgainstSource)
            invoice._buildChargesCard(locked, true)
          else
            DocumentSection(Icons.add_card, 'Charges',
                invoice._buildChargesCard(locked, true),
                note: invoice._charges.isEmpty
                    ? null
                    : invoice._amount(invoice._chargesTotal)),
          if (invoice._collectCash)
            DocumentSection(Icons.account_balance_wallet_outlined, 'Collection',
                invoice._buildPaymentCard(locked, true),
                note: invoice._hasPayment ? 'Payment entered' : 'Deferred'),
          if (!canSave)
            DocumentSection(Icons.receipt_long_outlined, 'Invoice totals',
                invoice._buildTotalsCard()),
          if (invoice._status == 'APPROVED')
            invoice._buildPostedVoucherSection()
        ],
        footer: _InvoiceFooter(
            amount: invoice._waitingForCustomer
                ? '—'
                : invoice._amount(invoice._grandTotal),
            extraAmount: invoice._hasSplit
                ? invoice._amount(
                    invoice._splitGrand, invoice._splitCurrencyCode)
                : null,
            info: invoice._currencyInfo,
            review: canSave ? invoice._handleSaveTap : null,
            printButton:
                invoice._invoiceNo == null ? null : invoice._buildPrintButton(),
            problem:
                problem == null ? null : () => invoice._phoneProblem(problem)));
  }
  final KeyEventResult Function(FocusNode, KeyEvent) onKey;
  final bool busy;
  final Widget sale;
  final _InvoiceFooter footer;
  final List<Widget> lines, sections;
  @override
  Widget build(BuildContext context) => Focus(
        autofocus: true,
        onKeyEvent: onKey,
        child: AbsorbPointer(
          absorbing: busy,
          child: SafeArea(
            top: false,
            bottom: false,
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (busy) const LinearProgressIndicator(color: green),
                  Expanded(
                      child: _InvoiceLayout(
                    footer: footer,
                    body: SingleChildScrollView(
                        key: const Key('invoice_body'),
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: DocumentUi.inset.copyWith(
                            top: DocumentUi.md, bottom: DocumentUi.xl),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              sale,
                              if (lines.isNotEmpty) ...[
                                space,
                                Semantics(
                                    header: true,
                                    child: DocumentText(
                                        'Items · ${lines.length}',
                                        bold: true)),
                                for (final line in lines) ...[
                                  const SizedBox(height: DocumentUi.sm),
                                  line
                                ],
                              ],
                              for (final item in sections) ...[space, item],
                            ])),
                  )),
                ]),
          ),
        ),
      );
}

/// Reserve a separate column for actions on shallow phone viewports. The
/// scrolling item list cannot receive touches in this column, even in a gap.
class _InvoiceLayout extends StatelessWidget {
  const _InvoiceLayout({required this.body, required this.footer});
  final Widget body;
  final _InvoiceFooter footer;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final side =
            MediaQuery.sizeOf(context).height < DocumentUi.compactHeight &&
                box.maxWidth >=
                    DocumentUi.minInvoiceWidth + DocumentUi.reviewPanelWidth;
        return Flex(
          direction: side ? Axis.horizontal : Axis.vertical,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: body),
            if (MediaQuery.viewInsetsOf(context).bottom == 0)
              if (side) _LandscapeActions(footer) else footer,
          ],
        );
      });
}

class _SaleSetup extends StatelessWidget {
  const _SaleSetup(
      {required this.status,
      required this.mode,
      required this.customer,
      required this.source,
      required this.problem,
      required this.products});

  factory _SaleSetup.fromInvoice(_SalesInvoiceEntryScreenState invoice,
      {required bool locked,
      required bool showCancel,
      required bool direct,
      required bool offline,
      required bool showBarcode}) {
    final needsSetup = invoice._cash && invoice._cashSetupMissing;
    final active = direct && !invoice._waitingForCustomer && !needsSetup;
    final source = invoice._sourceOrderNo != null
        ? 'Order'
        : invoice._sourceQuotationNo != null
            ? 'Quotation'
            : 'Direct';
    return _SaleSetup(
        status: invoice._isNew
            ? null
            : Wrap(
                spacing: DocumentUi.sm,
                runSpacing: DocumentUi.sm,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                    DocumentBadge(invoice._status,
                        fg: invoice._statusColor(invoice._status),
                        bg: Colors.white),
                    if (invoice._deliveryStatus != null)
                      invoice._deliveryStatusBadge()!,
                    PendingSyncBadge(
                        documentType: 'SALES_INVOICE',
                        documentId: invoice._invoiceNo!),
                    if (showCancel)
                      TextButton(
                          onPressed: invoice._cancel,
                          child: const Text('Cancel invoice'))
                  ]),
        mode: _SaleMode(
            cash: invoice._cash,
            source: source,
            onType: direct && invoice._isNew ? invoice._selectSaleType : null,
            onSource: invoice._isNew && !locked
                ? () => invoice._selectSource(offline)
                : null),
        source: invoice._isAgainstSource ? invoice._sourceLabel : null,
        customer: !invoice._cash && direct
            ? invoice._customerField(locked)
            : _CustomerSummary(invoice._customerLabel.isEmpty
                ? 'Cash customer'
                : invoice._customerLabel),
        problem: needsSetup
            ? 'Quick Invoice Setup is required for cash sales.'
            : invoice._waitingForCustomer
                ? 'Select a credit customer to see prices in the account currency.'
                : null,
        products: !active
            ? null
            : _AddProducts(
                products: offline ? const [] : invoice._shortcuts,
                onFind: invoice._findProduct,
                onAdd: invoice._addPhoneProduct,
                onScan: showBarcode
                    ? () => invoice._findProduct(barcode: true)
                    : null));
  }
  final Widget? status, products;
  final Widget mode, customer;
  final String? source, problem;
  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (status != null) ...[status!, space],
        mode,
        if (source != null) ...[
          space,
          DocumentText('From $source', bold: true, lines: 2)
        ],
        space,
        customer,
        if (problem != null) ...[space, DocumentNote(problem!)],
        if (products != null) ...[space, products!]
      ]);
}

class _SaleMode extends StatelessWidget {
  const _SaleMode(
      {required this.cash,
      required this.source,
      required this.onType,
      required this.onSource});
  final bool cash;
  final String source;
  final ValueChanged<String>? onType;
  final VoidCallback? onSource;
  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(
            flex: 2,
            child: DocumentPanel(
                Row(children: [
                  _SaleChoice('Cash', cash,
                      onType == null ? null : () => onType!('CASH')),
                  _SaleChoice('Credit', !cash,
                      onType == null ? null : () => onType!('CREDIT')),
                ]),
                color: DocumentUi.soft,
                outline: false,
                padding: const EdgeInsets.all(DocumentUi.xs))),
        gap,
        Expanded(
            child: DocumentPanel(
                ConstrainedBox(
                    constraints: const BoxConstraints(
                        minHeight: DocumentUi.target + DocumentUi.sm),
                    child: Row(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Flexible(
                              child:
                                  DocumentText(source, bold: true, lines: 1)),
                          Icon(
                              onSource == null
                                  ? Icons.lock_outline
                                  : Icons.expand_more,
                              size: DocumentUi.smallIcon,
                              color: muted)
                        ])),
                padding: const EdgeInsets.symmetric(horizontal: DocumentUi.sm),
                radius: DocumentUi.fieldRadius,
                tap: onSource))
      ]);
}

class _SaleChoice extends StatelessWidget {
  const _SaleChoice(this.label, this.selected, this.tap);
  final String label;
  final bool selected;
  final VoidCallback? tap;
  @override
  Widget build(BuildContext context) => Expanded(
      child: Semantics(
          selected: selected,
          button: true,
          child: AnimatedContainer(
              duration: DocumentUi.transition,
              decoration: ShapeDecoration(
                  color: selected ? Colors.white : Colors.transparent,
                  shape: DocumentUi.fieldShape),
              child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                      onTap: tap,
                      customBorder: DocumentUi.fieldShape,
                      child: ConstrainedBox(
                          constraints: const BoxConstraints(
                              minHeight: DocumentUi.target),
                          child: Center(
                              child: DocumentText(label,
                                  color: selected ? green : muted,
                                  bold: true,
                                  lines: 1))))))));
}

class _CustomerSummary extends StatelessWidget {
  const _CustomerSummary(this.name);
  final String name;
  @override
  Widget build(BuildContext context) => DocumentPanel(
      Row(children: [
        const DocumentMark(Icons.person_outline, side: 32),
        gap,
        Expanded(child: DocumentText(name, bold: true, lines: 2))
      ]),
      padding: const EdgeInsets.all(DocumentUi.sm));
}

class _AddProducts extends StatelessWidget {
  const _AddProducts(
      {required this.products,
      required this.onFind,
      required this.onScan,
      required this.onAdd});
  final List<Map<String, dynamic>> products;
  final VoidCallback onFind;
  final VoidCallback? onScan;
  final ValueChanged<Map<String, dynamic>> onAdd;
  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
              child: Semantics(
                  button: true,
                  child: DocumentPanel(
                      const Row(children: [
                        Icon(Icons.search, color: green),
                        gap,
                        Expanded(
                            child: DocumentText('Find or add product',
                                color: green, bold: true, lines: 2)),
                        Icon(Icons.add_circle_outline,
                            color: green, size: DocumentUi.icon),
                      ]),
                      tap: onFind,
                      radius: DocumentUi.fieldRadius))),
          if (onScan != null) ...[
            gap,
            IconButton.filled(
                tooltip: 'Scan barcode',
                onPressed: onScan,
                style: IconButton.styleFrom(
                    backgroundColor: mint,
                    foregroundColor: green,
                    minimumSize: const Size.square(DocumentUi.target),
                    shape: DocumentUi.fieldShape),
                icon: const Icon(Icons.qr_code_scanner))
          ]
        ]),
        if (products.isNotEmpty) ...[
          const SizedBox(height: DocumentUi.sm),
          _ProductRail(products: products, onAdd: onAdd)
        ]
      ]);
}

class _ProductRail extends StatelessWidget {
  const _ProductRail({required this.products, required this.onAdd});
  final List<Map<String, dynamic>> products;
  final ValueChanged<Map<String, dynamic>> onAdd;
  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final height = scaler.scale(DocumentUi.body) * 2.8 +
        scaler.scale(DocumentUi.label) * 1.4 +
        DocumentUi.lg * 2;
    return SizedBox(
        height: height,
        child: LayoutBuilder(builder: (context, limits) {
          // Leave the next product partially visible as a swipe cue.
          final width = products.length == 1
              ? limits.maxWidth
              : ((limits.maxWidth - DocumentUi.lg) /
                      (products.length == 2 ? 2 : 2.16))
                  .clamp(144.0, 208.0);
          return ListView.separated(
              key: const Key('product_rail'),
              scrollDirection: Axis.horizontal,
              primary: false,
              itemCount: products.length,
              separatorBuilder: (_, __) => gap,
              itemBuilder: (_, i) => SizedBox(
                  width: width,
                  child: _ProductShortcut(
                      product: products[i],
                      index: i,
                      onTap: () => onAdd(products[i]))));
        }));
  }
}

class _ProductShortcut extends StatelessWidget {
  const _ProductShortcut(
      {required this.product, required this.index, required this.onTap});
  final Map<String, dynamic> product;
  final int index;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final name = product['product_name'] as String? ?? '';
    final detail = [product['product_code'], product['uom']?['description']]
        .whereType<String>()
        .where((s) => s.isNotEmpty)
        .join(' · ');
    return Semantics(
        button: true,
        child: DocumentPanel(
            Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(child: DocumentText(name, bold: true, lines: 2)),
                    const SizedBox(width: DocumentUi.xs),
                    const Icon(Icons.add, color: green, size: DocumentUi.icon)
                  ]),
                  DocumentText(detail,
                      size: DocumentUi.label, color: muted, lines: 1)
                ]),
            outline: false,
            color: DocumentUi.quickTints[index % DocumentUi.quickTints.length],
            tap: onTap,
            radius: DocumentUi.fieldRadius));
  }
}

class _InvoiceItem extends StatelessWidget {
  const _InvoiceItem(
      {super.key,
      required this.name,
      required this.amount,
      required this.detail,
      required this.warning,
      required this.fields,
      required this.remove,
      required this.stepper,
      required this.issue});

  factory _InvoiceItem.fromRow(
      _SalesInvoiceEntryScreenState invoice, _InvoiceLineRow row,
      {required Widget fields, required bool editable, required bool issue}) {
    final qty = invoice._input(row.qtyPackCtrl);
    final rate = AppNumberFormat.rate(invoice._input(row.rateCtrl),
        decimalPlaces: invoice._rateDecimalPlaces,
        numberFormatStyle: invoice._format);
    final warning = editable &&
        (!row.priceResolved || invoice._batchSerialError(row) != null);
    return _InvoiceItem(
        key: row.phoneAnchor,
        fields: fields,
        warning: warning,
        issue: issue,
        name: clean(row.productDisplay),
        amount: invoice._lineAmount(row),
        detail: [
          invoice._units(row),
          '× $rate',
          if (invoice._input(row.discountPctCtrl) > 0)
            '${row.discountPctCtrl.text}% off'
        ].join(' '),
        remove: editable ? () => invoice._removeLine(row) : null,
        stepper: !editable
            ? null
            : _QuantityStepper(
                quantity: qty == qty.truncateToDouble()
                    ? qty.toInt().toString()
                    : qty.toString(),
                decrease:
                    qty > 1 || qty == 1 && invoice._input(row.qtyLooseCtrl) > 0
                        ? () => invoice._stepPhone(row, -1)
                        : null,
                increase: () => invoice._stepPhone(row, 1)));
  }
  final String name, amount, detail;
  final bool warning, issue;
  final Widget fields;
  final Widget? stepper;
  final VoidCallback? remove;
  @override
  Widget build(BuildContext context) {
    final locked = remove == null;
    final label = warning
        ? 'Check price or allocation'
        : locked
            ? 'Item details'
            : 'Edit item';
    final alert = warning || issue;
    return DocumentPanel(
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
              padding: const EdgeInsets.only(
                  left: DocumentUi.md, right: DocumentUi.xs),
              child: Row(children: [
                Expanded(
                    child: Tooltip(
                        message: name,
                        child: DocumentText(name,
                            bold: true, lines: 3, size: DocumentUi.title))),
                if (!locked)
                  IconButton(
                      tooltip: 'Remove item',
                      onPressed: remove,
                      icon: const Icon(Icons.close,
                          size: DocumentUi.icon, color: muted)),
              ])),
          Padding(
              padding: const EdgeInsets.fromLTRB(
                  DocumentUi.md, DocumentUi.xs, DocumentUi.md, DocumentUi.sm),
              child: DocumentAmountRow(
                  DocumentText(detail, color: muted, size: DocumentUi.label),
                  amount,
                  color: green,
                  size: DocumentUi.title)),
          const Divider(height: 1, color: border),
          Theme(
              data:
                  Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: DocumentExpansionTile(
                  title: Row(children: [
                    if (alert) ...[
                      const Icon(Icons.error_outline,
                          color: DocumentUi.warning,
                          size: DocumentUi.smallIcon),
                      gap
                    ],
                    Flexible(
                        child: DocumentText(label,
                            bold: true,
                            lines: 3,
                            color: alert ? DocumentUi.warning : green)),
                  ]),
                  trailing: stepper,
                  children: [fields])),
        ]),
        padding: const EdgeInsets.only(top: DocumentUi.sm));
  }
}

class _QuantityStepper extends StatelessWidget {
  const _QuantityStepper(
      {required this.quantity, required this.decrease, required this.increase});
  final String quantity;
  final VoidCallback? decrease;
  final VoidCallback increase;
  @override
  Widget build(BuildContext context) => DocumentPanel(
      Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
            tooltip: 'Decrease quantity',
            onPressed: decrease,
            icon: const Icon(Icons.remove, size: DocumentUi.smallIcon)),
        ConstrainedBox(
            constraints: const BoxConstraints(
                maxWidth: DocumentUi.target, minWidth: DocumentUi.lg),
            child: DocumentText(quantity,
                bold: true, align: TextAlign.center, lines: 1)),
        IconButton(
            tooltip: 'Increase quantity',
            onPressed: increase,
            icon: const Icon(Icons.add, size: DocumentUi.smallIcon)),
      ]),
      padding: EdgeInsets.zero,
      color: mint,
      outline: false,
      radius: DocumentUi.fieldRadius);
}

class _PhoneLineFields extends StatelessWidget {
  const _PhoneLineFields(
      {required this.product,
      required this.scan,
      required this.numbers,
      required this.reason,
      required this.extra,
      required this.add});
  final Widget product;
  final List<Widget> numbers;
  final Widget? scan, reason, extra, add;
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.all(DocumentUi.md),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        product,
        if (scan != null) ...[space, scan!],
        space,
        LayoutBuilder(builder: (context, box) {
          final min = MediaQuery.textScalerOf(context).scale(DocumentUi.body) /
              DocumentUi.body *
              DocumentUi.minField;
          final count = box.maxWidth >= 2 * min + DocumentUi.md ? 2 : 1;
          return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (int i = 0; i < numbers.length; i += count) ...[
                  if (i != 0) space,
                  if (count == 2 && i + 1 < numbers.length)
                    Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: numbers[i]),
                          const SizedBox(width: DocumentUi.md),
                          Expanded(child: numbers[i + 1])
                        ])
                  else
                    numbers[i]
                ]
              ]);
        }),
        if (reason != null) ...[space, reason!],
        if (extra != null) ...[space, extra!],
        if (add != null) ...[
          const SizedBox(height: DocumentUi.xs),
          Align(alignment: Alignment.centerLeft, child: add!)
        ],
      ]));
}

class _InvoiceFooter extends StatelessWidget {
  const _InvoiceFooter(
      {required this.amount,
      required this.extraAmount,
      required this.info,
      required this.review,
      required this.printButton,
      required this.problem});
  final String amount;
  final String? extraAmount;
  final VoidCallback info;
  final VoidCallback? review, problem;
  final Widget? printButton;
  @override
  Widget build(BuildContext context) => DocumentBottom(Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (problem != null) _LastIssue(problem!),
            OverflowBar(
                alignment: MainAxisAlignment.spaceBetween,
                overflowAlignment: OverflowBarAlignment.end,
                spacing: DocumentUi.sm,
                overflowSpacing: DocumentUi.xs,
                children: [
                  _LiveTotal(
                      amount: amount, extraAmount: extraAmount, info: info),
                  if (review != null || printButton != null)
                    Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (review != null)
                            DocumentAction('Review', review,
                                key: const Key('review_invoice'),
                                icon: Icons.arrow_forward,
                                bright: true),
                          if (printButton != null) printButton!,
                        ])
                ])
          ]));
}

class _LandscapeActions extends StatelessWidget {
  const _LandscapeActions(this.footer);
  final _InvoiceFooter footer;

  @override
  Widget build(BuildContext context) => MediaQuery.fromView(
        view: View.of(context),
        child: Builder(builder: (context) {
          if (MediaQuery.viewInsetsOf(context).bottom > 0) {
            return const SizedBox.shrink();
          }
          return Container(
            key: const Key('landscape_actions'),
            width: DocumentUi.reviewPanelWidth,
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(left: BorderSide(color: border)),
            ),
            child: SafeArea(
                top: false,
                left: false,
                right: false,
                child: Center(
                    child: SingleChildScrollView(
                  primary: false,
                  padding: const EdgeInsets.all(DocumentUi.lg),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _LiveTotal(
                            amount: footer.amount,
                            extraAmount: footer.extraAmount,
                            info: footer.info),
                        if (footer.review != null) ...[
                          const SizedBox(height: DocumentUi.xl),
                          ConstrainedBox(
                              constraints: const BoxConstraints(
                                  minHeight: DocumentUi.reviewHeight),
                              child: DocumentAction('Review', footer.review,
                                  key: const Key('review_invoice'),
                                  icon: Icons.arrow_forward,
                                  bright: true)),
                        ],
                        if (footer.problem != null) ...[
                          space,
                          _LastIssue(footer.problem!)
                        ],
                        if (footer.printButton != null) ...[
                          space,
                          footer.printButton!
                        ],
                      ]),
                ))),
          );
        }),
      );
}

class _LastIssue extends StatelessWidget {
  const _LastIssue(this.show);
  final VoidCallback show;
  @override
  Widget build(BuildContext context) => TextButton.icon(
      key: const Key('last_invoice_issue'),
      onPressed: show,
      style: TextButton.styleFrom(foregroundColor: DocumentUi.warning),
      icon: const Icon(Icons.error_outline),
      label: const Text('View last issue'));
}

class _LiveTotal extends StatelessWidget {
  const _LiveTotal(
      {required this.amount, required this.extraAmount, required this.info});
  final String amount;
  final String? extraAmount;
  final VoidCallback info;

  @override
  Widget build(BuildContext context) => InkWell(
      onTap: info,
      customBorder: DocumentUi.fieldShape,
      child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: DocumentUi.target),
          child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(mainAxisSize: MainAxisSize.min, children: [
                  Flexible(
                      child: DocumentText('Invoice total',
                          size: DocumentUi.label, color: muted)),
                  gap,
                  Icon(Icons.info_outline,
                      size: DocumentUi.smallIcon, color: muted)
                ]),
                AnimatedSwitcher(
                    duration: DocumentUi.transition,
                    child: FittedBox(
                        key: ValueKey(amount),
                        fit: BoxFit.scaleDown,
                        child: DocumentText(amount,
                            bold: true, size: DocumentUi.price))),
                if (extraAmount != null)
                  FittedBox(
                      fit: BoxFit.scaleDown,
                      child: DocumentText(extraAmount!, bold: true))
              ])));
}
