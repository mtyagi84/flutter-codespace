import 'dart:async';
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
import '../../../../core/utils/app_number_format.dart';
import '../../../../core/utils/paged_list_controller.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../core/utils/screen_permission_mixin.dart';
import '../../../../core/widgets/pending_sync_badge.dart';
import '../../../../core/widgets/sakal_adaptive_list.dart';
import '../../../../core/widgets/sakal_field_card.dart';
import '../../data/models/cash_transfer_model.dart';
import '../../../../core/widgets/mobile_document_widgets.dart';
import '../widgets/finance_touch.dart';
import '../providers/cash_transfer_providers.dart';

class CashTransferListScreen extends ConsumerStatefulWidget {
  const CashTransferListScreen({super.key});

  @override
  ConsumerState<CashTransferListScreen> createState() => _CashTransferListScreenState();
}

class _CashTransferListScreenState extends ConsumerState<CashTransferListScreen>
    with ScreenPermissionMixin<CashTransferListScreen>, ScreenHeaderMixin<CashTransferListScreen> {
  @override
  String get screenName => RouteNames.cashTransferList;

  @override
  void refreshScreenHeader() {
    if (mounted && ModalRoute.of(context)?.isCurrent != false) super.refreshScreenHeader();
  }

  @override
  ScreenHeaderInfo buildScreenHeader() => ScreenHeaderInfo(
        title: 'Cash Transfer',
        mobileBackgroundColor: pine,
        actions: canAdd && !Responsive.isMobile(context)
            ? [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilledButton.icon(icon: const Icon(Icons.add, size: 16), label: const Text('New Cash Transfer'), onPressed: _openNew),
                ),
              ]
            : const [],
      );

  late final PagedListController<CashTransferHeader> _controller;
  Set<String> _pendingIds = {};
  bool _loading = true;
  String? _error;
  String? _filterStatus;
  final _searchCtrl = TextEditingController();
  String _searchText = '';
  Timer? _searchDebounce;
  bool _moreFailed = false;

  @override
  void initState() {
    super.initState();
    _controller = PagedListController<CashTransferHeader>(
      fetchPage: ({required limit, required offset}) {
        final s = ref.read(sessionProvider)!;
        return ref.read(cashTransferRepositoryProvider).listTransfers(
              clientId: s.clientId, companyId: s.companyId, status: _filterStatus,
              search: _searchText.isEmpty ? null : _searchText, limit: limit, offset: offset,
            );
      },
    );
    _searchCtrl.addListener(() {
      _searchDebounce?.cancel();
      _searchDebounce = Timer(const Duration(milliseconds: 350), () {
        if (!mounted) return;
        setState(() => _searchText = _searchCtrl.text.trim());
        _load();
      });
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  void didPopNext() {
    super.didPopNext();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final pendingFuture = ref.read(syncEngineProvider).pendingDocumentIds('CASH_TRANSFER');
      await _controller.loadFirstPage();
      final pending = await pendingFuture;
      if (mounted) setState(() { _pendingIds = pending; _loading = false; });
    } catch (e, st) {
      AppLogger.error('CashTransferListLoad', e, st);
      if (mounted) setState(() { _loading = false; _error = ErrorPresenter.format(e, action: 'load cash transfers'); });
    }
  }

  Future<void> _loadMore() async {
    setState(() => _moreFailed = false);
    try {
      await _controller.loadMore();
      if (mounted) setState(() {});
    } catch (e, st) {
      AppLogger.error('CashTransferListLoadMore', e, st);
      if (mounted && Responsive.isMobile(context)) {
        setState(() => _moreFailed = true);
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(ErrorPresenter.format(e, action: 'load more transfers')), backgroundColor: AppColors.negative));
      }
    }
  }

  Future<void> _openNew() async {
    await context.push(RouteNames.cashTransferEntry);
    if (mounted) _load();
  }

  Future<void> _openEdit(CashTransferHeader t) async {
    await context.push(RouteNames.cashTransferEntry, extra: {'transferNo': t.transferNo});
    if (mounted) _load();
  }

  String _displayDate(String iso) {
    final d = DateTime.tryParse(iso);
    if (d == null) return iso;
    const m = ['', 'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${d.day.toString().padLeft(2, '0')} ${m[d.month]} ${d.year}';
  }

  Widget _statusBadge(String status) {
    final (label, color) = switch (status) {
      'APPROVED' => ('In Transit', AppColors.secondary),
      'RECEIVED' => ('Received', AppColors.positive),
      _ => ('Draft', AppColors.badgeDraft),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(4),
          border: Border.all(color: color.withValues(alpha: 0.4))),
      child: Text(label, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: color)),
    );
  }

  String _amount(CashTransferHeader t) => '${t.currencyCode} ${AppNumberFormat.amount(t.amount, 'INTERNATIONAL')}';

  Widget _buildRegister() {
    final rows = _controller.items;
    return FinanceRegister<CashTransferHeader>(
      search: _searchCtrl,
      rows: rows,
      hint: 'Transfer number or location',
      newLabel: 'New transfer',
      empty: 'No matching cash transfers',
      statuses: const {null: 'All', 'DRAFT': 'Draft', 'APPROVED': 'In transit', 'RECEIVED': 'Received'},
      summary: '${rows.length}${_controller.hasMore ? '+' : ''} loaded',
      status: _filterStatus,
      onStatus: (s) {
        setState(() => _filterStatus = s);
        _load();
      },
      reset: () {
        _searchCtrl.clear();
        _searchDebounce?.cancel();
        setState(() {
          _searchText = '';
          _filterStatus = null;
        });
        _load();
      },
      loading: _loading,
      error: _error,
      refresh: _load,
      create: canAdd ? _openNew : null,
      footer: FinanceLoadMore(hasMore: _controller.hasMore, loading: _controller.isLoadingMore,
          failed: _moreFailed, load: _loadMore),
      item: (t) => FinanceVoucherCard(
          title: t.transferNo,
          subtitle: '${t.fromLocationName} → ${t.toLocationName}',
          date: _displayDate(t.transferDate),
          status: t.status == 'APPROVED' ? 'In transit' : t.status,
          icon: Icons.local_shipping_outlined,
          details: t.receiptNo.isEmpty ? '' : 'Receipt ${t.receiptNo}',
          amount: '${t.currencyCode} ${AppNumberFormat.amount(t.amount, ref.read(sessionProvider)?.numberFormat ?? 'INTERNATIONAL')}'.trim(),
          pending: _pendingIds.contains(t.transferNo),
          open: () => _openEdit(t)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isMobile = Responsive.isMobile(context);
    if (isMobile) {
      refreshScreenHeader();
      return _buildRegister();
    }
    final statusField = SakalFieldCard(
      label: 'Status', editable: true,
      child: DropdownButtonFormField<String?>(
        initialValue: _filterStatus,
        isExpanded: true, isDense: true, itemHeight: null,
        decoration: SakalFieldCard.bareDecoration,
        items: const [
          DropdownMenuItem(value: null, child: Text('All Status')),
          DropdownMenuItem(value: 'DRAFT', child: Text('Draft')),
          DropdownMenuItem(value: 'APPROVED', child: Text('In Transit')),
          DropdownMenuItem(value: 'RECEIVED', child: Text('Received')),
        ],
        onChanged: (v) { setState(() => _filterStatus = v); _load(); },
      ),
    );
    final searchField = SakalFieldCard(
      label: 'Search', editable: true,
      child: TextField(
        controller: _searchCtrl,
        decoration: SakalFieldCard.bareDecoration.copyWith(hintText: 'Search transfer no / reference…'),
      ),
    );
    final refreshButton = IconButton(icon: const Icon(Icons.refresh, size: 20), onPressed: _load, tooltip: 'Refresh', color: AppColors.primary);
    refreshScreenHeader();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
          child: isMobile
              ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  statusField,
                  const SizedBox(height: 8),
                  Row(children: [Expanded(child: searchField), const SizedBox(width: 6), refreshButton]),
                ])
              : Row(children: [
                  SizedBox(width: 170, child: statusField),
                  const SizedBox(width: 12),
                  Expanded(child: searchField),
                  const SizedBox(width: 6),
                  refreshButton,
                ]),
        ),
        Expanded(
          child: SakalAdaptiveList<CashTransferHeader>(
            loading: _loading,
            error: _error,
            rows: _controller.items,
            columns: const [
              SakalListColumn('Transfer No', flex: 3),
              SakalListColumn('Date', flex: 2),
              SakalListColumn('From', flex: 2),
              SakalListColumn('To', flex: 2),
              SakalListColumn('Amount', flex: 2),
              SakalListColumn('Status', flex: 2),
            ],
            rowBuilder: _buildRow,
            cardBuilder: _buildCard,
            emptyState: const Center(
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(Icons.move_up_outlined, size: 48, color: AppColors.textDisabled),
                SizedBox(height: 16),
                Text('No cash transfers yet', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
                SizedBox(height: 8),
                Text('Send cash or bank money to another location, such as a shop\'s day-close takings to Head Office.',
                    style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
              ]),
            ),
            onLoadMore: _loadMore,
            hasMore: _controller.hasMore,
            loadingMore: _controller.isLoadingMore,
          ),
        ),
      ],
    );
  }

  Widget _buildRow(CashTransferHeader t, int index) {
    Widget cell(int flex, Widget child) => Expanded(flex: flex, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12), child: child));
    return InkWell(
      onTap: () => _openEdit(t),
      child: Container(
        color: index.isEven ? Colors.white : AppColors.background,
        child: Row(children: [
          cell(3, Text(t.transferNo, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: AppColors.primary))),
          cell(2, Text(_displayDate(t.transferDate), style: const TextStyle(fontSize: 13))),
          cell(2, Text(t.fromLocationName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13))),
          cell(2, Text(t.toLocationName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13))),
          cell(2, Text(_amount(t), style: const TextStyle(fontSize: 13, fontFeatures: [FontFeature.tabularFigures()]))),
          cell(2, Wrap(spacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            _statusBadge(t.status),
            if (_pendingIds.contains(t.transferNo)) const PendingSyncBadge.static(isPending: true),
          ])),
        ]),
      ),
    );
  }

  Widget _buildCard(CashTransferHeader t) => InkWell(
        onTap: () => _openEdit(t),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(8), border: Border.all(color: AppColors.border)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(t.transferNo, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.primary))),
              _statusBadge(t.status),
              if (_pendingIds.contains(t.transferNo)) ...[const SizedBox(width: 6), const PendingSyncBadge.static(isPending: true)],
            ]),
            const SizedBox(height: 6),
            Text('${t.fromLocationName} → ${t.toLocationName}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text('${_displayDate(t.transferDate)} · ${_amount(t)}', style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          ]),
        ),
      );
}
