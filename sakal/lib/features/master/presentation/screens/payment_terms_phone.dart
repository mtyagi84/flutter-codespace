part of 'payment_terms_screen.dart';

class _TermsPhone extends StatelessWidget {
  const _TermsPhone(this.page);
  final _PaymentTermsScreenState page;

  @override
  Widget build(BuildContext context) {
    final offline = page.ref.read(sessionProvider)?.offlineMode ?? false;
    final q = page._searchCtrl.text.trim().toLowerCase();
    bool status(Map<String, dynamic> r) => switch (page._statusTab) {
          'ACTIVE' => r['is_active'] as bool? ?? true,
          'INACTIVE' => !(r['is_active'] as bool? ?? true),
          _ => true,
        };
    final rows = page._rows
        .where(status)
        .where((r) => q.isEmpty || '${r['term_code']} ${r['term_name']} ${r['description'] ?? ''}'.toLowerCase().contains(q))
        .toList();
    return MasterRegister<Map<String, dynamic>>(
      search: page._searchCtrl,
      hint: 'Code, name or description',
      rows: rows,
      summary: "${rows.length} ${rows.length == 1 ? 'payment term' : 'payment terms'}",
      empty: q.isEmpty && page._statusTab == null ? 'No payment terms yet' : 'No matching payment terms',
      emptyIcon: Icons.event_note_outlined,
      loading: page._loading,
      error: page._error,
      refresh: page._load,
      statuses: const {null: 'All', 'ACTIVE': 'Active', 'INACTIVE': 'Inactive'},
      status: page._statusTab,
      onStatus: (s) => page._updatePhone(() => page._statusTab = s),
      reset: () {
        page._updatePhone(() => page._statusTab = null);
        page._searchCtrl.clear();
      },
      newLabel: 'New payment term',
      create: page.canAdd && !offline ? () => page._openDialog() : null,
      item: (r) => MasterCard(
        key: ValueKey('term_${r['id']}'),
        title: r['term_name'] as String? ?? '',
        lines: [r['term_code'] as String? ?? '', r['description'] as String? ?? ''],
        inactive: !(r['is_active'] as bool? ?? true),
        tap: () => page._openDialog(r),
        trailing: page.canEdit && !offline
            ? IconButton(
                key: ValueKey('term_delete_${r['id']}'),
                tooltip: 'Delete ${r['term_name']}',
                onPressed: () => page._confirmDelete(r),
                icon: const Icon(Icons.delete_outline, color: DocumentUi.warning))
            : null,
      ),
    );
  }
}
