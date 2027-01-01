import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/errors/error_presenter.dart';
import '../../../../core/layout/screen_header.dart';
import '../../../../core/providers/session_provider.dart';
import '../../../../core/router/route_names.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/app_logger.dart';
import '../../../../core/utils/app_number_format.dart';
import '../../../../core/utils/paged_list_controller.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../core/utils/screen_permission_mixin.dart';
import '../../../../core/widgets/sakal_adaptive_list.dart';
import '../../../../core/widgets/sakal_field_card.dart';
import '../../data/models/cash_transfer_model.dart';
import '../../../../core/widgets/mobile_document_widgets.dart';
import '../widgets/finance_touch.dart';
import '../providers/cash_transfer_providers.dart';

class CashTransferReceiptListScreen extends ConsumerStatefulWidget {
  const CashTransferReceiptListScreen({super.key});

  @override
  ConsumerState<CashTransferReceiptListScreen> createState() => _CashTransferReceiptListScreenState();
}

class _CashTransferReceiptListScreenState extends ConsumerState<CashTransferReceiptListScreen>
    with ScreenPermissionMixin<CashTransferReceiptListScreen>, ScreenHeaderMixin<CashTransferReceiptListScreen> {
  @override
  String get screenName => RouteNames.cashTransferReceiptList;

  @override
  void refreshScreenHeader() {
    if (mounted && ModalRoute.of(context)?.isCurrent != false) super.refreshScreenHeader();
  }

  @override
  ScreenHeaderInfo buildScreenHeader() => ScreenHeaderInfo(
        title: 'Cash Transfer Receipt',
        mobileBackgroundColor: pine,
        actions: canAdd && !Responsive.isMobile(context)
            ? [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilledButton.icon(icon: const Icon(Icons.add, size: 16), label: const Text('Receive a Transfer'), onPressed: _openNew),
                ),
              ]
            : const [],
      );

  late final PagedListController<TransferReceiptHeader> _controller;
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
    _controller = PagedListController<TransferReceiptHeader>(
      fetchPage: ({required limit, required offset}) {
        final s = ref.read(sessionProvider)!;
        return ref.read(cashTransferRepositoryProvider).listReceipts(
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
    if (ref.read(sessionProvider)!.offlineMode) {
      setState(() { _loading = false; _error = 'Cash Transfer Receipts need an online connection.'; });
      return;
    }
    setState(() { _loading = true; _error = null; });
    try {
      await _controller.loadFirstPage();
      if (mounted) setState(() => _loading = false);
    } catch (e, st) {
      AppLogger.error('CashTransferReceiptListLoad', e, st);
      if (mounted) setState(() { _loading = false; _error = ErrorPresenter.format(e, action: 'load receipts'); });
    }
  }

  Future<void> _loadMore() async {
    setState(() => _moreFailed = false);
    try {
      await _controller.loadMore();
      if (mounted) setState(() {});
    } catch (e, st) {
      AppLogger.error('CashTransferReceiptListLoadMore', e, st);
      if (mounted && Responsive.isMobile(context)) {
        setState(() => _moreFailed = true);
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(ErrorPresenter.format(e, action: 'load more receipts')), backgroundColor: AppColors.negative));
      }
    }
  }

  Future<void> _openNew() async {
    await context.push(RouteNames.cashTransferReceiptEntry);
    if (mounted) _load();
  }

  Future<void> _openEdit(TransferReceiptHeader r) async {
    await context.push(RouteNames.cashTransferReceiptEntry, extra: {'receiptNo': r.receiptNo});
    if (mounted) _load();
  }

  String _displayDate(String iso) {
    final d = DateTime.tryParse(iso);
    if (d == null) return iso;
    const m = ['', 'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${d.day.toString().padLeft(2, '0')} ${m[d.month]} ${d.year}';
  }

  Widget _statusBadge(String status) {
    final approved = status == 'APPROVED';
    final color = approved ? AppColors.positive : AppColors.badgeDraft;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(4),
          border: Border.all(color: color.withValues(alpha: 0.4))),
      child: Text(approved ? 'Approved' : 'Draft', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: color)),
    );
  }

  String _amount(TransferReceiptHeader r) => '${r.currencyCode} ${AppNumberFormat.amount(r.amount, 'INTERNATIONAL')}';

  Widget _buildRegister() {
    final rows = _controller.items;
    return FinanceRegister<TransferReceiptHeader>(
      search: _searchCtrl,
      rows: rows,
      hint: 'Receipt or transfer number',
      newLabel: 'New receipt',
      empty: 'No matching transfer receipts',
      statuses: const {null: 'All', 'DRAFT': 'Draft', 'APPROVED': 'Approved'},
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
      item: (r) => FinanceVoucherCard(
          title: r.receiptNo,
          subtitle: '${r.fromLocationName} → ${r.toLocationName}',
          date: _displayDate(r.receiptDate),
          status: r.status,
          icon: Icons.move_to_inbox_outlined,
          details: r.sourceTransferNo.isEmpty ? '' : 'Transfer ${r.sourceTransferNo}',
          amount: '${r.currencyCode} ${AppNumberFormat.amount(r.amount, ref.read(sessionProvider)?.numberFormat ?? 'INTERNATIONAL')}'.trim(),
          open: () => _openEdit(r)),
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
          DropdownMenuItem(value: 'APPROVED', child: Text('Approved')),
        ],
        onChanged: (v) { setState(() => _filterStatus = v); _load(); },
      ),
    );
    final searchField = SakalFieldCard(
      label: 'Search', editable: true,
      child: TextField(
        controller: _searchCtrl,
        decoration: SakalFieldCard.bareDecoration.copyWith(hintText: 'Search receipt no / transfer no / reference…'),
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
                  SizedBox(width: 160, child: statusField),
                  const SizedBox(width: 12),
                  Expanded(child: searchField),
                  const SizedBox(width: 6),
                  refreshButton,
                ]),
        ),
        Expanded(
          child: SakalAdaptiveList<TransferReceiptHeader>(
            loading: _loading,
            error: _error,
            rows: _controller.items,
            columns: const [
              SakalListColumn('Receipt No', flex: 3),
              SakalListColumn('Date', flex: 2),
              SakalListColumn('Transfer No', flex: 3),
              SakalListColumn('From', flex: 2),
              SakalListColumn('Amount', flex: 2),
              SakalListColumn('Status', flex: 2),
            ],
            rowBuilder: _buildRow,
            cardBuilder: _buildCard,
            emptyState: const Center(
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(Icons.move_down_outlined, size: 48, color: AppColors.textDisabled),
                SizedBox(height: 16),
                Text('No receipts yet', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
                SizedBox(height: 8),
                Text('Confirm money sent to this location with a Cash Transfer.', style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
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

  Widget _buildRow(TransferReceiptHeader r, int index) {
    Widget cell(int flex, Widget child) => Expanded(flex: flex, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12), child: child));
    return InkWell(
      onTap: () => _openEdit(r),
      child: Container(
        color: index.isEven ? Colors.white : AppColors.background,
        child: Row(children: [
          cell(3, Text(r.receiptNo, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: AppColors.primary))),
          cell(2, Text(_displayDate(r.receiptDate), style: const TextStyle(fontSize: 13))),
          cell(3, Text(r.sourceTransferNo, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13))),
          cell(2, Text(r.fromLocationName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13))),
          cell(2, Text(_amount(r), style: const TextStyle(fontSize: 13, fontFeatures: [FontFeature.tabularFigures()]))),
          cell(2, Align(alignment: Alignment.centerLeft, child: _statusBadge(r.status))),
        ]),
      ),
    );
  }

  Widget _buildCard(TransferReceiptHeader r) => InkWell(
        onTap: () => _openEdit(r),
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(8), border: Border.all(color: AppColors.border)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(r.receiptNo, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.primary))),
              _statusBadge(r.status),
            ]),
            const SizedBox(height: 6),
            Text('${r.sourceTransferNo} · from ${r.fromLocationName}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text('${_displayDate(r.receiptDate)} · ${_amount(r)}', style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          ]),
        ),
      );
}
