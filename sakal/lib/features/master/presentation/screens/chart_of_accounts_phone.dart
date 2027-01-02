part of 'chart_of_accounts_screen.dart';

extension _CoaTouch on _ChartOfAccountsScreenState {
  Map<String, dynamic>? _byId(String? id) => id == null ? null : _accounts.where((a) => a['id'] == id).firstOrNull;

  List<Map<String, dynamic>> _pathOf(Map<String, dynamic> node) {
    final path = [node];
    var parent = _byId(node['parent_id'] as String?);
    while (parent != null && path.length < 12) {
      path.insert(0, parent);
      parent = _byId(parent['parent_id'] as String?);
    }
    return path;
  }

  String _pathText(Map<String, dynamic> node) =>
      _pathOf(node).map((a) => a['account_name'] as String? ?? '').join(' › ');
}

class _CoaPhone extends StatelessWidget {
  const _CoaPhone(this.page);
  final _ChartOfAccountsScreenState page;

  @override
  Widget build(BuildContext context) {
    final offline = page.ref.read(sessionProvider)?.offlineMode ?? false;
    final q = page._searchCtrl.text.trim().toLowerCase();
    final branch = page._byId(page._branchId);
    final List<Map<String, dynamic>> rows;
    if (q.isNotEmpty) {
      rows = page._accounts
          .where((a) =>
              (a['account_code'] as String? ?? '').toLowerCase().contains(q) ||
              (a['account_name'] as String? ?? '').toLowerCase().contains(q))
          .toList();
    } else {
      rows = branch == null ? page._roots : (page._childMap[branch['id'] as String] ?? const []);
    }
    final canAddHere = page.canAdd && !offline && q.isEmpty && (branch == null || branch['posting_allowed'] != true);
    return PopScope(
      canPop: page._branchId == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) page._updatePhone(() => page._branchId = branch?['parent_id'] as String?);
      },
      child: MasterRegister<Map<String, dynamic>>(
        search: page._searchCtrl,
        hint: 'Account code or name',
        header: branch == null || q.isNotEmpty
            ? null
            : Wrap(spacing: DocumentUi.xs, runSpacing: DocumentUi.xs, crossAxisAlignment: WrapCrossAlignment.center, children: [
                ActionChip(
                    key: const Key('coa_top'),
                    avatar: const Icon(Icons.home_outlined, size: DocumentUi.smallIcon),
                    label: const Text('All'),
                    onPressed: () => page._updatePhone(() => page._branchId = null)),
                for (final a in page._pathOf(branch)) ...[
                  const Icon(Icons.chevron_right, size: DocumentUi.smallIcon, color: muted),
                  ActionChip(
                      label: Text(a['account_name'] as String? ?? ''),
                      onPressed: () => page._updatePhone(() => page._branchId = a['id'] as String)),
                ],
              ]),
        rows: rows,
        summary: q.isNotEmpty ? '${rows.length} matching' : "${rows.length} ${rows.length == 1 ? 'account' : 'accounts'}",
        empty: q.isNotEmpty ? 'No matching accounts' : 'Nothing under this group yet',
        emptyIcon: Icons.account_tree_outlined,
        loading: page._loading,
        error: page._error,
        refresh: page._load,
        reset: page._searchCtrl.clear,
        newLabel: branch == null ? 'Add root group' : 'Add under ${branch['account_name']}',
        create: canAddHere ? (branch == null ? page._openAddRoot : () => page._openAdd(branch)) : null,
        item: (a) {
          final id = a['id'] as String;
          final kids = page._childMap[id]?.length ?? 0;
          final group = a['posting_allowed'] != true;
          final canOpen = q.isEmpty && group;
          return MasterCard(
            key: ValueKey('coa_$id'),
            title: a['account_name'] as String? ?? '',
            lines: [
              '${a['account_code'] ?? ''}  ·  ${group ? 'Group' : 'Ledger'}  ·  ${a['account_nature'] ?? ''}',
              if (q.isNotEmpty) page._pathText(a) else if (kids > 0) '$kids under it',
            ],
            badges: [if (a['is_system_fixed'] == true) const DocumentBadge('System')],
            inactive: !(a['is_active'] as bool? ?? true),
            tap: canOpen ? () => page._updatePhone(() => page._branchId = id) : () => page._openEdit(a),
            trailing: canOpen
                ? Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(
                        key: ValueKey('coa_edit_$id'),
                        tooltip: 'Open ${a['account_name']}',
                        onPressed: () => page._openEdit(a),
                        icon: const Icon(Icons.edit_outlined, color: green)),
                    const Icon(Icons.chevron_right_rounded, color: muted),
                  ])
                : null,
          );
        },
      ),
    );
  }
}
