part of 'tax_groups_screen.dart';

const _applicableLabels = {'SALES': 'Sales', 'PURCHASE': 'Purchase', 'BOTH': 'Sales and purchase'};

extension _TaxGroupsTouch on _TaxGroupsScreenState {
  bool get _offline => ref.read(sessionProvider)?.offlineMode ?? false;

  void _edit(VoidCallback update) => _updatePhone(() {
        update();
        _dirty = true;
      });

  Future<void> _closeTouch() async {
    if (_saving) return;
    if (_dirty && !await confirmMasterDiscard(context, 'this tax group')) return;
    if (!mounted) return;
    _dirty = false;
    _closePanel();
  }

  Future<void> _addMemberTouch() async {
    final already = _members.map((m) => m.taxId).toSet();
    final available = _allTaxes.where((t) => t.id != null && !already.contains(t.id) && t.isActive).toList();
    if (available.isEmpty) {
      _showProblem('Every active tax is already in this group.');
      return;
    }
    final t = await DocumentPicker<TaxModel>(
            rows: available, title: 'Add tax', label: (t) => '[${t.taxCode}] ${t.taxName}', detail: (t) => t.taxTypeCode)
        .pick(context);
    if (t == null || t.id == null || !mounted) return;
    final s = ref.read(sessionProvider)!;
    _edit(() => _members.add(TaxGroupMemberModel(
          clientId: s.clientId,
          companyId: s.companyId,
          taxGroupId: _editing?.id ?? '',
          taxId: t.id!,
          sequenceNo: _members.length + 1,
          taxCode: t.taxCode,
          taxName: t.taxName,
        )));
  }

  void _moveMember(int from, int to) => _edit(() {
        final m = _members.removeAt(from);
        _members.insert(to, m);
        _renumber();
      });
}

class _TaxGroupsPhone extends StatelessWidget {
  const _TaxGroupsPhone(this.page);
  final _TaxGroupsScreenState page;

  @override
  Widget build(BuildContext context) {
    final form = page._panelMode != 'none';
    return PopScope(
        canPop: !form,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) page._closeTouch();
        },
        child: form ? _TaxGroupForm(page) : _TaxGroupList(page));
  }
}

class _TaxGroupList extends StatelessWidget {
  const _TaxGroupList(this.page);
  final _TaxGroupsScreenState page;

  @override
  Widget build(BuildContext context) {
    final q = page._search;
    final rows = page._groups
        .where((g) => q.isEmpty || g.groupCode.toLowerCase().contains(q) || g.groupName.toLowerCase().contains(q))
        .toList();
    return MasterRegister<TaxGroupModel>(
      search: page._searchCtrl,
      hint: 'Group code or name',
      rows: rows,
      summary: "${rows.length} ${rows.length == 1 ? 'group' : 'groups'}",
      empty: q.isEmpty ? 'No tax groups yet' : 'No matching tax groups',
      emptyIcon: Icons.percent_outlined,
      loading: page._loading,
      error: page._error,
      refresh: page._load,
      reset: page._searchCtrl.clear,
      newLabel: 'New tax group',
      create: page.canAdd && !page._offline ? page._openAdd : null,
      item: (g) => MasterCard(
        key: ValueKey('tax_group_${g.id}'),
        title: g.groupName,
        lines: [
          '${g.groupCode}  ·  ${_applicableLabels[g.applicableOn] ?? g.applicableOn}',
          if ((g.description ?? '').isNotEmpty) g.description!,
        ],
        inactive: !g.isActive,
        tap: () => page._openEdit(g),
      ),
    );
  }
}

class _TaxGroupForm extends StatelessWidget {
  const _TaxGroupForm(this.page);
  final _TaxGroupsScreenState page;

  @override
  Widget build(BuildContext context) {
    final edit = page._panelMode == 'edit';
    final editable = (edit ? page.canEdit : page.canAdd) && !page._offline;
    final members = page._members;
    return DocumentWorkspace(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
          child: AbsorbPointer(
              absorbing: page._saving,
              child: ListView(
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: DocumentUi.inset.copyWith(top: DocumentUi.md, bottom: DocumentUi.xl),
                  children: [
                    DocumentPanel(
                        MasterColumn([
                          if (edit)
                            DocumentPair('Group code', page._codeCtrl.text)
                          else
                            MasterInput('Group code', page._codeCtrl,
                                key: const Key('tax_group_code'),
                                required: true,
                                locked: !editable,
                                onChanged: (_) => page._dirty = true),
                          MasterInput('Group name', page._nameCtrl,
                              key: const Key('tax_group_name'),
                              required: true,
                              locked: !editable,
                              onChanged: (_) => page._dirty = true),
                          const DocumentText('Applies to', size: DocumentUi.label, color: muted),
                          Wrap(spacing: DocumentUi.sm, runSpacing: DocumentUi.sm, children: [
                            for (final e in _applicableLabels.entries)
                              ChoiceChip(
                                  key: ValueKey('tax_group_applies_${e.key}'),
                                  label: Text(e.value),
                                  selected: page._selApplicable == e.key,
                                  onSelected: editable ? (_) => page._edit(() => page._selApplicable = e.key) : null),
                          ]),
                          MasterInput('Description', page._descCtrl,
                              lines: 3, locked: !editable, onChanged: (_) => page._dirty = true),
                          MasterInput('Sort order', page._sortCtrl,
                              number: true, locked: !editable, onChanged: (_) => page._dirty = true),
                          MasterSwitch('Active', page._formActive,
                              editable ? (v) => page._edit(() => page._formActive = v) : null),
                        ]),
                        color: mint,
                        outline: false),
                    space,
                    MasterSection(Icons.percent_outlined, 'Taxes in this group', [
                      if (page._membersError != null) ...[
                        DocumentNote(page._membersError!),
                        Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                                onPressed: () => page._loadMembers(page._editing!),
                                icon: const Icon(Icons.refresh),
                                label: const Text('Retry'))),
                      ] else if (page._loadedMembers == null)
                        const Center(child: CircularProgressIndicator(color: green))
                      else ...[
                        if (members.isEmpty) const DocumentText('No taxes yet.', color: muted),
                        for (var i = 0; i < members.length; i++)
                          Padding(
                            key: ValueKey('tax_member_${members[i].taxId}'),
                            padding: const EdgeInsets.only(bottom: DocumentUi.sm),
                            child: Row(children: [
                              DocumentBadge('${i + 1}'),
                              gap,
                              Expanded(
                                  child: DocumentText(
                                      '[${members[i].taxCode}] ${members[i].taxName}',
                                      bold: true,
                                      lines: 2)),
                              if (editable) ...[
                                IconButton(
                                    tooltip: 'Move up',
                                    onPressed: i == 0 ? null : () => page._moveMember(i, i - 1),
                                    icon: const Icon(Icons.arrow_upward)),
                                IconButton(
                                    tooltip: 'Move down',
                                    onPressed: i == members.length - 1 ? null : () => page._moveMember(i, i + 1),
                                    icon: const Icon(Icons.arrow_downward)),
                                IconButton(
                                    key: ValueKey('tax_member_remove_${members[i].taxId}'),
                                    tooltip: 'Remove',
                                    onPressed: () => page._edit(() {
                                          members.removeAt(i);
                                          page._renumber();
                                        }),
                                    icon: const Icon(Icons.close, color: DocumentUi.warning)),
                              ],
                            ]),
                          ),
                        if (editable)
                          Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton.icon(
                                  key: const Key('tax_member_add'),
                                  onPressed: page._addMemberTouch,
                                  icon: const Icon(Icons.add),
                                  label: const Text('Add tax'))),
                      ],
                    ], note: 'Taxes apply in this order. A compound tax must come after the taxes it builds on.'),
                    if (edit && page._editing != null && page.canEdit && !page._offline) ...[
                      space,
                      Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                              onPressed: () => page._deleteGroup(page._editing!),
                              icon: const Icon(Icons.delete_outline, color: DocumentUi.warning),
                              label: const Text('Delete tax group'))),
                    ],
                  ]))),
      DocumentBottom(Row(children: [
        Expanded(
            child: DocumentAction('Close', page._saving ? null : page._closeTouch,
                key: const Key('tax_group_close'), icon: Icons.close)),
        if (editable) ...[
          gap,
          Expanded(
              flex: 2,
              child: DocumentAction(page._saving ? 'Saving…' : 'Save', page._saving ? null : page._saveGroup,
                  key: const Key('master-save'), icon: Icons.save_outlined, bright: true)),
        ],
      ])),
    ]));
  }
}
