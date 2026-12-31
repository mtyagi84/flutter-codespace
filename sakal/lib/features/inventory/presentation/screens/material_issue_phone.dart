part of 'material_issue_entry_screen.dart';

extension _IssuePhoneActions on _MaterialIssueEntryScreenState {
  void _change([VoidCallback? update]) => _updatePhone(() {
        update?.call();
        _dirty = true;
      });

  String _units(num value) =>
      value.toString().replaceFirst(RegExp(r'\.0+$'), '');

  String _money(num value) => AppNumberFormat.amount(value.toDouble(),
      ref.read(sessionProvider)?.numberFormat ?? 'INTERNATIONAL');

  Future<void> _problem(String message) async {
    if (_alertOpen || !mounted) return;
    FocusScope.of(context).unfocus();
    _alertOpen = true;
    try {
      await showDialog<bool>(
          context: context,
          builder: (_) => DocumentProblemDialog(
              title: 'Check material issue', message: message));
    } finally {
      _alertOpen = false;
    }
  }

  Future<void> _retryAllocation(_IssueLineRow row) async {
    if (_busy || !_lines.contains(row)) return;
    _updatePhone(() => row.candidatesFailed = false);
    await _loadCandidates(row);
  }

  Future<void> _chooseRequisition(Map<String, dynamic> req, bool checked) async {
    if (!_editable || _busy) return;
    _updatePhone(() => _selecting = true);
    try {
      await _toggleRequisition(req, checked);
    } finally {
      if (mounted) _updatePhone(() => _selecting = false);
    }
  }

  Future<void> _refreshRequisitions() async {
    if (!_editable || _busy || _locationId == null) return;
    final session = ref.read(sessionProvider)!;
    _updatePhone(() => _selecting = true);
    try {
      final rows = await _ds.getFulfillableRequisitions(
          clientId: session.clientId,
          companyId: session.companyId,
          locationId: _locationId!);
      if (mounted) _updatePhone(() => _pendingRequisitions = rows);
    } catch (e, st) {
      AppLogger.error('MaterialIssueLoadRequisitions', e, st);
      if (mounted) {
        await _problem(
            ErrorPresenter.format(e, action: 'load approved requisitions'));
      }
    } finally {
      if (mounted) _updatePhone(() => _selecting = false);
    }
  }

  Future<bool?> _confirmApproval() async {
    if (_dirty) {
      await _problem('Save your changes before approving this issue.');
      return false;
    }
    final issuing = _lines.where((l) => l.baseQty > 0).length;
    return drawer<bool>(
        context,
        'Approve material issue',
        (c) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  DocumentPair('Issue', _issueNo!),
                  DocumentPair('Requisitions',
                      _selectedRequisitionKeys.map((k) => k.split('|').first).join(', ')),
                  DocumentPair('Items', '$issuing'),
                  space,
                  const DocumentNote(
                      'Approval takes the stock out of this location and posts the consumption expense. You cannot edit the issue afterwards.'),
                  space,
                  DocumentAction('Approve issue', () => Navigator.pop(c, true),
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
      await _approveIssue();
    } else {
      await _saveDraft();
    }
    if (mounted && _actionError != null) await _problem(_actionError!);
  }
}

class _IssuePhone extends StatelessWidget {
  const _IssuePhone(
      {required this.page,
      required this.save,
      required this.approve,
      required this.loose,
      required this.location});
  final _MaterialIssueEntryScreenState page;
  final bool save, approve, loose;
  final String location;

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
                          : _IssueForm(page, save, loose, location)),
              if (ready) _IssueFooter(page, save, approve),
            ])));
  }
}

class _IssueForm extends StatelessWidget {
  const _IssueForm(this.page, this.edit, this.loose, this.location);
  final _MaterialIssueEntryScreenState page;
  final bool edit, loose;
  final String location;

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
            _IssueTop(page, edit, location),
            space,
            _IssueRequisitions(page, edit),
            space,
            DocumentText('Items · ${page._lines.length}',
                bold: true, size: DocumentUi.title),
            if (page._selecting) const LinearProgressIndicator(),
            if (page._lines.isNotEmpty && edit) ...[
              space,
              const DocumentNote(
                  'What each requisition still needs is filled in. Lower a quantity to issue less now.'),
            ],
            for (final row in page._lines) ...[
              space,
              _IssueItem(page, row, edit, loose, key: ObjectKey(row)),
            ],
            space,
            _IssueDetails(page, edit),
            if (page._loadingVoucherLines) const LinearProgressIndicator(),
            for (final voucher in page._postedVouchers) ...[
              space,
              _IssueVoucher(page, voucher),
            ],
          ])),
    );
  }
}

class _IssueFooter extends StatelessWidget {
  const _IssueFooter(this.page, this.save, this.approve);
  final _MaterialIssueEntryScreenState page;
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
                key: const Key('save_issue'),
                icon: approve ? null : Icons.save_outlined,
                bright: !approve)),
      if (save && approve) gap,
      if (approve)
        Expanded(
            flex: 2,
            child: DocumentAction(page._approving ? 'Approving…' : 'Approve',
                busy ? null : () => page._submit(approve: true),
                key: const Key('approve_issue'),
                bright: true)),
    ]));
  }
}

class _IssueTop extends StatelessWidget {
  const _IssueTop(this.page, this.edit, this.location);
  final _MaterialIssueEntryScreenState page;
  final bool edit;
  final String location;

  @override
  Widget build(BuildContext context) => Column(children: [
        _IssueChoice(
            'Issue date',
            page._displayDate(page._issueDate),
            edit && page._isNew
                ? () => page._pickDate(page._issueDate, (date) {
                      if (page.mounted) {
                        page._change(() => page._issueDate = date);
                      }
                    })
                : null,
            icon: Icons.calendar_today_outlined),
        space,
        DocumentPanel(_IssueChoice('Issue from', location, null),
            color: mint, outline: false),
      ]);
}

class _IssueChoice extends StatelessWidget {
  const _IssueChoice(this.label, this.value, this.tap,
      {this.icon = Icons.expand_more});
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
                  DocumentText(value.isEmpty ? '—' : value,
                      bold: true, color: tap == null ? ink : green, lines: 3),
                ])),
            if (tap != null)
              Icon(icon, size: DocumentUi.smallIcon, color: green),
          ])));
}

class _IssueRequisitions extends StatelessWidget {
  const _IssueRequisitions(this.page, this.edit);
  final _MaterialIssueEntryScreenState page;
  final bool edit;

  @override
  Widget build(BuildContext context) {
    final chosen = page._selectedRequisitionKeys;
    if (!edit) {
      return DocumentPanel(_IssueChoice(
          'Requisitions',
          chosen.map((k) => k.split('|').first).join(', '),
          null));
    }
    final rows = page._pendingRequisitions;
    return DocumentPanel(
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        const Expanded(
            child: DocumentText('Requisitions to issue',
                bold: true, color: green)),
        IconButton(
            key: const Key('issue_refresh_requisitions'),
            tooltip: 'Refresh requisitions',
            onPressed: page._refreshRequisitions,
            icon: const Icon(Icons.refresh, color: green)),
      ]),
      if (rows.isEmpty)
        const DocumentText(
            'No approved requisitions are waiting at this location.',
            color: muted),
      for (final r in rows)
        CheckboxListTile(
            key: ValueKey('issue_requisition_${r['requisition_no']}'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: chosen.contains(page._reqKey(r)),
            onChanged: (v) => page._chooseRequisition(r, v ?? false),
            title: DocumentText(r['requisition_no'] as String, bold: true),
            subtitle: DocumentText(
                [
                  page._displayDate(
                      DateTime.tryParse(r['requisition_date'] as String? ?? '')),
                  if ((r['requested_by'] as String? ?? '').isNotEmpty)
                    r['requested_by'] as String,
                ].join(' · '),
                color: muted,
                size: DocumentUi.label)),
    ]));
  }
}

class _IssueItem extends StatelessWidget {
  const _IssueItem(this.page, this.row, this.edit, this.loose, {super.key});
  final _MaterialIssueEntryScreenState page;
  final _IssueLineRow row;
  final bool edit, loose;

  @override
  Widget build(BuildContext context) {
    final info = [
      row.sourceRequisitionNo,
      if (row.uomLabel?.isNotEmpty == true) row.uomLabel!,
      if (row.uomConversionFactor != 1)
        '${page._units(row.uomConversionFactor)} base units',
    ];
    final usedFor = [
      row.departmentLabel ?? '—',
      row.consumptionAreaLabel ?? '—',
    ].join(' / ');
    final qtyError = page._qtyError(row);
    return DocumentPanel(
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
            child: DocumentText(
                row.productDisplay.isEmpty ? 'Item' : row.productDisplay,
                bold: true,
                size: DocumentUi.title)),
        if (edit)
          IconButton(
              tooltip: 'Remove item',
              onPressed: () {
                page._dirty = true;
                page._removeLine(row);
              },
              icon: const Icon(Icons.close, color: muted)),
      ]),
      DocumentText(info.join(' · '), color: muted),
      DocumentText(usedFor, color: muted),
      if (edit)
        DocumentText(
            'Still needed · ${page._units(row.requisitionRemainingQty)} base units',
            color: green,
            bold: true),
      space,
      _IssueQuantity(page, row, edit, loose),
      if (qtyError != null) ...[
        space,
        DocumentText(qtyError, color: DocumentUi.warning),
      ],
      if ((row.isBatchTracked || row.isSerialTracked) &&
          (edit || row.batchCandidates.isNotEmpty ||
              row.serialCandidates.isNotEmpty)) ...[
        space,
        _IssueAllocation(page, row, edit),
      ],
    ]));
  }
}

class _IssueQuantity extends StatelessWidget {
  const _IssueQuantity(this.page, this.row, this.edit, this.loose);
  final _MaterialIssueEntryScreenState page;
  final _IssueLineRow row;
  final bool edit, loose;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final id = '${row.sourceRequisitionNo}_${row.sourceRequisitionLineSerial}';
        final fields = [
          _IssueInput(page, loose ? 'Issue pack' : 'Issue quantity',
              row.qtyPackCtrl, edit,
              key: ValueKey('issue_pack_$id')),
          if (loose)
            _IssueInput(page, 'Issue loose', row.qtyLooseCtrl, edit,
                key: ValueKey('issue_loose_$id')),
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

class _IssueInput extends StatelessWidget {
  const _IssueInput(this.page, this.label, this.controller, this.edit,
      {super.key, this.numeric = true});
  final _MaterialIssueEntryScreenState page;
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

class _IssueAllocation extends StatelessWidget {
  const _IssueAllocation(this.page, this.row, this.edit);
  final _MaterialIssueEntryScreenState page;
  final _IssueLineRow row;
  final bool edit;
  @override
  Widget build(BuildContext context) {
    if (row.candidatesFailed) {
      return TextButton.icon(
          onPressed: () => page._retryAllocation(row),
          icon: const Icon(Icons.refresh),
          label: const Text('Retry allocation'));
    }
    if (!row.candidatesLoaded) return const LinearProgressIndicator();
    final batch = row.isBatchTracked;
    final done = batch
        ? (row.batchQtySum - row.baseQty).abs() < 0.0001
        : row.selectedSerialCount == row.baseQty.round();
    final progress = batch
        ? '${page._units(row.batchQtySum)} of ${page._units(row.baseQty)}'
        : '${row.selectedSerialCount} of ${page._units(row.baseQty)}';
    final error = edit ? page._batchSerialError(row) : null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
            child: DocumentText(batch ? 'Batches' : 'Serial numbers',
                bold: true, color: green)),
        DocumentText(progress,
            bold: true, color: done ? green : DocumentUi.warning),
      ]),
      if (row.batchCandidates.isEmpty && row.serialCandidates.isEmpty)
        const DocumentText('Nothing in stock at this location', color: muted),
      for (final b in row.batchCandidates) ...[
        space,
        DocumentText(
            [
              b.batchNo,
              if (b.expiryDate != null) 'Expires ${b.expiryDate}',
            ].join(' · '),
            bold: true),
        if (edit && !b.balanceKnown)
          const DocumentText('Stock is checked when you are back online',
              color: muted)
        else if (edit)
          DocumentText(
              b.allocatedQty > b.availableBalance + 0.0001
                  ? 'Only ${page._units(b.availableBalance)} in stock'
                  : 'In stock · ${page._units(b.availableBalance)}',
              color: b.allocatedQty > b.availableBalance + 0.0001
                  ? DocumentUi.warning
                  : muted,
              bold: b.allocatedQty > b.availableBalance + 0.0001),
        space,
        _IssueInput(page, 'Issue base quantity', b.qtyCtrl, edit,
            key: ValueKey('issue_batch_${row.productId}_${b.batchNo}')),
      ],
      for (final s in row.serialCandidates)
        CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: DocumentText(s.serialNo),
            value: s.selected,
            onChanged: edit
                ? (v) => page._change(() => s.selected = v ?? false)
                : null),
      if (error != null) DocumentText(error, color: DocumentUi.warning),
    ]);
  }
}

class _IssueDetails extends StatelessWidget {
  const _IssueDetails(this.page, this.edit);
  final _MaterialIssueEntryScreenState page;
  final bool edit;
  @override
  Widget build(BuildContext context) => DocumentSection(
      Icons.notes_outlined,
      'Issue details',
      Padding(
          padding: DocumentUi.inset,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _IssueInput(page, 'Remarks', page._remarksCtrl, edit,
                numeric: false),
            if (page._preparedByName != null)
              DocumentPair('Prepared by', page._preparedByName!),
            if (page._authorisedByName != null)
              DocumentPair('Approved by', page._authorisedByName!),
          ])),
      note: page._remarksCtrl.text);
}

class _IssueVoucher extends StatelessWidget {
  const _IssueVoucher(this.page, this.voucher);
  final _MaterialIssueEntryScreenState page;
  final Map<String, dynamic> voucher;
  @override
  Widget build(BuildContext context) {
    final number = voucher['trans_no'] as String;
    final lines = page._voucherLines[number] ?? const [];
    num total(String nature) => lines
        .where((l) => l['trans_nature'] == nature)
        .fold<num>(0, (s, l) => s + (l['trans_amount'] as num? ?? 0));
    return DocumentSection(
        Icons.receipt_long_outlined,
        'Voucher · $number',
        Padding(
            padding: DocumentUi.inset,
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final l in lines) ...[
                    DocumentText(
                        '[${l['account']?['account_code'] ?? '—'}] ${l['account']?['account_name'] ?? ''}',
                        bold: true),
                    DocumentPair.amount(
                        l['trans_nature'] == 'DR' ? 'Debit' : 'Credit',
                        page._money(l['trans_amount'] as num? ?? 0)),
                    const Divider(),
                  ],
                  DocumentPair.amount('Total debit', page._money(total('DR'))),
                  DocumentPair.amount('Total credit', page._money(total('CR'))),
                ])),
        note:
            '${voucher['voucher_type_code'] ?? ''} · ${voucher['trans_date'] ?? ''}');
  }
}
