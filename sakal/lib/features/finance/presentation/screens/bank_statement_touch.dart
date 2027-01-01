part of 'bank_statement_entry_screen.dart';

enum _StatementAction { save, saveApprove, approve }

class _TouchStatement extends StatelessWidget {
  const _TouchStatement(this.form, {required this.format, required this.canSave, required this.canApprove});
  final _BankStatementEntryScreenState form;
  final String format;
  final bool canSave, canApprove;

  String amount(double v) => AppNumberFormat.amount(v, format);
  int get unreviewed => form._lines.where((l) => !l.isReviewed).length;

  Future<void> _bank(BuildContext context) async {
    final f = form;
    final chosen = await DocumentPicker<Map<String, dynamic>>(
            rows: f._bankAccounts, title: 'Bank account', label: _BankStatementEntryScreenState._bankLabel)
        .pick(context);
    if (!context.mounted || chosen == null) return;
    f._edit(() {
      f._bankAccountId = chosen['id'] as String;
      f._formatId = chosen['default_format_id'] as String?;
    });
  }

  Future<void> _format(BuildContext context) async {
    final f = form;
    final chosen = await DocumentPicker<Map<String, dynamic>>(
            rows: f._formats, title: 'Statement format', label: (m) => '${m['format_name']} (${m['file_type']})')
        .pick(context);
    if (context.mounted && chosen != null) f._edit(() => f._formatId = chosen['id'] as String);
  }

  @override
  Widget build(BuildContext context) {
    final f = form;
    final locked = !canSave;
    final debit = f._lines.fold(0.0, (s, l) => s + (double.tryParse(l.debitCtrl.text.trim()) ?? 0));
    final credit = f._lines.fold(0.0, (s, l) => s + (double.tryParse(l.creditCtrl.text.trim()) ?? 0));
    final bank = f._bankAccounts.where((a) => a['id'] == f._bankAccountId).firstOrNull;
    final fmt = f._selectedFormat;
    return FinanceForm(
        title: f._notice ?? (unreviewed > 0 ? '$unreviewed to review' : '${f._lines.length} lines'),
        total: 'Dr ${amount(debit)} · Cr ${amount(credit)}',
        busy: f._saving || f._parsing,
        review: () => f._reviewTouch(this),
        children: [
          if (f._status != 'DRAFT') ...[DocumentNote('This statement is ${f._status.toLowerCase()}.'), space],
          DocumentPanel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            FinanceField('Bank account', bank == null ? null : _BankStatementEntryScreenState._bankLabel(bank),
                placeholder: 'Select bank account', icon: Icons.search, tap: locked ? null : () => _bank(context)),
            space,
            FinanceField('Statement format', fmt == null ? null : '${fmt['format_name']} (${fmt['file_type']})',
                placeholder: 'Select format', tap: locked ? null : () => _format(context)),
            space,
            FinancePair(
                FinanceField('Period from', f._periodFrom == null ? null : f._ymd(f._periodFrom!),
                    icon: Icons.calendar_today_outlined,
                    placeholder: 'Select date',
                    tap: locked ? null : () => f._pickInto((d) => f._periodFrom = d, f._periodFrom)),
                FinanceField('Period to', f._periodTo == null ? null : f._ymd(f._periodTo!),
                    icon: Icons.calendar_today_outlined,
                    placeholder: 'Select date',
                    tap: locked ? null : () => f._pickInto((d) => f._periodTo = d, f._periodTo))),
            space,
            FinancePair(
                FinanceInput('Opening balance', f._openingCtrl, number: true, locked: locked, onChanged: (_) => f._edit(() {})),
                FinanceInput('Closing balance', f._closingCtrl, number: true, locked: locked, onChanged: (_) => f._edit(() {}))),
          ])),
          if (canSave) ...[
            space,
            DocumentPanel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              DocumentAction(f._parsing ? 'Reading file…' : 'Upload statement file', f._parsing ? null : f._pickAndParseFile,
                  icon: Icons.upload_file),
              if (fmt != null && fmt['file_type'] != 'PDF')
                TextButton.icon(
                    onPressed: f._downloadTemplate, icon: const Icon(Icons.download), label: const Text('Download blank template')),
            ])),
          ],
          if (f._parseResultMessage != null) ...[space, DocumentNote(f._parseResultMessage!)],
          if (unreviewed > 0) ...[
            space,
            DocumentPanel(Row(children: [
              const Icon(Icons.warning_amber_rounded, color: DocumentUi.warning),
              gap,
              Expanded(child: DocumentText('$unreviewed lines extracted from PDF need review before approval.', lines: 3)),
              TextButton(onPressed: f._jumpToNextUnreviewed, child: const Text('Next')),
            ])),
          ],
          space,
          Row(children: [
            Expanded(
                child: DocumentText('Statement lines${f._lines.isEmpty ? '' : ' · ${f._lines.length}'}',
                    bold: true, size: DocumentUi.title)),
            if (canSave)
              TextButton.icon(onPressed: f._addTouchLine, icon: const Icon(Icons.add), label: const Text('Add line')),
          ]),
          if (f._lines.isEmpty) const DocumentNote('No lines yet. Upload a statement file or add lines by hand.'),
          for (var i = 0; i < f._lines.length; i++) ...[
            _StatementLineCard(this, f._lines[i], i, key: GlobalObjectKey(f._lines[i])),
            const SizedBox(height: DocumentUi.sm),
          ],
        ]);
  }
}

class _StatementLineCard extends StatelessWidget {
  const _StatementLineCard(this.view, this.line, this.index, {super.key});
  final _TouchStatement view;
  final _LineRow line;
  final int index;

  @override
  Widget build(BuildContext context) {
    final f = view.form;
    final debit = double.tryParse(line.debitCtrl.text.trim()) ?? 0;
    final credit = double.tryParse(line.creditCtrl.text.trim()) ?? 0;
    final remarks = line.remarksCtrl.text.trim();
    return DocumentPanel(
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          DocumentAmountRow(
              DocumentText(
                  [line.txnDate == null ? 'No date' : f._ymd(line.txnDate!), if (line.txnNoCtrl.text.trim().isNotEmpty) line.txnNoCtrl.text.trim()]
                      .join(' · '),
                  bold: true),
              debit > 0 ? 'Dr ${view.amount(debit)}' : credit > 0 ? 'Cr ${view.amount(credit)}' : '—',
              color: debit > 0 ? ink : green),
          if (remarks.isNotEmpty) DocumentText(remarks, color: muted, size: DocumentUi.label, lines: 2),
          if (!line.isReviewed)
            Row(children: [
              const Icon(Icons.warning_amber_rounded, size: DocumentUi.smallIcon, color: DocumentUi.warning),
              const SizedBox(width: DocumentUi.xs),
              const Expanded(child: DocumentText('Extracted from PDF · check it', color: DocumentUi.warning, size: DocumentUi.label)),
              if (view.canSave)
                TextButton(onPressed: () => f._edit(() => line.isReviewed = true), child: const Text('Mark reviewed')),
            ]),
        ]),
        tap: () => f._editLine(line, index, view.canSave));
  }
}

class _StatementLineEditor extends StatefulWidget {
  const _StatementLineEditor(this.form, this.line, {required this.locked});
  final _BankStatementEntryScreenState form;
  final _LineRow line;
  final bool locked;
  @override
  State<_StatementLineEditor> createState() => _StatementLineEditorState();
}

class _StatementLineEditorState extends State<_StatementLineEditor> {
  @override
  Widget build(BuildContext context) {
    final f = widget.form;
    final l = widget.line;
    final locked = widget.locked;
    void changed(String _) => f._edit(() {});
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FinancePair(
          FinanceField('Date', l.txnDate == null ? null : f._ymd(l.txnDate!),
              icon: Icons.calendar_today_outlined,
              placeholder: 'Select date',
              tap: locked
                  ? null
                  : () async {
                      final d = await f._pickDate(l.txnDate);
                      if (d != null && mounted) {
                        setState(() => l.txnDate = d);
                        f._edit(() {});
                      }
                    }),
          FinanceInput('Txn no.', l.txnNoCtrl, locked: locked, onChanged: changed)),
      space,
      FinanceInput('Remarks', l.remarksCtrl, locked: locked, onChanged: changed),
      space,
      FinancePair(FinanceInput('Debit', l.debitCtrl, number: true, locked: locked, onChanged: changed),
          FinanceInput('Credit', l.creditCtrl, number: true, locked: locked, onChanged: changed)),
      space,
      FinanceInput('Running balance', l.balanceCtrl, number: true, locked: locked, onChanged: changed),
      if (!l.isReviewed && !locked) ...[
        space,
        OutlinedButton.icon(
            onPressed: () {
              setState(() => l.isReviewed = true);
              f._edit(() {});
            },
            icon: const Icon(Icons.check),
            label: const Text('Mark reviewed')),
      ],
      space,
      if (!locked)
        TextButton.icon(
            onPressed: () => Navigator.pop(context, true),
            icon: const Icon(Icons.delete_outline, color: DocumentUi.warning),
            label: const Text('Remove line')),
      DocumentAction('Done', () => Navigator.pop(context)),
    ]);
  }
}

class _StatementReview extends StatelessWidget {
  const _StatementReview(this.view);
  final _TouchStatement view;
  @override
  Widget build(BuildContext context) {
    final f = view.form;
    final debit = f._lines.fold(0.0, (s, l) => s + (double.tryParse(l.debitCtrl.text.trim()) ?? 0));
    final credit = f._lines.fold(0.0, (s, l) => s + (double.tryParse(l.creditCtrl.text.trim()) ?? 0));
    final bank = f._bankAccounts.where((a) => a['id'] == f._bankAccountId).firstOrNull;
    final blocked = view.unreviewed > 0;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FinanceReviewPanel(
          title: 'Bank statement',
          total: '${f._lines.length} lines',
          equivalent: 'Dr ${view.amount(debit)} · Cr ${view.amount(credit)}',
          number: f.widget.statementNo),
      DocumentPair('Bank account', bank == null ? 'Not selected' : _BankStatementEntryScreenState._bankLabel(bank)),
      DocumentPair('Period', [
        f._periodFrom == null ? '—' : f._ymd(f._periodFrom!),
        f._periodTo == null ? '—' : f._ymd(f._periodTo!),
      ].join(' – ')),
      DocumentPair.amount('Opening balance', f._openingCtrl.text.isEmpty ? '0' : f._openingCtrl.text),
      DocumentPair.amount('Closing balance', f._closingCtrl.text.isEmpty ? '0' : f._closingCtrl.text),
      if (blocked) DocumentNote('${view.unreviewed} lines still need review. Approval is blocked until they are checked.'),
      space,
      if (view.canSave)
        DocumentAction('Save draft', () => Navigator.pop(context, _StatementAction.save), icon: Icons.save_outlined),
      if (view.canSave && view.canApprove && !blocked) ...[
        const SizedBox(height: DocumentUi.sm),
        OutlinedButton(
            style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, DocumentUi.target),
                shape: DocumentUi.fieldShape,
                side: const BorderSide(color: green)),
            onPressed: () => Navigator.pop(context, _StatementAction.saveApprove),
            child: const Text('Save & approve')),
      ],
      if (!view.canSave && view.canApprove && f._status == 'DRAFT' && !f._isNew && !blocked)
        DocumentAction('Approve statement', () => Navigator.pop(context, _StatementAction.approve), icon: Icons.check),
      TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(view.canSave ? 'Back to editing' : 'Close review')),
    ]);
  }
}
