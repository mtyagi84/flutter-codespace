import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../utils/responsive.dart';
import 'mobile_document_list.dart';
import 'mobile_document_widgets.dart';

/// Phone building blocks shared by the master-data screens. Each screen keeps
/// its own state, repository and validation; these only lay it out the same
/// way as the Customer and Supplier phone screens.

/// Search, an optional selector row, optional status tabs, the records and a
/// sticky create action.
class MasterRegister<T> extends StatelessWidget {
  const MasterRegister(
      {super.key,
      required this.search,
      required this.hint,
      required this.rows,
      required this.summary,
      required this.item,
      required this.loading,
      required this.error,
      required this.refresh,
      required this.create,
      required this.newLabel,
      this.header,
      this.status,
      this.onStatus,
      this.statuses,
      this.reset,
      this.empty = 'No matching records',
      this.emptyIcon = Icons.list_alt_outlined,
      this.footer,
      this.filter,
      this.filtered = false});
  final TextEditingController search;
  final String hint, summary, newLabel, empty;
  final List<T> rows;
  final Widget Function(T) item;
  final bool loading, filtered;
  final String? error, status;
  final Future<void> Function() refresh;
  final VoidCallback? create, reset, filter;
  final Widget? header, footer;
  final ValueChanged<String?>? onStatus;
  final Map<String?, String>? statuses;
  final IconData emptyIcon;

  @override
  Widget build(BuildContext context) => DocumentWorkspace(
      child: MobileDocumentList(
          newLabel: newLabel,
          newKey: const Key('master-new'),
          create: create,
          search: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (header != null) Padding(padding: DocumentUi.inset.copyWith(top: DocumentUi.md), child: header),
            DocumentSearch(
                search: search,
                hint: hint,
                searchKey: const Key('master-search'),
                filter: filter,
                filtered: filtered,
                filterLabel: 'Filter'),
          ]),
          tabs: statuses == null
              ? const SizedBox.shrink()
              : DocumentStatusTabs(current: status, change: onStatus, labels: statuses!),
          content: loading
              ? const DocumentLoading()
              : error != null
                  ? DocumentLoadProblem(error!, refresh)
                  : DocumentResults<T>(
                      rows: rows,
                      summary: summary,
                      refresh: refresh,
                      item: item,
                      clear: reset != null && (filtered || status != null || search.text.isNotEmpty) ? reset : null,
                      empty: empty,
                      footer: footer,
                      emptyIcon: emptyIcon)));
}

/// One record: a title that may wrap, quiet detail lines and state badges.
class MasterCard extends StatelessWidget {
  const MasterCard(
      {super.key,
      required this.title,
      this.lines = const [],
      this.badges = const [],
      this.icon,
      this.inactive = false,
      this.tap,
      this.trailing});
  final String title;
  final List<String> lines;
  final List<Widget> badges;
  final IconData? icon;
  final bool inactive;
  final VoidCallback? tap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => DocumentPanel(
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (icon != null) ...[DocumentMark(icon!), gap],
        Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          DocumentText(title, bold: true, lines: 2, size: DocumentUi.title, color: inactive ? muted : ink),
          for (final l in lines.where((l) => l.trim().isNotEmpty))
            DocumentText(l, color: muted, size: DocumentUi.label, lines: 2),
          if (badges.isNotEmpty || inactive) ...[
            const SizedBox(height: DocumentUi.xs),
            Wrap(spacing: DocumentUi.xs, runSpacing: DocumentUi.xs, children: [
              if (inactive) const DocumentBadge('Inactive', fg: muted, bg: DocumentUi.faint),
              ...badges,
            ]),
          ],
        ])),
        trailing ?? (tap == null ? const SizedBox.shrink() : const Icon(Icons.chevron_right_rounded, color: muted)),
      ]),
      tap: tap);
}

/// A tappable value that opens a picker; read-only when [tap] is null.
class MasterChoice extends StatelessWidget {
  const MasterChoice(this.label, this.value, this.tap, {super.key, this.empty = 'Select', this.note});
  final String label, value, empty;
  final String? note;
  final VoidCallback? tap;
  @override
  Widget build(BuildContext context) => InkWell(
      onTap: tap,
      borderRadius: BorderRadius.circular(DocumentUi.fieldRadius),
      child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: DocumentUi.target),
          child: Row(children: [
            Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              DocumentText(label, size: DocumentUi.label, color: muted),
              DocumentText(value.isEmpty ? (tap == null ? '—' : empty) : value,
                  bold: true, color: tap == null ? ink : green, lines: 3),
              if (note != null) DocumentText(note!, size: DocumentUi.label, color: muted),
            ])),
            if (tap != null) const Icon(Icons.expand_more, size: DocumentUi.smallIcon, color: green),
          ])));
}

/// A labelled text field in the phone style.
class MasterInput extends StatelessWidget {
  const MasterInput(this.label, this.controller,
      {super.key,
      this.required = false,
      this.number = false,
      this.decimal = false,
      this.locked = false,
      this.type,
      this.lines = 1,
      this.onChanged,
      this.hint});
  final String label;
  final TextEditingController controller;
  final bool required, number, decimal, locked;
  final TextInputType? type;
  final int lines;
  final ValueChanged<String>? onChanged;
  final String? hint;
  @override
  Widget build(BuildContext context) => TextField(
      controller: controller,
      readOnly: locked,
      minLines: 1,
      maxLines: lines,
      keyboardType: type ??
          (decimal
              ? const TextInputType.numberWithOptions(decimal: true)
              : number
                  ? TextInputType.number
                  : lines > 1
                      ? TextInputType.multiline
                      : TextInputType.text),
      inputFormatters: number && !decimal ? [FilteringTextInputFormatter.digitsOnly] : null,
      textInputAction: lines > 1 ? TextInputAction.newline : TextInputAction.next,
      onChanged: onChanged,
      decoration: InputDecoration(
          labelText: required ? '$label *' : label,
          hintText: hint,
          filled: locked,
          fillColor: locked ? DocumentUi.faint : null,
          border: DocumentUi.input,
          floatingLabelBehavior: FloatingLabelBehavior.always,
          contentPadding: const EdgeInsets.all(DocumentUi.md)));
}

/// Two short fields side by side when there is room, otherwise stacked.
class MasterPair extends StatelessWidget {
  const MasterPair(this.a, this.b, {super.key});
  final Widget a, b;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final half = (box.maxWidth - DocumentUi.sm) / 2;
        final pair = half >= MediaQuery.textScalerOf(context).scale(DocumentUi.target * 2.5);
        return pair
            ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: a),
                const SizedBox(width: DocumentUi.sm),
                Expanded(child: b),
              ])
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [a, space, b]);
      });
}

/// An on/off setting with an optional explanation.
class MasterSwitch extends StatelessWidget {
  const MasterSwitch(this.label, this.value, this.onChanged, {super.key, this.note});
  final String label;
  final String? note;
  final bool value;
  final ValueChanged<bool>? onChanged;
  @override
  Widget build(BuildContext context) => SwitchListTile.adaptive(
      contentPadding: EdgeInsets.zero,
      title: DocumentText(label, bold: true),
      subtitle: note == null ? null : DocumentText(note!, color: muted, size: DocumentUi.label),
      value: value,
      onChanged: onChanged);
}

/// A titled section of a phone form.
class MasterSection extends StatelessWidget {
  const MasterSection(this.icon, this.title, this.children, {super.key, this.note});
  final IconData icon;
  final String title;
  final String? note;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => DocumentPanel(Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Icon(icon, color: green, size: DocumentUi.icon),
            gap,
            Expanded(child: DocumentText(title, bold: true)),
          ]),
          if (note != null) DocumentText(note!, color: muted, size: DocumentUi.label),
          space,
          ...children,
        ],
      ));
}

/// Vertical list with [space] between the children.
class MasterColumn extends StatelessWidget {
  const MasterColumn(this.children, {super.key});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (var i = 0; i < children.length; i++) ...[if (i > 0) space, children[i]],
      ]);
}

/// Opens a form: a bottom sheet on phones, a dialog elsewhere. The form pops
/// `true` only after it saved.
Future<bool> showMasterEditor(BuildContext context, String title, Widget Function(BuildContext) form,
    {double width = 480}) async {
  if (Responsive.isMobile(context)) return await drawer<bool>(context, title, form) ?? false;
  return await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
              title: Text(title),
              content: SizedBox(width: width, child: SingleChildScrollView(child: form(c))))) ??
      false;
}

/// The problem text plus Save and Cancel at the foot of a sheet.
class MasterSheetActions extends StatelessWidget {
  const MasterSheetActions(
      {super.key, required this.busy, required this.save, this.problem, this.label = 'Save', this.canSave = true});
  final bool busy, canSave;
  final String? problem;
  final String label;
  final VoidCallback? save;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (problem != null) ...[space, DocumentNote(problem!)],
        space,
        if (canSave)
          DocumentAction(busy ? 'Saving…' : label, busy ? null : save,
              key: const Key('master-save'), icon: Icons.save_outlined, bright: true),
        TextButton(
            onPressed: busy ? null : () => Navigator.pop(context, false),
            child: Text(canSave ? 'Cancel' : 'Close')),
      ]);
}

/// Asks before throwing away unsaved changes. True means discard.
Future<bool> confirmMasterDiscard(BuildContext context, String what) async =>
    await drawer<bool>(
        context,
        'Discard changes?',
        (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              DocumentNote('The changes to $what have not been saved.'),
              space,
              DocumentAction('Discard changes', () => Navigator.pop(c, true),
                  key: const Key('master-discard'), icon: Icons.delete_outline),
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Keep editing')),
            ])) ==
    true;

/// Shows a problem on a phone (dialog) or elsewhere (red snackbar).
Future<void> showMasterProblem(BuildContext context, String title, String message) async {
  if (Responsive.isMobile(context)) {
    await showDialog<void>(context: context, builder: (_) => DocumentProblemDialog(title: title, message: message));
  } else {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message), backgroundColor: DocumentUi.warning));
  }
}

/// Confirms a saved change with a short floating message.
void showMasterSaved(BuildContext context, String message) => ScaffoldMessenger.of(context)
    .showSnackBar(SnackBar(content: Text(message), backgroundColor: pine, behavior: SnackBarBehavior.floating));
