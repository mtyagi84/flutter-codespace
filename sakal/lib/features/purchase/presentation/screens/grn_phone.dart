part of 'grn_entry_screen.dart';

extension _PhoneReceiptActions on _GrnEntryScreenState {
  // Approval posts the saved document. Compare actual edit fields, excluding
  // visual expansion, price warnings and other asynchronous presentation state.
  List<Object?> _formValues() => [
        _locationId,
        _supplierId,
        _grnDate,
        _receiptMode,
        _grnCurrencyId,
        _rateToBaseCtrl.text,
        _rateToLocalCtrl.text,
        _supplierDeliveryNoCtrl.text,
        _supplierDeliveryDate,
        _billToCtrl.text,
        _shipToCtrl.text,
        _remarksCtrl.text,
        for (final l in _lines) ...[
          (
            l.productId,
            l.matchedBarcode,
            l.descCtrl.text,
            l.uomId,
            l.convFactorCtrl.text,
            l.qtyPackCtrl.text,
            l.qtyLooseCtrl.text,
            l.rateCtrl.text,
            l.discountPctCtrl.text,
            l.taxGroupId,
            l.departmentId,
            l.consumptionAreaId,
            l.sourcePoOrderNo,
            l.sourcePoLineSerial
          ),
          for (final b in l.batchRows)
            (b.batchNoCtrl.text, b.expiryDate, b.manufacturingDate, b.qtyPackCtrl.text, b.qtyLooseCtrl.text),
          for (final s in l.serialRows) s.serialCtrl.text,
        ],
        for (final c in _charges) (c.chargeId, c.valueCtrl.text, c.sourcePoOrderNo),
      ];

  Future<void> _mobileApprove() async {
    if (_saving || _approving || _consolidating) return;
    if (!listEquals(_savedValues, _formValues())) {
      _showSnack('Save your changes before approving this goods receipt.');
      return;
    }
    await _approveGrn();
  }

  Future<void> _alert(String message) async {
    if (_alertOpen || !mounted) return;
    _alertOpen = true;
    FocusManager.instance.primaryFocus?.unfocus();
    try {
      await showDialog<bool>(
          context: context,
          builder: (_) => DocumentProblemDialog(title: 'Check goods receipt', message: message));
    } finally {
      _alertOpen = false;
    }
  }

  Future<void> _selectProduct([_GrnLineRow? current]) async {
    if (!_canPickProduct || current?.isFromPo == true) return;
    final session = ref.read(sessionProvider)!;
    final repository = _ds;
    final lookup = ProductLookup(barcodes: session.enableBarcode, partNumbers: session.enablePartNumber);
    final product = await MobileProductPicker(
      lookup: lookup,
      load: (query, options) {
        if (query.isEmpty && !lookup.partNumbers) return Future.value(_products);
        return repository.getProductsForPicker(
            clientId: session.clientId, companyId: session.companyId, search: query, lookup: options);
      },
    ).open(context);
    if (!mounted || product == null || !_canPickProduct || (current != null && !_lines.contains(current))) {
      return;
    }
    final active = ref.read(sessionProvider);
    if (session.companyId != active?.companyId || session.clientId != active?.clientId) return;
    if (_lines.any((line) => line != current && line.productId == product['id'])) {
      await _alert("This product is already on the receipt. Edit that line's quantity instead.");
      return;
    }
    if (current != null &&
        current.productId != product['id'] &&
        (current.batchRows.isNotEmpty || current.serialRows.isNotEmpty)) {
      await _alert('Remove the allocated batches or serial numbers before changing products.');
      return;
    }
    final line = current ?? _insertLine();
    _setPicking(true);
    try {
      if (product['matched_barcode'] != null) {
        await _applyBarcode(line, product, product['matched_barcode'] as String);
      } else {
        await _onProductSelected(line, product);
      }
    } finally {
      if (mounted) _setPicking(false);
    }
  }
}

class _PhoneReceipt extends StatelessWidget {
  const _PhoneReceipt({required this.page, required this.locked, required this.save, required this.approve});
  final _GrnEntryScreenState page;
  final bool locked, save, approve;

  @override
  Widget build(BuildContext context) {
    final busy = page._saving || page._approving || page._consolidating || page._picking;
    return DocumentWorkspace(
        child: SafeArea(
      top: false,
      bottom: false,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
            child: AbsorbPointer(
          absorbing: busy,
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: DocumentUi.inset.copyWith(top: DocumentUi.md, bottom: DocumentUi.xl),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              page._buildHeaderCard(locked, true),
              if (page._receiptMode == 'AGAINST_PO') ...[space, page._buildConsolidationSection(locked)],
              space,
              page._buildLinesSection(locked, true),
              space,
              page._buildAdditionalDetails(locked),
              space,
              DocumentSection(
                  Icons.local_shipping_outlined,
                  'Additional Charges',
                  Padding(
                      padding: const EdgeInsets.symmetric(horizontal: DocumentUi.md),
                      child: page._buildChargesSection(locked, true)),
                  note: page._charges.isEmpty ? null : '${page._charges.length} charges'),
              space,
              DocumentSection(Icons.receipt_long_outlined, 'Receipt totals', page._buildTotalsBar()),
              if (page._status == 'APPROVED' && page._postedVoucherNo != null) ...[
                space,
                DocumentSection(
                    Icons.account_balance_outlined, 'Posted Journal Entries', _PostedEntries(page),
                    note: page._postedVoucherNo),
              ],
            ]),
          ),
        )),
        _ReceiptFooter(page: page, save: save, approve: approve, busy: busy),
      ]),
    ));
  }
}

class _ReceiptFooter extends StatelessWidget {
  const _ReceiptFooter({required this.page, required this.save, required this.approve, required this.busy});
  final _GrnEntryScreenState page;
  final bool save, approve, busy;
  @override
  Widget build(BuildContext context) {
    final amount =
        "${page._grnCurrencyCode ?? ''} ${AppNumberFormat.amount(page._grandTotal, page._format)}".trim();
    final total = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const DocumentText('Receipt total', color: muted, size: DocumentUi.label),
      FittedBox(fit: BoxFit.scaleDown, child: DocumentText(amount, size: DocumentUi.price, bold: true)),
    ]);
    final actions = [
      if (save)
        DocumentAction(
            page._saving ? 'Saving…' : 'Save Draft',
            busy
                ? null
                : () {
                    FocusManager.instance.primaryFocus?.unfocus();
                    page._saveDraft();
                  },
            key: const Key('btn_save'),
            icon: Icons.save_outlined),
      if (approve)
        DocumentAction(page._approving ? 'Approving…' : 'Approve', busy ? null : page._mobileApprove,
            key: const Key('btn_approve'), bright: true),
    ];
    return DocumentBottom(LayoutBuilder(builder: (context, box) {
      if (actions.isEmpty) return total;
      final scaled = MediaQuery.textScalerOf(context).scale(DocumentUi.body);
      if (actions.length == 1 && box.maxWidth >= scaled * 20 && amount.length <= 15) {
        return Row(children: [Expanded(child: total), gap, Flexible(child: actions.first)]);
      }
      return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            DocumentAmountRow(const DocumentText('Receipt total', color: muted), amount,
                size: DocumentUi.title),
            const SizedBox(height: DocumentUi.sm),
            Row(children: [
              for (final (i, action) in actions.indexed) ...[if (i > 0) gap, Expanded(child: action)]
            ]),
          ]);
    }));
  }
}

class _Fields extends StatelessWidget {
  const _Fields(this.fields);
  final List<Widget> fields;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final scale = MediaQuery.textScalerOf(context).scale(DocumentUi.body) / DocumentUi.body;
        final two = box.maxWidth >= (DocumentUi.minField * 2 + DocumentUi.sm) * scale;
        return Wrap(spacing: DocumentUi.sm, runSpacing: DocumentUi.sm, children: [
          for (int i = 0; i < fields.length; i++)
            SizedBox(
                width: two && !(i.isEven && i == fields.length - 1)
                    ? (box.maxWidth - DocumentUi.sm) / 2
                    : box.maxWidth,
                child: fields[i]),
        ]);
      });
}

class _ReceiptLine extends StatelessWidget {
  const _ReceiptLine(
      {super.key,
      required this.title,
      this.po,
      required this.fields,
      required this.details,
      required this.amounts,
      this.remove,
      this.tracking,
      this.pick});
  final String title;
  final String? po;
  final VoidCallback? remove, pick;
  final Widget fields, details, amounts;
  final Widget? tracking;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: DocumentUi.sm),
        child: DocumentPanel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
                child: pick == null
                    ? DocumentText(title, bold: true, size: DocumentUi.title)
                    : InkWell(
                        onTap: pick,
                        borderRadius: BorderRadius.circular(DocumentUi.fieldRadius),
                        child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: DocumentUi.target),
                            child: Row(children: [
                              const Icon(Icons.search, color: green),
                              gap,
                              Expanded(
                                  child:
                                      DocumentText(title, color: green, bold: true, size: DocumentUi.title)),
                            ])))),
            if (remove != null)
              IconButton(
                  tooltip: 'Remove item', icon: const Icon(Icons.close, color: muted), onPressed: remove),
          ]),
          if (po != null) DocumentText('PO: $po', color: green, bold: true),
          const SizedBox(height: DocumentUi.sm),
          fields,
          if (tracking != null) ...[space, tracking!],
          DocumentExpansionTile(
              dense: true,
              title: const DocumentText('Tax, allocation & details', color: green, bold: true),
              children: [details, space]),
          const Divider(color: border),
          amounts,
        ])),
      );
}

class _PostedEntries extends StatelessWidget {
  const _PostedEntries(this.page);
  final _GrnEntryScreenState page;
  @override
  Widget build(BuildContext context) {
    if (page._loadingVoucherLines) return const DocumentLoading();
    if (page._voucherLines.isEmpty) {
      return const DocumentText('No journal entry lines found for this voucher.');
    }
    final lines = page._voucherLines;
    String amount(num value) => AppNumberFormat.amount(value.toDouble(), page._format);
    double debit = 0, credit = 0;
    final rows = <Widget>[];
    for (final line in lines) {
      final account = line['account'];
      final value = (line['trans_amount'] as num? ?? 0).toDouble();
      final dr = line['trans_nature'] == 'DR';
      if (dr) {
        debit += value;
      } else {
        credit += value;
      }
      rows.addAll([
        DocumentText("${line['trans_no']} · ${line['serial_no']}", color: muted, size: DocumentUi.label),
        DocumentPair.amount(account == null ? '—' : "[${account['account_code']}] ${account['account_name']}",
            "${dr ? 'Dr' : 'Cr'} ${amount(value)}"),
        const Divider(color: border),
      ]);
    }
    return Padding(
        padding: DocumentUi.inset,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ...rows,
            DocumentPair.amount('Debit', amount(debit)),
            DocumentPair.amount('Credit', amount(credit))
          ],
        ));
  }
}
