part of 'product_flag_types_screen.dart';

extension _FlagsTouch on _ProductFlagTypesScreenState {
  bool get _offline => ref.read(sessionProvider)?.offlineMode ?? false;

  Future<void> _openTouch(ProductFlagTypeModel? existing) async {
    final editable = (existing == null ? canAdd : canEdit) && !_offline;
    final key = TextEditingController(text: existing?.flagKey ?? '');
    final label = TextEditingController(text: existing?.flagLabel ?? '');
    final desc = TextEditingController(text: existing?.description ?? '');
    final sort = TextEditingController(text: existing?.sortOrder.toString() ?? '${_flags.length + 1}');
    var defaultValue = existing?.defaultValue ?? true;
    var active = existing?.isActive ?? true;
    String? problem;
    var busy = false;
    final saved = await showMasterEditor(
        context,
        existing == null ? 'New flag' : existing.flagLabel,
        (c) => StatefulBuilder(
            builder: (c, set) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  MasterInput('Flag key', key,
                      key: const Key('flag_key'),
                      required: existing == null,
                      locked: existing != null || !editable,
                      hint: 'e.g. is_saleable'),
                  DocumentText(
                      existing == null
                          ? 'Lowercase letters, numbers and _. It cannot be changed later.'
                          : 'The key is used by the system and cannot be changed.',
                      color: muted,
                      size: DocumentUi.label),
                  space,
                  MasterInput('Label', label, key: const Key('flag_label'), required: true, locked: !editable),
                  space,
                  MasterInput('Description', desc, lines: 3, locked: !editable),
                  space,
                  MasterInput('Sort order', sort, number: true, locked: !editable),
                  MasterSwitch('On by default', defaultValue, editable ? (v) => set(() => defaultValue = v) : null,
                      note: 'New categories and products start with this value.'),
                  MasterSwitch('Active', active, editable ? (v) => set(() => active = v) : null),
                  if (existing != null && canEdit && !_offline)
                    Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                            key: const Key('flag_delete'),
                            onPressed: busy
                                ? null
                                : () {
                                    Navigator.pop(c, false);
                                    _delete(existing);
                                  },
                            icon: const Icon(Icons.delete_outline, color: DocumentUi.warning),
                            label: const Text('Delete flag'))),
                  MasterSheetActions(
                      busy: busy,
                      problem: problem,
                      canSave: editable,
                      save: () async {
                        final p = _keyProblem(key.text.trim(), existing) ??
                            (label.text.trim().isEmpty ? 'Enter a label.' : null);
                        if (p != null) {
                          set(() => problem = p);
                          return;
                        }
                        set(() {
                          busy = true;
                          problem = null;
                        });
                        final result = await _saveFlag(existing,
                            key: key.text.trim(),
                            label: label.text.trim(),
                            description: desc.text.trim(),
                            sortOrder: int.tryParse(sort.text) ?? 0,
                            defaultValue: defaultValue,
                            active: active);
                        if (!c.mounted) return;
                        if (result == null) {
                          Navigator.pop(c, true);
                        } else {
                          set(() {
                            busy = false;
                            problem = result;
                          });
                        }
                      }),
                ])));
    if (saved && mounted) showMasterSaved(context, '${label.text.trim()} saved.');
  }
}

class _FlagsPhone extends StatelessWidget {
  const _FlagsPhone(this.page);
  final _ProductFlagTypesScreenState page;

  @override
  Widget build(BuildContext context) {
    final flags = page._flags;
    final missing = page._missingDefaults;
    final canAdd = page.canAdd && !page._offline;
    return DocumentWorkspace(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
          child: page._loading
              ? const DocumentLoading()
              : page._error != null && flags.isEmpty
                  ? DocumentLoadProblem(page._error!, page._load)
                  : RefreshIndicator(
                      onRefresh: page._load,
                      child: ListView(padding: DocumentUi.inset.copyWith(top: DocumentUi.md, bottom: DocumentUi.xl), children: [
                        const DocumentNote('Flags appear as on/off settings on every category and product.'),
                        if (page._offline) ...[space, const DocumentNote('Changes need an online connection.')],
                        if (canAdd && missing.isNotEmpty) ...[
                          space,
                          DocumentAction(
                              'Load ${missing.length} standard ${missing.length == 1 ? 'flag' : 'flags'}',
                              page._saving ? null : page._loadDefaults,
                              key: const Key('flags_defaults'),
                              icon: Icons.download_outlined),
                        ],
                        if (flags.isEmpty) ...[space, const DocumentText('No flags yet.', color: muted)],
                        for (final f in flags) ...[
                          space,
                          MasterCard(
                              key: ValueKey('flag_${f.flagKey}'),
                              title: f.flagLabel,
                              lines: [f.flagKey, if ((f.description ?? '').isNotEmpty) f.description!],
                              badges: [DocumentBadge(f.defaultValue ? 'On by default' : 'Off by default')],
                              inactive: !f.isActive,
                              tap: () => page._openTouch(f)),
                        ],
                      ]))),
      if (canAdd)
        DocumentBottom(
            DocumentAction('New flag', () => page._openTouch(null), key: const Key('master-new'), icon: Icons.add)),
    ]));
  }
}
