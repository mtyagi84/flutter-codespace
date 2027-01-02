part of 'category_levels_screen.dart';

extension _LevelsTouch on _CategoryLevelsScreenState {
  bool get _offline => ref.read(sessionProvider)?.offlineMode ?? false;

  Future<void> _openTouch(CategoryLevelModel? existing) async {
    final levelNo = _nextNo(existing);
    if (existing == null && levelNo > 4) {
      _showMsg('Maximum 4 levels allowed.');
      return;
    }
    final editable = existing == null ? canAdd : canEdit;
    final label = TextEditingController(text: existing?.levelLabel ?? '');
    var mandatory = existing?.isMandatory ?? (levelNo == 1);
    String? problem;
    var busy = false;
    final saved = await showMasterEditor(
        context,
        existing == null ? 'Add level $levelNo' : 'Level $levelNo',
        (c) => StatefulBuilder(
            builder: (c, set) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  MasterInput('Level $levelNo label', label,
                      key: const Key('level_label'),
                      required: true,
                      locked: !editable || _offline,
                      hint: switch (levelNo) {
                        1 => 'e.g. Department',
                        2 => 'e.g. Category',
                        3 => 'e.g. Sub-category',
                        _ => 'e.g. Segment'
                      }),
                  MasterSwitch(
                      'Mandatory on product',
                      levelNo == 1 || mandatory,
                      levelNo == 1 || !editable || _offline ? null : (v) => set(() => mandatory = v),
                      note: levelNo == 1 ? 'Level 1 is always mandatory.' : 'A product must have this level selected.'),
                  if (existing != null && canEdit && !_offline)
                    Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                            key: const Key('level_delete'),
                            onPressed: busy
                                ? null
                                : () {
                                    Navigator.pop(c, false);
                                    _delete(existing);
                                  },
                            icon: const Icon(Icons.delete_outline, color: DocumentUi.warning),
                            label: const Text('Delete level'))),
                  MasterSheetActions(
                      busy: busy,
                      problem: problem,
                      canSave: editable && !_offline,
                      save: () async {
                        if (label.text.trim().isEmpty) {
                          set(() => problem = 'Enter a label for level $levelNo.');
                          return;
                        }
                        set(() {
                          busy = true;
                          problem = null;
                        });
                        final p = await _saveLevel(existing, levelNo, label.text.trim(), mandatory);
                        if (!c.mounted) return;
                        if (p == null) {
                          Navigator.pop(c, true);
                        } else {
                          set(() {
                            busy = false;
                            problem = p;
                          });
                        }
                      }),
                ])));
    if (saved && mounted) showMasterSaved(context, '${label.text.trim()} saved.');
  }
}

class _LevelsPhone extends StatelessWidget {
  const _LevelsPhone(this.page);
  final _CategoryLevelsScreenState page;

  @override
  Widget build(BuildContext context) {
    final levels = page._levels;
    final canAddLevel = page.canAdd && !page._offline && levels.length < 4;
    return DocumentWorkspace(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
          child: page._loading
              ? const DocumentLoading()
              : page._error != null && levels.isEmpty
                  ? DocumentLoadProblem(page._error!, page._load)
                  : RefreshIndicator(
                      onRefresh: page._load,
                      child: ListView(padding: DocumentUi.inset.copyWith(top: DocumentUi.md, bottom: DocumentUi.xl), children: [
                        const DocumentNote('Up to 4 levels for your item hierarchy, for example Department, '
                            'Category, Sub-category. Level 1 is always required.'),
                        if (page._offline) ...[space, const DocumentNote('Changes need an online connection.')],
                        if (levels.isEmpty) ...[space, const DocumentText('No levels yet.', color: muted)],
                        for (final l in levels) ...[
                          space,
                          MasterCard(
                              key: ValueKey('level_${l.levelNo}'),
                              title: l.levelLabel,
                              lines: ['Level ${l.levelNo}  ·  ${l.isMandatory ? 'Mandatory' : 'Optional'} on product'],
                              inactive: !l.isActive,
                              tap: () => page._openTouch(l)),
                        ],
                      ]))),
      if (canAddLevel)
        DocumentBottom(DocumentAction('Add level ${page._nextNo(null)}', () => page._openTouch(null),
            key: const Key('master-new'), icon: Icons.add)),
    ]));
  }
}
