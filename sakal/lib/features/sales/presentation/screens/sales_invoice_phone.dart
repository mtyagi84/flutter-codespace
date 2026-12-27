part of 'sales_invoice_entry_screen.dart';

// The phone views share the ERP controllers, document state and repository.
extension _PhoneInvoiceActions on _SalesInvoiceEntryScreenState {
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
              SalesChoice(Icons.shopping_bag_outlined, 'Direct',
                  () => Navigator.pop(c, 'DIRECT')),
              if (!offline) ...[
                SalesChoice(Icons.request_quote_outlined, 'Against quotation',
                    () => Navigator.pop(c, 'AGAINST_QUOTATION')),
                SalesChoice(Icons.receipt_long_outlined, 'Against order',
                    () => Navigator.pop(c, 'AGAINST_ORDER')),
              ] else
                const SalesNote('Linked sales require an online session.'),
            ]));
    if (!mounted || mode == null) return;
    if (mode == _invoiceMode && !_isAgainstSource) return;
    await _runSelection(() =>
        mode == _invoiceMode ? _reselectSource() : _onModeSegmentChanged(mode));
  }

  Future<void> _findProduct({bool barcode = false}) async {
    final session = ref.read(sessionProvider)!;
    final ds = ref.read(salesInvoiceRepositoryProvider);
    final choice = await drawer<Object>(
        context,
        barcode ? 'Barcode entry' : 'Add product',
        (c) => PhoneProductSearch(
            barcode: barcode,
            load: (query) => ds.getProductsForPicker(
                  clientId: session.clientId,
                  companyId: session.companyId,
                  search: query,
                )));
    if (choice != null && mounted) await _addPhoneProduct(choice);
  }

  Future<void> _addPhoneProduct(Object choice) => _runSelection(() async {
        if (choice is Map<String, dynamic>) {
          final existing = _lines
              .where((r) =>
                  r.productId == choice['id'] &&
                  r.matchedBarcode == null &&
                  !r.isBatchTracked &&
                  !r.isSerialTracked &&
                  r.priceSource == 'PRICE_MASTER' &&
                  _input(r.discountPctCtrl) == 0 &&
                  _input(r.qtyLooseCtrl) == 0)
              .firstOrNull;
          if (existing != null) {
            _stepPhone(existing, 1);
            return;
          }
        }
        if (!_lines.any((r) => r.productId == null)) _addLine();
        final row = _lines.firstWhere((r) => r.productId == null);
        if (choice is String) {
          await _onBarcodeSubmitted(row, choice);
        } else {
          await _onProductSelected(row, choice as Map<String, dynamic>);
        }
        if (!mounted || row.productId == null) return;
        if (_input(row.discountPctCtrl) > 0) {
          await _onDiscountChanged(row, row.discountPctCtrl.text);
        }
      });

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
          builder: (_) => SalesProblemDialog(
              title: title, message: message, hasItem: target != null));
      if (!mounted || jump != true || target == null) return;
      final anchor = target.phoneAnchor.currentContext;
      if (anchor != null && anchor.mounted) {
        await Scrollable.ensureVisible(anchor,
            alignment: 0.15,
            duration: SalesUi.transition,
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
              SalesPair('Shop', _locationName),
              SalesPair('Date', _displayDate(_fmtDate(_invoiceDate))),
              SalesPair(
                  'Currency', _waitingForCustomer ? 'Choose customer' : _ccy),
              SalesNote(_isAgainstSource
                  ? 'Inherited from $_sourceLabel.'
                  : _cash
                      ? 'Cash uses the location currency.'
                      : 'The customer account determines the currency.'),
              if (!_waitingForCustomer) ...[
                if (_ccy != _baseCurrency)
                  SalesPair('Rate to $_baseCurrency', _rateToBaseCtrl.text),
                if (_ccy != _localCurrency)
                  SalesPair('Rate to $_localCurrency', _rateToLocalCtrl.text),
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
                  SalesNote(offline
                      ? 'This will queue a draft for synchronization.'
                      : 'Check the customer, quantities and collection before saving.'),
                  SalesPair(
                      _cash ? 'Cash sale' : 'Credit sale', _customerLabel),
                  SalesPair('Location', _locationName),
                  SalesPair(_displayDate(_fmtDate(_invoiceDate)), _sourceLabel),
                  if (_remarksCtrl.text.trim().isNotEmpty)
                    SalesPair('Remarks', _remarksCtrl.text),
                  const Divider(),
                  for (final row in lines)
                    SalesPair.amount('${_units(row)} × ${row.productDisplay}',
                        _lineAmount(row)),
                  if (_hasSplit) _buildSplitBanner(),
                  summary,
                  if (_collectCash) ...[
                    if (!_hasPayment) const SalesPair('Collection', 'Deferred'),
                    if (_input(_collectedLocalCtrl) > 0)
                      SalesPair.amount('Local cash',
                          _amount(_input(_collectedLocalCtrl), _localCurrency)),
                    if (_input(_collectedBaseCtrl) > 0)
                      SalesPair.amount('Base cash',
                          _amount(_input(_collectedBaseCtrl), _baseCurrency)),
                    if (_input(_collectedBankCtrl) > 0) ...[
                      SalesPair.amount(
                          bank?['bank_name'] as String? ?? 'Bank',
                          _amount(_input(_collectedBankCtrl),
                              _bankCurrency(_bankAccountId))),
                      SalesPair('Reference', _bankReferenceCtrl.text),
                    ]
                  ],
                  space,
                  SalesAction(offline ? 'Confirm & queue' : 'Confirm & save',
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
              SalesPanel(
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
          SalesSection(Icons.tune, 'Details',
              invoice._buildHeaderCard(locked, true, offline),
              note: invoice._phoneDetails),
          if (invoice._isAgainstSource)
            invoice._buildChargesCard(locked, true)
          else
            SalesSection(Icons.add_card, 'Charges',
                invoice._buildChargesCard(locked, true),
                note: invoice._charges.isEmpty
                    ? null
                    : invoice._amount(invoice._chargesTotal)),
          if (invoice._collectCash)
            SalesSection(Icons.account_balance_wallet_outlined, 'Collection',
                invoice._buildPaymentCard(locked, true),
                note: invoice._hasPayment ? 'Payment entered' : 'Deferred'),
          if (!canSave)
            SalesSection(Icons.receipt_long_outlined, 'Invoice totals',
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
                        padding: SalesUi.inset
                            .copyWith(top: SalesUi.md, bottom: SalesUi.xl),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              sale,
                              if (lines.isNotEmpty) ...[
                                space,
                                Semantics(
                                    header: true,
                                    child: SalesText('Items · ${lines.length}',
                                        bold: true)),
                                for (final line in lines) ...[
                                  const SizedBox(height: SalesUi.sm),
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
        final side = MediaQuery.sizeOf(context).height <
                SalesUi.compactHeight &&
            box.maxWidth >= SalesUi.minInvoiceWidth + SalesUi.reviewPanelWidth;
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
                spacing: SalesUi.sm,
                runSpacing: SalesUi.sm,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                    SalesBadge(invoice._status,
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
          SalesText('From $source', bold: true, lines: 2)
        ],
        space,
        customer,
        if (problem != null) ...[space, SalesNote(problem!)],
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
            child: SalesPanel(
                Row(children: [
                  _SaleChoice('Cash', cash,
                      onType == null ? null : () => onType!('CASH')),
                  _SaleChoice('Credit', !cash,
                      onType == null ? null : () => onType!('CREDIT')),
                ]),
                color: SalesUi.soft,
                outline: false,
                padding: const EdgeInsets.all(SalesUi.xs))),
        gap,
        Expanded(
            child: SalesPanel(
                ConstrainedBox(
                    constraints: const BoxConstraints(
                        minHeight: SalesUi.target + SalesUi.sm),
                    child: Row(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Flexible(
                              child: SalesText(source, bold: true, lines: 1)),
                          Icon(
                              onSource == null
                                  ? Icons.lock_outline
                                  : Icons.expand_more,
                              size: SalesUi.smallIcon,
                              color: muted)
                        ])),
                padding: const EdgeInsets.symmetric(horizontal: SalesUi.sm),
                radius: SalesUi.fieldRadius,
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
              duration: SalesUi.transition,
              decoration: ShapeDecoration(
                  color: selected ? Colors.white : Colors.transparent,
                  shape: SalesUi.fieldShape),
              child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                      onTap: tap,
                      customBorder: SalesUi.fieldShape,
                      child: ConstrainedBox(
                          constraints:
                              const BoxConstraints(minHeight: SalesUi.target),
                          child: Center(
                              child: SalesText(label,
                                  color: selected ? green : muted,
                                  bold: true,
                                  lines: 1))))))));
}

class _CustomerSummary extends StatelessWidget {
  const _CustomerSummary(this.name);
  final String name;
  @override
  Widget build(BuildContext context) => SalesPanel(
      Row(children: [
        const SalesMark(Icons.person_outline, side: 32),
        gap,
        Expanded(child: SalesText(name, bold: true, lines: 2))
      ]),
      padding: const EdgeInsets.all(SalesUi.sm));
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
                  child: SalesPanel(
                      const Row(children: [
                        Icon(Icons.search, color: green),
                        gap,
                        Expanded(
                            child: SalesText('Find or add product',
                                color: green, bold: true, lines: 2)),
                        Icon(Icons.add_circle_outline,
                            color: green, size: SalesUi.icon),
                      ]),
                      tap: onFind,
                      radius: SalesUi.fieldRadius))),
          if (onScan != null) ...[
            gap,
            IconButton.filled(
                tooltip: 'Enter barcode',
                onPressed: onScan,
                style: IconButton.styleFrom(
                    backgroundColor: mint,
                    foregroundColor: green,
                    minimumSize: const Size.square(SalesUi.target),
                    shape: SalesUi.fieldShape),
                icon: const Icon(Icons.qr_code_scanner))
          ]
        ]),
        if (products.isNotEmpty) ...[
          const SizedBox(height: SalesUi.sm),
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
    final height = scaler.scale(SalesUi.body) * 2.8 +
        scaler.scale(SalesUi.label) * 1.4 +
        SalesUi.lg * 2;
    return SizedBox(
        height: height,
        child: LayoutBuilder(builder: (context, limits) {
          // Leave the next product partially visible as a swipe cue.
          final width = products.length == 1
              ? limits.maxWidth
              : ((limits.maxWidth - SalesUi.lg) /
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
        child: SalesPanel(
            Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(child: SalesText(name, bold: true, lines: 2)),
                    const SizedBox(width: SalesUi.xs),
                    const Icon(Icons.add, color: green, size: SalesUi.icon)
                  ]),
                  SalesText(detail, size: SalesUi.label, color: muted, lines: 1)
                ]),
            outline: false,
            color: SalesUi.quickTints[index % SalesUi.quickTints.length],
            tap: onTap,
            radius: SalesUi.fieldRadius));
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
    return SalesPanel(
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
              padding:
                  const EdgeInsets.only(left: SalesUi.md, right: SalesUi.xs),
              child: Row(children: [
                Expanded(
                    child: Tooltip(
                        message: name,
                        child: SalesText(name,
                            bold: true, lines: 3, size: SalesUi.title))),
                if (!locked)
                  IconButton(
                      tooltip: 'Remove item',
                      onPressed: remove,
                      icon: const Icon(Icons.close,
                          size: SalesUi.icon, color: muted)),
              ])),
          Padding(
              padding: const EdgeInsets.fromLTRB(
                  SalesUi.md, SalesUi.xs, SalesUi.md, SalesUi.sm),
              child: SalesAmountRow(
                  SalesText(detail, color: muted, size: SalesUi.label), amount,
                  color: green, size: SalesUi.title)),
          const Divider(height: 1, color: border),
          Theme(
              data:
                  Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: SalesExpansionTile(
                  title: Row(children: [
                    if (alert) ...[
                      const Icon(Icons.error_outline,
                          color: SalesUi.warning, size: SalesUi.smallIcon),
                      gap
                    ],
                    Flexible(
                        child: SalesText(label,
                            bold: true,
                            lines: 3,
                            color: alert ? SalesUi.warning : green)),
                  ]),
                  trailing: stepper,
                  children: [fields])),
        ]),
        padding: const EdgeInsets.only(top: SalesUi.sm));
  }
}

class _QuantityStepper extends StatelessWidget {
  const _QuantityStepper(
      {required this.quantity, required this.decrease, required this.increase});
  final String quantity;
  final VoidCallback? decrease;
  final VoidCallback increase;
  @override
  Widget build(BuildContext context) => SalesPanel(
      Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
            tooltip: 'Decrease quantity',
            onPressed: decrease,
            icon: const Icon(Icons.remove, size: SalesUi.smallIcon)),
        ConstrainedBox(
            constraints: const BoxConstraints(
                maxWidth: SalesUi.target, minWidth: SalesUi.lg),
            child: SalesText(quantity,
                bold: true, align: TextAlign.center, lines: 1)),
        IconButton(
            tooltip: 'Increase quantity',
            onPressed: increase,
            icon: const Icon(Icons.add, size: SalesUi.smallIcon)),
      ]),
      padding: EdgeInsets.zero,
      color: mint,
      outline: false,
      radius: SalesUi.fieldRadius);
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
      padding: const EdgeInsets.all(SalesUi.md),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        product,
        if (scan != null) ...[space, scan!],
        space,
        LayoutBuilder(builder: (context, box) {
          final min = MediaQuery.textScalerOf(context).scale(SalesUi.body) /
              SalesUi.body *
              SalesUi.minField;
          final count = box.maxWidth >= 2 * min + SalesUi.md ? 2 : 1;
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
                          const SizedBox(width: SalesUi.md),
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
          const SizedBox(height: SalesUi.xs),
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
  Widget build(BuildContext context) => SalesBottom(Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (problem != null) _LastIssue(problem!),
            OverflowBar(
                alignment: MainAxisAlignment.spaceBetween,
                overflowAlignment: OverflowBarAlignment.end,
                spacing: SalesUi.sm,
                overflowSpacing: SalesUi.xs,
                children: [
                  _LiveTotal(
                      amount: amount, extraAmount: extraAmount, info: info),
                  if (review != null || printButton != null)
                    Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (review != null)
                            SalesAction('Review', review,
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
            width: SalesUi.reviewPanelWidth,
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
                  padding: const EdgeInsets.all(SalesUi.lg),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _LiveTotal(
                            amount: footer.amount,
                            extraAmount: footer.extraAmount,
                            info: footer.info),
                        if (footer.review != null) ...[
                          const SizedBox(height: SalesUi.xl),
                          ConstrainedBox(
                              constraints: const BoxConstraints(
                                  minHeight: SalesUi.reviewHeight),
                              child: SalesAction('Review', footer.review,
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
      style: TextButton.styleFrom(foregroundColor: SalesUi.warning),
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
      customBorder: SalesUi.fieldShape,
      child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: SalesUi.target),
          child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(mainAxisSize: MainAxisSize.min, children: [
                  Flexible(
                      child: SalesText('Invoice total',
                          size: SalesUi.label, color: muted)),
                  gap,
                  Icon(Icons.info_outline,
                      size: SalesUi.smallIcon, color: muted)
                ]),
                AnimatedSwitcher(
                    duration: SalesUi.transition,
                    child: FittedBox(
                        key: ValueKey(amount),
                        fit: BoxFit.scaleDown,
                        child: SalesText(amount,
                            bold: true, size: SalesUi.price))),
                if (extraAmount != null)
                  FittedBox(
                      fit: BoxFit.scaleDown,
                      child: SalesText(extraAmount!, bold: true))
              ])));
}
