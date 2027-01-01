import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/layout/screen_header.dart';
import '../../../../core/models/menu_models.dart';
import '../../../../core/providers/session_provider.dart';
import '../../../../core/router/route_names.dart';
import '../../../../core/sync/sync_engine.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/theme_presets.dart';
import '../../../../core/utils/app_logger.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../core/widgets/mobile_document_widgets.dart';
import '../../../../core/widgets/offline_banner.dart';
import '../../../../core/widgets/pending_sync_badge.dart';
import '../../../../core/widgets/sakal_adaptive_list.dart';
import '../../../../core/widgets/sakal_field_card.dart';
import '../../data/models/finance_voucher_model.dart';
import '../providers/finance_voucher_providers.dart';
import '../widgets/finance_touch.dart';

part 'finance_voucher_register.dart';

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

class FinanceVoucherListScreen extends ConsumerStatefulWidget {
  const FinanceVoucherListScreen({super.key});

  @override
  ConsumerState<FinanceVoucherListScreen> createState() =>
      _FinanceVoucherListScreenState();
}

class _FinanceVoucherListScreenState
    extends ConsumerState<FinanceVoucherListScreen>
    with ScreenHeaderMixin<FinanceVoucherListScreen> {
  @override
  ScreenHeaderInfo buildScreenHeader() {
    final menus = ref.read(menuProvider);
    final feature = _findFeature(menus, RouteNames.voucherList);
    final canAdd = feature?.addAllowed ?? false;
    if (Responsive.isMobile(context)) {
      return const ScreenHeaderInfo(title: 'Payments & receipts', mobileBackgroundColor: pine);
    }
    return ScreenHeaderInfo(
      title: 'Payment & Receipt Vouchers',
      actions: canAdd
          ? [
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: _NewVoucherButton(onSelect: _openNew),
              ),
            ]
          : const [],
    );
  }

  List<FinanceVoucherHeader> _vouchers = [];
  Set<String> _pendingIds = {};
  bool    _loading = true;
  String? _error;

  // Filters
  String? _filterType;
  bool?   _filterPosted;
  DateTime _fromDate = DateTime.now().subtract(const Duration(days: 30));
  DateTime _toDate   = DateTime.now();
  final _searchCtrl  = TextEditingController();
  String _searchText = '';
  int _request = 0;
  late final DateTime _defaultFrom;
  late final DateTime _defaultTo;

  static const _types = ['CRV', 'BRV', 'CPV', 'BPV'];
  static const _typeLabels = {
    'CRV': 'Cash Receipt',
    'BRV': 'Bank Receipt',
    'CPV': 'Cash Payment',
    'BPV': 'Bank Payment',
  };

  @override
  void initState() {
    super.initState();
    _defaultFrom = _fromDate;
    _defaultTo = _toDate;
    _searchCtrl.addListener(() => setState(() => _searchText = _searchCtrl.text.trim().toLowerCase()));
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final request = ++_request;
    final session = ref.read(sessionProvider)!;
    setState(() { _loading = true; _error = null; });
    try {
      final results = await Future.wait([
        ref.read(financeVoucherRepositoryProvider).listHeaders(
          clientId:  session.clientId,
          companyId: session.companyId,
          locationId: session.locationId ?? '',
          fromDate:  _fmtDate(_fromDate),
          toDate:    _fmtDate(_toDate),
          voucherTypeCode: _filterType,
          // Always constrain to this screen's own CRV/BRV/CPV/BPV set when
          // no specific type is picked — see finance_voucher_remote_ds.dart's
          // listHeaders() comment for why relying on posting_source alone
          // let a hand-entered JV/CTR leak into "All Types" and crash the
          // Voucher Type dropdown on open.
          voucherTypeCodes: _filterType == null ? _types : null,
          isPosted:  _filterPosted,
          // Preserves this screen's pre-pagination behavior — only Journal
          // Voucher's own list screen has been converted to real paging so
          // far (see CLAUDE.md's "Pagination" mandatory pattern); this
          // default changed from 500 to 50 when limit/offset were added to
          // the shared listHeaders(), so an explicit value is needed here
          // to avoid silently hiding rows beyond the new default.
          limit: 500,
        ),
        ref.read(syncEngineProvider).pendingDocumentIds('FINANCE_VOUCHER'),
      ]);
      if (mounted && request == _request) {
        setState(() {
          _vouchers   = results[0] as List<FinanceVoucherHeader>;
          _pendingIds = results[1] as Set<String>;
          _loading    = false;
        });
      }
    } catch (e, st) {
      AppLogger.error('FinanceVoucherListLoad', e, st);
      if (mounted && request == _request) setState(() { _loading = false; _error = 'Could not load vouchers.'; });
    }
  }

  List<FinanceVoucherHeader> get _filtered {
    if (_searchText.isEmpty) return _vouchers;
    return _vouchers.where((v) {
      final no      = v.transNo.toLowerCase();
      final remarks = v.remarks.toLowerCase();
      return no.contains(_searchText) || remarks.contains(_searchText);
    }).toList();
  }

  Future<void> _pickDate(DateTime current, ValueChanged<DateTime> onPicked) async {
    final d = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2020),
      lastDate: DateTime(2099),
    );
    if (d != null) { onPicked(d); _load(); }
  }

  Future<void> _showFilters() async {
    final selected = await drawer<_Filter>(context, 'Filter vouchers', (_) => _VoucherFilters(
      initial: (from: _fromDate, to: _toDate, type: _filterType),
      defaults: (from: _defaultFrom, to: _defaultTo, type: null),
      display: (d) => _displayDate(_fmtDate(d)),
    ));
    if (!mounted || selected == null) return;
    _filterType = selected.type;
    _fromDate = selected.from;
    _toDate = selected.to;
    await _load();
  }

  void _refreshStatus(String? value, {bool reset = false}) {
    if (reset) {
      _searchCtrl.clear();
      _filterType = null;
      _fromDate = _defaultFrom;
      _toDate = _defaultTo;
    }
    _filterPosted = value == null ? null : value == 'POSTED';
    _load();
  }

  Future<void> _openTouch([FinanceVoucherHeader? row]) async {
    final type = row == null
        ? await drawer<String>(context, 'New voucher', (_) => const _VoucherTypes())
        : row.voucherTypeCode;
    if (!mounted || type == null) return;
    await context.push(RouteNames.paymentReceipt, extra: row == null
        ? {'voucherType': type}
        : {'transNo': row.transNo, 'transDate': row.transDate});
    if (mounted) await _load();
  }

  void _openNew(String voucherType) =>
      context.push(RouteNames.paymentReceipt, extra: {'voucherType': voucherType});

  void _openEdit(String transNo, String transDate) =>
      context.push(RouteNames.paymentReceipt,
          extra: {'transNo': transNo, 'transDate': transDate});

  String _fmtDate(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  String _displayDate(String iso) {
    final d = DateTime.tryParse(iso);
    if (d == null) return iso;
    const m = ['','Jan','Feb','Mar','Apr','May','Jun',
        'Jul','Aug','Sep','Oct','Nov','Dec'];
    return '${d.day.toString().padLeft(2, '0')} ${m[d.month]} ${d.year}';
  }

  @override
  Widget build(BuildContext context) {
    final session   = ref.watch(sessionProvider);
    final isOffline = session?.offlineMode ?? false;
    final isMobile  = Responsive.isMobile(context);
    final menus     = ref.watch(menuProvider);
    final feature   = _findFeature(menus, RouteNames.voucherList);

    if (feature == null) {
      return const Center(
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(Icons.lock_outline, size: 48, color: AppColors.textDisabled),
          SizedBox(height: 12),
          Text('You do not have access to this screen.',
              style: TextStyle(color: AppColors.textSecondary)),
        ]),
      );
    }

    // Creating a new voucher is allowed offline (queued via SyncEngine) —
    // only Post/Approve requires being online.
    final rows = _filtered;

    // Title + New Voucher button live in the shared TopBar via
    // ScreenHeaderMixin (see CLAUDE.md's "Screen header" pattern) — not
    // rendered here as body content.
    refreshScreenHeader();

    if (isMobile) {
      return _VoucherRegister(this, rows, canAdd: feature.addAllowed);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (isOffline) const OfflineBanner(),

        // ── Filter bar ────────────────────────────────────────────────────────
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final fromField = SakalFieldCard(
                label: 'From', editable: true,
                child: InkWell(
                  onTap: () => _pickDate(_fromDate, (d) => setState(() => _fromDate = d)),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(_displayDate(_fmtDate(_fromDate)),
                        style: SakalFieldCard.valueTextStyle(ref.watch(isCompactDensityProvider))),
                  ),
                ),
              );

              final toField = SakalFieldCard(
                label: 'To', editable: true,
                child: InkWell(
                  onTap: () => _pickDate(_toDate, (d) => setState(() => _toDate = d)),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(_displayDate(_fmtDate(_toDate)),
                        style: SakalFieldCard.valueTextStyle(ref.watch(isCompactDensityProvider))),
                  ),
                ),
              );

              final typeField = SakalFieldCard(
                label: 'Type', editable: true,
                child: DropdownButtonFormField<String?>(
                  initialValue: _filterType,
                  isExpanded: true, isDense: true, itemHeight: null,
                  decoration: SakalFieldCard.bareDecoration,
                  style: SakalFieldCard.valueTextStyle(ref.watch(isCompactDensityProvider)),
                  items: [
                    const DropdownMenuItem(value: null, child: Text('All Types')),
                    ..._types.map((t) => DropdownMenuItem(
                      value: t,
                      child: Text('$t — ${_typeLabels[t]}'),
                    )),
                  ],
                  onChanged: (v) { setState(() => _filterType = v); _load(); },
                ),
              );

              final statusField = SakalFieldCard(
                label: 'Status', editable: true,
                child: DropdownButtonFormField<bool?>(
                  initialValue: _filterPosted,
                  isExpanded: true, isDense: true, itemHeight: null,
                  decoration: SakalFieldCard.bareDecoration,
                  style: SakalFieldCard.valueTextStyle(ref.watch(isCompactDensityProvider)),
                  items: const [
                    DropdownMenuItem(value: null, child: Text('All Status')),
                    DropdownMenuItem(value: false, child: Text('Drafts')),
                    DropdownMenuItem(value: true, child: Text('Posted')),
                  ],
                  onChanged: (v) { setState(() => _filterPosted = v); _load(); },
                ),
              );

              final searchField = SakalFieldCard(
                label: 'Search', editable: true,
                child: TextField(
                  controller: _searchCtrl,
                  style: SakalFieldCard.valueTextStyle(ref.watch(isCompactDensityProvider)),
                  decoration: SakalFieldCard.bareDecoration.copyWith(
                    hintText: 'Trans no / remarks…',
                    hintStyle: const TextStyle(fontSize: 12, color: AppColors.textDisabled, fontWeight: FontWeight.normal),
                    suffixIcon: _searchText.isNotEmpty
                        ? IconButton(icon: const Icon(Icons.clear, size: 14), onPressed: _searchCtrl.clear, padding: EdgeInsets.zero, constraints: const BoxConstraints())
                        : null,
                  ),
                ),
              );

              return Row(
                children: [
                  SizedBox(width: 140, child: fromField),
                  const SizedBox(width: 8),
                  SizedBox(width: 140, child: toField),
                  const SizedBox(width: 8),
                  SizedBox(width: 160, child: typeField),
                  const SizedBox(width: 8),
                  SizedBox(width: 140, child: statusField),
                  const SizedBox(width: 8),
                  Expanded(child: searchField),
                  const SizedBox(width: 6),
                  IconButton(
                    icon: const Icon(Icons.refresh, size: 20),
                    onPressed: _load,
                    tooltip: 'Refresh',
                    color: AppColors.primary,
                  ),
                ],
              );
            },
          ),
        ),

        // ── Table (desktop/tablet) / Card list (mobile) ───────────────────────
        Expanded(
          child: SakalAdaptiveList<FinanceVoucherHeader>(
            loading: _loading,
            error: _error,
            rows: rows,
            columns: const [
              SakalListColumn('Trans No', flex: 3),
              SakalListColumn('Date', flex: 2),
              SakalListColumn('Type', flex: 2),
              SakalListColumn('Mode', flex: 2),
              SakalListColumn('Settlement', flex: 2),
              SakalListColumn('Status', flex: 1),
              SakalListColumn('Remarks', flex: 3),
              SakalListColumn('', flex: 1),
            ],
            rowBuilder: _buildRow,
            cardBuilder: _buildCard,
            emptyState: _emptyState(),
          ),
        ),

        // ── Footer ────────────────────────────────────────────────────────────
        if (!_loading)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 6, 24, 12),
            child: Text(
              _searchText.isNotEmpty
                  ? '${rows.length} of ${_vouchers.length} voucher(s)'
                  : '${rows.length} voucher(s)',
              style: const TextStyle(fontSize: 12,
                  color: AppColors.textSecondary),
            ),
          ),
      ],
    );
  }

  Widget _buildRow(FinanceVoucherHeader v, int index) {
    final isPosted  = v.isPosted;
    final isOnAcct  = v.isOnAccount;
    final transNo   = v.transNo;
    final transDate = v.transDate;
    final vtype     = v.voucherTypeCode;

    return InkWell(
      onTap: () => _openEdit(transNo, transDate),
      child: Container(
        color: index.isEven ? Colors.white : AppColors.background,
        child: Row(children: [
          Expanded(
            flex: 3,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Flexible(child: Text(transNo,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13,
                        fontWeight: FontWeight.w500, color: AppColors.primary))),
                if (_pendingIds.contains(transNo)) ...[
                  const SizedBox(width: 6),
                  const PendingSyncBadge.static(isPending: true),
                ],
              ]),
            ),
          ),
          Expanded(
            flex: 2,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(_displayDate(transDate),
                  style: const TextStyle(fontSize: 13)),
            ),
          ),
          Expanded(
            flex: 2,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(_typeLabels[vtype] ?? vtype,
                  style: const TextStyle(fontSize: 12,
                      color: AppColors.textSecondary)),
            ),
          ),
          Expanded(
            flex: 2,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(v.paymentModeCode.isNotEmpty ? v.paymentModeCode : '—',
                  style: const TextStyle(fontSize: 12)),
            ),
          ),
          Expanded(
            flex: 2,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(isOnAcct ? 'On Account' : 'Against Bill',
                  style: TextStyle(fontSize: 11,
                      color: isOnAcct ? AppColors.info : AppColors.secondary)),
            ),
          ),
          Expanded(
            flex: 1,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: _statusBadge(isPosted),
            ),
          ),
          Expanded(
            flex: 3,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(v.remarks,
                  maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12,
                      color: AppColors.textSecondary)),
            ),
          ),
          Expanded(
            flex: 1,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: IconButton(
                icon: const Icon(Icons.arrow_forward_ios, size: 14),
                color: AppColors.primary,
                onPressed: () => _openEdit(transNo, transDate),
                tooltip: 'Open',
                padding: EdgeInsets.zero,
              ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _buildCard(FinanceVoucherHeader v) {
    final isPosted  = v.isPosted;
    final isOnAcct  = v.isOnAccount;
    final transNo   = v.transNo;
    final transDate = v.transDate;
    final vtype     = v.voucherTypeCode;
    final mode      = v.paymentModeCode;
    final remarks   = v.remarks;

    return InkWell(
      onTap: () => _openEdit(transNo, transDate),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          // Row 1: trans no + status badge
          Row(children: [
            Expanded(
              child: Text(transNo,
                  style: const TextStyle(fontSize: 13,
                      fontWeight: FontWeight.w600, color: AppColors.primary)),
            ),
            if (_pendingIds.contains(transNo)) ...[
              const PendingSyncBadge.static(isPending: true),
              const SizedBox(width: 6),
            ],
            _statusBadge(isPosted),
          ]),
          const SizedBox(height: 6),
          // Row 2: type label + date
          Row(children: [
            Text(_typeLabels[vtype] ?? vtype,
                style: const TextStyle(fontSize: 12,
                    color: AppColors.textSecondary)),
            const SizedBox(width: 8),
            const Text('·', style: TextStyle(color: AppColors.textDisabled)),
            const SizedBox(width: 8),
            Text(_displayDate(transDate),
                style: const TextStyle(fontSize: 12,
                    color: AppColors.textSecondary)),
          ]),
          const SizedBox(height: 4),
          // Row 3: mode + settlement
          Row(children: [
            if (mode.isNotEmpty) ...[
              Text(mode,
                  style: const TextStyle(fontSize: 12,
                      color: AppColors.textSecondary)),
              const SizedBox(width: 8),
              const Text('·', style: TextStyle(color: AppColors.textDisabled)),
              const SizedBox(width: 8),
            ],
            Text(isOnAcct ? 'On Account' : 'Against Bill',
                style: TextStyle(fontSize: 12,
                    color: isOnAcct ? AppColors.info : AppColors.secondary,
                    fontWeight: FontWeight.w500)),
          ]),
          if (remarks.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(remarks,
                maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11,
                    color: AppColors.textDisabled)),
          ],
        ]),
      ),
    );
  }

  Widget _statusBadge(bool posted) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(
      color: (posted ? AppColors.positive : AppColors.badgeDraft)
          .withValues(alpha: 0.1),
      borderRadius: BorderRadius.circular(4),
      border: Border.all(
          color: (posted ? AppColors.positive : AppColors.badgeDraft)
              .withValues(alpha: 0.4)),
    ),
    child: Text(
      posted ? 'Posted' : 'Draft',
      style: TextStyle(
        fontSize: 10,
        fontWeight: FontWeight.w600,
        color: posted ? AppColors.positive : AppColors.badgeDraft,
      ),
    ),
  );

  Widget _emptyState() => const Center(
    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
      Icon(Icons.receipt_long_outlined, size: 48,
          color: AppColors.textDisabled),
      SizedBox(height: 16),
      Text('No vouchers found',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600,
              color: AppColors.textPrimary)),
      SizedBox(height: 8),
      Text('Adjust the date range or create a new voucher.',
          style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
    ]),
  );
}

// ── New Voucher dropdown button ────────────────────────────────────────────────

class _NewVoucherButton extends StatelessWidget {
  final void Function(String) onSelect;

  const _NewVoucherButton({required this.onSelect});

  static const _types = ['CRV', 'BRV', 'CPV', 'BPV'];
  static const _labels = {
    'CRV': 'Cash Receipt',
    'BRV': 'Bank Receipt',
    'CPV': 'Cash Payment',
    'BPV': 'Bank Payment',
  };
  static const _icons = {
    'CRV': Icons.arrow_downward,
    'BRV': Icons.arrow_downward,
    'CPV': Icons.arrow_upward,
    'BPV': Icons.arrow_upward,
  };

  @override
  Widget build(BuildContext context) {
    return MenuAnchor(
      menuChildren: _types.map((t) => MenuItemButton(
        leadingIcon: Icon(_icons[t], size: 16,
            color: t[1] == 'R' ? AppColors.positive : AppColors.secondary),
        onPressed: () => onSelect(t),
        child: Text(_labels[t]!),
      )).toList(),
      builder: (_, controller, __) => FilledButton.icon(
        icon: const Icon(Icons.add, size: 16),
        label: const Row(mainAxisSize: MainAxisSize.min, children: [
          Text('New Voucher'),
          SizedBox(width: 4),
          Icon(Icons.arrow_drop_down, size: 18),
        ]),
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.primary,
          minimumSize: const Size(0, 36),
          padding: const EdgeInsets.symmetric(horizontal: 14),
        ),
      ),
    );
  }
}
