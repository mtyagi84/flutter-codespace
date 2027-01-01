import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/widgets/mobile_document_list.dart';
import '../../../../core/widgets/mobile_document_widgets.dart';

/// Supply the repository's actual result scope, including any paging limits.
class FinanceRegister<T> extends StatelessWidget {
  const FinanceRegister(
      {super.key,
      required this.search,
      required this.rows,
      required this.summary,
      required this.item,
      required this.loading,
      required this.error,
      required this.refresh,
      required this.status,
      required this.onStatus,
      required this.onFilters,
      required this.filtered,
      required this.reset,
      required this.create,
      this.hint = 'Number or remarks',
      this.statuses = const {null: 'All', 'DRAFT': 'Draft', 'POSTED': 'Posted'},
      this.newLabel = 'New voucher'});
  final TextEditingController search;
  final List<T> rows;
  final String summary, hint, newLabel;
  final Widget Function(T) item;
  final bool loading, filtered;
  final String? error, status;
  final Future<void> Function() refresh;
  final ValueChanged<String?> onStatus;
  final VoidCallback onFilters, reset;
  final VoidCallback? create;
  final Map<String?, String> statuses;

  @override
  Widget build(BuildContext context) => DocumentWorkspace(
      child: MobileDocumentList(
          newLabel: newLabel,
          newKey: const Key('finance-new'),
          create: create,
          search: DocumentSearch(
              search: search,
              hint: hint,
              searchKey: const Key('finance-search'),
              filter: onFilters,
              filtered: filtered,
              filterLabel: 'Filter vouchers'),
          tabs: DocumentStatusTabs(current: status, change: onStatus, labels: statuses),
          content: loading
              ? const DocumentLoading()
              : error != null
                  ? DocumentLoadProblem(error!, refresh)
                  : DocumentResults<T>(
                      rows: rows,
                      summary: summary,
                      refresh: refresh,
                      item: item,
                      clear: filtered || status != null || search.text.isNotEmpty ? reset : null,
                      empty: 'No matching vouchers',
                      emptyIcon: Icons.account_balance_wallet_outlined)));
}

/// One scrolling form, one safe-area total. DocumentBottom yields to the IME.
class FinanceForm extends StatelessWidget {
  const FinanceForm(
      {super.key,
      required this.title,
      required this.total,
      required this.busy,
      required this.children,
      this.review,
      this.equivalent});
  final String title, total;
  final String? equivalent;
  final VoidCallback? review;
  final bool busy;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => DocumentWorkspace(
      child: SafeArea(
          top: false,
          bottom: false,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
                child: AbsorbPointer(
                    absorbing: busy,
                    child: ListView(
                        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: DocumentUi.inset.copyWith(top: DocumentUi.md, bottom: DocumentUi.xl),
                        children: children))),
            DocumentBottom(OverflowBar(
                alignment: MainAxisAlignment.spaceBetween,
                overflowAlignment: OverflowBarAlignment.end,
                spacing: DocumentUi.sm,
                overflowSpacing: DocumentUi.xs,
                children: [
                  Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                            liveRegion: true,
                            child: DocumentText(title, size: DocumentUi.label, color: muted, lines: 2)),
                        DocumentText(total, bold: true, size: DocumentUi.price),
                        if (equivalent != null)
                          DocumentText(equivalent!, size: DocumentUi.label, color: muted),
                      ]),
                  if (busy)
                    const CircularProgressIndicator(color: green)
                  else if (review != null)
                    DocumentAction('Review', review, icon: Icons.arrow_forward, bright: true)
                ])),
          ])));
}

/// A stable amount and identifier at the start of a scrollable review.
class FinanceReviewPanel extends StatelessWidget {
  const FinanceReviewPanel(
      {super.key, required this.title, required this.total, this.equivalent, this.number});
  final String title, total;
  final String? equivalent, number;
  @override
  Widget build(BuildContext context) => DocumentPanel(
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        DocumentText(title, color: mint, bold: true),
        DocumentText(total, color: Colors.white, size: DocumentUi.heading, bold: true),
        if (equivalent != null) DocumentText(equivalent!, color: mint),
        if (number != null) DocumentText(number!, color: mint),
      ]),
      color: pine,
      outline: false);
}

/// Pair short fields only. Long account names get the full row.
class FinancePair extends StatelessWidget {
  const FinancePair(this.first, this.second, {super.key});
  final Widget first, second;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final single =
            box.maxWidth < 2 * MediaQuery.textScalerOf(context).scale(DocumentUi.minField) + DocumentUi.sm;
        return single
            ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [first, space, second])
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [Expanded(child: first), gap, Expanded(child: second)]);
      });
}

class FinanceField extends StatelessWidget {
  const FinanceField(this.label, this.value,
      {super.key, this.icon = Icons.expand_more, this.tap, this.clear, this.placeholder = 'Select'});
  final String label, placeholder;
  final String? value;
  final IconData icon;
  final VoidCallback? tap, clear;
  @override
  Widget build(BuildContext context) {
    final filled = value?.isNotEmpty == true;
    return Material(
        color: tap == null ? DocumentUi.canvas : Colors.white,
        shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(DocumentUi.fieldRadius)),
            side: BorderSide(color: border)),
        clipBehavior: Clip.antiAlias,
        child: Row(children: [
          Expanded(
              child: InkWell(
                  onTap: tap,
                  child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: DocumentUi.sm, vertical: DocumentUi.sm),
                      child: Row(children: [
                        Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          DocumentText(label, size: DocumentUi.label, color: muted),
                          DocumentText(
                              filled
                                  ? value!
                                  : tap == null
                                      ? '—'
                                      : placeholder,
                              bold: filled,
                              color: filled ? ink : muted),
                        ])),
                        if (tap != null) Icon(icon, size: DocumentUi.smallIcon, color: green),
                      ])))),
          if (clear != null && filled && tap != null)
            IconButton(
                tooltip: 'Clear $label',
                onPressed: clear,
                icon: const Icon(Icons.close, size: DocumentUi.icon, color: muted)),
        ]));
  }
}

class FinanceInput extends StatelessWidget {
  const FinanceInput(this.label, this.controller,
      {super.key,
      this.number = false,
      this.focus,
      this.onChanged,
      this.onDone,
      this.locked = false,
      this.requiredValue = false});
  final String label;
  final TextEditingController controller;
  final bool number, locked, requiredValue;
  final FocusNode? focus;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onDone;
  @override
  Widget build(BuildContext context) {
    if (locked) return FinanceField(label, controller.text);
    final outline = DocumentUi.input.copyWith(borderSide: const BorderSide(color: border));
    return TextField(
      controller: controller,
      focusNode: focus,
      decoration: InputDecoration(
          labelText: requiredValue ? '$label *' : label,
          floatingLabelBehavior: FloatingLabelBehavior.always,
          labelStyle: Theme.of(context).textTheme.bodyMedium?.copyWith(color: muted),
          filled: true,
          fillColor: Colors.white,
          enabledBorder: outline,
          border: outline,
          contentPadding: const EdgeInsets.symmetric(horizontal: DocumentUi.md, vertical: DocumentUi.lg)),
      style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: ink, fontWeight: FontWeight.w600),
      textAlign: number ? TextAlign.end : TextAlign.start,
      keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
      inputFormatters: number ? [FilteringTextInputFormatter.allow(RegExp(r'[\d.]'))] : null,
      onTapOutside: (_) => FocusScope.of(context).unfocus(),
      onSubmitted: (_) => onDone?.call(),
      onChanged: onChanged,
    );
  }
}
