part of 'item_categories_screen.dart';

extension _CategoriesTouch on _ItemCategoriesScreenState {
  bool get _offline => ref.read(sessionProvider)?.offlineMode ?? false;

  ItemCategoryModel? _byId(String? id) => id == null ? null : _flat.where((c) => c.id == id).firstOrNull;

  /// Root-to-node chain, used for the breadcrumb and search results.
  List<ItemCategoryModel> _pathOf(ItemCategoryModel node) {
    final path = <ItemCategoryModel>[node];
    var parent = _byId(node.parentId);
    while (parent != null && path.length < 8) {
      path.insert(0, parent);
      parent = _byId(parent.parentId);
    }
    return path;
  }

  String _pathText(ItemCategoryModel node) => _pathOf(node).map((c) => c.categoryName).join(' › ');

  void _edit(VoidCallback update) => _updatePhone(() {
        update();
        _dirty = true;
      });

  Future<void> _closeTouch() async {
    if (_saving) return;
    if (_dirty && !await confirmMasterDiscard(context, 'this category')) return;
    if (!mounted) return;
    _dirty = false;
    _closePanel();
  }

  Future<void> _pickParent() async {
    final level = (_formLevel ?? 2) - 1;
    final options = _flat.where((c) => c.levelNo == level && c.id != _editNode?.id).toList();
    if (options.isEmpty) {
      _showMsg('Add a ${_levelLabel(level).toLowerCase()} first.');
      return;
    }
    final p = await DocumentPicker<ItemCategoryModel>(
            rows: options, title: 'Parent ${_levelLabel(level).toLowerCase()}', label: _pathText)
        .pick(context);
    if (p != null && mounted) _edit(() => _formParentId = p.id);
  }
}

class _CategoriesPhone extends StatelessWidget {
  const _CategoriesPhone(this.page);
  final _ItemCategoriesScreenState page;

  @override
  Widget build(BuildContext context) {
    final form = page._panelMode != 'none';
    return PopScope(
        canPop: !form && page._branchId == null,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          if (form) {
            page._closeTouch();
          } else {
            page._updatePhone(() => page._branchId = page._byId(page._branchId)?.parentId);
          }
        },
        child: form ? _CategoryForm(page) : _CategoryBrowser(page));
  }
}

class _CategoryBrowser extends StatelessWidget {
  const _CategoryBrowser(this.page);
  final _ItemCategoriesScreenState page;

  @override
  Widget build(BuildContext context) {
    if (page._loading) return const DocumentLoading();
    if (page._error != null && page._flat.isEmpty && page._levels.isEmpty) {
      return DocumentLoadProblem(page._error!, page._load);
    }
    if (page._levels.isEmpty) {
      return const Padding(
          padding: EdgeInsets.all(DocumentUi.edge),
          child: DocumentNote('Set up the category levels first, under Setup, Category levels.'));
    }
    final q = page._searchCtrl.text.trim().toLowerCase();
    final branch = page._byId(page._branchId);
    final List<ItemCategoryModel> rows;
    if (q.isNotEmpty) {
      rows = page._flat.where((c) => page._pathText(c).toLowerCase().contains(q)).toList();
    } else {
      rows = [...(branch == null ? page._roots : (page._childMap[branch.id] ?? const <ItemCategoryModel>[]))]
        ..sort((a, b) => a.sortOrder != b.sortOrder
            ? a.sortOrder.compareTo(b.sortOrder)
            : a.categoryName.toLowerCase().compareTo(b.categoryName.toLowerCase()));
    }
    final childLevel = branch == null ? 1 : branch.levelNo + 1;
    final canCreate = page.canAdd && !page._offline && childLevel <= page._maxLevel && q.isEmpty;
    return MasterRegister<ItemCategoryModel>(
      search: page._searchCtrl,
      hint: 'Search every category',
      header: branch == null || q.isNotEmpty ? null : _Breadcrumb(page, branch),
      rows: rows,
      summary: q.isNotEmpty
          ? '${rows.length} matching'
          : '${rows.length} ${page._levelLabel(childLevel).toLowerCase()}${rows.length == 1 ? '' : ' entries'}',
      empty: q.isNotEmpty ? 'No matching categories' : 'Nothing here yet',
      emptyIcon: Icons.account_tree_outlined,
      loading: false,
      error: null,
      refresh: page._load,
      reset: page._searchCtrl.clear,
      newLabel: 'Add ${page._levelLabel(childLevel).toLowerCase()}',
      create: canCreate ? () => page._openAdd(parent: branch) : null,
      item: (c) {
        final kids = page._childMap[c.id]?.length ?? 0;
        final canOpen = q.isEmpty && (kids > 0 || c.levelNo < page._maxLevel);
        return MasterCard(
          key: ValueKey('category_${c.id}'),
          title: c.categoryName,
          lines: [
            q.isNotEmpty ? page._pathText(c) : page._levelLabel(c.levelNo),
            if (kids > 0) '$kids under it',
          ],
          inactive: !c.isActive,
          tap: canOpen ? () => page._updatePhone(() => page._branchId = c.id) : () => page._openEdit(c),
          trailing: canOpen
              ? Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton(
                      key: ValueKey('category_edit_${c.id}'),
                      tooltip: 'Open ${c.categoryName}',
                      onPressed: () => page._openEdit(c),
                      icon: const Icon(Icons.edit_outlined, color: green)),
                  const Icon(Icons.chevron_right_rounded, color: muted),
                ])
              : null,
        );
      },
    );
  }
}

class _Breadcrumb extends StatelessWidget {
  const _Breadcrumb(this.page, this.branch);
  final _ItemCategoriesScreenState page;
  final ItemCategoryModel branch;
  @override
  Widget build(BuildContext context) {
    final path = page._pathOf(branch);
    return Wrap(spacing: DocumentUi.xs, runSpacing: DocumentUi.xs, crossAxisAlignment: WrapCrossAlignment.center, children: [
      ActionChip(
          key: const Key('category_top'),
          avatar: const Icon(Icons.home_outlined, size: DocumentUi.smallIcon),
          label: const Text('All'),
          onPressed: () => page._updatePhone(() => page._branchId = null)),
      for (final c in path) ...[
        const Icon(Icons.chevron_right, size: DocumentUi.smallIcon, color: muted),
        ActionChip(label: Text(c.categoryName), onPressed: () => page._updatePhone(() => page._branchId = c.id)),
      ],
    ]);
  }
}

class _CategoryForm extends StatelessWidget {
  const _CategoryForm(this.page);
  final _ItemCategoriesScreenState page;

  @override
  Widget build(BuildContext context) {
    final edit = page._panelMode == 'edit';
    final editable = (edit ? page.canEdit : page.canAdd) && !page._offline;
    final level = page._formLevel ?? 1;
    final parent = page._byId(page._formParentId);
    final node = page._editNode;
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
                          DocumentPair('Level', '$level · ${page._levelLabel(level)}'),
                          if (level > 1)
                            MasterChoice('Parent ${page._levelLabel(level - 1).toLowerCase()}',
                                parent == null ? '' : page._pathText(parent), editable ? page._pickParent : null,
                                key: const Key('category_parent')),
                          MasterInput('Name', page._nameCtrl,
                              key: const Key('category_name'),
                              required: true,
                              locked: !editable,
                              onChanged: (_) => page._dirty = true),
                          MasterPair(
                              MasterInput('Short name', page._shortCtrl,
                                  locked: !editable, onChanged: (_) => page._dirty = true),
                              MasterInput('Sort order', page._sortCtrl,
                                  number: true, locked: !editable, onChanged: (_) => page._dirty = true)),
                          MasterSwitch('Active', page._formActive,
                              editable ? (v) => page._edit(() => page._formActive = v) : null,
                              note: 'Inactive categories cannot be chosen on new products.'),
                        ]),
                        color: mint,
                        outline: false),
                    if (page._flagTypes.any((f) => f.isActive)) ...[
                      space,
                      MasterSection(Icons.flag_outlined, 'Flags', [
                        for (final ft in page._flagTypes.where((f) => f.isActive))
                          MasterSwitch(ft.flagLabel, page._formFlags[ft.flagKey] ?? ft.defaultValue,
                              editable ? (v) => page._edit(() => page._formFlags[ft.flagKey] = v) : null,
                              note: ft.description),
                      ], note: edit ? 'Changing flags asks whether to update the categories under this one.' : null),
                    ],
                    if (edit && node != null && page.canEdit && !page._offline) ...[
                      space,
                      Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                              key: const Key('category_delete'),
                              onPressed: () => page._delete(node),
                              icon: const Icon(Icons.delete_outline, color: DocumentUi.warning),
                              label: const Text('Delete category'))),
                    ],
                  ]))),
      DocumentBottom(Row(children: [
        Expanded(
            child: DocumentAction('Close', page._saving ? null : page._closeTouch,
                key: const Key('category_close'), icon: Icons.close)),
        if (editable) ...[
          gap,
          Expanded(
              flex: 2,
              child: DocumentAction(page._saving ? 'Saving…' : 'Save', page._saving ? null : page._save,
                  key: const Key('master-save'), icon: Icons.save_outlined, bright: true)),
        ],
      ])),
    ]));
  }
}
