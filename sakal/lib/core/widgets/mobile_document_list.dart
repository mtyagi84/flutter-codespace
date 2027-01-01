import 'package:flutter/material.dart';
import 'mobile_document_widgets.dart';

class MobileDocumentList extends StatelessWidget {
  const MobileDocumentList(
      {super.key,
      required this.search,
      required this.tabs,
      required this.content,
      required this.create,
      required this.newLabel,
      required this.newKey});
  final String newLabel;
  final Key newKey;
  final Widget search, tabs, content;
  final VoidCallback? create;

  @override
  Widget build(BuildContext context) => ColoredBox(
      color: DocumentUi.canvas,
      child: SafeArea(
          top: false,
          bottom: false,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(child: LayoutBuilder(builder: (context, box) {
              // A landscape keyboard can leave less than two rows. Let the
              // header scroll in that space while keeping the input mounted.
              final headerHeight = box.maxHeight >= DocumentUi.target * 4
                  ? box.maxHeight - DocumentUi.target
                  : box.maxHeight * 2 / 3;
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: headerHeight),
                  child: SingleChildScrollView(
                    primary: false,
                    child: Column(children: [search, tabs]),
                  ),
                ),
                Expanded(child: content),
              ]);
            })),
            if (create != null) DocumentBottom(DocumentAction(newLabel, create, icon: Icons.add, key: newKey))
          ])));
}

class DocumentSearch extends StatelessWidget {
  const DocumentSearch(
      {super.key,
      required this.search,
      required this.hint,
      required this.searchKey,
      this.filtered = false,
      this.filter,
      this.filterLabel});
  final TextEditingController search;
  final bool filtered;
  final VoidCallback? filter;
  final String hint;
  final Key searchKey;
  final String? filterLabel;
  @override
  Widget build(BuildContext context) => ColoredBox(
      color: pine,
      child: Padding(
          padding: DocumentUi.inset.copyWith(top: DocumentUi.sm, bottom: DocumentUi.md),
          child: Row(children: [
            Expanded(
                child: TextField(
                    key: searchKey,
                    controller: search,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: ink),
                    decoration: InputDecoration(
                        fillColor: Colors.white,
                        filled: true,
                        border: DocumentUi.input,
                        enabledBorder: DocumentUi.input,
                        hintText: hint,
                        prefixIcon: const Icon(Icons.search, color: muted),
                        contentPadding: const EdgeInsets.symmetric(vertical: DocumentUi.md),
                        suffixIcon: search.text.isEmpty
                            ? null
                            : IconButton(
                                tooltip: 'Clear search',
                                onPressed: search.clear,
                                icon: const Icon(Icons.close, size: DocumentUi.icon))))),
            if (filter != null) gap,
            if (filter != null)
              IconButton.filled(
                  tooltip: filterLabel,
                  onPressed: filter,
                  icon: const Icon(Icons.tune),
                  style: IconButton.styleFrom(
                      minimumSize: const Size.square(DocumentUi.target),
                      backgroundColor: filtered ? lime : DocumentUi.filter,
                      foregroundColor: filtered ? pine : Colors.white,
                      shape: DocumentUi.fieldShape))
          ])));
}

class DocumentStatusTabs extends StatelessWidget {
  const DocumentStatusTabs({super.key, required this.current, required this.change, required this.labels});
  final String? current;
  final ValueChanged<String?>? change;
  final Map<String?, String> labels;
  @override
  Widget build(BuildContext context) => Material(
      color: Colors.white,
      child: Row(children: [
        for (final status in labels.keys)
          Expanded(
              flex: status == null
                  ? 6
                  : status == 'DRAFT'
                      ? 8
                      : 12,
              child: Semantics(
                  selected: current == status,
                  button: true,
                  child: InkWell(
                      onTap: change == null ? null : () => change!(status),
                      child: AnimatedContainer(
                          duration: DocumentUi.transition,
                          alignment: Alignment.center,
                          height: DocumentUi.target,
                          decoration: BoxDecoration(
                              border: Border(
                                  bottom: BorderSide(
                                      color: current == status ? green : Colors.transparent, width: 2))),
                          child: DocumentText(labels[status]!,
                              bold: status == current,
                              size: DocumentUi.label,
                              lines: 1,
                              color: current == status ? green : muted))))),
      ]));
}

class DocumentResults<T> extends StatelessWidget {
  const DocumentResults(
      {super.key,
      required this.rows,
      required this.summary,
      required this.clear,
      required this.refresh,
      required this.item,
      required this.empty,
      required this.emptyIcon,
      this.footer});
  final String empty;
  /// Shown after the last row, e.g. a paged list's "Load more" control.
  final Widget? footer;
  final IconData emptyIcon;
  final List<T> rows;
  final String summary;
  final VoidCallback? clear;
  final Future<void> Function() refresh;
  final Widget Function(T) item;
  @override
  Widget build(BuildContext context) => RefreshIndicator(
      onRefresh: refresh,
      color: green,
      child: ListView.builder(
          padding: DocumentUi.inset,
          physics: const AlwaysScrollableScrollPhysics(),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          itemCount: rows.isEmpty ? 2 : rows.length + 1 + (footer == null ? 0 : 1),
          itemBuilder: (c, i) {
            if (footer != null && rows.isNotEmpty && i == rows.length + 1) return footer!;
            if (i == 0) {
              return Row(children: [
                Expanded(child: DocumentText(summary, color: muted, size: DocumentUi.label, lines: 2)),
                if (clear != null) TextButton(onPressed: clear, child: const Text('Clear all')),
                IconButton(
                    tooltip: 'Refresh',
                    onPressed: refresh,
                    icon: const Icon(Icons.refresh, color: green, size: DocumentUi.icon))
              ]);
            }
            if (rows.isEmpty) {
              return Padding(
                  padding: const EdgeInsets.all(DocumentUi.xl),
                  child: Column(children: [
                    DocumentMark(emptyIcon),
                    space,
                    DocumentText(empty, bold: true, align: TextAlign.center)
                  ]));
            }
            return Padding(padding: const EdgeInsets.only(bottom: DocumentUi.sm), child: item(rows[i - 1]));
          }));
}
