import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/errors/error_presenter.dart';
import '../../../../core/layout/screen_header.dart';
import '../../../../core/providers/master_cache_providers.dart';
import '../../../../core/providers/session_provider.dart';
import '../../../../core/router/route_names.dart';
import '../../../../core/sync/sync_engine.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/theme_presets.dart';
import '../../../../core/utils/app_logger.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../core/utils/screen_permission_mixin.dart';
import '../../../../core/widgets/mobile_document_list.dart';
import '../../../../core/widgets/mobile_document_picker.dart';
import '../../../../core/widgets/mobile_document_widgets.dart';
import '../../../../core/widgets/offline_banner.dart';
import '../../../../core/widgets/pending_sync_badge.dart';
import '../../../../core/widgets/sakal_adaptive_list.dart';
import '../../../../core/widgets/sakal_field_card.dart';
import '../../data/models/price_master_header.dart';
import '../providers/price_master_providers.dart';

part 'price_master_list_phone.dart';

class PriceMasterListScreen extends ConsumerStatefulWidget {
  const PriceMasterListScreen({super.key});

  @override
  ConsumerState<PriceMasterListScreen> createState() => _PriceMasterListScreenState();
}

class _PriceMasterListScreenState extends ConsumerState<PriceMasterListScreen>
    with ScreenPermissionMixin<PriceMasterListScreen>, ScreenHeaderMixin<PriceMasterListScreen> {
  @override String get screenName => RouteNames.salesPriceMaster;

  @override
  ScreenHeaderInfo buildScreenHeader() => ScreenHeaderInfo(
        title: Responsive.isMobile(context) ? 'Price master' : 'Sales Price Master',
        subtitle: Responsive.isMobile(context) ? ref.read(sessionProvider)?.companyName : null,
        mobileBackgroundColor: pine,
        actions: canAdd && !Responsive.isMobile(context)
            ? [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilledButton.icon(
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('New Batch'),
                    onPressed: _openNew,
                  ),
                ),
              ]
            : const [],
      );

  List<PriceMasterHeader> _rows = [];
  List<Map<String, dynamic>> _locations = [];
  Set<String> _pendingIds = {};
  bool    _loading = true;
  String? _error;
  String? _filterStatus;
  String? _filterPriceType;
  String? _filterLocationId;
  DateTime? _effFrom;
  DateTime? _effTo;
  final _searchCtrl = TextEditingController();
  String _searchText = '';

  static const _statusColors = {'DRAFT': AppColors.badgeDraft, 'APPROVED': AppColors.positive};

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(() => setState(() => _searchText = _searchCtrl.text.trim().toLowerCase()));
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  int _loadVersion = 0;

  @override
  void refreshScreenHeader() {
    if (mounted && ModalRoute.of(context)?.isCurrent != false) super.refreshScreenHeader();
  }

  Future<void> _load() async {
    final version = ++_loadVersion;
    final session = ref.read(sessionProvider)!;
    setState(() { _loading = true; _error = null; });
    try {
      final results = await Future.wait([
        ref.read(priceMasterRepositoryProvider).listBatches(
          clientId: session.clientId, companyId: session.companyId,
          status: _filterStatus, priceType: _filterPriceType, locationId: _filterLocationId,
        ),
        ref.read(syncEngineProvider).pendingDocumentIds('PRICE_MASTER'),
        ref.read(accessibleLocationsProvider.future),
      ]);
      if (mounted && version == _loadVersion) {
        setState(() {
          _rows       = results[0] as List<PriceMasterHeader>;
          _pendingIds = results[1] as Set<String>;
          _locations  = results[2] as List<Map<String, dynamic>>;
          _loading    = false;
        });
      }
    } catch (e, st) {
      AppLogger.error('PriceMasterListLoad', e, st);
      if (mounted && version == _loadVersion) setState(() { _loading = false; _error = ErrorPresenter.format(e, action: 'load price batches'); });
    }
  }

  List<PriceMasterHeader> get _filtered {
    var result = _rows;
    if (_searchText.isNotEmpty) {
      result = result.where((r) =>
          r.entryNo.toLowerCase().contains(_searchText) ||
          (r.customerName ?? '').toLowerCase().contains(_searchText)).toList();
    }
    if (_effFrom != null) {
      result = result.where((r) {
        final d = DateTime.tryParse(r.effectiveDate ?? '');
        return d != null && !d.isBefore(_effFrom!);
      }).toList();
    }
    if (_effTo != null) {
      result = result.where((r) {
        final d = DateTime.tryParse(r.effectiveDate ?? '');
        return d != null && !d.isAfter(_effTo!);
      }).toList();
    }
    return result;
  }

  Future<void> _openNew() async {
    await context.push(RouteNames.salesPriceMasterEntry);
    if (mounted) _load();
  }

  Future<void> _openEdit(PriceMasterHeader r) async {
    await context.push(RouteNames.salesPriceMasterEntry,
        extra: {'entryNo': r.entryNo, 'entryDate': r.entryDate});
    if (mounted) _load();
  }

  bool _isFutureEffective(PriceMasterHeader r) {
    final d = DateTime.tryParse(r.effectiveDate ?? '');
    return d != null && d.isAfter(DateTime.now());
  }

  String _displayDate(String? iso) {
    if (iso == null || iso.isEmpty) return '—';
    final d = DateTime.tryParse(iso);
    if (d == null) return iso;
    const m = ['','Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
    return '${d.day.toString().padLeft(2, '0')} ${m[d.month]} ${d.year}';
  }

  Future<void> _pickEffFilterDate(DateTime? current, ValueChanged<DateTime?> onPicked) async {
    final d = await showDatePicker(context: context, initialDate: current ?? DateTime.now(),
        firstDate: DateTime(2020), lastDate: DateTime(2100));
    if (d != null) onPicked(d);
  }

  @override
  Widget build(BuildContext context) {
    // Title + New Batch button live in the shared TopBar via
    // ScreenHeaderMixin (see CLAUDE.md's "Screen header" pattern) — not
    // rendered here as body content.
    refreshScreenHeader();
    final session   = ref.watch(sessionProvider);
    final isOffline = session?.offlineMode ?? false;
    final rows = _filtered;
    final isMobile = Responsive.isMobile(context);
    // AppShell already owns the mobile offline banner.
    if (isMobile) return _PriceList(page: this, rows: rows);

    final typeField = SakalFieldCard(
      label: 'Type', editable: true,
      child: DropdownButtonFormField<String?>(
        initialValue: _filterPriceType,
        isExpanded: true, isDense: true, itemHeight: null,
        decoration: SakalFieldCard.bareDecoration,
        style: SakalFieldCard.valueTextStyle(ref.watch(isCompactDensityProvider)),
        items: const [
          DropdownMenuItem(value: null, child: Text('All Types')),
          DropdownMenuItem(value: 'GENERIC', child: Text('Generic')),
          DropdownMenuItem(value: 'CUSTOMER', child: Text('Customer-Specific')),
        ],
        onChanged: (v) { setState(() => _filterPriceType = v); _load(); },
      ),
    );
    final statusField = SakalFieldCard(
      label: 'Status', editable: true,
      child: DropdownButtonFormField<String?>(
        initialValue: _filterStatus,
        isExpanded: true, isDense: true, itemHeight: null,
        decoration: SakalFieldCard.bareDecoration,
        style: SakalFieldCard.valueTextStyle(ref.watch(isCompactDensityProvider)),
        items: const [
          DropdownMenuItem(value: null, child: Text('All Status')),
          DropdownMenuItem(value: 'DRAFT', child: Text('Draft')),
          DropdownMenuItem(value: 'APPROVED', child: Text('Approved')),
        ],
        onChanged: (v) { setState(() => _filterStatus = v); _load(); },
      ),
    );
    final locationField = SakalFieldCard(
      label: 'Location', editable: true,
      child: DropdownButtonFormField<String?>(
        initialValue: _filterLocationId,
        isExpanded: true, isDense: true, itemHeight: null,
        decoration: SakalFieldCard.bareDecoration,
        style: SakalFieldCard.valueTextStyle(ref.watch(isCompactDensityProvider)),
        items: [
          const DropdownMenuItem(value: null, child: Text('All Locations')),
          ..._locations.map((l) => DropdownMenuItem(
              value: l['id'] as String,
              child: Text(l['location_name'] as String))),
        ],
        onChanged: (v) { setState(() => _filterLocationId = v); _load(); },
      ),
    );
    final effFromField = SakalFieldCard(
      label: 'Eff. From', editable: true,
      child: InkWell(
        onTap: () => _pickEffFilterDate(_effFrom, (d) => setState(() => _effFrom = d)),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(_effFrom != null ? _displayDate(_fmtDate(_effFrom!)) : 'Any',
              style: SakalFieldCard.valueTextStyle(ref.watch(isCompactDensityProvider))),
        ),
      ),
    );
    final effToField = SakalFieldCard(
      label: 'Eff. To', editable: true,
      child: InkWell(
        onTap: () => _pickEffFilterDate(_effTo, (d) => setState(() => _effTo = d)),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text(_effTo != null ? _displayDate(_fmtDate(_effTo!)) : 'Any',
              style: SakalFieldCard.valueTextStyle(ref.watch(isCompactDensityProvider))),
        ),
      ),
    );
    final clearDateButton = (_effFrom != null || _effTo != null)
        ? IconButton(icon: const Icon(Icons.clear, size: 16), tooltip: 'Clear date filter',
            onPressed: () => setState(() { _effFrom = null; _effTo = null; }))
        : null;
    final searchField = SakalFieldCard(
      label: 'Search', editable: true,
      child: TextField(
        controller: _searchCtrl,
        style: SakalFieldCard.valueTextStyle(ref.watch(isCompactDensityProvider)),
        decoration: SakalFieldCard.bareDecoration.copyWith(
          hintText: 'Entry no / customer…',
          hintStyle: const TextStyle(fontSize: 12, color: AppColors.textDisabled, fontWeight: FontWeight.normal),
          suffixIcon: _searchText.isNotEmpty
              ? IconButton(icon: const Icon(Icons.clear, size: 14), onPressed: _searchCtrl.clear, padding: EdgeInsets.zero, constraints: const BoxConstraints())
              : null,
        ),
      ),
    );
    final refreshButton = IconButton(icon: const Icon(Icons.refresh, size: 20), onPressed: _load, tooltip: 'Refresh', color: AppColors.primary);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (isOffline) const OfflineBanner(),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
          // Wrap doesn't stretch a fixed-width field to fill leftover row
          // space (see sakal_field_row.dart's own doc comment) — with 5+
          // filter fields here, an isMobile-conditional Row/Column grouping
          // (same recipe as finance_voucher_list_screen.dart's own
          // multi-field filter bar) replaces it instead.
          child: isMobile
              ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [Expanded(child: typeField), const SizedBox(width: 8), Expanded(child: statusField)]),
                  const SizedBox(height: 8),
                  locationField,
                  const SizedBox(height: 8),
                  Row(children: [
                    Expanded(child: effFromField),
                    const SizedBox(width: 8),
                    Expanded(child: effToField),
                    if (clearDateButton != null) ...[const SizedBox(width: 4), clearDateButton],
                  ]),
                  const SizedBox(height: 8),
                  Row(children: [Expanded(child: searchField), const SizedBox(width: 6), refreshButton]),
                ])
              : Row(children: [
                  Expanded(flex: 3, child: typeField),
                  const SizedBox(width: 8),
                  Expanded(flex: 3, child: statusField),
                  const SizedBox(width: 8),
                  Expanded(flex: 4, child: locationField),
                  const SizedBox(width: 8),
                  Expanded(flex: 3, child: effFromField),
                  const SizedBox(width: 8),
                  Expanded(flex: 3, child: effToField),
                  if (clearDateButton != null) ...[const SizedBox(width: 4), clearDateButton],
                  const SizedBox(width: 8),
                  Expanded(flex: 4, child: searchField),
                  const SizedBox(width: 6),
                  refreshButton,
                ]),
        ),
        Expanded(
          child: SakalAdaptiveList(
            loading: _loading,
            error: _error,
            rows: rows,
            columns: const [
              SakalListColumn('Entry No', flex: 2),
              SakalListColumn('Location', flex: 2),
              SakalListColumn('Date', flex: 2),
              SakalListColumn('Type', flex: 2),
              SakalListColumn('Customer', flex: 3),
              SakalListColumn('Currency', flex: 1),
              SakalListColumn('Effective Date', flex: 2),
              SakalListColumn('Status', flex: 2),
              SakalListColumn('Lines', flex: 1),
              SakalListColumn('', flex: 1),
            ],
            rowBuilder: _buildRow,
            cardBuilder: _buildCard,
            emptyState: _emptyState(),
          ),
        ),
        if (!_loading)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 6, 24, 12),
            child: Text(
              _searchText.isNotEmpty || _effFrom != null || _effTo != null
                  ? '${rows.length} of ${_rows.length} batch(es)' : '${rows.length} batch(es)',
              style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
          ),
      ],
    );
  }

  String _fmtDate(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Widget _statusBadge(String status) {
    final color = _statusColors[status] ?? AppColors.textSecondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(4), border: Border.all(color: color.withValues(alpha: 0.4))),
      child: Text(status == 'DRAFT' ? 'Draft' : 'Approved', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: color)),
    );
  }

  Widget _typeBadge(String priceType) {
    final isGeneric = priceType == 'GENERIC';
    final color = isGeneric ? AppColors.primary : AppColors.secondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(4), border: Border.all(color: color.withValues(alpha: 0.4))),
      child: Text(isGeneric ? 'Generic' : 'Customer', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: color)),
    );
  }

  Widget _buildRow(PriceMasterHeader r, int index) {
    final customerLabel = r.priceType == 'CUSTOMER' && r.customerName != null
        ? '[${r.customerCode}] ${r.customerName}' : '—';
    return InkWell(
      onTap: () => _openEdit(r),
      child: Container(
        color: index.isEven ? Colors.white : AppColors.background,
        child: Row(children: [
          Expanded(flex: 2, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              child: Text(r.entryNo, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: AppColors.primary)))),
          Expanded(flex: 2, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(r.locationName ?? '—', maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13)))),
          Expanded(flex: 2, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(_displayDate(r.entryDate), style: const TextStyle(fontSize: 13)))),
          Expanded(flex: 2, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12),
              child: _typeBadge(r.priceType))),
          Expanded(flex: 3, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(customerLabel, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)))),
          Expanded(flex: 1, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(r.currencyId ?? '—', style: const TextStyle(fontSize: 13)))),
          Expanded(flex: 2, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(_displayDate(r.effectiveDate),
                  style: TextStyle(fontSize: 13, color: _isFutureEffective(r) ? AppColors.secondary : AppColors.textPrimary,
                      fontWeight: _isFutureEffective(r) ? FontWeight.w600 : FontWeight.w400)))),
          Expanded(flex: 2, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(children: [
                _statusBadge(r.status),
                if (_pendingIds.contains(r.entryNo)) ...[const SizedBox(width: 6), const PendingSyncBadge.static(isPending: true)],
              ]))),
          Expanded(flex: 1, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text('${r.lineCount}', style: const TextStyle(fontSize: 13)))),
          Expanded(flex: 1, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8),
              child: IconButton(icon: const Icon(Icons.arrow_forward_ios, size: 14), color: AppColors.primary,
                  onPressed: () => _openEdit(r), tooltip: 'Open', padding: EdgeInsets.zero))),
        ]),
      ),
    );
  }

  Widget _buildCard(PriceMasterHeader r) {
    final customerLabel = r.priceType == 'CUSTOMER' && r.customerName != null
        ? '[${r.customerCode}] ${r.customerName}' : 'Generic (all customers)';
    return InkWell(
      onTap: () => _openEdit(r),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(8), border: Border.all(color: AppColors.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(r.entryNo,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.primary))),
            _typeBadge(r.priceType),
            const SizedBox(width: 6),
            _statusBadge(r.status),
            if (_pendingIds.contains(r.entryNo)) ...[const SizedBox(width: 6), const PendingSyncBadge.static(isPending: true)],
          ]),
          const SizedBox(height: 6),
          Text('${r.locationName ?? '—'}  ·  ${r.currencyId ?? '—'}',
              style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          const SizedBox(height: 4),
          Text(customerLabel, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
          const SizedBox(height: 4),
          Text('${_displayDate(r.entryDate)} · Effective ${_displayDate(r.effectiveDate)}',
              style: TextStyle(fontSize: 12, color: _isFutureEffective(r) ? AppColors.secondary : AppColors.textSecondary)),
          const SizedBox(height: 4),
          Text('${r.lineCount} line(s)', style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
        ]),
      ),
    );
  }

  Widget _emptyState() => const Center(
    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
      Icon(Icons.sell_outlined, size: 48, color: AppColors.textDisabled),
      SizedBox(height: 16),
      Text('No price batches found', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
      SizedBox(height: 8),
      Text('Create a Sales Price Master batch to get started.', style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
    ]),
  );
}
