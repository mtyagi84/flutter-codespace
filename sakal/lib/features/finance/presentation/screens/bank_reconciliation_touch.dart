part of 'bank_reconciliation_matching_screen.dart';

class _TouchReconciliation extends StatelessWidget {
  const _TouchReconciliation(this.form, {required this.format, required this.canMatch, required this.canBook});
  final _BankReconciliationMatchingScreenState form;
  final String format;
  final bool canMatch, canBook;

  String amount(double v) => AppNumberFormat.amount(v, format);

  Future<void> _bank(BuildContext context) async {
    final f = form;
    final chosen = await DocumentPicker<Map<String, dynamic>>(
            rows: f._bankAccounts,
            title: 'Bank account',
            label: (a) => a['bank_name'] as String? ?? '',
            detail: (a) {
              final acc = a['account'] as Map<String, dynamic>?;
              return acc == null ? '' : '[${acc['account_code']}] ${acc['account_name']}';
            })
        .pick(context);
    if (!context.mounted || chosen == null || chosen['id'] == f._bankAccountId) return;
    f._selectBank(chosen['id'] as String);
  }

  @override
  Widget build(BuildContext context) {
    final f = form;
    final bank = f._bankAccounts.where((a) => a['id'] == f._bankAccountId).firstOrNull;
    final book = f._bookLines.where((l) => l.selected).length;
    final stmt = f._statementLines.where((l) => l.selected).length;
    final diff = f._selectedBookTotal - f._selectedStatementTotal;
    final loaded = f._bankAccountId != null && f._loadedBankId == f._bankAccountId && !f._loadingLines;
    return FinanceForm(
        title: f._notice ??
            (f._hasSelection
                ? diff.abs() < 0.01
                    ? 'Selections agree'
                    : 'Difference ${amount(diff.abs())}'
                : 'Tick entries on both sides'),
        total: 'Book ${amount(f._selectedBookTotal)} · Bank ${amount(f._selectedStatementTotal)}',
        equivalent: f._hasSelection ? '$book book · $stmt bank selected' : null,
        busy: f._loadingLines || f._matching,
        review: loaded && f._hasSelection ? () => f._reviewMatch(this) : null,
        children: [
          DocumentPanel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            FinanceField('Bank account', bank?['bank_name'] as String?,
                placeholder: 'Select bank account', icon: Icons.search, tap: () => _bank(context)),
            space,
            FinancePair(
                FinanceField('From', f._fmtDate(f._dateFrom),
                    icon: Icons.calendar_today_outlined, tap: () => f._pickDate(isFrom: true)),
                FinanceField('To', f._fmtDate(f._dateTo),
                    icon: Icons.calendar_today_outlined, tap: () => f._pickDate(isFrom: false))),
            space,
            DocumentAction('Load entries', f._bankAccountId == null ? null : f._load, icon: Icons.search),
            if (canMatch && loaded)
              TextButton.icon(onPressed: f._autoMatch, icon: const Icon(Icons.auto_fix_high), label: const Text('Auto-match')),
          ])),
          if (f._error != null) ...[space, DocumentLoadProblem(f._error!, f._load)],
          if (f._summary != null) ...[space, _ReconciliationSummary(this)],
          if (loaded) ...[
            space,
            SegmentedButton<bool>(
                showSelectedIcon: false,
                style: SegmentedButton.styleFrom(
                    selectedBackgroundColor: green,
                    selectedForegroundColor: Colors.white,
                    backgroundColor: Colors.white,
                    foregroundColor: green,
                    minimumSize: const Size(0, DocumentUi.target),
                    shape: DocumentUi.fieldShape,
                    side: const BorderSide(color: border)),
                segments: [
                  ButtonSegment(value: false, label: Text('Book · ${f._bookLines.length}')),
                  ButtonSegment(value: true, label: Text('Bank · ${f._statementLines.length}')),
                ],
                selected: {f._showBank},
                onSelectionChanged: (s) => f._edit(() => f._showBank = s.single)),
            space,
            if (!f._showBank) ...[
              if (f._bookLines.isEmpty) const DocumentNote('No unreconciled book entries in this period.'),
              for (final l in f._bookLines) ...[
                _PickLine(
                    selected: l.selected,
                    enabled: canMatch,
                    title: '${l.transNo} · ${l.transDate}',
                    detail: [l.voucherTypeCode, if (l.remarks.isNotEmpty) l.remarks].join(' · '),
                    amount: '${l.transNature == 'DR' ? 'Dr' : 'Cr'} ${amount(l.baseAmount)}',
                    toggle: (v) => f._edit(() => l.selected = v)),
                const SizedBox(height: DocumentUi.sm),
              ],
            ] else ...[
              if (f._statementLines.isEmpty) const DocumentNote('No unreconciled statement lines in this period.'),
              for (final l in f._statementLines) ...[
                _PickLine(
                    selected: l.selected,
                    enabled: canMatch,
                    title: '${l.txnNo.isEmpty ? l.statementNo : l.txnNo} · ${l.txnDate}',
                    detail: l.remarks,
                    amount: '${l.debitAmount > 0 ? 'Dr' : 'Cr'} ${amount(l.amount)}',
                    toggle: (v) => f._edit(() => l.selected = v),
                    book: canBook ? () => f._quickEntry(l) : null),
                const SizedBox(height: DocumentUi.sm),
              ],
            ],
          ],
        ]);
  }
}

class _ReconciliationSummary extends StatelessWidget {
  const _ReconciliationSummary(this.view);
  final _TouchReconciliation view;
  @override
  Widget build(BuildContext context) {
    final s = view.form._summary!;
    double v(String k) => (s[k] as num? ?? 0).toDouble();
    final diff = v('reconciliation_diff');
    final tied = diff.abs() < 0.01;
    return DocumentPanel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      DocumentPair.amount('Adjusted book balance', view.amount(v('adjusted_book_balance'))),
      DocumentPair.amount('Adjusted bank balance', view.amount(v('adjusted_bank_balance'))),
      DocumentAmountRow(DocumentText(tied ? 'Reconciled' : 'Difference', bold: true), view.amount(diff),
          color: tied ? green : DocumentUi.warning),
    ]));
  }
}

class _PickLine extends StatelessWidget {
  const _PickLine(
      {required this.selected,
      required this.enabled,
      required this.title,
      required this.detail,
      required this.amount,
      required this.toggle,
      this.book});
  final bool selected, enabled;
  final String title, detail, amount;
  final ValueChanged<bool> toggle;
  final VoidCallback? book;
  @override
  Widget build(BuildContext context) => DocumentPanel(
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Checkbox(value: selected, onChanged: enabled ? (v) => toggle(v ?? false) : null),
        Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          DocumentAmountRow(DocumentText(title, bold: true), amount),
          if (detail.isNotEmpty) DocumentText(detail, color: muted, size: DocumentUi.label, lines: 2),
          if (book != null)
            Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(onPressed: book, icon: const Icon(Icons.add_business_outlined), label: const Text('Book this'))),
        ])),
      ]),
      tap: enabled ? () => toggle(!selected) : null);
}

class _MatchReview extends StatelessWidget {
  const _MatchReview(this.view);
  final _TouchReconciliation view;
  @override
  Widget build(BuildContext context) {
    final f = view.form;
    final diff = f._selectedBookTotal - f._selectedStatementTotal;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FinanceReviewPanel(
          title: 'Match',
          total: view.amount(f._selectedBookTotal),
          equivalent: diff.abs() < 0.01 ? 'Book and bank agree' : 'Difference ${view.amount(diff.abs())}'),
      const DocumentText('Book entries', bold: true),
      for (final l in f._bookLines.where((l) => l.selected))
        DocumentPair.amount('${l.transNo} · ${l.transDate}', view.amount(l.baseAmount)),
      const Divider(color: border),
      const DocumentText('Bank statement lines', bold: true),
      for (final l in f._statementLines.where((l) => l.selected))
        DocumentPair.amount('${l.txnNo.isEmpty ? l.statementNo : l.txnNo} · ${l.txnDate}', view.amount(l.amount)),
      if (!f._canMatch) const DocumentNote('Select lines on both sides whose totals agree before matching.'),
      space,
      if (view.canMatch && f._canMatch)
        DocumentAction('Confirm match', () => Navigator.pop(context, true), icon: Icons.link),
      TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Back to selection')),
    ]);
  }
}

class _QuickEntryForm extends StatefulWidget {
  const _QuickEntryForm(
      {required this.accounts, required this.line, required this.currency, required this.phone, required this.post});
  final List<Map<String, dynamic>> accounts;
  final _StatementLine line;
  final String currency;
  final bool phone;
  final Future<String?> Function(String accountId, double amount, String narration) post;
  @override
  State<_QuickEntryForm> createState() => _QuickEntryFormState();
}

class _QuickEntryFormState extends State<_QuickEntryForm> {
  String? accountId;
  late final amount = TextEditingController(text: widget.line.amount.toStringAsFixed(2));
  late final narration = TextEditingController(text: widget.line.remarks);
  bool busy = false;
  String? problem;

  @override
  void dispose() {
    amount.dispose();
    narration.dispose();
    super.dispose();
  }

  static String _label(Map<String, dynamic> a) => '[${a['account_code']}] ${a['account_name']}';

  Future<void> _submit() async {
    final value = double.tryParse(amount.text.trim()) ?? 0;
    if (accountId == null) {
      setState(() => problem = 'Select the counterpart account.');
      return;
    }
    if (value <= 0) {
      setState(() => problem = 'Enter an amount greater than zero.');
      return;
    }
    setState(() {
      busy = true;
      problem = null;
    });
    final error = await widget.post(accountId!, value, narration.text.trim());
    if (!mounted) return;
    if (error == null) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        busy = false;
        problem = error;
      });
    }
  }

  Future<void> _pick() async {
    final chosen =
        await DocumentPicker<Map<String, dynamic>>(rows: widget.accounts, title: 'Counterpart account', label: _label)
            .pick(context);
    if (mounted && chosen != null) setState(() => accountId = chosen['id'] as String);
  }

  @override
  Widget build(BuildContext context) {
    final phone = widget.phone;
    final current = widget.accounts.where((a) => a['id'] == accountId).firstOrNull;
    return AbsorbPointer(
        absorbing: busy,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          DocumentText(
              'Posts a journal voucher in ${widget.currency.isEmpty ? 'base currency' : widget.currency}. '
              'Use the voucher screens for other currencies.',
              color: muted,
              size: DocumentUi.label),
          const SizedBox(height: DocumentUi.sm),
          if (phone)
            FinanceField('Counterpart account *', current == null ? null : _label(current),
                placeholder: 'Search by name or code', icon: Icons.search, tap: _pick)
          else
            DropdownButtonFormField<String>(
              initialValue: accountId,
              isExpanded: true, isDense: true, itemHeight: null,
              decoration: const InputDecoration(labelText: 'Counterpart Account *'),
              items: widget.accounts
                  .map((a) => DropdownMenuItem(value: a['id'] as String, child: Text(_label(a), overflow: TextOverflow.ellipsis)))
                  .toList(),
              onChanged: (v) => setState(() => accountId = v),
            ),
          const SizedBox(height: DocumentUi.sm),
          phone
              ? FinanceInput('Amount *', amount, number: true)
              : TextField(controller: amount, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Amount *')),
          const SizedBox(height: DocumentUi.sm),
          phone
              ? FinanceInput('Narration', narration)
              : TextField(controller: narration, decoration: const InputDecoration(labelText: 'Narration')),
          FinanceEditorActions(busy: busy, problem: problem, save: _submit, label: 'Post'),
        ]));
  }
}
