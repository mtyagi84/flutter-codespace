part of 'stock_count_review_entry_screen.dart';

extension _ReviewPhoneActions on _StockCountReviewEntryScreenState {
  String _qty(Object? value) =>
      ((value as num?) ?? 0).toString().replaceFirst(RegExp(r'\.0+$'), '');

  Future<void> _problem(String message) async {
    if (_alertOpen || !mounted) return;
    FocusScope.of(context).unfocus();
    _alertOpen = true;
    try {
      await showDialog<bool>(
          context: context,
          builder: (_) => DocumentProblemDialog(
              title: 'Check count review', message: message));
    } finally {
      _alertOpen = false;
    }
  }

  Future<bool?> _confirmApproval() {
    final up = _postableRows.where((r) => r['adjust_flag'] == '+').length;
    final down = _postableRows.length - up;
    final skipped = _exceptionRows.length;
    return drawer<bool>(
        context,
        'Approve count review',
        (c) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_reviewNo != null) DocumentPair('Review', _reviewNo!),
                  DocumentPair('Location', _locationLabel(_locationId)),
                  DocumentPair('Stock as of', _displayDate(_asOfDate)),
                  DocumentPair('Reason', _reasonLabel(_reasonId)),
                  DocumentPair('To post', [
                    if (up > 0) '$up up',
                    if (down > 0) '$down down',
                  ].join(' · ')),
                  space,
                  DocumentNote(skipped == 0
                      ? 'Approval posts one stock adjustment at current cost. It cannot be undone.'
                      : 'Approval posts one stock adjustment at current cost. $skipped unknown serial ${skipped == 1 ? 'number is' : 'numbers are'} skipped and must be sorted out by hand. It cannot be undone.'),
                  space,
                  DocumentAction('Approve review', () => Navigator.pop(c, true),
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
      await _saveDraft();
    }
    if (mounted && _actionError != null) await _problem(_actionError!);
  }

  Future<void> _chooseCount(Map<String, dynamic> count, bool checked) async {
    _actionError = null;
    await _toggleCount(count, checked);
    if (mounted && _actionError != null) await _problem(_actionError!);
  }

  Future<void> _pickLocation() async {
    if (!_editable || _busy || _selectedCountKeys.isNotEmpty) return;
    final result = await DocumentPicker<Map<String, dynamic>>(
        rows: _locations,
        title: 'Location',
        label: (l) => l['location_name'] as String).pick(context);
    if (!mounted || result == null || _selectedCountKeys.isNotEmpty) return;
    final id = result['id'] as String;
    if (id == _locationId) return;
    _updatePhone(() {
      _locationId = id;
      _availableCounts = [];
    });
    await _loadAvailableCounts();
  }

  Future<void> _pickReason() async {
    if (!_editable || _busy) return;
    final result = await DocumentPicker<Map<String, dynamic>>(
        rows: _reasons,
        title: 'Reason',
        label: (r) => r['description'] as String).pick(context);
    if (mounted && result != null && _editable) {
      _updatePhone(() => _reasonId = result['id'] as String);
    }
  }

  String _reasonLabel(String? id) =>
      _reasons.where((r) => r['id'] == id).firstOrNull?['description']
          as String? ??
      '';

  /// Which submitted counts found this product, and how much each found.
  List<String> _foundIn(Map<String, dynamic> row) => [
        for (final key in _selectedCountKeys)
          for (final l in _countLinesByKey[key] ?? const <Map<String, dynamic>>[])
            if (l['product_id'] == row['product_id'])
              '${key.split('|').first} · ${_qty(l['counted_base_qty'])}',
      ];
}

class _ReviewPhone extends StatelessWidget {
  const _ReviewPhone(
      {required this.page,
      required this.save,
      required this.approve,
      required this.offline});
  final _StockCountReviewEntryScreenState page;
  final bool save, approve, offline;

  @override
  Widget build(BuildContext context) {
    final ready = !page._loading && page._error == null && !offline;
    final Widget body;
    if (offline) {
      body = DocumentLoadProblem(
          'A count review compares counts with live stock, so it needs a connection. Connect and try again.',
          page._init);
    } else if (page._loading) {
      body = const DocumentLoading();
    } else if (page._error != null) {
      body = DocumentLoadProblem(page._error!, page._init);
    } else {
      body = _ReviewForm(page, save);
    }
    return DocumentWorkspace(
        child: SafeArea(
            top: false,
            bottom: false,
            child: Column(children: [
              Expanded(child: body),
              if (ready && (save || approve || !page._isNew))
                _ReviewFooter(page, save, approve),
            ])));
  }
}

class _ReviewForm extends StatelessWidget {
  const _ReviewForm(this.page, this.edit);
  final _StockCountReviewEntryScreenState page;
  final bool edit;

  @override
  Widget build(BuildContext context) {
    final rows = page._postableRows;
    final exceptions = page._exceptionRows;
    return AbsorbPointer(
      absorbing: page._saving || page._approving,
      child: CustomScrollView(slivers: [
        SliverPadding(
          padding: DocumentUi.inset.copyWith(top: DocumentUi.md),
          sliver: SliverList.list(children: [
            _ReviewTop(page, edit),
            space,
            _ReviewCounts(page, edit),
            space,
            _ReviewSummary(page),
            if (page._refreshingVariance) const LinearProgressIndicator(),
            if (exceptions.isNotEmpty) ...[
              space,
              _ReviewExceptions(page, exceptions),
            ],
            if (rows.isNotEmpty) ...[
              space,
              DocumentText('Differences · ${rows.length}',
                  bold: true, size: DocumentUi.title),
            ],
          ]),
        ),
        SliverPadding(
          padding: DocumentUi.inset,
          sliver: SliverList.builder(
              itemCount: rows.length,
              itemBuilder: (context, i) => Padding(
                  padding: const EdgeInsets.only(top: DocumentUi.md),
                  child: _ReviewItem(page, rows[i]))),
        ),
        SliverPadding(
          padding:
              DocumentUi.inset.copyWith(top: DocumentUi.md, bottom: DocumentUi.xl),
          sliver: SliverToBoxAdapter(child: _ReviewDetails(page, edit)),
        ),
      ]),
    );
  }
}

class _ReviewTop extends StatelessWidget {
  const _ReviewTop(this.page, this.edit);
  final _StockCountReviewEntryScreenState page;
  final bool edit;

  @override
  Widget build(BuildContext context) => Column(children: [
        Row(children: [
          Expanded(
              child: _ReviewChoice(
                  'Review date',
                  page._displayDate(page._reviewDate),
                  edit && page._isNew
                      ? () => page._pickDate(page._reviewDate,
                          (d) => page._updatePhone(() => page._reviewDate = d))
                      : null,
                  icon: Icons.calendar_today_outlined)),
          gap,
          Expanded(
              child: _ReviewChoice(
                  'Stock as of',
                  page._displayDate(page._asOfDate),
                  edit && !page._busy
                      ? () => page._pickDate(page._asOfDate, page._onAsOfDateChanged)
                      : null,
                  key: const Key('review_as_of'),
                  icon: Icons.calendar_today_outlined)),
        ]),
        space,
        DocumentPanel(
            Row(children: [
              Expanded(
                  child: _ReviewChoice(
                      'Location',
                      page._locationLabel(page._locationId),
                      edit && page._selectedCountKeys.isEmpty
                          ? page._pickLocation
                          : null,
                      key: const Key('review_location'))),
              gap,
              Expanded(
                  child: _ReviewChoice('Reason', page._reasonLabel(page._reasonId),
                      edit ? page._pickReason : null,
                      key: const Key('review_reason'))),
            ]),
            color: mint,
            outline: false),
      ]);
}

class _ReviewChoice extends StatelessWidget {
  const _ReviewChoice(this.label, this.value, this.tap,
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

class _ReviewCounts extends StatelessWidget {
  const _ReviewCounts(this.page, this.edit);
  final _StockCountReviewEntryScreenState page;
  final bool edit;

  @override
  Widget build(BuildContext context) {
    final chosen = page._selectedCountKeys;
    if (!edit) {
      return DocumentPanel(_ReviewChoice('Counts reviewed',
          chosen.map((k) => k.split('|').first).join(', '), null));
    }
    final counts = page._availableCounts;
    return DocumentPanel(
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        const Expanded(
            child: DocumentText('Submitted counts', bold: true, color: green)),
        IconButton(
            key: const Key('review_refresh_counts'),
            tooltip: 'Refresh counts',
            onPressed: page._busy ? null : page._loadAvailableCounts,
            icon: const Icon(Icons.refresh, color: green)),
      ]),
      if (counts.isEmpty)
        const DocumentText('No submitted counts are waiting at this location.',
            color: muted),
      for (final c in counts)
        CheckboxListTile(
            key: ValueKey('review_count_${c['count_no']}'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: chosen.contains(page._countKey(c)),
            onChanged: page._busy
                ? null
                : (v) => page._chooseCount(c, v ?? false),
            title: DocumentText(c['count_no'] as String, bold: true),
            subtitle: DocumentText(
                [
                  page._displayDate(
                      DateTime.tryParse(c['count_date'] as String? ?? '')),
                  if ((c['remarks'] as String? ?? '').isNotEmpty)
                    c['remarks'] as String,
                ].join(' · '),
                color: muted,
                size: DocumentUi.label)),
    ]));
  }
}

class _ReviewSummary extends StatelessWidget {
  const _ReviewSummary(this.page);
  final _StockCountReviewEntryScreenState page;

  @override
  Widget build(BuildContext context) {
    if (page._variance.isEmpty) {
      return DocumentNote(page._selectedCountKeys.isEmpty
          ? 'Choose the submitted counts to compare with system stock.'
          : 'No differences found.');
    }
    final rows = page._postableRows;
    final up = rows.where((r) => r['adjust_flag'] == '+').length;
    Widget stat(String label, int value, Color color) => Expanded(
            child: Column(children: [
          DocumentText('$value',
              bold: true, size: DocumentUi.heading, color: color),
          DocumentText(label, color: muted, size: DocumentUi.label,
              align: TextAlign.center),
        ]));
    return DocumentPanel(
        Row(children: [
          stat('Up', up, green),
          stat('Down', rows.length - up, DocumentUi.amber),
          stat('Matched', page._matchedRows.length, muted),
          if (page._exceptionRows.isNotEmpty)
            stat('Unknown', page._exceptionRows.length, DocumentUi.warning),
        ]),
        key: const Key('review_summary'));
  }
}

class _ReviewItem extends StatefulWidget {
  const _ReviewItem(this.page, this.row);
  final _StockCountReviewEntryScreenState page;
  final Map<String, dynamic> row;
  @override
  State<_ReviewItem> createState() => _ReviewItemState();
}

class _ReviewItemState extends State<_ReviewItem> {
  bool open = false;

  @override
  Widget build(BuildContext context) {
    final page = widget.page;
    final r = widget.row;
    final up = r['adjust_flag'] == '+';
    final variance = ((r['variance_qty'] as num?) ?? 0).abs();
    final lot = (r['batch_no'] as String?) ?? (r['serial_no'] as String?);
    final found = open ? page._foundIn(r) : const <String>[];
    return DocumentPanel(
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
                child: DocumentText('[${r['product_code']}] ${r['product_name']}',
                    bold: true, size: DocumentUi.title)),
            gap,
            up
                ? DocumentBadge('+${page._qty(variance)}')
                : DocumentBadge('−${page._qty(variance)}',
                    fg: DocumentUi.amber, bg: DocumentUi.amberBg),
          ]),
          if (lot != null)
            DocumentText(r['batch_no'] != null ? 'Batch $lot' : 'Serial $lot',
                color: muted),
          space,
          DocumentPair('Counted', page._qty(r['counted_qty'])),
          DocumentPair('System', page._qty(r['system_qty'])),
          if (open) ...[
            space,
            DocumentText(
                found.isEmpty
                    ? 'No count detail available.'
                    : 'Found in ${found.join(', ')}',
                color: muted),
          ],
        ]),
        tap: () => setState(() => open = !open));
  }
}

class _ReviewExceptions extends StatelessWidget {
  const _ReviewExceptions(this.page, this.rows);
  final _StockCountReviewEntryScreenState page;
  final List<Map<String, dynamic>> rows;

  @override
  Widget build(BuildContext context) => DocumentPanel(
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Icon(Icons.warning_amber_rounded, color: DocumentUi.warning),
          gap,
          Expanded(
              child: DocumentText(
                  '${rows.length} unknown serial ${rows.length == 1 ? 'number' : 'numbers'}',
                  bold: true,
                  color: DocumentUi.warning)),
        ]),
        const DocumentText(
            'These were counted but the system has no record of them here. They are not posted; sort them out by hand.',
            color: muted),
        for (final r in rows)
          DocumentText(
              '[${r['product_code']}] ${r['product_name']} · ${r['serial_no']}',
              bold: true),
      ]),
      color: DocumentUi.warningBg,
      outline: false);
}

class _ReviewDetails extends StatelessWidget {
  const _ReviewDetails(this.page, this.edit);
  final _StockCountReviewEntryScreenState page;
  final bool edit;
  @override
  Widget build(BuildContext context) => DocumentSection(
      Icons.notes_outlined,
      'Review details',
      Padding(
          padding: DocumentUi.inset,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextFormField(
                controller: page._remarksCtrl,
                readOnly: !edit,
                decoration: const InputDecoration(
                    labelText: 'Remarks',
                    border: DocumentUi.input,
                    floatingLabelBehavior: FloatingLabelBehavior.always,
                    contentPadding: EdgeInsets.all(DocumentUi.md))),
            if (page._postedAdjustmentNo != null)
              DocumentPair('Stock adjustment', page._postedAdjustmentNo!),
            if (page._preparedByName != null)
              DocumentPair('Prepared by', page._preparedByName!),
            if (page._authorisedByName != null)
              DocumentPair('Approved by', page._authorisedByName!),
          ])),
      note: page._postedAdjustmentNo ?? page._remarksCtrl.text);
}

class _ReviewFooter extends StatelessWidget {
  const _ReviewFooter(this.page, this.save, this.approve);
  final _StockCountReviewEntryScreenState page;
  final bool save, approve;

  @override
  Widget build(BuildContext context) {
    final busy = page._busy || page._printing;
    final canSave = save && page._status == 'DRAFT';
    return DocumentBottom(Row(children: [
      if (!page._isNew) page._buildPrintButton(),
      if (!canSave || !approve) ...[
        Expanded(
            child: DocumentText(
                '${page._postableRows.length} to post',
                bold: true,
                lines: 2)),
        gap,
      ],
      if (canSave)
        Expanded(
            flex: 2,
            child: DocumentAction(page._saving ? 'Saving…' : 'Save Draft',
                busy ? null : () => page._submit(),
                key: const Key('save_review'),
                icon: approve ? null : Icons.save_outlined,
                bright: !approve)),
      if (canSave && approve) gap,
      if (approve)
        Expanded(
            flex: 2,
            child: DocumentAction(page._approving ? 'Approving…' : 'Approve',
                busy ? null : () => page._submit(approve: true),
                key: const Key('approve_review'),
                bright: true)),
    ]));
  }
}
