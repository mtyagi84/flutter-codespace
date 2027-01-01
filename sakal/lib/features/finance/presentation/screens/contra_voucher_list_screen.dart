import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/errors/error_presenter.dart';
import '../../../../core/layout/screen_header.dart';
import '../../../../core/providers/session_provider.dart';
import '../../../../core/router/route_names.dart';
import '../../../../core/sync/sync_engine.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/app_logger.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../core/utils/screen_permission_mixin.dart';
import '../../../../core/widgets/pending_sync_badge.dart';
import '../../../../core/widgets/sakal_adaptive_list.dart';
import '../../../../core/widgets/sakal_field_card.dart';
import '../../data/models/finance_voucher_model.dart';
import '../../../../core/widgets/mobile_document_widgets.dart';
import '../widgets/finance_touch.dart';
import '../providers/finance_voucher_providers.dart';

class ContraVoucherListScreen extends ConsumerStatefulWidget {
  const ContraVoucherListScreen({super.key});

  @override
  ConsumerState<ContraVoucherListScreen> createState() => _ContraVoucherListScreenState();
}

class _ContraVoucherListScreenState extends ConsumerState<ContraVoucherListScreen>
    with ScreenPermissionMixin<ContraVoucherListScreen>, ScreenHeaderMixin<ContraVoucherListScreen> {
  @override
  String get screenName => RouteNames.contraVoucherList;

  @override
  void refreshScreenHeader() {
    if (mounted && ModalRoute.of(context)?.isCurrent != false) super.refreshScreenHeader();
  }

  @override
  ScreenHeaderInfo buildScreenHeader() => ScreenHeaderInfo(
        title: 'Contra Voucher',
        mobileBackgroundColor: pine,
        actions: canAdd && !Responsive.isMobile(context)
            ? [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilledButton.icon(icon: const Icon(Icons.add, size: 16), label: const Text('New Contra Voucher'), onPressed: _openNew),
                ),
              ]
            : const [],
      );

  List<FinanceVoucherHeader> _vouchers = [];
  Set<String> _pendingIds = {};
  bool _loading = true;
  String? _error;
  bool? _filterPosted;
  static final DateTime _defaultFrom = DateUtils.dateOnly(DateTime.now().subtract(const Duration(days: 90)));
  static final DateTime _defaultTo = DateUtils.dateOnly(DateTime.now());
  DateTime _fromDate = _defaultFrom;
  DateTime _toDate = _defaultTo;
  int _loadVersion = 0;
  final _searchCtrl = TextEditingController();
  String _searchText = '';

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

  Future<void> _load() async {
    final session = ref.read(sessionProvider)!;
    final version = ++_loadVersion;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        ref.read(financeVoucherRepositoryProvider).listHeaders(
              clientId: session.clientId, companyId: session.companyId,
              locationId: session.locationId ?? '',
              fromDate: _fmtDate(_fromDate), toDate: _fmtDate(_toDate),
              voucherTypeCode: 'CTR', isPosted: _filterPosted,
              // See finance_voucher_list_screen.dart's identical comment —
              // preserves pre-pagination behavior for this not-yet-converted screen.
              limit: 500,
            ),
        ref.read(syncEngineProvider).pendingDocumentIds('FINANCE_VOUCHER'),
      ]);
      if (mounted && version == _loadVersion) {
        setState(() {
          _vouchers = results[0] as List<FinanceVoucherHeader>;
          _pendingIds = results[1] as Set<String>;
          _loading = false;
        });
      }
    } catch (e, st) {
      AppLogger.error('ContraVoucherListLoad', e, st);
      if (mounted && version == _loadVersion) {
        setState(() {
          _loading = false;
          _error = ErrorPresenter.format(e, action: 'load contra vouchers');
        });
      }
    }
  }

  List<FinanceVoucherHeader> get _filtered {
    if (_searchText.isEmpty) return _vouchers;
    return _vouchers.where((v) =>
        v.transNo.toLowerCase().contains(_searchText) ||
        v.remarks.toLowerCase().contains(_searchText)).toList();
  }

  Future<void> _openNew() async {
    await context.push(RouteNames.contraVoucherEntry);
    if (mounted) _load();
  }

  Future<void> _openEdit(FinanceVoucherHeader v) async {
    await context.push(RouteNames.contraVoucherEntry, extra: {'transNo': v.transNo, 'transDate': v.transDate});
    if (mounted) _load();
  }

  String _displayDate(String? iso) {
    if (iso == null) return '—';
    final d = DateTime.tryParse(iso);
    if (d == null) return iso;
    const m = ['', 'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${d.day.toString().padLeft(2, '0')} ${m[d.month]} ${d.year}';
  }

  String _fmtDate(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Widget _statusBadge(bool isPosted) {
    final color = isPosted ? AppColors.positive : AppColors.badgeDraft;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(4), border: Border.all(color: color.withValues(alpha: 0.4))),
      child: Text(isPosted ? 'Posted' : 'Draft', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: color)),
    );
  }

  Future<void> _showDates() async {
    final range = await drawer<DateTimeRange>(context, 'Filter vouchers', (_) => FinanceDateFilter(
        initial: DateTimeRange(start: _fromDate, end: _toDate),
        defaults: DateTimeRange(start: _defaultFrom, end: _defaultTo),
        display: (d) => _displayDate(_fmtDate(d))));
    if (!mounted || range == null) return;
    setState(() {
      _fromDate = range.start;
      _toDate = range.end;
    });
    _load();
  }

  Widget _buildRegister() {
    final rows = _filtered;
    return FinanceRegister<FinanceVoucherHeader>(
      search: _searchCtrl,
      rows: rows,
      hint: 'Voucher number or remarks',
      newLabel: 'New contra',
      empty: 'No matching contra vouchers',
      summary: [
        _searchText.isEmpty ? '${rows.length} loaded' : '${rows.length} of ${_vouchers.length} loaded',
        '${_displayDate(_fmtDate(_fromDate))} – ${_displayDate(_fmtDate(_toDate))}',
      ].join(' · '),
      status: _filterPosted == null ? null : _filterPosted! ? 'POSTED' : 'DRAFT',
      onStatus: (s) {
        setState(() => _filterPosted = s == null ? null : s == 'POSTED');
        _load();
      },
      filtered: _fromDate != _defaultFrom || _toDate != _defaultTo,
      onFilters: _showDates,
      reset: () {
        _searchCtrl.clear();
        setState(() {
          _filterPosted = null;
          _fromDate = _defaultFrom;
          _toDate = _defaultTo;
        });
        _load();
      },
      loading: _loading,
      error: _error,
      refresh: _load,
      create: canAdd ? _openNew : null,
      item: (v) => FinanceVoucherCard(
          title: v.transNo, date: _displayDate(v.transDate), posted: v.isPosted,
          icon: Icons.swap_horiz,
          details: v.referenceNo.isEmpty ? '' : 'Ref ${v.referenceNo}', remarks: v.remarks,
          pending: _pendingIds.contains(v.transNo), open: () => _openEdit(v)),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (Responsive.isMobile(context)) {
      refreshScreenHeader();
      return _buildRegister();
    }
    final rows = _filtered;

    // Title + New Contra Voucher button live in the shared TopBar via
    // ScreenHeaderMixin (see CLAUDE.md's "Screen header" pattern) — not
    // rendered here as body content.
    refreshScreenHeader();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isMobile = Responsive.isMobile(context);
              if (isMobile) {
                return Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: SakalFieldCard(
                            label: 'Status', editable: true,
                            child: DropdownButtonFormField<bool?>(
                              initialValue: _filterPosted,
                              isExpanded: true, isDense: true, itemHeight: null,
                              decoration: SakalFieldCard.bareDecoration,
                              items: const [
                                DropdownMenuItem(value: null, child: Text('All Status')),
                                DropdownMenuItem(value: false, child: Text('Draft')),
                                DropdownMenuItem(value: true, child: Text('Posted')),
                              ],
                              onChanged: (v) { setState(() => _filterPosted = v); _load(); },
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton(icon: const Icon(Icons.refresh, size: 20), onPressed: _load, tooltip: 'Refresh', color: AppColors.primary),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SakalFieldCard(
                      label: 'Search', editable: true,
                      child: TextField(
                        controller: _searchCtrl,
                        decoration: SakalFieldCard.bareDecoration.copyWith(
                          hintText: 'Search voucher no / remarks…',
                          suffixIcon: _searchText.isNotEmpty ? IconButton(icon: const Icon(Icons.clear, size: 14), onPressed: _searchCtrl.clear, padding: EdgeInsets.zero, constraints: const BoxConstraints()) : null,
                        ),
                      ),
                    ),
                  ],
                );
              }
              return Row(
                children: [
                  SizedBox(
                    width: 180,
                    child: SakalFieldCard(
                      label: 'Status', editable: true,
                      child: DropdownButtonFormField<bool?>(
                        initialValue: _filterPosted,
                        isExpanded: true, isDense: true, itemHeight: null,
                        decoration: SakalFieldCard.bareDecoration,
                        items: const [
                          DropdownMenuItem(value: null, child: Text('All Status')),
                          DropdownMenuItem(value: false, child: Text('Draft')),
                          DropdownMenuItem(value: true, child: Text('Posted')),
                        ],
                        onChanged: (v) { setState(() => _filterPosted = v); _load(); },
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: SakalFieldCard(
                      label: 'Search', editable: true,
                      child: TextField(
                        controller: _searchCtrl,
                        decoration: SakalFieldCard.bareDecoration.copyWith(
                          hintText: 'Search voucher no / remarks…',
                          suffixIcon: _searchText.isNotEmpty ? IconButton(icon: const Icon(Icons.clear, size: 14), onPressed: _searchCtrl.clear, padding: EdgeInsets.zero, constraints: const BoxConstraints()) : null,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(icon: const Icon(Icons.refresh, size: 20), onPressed: _load, tooltip: 'Refresh', color: AppColors.primary),
                ],
              );
            },
          ),
        ),
        Expanded(
          child: SakalAdaptiveList<FinanceVoucherHeader>(
            loading: _loading,
            error: _error,
            rows: rows,
            columns: const [
              SakalListColumn('Voucher No', flex: 2),
              SakalListColumn('Date', flex: 2),
              SakalListColumn('Remarks', flex: 4),
              SakalListColumn('Status', flex: 2),
              SakalListColumn('', flex: 1),
            ],
            rowBuilder: _buildRow,
            cardBuilder: _buildCard,
            emptyState: _emptyState(),
          ),
        ),
        if (!_loading)
          Padding(padding: const EdgeInsets.fromLTRB(24, 6, 24, 12), child: Text('${rows.length} voucher(s)', style: const TextStyle(fontSize: 12, color: AppColors.textSecondary))),
      ],
    );
  }

  Widget _buildRow(FinanceVoucherHeader v, int index) {
    final transNo = v.transNo;
    return InkWell(
      onTap: () => _openEdit(v),
      child: Container(
        color: index.isEven ? Colors.white : AppColors.background,
        child: Row(children: [
          Expanded(flex: 2, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12), child: Text(transNo, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: AppColors.primary)))),
          Expanded(flex: 2, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text(_displayDate(v.transDate), style: const TextStyle(fontSize: 13)))),
          Expanded(flex: 4, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text(v.remarks.isNotEmpty ? v.remarks : '—', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)))),
          Expanded(flex: 2, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Row(children: [
            _statusBadge(v.isPosted),
            if (_pendingIds.contains(transNo)) ...[const SizedBox(width: 6), const PendingSyncBadge.static(isPending: true)],
          ]))),
          Expanded(flex: 1, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: IconButton(icon: const Icon(Icons.arrow_forward_ios, size: 14), color: AppColors.primary, onPressed: () => _openEdit(v), tooltip: 'Open', padding: EdgeInsets.zero))),
        ]),
      ),
    );
  }

  Widget _buildCard(FinanceVoucherHeader v) {
    final transNo = v.transNo;
    return InkWell(
      onTap: () => _openEdit(v),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(8), border: Border.all(color: AppColors.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(transNo, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.primary))),
            _statusBadge(v.isPosted),
            if (_pendingIds.contains(transNo)) ...[const SizedBox(width: 6), const PendingSyncBadge.static(isPending: true)],
          ]),
          const SizedBox(height: 6),
          Text(_displayDate(v.transDate), style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          const SizedBox(height: 4),
          Text(v.remarks.isNotEmpty ? v.remarks : '—', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
        ]),
      ),
    );
  }

  Widget _emptyState() => const Center(
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(Icons.swap_horiz, size: 48, color: AppColors.textDisabled),
          SizedBox(height: 16),
          Text('No contra vouchers found', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
          SizedBox(height: 8),
          Text('Transfer money between your own Cash/Bank accounts — deposits, withdrawals, and internal transfers — to get started.', style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
        ]),
      );
}
