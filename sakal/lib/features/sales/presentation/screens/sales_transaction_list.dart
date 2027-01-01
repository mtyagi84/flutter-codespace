import 'package:flutter/material.dart';
import '../../../../core/widgets/mobile_document_list.dart';
import '../../../../core/widgets/mobile_document_widgets.dart';
import '../../../../core/widgets/pending_sync_badge.dart';

class SalesTransactionList<T> extends StatelessWidget {
  const SalesTransactionList(
      {super.key,
      required this.rows,
      required this.label,
      required this.hint,
      required this.search,
      required this.status,
      required this.tabs,
      required this.change,
      required this.refresh,
      required this.create,
      required this.item,
      required this.loading,
      required this.failed,
      required this.icon});
  final List<T> rows;
  final String label, hint;
  final String? status;
  final Map<String?, String> tabs;
  final IconData icon;
  final TextEditingController search;
  final ValueChanged<String?> change;
  final Future<void> Function() refresh;
  final VoidCallback? create;
  final Widget Function(T) item;
  final bool loading, failed;

  @override
  Widget build(BuildContext context) {
    final filtered = status != null || search.text.isNotEmpty;
    return DocumentWorkspace(
        child: MobileDocumentList(
      newLabel: 'New $label',
      newKey: ValueKey('new_$label'),
      create: create,
      search: DocumentSearch(searchKey: ValueKey('search_$label'), search: search, hint: hint),
      tabs: tabs.length > 4 || MediaQuery.textScalerOf(context).scale(DocumentUi.label) > DocumentUi.body
          ? _ScrollingStatuses(current: status, tabs: tabs, change: change)
          : DocumentStatusTabs(current: status, labels: tabs, change: change),
      content: loading
          ? const DocumentLoading()
          : failed
              ? DocumentLoadProblem('Couldn’t load ${label}s. Please try again.', refresh)
              : DocumentResults<T>(
                  rows: rows,
                  refresh: refresh,
                  item: item,
                  summary: '${rows.length} $label${rows.length == 1 ? '' : 's'} loaded',
                  empty: filtered ? 'No matching ${label}s' : 'No ${label}s yet',
                  emptyIcon: icon,
                  clear: filtered
                      ? () {
                          search.clear();
                          change(null);
                        }
                      : null),
    ));
  }
}

class SalesTransactionCard extends StatelessWidget {
  const SalesTransactionCard(
      {super.key,
      required this.title,
      required this.number,
      required this.date,
      required this.amount,
      required this.status,
      required this.pending,
      required this.tap,
      this.detail,
      this.expired = false});
  final String title, number, date, amount, status;
  final String? detail;
  final bool pending, expired;
  final VoidCallback tap;

  @override
  Widget build(BuildContext context) {
    final caution = expired || status == 'Rejected' || status == 'Cancelled';
    final draft = status == 'Draft';
    return DocumentPanel(
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          DocumentAmountRow(DocumentText(title, bold: true, lines: 2, size: DocumentUi.title), amount,
              size: DocumentUi.title),
          const SizedBox(height: DocumentUi.xs),
          OverflowBar(
              alignment: MainAxisAlignment.spaceBetween,
              overflowAlignment: OverflowBarAlignment.end,
              spacing: DocumentUi.sm,
              overflowSpacing: DocumentUi.xs,
              children: [
                DocumentText('$number · $date', size: DocumentUi.label, color: muted),
                DocumentBadge(expired ? '$status · Expired' : status,
                    bg: caution
                        ? DocumentUi.warningBg
                        : draft
                            ? DocumentUi.amberBg
                            : mint,
                    fg: caution
                        ? DocumentUi.warning
                        : draft
                            ? DocumentUi.amber
                            : green),
              ]),
          if (pending || detail != null)
            Wrap(alignment: WrapAlignment.end, spacing: DocumentUi.sm, children: [
              if (pending) const PendingSyncBadge.static(isPending: true),
              if (detail != null) DocumentText(detail!, color: muted, size: DocumentUi.label),
            ])
        ]),
        tap: tap);
  }
}

class _ScrollingStatuses extends StatelessWidget {
  const _ScrollingStatuses({required this.current, required this.tabs, required this.change});
  final String? current;
  final Map<String?, String> tabs;
  final ValueChanged<String?> change;

  @override
  Widget build(BuildContext context) => Material(
      color: Colors.white,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (final tab in tabs.entries)
            Semantics(
                selected: current == tab.key,
                button: true,
                child: InkWell(
                  onTap: () => change(tab.key),
                  child: Container(
                    constraints:
                        const BoxConstraints(minWidth: DocumentUi.target, minHeight: DocumentUi.target),
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: DocumentUi.md),
                    decoration: BoxDecoration(
                        border: Border(
                            bottom: BorderSide(
                                width: 2, color: current == tab.key ? green : Colors.transparent))),
                    child: DocumentText(tab.value,
                        size: DocumentUi.label,
                        bold: current == tab.key,
                        color: current == tab.key ? green : muted),
                  ),
                )),
        ]),
      ));
}
