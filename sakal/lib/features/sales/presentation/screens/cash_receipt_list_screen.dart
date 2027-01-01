import 'package:flutter/material.dart';
import '../../../../core/widgets/mobile_document_widgets.dart' show pine;
import 'sales_transaction_list.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/errors/error_presenter.dart';
import '../../../../core/layout/screen_header.dart';
import '../../../../core/providers/session_provider.dart';
import '../../../../core/router/route_names.dart';
import '../../../../core/sync/sync_engine.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/theme_presets.dart';
import '../../../../core/utils/app_logger.dart';
import '../../../../core/utils/app_number_format.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../core/utils/screen_permission_mixin.dart';
import '../../../../core/widgets/pending_sync_badge.dart';
import '../../../../core/widgets/sakal_adaptive_list.dart';
import '../../../../core/widgets/sakal_field_card.dart';
import '../../data/models/cash_receipt_header.dart';
import '../providers/cash_receipt_providers.dart';

class CashReceiptListScreen extends ConsumerStatefulWidget {
  const CashReceiptListScreen({super.key});

  @override
  ConsumerState<CashReceiptListScreen> createState() => _CashReceiptListScreenState();
}

class _CashReceiptListScreenState extends ConsumerState<CashReceiptListScreen>
    with ScreenPermissionMixin<CashReceiptListScreen>, ScreenHeaderMixin<CashReceiptListScreen> {
  @override
  String get screenName => RouteNames.salesReceipts;

  @override
  void refreshScreenHeader() {
    if (mounted && ModalRoute.of(context)?.isCurrent != false) super.refreshScreenHeader();
  }

  @override
  ScreenHeaderInfo buildScreenHeader() => ScreenHeaderInfo(
        title: 'Cash Receipt',
        mobileBackgroundColor: pine,
    actions: !Responsive.isMobile(context) && canAdd
            ? [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilledButton.icon(
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('New Receipt'),
                    onPressed: _openNew,
                  ),
                ),
              ]
            : const [],
      );

  List<CashReceiptHeader> _receipts = [];
  Set<String> _pendingIds = {};
  bool _loading = true;
  String? _error;
  String? _filterStatus;
  final _searchCtrl = TextEditingController();
  String _searchText = '';

  static const _statusColors = {
    'DRAFT': AppColors.badgeDraft,
    'APPROVED': AppColors.positive,
  };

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
  Future<void> _load() async {
    if (!mounted) return;
    final version = ++_loadVersion;
    final session = ref.read(sessionProvider)!;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        ref.read(cashReceiptRepositoryProvider).listReceipts(
              clientId: session.clientId, companyId: session.companyId,
              search: !Responsive.isMobile(context) && _searchText.isNotEmpty ? _searchText : null, status: _filterStatus,
            ),
        ref.read(syncEngineProvider).pendingDocumentIds('CASH_RECEIPT'),
      ]);
      if (mounted && version == _loadVersion) {
        setState(() {
          _receipts = results[0] as List<CashReceiptHeader>;
          _pendingIds = results[1] as Set<String>;
          _loading = false;
        });
      }
    } catch (e, st) {
      AppLogger.error('CashReceiptListLoad', e, st);
      if (mounted && version == _loadVersion) {
        setState(() {
          _loading = false;
          _error = ErrorPresenter.format(e, action: 'load cash receipts');
        });
      }
    }
  }

  List<CashReceiptHeader> get _filtered {
    if (_searchText.isEmpty) return _receipts;
    return _receipts.where((r) => r.receiptNo.toLowerCase().contains(_searchText) ||
        (Responsive.isMobile(context) && (_customerLabel(r).toLowerCase().contains(_searchText) ||
          _locationLabel(r).toLowerCase().contains(_searchText)))).toList();
  }

  Future<void> _openNew() async {
    await context.push(RouteNames.cashReceiptEntry);
    if (mounted) _load();
  }

  Future<void> _openEdit(CashReceiptHeader r) async {
    await context.push(RouteNames.cashReceiptEntry, extra: {'receiptNo': r.receiptNo});
    if (mounted) _load();
  }

  String _displayDate(String? iso) {
    if (iso == null) return '—';
    final d = DateTime.tryParse(iso);
    if (d == null) return iso;
    const m = ['', 'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${d.day.toString().padLeft(2, '0')} ${m[d.month]} ${d.year}';
  }

  String _statusLabel(String s) => switch (s) {
        'DRAFT' => 'Draft',
        'APPROVED' => 'Approved',
        _ => s,
      };

  String _customerLabel(CashReceiptHeader r) {
    if (r.customerName == null) return '—';
    return '[${r.customerCode}] ${r.customerName}';
  }

  String _locationLabel(CashReceiptHeader r) => r.locationName ?? '—';

  String _amountLabel(CashReceiptHeader r) {
    final numberFormat = ref.read(sessionProvider)?.numberFormat ?? 'INTERNATIONAL';
    final local = r.localAmount;
    final base = r.baseAmount;
    final parts = <String>[];
    if (local > 0) parts.add(AppNumberFormat.amount(local, numberFormat));
    if (base > 0) parts.add('${AppNumberFormat.amount(base, numberFormat)} (base)');
    return parts.isEmpty ? '—' : parts.join(' + ');
  }

  @override
  Widget build(BuildContext context) {
    // Title + New Receipt button live in the shared TopBar via
    // ScreenHeaderMixin (see CLAUDE.md's "Screen header" pattern) — not
    // rendered here as body content.
    refreshScreenHeader();
    final rows = _filtered;
    final isMobile = Responsive.isMobile(context);

    if (isMobile) {
      return SalesTransactionList<CashReceiptHeader>(
        rows: rows, label: 'cash receipt', hint: 'Receipt, customer or location', icon: Icons.payments_outlined,
        search: _searchCtrl, status: _filterStatus, refresh: _load,
        tabs: {null: 'All', for (final key in _statusColors.keys) key: _statusLabel(key)},
        change: (status) {
          if (status == _filterStatus) return;
          setState(() => _filterStatus = status);
          _load();
        },
        loading: _loading, failed: _error != null, create: canAdd ? _openNew : null,
        item: (r) => SalesTransactionCard(
          title: _customerLabel(r), number: r.receiptNo, date: _displayDate(r.receiptDate),
          amount: _amountLabel(r),
          status: _statusLabel(r.status), pending: _pendingIds.contains(r.receiptNo),
          detail: _locationLabel(r),
          tap: () => _openEdit(r),
        ),
      );
    }

    final statusField = SakalFieldCard(
      label: 'Status',
      editable: true,
      child: DropdownButtonFormField<String?>(
        initialValue: _filterStatus,
        isExpanded: true,
        isDense: true,
        itemHeight: null,
        decoration: SakalFieldCard.bareDecoration,
        style: SakalFieldCard.valueTextStyle(ref.watch(isCompactDensityProvider)),
        items: [
          const DropdownMenuItem(value: null, child: Text('All Status')),
          ..._statusColors.keys.map((s) => DropdownMenuItem(value: s, child: Text(_statusLabel(s)))),
        ],
        onChanged: (v) {
          setState(() => _filterStatus = v);
          _load();
        },
      ),
    );
    final searchField = SakalFieldCard(
      label: 'Search',
      editable: true,
      child: TextField(
        controller: _searchCtrl,
        style: SakalFieldCard.valueTextStyle(ref.watch(isCompactDensityProvider)),
        decoration: SakalFieldCard.bareDecoration.copyWith(
          hintText: 'Search receipt no…',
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
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
          // A Wrap here doesn't stretch a field to fill leftover row space
          // (see sakal_field_row.dart's own doc comment for this exact
          // gap) — Status alone on its own mobile row would leave a large
          // empty gap to its right. Plain Row/Column instead.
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
          child: SakalAdaptiveList<CashReceiptHeader>(
            loading: _loading,
            error: _error,
            rows: rows,
            columns: const [
              SakalListColumn('Receipt No', flex: 2),
              SakalListColumn('Date', flex: 2),
              SakalListColumn('Customer', flex: 3),
              SakalListColumn('Location', flex: 2),
              SakalListColumn('Amount', flex: 2, numeric: true),
              SakalListColumn('Status', flex: 2),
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
            child: Text('${rows.length} receipt(s)', style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          ),
      ],
    );
  }

  Widget _statusBadge(String status) {
    final color = _statusColors[status] ?? AppColors.textSecondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(_statusLabel(status), style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: color)),
    );
  }

  Widget _buildRow(CashReceiptHeader r, int index) {
    return InkWell(
      onTap: () => _openEdit(r),
      child: Container(
        color: index.isEven ? Colors.white : AppColors.background,
        child: Row(children: [
          Expanded(
              flex: 2,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                child: Text(r.receiptNo, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: AppColors.primary)),
              )),
          Expanded(flex: 2, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text(_displayDate(r.receiptDate), style: const TextStyle(fontSize: 13)))),
          Expanded(flex: 3, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text(_customerLabel(r), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)))),
          Expanded(flex: 2, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text(_locationLabel(r), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)))),
          Expanded(flex: 2, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text(_amountLabel(r), textAlign: TextAlign.right, style: const TextStyle(fontSize: 13)))),
          Expanded(
              flex: 2,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(children: [
                  _statusBadge(r.status),
                  if (_pendingIds.contains(r.receiptNo)) ...[const SizedBox(width: 6), const PendingSyncBadge.static(isPending: true)],
                ]),
              )),
          Expanded(
              flex: 1,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: IconButton(icon: const Icon(Icons.arrow_forward_ios, size: 14), color: AppColors.primary, onPressed: () => _openEdit(r), tooltip: 'Open', padding: EdgeInsets.zero),
              )),
        ]),
      ),
    );
  }

  Widget _buildCard(CashReceiptHeader r) {
    return InkWell(
      onTap: () => _openEdit(r),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(8), border: Border.all(color: AppColors.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(r.receiptNo, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.primary))),
            _statusBadge(r.status),
            if (_pendingIds.contains(r.receiptNo)) ...[const SizedBox(width: 6), const PendingSyncBadge.static(isPending: true)],
          ]),
          const SizedBox(height: 6),
          Text(_displayDate(r.receiptDate), style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          const SizedBox(height: 4),
          Text(_customerLabel(r), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
          const SizedBox(height: 4),
          Text(_locationLabel(r), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          const SizedBox(height: 4),
          Text(_amountLabel(r), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
        ]),
      ),
    );
  }

  Widget _emptyState() => const Center(
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(Icons.payments_outlined, size: 48, color: AppColors.textDisabled),
          SizedBox(height: 16),
          Text('No cash receipts found', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
          SizedBox(height: 8),
          Text('Collect cash against a customer\'s pending invoices to get started.', style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
        ]),
      );
}
