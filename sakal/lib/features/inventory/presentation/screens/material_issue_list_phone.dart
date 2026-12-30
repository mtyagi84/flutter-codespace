part of 'material_issue_list_screen.dart';

const _issueTabs = <String?, String>{
  null: 'All',
  'DRAFT': 'Draft',
  'APPROVED': 'Approved',
};

class _IssueList extends StatelessWidget {
  const _IssueList({required this.page, required this.rows});
  final _MaterialIssueListScreenState page;
  final List<MaterialIssueHeader> rows;

  @override
  Widget build(BuildContext context) {
    final count = page._rows.length;
    final filtered = page._filterStatus != null || page._searchText.isNotEmpty;
    final prefix = page._searchText.isEmpty ? '' : '${rows.length} of ';
    return DocumentWorkspace(
        child: MobileDocumentList(
      search: DocumentSearch(
          searchKey: const Key('issue_search'),
          hint: 'Issue number or location',
          search: page._searchCtrl),
      tabs: DocumentStatusTabs(
          current: page._filterStatus,
          labels: _issueTabs,
          change: page._loading
              ? null
              : (status) {
                  page._filterStatus = status;
                  page._load();
                }),
      newLabel: 'New issue',
      newKey: const Key('new_issue'),
      create: page.canAdd ? page._openNew : null,
      content: page._loading
          ? const DocumentLoading()
          : page._error != null
              ? DocumentLoadProblem(
                  'Couldn’t load material issues. Check your connection and try again.',
                  page._load)
              : DocumentResults<MaterialIssueHeader>(
                  rows: rows,
                  summary:
                      "$prefix$count ${count == 1 ? 'issue' : 'issues'} loaded",
                  empty: filtered
                      ? 'No matching issues'
                      : 'No material issues yet',
                  emptyIcon: Icons.outbox_outlined,
                  refresh: page._load,
                  clear: !filtered
                      ? null
                      : () {
                          page._searchCtrl.clear();
                          page._filterStatus = null;
                          page._load();
                        },
                  item: (row) => _IssueCard(
                      row: row,
                      date: page._displayDate(row.issueDate),
                      pending: page._pendingIds.contains(row.issueNo),
                      open: () => page._openEdit(row)),
                ),
    ));
  }
}

class _IssueCard extends StatelessWidget {
  const _IssueCard(
      {required this.row,
      required this.date,
      required this.pending,
      required this.open});
  final MaterialIssueHeader row;
  final String date;
  final bool pending;
  final VoidCallback open;

  @override
  Widget build(BuildContext context) {
    final status = _issueTabs[row.status] ?? row.status;
    return DocumentPanel(
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const DocumentMark(Icons.outbox_outlined),
            gap,
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  DocumentText(row.issueNo,
                      bold: true, size: DocumentUi.title),
                  DocumentText(date, color: muted, size: DocumentUi.label),
                ])),
            const Icon(Icons.chevron_right_rounded, color: muted),
          ]),
          space,
          DocumentText(row.locationName.isEmpty ? '—' : row.locationName,
              bold: true, lines: 2),
          space,
          Wrap(
              spacing: DocumentUi.sm,
              runSpacing: DocumentUi.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (row.status == 'DRAFT')
                  DocumentBadge(status,
                      fg: DocumentUi.amber, bg: DocumentUi.amberBg)
                else
                  DocumentBadge(status),
                if (pending) const PendingSyncBadge.static(isPending: true),
              ])
        ]),
        tap: open);
  }
}
