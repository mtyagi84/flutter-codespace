import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/widgets/mobile_document_list.dart';
import '../../../../core/widgets/pending_sync_badge.dart';
import '../../../../core/utils/responsive.dart';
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
      this.onFilters,
      this.filtered = false,
      required this.reset,
      required this.create,
      this.hint = 'Number or remarks',
      this.statuses = const {null: 'All', 'DRAFT': 'Draft', 'POSTED': 'Posted'},
      this.newLabel = 'New voucher',
      this.empty = 'No matching vouchers',
      this.footer});
  final TextEditingController search;
  final List<T> rows;
  final String summary, hint, newLabel, empty;
  final Widget? footer;
  final Widget Function(T) item;
  final bool loading, filtered;
  final String? error, status;
  final Future<void> Function() refresh;
  final ValueChanged<String?> onStatus;
  final VoidCallback reset;
  final VoidCallback? onFilters;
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
                      empty: empty,
                      footer: footer,
                      emptyIcon: Icons.account_balance_wallet_outlined)));
}

/// Footer for a paged register: load the next page, or retry a failed one.
class FinanceLoadMore extends StatelessWidget {
  const FinanceLoadMore(
      {super.key, required this.hasMore, required this.loading, required this.load, this.failed = false});
  final bool hasMore, loading, failed;
  final VoidCallback load;
  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Padding(
          padding: EdgeInsets.all(DocumentUi.md), child: Center(child: CircularProgressIndicator(color: green)));
    }
    if (!hasMore && !failed) return const SizedBox.shrink();
    return Padding(
        padding: const EdgeInsets.only(bottom: DocumentUi.lg),
        child: Column(children: [
          if (failed) const DocumentText('Could not load more.', color: DocumentUi.warning),
          TextButton.icon(
              key: const Key('finance-load-more'),
              onPressed: load,
              icon: Icon(failed ? Icons.refresh : Icons.expand_more),
              label: Text(failed ? 'Try again' : 'Load more')),
        ]));
  }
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

/// Date-range sheet body for registers whose query takes a from/to date.
class FinanceDateFilter extends StatefulWidget {
  const FinanceDateFilter({super.key, required this.initial, required this.defaults, required this.display});
  final DateTimeRange initial, defaults;
  final String Function(DateTime) display;
  @override
  State<FinanceDateFilter> createState() => _FinanceDateFilterState();
}

class _FinanceDateFilterState extends State<FinanceDateFilter> {
  late DateTime from = widget.initial.start, to = widget.initial.end;

  Future<void> _pick(bool start) async {
    final date = await showDatePicker(
        context: context, initialDate: start ? from : to, firstDate: DateTime(2020), lastDate: DateTime(2099));
    if (!mounted || date == null) return;
    setState(() => start ? from = date : to = date);
  }

  @override
  Widget build(BuildContext context) {
    final invalid = DateUtils.dateOnly(from).isAfter(DateUtils.dateOnly(to));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FinancePair(
          FinanceField('From', widget.display(from), tap: () => _pick(true), icon: Icons.calendar_today_outlined),
          FinanceField('To', widget.display(to), tap: () => _pick(false), icon: Icons.calendar_today_outlined)),
      if (invalid) const DocumentText('Choose an end date on or after the start date.', color: DocumentUi.warning),
      space,
      DocumentAction('Apply dates', invalid ? null : () => Navigator.pop(context, DateTimeRange(start: from, end: to))),
      TextButton(
          onPressed: () => setState(() {
                from = widget.defaults.start;
                to = widget.defaults.end;
              }),
          child: const Text('Reset dates')),
    ]);
  }
}

/// Register card: identifier and status first, optional amount on the right.
class FinanceVoucherCard extends StatelessWidget {
  const FinanceVoucherCard(
      {super.key,
      required this.title,
      required this.date,
      required this.open,
      this.subtitle,
      this.posted = false,
      this.status,
      this.details = '',
      this.remarks = '',
      this.amount,
      this.pending = false,
      this.icon = Icons.receipt_long_outlined});
  final String title, date, details, remarks;
  final String? subtitle, status, amount;
  final bool posted, pending;
  final IconData icon;
  final VoidCallback open;

  @override
  Widget build(BuildContext context) {
    final label = status ?? (posted ? 'Posted' : 'Draft');
    final done = posted || const {'APPROVED', 'POSTED', 'RECEIVED', 'ACTIVE', 'Posted', 'Approved', 'Active'}.contains(label);
    return DocumentPanel(
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            DocumentMark(icon),
            gap,
            Expanded(
                flex: 3,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  DocumentText(title, bold: true, size: DocumentUi.title),
                  if (subtitle != null && subtitle!.isNotEmpty)
                    DocumentText(subtitle!, color: muted, size: DocumentUi.label, lines: 2),
                ])),
            gap,
            Expanded(
                flex: 2,
                child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  DocumentText(date, color: muted, size: DocumentUi.label, align: TextAlign.end),
                  const SizedBox(height: DocumentUi.xs),
                  done
                      ? DocumentBadge(_title(label))
                      : DocumentBadge(_title(label), bg: DocumentUi.amberBg, fg: DocumentUi.amber),
                ])),
          ]),
          if (amount != null || details.isNotEmpty || remarks.trim().isNotEmpty) ...[
            const SizedBox(height: DocumentUi.sm),
            Wrap(alignment: WrapAlignment.spaceBetween, spacing: DocumentUi.md, runSpacing: DocumentUi.xs, children: [
              if (details.isNotEmpty) DocumentText(details, size: DocumentUi.label),
              if (remarks.trim().isNotEmpty) DocumentText(remarks.trim(), color: muted, lines: 2, size: DocumentUi.label),
              if (amount != null) DocumentText(amount!, bold: true, align: TextAlign.end),
            ]),
          ],
          if (pending) const Align(alignment: Alignment.centerRight, child: PendingSyncBadge.static(isPending: true)),
        ]),
        tap: open);
  }

  static String _title(String s) =>
      s.isEmpty ? s : s[0].toUpperCase() + s.substring(1).toLowerCase().replaceAll('_', ' ');
}

/// Opens a master-data form as a bottom sheet on phones and a dialog
/// elsewhere. The form owns its controllers, validates in place and pops
/// `true` only once its save succeeded, so a failed save keeps the input.
Future<bool> showFinanceEditor(BuildContext context, String title, Widget Function(BuildContext) form) async {
  if (Responsive.isMobile(context)) return await drawer<bool>(context, title, form) ?? false;
  return await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
              title: Text(title),
              content: SizedBox(width: 460, child: SingleChildScrollView(child: form(c))))) ??
      false;
}

/// Problem text plus Cancel and Save for a form opened by [showFinanceEditor].
class FinanceEditorActions extends StatelessWidget {
  const FinanceEditorActions(
      {super.key, required this.busy, required this.problem, required this.save, this.label = 'Save'});
  final bool busy;
  final String? problem;
  final String label;
  final VoidCallback save;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (problem != null) ...[
          const SizedBox(height: DocumentUi.sm),
          DocumentText(problem!, color: DocumentUi.warning),
        ],
        const SizedBox(height: DocumentUi.md),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          TextButton(onPressed: busy ? null : () => Navigator.pop(context, false), child: const Text('Cancel')),
          const SizedBox(width: DocumentUi.sm),
          FilledButton(
              onPressed: busy ? null : save,
              child: busy
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : Text(label)),
        ]),
      ]);
}
