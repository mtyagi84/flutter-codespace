import 'dart:async';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/errors/error_presenter.dart';
import '../../../../core/layout/screen_header.dart';
import '../../../../core/models/menu_models.dart';
import '../../../../core/providers/master_cache_providers.dart';
import '../../../../core/providers/session_provider.dart';
import '../../../../core/router/route_names.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/app_logger.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../core/widgets/offline_banner.dart';
import '../../../../core/widgets/sakal_header_action_button.dart';
import '../../data/models/exchange_rate_model.dart';
import '../providers/exchange_rate_providers.dart';
import '../../../../core/utils/deferred_row_disposal.dart';
import '../../../../core/widgets/mobile_document_picker.dart';
import '../../../../core/widgets/mobile_document_widgets.dart';
import '../widgets/finance_touch.dart';

part 'exchange_rate_touch.dart';

MenuFeature? _findFeature(List<MenuModule> modules, String screenPath) {
  for (final mod in modules) {
    for (final grp in mod.groups) {
      for (final feat in grp.features) {
        if (feat.screenName == screenPath) return feat;
      }
    }
  }
  return null;
}

// ── Rate row ──────────────────────────────────────────────────────────────────

class _RateRow implements DisposableRow {
  final String currencyCode;
  final String currencyName;
  final TextEditingController buyingCtrl;
  final TextEditingController sellingCtrl;
  final TextEditingController exchangeCtrl;

  _RateRow({
    required this.currencyCode,
    required this.currencyName,
    String buying   = '',
    String selling  = '',
    String exchange = '',
  })  : buyingCtrl   = TextEditingController(text: buying),
        sellingCtrl  = TextEditingController(text: selling),
        exchangeCtrl = TextEditingController(text: exchange);

  @override
  void dispose() {
    buyingCtrl.dispose();
    sellingCtrl.dispose();
    exchangeCtrl.dispose();
  }

  // Independently user-entered (migration 179) — no longer derived from
  // buying/selling. All three fields are mandatory.
  bool get isBlank => [buyingCtrl, sellingCtrl, exchangeCtrl].every((c) => c.text.trim().isEmpty);

  bool get isValid =>
      (double.tryParse(buyingCtrl.text) ?? 0) > 0 &&
      (double.tryParse(sellingCtrl.text) ?? 0) > 0 &&
      (double.tryParse(exchangeCtrl.text) ?? 0) > 0;
}

// ── Screen ────────────────────────────────────────────────────────────────────

class ExchangeRateScreen extends ConsumerStatefulWidget {
  const ExchangeRateScreen({super.key});

  @override
  ConsumerState<ExchangeRateScreen> createState() => _ExchangeRateScreenState();
}

class _ExchangeRateScreenState extends ConsumerState<ExchangeRateScreen>
    with ScreenHeaderMixin<ExchangeRateScreen>, DeferredRowDisposal<ExchangeRateScreen> {
  @override
  void refreshScreenHeader() {
    if (mounted && ModalRoute.of(context)?.isCurrent != false) super.refreshScreenHeader();
  }

  // Load sequencing, the form as last saved (copying to other locations
  // copies the SAVED rates) and the phone's footer notice.
  int _loadVersion = 0;
  List<String> _savedInput = const [];
  // The location, date and base currency the rows on screen were loaded for.
  // Null while loading or after a failed load, so stale rows never save.
  String? _loadedKey;

  String get _contextKey => '$_locationId|${_fmt(_rateDate)}|$_baseCurrency';
  bool get _ratesCurrent => !_loading && _error == null && _loadedKey != null && _loadedKey == _contextKey;
  bool get _dirty => _ratesCurrent && !listEquals(_savedInput, _inputValues());

  /// Changes the location or date, asking first when edits would be lost.
  Future<void> _selectContext({String? locationId, DateTime? date}) async {
    if ((locationId == null || locationId == _locationId) && (date == null || date == _rateDate)) return;
    if (_dirty) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Discard unsaved rates?'),
          content: const Text('The rates you changed here have not been saved.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep editing')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Discard')),
          ],
        ),
      );
      if (discard != true || !mounted) return;
    }
    setState(() {
      if (locationId != null) _locationId = locationId;
      if (date != null) _rateDate = date;
    });
    await _loadRates();
  }
  String? _notice;
  Timer? _noticeTimer;

  List<String> _inputValues() =>
      [for (final r in _rows) ...[r.buyingCtrl.text, r.sellingCtrl.text, r.exchangeCtrl.text]];

  void _edit(VoidCallback update) => setState(update);

  /// A partly filled currency would otherwise be skipped without a word.
  String? _rowsProblem() {
    final partial = _rows.where((r) => !r.isBlank && !r.isValid).map((r) => r.currencyCode).toList();
    if (partial.isNotEmpty) {
      return 'Enter a Buying, Selling and Exchange rate above zero for ${partial.join(', ')}, or clear them.';
    }
    if (!_rows.any((r) => r.isValid)) return 'Enter a Buying, Selling, and Exchange rate for at least one currency.';
    return null;
  }

  void _notify(String msg, {bool problem = false}) {
    if (!mounted) return;
    if (Responsive.isMobile(context)) {
      if (problem) {
        showDialog<void>(context: context, builder: (_) => DocumentProblemDialog(title: 'Check rates', message: msg));
        return;
      }
      _noticeTimer?.cancel();
      setState(() => _notice = msg);
      _noticeTimer = Timer(const Duration(seconds: 4), () {
        if (mounted) setState(() => _notice = null);
      });
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(msg), backgroundColor: problem ? AppColors.negative : AppColors.positive));
  }

  Future<void> _reviewTouch() async {
    if (_saving || !_ratesCurrent) return;
    FocusScope.of(context).unfocus();
    final problem = _rowsProblem();
    final ok = await drawer<bool>(context, 'Review rates',
        (_) => _RatesReview(_TouchRates(this, canSave: true, offline: false), problem: problem));
    if (ok == true && mounted && problem == null) await _save();
  }

  @override
  ScreenHeaderInfo buildScreenHeader() {
    if (Responsive.isMobile(context)) {
      return ScreenHeaderInfo(
        title: 'Exchange rates',
        subtitle: _baseCurrency.isEmpty ? 'Set the base currency first' : 'Base currency $_baseCurrency',
        mobileBackgroundColor: pine,
      );
    }
    // ref.read, not ref.watch — this method runs inside a deferred
    // microtask (see refreshScreenHeader's own doc comment), not the live
    // widget build phase, so ref.watch would be invalid here. Matches
    // every other screen's own buildScreenHeader() convention.
    final isOffline = ref.read(sessionProvider)?.offlineMode ?? false;
    final menus     = ref.read(menuProvider);
    final feature   = _findFeature(menus, RouteNames.exchangeRates);
    final canSave   = feature != null && (feature.addAllowed || feature.editAllowed);

    return ScreenHeaderInfo(
      title: 'Exchange Rates',
      subtitle: _baseCurrency.isEmpty
          ? 'Set base currency in Company Setup first'
          : 'Daily Buying, Selling & Exchange rates  ·  Base currency: $_baseCurrency',
      actions: (!isOffline && _ratesCurrent && _rows.isNotEmpty && canSave)
          ? [
              SakalHeaderActionButton(
                label: _saving ? 'Saving…' : 'Save Rates',
                icon: Icons.save_outlined,
                kind: SakalActionKind.save,
                loading: _saving,
                onPressed: _saving ? null : _save,
              ),
            ]
          : const [],
    );
  }

  List<Map<String, dynamic>> _locations = [];
  String?   _locationId;
  DateTime  _rateDate     = DateTime.now();
  String    _baseCurrency = '';
  List<_RateRow> _rows   = [];

  bool    _loading     = true;
  String? _error;
  bool    _saving      = false;
  bool    _replicating = false;
  String? _saveError;
  // Whether this location already had ANY rate row for _rateDate before
  // the currently-loaded rows were fetched — used to decide whether a
  // successful _save() is this location's first-ever rate for that date.
  bool    _hadExistingRatesForDate = false;
  // Add/edit rights on this screen — the copy RPC re-checks them (migration 250).
  bool    _canCopyToLocations = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  @override
  void dispose() {
    _noticeTimer?.cancel();
    for (final r in _rows) { r.dispose(); }
    disposeDeferredRows();
    super.dispose();
  }

  // ── Init: load locations + company base currency via shared providers ──────

  Future<void> _init() async {
    final session = ref.read(sessionProvider)!;
    setState(() { _loading = true; _error = null; });
    try {
      final locations    = await ref.read(locationsProvider.future);
      final baseCurrency = await ref.read(baseCurrencyProvider.future);

      if (!mounted) return;
      setState(() {
        _locations    = locations;
        _baseCurrency = baseCurrency;
        _locationId   = session.locationId ??
            (locations.isNotEmpty ? locations.first['id'] as String : null);
      });

      await _loadRates();
    } catch (e, st) {
      AppLogger.error('ExchangeRateInit', e, st);
      if (mounted) setState(() { _loading = false; _error = ErrorPresenter.format(e, action: 'load the setup data'); });
    }
  }

  // ── Load currencies + existing rates for selected date/location ───────────

  Future<void> _loadRates() async {
    if (_locationId == null || _baseCurrency.isEmpty) {
      setState(() => _loading = false);
      return;
    }
    final session = ref.read(sessionProvider)!;
    final version = ++_loadVersion;
    final key = _contextKey;
    setState(() { _loading = true; _error = null; _loadedKey = null; });
    try {
      final currencies = await ref.read(currenciesProvider.future);
      final rates      = await ref.read(exchangeRateRepositoryProvider).getRates(
        clientId:   session.clientId,
        companyId:  session.companyId,
        locationId: _locationId!,
        rateDate:   _fmt(_rateDate),
      );

      if (!mounted || version != _loadVersion) return;
      final rateMap = <String, ExchangeRateModel>{};
      for (final r in rates) { rateMap[r.toCurrency] = r; }
      _hadExistingRatesForDate = rateMap.isNotEmpty;

      // The old fields may still be attached until the next frame.
      for (final r in _rows) { deferRowDisposal(r); }

      final rows = <_RateRow>[];
      for (final c in currencies) {
        final code = c['currency_id'] as String;
        if (code == _baseCurrency) continue;
        final existing = rateMap[code];
        rows.add(_RateRow(
          currencyCode: code,
          currencyName: c['currency_name'] as String? ?? code,
          buying:   existing != null ? _fmtRate(existing.buyingRate) : '',
          selling:  existing != null ? _fmtRate(existing.sellingRate) : '',
          exchange: existing != null ? _fmtRate(existing.exchangeRate) : '',
        ));
      }

      setState(() { _rows = rows; _loading = false; _savedInput = _inputValues(); _loadedKey = key; });
    } catch (e, st) {
      AppLogger.error('ExchangeRateLoad', e, st);
      if (mounted && version == _loadVersion) {
        // The rows belong to the previous location or date: drop them.
        for (final r in _rows) { deferRowDisposal(r); }
        setState(() {
          _rows = [];
          _savedInput = const [];
          _loading = false;
          _error = ErrorPresenter.format(e, action: 'load the rates');
        });
      }
    }
  }

  // ── Copy from most recent previous date ───────────────────────────────────

  Future<void> _copyFromPrevious() async {
    if (_locationId == null || !_ratesCurrent) return;
    final session = ref.read(sessionProvider)!;
    final version = _loadVersion;
    final key = _contextKey;
    setState(() { _loading = true; });
    try {
      final all = await ref.read(exchangeRateRepositoryProvider).getPreviousRates(
        clientId:   session.clientId,
        companyId:  session.companyId,
        locationId: _locationId!,
        beforeDate: _fmt(_rateDate),
      );

      if (!mounted || version != _loadVersion || key != _contextKey) return;
      if (all.isEmpty) {
        setState(() => _loading = false);
        _notify('No previous rates found for this location.');
        return;
      }

      // List is ordered rate_date desc from remote DS; pick first per currency
      final latest = <String, ExchangeRateModel>{};
      for (final r in all) {
        if (!latest.containsKey(r.toCurrency)) latest[r.toCurrency] = r;
      }

      for (final row in _rows) {
        final prev = latest[row.currencyCode];
        if (prev != null) {
          row.buyingCtrl.text   = _fmtRate(prev.buyingRate);
          row.sellingCtrl.text  = _fmtRate(prev.sellingRate);
          row.exchangeCtrl.text = _fmtRate(prev.exchangeRate);
        }
      }
      setState(() => _loading = false);
    } catch (e, st) {
      AppLogger.error('ExchangeRatePrevious', e, st);
      if (!mounted || version != _loadVersion || key != _contextKey) return;
      setState(() => _loading = false);
      _notify(ErrorPresenter.format(e, action: 'load the previous rates'), problem: true);
    }
  }

  // ── Save all valid rows ───────────────────────────────────────────────────

  Future<void> _save() async {
    if (_locationId == null || _saving || !_ratesCurrent) return;
    final session = ref.read(sessionProvider)!;

    final problem = _rowsProblem();
    if (problem != null) {
      _notify(problem, problem: true);
      return;
    }
    final validRows = _rows.where((r) => r.isValid).toList();

    setState(() { _saving = true; _saveError = null; });
    try {
      final payload = validRows.map((r) => {
        'client_id':     session.clientId,
        'company_id':    session.companyId,
        'location_id':   _locationId,
        'rate_date':     _fmt(_rateDate),
        'from_currency': _baseCurrency,
        'to_currency':   r.currencyCode,
        'buying_rate':   double.parse(r.buyingCtrl.text),
        'selling_rate':  double.parse(r.sellingCtrl.text),
        'exchange_rate': double.parse(r.exchangeCtrl.text),
        'source':        'MANUAL',
        'created_by':    session.userId,
        'updated_by':    session.userId,
      }).toList();

      final wasFirstEverForDate = !_hadExistingRatesForDate;
      await ref.read(exchangeRateRepositoryProvider).saveRates(payload);

      if (mounted) {
        setState(() { _saving = false; _hadExistingRatesForDate = true; _savedInput = _inputValues(); });
        _notify('Exchange rates saved.');
        if (wasFirstEverForDate && _locations.length > 1 && _canCopyToLocations) {
          await _openCopyDialog(afterFirstSave: true);
        }
      }
    } catch (e, st) {
      AppLogger.error('ExchangeRateSave', e, st);
      if (mounted) { setState(() {
        _saving    = false;
        _saveError = ErrorPresenter.format(e, action: 'save the rates');
      }); }
      if (mounted && Responsive.isMobile(context)) _notify(_saveError!, problem: true);
    }
  }

  // ── Copy this date's rates to chosen locations (migration 250) ───────────

  /// After a date's first save it pre-ticks only the locations with no rate for
  /// that date; from the button it pre-ticks every other location. Either way
  /// rates a location already has are kept unless the user unticks that option.
  Future<void> _openCopyDialog({required bool afterFirstSave}) async {
    if (_locationId == null || !_ratesCurrent) return;
    if (!afterFirstSave && !listEquals(_savedInput, _inputValues())) {
      _notify('Save the rates first. Copying uses the saved rates for this date.', problem: true);
      return;
    }
    final session = ref.read(sessionProvider)!;
    final rateDate = _fmt(_rateDate);
    final fromLocationId = _locationId!;
    final key = _contextKey;
    final List<ExchangeRateModel> existing;
    try {
      existing = await ref.read(exchangeRateRepositoryProvider).getRatesForDate(
        clientId: session.clientId, companyId: session.companyId, rateDate: rateDate,
      );
    } catch (e, st) {
      AppLogger.error('ExchangeRateCopyLoad', e, st);
      if (mounted) setState(() => _saveError = ErrorPresenter.format(e, action: 'load the other locations\' rates'));
      return;
    }
    if (!mounted || key != _contextKey) return;

    final byLocation = <String, List<ExchangeRateModel>>{};
    for (final r in existing) {
      byLocation.putIfAbsent(r.locationId, () => []).add(r);
    }
    final targets = _locations.where((l) => l['id'] != _locationId).toList();
    final fromName = _locations.firstWhere((l) => l['id'] == _locationId, orElse: () => const {})['location_name'] as String? ?? '';
    final initial = afterFirstSave
        ? targets.where((l) => (byLocation[l['id']] ?? const []).isEmpty).map((l) => l['id'] as String).toSet()
        : targets.map((l) => l['id'] as String).toSet();
    if (afterFirstSave && initial.isEmpty) return; // every other location already has a rate for this date

    final choice = await showDialog<_CopyChoice>(
      context: context,
      builder: (_) => _CopyRatesDialog(
        dateLabel: '${_rateDate.day} ${_monthAbbr(_rateDate.month)} ${_rateDate.year}',
        fromName: fromName,
        targets: targets,
        existingByLocation: byLocation,
        initiallySelected: initial,
        fmtRate: _fmtRate,
      ),
    );
    if (choice == null || choice.locationIds.isEmpty || !mounted || key != _contextKey) return;

    setState(() { _replicating = true; _saveError = null; });
    try {
      final result = await ref.read(exchangeRateRepositoryProvider).copyToLocations(
        clientId: session.clientId,
        companyId: session.companyId,
        fromLocationId: fromLocationId,
        rateDate: rateDate,
        toLocationIds: choice.locationIds.toList(),
        skipExisting: choice.keepExisting,
        userId: session.userId,
      );
      if (!mounted) return;
      setState(() => _replicating = false);
      final written = result['written'] ?? 0;
      final skipped = result['skipped'] ?? 0;
      final locations = result['locations'] ?? 0;
      _notify('Copied to $locations location${locations == 1 ? '' : 's'}: $written rate${written == 1 ? '' : 's'} written'
          '${skipped > 0 ? ', $skipped kept as they were' : ''}.');
    } catch (e, st) {
      AppLogger.error('ExchangeRateCopy', e, st);
      if (mounted) {
        setState(() {
          _replicating = false;
          _saveError   = ErrorPresenter.format(e, action: 'copy the rates');
        });
      }
    }
  }

  // ── Date picker ───────────────────────────────────────────────────────────

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _rateDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2099),
    );
    if (picked != null) await _selectContext(date: picked);
  }

  // ── Helpers ───────────────────────────────────────────────────────────────

  String _fmt(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  // Smart precision: matches DB storage (numeric 18,8) while avoiding
  // unnecessary trailing zeros for large rates.
  String _fmtRate(double rate) {
    if (rate >= 1000) return rate.toStringAsFixed(2);
    if (rate >= 1)    return rate.toStringAsFixed(4);
    return rate.toStringAsFixed(8); // sub-1 rates need full 8 places
  }

  String _monthAbbr(int m) => const [
    '', 'Jan','Feb','Mar','Apr','May','Jun',
    'Jul','Aug','Sep','Oct','Nov','Dec'
  ][m];

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final session   = ref.watch(sessionProvider);
    final isOffline = session?.offlineMode ?? false;
    final isMobile  = Responsive.isMobile(context);

    final menus   = ref.watch(menuProvider);
    final feature = _findFeature(menus, RouteNames.exchangeRates);

    if (feature == null) {
      return const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.lock_outline, size: 48, color: Color(0xFFADB5BD)),
            SizedBox(height: 12),
            Text('You do not have access to this screen.',
                style: TextStyle(color: Color(0xFF6B7280))),
          ],
        ),
      );
    }

    final canCopy = feature.addAllowed || feature.editAllowed;
    // Copying to other locations is saving the rate there too — same right as
    // Save (migration 250 re-checks it server-side).
    _canCopyToLocations = canCopy && !isOffline;

    // Title + subtitle + Save button now live in the shared TopBar via
    // ScreenHeaderMixin (see CLAUDE.md's "Screen header" pattern) — not
    // rendered here as body content.
    refreshScreenHeader();

    if (isMobile) return _TouchRates(this, canSave: canCopy, offline: isOffline);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (isOffline) const OfflineBanner(),

        // ── Location + Date controls ─────────────────────────────────────────
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
          child: Wrap(
            spacing: 12, runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: isMobile ? double.infinity : 260,
                child: DropdownButtonFormField<String>(
                  decoration: const InputDecoration(
                    labelText: 'Location',
                    border: OutlineInputBorder(),
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  ),
                  key: ValueKey(_locationId),
                  initialValue: _locationId,
                  items: _locations.map((l) => DropdownMenuItem(
                    value: l['id'] as String,
                    child: Text(l['location_name'] as String),
                  )).toList(),
                  onChanged: isOffline ? null : (v) => _selectContext(locationId: v),
                ),
              ),

              // Date chip
              InkWell(
                onTap: isOffline ? null : _pickDate,
                borderRadius: BorderRadius.circular(4),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.grey.shade400),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.calendar_today_outlined,
                        size: 15, color: AppColors.primary),
                    const SizedBox(width: 8),
                    Text(
                      '${_rateDate.day.toString().padLeft(2,'0')} '
                      '${_monthAbbr(_rateDate.month)} '
                      '${_rateDate.year}',
                      style: const TextStyle(fontSize: 14),
                    ),
                    const SizedBox(width: 4),
                    Icon(Icons.arrow_drop_down, size: 18, color: Colors.grey.shade600),
                  ]),
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 12),

        // ── Action buttons ───────────────────────────────────────────────────
        if (!isOffline && canCopy)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              if (canCopy)
                OutlinedButton.icon(
                  icon: const Icon(Icons.content_copy_outlined, size: 15),
                  label: const Text('Copy from Previous Date'),
                  onPressed: !_ratesCurrent ? null : _copyFromPrevious,
                ),
              if (_canCopyToLocations && _locations.length > 1)
                OutlinedButton.icon(
                  icon: _replicating
                      ? const SizedBox(width: 14, height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.sync_outlined, size: 15),
                  label: const Text('Copy to Locations…'),
                  onPressed: (!_ratesCurrent || _replicating) ? null : () => _openCopyDialog(afterFirstSave: false),
                ),
            ]),
          ),

        const SizedBox(height: 12),

        // ── Error banners ────────────────────────────────────────────────────
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.negative.withValues(alpha: 0.08),
                border: Border.all(color: AppColors.negative.withValues(alpha: 0.3)),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Row(children: [
                const Icon(Icons.error_outline, color: AppColors.negative, size: 16),
                const SizedBox(width: 8),
                Expanded(child: Text(_error!,
                    style: const TextStyle(color: AppColors.negative, fontSize: 13))),
                TextButton(onPressed: _loadRates, child: const Text('Retry')),
              ]),
            ),
          ),

        if (_saveError != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.negative.withValues(alpha: 0.08),
                border: Border.all(color: AppColors.negative.withValues(alpha: 0.3)),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(_saveError!,
                  style: const TextStyle(color: AppColors.negative, fontSize: 13)),
            ),
          ),

        // ── Main content ─────────────────────────────────────────────────────
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _rows.isEmpty
                  ? _buildEmpty()
                  : isMobile
                      ? _buildMobileList()
                      : _buildDesktopTable(),
        ),

        // Save action now lives top-right in the shared TopBar (see
        // buildScreenHeader() above), matching every other entry screen's
        // convention — no body-level button here anymore.
        const SizedBox(height: 16),
      ],
    );
  }

  // ── Desktop table ─────────────────────────────────────────────────────────

  Widget _buildDesktopTable() {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
      child: Column(children: [
        Container(
          decoration: const BoxDecoration(
            color: AppColors.primary,
            borderRadius: BorderRadius.vertical(top: Radius.circular(8)),
          ),
          child: Row(children: [
            _colHdr('Currency',      flex: 3),
            _colHdr('Buying Rate',   flex: 2),
            _colHdr('Selling Rate',  flex: 2),
            _colHdr('Exchange Rate', flex: 2),
          ]),
        ),
        Container(
          decoration: BoxDecoration(
            border: Border.all(color: Colors.grey.shade200),
            borderRadius: const BorderRadius.vertical(bottom: Radius.circular(8)),
          ),
          child: ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: _rows.length,
            separatorBuilder: (_, __) => Divider(height: 1, color: Colors.grey.shade200),
            itemBuilder: (_, i) => _buildDesktopRow(_rows[i]),
          ),
        ),
      ]),
    );
  }

  Widget _colHdr(String label, {int flex = 1}) => Expanded(
    flex: flex,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Text(label,
          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600,
              fontSize: 13)),
    ),
  );

  Widget _buildDesktopRow(_RateRow row) {
    return StatefulBuilder(
      builder: (_, setRowState) {
        return Container(
          color: Colors.white,
          child: Row(children: [
            Expanded(
              flex: 3,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(row.currencyCode,
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                  Text(row.currencyName,
                      style: const TextStyle(fontSize: 11, color: Color(0xFF6B7280))),
                ]),
              ),
            ),
            Expanded(
              flex: 2,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: _rateField(row.buyingCtrl, () => setRowState(() {})),
              ),
            ),
            Expanded(
              flex: 2,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: _rateField(row.sellingCtrl, () => setRowState(() {})),
              ),
            ),
            Expanded(
              flex: 2,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: _rateField(row.exchangeCtrl, () => setRowState(() {})),
              ),
            ),
          ]),
        );
      },
    );
  }

  // ── Mobile cards ──────────────────────────────────────────────────────────

  Widget _buildMobileList() {
    return ListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      itemCount: _rows.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, i) => StatefulBuilder(
        builder: (_, setRowState) {
          final row = _rows[i];
          return Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
              side: BorderSide(color: Colors.grey.shade200),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Text(row.currencyCode,
                      style: const TextStyle(fontWeight: FontWeight.w700,
                          fontSize: 16, color: AppColors.primary)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(row.currencyName,
                        style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280))),
                  ),
                ]),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Buying',
                          style: TextStyle(fontSize: 11, color: Color(0xFF6B7280))),
                      const SizedBox(height: 4),
                      _rateField(row.buyingCtrl, () => setRowState(() {})),
                    ],
                  )),
                  const SizedBox(width: 12),
                  Expanded(child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Selling',
                          style: TextStyle(fontSize: 11, color: Color(0xFF6B7280))),
                      const SizedBox(height: 4),
                      _rateField(row.sellingCtrl, () => setRowState(() {})),
                    ],
                  )),
                  const SizedBox(width: 12),
                  Expanded(child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Exchange',
                          style: TextStyle(fontSize: 11, color: Color(0xFF6B7280))),
                      const SizedBox(height: 4),
                      _rateField(row.exchangeCtrl, () => setRowState(() {})),
                    ],
                  )),
                ]),
              ]),
            ),
          );
        },
      ),
    );
  }

  // ── Shared numeric input ──────────────────────────────────────────────────

  Widget _rateField(TextEditingController ctrl, VoidCallback onChange) {
    return TextFormField(
      controller: ctrl,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
      onChanged: (_) => onChange(),
      style: const TextStyle(fontSize: 14),
      decoration: const InputDecoration(
        border: OutlineInputBorder(),
        isDense: true,
        contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      ),
    );
  }

  // ── Empty state ───────────────────────────────────────────────────────────

  Widget _buildEmpty() {
    final msg = _baseCurrency.isEmpty
        ? 'Base currency not set — configure Company Setup first.'
        : 'No active currencies found.\nAdd currencies in Setup → Currencies.';
    return Center(
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        const Icon(Icons.currency_exchange_outlined, size: 52, color: Color(0xFFADB5BD)),
        const SizedBox(height: 14),
        Text(msg, textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFF6B7280), fontSize: 14)),
      ]),
    );
  }
}

// ── Copy-to-locations dialog ──────────────────────────────────────────────────

class _CopyChoice {
  final Set<String> locationIds;
  final bool keepExisting;
  const _CopyChoice(this.locationIds, this.keepExisting);
}

class _CopyRatesDialog extends StatefulWidget {
  final String dateLabel;
  final String fromName;
  final List<Map<String, dynamic>> targets;
  final Map<String, List<ExchangeRateModel>> existingByLocation;
  final Set<String> initiallySelected;
  final String Function(double) fmtRate;

  const _CopyRatesDialog({
    required this.dateLabel,
    required this.fromName,
    required this.targets,
    required this.existingByLocation,
    required this.initiallySelected,
    required this.fmtRate,
  });

  @override
  State<_CopyRatesDialog> createState() => _CopyRatesDialogState();
}

class _CopyRatesDialogState extends State<_CopyRatesDialog> {
  late final Set<String> _selected = {...widget.initiallySelected};
  bool _keepExisting = true;

  String _existingSummary(String locationId) {
    final rates = widget.existingByLocation[locationId] ?? const [];
    if (rates.isEmpty) return 'No rate for this date yet';
    return 'Has: ${rates.map((r) => '${r.toCurrency} ${widget.fmtRate(r.exchangeRate)}').join(' · ')}';
  }

  @override
  Widget build(BuildContext context) {
    final count = _selected.length;
    return AlertDialog(
      title: const Text('Copy Rates to Other Locations'),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Copies the rates saved at ${widget.fromName} for ${widget.dateLabel}.',
                style: const TextStyle(fontSize: 13, color: AppColors.textSecondary)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: [
              TextButton(
                onPressed: () => setState(() => _selected
                  ..clear()
                  ..addAll(widget.targets.map((l) => l['id'] as String))),
                child: const Text('Select all'),
              ),
              TextButton(onPressed: () => setState(_selected.clear), child: const Text('Clear')),
            ]),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final l in widget.targets)
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: _selected.contains(l['id']),
                      onChanged: (v) => setState(() {
                        if (v == true) { _selected.add(l['id'] as String); } else { _selected.remove(l['id']); }
                      }),
                      title: Text(l['location_name'] as String? ?? ''),
                      subtitle: Text(_existingSummary(l['id'] as String), style: const TextStyle(fontSize: 12)),
                    ),
                ],
              ),
            ),
            const Divider(),
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _keepExisting,
              onChanged: (v) => setState(() => _keepExisting = v ?? true),
              title: const Text('Keep rates a location already has'),
              subtitle: Text(
                _keepExisting
                    ? 'Only currencies missing at a location are filled in.'
                    : 'Rates already entered at the chosen locations for this date will be replaced.',
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context, rootNavigator: true).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: count == 0
              ? null
              : () => Navigator.of(context, rootNavigator: true).pop(_CopyChoice(_selected, _keepExisting)),
          child: Text(count == 0 ? 'Copy' : 'Copy to $count location${count == 1 ? '' : 's'}'),
        ),
      ],
    );
  }
}
