import 'dart:async';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/errors/error_presenter.dart';
import '../../../../core/layout/screen_header.dart';
import '../../../../core/printing/print_engine.dart';
import '../../../../core/printing/print_template_provider.dart';
import '../../../../core/providers/master_cache_providers.dart';
import '../../../../core/providers/session_provider.dart';
import '../../../../core/router/route_names.dart';
import '../../../../core/sync/sync_engine.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/app_logger.dart';
import '../../../../core/utils/app_number_format.dart';
import '../../../../core/utils/local_id.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../core/utils/screen_permission_mixin.dart';
import '../../../../core/widgets/sakal_field_card.dart';
import '../../../../core/widgets/sakal_field_row.dart';
import '../../../../core/widgets/sakal_header_action_button.dart';
import '../../../../core/widgets/sakal_reciprocal_rate_field.dart';
import '../../domain/repositories/cash_transfer_repository.dart';
import '../providers/cash_transfer_providers.dart';
import '../widgets/finance_account_picker.dart';
import '../widgets/finance_touch.dart';
import '../../../../core/widgets/mobile_document_picker.dart';
import '../../../../core/widgets/mobile_document_widgets.dart';
import '../../../../core/widgets/pending_sync_badge.dart';

part 'cash_transfer_touch.dart';

/// Cash Transfer — a location sends cash/bank money to another location
/// (typically a shop to Head Office at day close). Approve posts
/// Dr Cash in Transit / Cr the sending account at the sending location; the
/// receiving location confirms it with a Cash Transfer Receipt.
/// Backend: 244_cash_transfer_receipt.sql.
class CashTransferEntryScreen extends ConsumerStatefulWidget {
  final String? editTransferNo;
  const CashTransferEntryScreen({super.key, this.editTransferNo});

  @override
  ConsumerState<CashTransferEntryScreen> createState() => _CashTransferEntryScreenState();
}

class _CashTransferEntryScreenState extends ConsumerState<CashTransferEntryScreen>
    with ScreenPermissionMixin<CashTransferEntryScreen>, ScreenHeaderMixin<CashTransferEntryScreen> {
  @override
  String get screenName => RouteNames.cashTransferList;

  CashTransferRepository get _ds => ref.read(cashTransferRepositoryProvider);

  String? _transferNo;
  DateTime _transferDate = DateTime.now();
  String _status = 'DRAFT';
  String? _receiptNo;

  String? _fromLocationId;
  String? _toLocationId;
  List<Map<String, dynamic>> _allLocations = const [];
  List<Map<String, dynamic>> _myLocations = const [];

  List<Map<String, dynamic>> _cashBankAccounts = const [];
  List<Map<String, dynamic>> _currencies = const [];
  String? _accountId;
  String _accountDisplay = '';
  String _accountCurrencyCode = ''; // empty = the account accepts any currency

  String? _currencyId;
  String _currencyCode = '';
  String _baseCcy = '';
  String _localCcy = '';
  final _amountCtrl = TextEditingController();
  final _baseRateCtrl = TextEditingController(text: '1');
  final _localRateCtrl = TextEditingController(text: '1');
  final _referenceCtrl = TextEditingController();
  final _remarksCtrl = TextEditingController();

  String _preparedByName = '';
  String _approvedByName = '';

  bool _loading = true;
  bool _saving = false;
  bool _approving = false;
  bool _printing = false;
  String? _error;
  String? _actionError;

  bool get _isNew => _transferNo == null;
  bool get _locked => _status != 'DRAFT';

  // Phone-only state. _savedInput is the form as last saved: a changed
  // draft must be saved before Approve, which posts the server copy.
  bool _resolving = false;
  String? _notice;
  Timer? _noticeTimer;
  List<Object?>? _savedInput;
  double get _amount => double.tryParse(_amountCtrl.text) ?? 0;
  double get _baseRate => double.tryParse(_baseRateCtrl.text) ?? 1;
  double get _localRate => double.tryParse(_localRateCtrl.text) ?? 1;

  @override
  void refreshScreenHeader() {
    if (mounted && ModalRoute.of(context)?.isCurrent != false) super.refreshScreenHeader();
  }

  @override
  ScreenHeaderInfo buildScreenHeader() {
    if (Responsive.isMobile(context)) {
      return ScreenHeaderInfo(
        title: _transferNo == null ? 'New cash transfer' : 'Cash transfer',
        subtitle: _transferNo == null ? 'Unsaved draft' : '${_status == 'DRAFT' ? 'Draft' : _statusLabel} · $_transferNo',
        mobileBackgroundColor: pine,
      );
    }
    final desktop = !Responsive.isMobile(context);
    final canSaveNow = !_locked && (_isNew ? canAdd : canEdit);
    final showApproveNow = !_locked && canApprove && !_isNew;
    return ScreenHeaderInfo(
      title: _transferNo ?? 'New Cash Transfer',
      badgeText: _statusLabel,
      badgeColor: _status == 'DRAFT' ? AppColors.secondary : AppColors.positive,
      actions: desktop
          ? [
              if (canSaveNow)
                SakalHeaderActionButton(label: 'Save Draft', icon: Icons.save_outlined, kind: SakalActionKind.save,
                    loading: _saving, onPressed: _saving ? null : () => _saveDraft()),
              if (showApproveNow)
                SakalHeaderActionButton(label: 'Approve', icon: Icons.check_circle_outline, kind: SakalActionKind.approve,
                    loading: _approving, onPressed: _approving ? null : _approve),
              if (_transferNo != null)
                SakalHeaderActionButton(label: 'Print', icon: Icons.print_outlined, kind: SakalActionKind.neutral,
                    loading: _printing, onPressed: _printing ? null : _print),
            ]
          : (_transferNo != null ? [_buildPrintButton()] : const []),
    );
  }

  String get _statusLabel => switch (_status) {
        'APPROVED' => 'Approved — awaiting receipt',
        'RECEIVED' => 'Received',
        _ => 'Draft',
      };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  @override
  void dispose() {
    _noticeTimer?.cancel();
    _amountCtrl.dispose();
    _baseRateCtrl.dispose();
    _localRateCtrl.dispose();
    _referenceCtrl.dispose();
    _remarksCtrl.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    final session = ref.read(sessionProvider)!;
    setState(() { _loading = true; _error = null; });
    try {
      _baseCcy = await ref.read(baseCurrencyProvider.future);
      _localCcy = await ref.read(localCurrencyProvider.future);
      _allLocations = await ref.read(locationsProvider.future);
      _myLocations = await ref.read(accessibleLocationsProvider.future);
      _currencies = await ref.read(currenciesProvider.future);
      _cashBankAccounts = (await ref.read(accountsProvider.future))
          .where((a) => (a['account_nature'] == 'Cash' || a['account_nature'] == 'Bank') && a['posting_allowed'] == true)
          .toList();
      _fromLocationId ??= _myLocations.any((l) => l['id'] == session.locationId) ? session.locationId : null;

      final transferNo = widget.editTransferNo ?? _transferNo;
      if (transferNo != null) {
        final h = await _ds.getTransfer(clientId: session.clientId, companyId: session.companyId, transferNo: transferNo);
        if (h != null) _applyHeader(h);
      }
      if (mounted) setState(() { _loading = false; _savedInput = _inputValues(); });
    } catch (e, st) {
      AppLogger.error('CashTransferLoad', e, st);
      if (mounted) setState(() { _loading = false; _error = ErrorPresenter.format(e, action: 'load this cash transfer'); });
    }
  }

  void _applyHeader(Map<String, dynamic> h) {
    _transferNo = h['transfer_no'] as String?;
    _transferDate = DateTime.tryParse(h['transfer_date'] as String? ?? '') ?? _transferDate;
    _status = h['status'] as String? ?? 'DRAFT';
    _receiptNo = h['receipt_no'] as String?;
    _fromLocationId = h['from_location_id'] as String?;
    _toLocationId = h['to_location_id'] as String?;
    _accountId = h['from_account_id'] as String?;
    final acc = h['from_account'] as Map<String, dynamic>?;
    _accountDisplay = acc != null ? '[${acc['account_code']}] ${acc['account_name']}' : '';
    final match = _cashBankAccounts.where((a) => a['id'] == _accountId).toList();
    _accountCurrencyCode = match.isEmpty ? '' : _accountCcy(match.first);
    _currencyId = h['currency_id'] as String?;
    _currencyCode = (h['currency'] as Map<String, dynamic>?)?['currency_id'] as String? ?? '';
    _amountCtrl.text = _trim((h['amount'] as num? ?? 0).toDouble());
    _baseRateCtrl.text = '${(h['rate_to_base'] as num? ?? 1).toDouble()}';
    _localRateCtrl.text = '${(h['rate_to_local'] as num? ?? 1).toDouble()}';
    _referenceCtrl.text = h['reference_no'] as String? ?? '';
    _remarksCtrl.text = h['remarks'] as String? ?? '';
    _preparedByName = (h['created_by_user'] as Map<String, dynamic>?)?['full_name'] as String? ?? '';
    _approvedByName = (h['approved_by_user'] as Map<String, dynamic>?)?['full_name'] as String? ?? '';
  }

  static String _accountCcy(Map<String, dynamic> account) =>
      (account['rim_currencies'] as Map<String, dynamic>?)?['currency_id'] as String? ?? '';

  // ── Field handlers ────────────────────────────────────────────────────────

  Future<void> _onAccountSelected(Map<String, dynamic> account) async {
    setState(() {
      _accountId = account['id'] as String?;
      _accountDisplay = FinanceAccountPicker.displayString(account);
      _accountCurrencyCode = _accountCcy(account);
    });
    // An account that holds one currency fixes the transfer's currency.
    if (_accountCurrencyCode.isNotEmpty) {
      final match = _currencies.where((c) => c['currency_id'] == _accountCurrencyCode).toList();
      if (match.isNotEmpty) await _onCurrencySelected(match.first);
    }
  }

  Future<void> _onCurrencySelected(Map<String, dynamic> currency) async {
    setState(() {
      _currencyId = currency['id'] as String?;
      _currencyCode = currency['currency_id'] as String? ?? '';
    });
    await _refreshRates();
  }

  Future<void> _refreshRates() async {
    if (_currencyCode.isEmpty || _fromLocationId == null || ref.read(sessionProvider)!.offlineMode) return;
    final session = ref.read(sessionProvider)!;
    Future<double> rate(String to) async => _currencyCode == to
        ? 1
        : (await _ds.getExchangeRate(companyId: session.companyId, locationId: _fromLocationId!,
                fromCurrency: _currencyCode, toCurrency: to, rateDate: _fmtDate(_transferDate))) ?? 1;
    final base = await rate(_baseCcy);
    final local = await rate(_localCcy);
    if (!mounted) return;
    setState(() {
      _baseRateCtrl.text = '$base';
      _localRateCtrl.text = '$local';
    });
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(context: context, initialDate: _transferDate, firstDate: DateTime(2020), lastDate: DateTime.now());
    if (d == null) return;
    setState(() => _transferDate = d);
    await _refreshRates();
  }

  // ── Save / Approve ────────────────────────────────────────────────────────

  String? _validate() {
    if (_fromLocationId == null) return 'Select the location sending the money.';
    if (_toLocationId == null) return 'Select the location receiving the money.';
    if (_fromLocationId == _toLocationId) return 'The receiving location must be different from the sending location.';
    if (_accountId == null) return 'Select the cash or bank account the money is paid from.';
    if (_currencyId == null) return 'Select a currency.';
    if (_amount <= 0) return 'Enter an amount greater than zero.';
    return null;
  }

  String _locationName(String? id) =>
      _allLocations.firstWhere((l) => l['id'] == id, orElse: () => const {})['location_name'] as String? ?? '';

  Future<bool> _saveDraft() async {
    final problem = _validate();
    if (problem != null) {
      _snack(problem, AppColors.negative);
      return false;
    }
    final session = ref.read(sessionProvider)!;
    // A LOCAL- number is a placeholder for a draft still waiting to sync; it
    // must never reach the server as a real transfer number.
    final isLocalDraft = _transferNo?.startsWith('LOCAL-') ?? false;
    if (isLocalDraft && !session.offlineMode) {
      _snack('This draft was saved offline and has not synced yet. Sync first, then edit it.', AppColors.negative);
      return false;
    }
    setState(() { _saving = true; _actionError = null; });
    final header = {
      'client_id': session.clientId,
      'company_id': session.companyId,
      'transfer_no': isLocalDraft ? '' : (_transferNo ?? ''),
      'transfer_date': _fmtDate(_transferDate),
      'from_location_id': _fromLocationId,
      'to_location_id': _toLocationId,
      'from_account_id': _accountId,
      'currency_id': _currencyId,
      'amount': _amount,
      'rate_to_base': _baseRate,
      'rate_to_local': _localRate,
      'reference_no': _referenceCtrl.text.trim(),
      'remarks': _remarksCtrl.text.trim(),
    };
    // Display-only keys for the offline cache's list view.
    final displayExtras = {
      'from_location_name': _locationName(_fromLocationId),
      'to_location_name': _locationName(_toLocationId),
      'from_account_name': _accountDisplay,
      'currency_code': _currencyCode,
    };
    try {
      if (session.offlineMode) {
        if (_transferNo != null && !isLocalDraft) {
          if (mounted) setState(() => _saving = false);
          _snack('Editing an already-synced transfer needs an online connection.', AppColors.negative);
          return false;
        }
        final localId = _transferNo ?? generateLocalId();
        final payload = {'p_header': header, 'p_user_id': session.userId};
        final sync = ref.read(syncEngineProvider);
        final replaced = isLocalDraft &&
            await sync.replacePending(documentType: 'CASH_TRANSFER', documentId: localId, payload: payload);
        if (!replaced) {
          await sync.enqueue(documentType: 'CASH_TRANSFER', documentId: localId,
              endpoint: '/rpc/fn_save_cash_transfer', payload: payload);
        }
        await _ds.cacheTransferLocally(effectiveTransferNo: localId, header: {...header, ...displayExtras});
        if (mounted) {
          setState(() { _transferNo = localId; _saving = false; _savedInput = _inputValues(); });
          _snack('Saved offline as $localId — it will sync when you are back online.', AppColors.secondary);
        }
        return true;
      }
      final saved = await _ds.saveTransfer(header: header, userId: session.userId);
      await _ds.cacheTransferLocally(effectiveTransferNo: saved, header: {...header, ...displayExtras});
      if (mounted) {
        setState(() { _transferNo = saved; _saving = false; _savedInput = _inputValues(); });
        _snack('Cash Transfer $saved saved.', AppColors.positive);
      }
      return true;
    } catch (e, st) {
      AppLogger.error('CashTransferSave', e, st);
      if (mounted) setState(() { _saving = false; _actionError = ErrorPresenter.format(e, action: 'save this cash transfer'); });
      if (mounted && Responsive.isMobile(context)) _snack(_actionError!, AppColors.negative);
      return false;
    }
  }

  Future<void> _approve() async {
    final session = ref.read(sessionProvider)!;
    if (session.offlineMode) {
      _snack('Approving needs an online connection. The draft is saved.', AppColors.negative);
      return;
    }
    if (_transferNo?.startsWith('LOCAL-') ?? false) {
      _snack('This draft was saved offline and has not synced yet. Sync first, then approve it.', AppColors.negative);
      return;
    }
    if (_isNew && !await _saveDraft()) return;
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: Responsive.isMobile(context),
        title: const Text('Approve Cash Transfer'),
        content: Text('This takes ${AppNumberFormat.amount(_amount, 'INTERNATIONAL')} $_currencyCode out of $_accountDisplay '
            'and shows it as in transit until ${_locationName(_toLocationId)} receives it. Continue?'),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext, rootNavigator: true).pop(false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(dialogContext, rootNavigator: true).pop(true), child: const Text('Approve')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() { _approving = true; _actionError = null; });
    try {
      await _ds.approveTransfer(clientId: session.clientId, companyId: session.companyId,
          transferNo: _transferNo!, transferDate: _fmtDate(_transferDate), approvedBy: session.userId);
      if (mounted) {
        _snack('Cash Transfer $_transferNo approved.', AppColors.positive);
        await _init();
      }
    } catch (e, st) {
      AppLogger.error('CashTransferApprove', e, st);
      if (mounted) setState(() => _actionError = ErrorPresenter.format(e, action: 'approve this cash transfer'));
      if (mounted && Responsive.isMobile(context)) _snack(_actionError!, AppColors.negative);
    } finally {
      if (mounted) setState(() => _approving = false);
    }
  }

  // ── Print ─────────────────────────────────────────────────────────────────

  Map<String, dynamic> _buildPrintDocument(Map<String, dynamic> company) => {
        'company': company,
        'header': {
          'doc_no': _transferNo ?? '',
          'doc_date': _displayDate(_transferDate),
          'status': _status,
          'from_location': _locationName(_fromLocationId),
          'to_location': _locationName(_toLocationId),
          'account': _accountDisplay,
          'amount_display': '$_currencyCode ${AppNumberFormat.amount(_amount, 'INTERNATIONAL')}',
          'reference_no': _referenceCtrl.text,
          'remarks': _remarksCtrl.text,
        },
        'signatures': {'prepared_by': _preparedByName, 'authorised_by': _approvedByName},
        'lines': const [],
        'totals': const {},
      };

  Future<void> _print() async {
    if (_transferNo == null) return;
    setState(() => _printing = true);
    try {
      final company = await ref.read(companyDetailsProvider.future) ?? <String, dynamic>{};
      final template = await ref.read(printTemplateProvider('CASH_TRANSFER').future);
      await PrintEngine.printDocument(
        template: template,
        document: _buildPrintDocument(company),
        filename: '${_transferNo!.replaceAll('/', '-')}.pdf',
        printedByName: ref.read(sessionProvider)?.fullName,
        printedOn: DateTime.now(),
      );
    } catch (e, st) {
      AppLogger.error('CashTransferPrint', e, st);
      if (mounted) _snack(ErrorPresenter.format(e, action: 'print this cash transfer'), AppColors.negative);
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  Widget _buildPrintButton() => Tooltip(
        message: _printing ? 'Preparing PDF…' : 'Print',
        child: IconButton(
          icon: _printing
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.print_outlined),
          color: AppColors.sidebarText,
          onPressed: _printing ? null : _print,
        ),
      );

  // ── Helpers ───────────────────────────────────────────────────────────────

  String _fmtDate(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  String _displayDate(DateTime d) {
    const m = ['', 'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${d.day.toString().padLeft(2, '0')} ${m[d.month]} ${d.year}';
  }

  String _trim(double n) {
    if (n == 0) return '';
    final s = n.toStringAsFixed(4);
    return s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  }

  void _snack(String msg, Color color) {
    if (!mounted) return;
    if (Responsive.isMobile(context)) {
      if (color == AppColors.negative) {
        showDialog<void>(context: context, builder: (_) => DocumentProblemDialog(title: 'Check transfer', message: msg));
        return;
      }
      // A snackbar would cover the pinned Review button.
      _noticeTimer?.cancel();
      setState(() => _notice = msg);
      _noticeTimer = Timer(const Duration(seconds: 4), () {
        if (mounted) setState(() => _notice = null);
      });
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg), backgroundColor: color));
  }

  // ── Phone form ─────────────────────────────────────────────────────────

  List<Object?> _inputValues() => [
    _transferDate, _fromLocationId, _toLocationId, _accountId, _currencyId, _amountCtrl.text,
    _baseRateCtrl.text, _localRateCtrl.text, _referenceCtrl.text, _remarksCtrl.text,
  ];

  void _edit(VoidCallback update) => setState(update);

  Future<void> _whileResolving(Future<void> Function() work) async {
    if (_resolving) return;
    setState(() => _resolving = true);
    try {
      await work();
    } catch (e, st) {
      AppLogger.error('CashTransferTouch', e, st);
      if (mounted) _snack(ErrorPresenter.format(e, action: 'update this transfer'), AppColors.negative);
    } finally {
      if (mounted) setState(() => _resolving = false);
    }
  }

  Future<void> _pickLocation(BuildContext context, {required bool from}) async {
    final rows = from
        ? _myLocations
        : _allLocations.where((l) => l['id'] != _fromLocationId).toList();
    final chosen = await DocumentPicker<Map<String, dynamic>>(
            rows: rows,
            title: from ? 'Sending location' : 'Receiving location',
            label: (l) => l['location_name'] as String? ?? '')
        .pick(context);
    if (!mounted || chosen == null) return;
    final id = chosen['id'] as String;
    if (from) {
      setState(() {
        _fromLocationId = id;
        if (_toLocationId == id) _toLocationId = null;
      });
      await _whileResolving(_refreshRates);
    } else {
      setState(() => _toLocationId = id);
    }
  }

  Future<void> _pickAccount(BuildContext context) async {
    final chosen = await DocumentPicker<Map<String, dynamic>>(
            rows: _cashBankAccounts,
            title: 'Paid from',
            label: FinanceAccountPicker.displayString,
            detail: (a) => [a['account_nature'] as String? ?? '', _accountCcy(a)].where((s) => s.isNotEmpty).join(' · '))
        .pick(context);
    if (!mounted || chosen == null || chosen['id'] == _accountId) return;
    await _whileResolving(() => _onAccountSelected(chosen));
  }

  Future<void> _pickCurrency(BuildContext context) async {
    final chosen = await DocumentPicker<Map<String, dynamic>>(
            rows: _currencies,
            title: 'Currency',
            label: (c) => c['currency_id'] as String? ?? '',
            detail: (c) => c['currency_name'] as String? ?? '')
        .pick(context);
    if (!mounted || chosen == null || chosen['id'] == _currencyId) return;
    await _whileResolving(() => _onCurrencySelected(chosen));
  }

  Future<void> _reviewTouch(_TouchTransfer view) async {
    if (_saving || _approving || _printing || _resolving) return;
    FocusScope.of(context).unfocus();
    for (final c in [_amountCtrl, _baseRateCtrl, _localRateCtrl]) {
      final text = c.text.trim();
      if (text.isNotEmpty && (double.tryParse(text) == null || double.parse(text) < 0)) {
        _snack('Check the amount and exchange rates.', AppColors.negative);
        return;
      }
    }
    final online = ref.read(sessionProvider)?.offlineMode == false;
    final changed = !_locked && _transferNo != null && !listEquals(_savedInput, _inputValues());
    final action = await drawer<_TransferAction>(context, 'Review transfer',
        (_) => _TransferReview(view, changed: changed, online: online));
    if (action == null || !mounted || _saving || _approving || _printing) return;
    final canSaveNow = !_locked && (_isNew ? canAdd : canEdit);
    switch (action) {
      case _TransferAction.save:
        if (canSaveNow) await _saveDraft();
      case _TransferAction.approve:
        if (!canApprove || _locked || ref.read(sessionProvider)?.offlineMode != false) return;
        if (_isNew ? !canAdd : !listEquals(_savedInput, _inputValues())) return;
        await _approve();
      case _TransferAction.print:
        if (_transferNo != null) await _print();
    }
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final isMobile = Responsive.isMobile(context);
    final canSave = !_locked && (_isNew ? canAdd : canEdit);
    refreshScreenHeader();

    if (isMobile) {
      if (_loading) return const DocumentLoading();
      if (_error != null) return DocumentLoadProblem(_error!, _init);
      return _TouchTransfer(this,
          format: ref.read(sessionProvider)?.numberFormat ?? 'INTERNATIONAL',
          canSave: canSave, canApprove: canApprove);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 12, 24, 40),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    if (_error != null)
                      Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(_error!, style: const TextStyle(color: AppColors.negative))),
                    if (_actionError != null)
                      Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(_actionError!, style: const TextStyle(color: AppColors.negative))),
                    if (_status == 'RECEIVED' && _receiptNo != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text('Received with Cash Transfer Receipt $_receiptNo.',
                            style: const TextStyle(color: AppColors.positive, fontWeight: FontWeight.w600)),
                      ),
                    ..._buildForm(isMobile),
                  ]),
                ),
        ),
      ],
    );
  }

  List<Widget> _buildForm(bool isMobile) {
    final fromItems = [
      ..._myLocations,
      // Keep a saved document's own location selectable even if it is not
      // one of the user's (a receiving shop viewing an incoming transfer).
      ..._allLocations.where((l) => l['id'] == _fromLocationId && !_myLocations.any((m) => m['id'] == _fromLocationId)),
    ];
    final toItems = _allLocations.where((l) => l['id'] != _fromLocationId).toList();

    final noField = SakalFieldCard.readOnly(label: 'Transfer No', value: _transferNo ?? '(auto on save)');
    final dateField = InkWell(
      onTap: _locked ? null : _pickDate,
      child: SakalFieldCard.readOnly(label: 'Transfer Date', value: _displayDate(_transferDate)),
    );
    final fromField = SakalFieldCard(
      label: 'From Location', required: true, editable: !_locked,
      child: DropdownButtonFormField<String>(
        key: ValueKey('from-$_fromLocationId'),
        initialValue: fromItems.any((l) => l['id'] == _fromLocationId) ? _fromLocationId : null,
        isExpanded: true, isDense: true, itemHeight: null,
        decoration: SakalFieldCard.bareDecoration,
        items: fromItems.map((l) => DropdownMenuItem(value: l['id'] as String,
            child: Text(l['location_name'] as String? ?? '', overflow: TextOverflow.ellipsis))).toList(),
        onChanged: _locked ? null : (v) {
          setState(() {
            _fromLocationId = v;
            if (_toLocationId == v) _toLocationId = null;
          });
          _refreshRates();
        },
      ),
    );
    final toField = SakalFieldCard(
      label: 'To Location', required: true, editable: !_locked,
      child: DropdownButtonFormField<String>(
        key: ValueKey('to-$_toLocationId-$_fromLocationId'),
        initialValue: toItems.any((l) => l['id'] == _toLocationId) ? _toLocationId : null,
        isExpanded: true, isDense: true, itemHeight: null,
        decoration: SakalFieldCard.bareDecoration,
        items: toItems.map((l) => DropdownMenuItem(value: l['id'] as String,
            child: Text(l['location_name'] as String? ?? '', overflow: TextOverflow.ellipsis))).toList(),
        onChanged: _locked ? null : (v) => setState(() => _toLocationId = v),
      ),
    );
    final accountField = SakalFieldCard(
      label: 'Paid From (Cash / Bank)', required: true, editable: !_locked,
      child: FinanceAccountPicker(
        key: ValueKey('acc-$_accountDisplay'),
        accounts: _cashBankAccounts,
        initialValue: _accountDisplay.isEmpty ? null : _accountDisplay,
        enabled: !_locked,
        decoration: SakalFieldCard.bareDecoration,
        onSelected: _onAccountSelected,
      ),
    );
    final currencyLocked = _locked || _accountCurrencyCode.isNotEmpty;
    final currencyField = SakalFieldCard(
      label: 'Currency', required: true, editable: !currencyLocked,
      child: DropdownButtonFormField<String>(
        key: ValueKey('ccy-$_currencyId'),
        initialValue: _currencies.any((c) => c['id'] == _currencyId) ? _currencyId : null,
        isExpanded: true, isDense: true, itemHeight: null,
        decoration: SakalFieldCard.bareDecoration,
        items: _currencies.map((c) => DropdownMenuItem(value: c['id'] as String, child: Text(c['currency_id'] as String? ?? ''))).toList(),
        onChanged: currencyLocked ? null : (v) {
          final match = _currencies.firstWhere((c) => c['id'] == v, orElse: () => const {});
          if (match.isNotEmpty) _onCurrencySelected(match);
        },
      ),
    );
    final amountField = SakalFieldCard(
      label: 'Amount', required: true, editable: !_locked, numeric: true,
      child: TextFormField(
        controller: _amountCtrl,
        enabled: !_locked,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,4}'))],
        textAlign: TextAlign.right,
        decoration: SakalFieldCard.bareDecoration,
        onChanged: (_) => setState(() {}),
      ),
    );
    final rateFields = <Widget>[
      if (_currencyCode.isNotEmpty && _currencyCode != _baseCcy)
        SakalFieldCard(label: '1 $_currencyCode = ? $_baseCcy', editable: !_locked, numeric: true,
            child: SakalReciprocalRateField(controller: _baseRateCtrl, enabled: !_locked, onChanged: (_) => setState(() {}))),
      if (_currencyCode.isNotEmpty && _currencyCode != _localCcy && _localCcy != _baseCcy)
        SakalFieldCard(label: '1 $_currencyCode = ? $_localCcy', editable: !_locked, numeric: true,
            child: SakalReciprocalRateField(controller: _localRateCtrl, enabled: !_locked, onChanged: (_) => setState(() {}))),
    ];
    final referenceField = SakalFieldCard(label: 'Reference No', editable: !_locked,
        child: TextFormField(controller: _referenceCtrl, enabled: !_locked, decoration: SakalFieldCard.bareDecoration));
    final remarksField = SakalFieldCard(label: 'Remarks', editable: !_locked,
        child: TextFormField(controller: _remarksCtrl, enabled: !_locked, decoration: SakalFieldCard.bareDecoration));

    return [
      SakalFieldRow(isMobile: isMobile, children: [noField, dateField]),
      const SizedBox(height: 12),
      SakalFieldRow(isMobile: isMobile, children: [fromField, toField]),
      const SizedBox(height: 12),
      SakalFieldRow(isMobile: isMobile, children: [accountField, currencyField, amountField]),
      if (rateFields.isNotEmpty) ...[
        const SizedBox(height: 12),
        SakalFieldRow(isMobile: isMobile, children: rateFields),
      ],
      const SizedBox(height: 12),
      SakalFieldRow(isMobile: isMobile, children: [referenceField, remarksField]),
    ];
  }
}
