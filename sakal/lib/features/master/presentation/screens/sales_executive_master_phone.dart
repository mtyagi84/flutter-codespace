part of 'sales_executive_master_screen.dart';

extension _ExecutivePhoneActions on _SalesExecutiveMasterScreenState {
  Future<void> _problem(String message) async {
    if (_alertOpen || !mounted) return;
    FocusScope.of(context).unfocus();
    _alertOpen = true;
    try {
      await showDialog<bool>(
          context: context,
          builder: (_) => DocumentProblemDialog(title: 'Check sales executive', message: message));
    } finally {
      _alertOpen = false;
    }
  }

  /// The phone editor: a bottom sheet that stays open until the details are
  /// valid, so nothing typed is lost.
  Future<void> _openExecutive([SalesExecutive? existing]) async {
    if (_saving) return;
    if (existing == null ? !canAdd : !canEdit) return;
    final code = TextEditingController(text: existing?.employeeCode ?? '');
    final name = TextEditingController(text: existing?.fullName ?? '');
    final phone = TextEditingController(text: existing?.phone ?? '');
    final email = TextEditingController(text: existing?.email ?? '');
    String? linkedUserId = existing?.linkedUserId;
    var active = existing?.isActive ?? true;
    String? problem;
    final users = _linkableUsers(existing);
    String userName(String? id) =>
        users.where((u) => u['id'] == id).firstOrNull?['full_name'] as String? ?? '';
    Widget input(String label, TextEditingController c, Key key, {TextInputType? type}) => Padding(
        padding: const EdgeInsets.only(bottom: DocumentUi.md),
        child: TextField(
            key: key,
            controller: c,
            keyboardType: type,
            decoration: InputDecoration(
                labelText: label,
                border: DocumentUi.input,
                floatingLabelBehavior: FloatingLabelBehavior.always,
                contentPadding: const EdgeInsets.all(DocumentUi.md))));

    final saved = await drawer<bool>(
        context,
        existing == null ? 'New sales executive' : 'Edit sales executive',
        (c) => StatefulBuilder(
            builder: (c, setSheet) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                  input('Employee code *', code, const Key('executive_code')),
                  input('Full name *', name, const Key('executive_name')),
                  input('Phone', phone, const Key('executive_phone'), type: TextInputType.phone),
                  input('Email', email, const Key('executive_email'), type: TextInputType.emailAddress),
                  InkWell(
                    key: const Key('executive_user'),
                    onTap: () async {
                      final u = await DocumentPicker<Map<String, dynamic>>(
                              rows: [const {'id': '', 'full_name': 'No system user'}, ...users],
                              title: 'Linked system user',
                              label: (u) => u['full_name'] as String? ?? '')
                          .pick(c);
                      if (u != null) setSheet(() => linkedUserId = u['id'] == '' ? null : u['id'] as String);
                    },
                    child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: DocumentUi.target),
                        child: Row(children: [
                          Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            const DocumentText('Linked system user', size: DocumentUi.label, color: muted),
                            DocumentText(linkedUserId == null ? 'None — a field rep without a login' : userName(linkedUserId),
                                bold: true, color: green),
                          ])),
                          const Icon(Icons.expand_more, color: green),
                        ])),
                  ),
                  if (existing != null)
                    SwitchListTile.adaptive(
                        key: const Key('executive_active'),
                        contentPadding: EdgeInsets.zero,
                        title: const DocumentText('Active', bold: true),
                        subtitle: const DocumentText('Only active executives can be picked on new documents.',
                            color: muted, size: DocumentUi.label),
                        value: active,
                        onChanged: (v) => setSheet(() => active = v)),
                  if (problem != null) ...[
                    space,
                    DocumentText(problem!, color: DocumentUi.warning, bold: true),
                  ],
                  space,
                  DocumentAction('Save', () {
                    final p = _SalesExecutiveMasterScreenState._entryProblem(code.text, name.text, email.text);
                    if (p != null) {
                      setSheet(() => problem = p);
                    } else {
                      Navigator.pop(c, true);
                    }
                  }, key: const Key('executive_save'), icon: Icons.check),
                  TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
                ])));
    if (saved == true && mounted) {
      final ok = await _save(
          {..._payload(code.text, name.text, phone.text, email.text, linkedUserId), if (existing != null) 'is_active': active},
          id: existing?.id);
      if (ok && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('${name.text.trim()} saved.'), backgroundColor: pine, behavior: SnackBarBehavior.floating));
      }
    }
    _retired.addAll([code, name, phone, email]);
  }
}

class _ExecutiveList extends StatelessWidget {
  const _ExecutiveList({required this.page, required this.rows});
  final _SalesExecutiveMasterScreenState page;
  final List<SalesExecutive> rows;

  @override
  Widget build(BuildContext context) {
    final filtered = page._statusTab != null || page._searchText.isNotEmpty;
    final Widget content;
    if (page._loading) {
      content = const DocumentLoading();
    } else if (page._error != null) {
      content = DocumentLoadProblem(page._error!, page._load);
    } else {
      content = DocumentResults<SalesExecutive>(
        rows: rows,
        summary: "${rows.length} ${rows.length == 1 ? 'sales executive' : 'sales executives'}",
        empty: filtered ? 'No matching sales executives' : 'No sales executives yet',
        emptyIcon: Icons.badge_outlined,
        refresh: page._load,
        clear: !filtered
            ? null
            : () {
                page._searchCtrl.clear();
                page._updatePhone(() => page._statusTab = null);
              },
        item: (r) => _ExecutiveCard(page, r),
      );
    }
    return DocumentWorkspace(
        child: MobileDocumentList(
      search: DocumentSearch(searchKey: const Key('executive_search'), hint: 'Code or name', search: page._searchCtrl),
      tabs: DocumentStatusTabs(
          current: page._statusTab,
          labels: const {null: 'All', 'ACTIVE': 'Active', 'INACTIVE': 'Inactive'},
          change: (v) => page._updatePhone(() => page._statusTab = v)),
      newKey: const Key('new_executive'),
      newLabel: 'New sales executive',
      create: page.canAdd ? () => page._openExecutive() : null,
      content: content,
    ));
  }
}

class _ExecutiveCard extends StatelessWidget {
  const _ExecutiveCard(this.page, this.r);
  final _SalesExecutiveMasterScreenState page;
  final SalesExecutive r;

  @override
  Widget build(BuildContext context) => DocumentPanel(
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const DocumentMark(Icons.badge_outlined),
        gap,
        Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          DocumentText(r.fullName, bold: true, lines: 2, size: DocumentUi.title, color: r.isActive ? ink : muted),
          DocumentText([r.employeeCode, if (r.phone.isNotEmpty) r.phone].join('  ·  '),
              color: muted, size: DocumentUi.label),
          if (r.linkedUserName != null)
            DocumentText('Logs in as ${r.linkedUserName}', color: muted, size: DocumentUi.label),
          const SizedBox(height: DocumentUi.xs),
          r.isActive ? const DocumentBadge('Active') : const DocumentBadge('Inactive', fg: muted, bg: DocumentUi.faint),
        ])),
        if (page.canEdit) const Icon(Icons.chevron_right_rounded, color: muted),
      ]),
      key: ValueKey('executive_${r.id}'),
      tap: page.canEdit ? () => page._openExecutive(r) : null);
}
