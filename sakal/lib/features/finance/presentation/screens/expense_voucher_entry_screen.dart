import 'dart:async';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/errors/error_presenter.dart';
import '../../../../core/layout/screen_header.dart';
import '../../../../core/providers/session_provider.dart';
import '../../../../core/providers/master_cache_providers.dart';
import '../../../../core/router/route_names.dart';
import '../../../../core/sync/sync_engine.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/app_logger.dart';
import '../../../../core/utils/app_number_format.dart';
import '../../../../core/utils/deferred_row_disposal.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../core/utils/screen_permission_mixin.dart';
import '../../../../core/widgets/sakal_field_card.dart';
import '../../../../core/widgets/sakal_field_row.dart';
import '../../../../core/widgets/sakal_header_action_button.dart';
import '../../../../core/widgets/sakal_reciprocal_rate_field.dart';
import '../../../../core/printing/print_engine.dart';
import '../../../../core/printing/print_template_provider.dart';
import '../../domain/repositories/expense_voucher_repository.dart';
import '../providers/expense_voucher_providers.dart';
import '../providers/finance_voucher_providers.dart';
import '../widgets/finance_account_picker.dart';
import '../widgets/finance_touch.dart';
import '../../../../core/widgets/mobile_document_picker.dart';
import '../../../../core/widgets/mobile_document_widgets.dart';
import '../../../../core/widgets/pending_sync_badge.dart';

part 'expense_voucher_touch.dart';

/// One expense line — Account + Amount (always an implicit debit, no
/// manual Dr/Cr per the user's final direction) + an optional Tax
/// Group. See docs/screens/expense_voucher.md for the full design
/// discussion (Odoo's automatic-tax model, this schema's own dormant
/// rim_tax_types.is_withholding brought to life here for the first time).
class _ExpenseLineRow implements DisposableRow {
  String? accountId;
  String accountDisplay = '';
  String? taxGroupId;
  String taxGroupDisplay = '';

  final TextEditingController amountCtrl = TextEditingController();
  final TextEditingController remarksCtrl = TextEditingController();
  final FocusNode accountFocusNode = FocusNode();
  final FocusNode amountFocusNode = FocusNode();
  final FocusNode addButtonFocusNode = FocusNode();

  double get amount => double.tryParse(amountCtrl.text) ?? 0;

  @override
  void dispose() {
    amountCtrl.dispose();
    remarksCtrl.dispose();
    accountFocusNode.dispose();
    amountFocusNode.dispose();
    addButtonFocusNode.dispose();
  }
}

class ExpenseVoucherEntryScreen extends ConsumerStatefulWidget {
  // No editTransDate — getHeader resolves by trans_no alone (picking the
  // latest trans_date), same convention as Cash Receipt's own getHeader.
  final String? editTransNo;
  const ExpenseVoucherEntryScreen({super.key, this.editTransNo});

  @override
  ConsumerState<ExpenseVoucherEntryScreen> createState() => _ExpenseVoucherEntryScreenState();
}

class _ExpenseVoucherEntryScreenState extends ConsumerState<ExpenseVoucherEntryScreen>
    with ScreenPermissionMixin<ExpenseVoucherEntryScreen>, ScreenHeaderMixin<ExpenseVoucherEntryScreen>, DeferredRowDisposal<ExpenseVoucherEntryScreen> {
  @override
  String get screenName => RouteNames.expenseVoucherList;

  @override
  void refreshScreenHeader() {
    if (mounted && ModalRoute.of(context)?.isCurrent != false) super.refreshScreenHeader();
  }

  @override
  ScreenHeaderInfo buildScreenHeader() {
    if (Responsive.isMobile(context)) {
      return ScreenHeaderInfo(
        title: _transNo == null ? 'New expense' : 'Expense',
        subtitle: _transNo == null ? 'Unsaved draft' : '${_locked ? 'Posted' : 'Draft'} · $_transNo',
        mobileBackgroundColor: pine,
      );
    }
    // Desktop-only consolidation into the TopBar (see PO/GRN/Sales Order
    // pilots).
    final showDesktopActions = !Responsive.isMobile(context);
    final canSaveNow = !_locked && (_isNew ? canAdd : canEdit);
    final showApproveNow = !_locked && canApprove && !_isNew;
    final showReverseNow = _locked && canApprove && _postedVoucherNo != null;
    final showCopyNow = !_locked && !_isNew;
    return ScreenHeaderInfo(
      title: _transNo ?? 'New Expense Voucher',
      badgeText: _locked ? 'Posted' : 'Draft',
      badgeColor: _locked ? AppColors.positive : AppColors.secondary,
      actions: showDesktopActions
          ? [
              if (showCopyNow)
                SakalHeaderActionButton(label: 'Copy', icon: Icons.copy_outlined, kind: SakalActionKind.neutral, onPressed: _applyCopy),
              if (showReverseNow)
                SakalHeaderActionButton(label: 'Reverse', icon: Icons.undo, kind: SakalActionKind.neutral, loading: _reversing, onPressed: _reversing ? null : _reverse),
              if (canSaveNow)
                SakalHeaderActionButton(label: 'Save Draft', icon: Icons.save_outlined, kind: SakalActionKind.save, loading: _saving, onPressed: _saving ? null : () => _saveDraft()),
              if (showApproveNow)
                SakalHeaderActionButton(label: 'Approve', icon: Icons.check_circle_outline, kind: SakalActionKind.approve, loading: _approving, onPressed: _approving ? null : _approve),
              if (_transNo != null)
                SakalHeaderActionButton(label: 'Print', icon: Icons.print_outlined, kind: SakalActionKind.neutral, loading: _printing, onPressed: _printing ? null : _print),
            ]
          : (_transNo != null ? [_buildPrintButton()] : const []),
    );
  }

  ExpenseVoucherRepository get _ds => ref.read(expenseVoucherRepositoryProvider);

  String? _transNo;
  DateTime _transDate = DateTime.now();
  String _status = 'DRAFT';
  String? _locationId;
  // Location picker only matters (and only renders) under INTER_ENTITY
  // accounting — see CLAUDE.md's "Inter-Location Model". Under SIMPLE
  // (the default) these stay at their defaults and nothing changes.
  String _interLocationModel = 'SIMPLE';
  List<Map<String, dynamic>> _accessibleLocations = const [];
  String? _postedVoucherNo;
  String? _postedVoucherDate;

  String _baseCcy = '';
  String _localCcy = '';
  List<Map<String, dynamic>> _allAccounts = [];
  List<Map<String, dynamic>> _currencies = [];
  List<Map<String, dynamic>> _taxGroups = [];

  List<Map<String, dynamic>> get _supplierAccounts =>
      _allAccounts.where((a) => a['account_nature'] == 'Supplier' && a['posting_allowed'] == true).toList();
  // Excludes Cash/Bank/Customer/Supplier — stricter than Journal
  // Voucher's own exclusion, per the user's own spec: Supplier is
  // already the fixed computed line, so a second Customer/Supplier
  // pick here would just be a confusing back door into what JV is for.
  List<Map<String, dynamic>> get _expenseAccounts => _allAccounts
      .where((a) => const {'Cash', 'Bank', 'Customer', 'Supplier'}.contains(a['account_nature']) == false && a['posting_allowed'] == true)
      .toList();

  String? _supplierId;
  String _supplierDisplay = '';

  String? _currencyId;
  String _currencyCode = '';
  final _baseRateCtrl = TextEditingController(text: '1');
  final _localRateCtrl = TextEditingController(text: '1');

  final _billNoCtrl = TextEditingController();
  DateTime? _billDate;
  final _remarksCtrl = TextEditingController();

  final _supplierFocusNode = FocusNode();

  final List<_ExpenseLineRow> _lines = [];

  // Client-side tax PREVIEW only (tax_group_id -> summed rate%, split by
  // is_withholding) — the backend (fn_approve_expense_voucher) is always
  // the authoritative computation. Mirrors Purchase Order's own
  // _taxGroupRatePct pattern, extended with the ADD/DEDUCT split.
  Map<String, double> _taxGroupAddPct = {};
  Map<String, double> _taxGroupDeductPct = {};

  bool _loading = true;
  String? _error;
  String? _actionError;
  bool _saving = false;
  bool _approving = false;
  bool _reversing = false;
  bool _printing = false;

  String _preparedByName = '';
  String _approvedByName = '';

  bool get _isNew => _transNo == null;
  bool get _locked => _status == 'APPROVED';

  // Phone-only state. _savedInput is the form as last saved: a changed
  // draft must be saved before Approve, which posts the server copy.
  bool _resolving = false;
  String? _notice;
  Timer? _noticeTimer;
  List<Object?>? _savedInput;

  double get _baseRate => double.tryParse(_baseRateCtrl.text) ?? 1;
  double get _localRate => double.tryParse(_localRateCtrl.text) ?? 1;

  double _lineAddAmount(_ExpenseLineRow row) {
    if (row.taxGroupId == null) return 0;
    return row.amount * (_taxGroupAddPct[row.taxGroupId] ?? 0) / 100;
  }

  double _lineDeductAmount(_ExpenseLineRow row) {
    if (row.taxGroupId == null) return 0;
    return row.amount * (_taxGroupDeductPct[row.taxGroupId] ?? 0) / 100;
  }

  double get _totalExpense => _lines.fold(0.0, (s, l) => s + l.amount);
  double get _totalAdd => _lines.fold(0.0, (s, l) => s + _lineAddAmount(l));
  double get _totalDeduct => _lines.fold(0.0, (s, l) => s + _lineDeductAmount(l));
  double get _netPayable => _totalExpense + _totalAdd - _totalDeduct;

  @override
  void initState() {
    super.initState();
    _addLine();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _init();
      // Only auto-focus on a brand-new voucher — firing unconditionally
      // also grabbed focus while resuming an existing DRAFT. The Supplier
      // field's own FinanceAccountPicker uses desktopDialogMode (auto-opens
      // a picker dialog on focus, on desktop too, not just mobile), so an
      // unconditional requestFocus() here spuriously popped that dialog
      // open on load even when reviewing/editing an already-saved voucher
      // — see the identical bug (and fix) on contra_voucher_entry_screen.
      if (widget.editTransNo == null) _supplierFocusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _noticeTimer?.cancel();
    _baseRateCtrl.dispose();
    _localRateCtrl.dispose();
    _billNoCtrl.dispose();
    _remarksCtrl.dispose();
    _supplierFocusNode.dispose();
    for (final l in _lines) {
      l.dispose();
    }
    disposeDeferredRows();
    super.dispose();
  }

  Future<void> _init() async {
    final session = ref.read(sessionProvider)!;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      _locationId = session.locationId;
      _interLocationModel = await ref.read(interLocationModelProvider.future);
      if (_interLocationModel == 'INTER_ENTITY') {
        _accessibleLocations = await ref.read(userAccessibleLocationsProvider.future);
      }
      _baseCcy = await ref.read(baseCurrencyProvider.future);
      _localCcy = await ref.read(localCurrencyProvider.future);
      _allAccounts = await ref.read(accountsProvider.future);
      _currencies = await ref.read(currenciesProvider.future);
      _taxGroups = await ref.read(taxGroupsProvider.future);

      // widget.editTransNo is only set when this screen was OPENED to edit
      // an existing voucher — a freshly-created-then-saved-then-approved
      // voucher (same screen instance, never navigated away from) has its
      // own trans_no in _transNo instead, which _init() must also reload
      // from to pick up the post-approve status/posted-voucher-no — a
      // widget constructor param can't be mutated, so re-reading only
      // widget.editTransNo silently skipped this reload every time (real
      // bug: Approve button stayed active, status stayed DRAFT on screen
      // even though the backend had actually approved it).
      final effectiveTransNo = widget.editTransNo ?? _transNo;
      if (effectiveTransNo != null) {
        final header = await _ds.getHeader(clientId: session.clientId, companyId: session.companyId, transNo: effectiveTransNo);
        if (header != null) {
          _transNo = header['trans_no'] as String?;
          _transDate = DateTime.parse(header['trans_date'] as String);
          _status = header['status'] as String? ?? 'DRAFT';
          _locationId = header['location_id'] as String? ?? _locationId;
          _postedVoucherNo = header['posted_voucher_no'] as String?;
          _postedVoucherDate = header['posted_voucher_date'] as String?;

          _supplierId = header['supplier_id'] as String?;
          final supplier = header['supplier'] as Map<String, dynamic>?;
          _supplierDisplay = supplier != null ? '[${supplier['account_code']}] ${supplier['account_name']}' : '';

          _currencyId = header['currency_id'] as String?;
          final currency = header['currency'] as Map<String, dynamic>?;
          _currencyCode = currency?['currency_id'] as String? ?? '';
          _baseRateCtrl.text = _fmtRate((header['rate_to_base'] as num? ?? 1).toDouble());
          _localRateCtrl.text = _fmtRate((header['rate_to_local'] as num? ?? 1).toDouble());

          _billNoCtrl.text = header['bill_no'] as String? ?? '';
          final billDateStr = header['bill_date'] as String?;
          _billDate = billDateStr != null ? DateTime.tryParse(billDateStr) : null;
          _remarksCtrl.text = header['remarks'] as String? ?? '';

          final createdByUser = header['created_by_user'] as Map<String, dynamic>?;
          final approvedByUser = header['approved_by_user'] as Map<String, dynamic>?;
          _preparedByName = createdByUser?['full_name'] as String? ?? '';
          _approvedByName = approvedByUser?['full_name'] as String? ?? '';

          final lines = await _ds.getLines(clientId: session.clientId, companyId: session.companyId, transNo: _transNo!, transDate: _fmtDate(_transDate));
          for (final l in _lines) {
            l.dispose();
          }
          _lines.clear();
          for (final l in lines) {
            final row = _ExpenseLineRow();
            final account = l['account'] as Map<String, dynamic>?;
            row.accountId = l['account_id'] as String?;
            row.accountDisplay = account != null ? '[${account['account_code']}] ${account['account_name']}' : '';
            row.amountCtrl.text = _fmtNum((l['amount'] as num? ?? 0).toDouble());
            row.taxGroupId = l['tax_group_id'] as String?;
            final taxGroup = l['tax_group'] as Map<String, dynamic>?;
            row.taxGroupDisplay = taxGroup != null ? '${taxGroup['group_code']} — ${taxGroup['group_name']}' : '';
            row.remarksCtrl.text = l['line_remarks'] as String? ?? '';
            _lines.add(row);
          }
          if (_lines.isEmpty) _addLine();
          await _refreshTaxPreview();
        }
      }

      if (mounted) setState(() { _loading = false; _savedInput = _inputValues(); });
    } catch (e, st) {
      AppLogger.error('ExpenseVoucherLoad', e, st);
      if (mounted) {
        setState(() {
          _loading = false;
          _error = ErrorPresenter.format(e, action: 'load this voucher');
        });
      }
    }
  }

  // ── Supplier / currency handling ────────────────────────────────────

  Future<void> _onSupplierSelected(Map<String, dynamic> account) async {
    setState(() {
      _supplierId = account['id'] as String?;
      _supplierDisplay = FinanceAccountPicker.displayString(account);
    });
    // Auto-fetch the supplier's own default currency + rate — user can
    // still change both afterward.
    final supplierCcy = (account['rim_currencies'] as Map<String, dynamic>?)?['currency_id'] as String?;
    if (supplierCcy != null) {
      final match = _currencies.where((c) => c['currency_id'] == supplierCcy).toList();
      if (match.isNotEmpty) {
        await _onCurrencySelected(match.first);
        return;
      }
    }
    if (mounted) setState(() {});
  }

  Future<void> _onCurrencySelected(Map<String, dynamic> currency) async {
    setState(() {
      _currencyId = currency['id'] as String?;
      _currencyCode = currency['currency_id'] as String? ?? '';
    });
    if (_currencyCode.isEmpty || _locationId == null) return;
    final session = ref.read(sessionProvider)!;
    if (_currencyCode == _baseCcy) {
      _baseRateCtrl.text = '1';
    } else {
      final r = await _ds.getExchangeRate(companyId: session.companyId, locationId: _locationId!, fromCurrency: _currencyCode, toCurrency: _baseCcy, rateDate: _fmtDate(_transDate));
      _baseRateCtrl.text = _fmtRate(r ?? 1);
    }
    if (_currencyCode == _localCcy) {
      _localRateCtrl.text = '1';
    } else {
      final r = await _ds.getExchangeRate(companyId: session.companyId, locationId: _locationId!, fromCurrency: _currencyCode, toCurrency: _localCcy, rateDate: _fmtDate(_transDate));
      _localRateCtrl.text = _fmtRate(r ?? 1);
    }
    if (mounted) setState(() {});
  }

  // ── Lines ────────────────────────────────────────────────────────────

  void _addLine() {
    final row = _ExpenseLineRow();
    setState(() => _lines.add(row));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) row.accountFocusNode.requestFocus();
    });
  }

  void _removeLine(_ExpenseLineRow row) {
    setState(() {
      _lines.remove(row);
      if (_lines.isEmpty) _addLine();
    });
    // Deferred disposal — never dispose a just-removed row's controllers/
    // FocusNodes inside the same setState that removes it from the tree.
    deferRowDisposal(row);
  }

  Future<void> _onLineAccountSelected(_ExpenseLineRow row, Map<String, dynamic> account) async {
    setState(() {
      row.accountId = account['id'] as String?;
      row.accountDisplay = FinanceAccountPicker.displayString(account);
      // Auto-suggest the account's own usual Tax Group — user-specified
      // "build it now" feature, saves a pick on lines that always use
      // the same tax.
      final defaultTaxGroupId = account['default_tax_group_id'] as String?;
      if (defaultTaxGroupId != null) {
        final match = _taxGroups.where((g) => g['id'] == defaultTaxGroupId).toList();
        if (match.isNotEmpty) {
          row.taxGroupId = defaultTaxGroupId;
          row.taxGroupDisplay = '${match.first['group_code']} — ${match.first['group_name']}';
        }
      }
    });
    await _refreshTaxPreview();
    if (mounted) setState(() {});
    row.amountFocusNode.requestFocus();
  }

  Future<void> _onLineTaxGroupSelected(_ExpenseLineRow row, Map<String, dynamic> group) async {
    setState(() {
      row.taxGroupId = group['id'] as String?;
      row.taxGroupDisplay = '${group['group_code']} — ${group['group_name']}';
    });
    await _refreshTaxPreview();
    if (mounted) setState(() {});
  }

  void _clearLineTaxGroup(_ExpenseLineRow row) {
    setState(() {
      row.taxGroupId = null;
      row.taxGroupDisplay = '';
    });
  }

  Future<void> _refreshTaxPreview() async {
    final groupIds = _lines.map((l) => l.taxGroupId).whereType<String>().toSet().toList();
    if (groupIds.isEmpty) {
      _taxGroupAddPct = {};
      _taxGroupDeductPct = {};
      return;
    }
    final memberMap = await _ds.getTaxGroupMemberTaxIds(groupIds);
    final allTaxIds = memberMap.values.expand((v) => v).toSet().toList();
    final rates = await _ds.getTaxRatesByIds(taxIds: allTaxIds, asOfDate: _fmtDate(_transDate));
    final withholding = await _ds.getTaxWithholdingFlags(allTaxIds);

    final addPct = <String, double>{};
    final deductPct = <String, double>{};
    for (final entry in memberMap.entries) {
      var add = 0.0, deduct = 0.0;
      for (final taxId in entry.value) {
        final rate = rates[taxId] ?? 0;
        if (withholding[taxId] == true) {
          deduct += rate;
        } else {
          add += rate;
        }
      }
      addPct[entry.key] = add;
      deductPct[entry.key] = deduct;
    }
    _taxGroupAddPct = addPct;
    _taxGroupDeductPct = deductPct;
  }

  // ── Save / Approve / Copy / Reverse ─────────────────────────────────

  Future<bool> _saveDraft() async {
    if (_interLocationModel == 'INTER_ENTITY' && _locationId == null) {
      _showSnack('Select a location.', color: AppColors.negative);
      return false;
    }
    if (_supplierId == null) {
      _showSnack('Select a supplier.', color: AppColors.negative);
      return false;
    }
    if (_currencyId == null) {
      _showSnack('Select a currency.', color: AppColors.negative);
      return false;
    }
    if (_billNoCtrl.text.trim().isEmpty || _billDate == null) {
      _showSnack('Enter the supplier\'s Bill No and Bill Date.', color: AppColors.negative);
      return false;
    }
    final validLines = _lines.where((l) => l.accountId != null && l.amount > 0).toList();
    if (validLines.isEmpty) {
      _showSnack('Add at least one expense line.', color: AppColors.negative);
      return false;
    }

    setState(() {
      _saving = true;
      _actionError = null;
    });
    final session = ref.read(sessionProvider)!;
    try {
      final header = {
        'client_id': session.clientId,
        'company_id': session.companyId,
        'location_id': _locationId,
        'trans_no': _transNo ?? '',
        'trans_date': _fmtDate(_transDate),
        'supplier_id': _supplierId,
        'currency_id': _currencyId,
        'rate_to_base': _baseRate,
        'rate_to_local': _localRate,
        'bill_no': _billNoCtrl.text.trim(),
        'bill_date': _fmtDate(_billDate!),
        'remarks': _remarksCtrl.text.trim(),
      };
      final lines = validLines.map((l) => {
            'account_id': l.accountId,
            'amount': l.amount,
            'tax_group_id': l.taxGroupId,
            'line_remarks': l.remarksCtrl.text.trim(),
          }).toList();

      if (session.offlineMode) {
        final localId = await ref.read(syncEngineProvider).queueDraft(
          documentType: 'EXPENSE_VOUCHER',
          numberField: 'trans_no',
          endpoint: '/rpc/fn_save_expense_voucher',
          payload: {'p_header': header, 'p_lines': lines, 'p_user_id': session.userId},
          cache: (id) => _ds.cacheVoucherLocally(effectiveTransNo: id, header: header, lines: lines),
        );
        if (mounted) {
          setState(() {
            _transNo = localId;
            _saving = false;
            _savedInput = _inputValues();
          });
          _showSnack('Saved offline as $localId — will sync when online.', color: AppColors.secondary);
        }
        return true;
      }

      final savedTransNo = await _ds.save(header: header, lines: lines, userId: session.userId);
      await _ds.cacheVoucherLocally(effectiveTransNo: savedTransNo, header: header, lines: lines);

      if (mounted) {
        setState(() {
          _transNo = savedTransNo;
          _saving = false;
          _savedInput = _inputValues();
        });
        _showSnack('Expense Voucher $savedTransNo saved.', color: AppColors.positive);
      }
      return true;
    } catch (e, st) {
      AppLogger.error('ExpenseVoucherSave', e, st);
      if (!mounted) return false;
      setState(() {
        _saving = false;
        _actionError = ErrorPresenter.format(e, action: 'save the voucher');
      });
      if (Responsive.isMobile(context)) _showSnack(_actionError!, color: AppColors.negative);
      return false;
    }
  }

  Future<void> _approve() async {
    final session = ref.read(sessionProvider)!;
    if (session.offlineMode) {
      if (_transNo == null) {
        final saved = await _saveDraft();
        if (saved && mounted) _showSnack('Saved offline — approval requires an online connection.', color: AppColors.secondary);
      } else {
        _showSnack('Approval requires an online connection.', color: AppColors.negative);
      }
      return;
    }
    if (_transNo == null) {
      final saved = await _saveDraft();
      if (!saved) return;
    }
    if (!mounted) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: Responsive.isMobile(context),
        title: const Text('Approve Expense Voucher'),
        content: Text('This creates a bill of ${AppNumberFormat.amount(_netPayable, 'INTERNATIONAL')} $_currencyCode against the supplier and posts to the General Ledger. Continue?'),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext, rootNavigator: true).pop(false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(dialogContext, rootNavigator: true).pop(true), child: const Text('Approve')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _approving = true;
      _actionError = null;
    });
    try {
      await _ds.approve(clientId: session.clientId, companyId: session.companyId, locationId: _locationId!, transNo: _transNo!, transDate: _fmtDate(_transDate), approvedBy: session.userId);
      if (mounted) {
        setState(() => _status = 'APPROVED');
        _showSnack('Expense Voucher $_transNo approved.', color: AppColors.positive);
        await _init();
      }
    } catch (e, st) {
      AppLogger.error('ExpenseVoucherApprove', e, st);
      if (!mounted) return;
      setState(() => _actionError = ErrorPresenter.format(e, action: 'approve the voucher'));
      if (Responsive.isMobile(context)) _showSnack(_actionError!, color: AppColors.negative);
    } finally {
      if (mounted) setState(() => _approving = false);
    }
  }

  void _applyCopy() {
    setState(() {
      _transNo = null;
      _status = 'DRAFT';
      _transDate = DateTime.now();
      _postedVoucherNo = null;
      _postedVoucherDate = null;
      _billNoCtrl.clear();
      _billDate = null;
    });
    _showSnack('Copied as a new unsaved draft — Save to assign a new voucher number.', color: AppColors.secondary);
  }

  Future<void> _reverse() async {
    if (_postedVoucherNo == null || _postedVoucherDate == null) return;
    final session = ref.read(sessionProvider)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: Responsive.isMobile(context),
        title: const Text('Reverse Expense Voucher'),
        content: const Text('This posts a new voucher with every line\'s Debit/Credit flipped, exactly mirroring this one. Continue?'),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext, rootNavigator: true).pop(false), child: const Text('Cancel')),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: AppColors.negative), onPressed: () => Navigator.of(dialogContext, rootNavigator: true).pop(true), child: const Text('Reverse')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _reversing = true;
      _actionError = null;
    });
    try {
      // fn_reverse_voucher operates on the POSTED GL voucher (posted_voucher_no,
      // coded EXP), not this document's own trans_no (coded EXV) — those are
      // deliberately two different numbering sequences (see migration 107).
      final res = await ref.read(financeVoucherRepositoryProvider).reverseVoucher(
            clientId: session.clientId,
            companyId: session.companyId,
            transNo: _postedVoucherNo!,
            transDate: _postedVoucherDate!,
            userId: session.userId,
          );
      if (mounted) _showSnack('Reversal voucher $res posted.', color: AppColors.positive);
    } catch (e, st) {
      AppLogger.error('ExpenseVoucherReverse', e, st);
      if (!mounted) return;
      setState(() => _actionError = ErrorPresenter.format(e, action: 'reverse the voucher'));
      if (Responsive.isMobile(context)) _showSnack(_actionError!, color: AppColors.negative);
    } finally {
      if (mounted) setState(() => _reversing = false);
    }
  }

  // ── Print ─────────────────────────────────────────────────────────────

  Map<String, dynamic> _buildPrintDocument(Map<String, dynamic> company) {
    return {
      'company': company,
      'header': {
        'voucher_no': _transNo ?? '',
        'trans_date': _displayDate(_transDate),
        'supplier_name': _supplierDisplay,
        'currency_code': _currencyCode,
        'bill_no': _billNoCtrl.text,
        'bill_date': _billDate != null ? _displayDate(_billDate) : '',
        'remarks': _remarksCtrl.text,
      },
      // Top-level, a SIBLING of 'header' — same fix as Journal Voucher's
      // identical bug: the template binds 'signatures.prepared_by' against
      // the document ROOT, not 'header', so nesting it there silently
      // resolved to nothing.
      'signatures': {
        'prepared_by': _preparedByName,
        'authorised_by': _approvedByName,
      },
      'lines': _lines.where((l) => l.amount > 0).map((l) => {
            'account_name': l.accountDisplay,
            'amount': l.amount,
            'tax_group_name': l.taxGroupDisplay,
            'remarks': l.remarksCtrl.text,
          }).toList(),
      'totals': {
        'total_expense_display': AppNumberFormat.amount(_totalExpense, 'INTERNATIONAL'),
        'net_payable_display': AppNumberFormat.amount(_netPayable, 'INTERNATIONAL'),
      },
    };
  }

  Future<void> _print() async {
    if (_transNo == null) return;
    setState(() => _printing = true);
    try {
      final company = await ref.read(companyDetailsProvider.future) ?? <String, dynamic>{};
      final template = await ref.read(printTemplateProvider('EXPENSE_VOUCHER').future);
      final document = _buildPrintDocument(company);
      final session = ref.read(sessionProvider);
      await PrintEngine.printDocument(
        template: template,
        document: document,
        filename: '$_transNo.pdf',
        printedByName: session?.fullName,
        printedOn: DateTime.now(),
      );
    } catch (e, st) {
      AppLogger.error('ExpenseVoucherPrint', e, st);
      if (mounted) _showSnack(ErrorPresenter.format(e, action: 'print this voucher'), color: AppColors.negative);
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  // ── Helpers ───────────────────────────────────────────────────────────

  String _fmtDate(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  String _displayDate(DateTime? d) {
    if (d == null) return 'Select date';
    const m = ['', 'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${d.day.toString().padLeft(2, '0')} ${m[d.month]} ${d.year}';
  }

  String _fmtNum(double n) => n == 0 ? '' : _trimZeros(n);
  String _trimZeros(double n) {
    var s = n.toStringAsFixed(4);
    s = s.contains('.') ? s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '') : s;
    return s;
  }
  String _fmtRate(double n) => n.toString();

  void _showSnack(String msg, {Color? color}) {
    if (!mounted) return;
    if (Responsive.isMobile(context)) {
      if (color == null || color == AppColors.negative) {
        showDialog<void>(context: context, builder: (_) => DocumentProblemDialog(title: 'Check voucher', message: msg));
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
    _transDate, _locationId, _supplierId, _currencyId, _baseRateCtrl.text, _localRateCtrl.text,
    _billNoCtrl.text, _billDate, _remarksCtrl.text,
    for (final l in _lines) (l.accountId, l.amountCtrl.text, l.taxGroupId, l.remarksCtrl.text),
  ];

  void _edit(VoidCallback update) => setState(update);

  void _addTouchLine() => _addLine();

  Future<void> _whileResolving(Future<void> Function() work) async {
    if (_resolving) return;
    setState(() => _resolving = true);
    try {
      await work();
    } catch (e, st) {
      AppLogger.error('ExpenseVoucherTouch', e, st);
      if (mounted) _showSnack(ErrorPresenter.format(e, action: 'update this voucher'), color: AppColors.negative);
    } finally {
      if (mounted) setState(() => _resolving = false);
    }
  }

  Future<void> _pickBillDate() async {
    final d = await showDatePicker(context: context, initialDate: _billDate ?? _transDate, firstDate: DateTime(2020), lastDate: DateTime(2100));
    if (d != null && mounted) setState(() => _billDate = d);
  }

  Future<void> _reviewTouch(_TouchExpense view) async {
    if (_saving || _approving || _printing || _reversing || _resolving) return;
    FocusScope.of(context).unfocus();
    for (var i = 0; i < _lines.length; i++) {
      final l = _lines[i];
      final text = l.amountCtrl.text.trim();
      if (text.isNotEmpty && (double.tryParse(text) == null || l.amount < 0)) {
        _showSnack('Check the amount on line ${i + 1}.', color: AppColors.negative);
        return;
      }
      if (view.canSave && l.accountId == null && l.amount > 0) {
        _showSnack('Select an expense account on line ${i + 1}.', color: AppColors.negative);
        return;
      }
    }
    final online = ref.read(sessionProvider)?.offlineMode == false;
    final changed = !_locked && _transNo != null && !listEquals(_savedInput, _inputValues());
    final action = await drawer<_ExpenseAction>(context, 'Review expense',
        (_) => _ExpenseReview(view, changed: changed, online: online));
    if (action == null || !mounted || _saving || _approving || _printing || _reversing) return;
    final canSaveNow = !_locked && (_isNew ? canAdd : canEdit);
    switch (action) {
      case _ExpenseAction.save:
        if (canSaveNow) await _saveDraft();
      case _ExpenseAction.approve:
        if (!canApprove || _locked || ref.read(sessionProvider)?.offlineMode != false) return;
        if (_isNew ? !canAdd : !listEquals(_savedInput, _inputValues())) return;
        await _approve();
      case _ExpenseAction.print:
        if (_transNo != null) await _print();
      case _ExpenseAction.copy:
        if (!_locked && !_isNew && canAdd) _applyCopy();
      case _ExpenseAction.reverse:
        if (_locked && canApprove && _postedVoucherNo != null) await _reverse();
    }
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(context: context, initialDate: _transDate, firstDate: DateTime(2020), lastDate: DateTime.now());
    if (d != null) {
      setState(() => _transDate = d);
      if (_currencyId != null) {
        final match = _currencies.where((c) => c['id'] == _currencyId).toList();
        if (match.isNotEmpty) await _onCurrencySelected(match.first);
      }
      await _refreshTaxPreview();
      if (mounted) setState(() {});
    }
  }

  // ── Build ─────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final isMobile = Responsive.isMobile(context);
    final canSave = !_locked && (_isNew ? canAdd : canEdit);
    final showReverse = _locked && canApprove && _postedVoucherNo != null;
    final showCopy = !_locked && !_isNew;

    // Title/subtitle/status-badge/Print now live in the shared TopBar via
    // ScreenHeaderMixin — see CLAUDE.md's "Screen header" pattern. Copy/
    // Reverse/Save/Approve stay here as a slim body row (multi-button —
    // never moved into TopBar.actions).
    refreshScreenHeader();

    if (isMobile) {
      if (_loading) return const DocumentLoading();
      if (_error != null) return DocumentLoadProblem(_error!, _init);
      return _TouchExpense(this,
          format: ref.read(sessionProvider)?.numberFormat ?? 'INTERNATIONAL',
          canSave: canSave, canApprove: canApprove, canCopy: showCopy && canAdd, canReverse: showReverse);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 40),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(_error!, style: const TextStyle(color: AppColors.negative))),
                    if (_actionError != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(_actionError!, style: const TextStyle(color: AppColors.negative))),
                    _buildHeaderSection(isMobile),
                    const SizedBox(height: 20),
                    _buildLinesSection(),
                  ]),
                ),
        ),
      ],
    );
  }

  Widget _buildPrintButton() => Tooltip(
    message: _printing ? 'Preparing PDF…' : 'Print',
    child: IconButton(
      icon: _printing
          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
          : const Icon(Icons.print_outlined),
      // sidebarText, not primary — rendered on the dark TopBar now (see
      // the same fix in grn_entry_screen.dart's own _buildPrintButton()).
      color: AppColors.sidebarText,
      onPressed: _printing ? null : _print,
    ),
  );

  Widget _buildHeaderSection(bool isMobile) {
    final voucherNoField = SakalFieldCard.readOnly(label: 'Voucher No', value: _transNo ?? '—');
    final voucherDateField = InkWell(onTap: !_locked ? _pickDate : null, child: SakalFieldCard.readOnly(label: 'Voucher Date', value: _displayDate(_transDate)));
    final supplierField = SakalFieldCard(
      label: 'Supplier',
      required: true,
      editable: !_locked,
      child: FinanceAccountPicker(
        key: ValueKey(_supplierDisplay),
        accounts: _supplierAccounts,
        initialValue: _supplierDisplay.isEmpty ? null : _supplierDisplay,
        enabled: !_locked,
        focusNode: _supplierFocusNode,
        decoration: SakalFieldCard.bareDecoration,
        onSelected: _onSupplierSelected,
      ),
    );
    final currencyField = SakalFieldCard(
      label: 'Currency',
      required: true,
      editable: !_locked,
      child: DropdownButtonFormField<String>(
        // key: ValueKey(_currencyId) — this dropdown's value changes both
        // via its own onChanged AND externally (_onSupplierSelected
        // auto-picks the supplier's default currency); a FormField's
        // initialValue is only read once at first build, so without a
        // changing key the external path wouldn't visually update it —
        // same gotcha already caught and fixed twice this session for
        // SakalAutocomplete (Contra/Expense Voucher account pickers).
        key: ValueKey(_currencyId),
        initialValue: _currencyId,
        isExpanded: true, isDense: true, itemHeight: null,
        decoration: SakalFieldCard.bareDecoration,
        items: _currencies.map((c) => DropdownMenuItem(value: c['id'] as String, child: Text(c['currency_id'] as String))).toList(),
        onChanged: _locked
            ? null
            : (v) {
                final match = _currencies.firstWhere((c) => c['id'] == v, orElse: () => const {});
                if (match.isNotEmpty) _onCurrencySelected(match);
              },
      ),
    );
    final billNoField = SakalFieldCard(
      label: 'Bill No', required: true, editable: !_locked,
      child: TextFormField(controller: _billNoCtrl, enabled: !_locked, decoration: SakalFieldCard.bareDecoration),
    );
    final billDateField = InkWell(
      onTap: !_locked
          ? () async {
              final d = await showDatePicker(context: context, initialDate: _billDate ?? DateTime.now(), firstDate: DateTime(2020), lastDate: DateTime(2100));
              if (d != null) setState(() => _billDate = d);
            }
          : null,
      child: SakalFieldCard.readOnly(label: 'Bill Date', value: _billDate != null ? _displayDate(_billDate) : '—'),
    );
    final remarksField = SakalFieldCard(label: 'Remarks', editable: !_locked, child: TextFormField(controller: _remarksCtrl, enabled: !_locked, decoration: SakalFieldCard.bareDecoration));

    // Guard the dropdown's initialValue separately from _locationId itself —
    // a resumed voucher's already-saved location can fall outside the
    // CURRENT user's access grants (e.g. grants changed since, or a
    // different user opens the draft); showing it unselected here is safe
    // (never crashes, never silently mutates _locationId) even though the
    // underlying value is left untouched and still saves correctly.
    final locationInitial = _accessibleLocations.any((l) => l['id'] == _locationId) ? _locationId : null;
    final locationField = SakalFieldCard(
      label: 'Location',
      required: true,
      editable: !_locked,
      child: DropdownButtonFormField<String>(
        key: ValueKey(_locationId),
        initialValue: locationInitial,
        isExpanded: true,
        isDense: true,
        itemHeight: null,
        decoration: SakalFieldCard.bareDecoration,
        items: _accessibleLocations.map((l) => DropdownMenuItem(value: l['id'] as String, child: Text(l['location_name'] as String, overflow: TextOverflow.ellipsis))).toList(),
        onChanged: _locked ? null : (v) => setState(() => _locationId = v),
      ),
    );

    // Rate fields only appear once a cross-currency voucher currency is
    // picked — 0, 1, or 2 of them depending on how base/local/voucher
    // currencies relate, so this row is built dynamically and skipped
    // entirely when empty rather than reserving fixed slots for it.
    final rateFields = <Widget>[
      if (_currencyCode.isNotEmpty && _currencyCode != _baseCcy)
        SakalFieldCard(label: '1 $_currencyCode = ? $_baseCcy', editable: !_locked, numeric: true, child: SakalReciprocalRateField(controller: _baseRateCtrl, enabled: !_locked, onChanged: (_) => setState(() {}))),
      if (_currencyCode.isNotEmpty && _currencyCode != _localCcy && _localCcy != _baseCcy)
        SakalFieldCard(label: '1 $_currencyCode = ? $_localCcy', editable: !_locked, numeric: true, child: SakalReciprocalRateField(controller: _localRateCtrl, enabled: !_locked, onChanged: (_) => setState(() {}))),
    ];

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SakalFieldRow(isMobile: isMobile, children: [voucherNoField, voucherDateField, supplierField]),
      const SizedBox(height: 12),
      SakalFieldRow(isMobile: isMobile, children: [
        currencyField, billNoField, billDateField,
        if (_interLocationModel == 'INTER_ENTITY') locationField,
      ]),
      if (rateFields.isNotEmpty) ...[
        const SizedBox(height: 12),
        SakalFieldRow(isMobile: isMobile, children: rateFields),
      ],
      const SizedBox(height: 12),
      SakalFieldRow(isMobile: isMobile, children: [remarksField]),
    ]);
  }

  Widget _buildLinesSection() {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        const Expanded(child: Text('Expense Lines', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700))),
        Text(
          'Net Payable: ${AppNumberFormat.amount(_netPayable, 'INTERNATIONAL')} $_currencyCode',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _netPayable > 0 ? AppColors.positive : AppColors.negative),
        ),
      ]),
      const SizedBox(height: 8),
      for (var i = 0; i < _lines.length; i++) _buildLineCard(_lines[i], i),
      if (_totalAdd > 0 || _totalDeduct > 0)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            'Expense: ${AppNumberFormat.amount(_totalExpense, 'INTERNATIONAL')}'
            '${_totalAdd > 0 ? '  +  Tax: ${AppNumberFormat.amount(_totalAdd, 'INTERNATIONAL')}' : ''}'
            '${_totalDeduct > 0 ? '  −  Withholding: ${AppNumberFormat.amount(_totalDeduct, 'INTERNATIONAL')}' : ''}'
            '  =  Net: ${AppNumberFormat.amount(_netPayable, 'INTERNATIONAL')} (preview — confirmed at Approve)',
            style: const TextStyle(fontSize: 11, color: AppColors.textSecondary, fontStyle: FontStyle.italic),
          ),
        ),
    ]);
  }

  Widget _buildLineCard(_ExpenseLineRow row, int index) {
    final isMobile = Responsive.isMobile(context);
    final accountField = SakalFieldCard(
      label: 'Expense Account',
      required: true,
      editable: !_locked,
      child: FinanceAccountPicker(
        key: ValueKey(row.accountDisplay),
        accounts: _expenseAccounts,
        initialValue: row.accountDisplay.isEmpty ? null : row.accountDisplay,
        enabled: !_locked,
        focusNode: row.accountFocusNode,
        decoration: SakalFieldCard.bareDecoration,
        onSelected: (a) => _onLineAccountSelected(row, a),
      ),
    );

    final amountField = SakalFieldCard(
      label: 'Amount',
      required: true,
      editable: !_locked,
      numeric: true,
      child: TextFormField(
        controller: row.amountCtrl,
        focusNode: row.amountFocusNode,
        enabled: !_locked,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,4}'))],
        decoration: SakalFieldCard.bareDecoration,
        textAlign: TextAlign.right,
        onChanged: (_) => setState(() {}),
      ),
    );

    final taxGroupField = SakalFieldCard(
      label: 'Tax Group (optional)',
      editable: !_locked,
      child: Row(children: [
        Expanded(
          child: DropdownButtonFormField<String>(
            key: ValueKey(row.taxGroupId),
            initialValue: row.taxGroupId,
            isExpanded: true, isDense: true, itemHeight: null,
            decoration: SakalFieldCard.bareDecoration,
            items: [
              const DropdownMenuItem(value: null, child: Text('None')),
              ..._taxGroups.map((g) => DropdownMenuItem(value: g['id'] as String, child: Text('${g['group_code']}', overflow: TextOverflow.ellipsis))),
            ],
            onChanged: _locked
                ? null
                : (v) {
                    if (v == null) {
                      _clearLineTaxGroup(row);
                    } else {
                      final match = _taxGroups.firstWhere((g) => g['id'] == v, orElse: () => const {});
                      if (match.isNotEmpty) _onLineTaxGroupSelected(row, match);
                    }
                  },
          ),
        ),
      ]),
    );

    final remarksField = SakalFieldCard(
      label: 'Remarks',
      editable: !_locked,
      child: TextFormField(
        controller: row.remarksCtrl,
        enabled: !_locked,
        decoration: SakalFieldCard.bareDecoration,
        textInputAction: index < _lines.length - 1 ? TextInputAction.next : TextInputAction.done,
        onFieldSubmitted: (_) {
          if (index < _lines.length - 1) {
            _lines[index + 1].accountFocusNode.requestFocus();
          } else {
            row.addButtonFocusNode.requestFocus();
          }
        },
      ),
    );

    final actionButtons = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!_locked)
          IconButton(focusNode: row.addButtonFocusNode, icon: const Icon(Icons.add_circle_outline, size: 20, color: AppColors.primary), tooltip: 'Add line', onPressed: _addLine),
        if (!_locked && _lines.length > 1) IconButton(icon: const Icon(Icons.close, size: 18, color: AppColors.negative), tooltip: 'Remove line', onPressed: () => _removeLine(row)),
      ],
    );

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: const BorderSide(color: AppColors.border)),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: isMobile
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  accountField,
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(child: amountField),
                      const SizedBox(width: 8),
                      Expanded(child: taxGroupField),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(child: remarksField),
                      const SizedBox(width: 4),
                      actionButtons,
                    ],
                  ),
                ],
              )
            : Row(
                children: [
                  Expanded(flex: 4, child: accountField),
                  const SizedBox(width: 8),
                  SizedBox(width: 140, child: amountField),
                  const SizedBox(width: 8),
                  SizedBox(width: 180, child: taxGroupField),
                  const SizedBox(width: 8),
                  Expanded(flex: 3, child: remarksField),
                  const SizedBox(width: 4),
                  actionButtons,
                ],
              ),
      ),
    );
  }
}
