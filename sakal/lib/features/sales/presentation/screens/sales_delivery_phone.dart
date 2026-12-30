part of 'sales_delivery_entry_screen.dart';

typedef _DeliveryPage = _SalesDeliveryEntryScreenState;

Future<String?> _scanDeliveryCode(BuildContext context, bool Function(String) accepts) async {
  FocusManager.instance.primaryFocus?.unfocus();
  final theme = Theme.of(context);
  final match = await Navigator.of(context, rootNavigator: true).push<_Data>(MaterialPageRoute(
      builder: (ctx) => Theme(
          data: theme,
          child: MobileProductScanner(
            resolve: (code) async => [
              if (accepts(code)) {'code': code}
            ],
            manual: () => Navigator.pop(ctx, {'code': ''}),
            choose: (code, _) => Navigator.pop(ctx, {'code': code}),
          ))));
  return match?['code'] as String?;
}

extension _DeliveryActions on _SalesDeliveryEntryScreenState {
  bool get _localDraft => _deliveryNo?.startsWith('LOCAL-') == true;
  bool get _canChoose => _editable && _isNew && !_busy && _lines.isEmpty;

  Future<void> _chooseInvoice() async {
    if (!_canChoose) return;
    final session = ref.read(sessionProvider)!;
    final repo = _ds;
    final selected = await DocumentPicker<_Data>.lookup(
      title: 'Select invoice',
      initialQuery: '',
      lookup: (value) => repo.getPendingDeliveryInvoices(
          clientId: session.clientId, companyId: session.companyId, search: value.text.trim()),
      label: (e) => [
        "${e['invoice_no']} · ${e['invoice_date']}",
        e['customer']?['account_name'],
        e['location']?['location_name'],
        "Pending ${_qty(e['pending_qty'] as num? ?? 0)}",
      ].whereType<String>().join(' · '),
    ).pick(context);
    if (mounted && _canChoose && selected != null) await _onInvoiceSelected(selected);
  }

  Future<void> _chooseDestination() async {
    final selected = await DocumentPicker<_Data>(
      rows: _customerDeliveryLocations,
      title: 'Ship to',
      label: (e) => e['location_name'] as String? ?? 'Delivery address',
      detail: (e) => [e['address_line1'], e['contact_person']].whereType<String>().join(' · '),
    ).pick(context);
    if (mounted && _editable && selected != null) _applyShipToLocation(selected);
  }

  Future<void> _findLine({bool scan = false}) async {
    final session = ref.read(sessionProvider)!;
    final allowCode = session.enableBarcode;
    var choices = _lines;
    if (scan && allowCode) {
      final code = await _scanDeliveryCode(context, (s) => _lines.any((r) => r.codes.contains(s)));
      if (!mounted || code == null) return;
      if (code.isNotEmpty) choices = _lines.where((r) => r.codes.contains(code)).toList();
    }
    final row = choices.length == 1 && scan && choices != _lines
        ? choices.first
        : await DocumentPicker<_SDLineRow>(
            rows: choices,
            title: 'Find invoice item',
            label: (r) => r.productDisplay,
            detail: (r) => [
              'Line ${r.invoiceLineSerial}',
              r.uomLabel,
              if (session.enablePartNumber) r.partNumber,
              if (allowCode) ...r.codes,
            ].whereType<String>().join(' · '),
            matches: (r, query) =>
                (session.enablePartNumber && r.partNumber?.toLowerCase().contains(query) == true) ||
                (allowCode && r.codes.any((s) => s.toLowerCase().contains(query))),
          ).pick(context);
    if (!mounted || row == null) return;
    final target = GlobalObjectKey(row).currentContext;
    if (target == null || !target.mounted) return;
    _update(() => _highlighted = row);
    await Scrollable.ensureVisible(target, duration: DocumentUi.transition, alignment: 0.1);
  }

  Future<void> _openTracking(_SDLineRow row, bool barcode) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final theme = Theme.of(context);
    await Navigator.of(context, rootNavigator: true).push<void>(MaterialPageRoute(
        builder: (_) => Theme(data: theme, child: _DeliveryAllocation(this, row, barcode: barcode))));
    if (mounted) _update(() {});
  }

  Future<void> _submit({bool approve = false}) async {
    FocusManager.instance.primaryFocus?.unfocus();
    _actionError = null;
    if (approve) {
      await _approveDelivery();
    } else {
      await _saveDraft();
    }
    if (mounted && _actionError != null) _showSnack(_actionError!, color: AppColors.negative);
  }

  Future<bool?> _confirmDelivery() =>
      drawer<bool>(context, 'Review delivery', (ctx) => _DeliveryReview(this));

  Future<void> _restoreLine() async {
    final row = await DocumentPicker<_SDLineRow>(
        rows: _removed,
        title: 'Restore item',
        label: (r) => r.productDisplay,
        detail: (r) => 'Invoice line ${r.invoiceLineSerial}').pick(context);
    if (mounted && row != null && _editable && !_busy) {
      _update(() {
        _removed.remove(row);
        _lines.add(row);
        _lines.sort((a, b) => a.invoiceLineSerial.compareTo(b.invoiceLineSerial));
      });
    }
  }

  Future<void> _confirmRemove(_SDLineRow row) async {
    final remove = await drawer<bool>(
        context,
        'Leave item pending?',
        (ctx) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              DocumentText(row.productDisplay, bold: true),
              const DocumentNote('This item will stay on the invoice for a later delivery.'),
              space,
              DocumentAction('Remove from delivery', () => Navigator.pop(ctx, true)),
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Keep item')),
            ]));
    if (mounted && remove == true && _editable && !_busy) {
      _update(() {
        _lines.remove(row);
        _removed.add(row);
      });
    }
  }
}

class _DeliveryPhone extends StatelessWidget {
  const _DeliveryPhone(this.page, this.session);
  final _DeliveryPage page;
  final UserSession session;

  @override
  Widget build(BuildContext context) {
    if (page._loading) return const DocumentLoading();
    if (page._error != null) return DocumentLoadProblem(page._error!, page._init);
    return DocumentWorkspace(
        child: Column(children: [
      Expanded(
          child: SafeArea(
              bottom: false,
              top: false,
              child: SingleChildScrollView(
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.symmetric(horizontal: DocumentUi.edge, vertical: DocumentUi.lg),
                child: AbsorbPointer(
                    absorbing: page._busy,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      _DeliverySource(page),
                      space,
                      if (page._loadingInvoiceLines)
                        const LinearProgressIndicator()
                      else if (page._lines.isNotEmpty) ...[
                        _LineSearch(page, session.enableBarcode),
                        for (final row in page._lines) ...[
                          space,
                          _DeliveryLine(page, row, session, key: GlobalObjectKey(row)),
                        ],
                      ] else if (page._invoiceNo != null && page._removed.isEmpty)
                        const DocumentNote('There are no remaining items on this invoice.'),
                      if (page._removed.isNotEmpty && page._editable)
                        TextButton.icon(
                            onPressed: page._restoreLine,
                            icon: const Icon(Icons.undo),
                            label: const Text('Restore item')),
                      space,
                      _DeliveryDetails(page),
                      if (page._postedVouchers.isNotEmpty) ...[space, _DeliveryVouchers(page)],
                    ])),
              ))),
      _DeliveryFooter(page, session.offlineMode),
    ]));
  }
}

class _DeliverySource extends StatelessWidget {
  const _DeliverySource(this.page);
  final _DeliveryPage page;
  @override
  Widget build(BuildContext context) {
    final date = page._displayDate(page._deliveryDate);
    final editable = page._editable && page._isNew;
    return DocumentPanel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        const Expanded(child: DocumentText('Delivery date', color: muted)),
        if (editable)
          TextButton.icon(
              onPressed: () =>
                  page._pickDate(page._deliveryDate, (d) => page._update(() => page._deliveryDate = d)),
              icon: const Icon(Icons.calendar_today_outlined, size: DocumentUi.smallIcon),
              label: Text(date))
        else
          DocumentText(date, bold: true),
      ]),
      if (page._canChoose) ...[
        space,
        DocumentAction('Select invoice', page._chooseInvoice, icon: Icons.receipt_long_outlined),
        space,
        const DocumentNote('Choose an approved invoice with items still to deliver.'),
      ] else if (page._invoiceNo != null) ...[
        const Divider(color: border),
        Row(children: [
          const DocumentMark(Icons.receipt_long_outlined),
          gap,
          Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            DocumentText(page._invoiceNo!, bold: true, size: DocumentUi.title),
            DocumentText(page._invoiceDate ?? '', color: muted, size: DocumentUi.label),
          ])),
        ]),
        space,
        DocumentText(page._customerDisplay ?? '—', bold: true),
        Row(children: [
          const Icon(Icons.warehouse_outlined, size: DocumentUi.smallIcon, color: muted),
          gap,
          Expanded(child: DocumentText(page._locationName ?? '—', color: muted)),
        ]),
      ],
    ]));
  }
}

class _LineSearch extends StatelessWidget {
  const _LineSearch(this.page, this.barcode);
  final _DeliveryPage page;
  final bool barcode;
  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(child: DocumentText('Items · ${page._lines.length}', bold: true, size: DocumentUi.title)),
        TextButton.icon(
            onPressed: page._findLine, icon: const Icon(Icons.search), label: const Text('Find item')),
        if (barcode)
          IconButton.filled(
              tooltip: 'Scan item barcode',
              onPressed: () => page._findLine(scan: true),
              icon: const Icon(Icons.qr_code_scanner)),
      ]);
}

class _DeliveryLine extends StatelessWidget {
  const _DeliveryLine(this.page, this.row, this.session, {super.key});
  final _DeliveryPage page;
  final _SDLineRow row;
  final UserSession session;
  @override
  Widget build(BuildContext context) {
    final approved = page._status == 'APPROVED';
    final part = row.partNumber;
    final loose = session.qtyEntryMode != 'PACK_ONLY' || row.qtyLoose != 0;
    final error = approved ? null : page._qtyError(row);
    return DocumentPanel(
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              DocumentText(clean(row.productDisplay), bold: true, size: DocumentUi.title),
              DocumentText(
                  [
                    'Line ${row.invoiceLineSerial}',
                    if (row.productDisplay.startsWith('[')) row.productDisplay.split(']').first.substring(1),
                    if (session.enablePartNumber && part != null && part.isNotEmpty) 'Part $part',
                  ].join(' · '),
                  color: muted,
                  size: DocumentUi.label),
            ])),
            if (page._editable)
              IconButton(
                  tooltip: 'Remove line',
                  onPressed: () => page._confirmRemove(row),
                  icon: const Icon(Icons.close, size: DocumentUi.icon, color: muted)),
          ]),
          if (session.enableBarcode && row.codes.isNotEmpty)
            DocumentText('Barcode · ${row.codes.join(' · ')}', size: DocumentUi.label, color: muted),
          space,
          Wrap(spacing: DocumentUi.sm, runSpacing: DocumentUi.xs, children: [
            if (!approved) DocumentBadge('Pending ${_qty(row.pendingQty)} base units'),
            if (row.uomLabel != null)
              DocumentText(
                  row.uomConversionFactor == 1
                      ? row.uomLabel!
                      : '1 ${row.uomLabel} = ${_qty(row.uomConversionFactor)} units',
                  color: muted),
          ]),
          space,
          Row(children: [
            Expanded(
                child: _DeliveryField(loose ? 'Packs' : 'Quantity', row.qtyPackCtrl,
                    enabled: page._editable, numeric: true, change: _changed)),
            if (loose) ...[
              gap,
              Expanded(
                  child: _DeliveryField('Loose', row.qtyLooseCtrl,
                      enabled: page._editable, numeric: true, change: _changed))
            ],
          ]),
          if (row.packRounded)
            const DocumentText('Rounded packs · exact base quantity below',
                size: DocumentUi.label, color: muted),
          if (error != null) ...[space, DocumentText(error, color: DocumentUi.warning)] else
            DocumentPair(approved ? 'Delivered' : 'Deliver now', '${_qty(row.deliveryQty)} base units'),
          if (row.tracked) _TrackingLink(page, row, session.enableBarcode),
        ]),
        color: page._highlighted == row ? DocumentUi.soft : Colors.white);
  }

  void _changed(String _) => page._update(() {
        if (row.tracked && !row.manualAllocation && page._isNew) page._autoAllocateFefo(row);
      });
}

class _TrackingLink extends StatelessWidget {
  const _TrackingLink(this.page, this.row, this.barcode);
  final _DeliveryPage page;
  final _SDLineRow row;
  final bool barcode;
  @override
  Widget build(BuildContext context) {
    if (row.loadError != null) {
      return Column(children: [
        DocumentText(row.loadError!, color: DocumentUi.warning),
        TextButton(onPressed: () => page._retryStock(row), child: const Text('Retry stock')),
      ]);
    }
    final serial = row.isSerialTracked;
    final count = serial ? '${row.selectedSerialCount}' : _qty(row.batchQtySum);
    final error = page._status == 'DRAFT' && page._batchSerialError(row) != null;
    final label = serial
        ? 'Serial numbers'
        : row.trackingType == 'BATCH_WITH_EXPIRY'
            ? 'Batches & expiry'
            : 'Batches';
    return DocumentPanel(
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(serial ? Icons.pin_outlined : Icons.inventory_2_outlined,
                color: green, size: DocumentUi.icon),
            gap,
            Expanded(child: DocumentText(label, bold: true, color: green)),
            const Icon(Icons.chevron_right, color: green),
          ]),
          DocumentText('$count of ${_qty(row.deliveryQty)} allocated',
              color: error ? DocumentUi.warning : muted, size: DocumentUi.label),
          for (final b in row.batchCandidates.where((b) => b.allocatedQty > 0))
            _LotDates(page, row, b, compact: true),
        ]),
        tap: () => page._openTracking(row, barcode),
        color: error ? DocumentUi.warningBg : DocumentUi.soft,
        outline: false);
  }
}

class _DeliveryField extends StatelessWidget {
  const _DeliveryField(this.label, this.controller,
      {required this.enabled,
      this.numeric = false,
      this.phone = false,
      this.change,
      this.initial,
      this.multiline = false});
  final String label;
  final TextEditingController? controller;
  final bool enabled, numeric, phone, multiline;
  final ValueChanged<String>? change;
  final String? initial;
  @override
  Widget build(BuildContext context) => TextFormField(
        controller: controller,
        initialValue: initial,
        readOnly: !enabled,
        keyboardType: numeric
            ? const TextInputType.numberWithOptions(decimal: true)
            : phone
                ? TextInputType.phone
                : multiline
                    ? TextInputType.multiline
                    : TextInputType.text,
        maxLines: multiline ? 3 : 1,
        onChanged: change,
        style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: ink, fontWeight: FontWeight.w600),
        decoration: InputDecoration(
            labelText: label,
            floatingLabelBehavior: FloatingLabelBehavior.always,
            filled: true,
            fillColor: enabled ? Colors.white : DocumentUi.faint,
            enabledBorder: DocumentUi.input.copyWith(borderSide: const BorderSide(color: border)),
            focusedBorder: DocumentUi.input.copyWith(borderSide: const BorderSide(color: green)),
            contentPadding: const EdgeInsets.all(DocumentUi.md)),
      );
}

class _DeliveryDetails extends StatelessWidget {
  const _DeliveryDetails(this.page);
  final _DeliveryPage page;
  @override
  Widget build(BuildContext context) {
    final edit = page._editable;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      DocumentSection(
          Icons.location_on_outlined,
          'Ship to',
          _FieldGroup([
            if (edit && page._customerDeliveryLocations.isNotEmpty)
              OutlinedButton.icon(
                  onPressed: page._chooseDestination,
                  icon: const Icon(Icons.place_outlined),
                  label: const Text('Choose saved address')),
            _DeliveryField('Location name', page._shipToLocationNameCtrl, enabled: edit),
            _DeliveryField('Address line 1', page._shipToAddressLine1Ctrl, enabled: edit),
            _DeliveryField('Address line 2', page._shipToAddressLine2Ctrl, enabled: edit),
            _DeliveryField('Contact person', page._shipToContactPersonCtrl, enabled: edit),
            _DeliveryField('Contact phone', page._shipToContactPhoneCtrl, enabled: edit, phone: true),
          ]),
          note: page._shipToLocationNameCtrl.text),
      space,
      DocumentSection(
          Icons.local_shipping_outlined,
          'Transport',
          _FieldGroup([
            _DeliveryField('Vehicle number', page._vehicleNoCtrl, enabled: edit),
            _DeliveryField('Transporter', page._transporterNameCtrl, enabled: edit),
            _DeliveryField('Driver name', page._driverNameCtrl, enabled: edit),
            _DeliveryField('Driver phone', page._driverPhoneCtrl, enabled: edit, phone: true),
          ])),
      space,
      DocumentSection(
          Icons.edit_note_outlined,
          'Delivery details',
          _FieldGroup([
            _DeliveryField('Received by', page._receivedByNameCtrl, enabled: edit),
            _DeliveryField('Reason', null,
                enabled: edit, initial: page._reason, change: (s) => page._reason = s),
            _DeliveryField('Remarks', page._remarksCtrl, enabled: edit, multiline: true),
          ])),
    ]);
  }
}

class _FieldGroup extends StatelessWidget {
  const _FieldGroup(this.fields);
  final List<Widget> fields;
  @override
  Widget build(BuildContext context) => Padding(
      padding: DocumentUi.inset,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final f in fields) ...[space, f]
      ]));
}

class _DeliveryVouchers extends StatelessWidget {
  const _DeliveryVouchers(this.page);
  final _DeliveryPage page;
  @override
  Widget build(BuildContext context) => DocumentSection(
      Icons.account_balance_outlined,
      'Posted vouchers',
      _FieldGroup([
        for (final v in page._postedVouchers) ...[
          DocumentText("${v['voucher_type_code']} · ${v['trans_no']}", bold: true),
          for (final l in page._voucherLines[v['trans_no']] ?? const <_Data>[])
            DocumentPair.amount(
                "${l['account']?['account_code'] ?? ''} ${l['account']?['account_name'] ?? '—'}",
                "${l['trans_nature']} ${(l['trans_amount'] as num? ?? 0).toStringAsFixed(2)}"),
        ],
      ]));
}

class _DeliveryFooter extends StatelessWidget {
  const _DeliveryFooter(this.page, this.offline);
  final _DeliveryPage page;
  final bool offline;
  @override
  Widget build(BuildContext context) {
    final approve =
        page.canApprove && !offline && !page._localDraft && page._status == 'DRAFT' && !page._isNew;
    final edit = page._editable && (!page._localDraft || offline);
    if (page._isNew && !edit) return const SizedBox.shrink();
    return DocumentBottom(Row(children: [
      if (!page._isNew) page._buildPrintButton(),
      if (!approve && !edit)
        Expanded(
            child: DocumentText(
                page._localDraft
                    ? 'Pending sync'
                    : page._status == 'APPROVED'
                        ? 'Approved delivery'
                        : 'Read only',
                bold: true)),
      if (edit)
        Expanded(
            child: DocumentAction(
                page._saving ? 'Saving…' : 'Save Draft', page._busy ? null : () => page._submit())),
      if (approve) ...[
        gap,
        Expanded(
            child: DocumentAction(page._approving ? 'Approving…' : 'Approve',
                page._busy ? null : () => page._submit(approve: true),
                bright: true)),
      ],
    ]));
  }
}

class _DeliveryReview extends StatelessWidget {
  const _DeliveryReview(this.page);
  final _DeliveryPage page;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        DocumentText(page._customerDisplay ?? '—', bold: true),
        DocumentPair(page._deliveryNo!, page._displayDate(page._deliveryDate)),
        DocumentPair('Invoice', page._invoiceNo!),
        DocumentPair('Dispatch from', page._locationName ?? '—'),
        if (page._shipToLocationNameCtrl.text.isNotEmpty)
          DocumentPair('Ship to', page._shipToLocationNameCtrl.text),
        for (final row in page._lines) ...[
          const Divider(color: border),
          DocumentPair(row.productDisplay, '${_qty(row.deliveryQty)} base units'),
          for (final b in row.batchCandidates.where((b) => b.allocatedQty > 0))
            _LotDates(page, row, b, compact: true),
          if (row.isSerialTracked)
            DocumentText(row.serialCandidates.where((s) => s.selected).map((s) => s.serialNo).join(' · '),
                color: muted),
        ],
        space,
        const DocumentNote(
            'Approval dispatches stock and posts Cost of Sales to Finance. You cannot edit this delivery afterwards.'),
        space,
        DocumentAction('Confirm approval', () => Navigator.pop(context, true), icon: Icons.check),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Back to delivery')),
      ]);
}
