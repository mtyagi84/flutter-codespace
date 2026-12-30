part of 'material_requisition_list_screen.dart';

const _requisitionTabs = <String?, String>{
  null: 'All',
  'DRAFT': 'Draft',
  'APPROVED': 'Approved',
  'PARTIALLY_ISSUED': 'Partial',
  'CLOSED': 'Closed',
};

class _RequisitionList extends StatelessWidget {
  const _RequisitionList({required this.page, required this.rows});
  final _MaterialRequisitionListScreenState page;
  final List<MaterialRequisitionHeader> rows;

  @override
  Widget build(BuildContext context) {
    final count = page._rows.length;
    final filtered = page._filterStatus != null || page._searchText.isNotEmpty;
    final prefix = page._searchText.isEmpty ? '' : '${rows.length} of ';
    return DocumentWorkspace(
        child: MobileDocumentList(
      search: DocumentSearch(
          searchKey: const Key('requisition_search'),
          hint: 'Number, requester, reason or location',
          search: page._searchCtrl),
      tabs: DocumentStatusTabs(
          current: page._filterStatus,
          labels: _requisitionTabs,
          change: page._loading
              ? null
              : (status) {
                  page._filterStatus = status;
                  page._load();
                }),
      newLabel: 'New requisition',
      newKey: const Key('new_requisition'),
      create: page.canAdd ? page._openNew : null,
      content: page._loading
          ? const DocumentLoading()
          : page._error != null
              ? DocumentLoadProblem(
                  'Couldn’t load requisitions. Check your connection and try again.',
                  page._load)
              : DocumentResults<MaterialRequisitionHeader>(
                  rows: rows,
                  summary:
                      "$prefix$count ${count == 1 ? 'requisition' : 'requisitions'} loaded",
                  empty: filtered
                      ? 'No matching requisitions'
                      : 'No requisitions yet',
                  emptyIcon: Icons.assignment_outlined,
                  refresh: page._load,
                  clear: !filtered
                      ? null
                      : () {
                          page._searchCtrl.clear();
                          page._filterStatus = null;
                          page._load();
                        },
                  item: (row) => _RequisitionCard(
                      row: row,
                      status: page._statusLabel(row.status),
                      date: page._displayDate(row.requisitionDate),
                      pending: page._pendingIds.contains(row.requisitionNo),
                      open: () => page._openEdit(row)),
                ),
    ));
  }
}

class _RequisitionCard extends StatelessWidget {
  const _RequisitionCard(
      {required this.row,
      required this.status,
      required this.date,
      required this.pending,
      required this.open});
  final MaterialRequisitionHeader row;
  final String status, date;
  final bool pending;
  final VoidCallback open;

  @override
  Widget build(BuildContext context) {
    return DocumentPanel(
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const DocumentMark(Icons.assignment_outlined),
            gap,
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  DocumentText(row.requisitionNo,
                      bold: true, size: DocumentUi.title),
                  DocumentText(date, color: muted, size: DocumentUi.label),
                ])),
            const Icon(Icons.chevron_right_rounded, color: muted),
          ]),
          space,
          DocumentText(row.locationName.isEmpty ? '—' : row.locationName,
              bold: true, lines: 2),
          if (row.requestedBy.isNotEmpty || row.reason.isNotEmpty)
            DocumentText(
                [
                  if (row.requestedBy.isNotEmpty) row.requestedBy,
                  if (row.reason.isNotEmpty) row.reason,
                ].join(' · '),
                color: muted,
                lines: 2),
          space,
          Wrap(
              spacing: DocumentUi.sm,
              runSpacing: DocumentUi.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                switch (row.status) {
                  'DRAFT' || 'PARTIALLY_ISSUED' => DocumentBadge(status,
                      fg: DocumentUi.amber, bg: DocumentUi.amberBg),
                  'CLOSED' => DocumentBadge(status,
                      fg: muted, bg: DocumentUi.faint),
                  _ => DocumentBadge(status),
                },
                if (pending) const PendingSyncBadge.static(isPending: true),
              ])
        ]),
        tap: open);
  }
}
