import 'package:flutter/material.dart';
import '../../../../core/widgets/mobile_document_picker.dart';
import '../../../../core/utils/app_number_format.dart';
import '../../../../core/widgets/mobile_document_widgets.dart';

/// Uses the existing document controllers. Secondary actions always operate on
/// the same saved document as their desktop counterparts.
class SalesTouchForm extends StatelessWidget {
  const SalesTouchForm(
      {super.key,
      required this.children,
      required this.total,
      required this.amount,
      required this.busy,
      this.primary,
      this.label = 'Save draft',
      this.more = const {},
      this.message});
  final List<Widget> children;
  final String total, amount, label;
  final bool busy;
  final String? message;
  final VoidCallback? primary;
  final Map<String, VoidCallback> more;

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    return DocumentWorkspace(
        child: SafeArea(
            top: false,
            bottom: false,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(
                  child: AbsorbPointer(
                      absorbing: busy,
                      child: SingleChildScrollView(
                        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: DocumentUi.inset.copyWith(top: DocumentUi.md, bottom: DocumentUi.xl),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          for (final child in children) ...[child, space],
                          _ActionIssue(message),
                          if (more.isNotEmpty)
                            Wrap(spacing: DocumentUi.sm, children: [
                              for (final action in more.entries)
                                OutlinedButton(onPressed: action.value, child: Text(action.key)),
                            ]),
                        ]),
                      ))),
              if (!keyboard)
                DocumentBottom(OverflowBar(
                    alignment: MainAxisAlignment.spaceBetween,
                    overflowAlignment: OverflowBarAlignment.end,
                    spacing: DocumentUi.sm,
                    overflowSpacing: DocumentUi.xs,
                    children: [
                      Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            DocumentText(total, color: muted, size: DocumentUi.label),
                            DocumentText(amount, bold: true, size: DocumentUi.price),
                          ]),
                      if (busy)
                        const CircularProgressIndicator()
                      else if (primary != null)
                        DocumentAction(label, primary,
                            icon: label == 'Review' ? Icons.arrow_forward : Icons.check,
                            bright: label == 'Review'),
                    ])),
            ])));
  }
}

/// Full-width pairs, falling back to a single column for enlarged text.
class SalesFields extends StatelessWidget {
  const SalesFields(this.fields, {super.key});
  final List<Widget> fields;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final single =
            box.maxWidth < MediaQuery.textScalerOf(context).scale(DocumentUi.minField) * 2 + DocumentUi.sm;
        final width = (box.maxWidth - DocumentUi.sm) / 2;
        return Wrap(spacing: DocumentUi.sm, runSpacing: DocumentUi.sm, children: [
          for (var i = 0; i < fields.length; i++)
            SizedBox(
                width: single || (i.isEven && i == fields.length - 1) ? box.maxWidth : width,
                child: fields[i]),
        ]);
      });
}

class SalesFindItem extends StatelessWidget {
  const SalesFindItem({super.key, required this.find, required this.barcode, this.source = false});
  final void Function(bool camera) find;
  final bool barcode, source;
  @override
  Widget build(BuildContext context) => DocumentPanel(
        ConstrainedBox(
            constraints: const BoxConstraints(minHeight: DocumentUi.target),
            child: Row(children: [
              const Icon(Icons.search, color: green),
              gap,
              Expanded(
                  child: DocumentText(source ? 'Find source item' : 'Find or add product',
                      bold: true, color: green)),
              if (barcode)
                IconButton.filled(
                    tooltip: 'Scan barcode',
                    onPressed: () => find(true),
                    icon: const Icon(Icons.qr_code_scanner)),
            ])),
        padding: const EdgeInsets.symmetric(horizontal: DocumentUi.md),
        tap: () => find(false),
      );
}

class SalesLineEditor extends StatefulWidget {
  const SalesLineEditor(
      {super.key,
      required this.title,
      required this.amount,
      required this.detail,
      required this.editor,
      required this.expanded,
      this.remove});
  final String title, amount, detail;
  final Widget editor;
  final bool expanded;
  final VoidCallback? remove;
  @override
  State<SalesLineEditor> createState() => _SalesLineEditorState();
}

class _SalesLineEditorState extends State<SalesLineEditor> {
  late bool open = widget.expanded;
  void reveal() {
    if (!open) setState(() => open = true);
  }

  @override
  void didUpdateWidget(SalesLineEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.expanded != widget.expanded) open = widget.expanded;
  }

  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.only(bottom: DocumentUi.sm),
      child: DocumentPanel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        InkWell(
            onTap: () => setState(() => open = !open),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              DocumentText(widget.title, bold: true),
              DocumentAmountRow(
                  DocumentText(widget.detail, color: muted, size: DocumentUi.label), widget.amount),
            ])),
        Row(children: [
          Expanded(
              child: TextButton.icon(
                  style: TextButton.styleFrom(alignment: Alignment.centerLeft),
                  onPressed: () => setState(() => open = !open),
                  icon: Icon(open ? Icons.expand_less : Icons.expand_more),
                  label: Text(open ? 'Close details' : 'Item details'))),
          if (widget.remove != null)
            IconButton(
                tooltip: 'Remove item',
                onPressed: widget.remove,
                icon: const Icon(Icons.delete_outline, color: muted)),
        ]),
        AnimatedSize(
            duration: DocumentUi.transition,
            alignment: Alignment.topCenter,
            child: open ? widget.editor : const SizedBox.shrink()),
      ])));
}

Future<bool> salesReview(BuildContext context, String title, List<Widget> details, String action) async =>
    await drawer<bool>(
        context,
        title,
        (sheet) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final row in details) ...[row, space],
              DocumentAction(action, () => Navigator.pop(sheet, true), icon: Icons.check),
              TextButton(onPressed: () => Navigator.pop(sheet, false), child: const Text('Back to editing')),
            ])) ??
    false;

void salesProblem(BuildContext context, String message) {
  showDialog<void>(
      context: context, builder: (_) => DocumentProblemDialog(title: 'Check details', message: message));
}

void revealSalesLine(Object line) {
  WidgetsBinding.instance.addPostFrameCallback((_) {
    final key = GlobalObjectKey(line);
    final state = key.currentState;
    if (state is _SalesLineEditorState) state.reveal();
    final target = key.currentContext;
    if (target != null) {
      Scrollable.ensureVisible(target, duration: DocumentUi.transition, curve: Curves.easeOut);
    }
  });
}

class _ActionIssue extends StatefulWidget {
  const _ActionIssue(this.message);
  final String? message;
  @override
  State<_ActionIssue> createState() => _ActionIssueState();
}

class _ActionIssueState extends State<_ActionIssue> {
  @override
  void didUpdateWidget(_ActionIssue oldWidget) {
    super.didUpdateWidget(oldWidget);
    final message = widget.message;
    if (message != null && oldWidget.message != message) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.message == message && ModalRoute.of(context)?.isCurrent != false) {
          salesProblem(context, message);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) =>
      widget.message == null ? const SizedBox.shrink() : DocumentNote(widget.message!);
}

class SalesLookup extends StatelessWidget {
  const SalesLookup(
      {super.key,
      required this.title,
      required this.value,
      required this.label,
      required this.lookup,
      required this.choose,
      this.locked = false});
  final String title;
  final String? value;
  final bool locked;
  final String Function(Map<String, dynamic>) label;
  final AutocompleteOptionsBuilder<Map<String, dynamic>> lookup;
  final ValueChanged<Map<String, dynamic>> choose;

  Future<void> _pick(BuildContext context) async {
    final row = await DocumentPicker<Map<String, dynamic>>.lookup(
            title: 'Select ${title.toLowerCase()}', initialQuery: '', label: label, lookup: lookup)
        .pick(context);
    if (context.mounted && row != null) choose(row);
  }

  @override
  Widget build(BuildContext context) => DocumentPanel(
      Row(children: [
        Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          DocumentText(title, color: muted, size: DocumentUi.label),
          DocumentText(
              value?.isNotEmpty == true
                  ? value!
                  : locked
                      ? '—'
                      : 'Select ${title.toLowerCase()}',
              color: locked ? ink : green,
              bold: true),
        ])),
        if (!locked) const Icon(Icons.search, color: green),
      ]),
      tap: locked ? null : () => _pick(context));
}

Future<Iterable<Map<String, dynamic>>> salesCustomers(
    Future<List<Map<String, dynamic>>> accounts, TextEditingValue text) async {
  final query = text.text.trim().toLowerCase();
  return (await accounts).where((a) =>
      a['account_nature'] == 'Customer' &&
      a['posting_allowed'] == true &&
      [a['account_code'], a['account_name']].any((v) => v.toString().toLowerCase().contains(query)));
}

String salesAccountLabel(Map<String, dynamic> row) => '[${row['account_code']}] ${row['account_name']}';

ButtonStyle get salesSegmentStyle => ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(0, DocumentUi.target)),
      backgroundColor:
          WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? green : Colors.white),
      foregroundColor:
          WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : pine),
      shape: const WidgetStatePropertyAll(DocumentUi.fieldShape),
      side: const WidgetStatePropertyAll(BorderSide(color: border)),
    );

class SalesVoucher extends StatelessWidget {
  const SalesVoucher(this.number, this.lines, this.format, {super.key, this.debit, this.credit});
  final String number, format;
  final List<Map<String, dynamic>> lines;
  final double? debit, credit;

  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.only(bottom: DocumentUi.sm),
      child: DocumentSection(
        Icons.account_balance_wallet_outlined,
        number,
        Padding(
            padding: DocumentUi.inset,
            child: Column(children: [
              for (final line in lines) ...[
                DocumentPair.amount(line['account'] == null ? '—' : salesAccountLabel(line['account']),
                    "${line['trans_nature'] == 'DR' ? 'Dr' : 'Cr'} ${AppNumberFormat.amount(line['trans_amount'] ?? 0, format)}"),
                space,
              ],
              if (debit != null && credit != null) ...[
                const Divider(),
                DocumentPair.amount('Total debit', AppNumberFormat.amount(debit!, format)),
                DocumentPair.amount('Total credit', AppNumberFormat.amount(credit!, format)),
              ],
            ])),
      ));
}
