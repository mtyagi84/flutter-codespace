part of 'exchange_rate_screen.dart';

class _TouchRates extends StatelessWidget {
  const _TouchRates(this.form, {required this.canSave, required this.offline});
  final _ExchangeRateScreenState form;
  final bool canSave, offline;

  String get date => '${form._rateDate.day.toString().padLeft(2, '0')} ${form._monthAbbr(form._rateDate.month)} ${form._rateDate.year}';
  String get location =>
      form._locations.where((l) => l['id'] == form._locationId).firstOrNull?['location_name'] as String? ?? '';

  Future<void> _location(BuildContext context) async {
    final f = form;
    final chosen = await DocumentPicker<Map<String, dynamic>>(
            rows: f._locations, title: 'Location', label: (l) => l['location_name'] as String? ?? '')
        .pick(context);
    if (!context.mounted || chosen == null || chosen['id'] == f._locationId) return;
    await f._selectContext(locationId: chosen['id'] as String);
  }

  @override
  Widget build(BuildContext context) {
    final f = form;
    final editable = canSave && !offline;
    final filled = f._rows.where((r) => r.isValid).length;
    return FinanceForm(
        title: f._notice ?? '$filled of ${f._rows.length} currencies filled',
        total: date,
        equivalent: location.isEmpty ? null : location,
        busy: f._loading || f._saving || f._replicating,
        review: editable && f._ratesCurrent && f._rows.isNotEmpty ? f._reviewTouch : null,
        children: [
          if (offline) ...[const DocumentNote('Exchange rates need an online connection.'), space],
          DocumentPanel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            FinancePair(
                FinanceField('Location', location, tap: offline ? null : () => _location(context)),
                FinanceField('Rate date', date, icon: Icons.calendar_today_outlined, tap: offline ? null : f._pickDate)),
            if (f._baseCurrency.isNotEmpty) ...[
              space,
              DocumentText('Rates convert from the base currency, ${f._baseCurrency}.', color: muted, size: DocumentUi.label),
            ],
            if (editable) ...[
              space,
              Wrap(spacing: DocumentUi.sm, children: [
                TextButton.icon(
                    onPressed: !f._ratesCurrent ? null : f._copyFromPrevious,
                    icon: const Icon(Icons.content_copy_outlined),
                    label: const Text('Copy previous date')),
                if (f._canCopyToLocations && f._locations.length > 1)
                  TextButton.icon(
                      onPressed: !f._ratesCurrent || f._replicating ? null : () => f._openCopyDialog(afterFirstSave: false),
                      icon: const Icon(Icons.sync_outlined),
                      label: const Text('Copy to locations')),
              ]),
            ],
          ])),
          if (f._error != null) ...[space, DocumentLoadProblem(f._error!, f._loadRates)],
          if (f._saveError != null) ...[space, DocumentNote(f._saveError!)],
          if (f._error == null && !f._loading && f._rows.isEmpty) ...[
            space,
            DocumentNote(f._baseCurrency.isEmpty
                ? 'Set the base currency in Company Setup first.'
                : 'No active currencies. Add them in Setup, Currencies.'),
          ],
          for (final row in f._rows) ...[
            space,
            DocumentPanel(Column(key: ObjectKey(row), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              DocumentAmountRow(DocumentText(row.currencyCode, bold: true, size: DocumentUi.title), row.currencyName,
                  color: muted, size: DocumentUi.label),
              DocumentText('1 ${f._baseCurrency} = ? ${row.currencyCode}', color: muted, size: DocumentUi.label),
              space,
              FinancePair(
                  FinanceInput('Buying', row.buyingCtrl, number: true, locked: !editable, onChanged: (_) => f._edit(() {})),
                  FinanceInput('Selling', row.sellingCtrl, number: true, locked: !editable, onChanged: (_) => f._edit(() {}))),
              space,
              FinanceInput('Exchange', row.exchangeCtrl, number: true, locked: !editable, onChanged: (_) => f._edit(() {})),
            ])),
          ],
        ]);
  }
}

class _RatesReview extends StatelessWidget {
  const _RatesReview(this.view, {required this.problem});
  final _TouchRates view;
  final String? problem;
  @override
  Widget build(BuildContext context) {
    final f = view.form;
    final rows = f._rows.where((r) => r.isValid).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FinanceReviewPanel(title: 'Exchange rates', total: '${rows.length} currencies', equivalent: view.date, number: view.location),
      for (final r in rows)
        DocumentPair.amount(r.currencyCode,
            'Buy ${r.buyingCtrl.text} · Sell ${r.sellingCtrl.text} · Rate ${r.exchangeCtrl.text}'),
      if (problem != null) DocumentNote(problem!),
      space,
      if (problem == null) DocumentAction('Save rates', () => Navigator.pop(context, true), icon: Icons.save_outlined),
      TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Back to editing')),
    ]);
  }
}
