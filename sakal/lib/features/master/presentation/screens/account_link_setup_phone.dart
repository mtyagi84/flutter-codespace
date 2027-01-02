part of 'account_link_setup_screen.dart';

class _LinksPhone extends StatelessWidget {
  const _LinksPhone(this.page);
  final _AccountLinkSetupScreenState page;

  @override
  Widget build(BuildContext context) {
    final offline = page.ref.read(sessionProvider)?.offlineMode ?? false;
    final q = page._searchCtrl.text.trim().toLowerCase();
    final rows = page._types.where((t) => q.isEmpty || t.linkName.toLowerCase().contains(q)).toList();
    final canTap = page.canEdit && !offline;
    return MasterRegister<AccountLinkType>(
      search: page._searchCtrl,
      hint: 'Posting type',
      header: offline ? const DocumentNote('Changing account links needs an online connection.') : null,
      rows: rows,
      summary: "${rows.length} posting ${rows.length == 1 ? 'type' : 'types'}",
      empty: q.isEmpty ? 'No posting types found' : 'No matching posting types',
      emptyIcon: Icons.link_outlined,
      loading: page._loading,
      error: page._error,
      refresh: page._load,
      reset: page._searchCtrl.clear,
      newLabel: '',
      create: null,
      item: (t) {
        final level = page._levelByType[t.id];
        final count = page._countByType[t.id] ?? 0;
        final configured = level == null
            ? 'Not configured'
            : level == 'COMPANY'
                ? (count > 0 ? '1 account' : 'No account chosen')
                : '$count assigned';
        return MasterCard(
          key: ValueKey('link_${t.linkKey}'),
          title: t.linkName,
          lines: [configured],
          badges: [
            level == null
                ? const DocumentBadge('Not set', fg: DocumentUi.warning, bg: DocumentUi.warningBg)
                : DocumentBadge(page._levelLabel(level)),
          ],
          tap: canTap ? () => page._openConfigure(t) : null,
        );
      },
    );
  }
}
