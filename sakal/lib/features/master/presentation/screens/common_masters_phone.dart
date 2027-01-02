part of 'common_masters_screen.dart';

extension _CommonMastersPhoneActions on _CommonMastersScreenState {
  Future<void> _pickTypeTouch() async {
    final t = await DocumentPicker<CommonMasterTypeModel>(
            rows: _types, title: 'Master type', label: (t) => t.typeName)
        .pick(context);
    if (t != null && mounted) await _selectType(t.id);
  }

  /// Opens a record (or a new one) in a bottom sheet; saving stays inside the
  /// sheet so a server error keeps what was typed.
  Future<void> _openRecordTouch(CommonMasterModel? master, {required bool editable}) async {
    final typeId = _selectedTypeId;
    if (typeId == null) return;
    final typeName = _selectedTypeName;
    final state = master == null
        ? _EditState()
        : _EditState(
            desc: master.description,
            shortName: master.shortName ?? '',
            sortOrder: master.sortOrder.toString(),
            isActive: master.isActive);
    final saved = await drawer<bool>(
        context,
        master == null ? 'New ${typeName.toLowerCase()}' : (editable ? 'Edit ${typeName.toLowerCase()}' : typeName),
        (_) => _RecordSheet(page: this, state: state, master: master, typeId: typeId, editable: editable));
    _retired.add(state);
    if (saved == true && mounted) {
      final name = state.descCtrl.text.trim();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(master == null ? '$name added.' : '$name saved.'),
        backgroundColor: pine,
        behavior: SnackBarBehavior.floating,
      ));
    }
  }
}

class _CommonMastersPhone extends StatelessWidget {
  const _CommonMastersPhone(this.page);
  final _CommonMastersScreenState page;

  @override
  Widget build(BuildContext context) {
    final offline = page.ref.read(sessionProvider)?.offlineMode ?? false;
    if (page._loadingTypes) return const DocumentLoading();
    if (page._types.isEmpty) {
      return page._error != null
          ? DocumentLoadProblem(page._error!, page._loadTypes)
          : const Padding(
              padding: EdgeInsets.all(DocumentUi.edge),
              child: DocumentNote('No master types are set up for this company. '
                  'Ask your administrator to enable the lookup lists you need.'));
    }
    final typeName = page._selectedTypeName;
    final searching = page._searchCtrl.text.trim().isNotEmpty;
    final Widget content;
    if (page._loadingMasters && page._masters.isEmpty) {
      content = const DocumentLoading();
    } else if (page._error != null && page._masters.isEmpty) {
      content = DocumentLoadProblem(page._error!, () => page._loadMasters(reset: true));
    } else {
      content = DocumentResults<CommonMasterModel>(
        rows: page._masters,
        summary: page._hasMore
            ? '${page._masters.length} ${typeName.toLowerCase()} records loaded'
            : "${page._masters.length} ${page._masters.length == 1 ? 'record' : 'records'}",
        empty: searching ? 'No matching $typeName records' : 'No $typeName records yet',
        emptyIcon: Icons.list_alt_outlined,
        refresh: () => page._loadMasters(reset: true),
        clear: searching ? page._searchCtrl.clear : null,
        item: (m) => _MasterCard(page, m, editable: page.canEdit && !offline),
        footer: page._hasMore
            ? Padding(
                padding: const EdgeInsets.only(top: DocumentUi.sm),
                child: page._loadingMasters
                    ? const Center(child: CircularProgressIndicator(color: green))
                    : DocumentAction('Load more', page._loadMasters, key: const Key('common_masters_more')))
            : null,
      );
    }
    return DocumentWorkspace(
        child: MobileDocumentList(
      search: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: DocumentUi.inset.copyWith(top: DocumentUi.md),
          child: DocumentPanel(
              Row(children: [
                Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const DocumentText('Master type', size: DocumentUi.label, color: muted),
                  DocumentText(typeName, bold: true, color: green, lines: 2),
                ])),
                const Icon(Icons.expand_more, color: green),
              ]),
              key: const Key('common_masters_type'),
              tap: page._saving ? null : page._pickTypeTouch),
        ),
        DocumentSearch(
            searchKey: const Key('common_masters_search'),
            hint: 'Search $typeName',
            search: page._searchCtrl),
      ]),
      tabs: const SizedBox.shrink(),
      newKey: const Key('common_masters_new'),
      newLabel: 'Add ${typeName.toLowerCase()}',
      create: page.canAdd && !offline ? () => page._openRecordTouch(null, editable: true) : null,
      content: content,
    ));
  }
}

class _MasterCard extends StatelessWidget {
  const _MasterCard(this.page, this.m, {required this.editable});
  final _CommonMastersScreenState page;
  final CommonMasterModel m;
  final bool editable;

  @override
  Widget build(BuildContext context) => DocumentPanel(
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          DocumentText(m.description, bold: true, lines: 2, size: DocumentUi.title, color: m.isActive ? ink : muted),
          DocumentText(
              [if (m.shortName != null && m.shortName!.isNotEmpty) m.shortName!, 'Order ${m.sortOrder}'].join('  ·  '),
              color: muted,
              size: DocumentUi.label),
          if (!m.isActive) ...[
            const SizedBox(height: DocumentUi.xs),
            const DocumentBadge('Inactive', fg: muted, bg: DocumentUi.faint),
          ],
        ])),
        Icon(editable ? Icons.chevron_right_rounded : Icons.visibility_outlined, color: muted),
      ]),
      key: ValueKey('common_master_${m.id}'),
      tap: () => page._openRecordTouch(m, editable: editable));
}

class _RecordSheet extends StatefulWidget {
  const _RecordSheet(
      {required this.page, required this.state, required this.master, required this.typeId, required this.editable});
  final _CommonMastersScreenState page;
  final _EditState state;
  final CommonMasterModel? master;
  final String typeId;
  final bool editable;

  @override
  State<_RecordSheet> createState() => _RecordSheetState();
}

class _RecordSheetState extends State<_RecordSheet> {
  String? _problem;
  bool _saving = false;

  Future<void> _save() async {
    if (_saving) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _problem = null;
    });
    final problem = await widget.page._saveRecord(widget.state, widget.master, widget.typeId);
    if (!mounted) return;
    if (problem == null) {
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      _saving = false;
      _problem = problem;
    });
  }

  Widget _input(String label, TextEditingController c, {Key? key, bool number = false}) => TextField(
      key: key,
      controller: c,
      readOnly: !widget.editable,
      keyboardType: number ? TextInputType.number : TextInputType.text,
      inputFormatters: number ? [FilteringTextInputFormatter.digitsOnly] : null,
      textInputAction: TextInputAction.next,
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
          labelText: label,
          border: DocumentUi.input,
          floatingLabelBehavior: FloatingLabelBehavior.always,
          contentPadding: const EdgeInsets.all(DocumentUi.md)));

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final edit = widget.editable;
    return AbsorbPointer(
      absorbing: _saving,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        _input(edit ? 'Description *' : 'Description', s.descCtrl, key: const Key('common_master_description')),
        space,
        LayoutBuilder(builder: (context, box) {
          final pair = box.maxWidth >= MediaQuery.textScalerOf(context).scale(DocumentUi.target * 5);
          final shortName = _input('Short name', s.shortNameCtrl, key: const Key('common_master_short'));
          final order = _input('Sort order', s.sortOrderCtrl, key: const Key('common_master_order'), number: true);
          return pair
              ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(flex: 2, child: shortName),
                  gap,
                  Expanded(child: order),
                ])
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [shortName, space, order]);
        }),
        SwitchListTile.adaptive(
            key: const Key('common_master_active'),
            contentPadding: EdgeInsets.zero,
            title: const DocumentText('Active', bold: true),
            subtitle: const DocumentText('Inactive values are no longer offered on new records.',
                color: muted, size: DocumentUi.label),
            value: s.isActive,
            onChanged: edit ? (v) => setState(() => s.isActive = v) : null),
        if (!edit) const DocumentNote('You can view this record but not change it.'),
        if (_problem != null) DocumentNote(_problem!),
        space,
        if (edit)
          DocumentAction(_saving ? 'Saving…' : 'Save', _saving || !s.isValid ? null : _save,
              key: const Key('common_master_save'), icon: Icons.save_outlined, bright: true),
        TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context, false),
            child: Text(edit ? 'Cancel' : 'Close')),
      ]),
    );
  }
}
