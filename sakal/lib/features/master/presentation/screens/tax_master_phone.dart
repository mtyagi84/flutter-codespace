part of 'tax_master_screen.dart';

class _TaxListPhone extends StatelessWidget {
  const _TaxListPhone(this.page);
  final _TaxMasterScreenState page;

  static const _applies = {'SALES': 'Sales', 'PURCHASE': 'Purchase', 'BOTH': 'Sales and purchase'};

  @override
  Widget build(BuildContext context) {
    final offline = page.ref.read(sessionProvider)?.offlineMode ?? false;
    final q = page._search;
    final rows = page._taxes
        .where((t) =>
            q.isEmpty ||
            t.taxCode.toLowerCase().contains(q) ||
            t.taxName.toLowerCase().contains(q) ||
            t.taxTypeCode.toLowerCase().contains(q))
        .toList();
    return MasterRegister<TaxModel>(
      search: page._searchCtrl,
      hint: 'Tax code, name or type',
      rows: rows,
      summary: "${rows.length} ${rows.length == 1 ? 'tax' : 'taxes'}",
      empty: q.isEmpty ? 'No taxes yet' : 'No matching taxes',
      emptyIcon: Icons.percent_outlined,
      loading: page._loading,
      error: page._error,
      refresh: page._load,
      reset: page._searchCtrl.clear,
      newLabel: 'New tax',
      create: page.canAdd && !offline ? page._openAdd : null,
      item: (t) => MasterCard(
        key: ValueKey('tax_${t.id}'),
        title: t.taxName,
        lines: [
          '${t.taxCode}  ·  ${page._typeName(t.taxTypeCode)}',
          '${page._stdRateLabel(t.id ?? '')}  ·  ${_applies[t.applicableOn] ?? t.applicableOn}',
        ],
        badges: [
          if (t.calculationType == 'COMPOUND') const DocumentBadge('Compound'),
          if (t.isPriceInclusive) const DocumentBadge('Price inclusive'),
          if (t.isReverseCharge) const DocumentBadge('Reverse charge'),
        ],
        inactive: !t.isActive,
        tap: page.canEdit && !offline ? () => page._openEdit(t) : null,
      ),
    );
  }
}
