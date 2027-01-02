part of 'additional_charges_screen.dart';

extension _ChargesTouch on _AdditionalChargesScreenState {
  bool get _offline => ref.read(sessionProvider)?.offlineMode ?? false;

  Future<void> _openTouch(Map<String, dynamic>? existing) async {
    final editable = (existing == null ? canAdd : canEdit) && !_offline;
    final saved = await showMasterEditor(
        context,
        existing == null ? 'New charge type' : (existing['charge_name'] as String? ?? 'Charge type'),
        (_) => _ChargeDialog(
              existing: existing,
              taxes: _taxes,
              sheet: true,
              readOnly: !editable,
              onSave: (payload) => _save(payload, existing: existing),
            ));
    if (saved && mounted) showMasterSaved(context, 'Charge type saved.');
  }

  String _defaultText(Map<String, dynamic> row) {
    final isPct = row['amount_or_percent'] == 'PERCENT';
    final v = isPct ? row['default_percent'] : row['default_amount'];
    if (v == null) return 'No default';
    return isPct ? 'Default ${(v as num).toStringAsFixed(2)}%' : 'Default ${(v as num).toStringAsFixed(2)}';
  }
}

class _ChargesPhone extends StatelessWidget {
  const _ChargesPhone(this.page);
  final _AdditionalChargesScreenState page;

  static const _applies = {'SALES': 'Sales', 'PURCHASE': 'Purchase', 'BOTH': 'Sales and purchase'};

  @override
  Widget build(BuildContext context) {
    final q = page._searchCtrl.text.trim().toLowerCase();
    bool status(Map<String, dynamic> r) => switch (page._statusTab) {
          'ACTIVE' => r['is_active'] as bool? ?? true,
          'INACTIVE' => !(r['is_active'] as bool? ?? true),
          _ => true,
        };
    final rows = page._rows
        .where(status)
        .where((r) =>
            q.isEmpty ||
            '${r['charge_code']} ${r['charge_name']}'.toLowerCase().contains(q))
        .toList();
    return MasterRegister<Map<String, dynamic>>(
      search: page._searchCtrl,
      hint: 'Charge code or name',
      rows: rows,
      summary: "${rows.length} ${rows.length == 1 ? 'charge type' : 'charge types'}",
      empty: q.isEmpty && page._statusTab == null ? 'No charge types yet' : 'No matching charge types',
      emptyIcon: Icons.receipt_long_outlined,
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
      newLabel: 'New charge type',
      create: page.canAdd && !page._offline ? () => page._openTouch(null) : null,
      item: (r) {
        final deduct = r['nature'] == 'DEDUCT';
        final taxable = r['is_taxable'] as bool? ?? false;
        final tax = r['tax'] as Map<String, dynamic>?;
        return MasterCard(
          key: ValueKey('charge_${r['id']}'),
          title: r['charge_name'] as String? ?? '',
          lines: [
            '${r['charge_code'] ?? ''}  ·  ${_applies[r['applicable_on']] ?? r['applicable_on'] ?? ''}',
            '${page._defaultText(r)}  ·  ${taxable ? 'Tax ${tax?['tax_code'] ?? '—'}' : 'Not taxable'}',
          ],
          badges: [
            DocumentBadge(deduct ? 'Deducts' : 'Adds',
                fg: deduct ? DocumentUi.warning : green, bg: deduct ? DocumentUi.warningBg : mint),
          ],
          inactive: !(r['is_active'] as bool? ?? true),
          tap: () => page._openTouch(r),
          trailing: page.canEdit && !page._offline
              ? IconButton(
                  key: ValueKey('charge_delete_${r['id']}'),
                  tooltip: 'Delete ${r['charge_name']}',
                  onPressed: () => page._confirmDelete(r),
                  icon: const Icon(Icons.delete_outline, color: DocumentUi.warning))
              : null,
        );
      },
    );
  }
}
