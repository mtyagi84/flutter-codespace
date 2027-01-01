import 'dart:async';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/errors/error_presenter.dart';
import '../../../../core/layout/screen_header.dart';
import '../../../../core/printing/print_engine.dart';
import '../../../../core/printing/print_template_provider.dart';
import '../../../../core/providers/master_cache_providers.dart';
import '../../../../core/providers/session_provider.dart';
import '../../../../core/router/route_names.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/app_logger.dart';
import '../../../../core/utils/app_number_format.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../core/utils/screen_permission_mixin.dart';
import '../../../../core/widgets/sakal_field_card.dart';
import '../../../../core/widgets/sakal_field_row.dart';
import '../../../../core/widgets/sakal_header_action_button.dart';
import '../../domain/repositories/cash_transfer_repository.dart';
import '../providers/cash_transfer_providers.dart';
import '../widgets/finance_account_picker.dart';
import '../widgets/finance_touch.dart';
import '../../../../core/widgets/mobile_document_picker.dart';
import '../../../../core/widgets/mobile_document_widgets.dart';

part 'cash_transfer_receipt_touch.dart';

/// Cash Transfer Receipt — the receiving location confirms money sent with a
/// Cash Transfer. Amount, currency and both locations always come from the
/// transfer (one receipt per transfer, exact amount, same currency). Approve
/// posts Dr the receiving Cash/Bank / Cr Cash in Transit at the receiving
/// location. Online-only. Backend: 244_cash_transfer_receipt.sql.
class CashTransferReceiptEntryScreen extends ConsumerStatefulWidget {
  final String? editReceiptNo;
  const CashTransferReceiptEntryScreen({super.key, this.editReceiptNo});

  @override
  ConsumerState<CashTransferReceiptEntryScreen> createState() => _CashTransferReceiptEntryScreenState();
}

class _CashTransferReceiptEntryScreenState extends ConsumerState<CashTransferReceiptEntryScreen>
    with ScreenPermissionMixin<CashTransferReceiptEntryScreen>, ScreenHeaderMixin<CashTransferReceiptEntryScreen> {
  @override
  String get screenName => RouteNames.cashTransferReceiptList;

  CashTransferRepository get _ds => ref.read(cashTransferRepositoryProvider);

  String? _receiptNo;
  DateTime _receiptDate = DateTime.now();
  String _status = 'DRAFT';

  List<Map<String, dynamic>> _receivable = const [];
  Map<String, dynamic>? _transfer; // the source transfer (or the receipt's own copy of its fields)
  String? _pickedKey; // 'transfer_no|transfer_date'

  List<Map<String, dynamic>> _cashBankAccounts = const [];
  String? _accountId;
  String _accountDisplay = '';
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

  bool get _isNew => _receiptNo == null;
  bool get _locked => _status != 'DRAFT';

  // Phone-only state. _savedInput is the form as last saved: a changed
  // draft must be saved before Approve, which posts the server copy.
  String? _notice;
  Timer? _noticeTimer;
  List<Object?>? _savedInput;

  String get _currencyCode => (_transfer?['currency'] as Map<String, dynamic>?)?['currency_id'] as String? ?? '';
  double get _amount => (_transfer?['amount'] as num? ?? 0).toDouble();
  String get _fromName => (_transfer?['from_location'] as Map<String, dynamic>?)?['location_name'] as String? ?? '';
  String get _toName => (_transfer?['to_location'] as Map<String, dynamic>?)?['location_name'] as String? ?? '';
  String get _sourceTransferNo => _transfer?['transfer_no'] as String? ?? _transfer?['source_transfer_no'] as String? ?? '';
  String get _sourceTransferDate => _transfer?['transfer_date'] as String? ?? _transfer?['source_transfer_date'] as String? ?? '';

  @override
  void refreshScreenHeader() {
    if (mounted && ModalRoute.of(context)?.isCurrent != false) super.refreshScreenHeader();
  }

  @override
  ScreenHeaderInfo buildScreenHeader() {
    if (Responsive.isMobile(context)) {
      return ScreenHeaderInfo(
        title: _receiptNo == null ? 'New transfer receipt' : 'Transfer receipt',
        subtitle: _receiptNo == null ? 'Unsaved draft' : '${_locked ? 'Approved' : 'Draft'} · $_receiptNo',
        mobileBackgroundColor: pine,
      );
    }
    final desktop = !Responsive.isMobile(context);
    final canSaveNow = !_locked && (_isNew ? canAdd : canEdit);
    final showApproveNow = !_locked && canApprove && !_isNew;
    return ScreenHeaderInfo(
      title: _receiptNo ?? 'New Cash Transfer Receipt',
      badgeText: _locked ? 'Approved' : 'Draft',
      badgeColor: _locked ? AppColors.positive : AppColors.secondary,
      actions: desktop
          ? [
              if (canSaveNow)
                SakalHeaderActionButton(label: 'Save Draft', icon: Icons.save_outlined, kind: SakalActionKind.save,
                    loading: _saving, onPressed: _saving ? null : () => _saveDraft()),
              if (showApproveNow)
                SakalHeaderActionButton(label: 'Approve', icon: Icons.check_circle_outline, kind: SakalActionKind.approve,
                    loading: _approving, onPressed: _approving ? null : _approve),
              if (_receiptNo != null)
                SakalHeaderActionButton(label: 'Print', icon: Icons.print_outlined, kind: SakalActionKind.neutral,
                    loading: _printing, onPressed: _printing ? null : _print),
            ]
          : (_receiptNo != null ? [_buildPrintButton()] : const []),
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  @override
  void dispose() {
    _noticeTimer?.cancel();
    _referenceCtrl.dispose();
    _remarksCtrl.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    final session = ref.read(sessionProvider)!;
    setState(() { _loading = true; _error = null; });
    if (session.offlineMode) {
      setState(() { _loading = false; _error = 'Cash Transfer Receipts need an online connection.'; });
      return;
    }
    try {
      _cashBankAccounts = (await ref.read(accountsProvider.future))
          .where((a) => (a['account_nature'] == 'Cash' || a['account_nature'] == 'Bank') && a['posting_allowed'] == true)
          .toList();
      final receiptNo = widget.editReceiptNo ?? _receiptNo;
      if (receiptNo != null) {
        final r = await _ds.getReceipt(clientId: session.clientId, companyId: session.companyId, receiptNo: receiptNo);
        if (r != null) _applyReceipt(r);
      } else {
        final myLocationIds = (await ref.read(accessibleLocationsProvider.future)).map((l) => l['id'] as String).toList();
        _receivable = await _ds.getReceivableTransfers(clientId: session.clientId, companyId: session.companyId, toLocationIds: myLocationIds);
      }
      if (mounted) setState(() { _loading = false; _savedInput = _inputValues(); });
    } catch (e, st) {
      AppLogger.error('CashTransferReceiptLoad', e, st);
      if (mounted) setState(() { _loading = false; _error = ErrorPresenter.format(e, action: 'load this receipt'); });
    }
  }

  void _applyReceipt(Map<String, dynamic> r) {
    _receiptNo = r['receipt_no'] as String?;
    _receiptDate = DateTime.tryParse(r['receipt_date'] as String? ?? '') ?? _receiptDate;
    _status = r['status'] as String? ?? 'DRAFT';
    _transfer = r;
    _accountId = r['to_account_id'] as String?;
    final acc = r['to_account'] as Map<String, dynamic>?;
    _accountDisplay = acc != null ? '[${acc['account_code']}] ${acc['account_name']}' : '';
    _referenceCtrl.text = r['reference_no'] as String? ?? '';
    _remarksCtrl.text = r['remarks'] as String? ?? '';
    _preparedByName = (r['created_by_user'] as Map<String, dynamic>?)?['full_name'] as String? ?? '';
    _approvedByName = (r['approved_by_user'] as Map<String, dynamic>?)?['full_name'] as String? ?? '';
  }

  static String _key(Map<String, dynamic> t) => '${t['transfer_no']}|${t['transfer_date']}';

  void _onTransferPicked(String? key) {
    final t = _receivable.firstWhere((x) => _key(x) == key, orElse: () => const {});
    setState(() {
      _pickedKey = key;
      _transfer = t.isEmpty ? null : t;
      _accountId = null;
      _accountDisplay = '';
      final transferDate = DateTime.tryParse(_sourceTransferDate);
      if (transferDate != null && _receiptDate.isBefore(transferDate)) _receiptDate = transferDate;
    });
  }

  /// Accounts with no fixed currency, or the transfer's currency.
  List<Map<String, dynamic>> get _accountsForCurrency => _cashBankAccounts.where((a) {
        final ccy = (a['rim_currencies'] as Map<String, dynamic>?)?['currency_id'] as String? ?? '';
        return ccy.isEmpty || ccy == _currencyCode;
      }).toList();

  // ── Save / Approve ────────────────────────────────────────────────────────

  Future<bool> _saveDraft() async {
    if (_transfer == null) {
      _snack('Select the cash transfer you are receiving.', AppColors.negative);
      return false;
    }
    if (_accountId == null) {
      _snack('Select the cash or bank account the money is received into.', AppColors.negative);
      return false;
    }
    setState(() { _saving = true; _actionError = null; });
    final session = ref.read(sessionProvider)!;
    try {
      final saved = await _ds.saveReceipt(header: {
        'client_id': session.clientId,
        'company_id': session.companyId,
        'receipt_no': _receiptNo ?? '',
        'receipt_date': _fmtDate(_receiptDate),
        'source_transfer_no': _sourceTransferNo,
        'source_transfer_date': _sourceTransferDate,
        'to_account_id': _accountId,
        'reference_no': _referenceCtrl.text.trim(),
        'remarks': _remarksCtrl.text.trim(),
      }, userId: session.userId);
      if (mounted) {
        setState(() { _receiptNo = saved; _saving = false; });
        _snack('Cash Transfer Receipt $saved saved.', AppColors.positive);
        await _init();
      }
      return true;
    } catch (e, st) {
      AppLogger.error('CashTransferReceiptSave', e, st);
      if (mounted) setState(() { _saving = false; _actionError = ErrorPresenter.format(e, action: 'save this receipt'); });
      if (mounted && Responsive.isMobile(context)) _snack(_actionError!, AppColors.negative);
      return false;
    }
  }

  Future<void> _approve() async {
    final session = ref.read(sessionProvider)!;
    if (_isNew && !await _saveDraft()) return;
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: Responsive.isMobile(context),
        title: const Text('Approve Cash Transfer Receipt'),
        content: Text('This confirms ${AppNumberFormat.amount(_amount, 'INTERNATIONAL')} $_currencyCode from $_fromName '
            'arrived in $_accountDisplay, and closes transfer $_sourceTransferNo. Continue?'),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext, rootNavigator: true).pop(false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(dialogContext, rootNavigator: true).pop(true), child: const Text('Approve')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() { _approving = true; _actionError = null; });
    try {
      await _ds.approveReceipt(clientId: session.clientId, companyId: session.companyId,
          receiptNo: _receiptNo!, receiptDate: _fmtDate(_receiptDate), approvedBy: session.userId);
      if (mounted) {
        _snack('Cash Transfer Receipt $_receiptNo approved.', AppColors.positive);
        await _init();
      }
    } catch (e, st) {
      AppLogger.error('CashTransferReceiptApprove', e, st);
      if (mounted) setState(() => _actionError = ErrorPresenter.format(e, action: 'approve this receipt'));
      if (mounted && Responsive.isMobile(context)) _snack(_actionError!, AppColors.negative);
    } finally {
      if (mounted) setState(() => _approving = false);
    }
  }

  // ── Print ─────────────────────────────────────────────────────────────────

  Future<void> _print() async {
    if (_receiptNo == null) return;
    setState(() => _printing = true);
    try {
      final company = await ref.read(companyDetailsProvider.future) ?? <String, dynamic>{};
      final template = await ref.read(printTemplateProvider('CASH_TRANSFER_RECEIPT').future);
      await PrintEngine.printDocument(
        template: template,
        document: {
          'company': company,
          'header': {
            'doc_no': _receiptNo ?? '',
            'doc_date': _displayDate(_receiptDate),
            'status': _status,
            'source_transfer_no': _sourceTransferNo,
            'from_location': _fromName,
            'to_location': _toName,
            'account': _accountDisplay,
            'amount_display': '$_currencyCode ${AppNumberFormat.amount(_amount, 'INTERNATIONAL')}',
            'reference_no': _referenceCtrl.text,
            'remarks': _remarksCtrl.text,
          },
          'signatures': {'prepared_by': _preparedByName, 'authorised_by': _approvedByName},
          'lines': const [],
          'totals': const {},
        },
        filename: '${_receiptNo!.replaceAll('/', '-')}.pdf',
        printedByName: ref.read(sessionProvider)?.fullName,
        printedOn: DateTime.now(),
      );
    } catch (e, st) {
      AppLogger.error('CashTransferReceiptPrint', e, st);
      if (mounted) _snack(ErrorPresenter.format(e, action: 'print this receipt'), AppColors.negative);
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

  void _snack(String msg, Color color) {
    if (!mounted) return;
    if (Responsive.isMobile(context)) {
      if (color == AppColors.negative) {
        showDialog<void>(context: context, builder: (_) => DocumentProblemDialog(title: 'Check receipt', message: msg));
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

  List<Object?> _inputValues() =>
      [_sourceTransferNo, _receiptDate, _accountId, _referenceCtrl.text, _remarksCtrl.text];

  void _edit(VoidCallback update) => setState(update);

  Future<void> _reviewTouch(_TouchReceipt view) async {
    if (_saving || _approving || _printing) return;
    FocusScope.of(context).unfocus();
    final changed = !_locked && _receiptNo != null && !listEquals(_savedInput, _inputValues());
    final action = await drawer<_ReceiptAction>(context, 'Review receipt',
        (_) => _ReceiptReview(view, changed: changed));
    if (action == null || !mounted || _saving || _approving || _printing) return;
    final canSaveNow = !_locked && (_isNew ? canAdd : canEdit);
    switch (action) {
      case _ReceiptAction.save:
        if (canSaveNow) await _saveDraft();
      case _ReceiptAction.approve:
        if (!canApprove || _locked) return;
        if (_isNew ? !canAdd : !listEquals(_savedInput, _inputValues())) return;
        await _approve();
      case _ReceiptAction.print:
        if (_receiptNo != null) await _print();
    }
  }

  Future<void> _pickDate() async {
    final first = DateTime.tryParse(_sourceTransferDate) ?? DateTime(2020);
    final d = await showDatePicker(context: context, initialDate: _receiptDate.isBefore(first) ? first : _receiptDate,
        firstDate: first, lastDate: DateTime.now());
    if (d != null) setState(() => _receiptDate = d);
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
      return _TouchReceipt(this,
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
                    if (_error == null) ..._buildForm(isMobile),
                  ]),
                ),
        ),
      ],
    );
  }

  List<Widget> _buildForm(bool isMobile) {
    final noField = SakalFieldCard.readOnly(label: 'Receipt No', value: _receiptNo ?? '(auto on save)');
    final dateField = InkWell(
      onTap: _locked || _transfer == null ? null : _pickDate,
      child: SakalFieldCard.readOnly(label: 'Receipt Date', value: _displayDate(_receiptDate)),
    );
    final Widget transferField = _isNew
        ? SakalFieldCard(
            label: 'Against Cash Transfer', required: true, editable: true,
            child: DropdownButtonFormField<String>(
              key: ValueKey('t-$_pickedKey'),
              initialValue: _pickedKey,
              isExpanded: true, isDense: true, itemHeight: null,
              decoration: SakalFieldCard.bareDecoration.copyWith(
                  hintText: _receivable.isEmpty ? 'No transfers waiting to be received' : 'Select a transfer'),
              items: _receivable.map((t) {
                final from = (t['from_location'] as Map<String, dynamic>?)?['location_name'] ?? '';
                final ccy = (t['currency'] as Map<String, dynamic>?)?['currency_id'] ?? '';
                final amt = AppNumberFormat.amount((t['amount'] as num? ?? 0).toDouble(), 'INTERNATIONAL');
                return DropdownMenuItem(value: _key(t),
                    child: Text('${t['transfer_no']} · from $from · $ccy $amt', overflow: TextOverflow.ellipsis));
              }).toList(),
              onChanged: _onTransferPicked,
            ),
          )
        : SakalFieldCard.readOnly(label: 'Against Cash Transfer', value: _sourceTransferNo);

    final fields = <Widget>[
      SakalFieldRow(isMobile: isMobile, children: [noField, dateField]),
      const SizedBox(height: 12),
      SakalFieldRow(isMobile: isMobile, children: [transferField]),
    ];
    if (_transfer == null) return fields;

    final accountField = SakalFieldCard(
      label: 'Received Into (Cash / Bank)', required: true, editable: !_locked,
      child: FinanceAccountPicker(
        key: ValueKey('acc-$_accountDisplay-$_currencyCode'),
        accounts: _accountsForCurrency,
        initialValue: _accountDisplay.isEmpty ? null : _accountDisplay,
        enabled: !_locked,
        decoration: SakalFieldCard.bareDecoration,
        onSelected: (a) => setState(() {
          _accountId = a['id'] as String?;
          _accountDisplay = FinanceAccountPicker.displayString(a);
        }),
      ),
    );
    return [
      ...fields,
      const SizedBox(height: 12),
      SakalFieldRow(isMobile: isMobile, children: [
        SakalFieldCard.readOnly(label: 'From', value: _fromName),
        SakalFieldCard.readOnly(label: 'Received At', value: _toName),
        SakalFieldCard.readOnly(label: 'Amount', value: '$_currencyCode ${AppNumberFormat.amount(_amount, 'INTERNATIONAL')}'),
      ]),
      const SizedBox(height: 12),
      SakalFieldRow(isMobile: isMobile, children: [accountField]),
      const SizedBox(height: 12),
      SakalFieldRow(isMobile: isMobile, children: [
        SakalFieldCard(label: 'Reference No', editable: !_locked,
            child: TextFormField(controller: _referenceCtrl, enabled: !_locked, decoration: SakalFieldCard.bareDecoration)),
        SakalFieldCard(label: 'Remarks', editable: !_locked,
            child: TextFormField(controller: _remarksCtrl, enabled: !_locked, decoration: SakalFieldCard.bareDecoration)),
      ]),
    ];
  }
}
