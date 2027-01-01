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
import '../../../../core/utils/responsive.dart';
import '../../../../core/utils/screen_permission_mixin.dart';
import '../../../../core/widgets/sakal_field_card.dart';
import '../../../../core/widgets/sakal_field_row.dart';
import '../../../../core/widgets/sakal_header_action_button.dart';
import '../../../../core/printing/print_engine.dart';
import '../../../../core/printing/print_template_provider.dart';
import '../../domain/contra_voucher_math.dart';
import '../../domain/repositories/finance_voucher_repository.dart';
import '../providers/finance_voucher_providers.dart';
import '../widgets/finance_account_picker.dart';
import '../widgets/finance_touch.dart';
import '../../../../core/widgets/mobile_document_picker.dart';
import '../../../../core/widgets/mobile_document_widgets.dart';
import '../../../../core/widgets/pending_sync_badge.dart';

part 'contra_voucher_touch.dart';

/// Contra Voucher — Cash↔Cash, Bank↔Bank, Cash→Bank (deposit),
/// Bank→Cash (withdrawal). A two-block From/To transfer, never a
/// JV-style free-form line grid — direction is always implicit
/// (FROM=CR, TO=DR), never a field the user picks. See
/// docs/screens/contra_voucher.md for the full design discussion
/// (Odoo's independently-editable From/To amounts + Zoho's optional
/// Transfer Charge, both adopted here).
class ContraVoucherEntryScreen extends ConsumerStatefulWidget {
  final String? editTransNo;
  final String? editTransDate;
  const ContraVoucherEntryScreen({super.key, this.editTransNo, this.editTransDate});

  @override
  ConsumerState<ContraVoucherEntryScreen> createState() => _ContraVoucherEntryScreenState();
}

class _ContraVoucherEntryScreenState extends ConsumerState<ContraVoucherEntryScreen>
    with ScreenPermissionMixin<ContraVoucherEntryScreen>, ScreenHeaderMixin<ContraVoucherEntryScreen> {
  @override
  String get screenName => RouteNames.contraVoucherList;

  @override
  void refreshScreenHeader() {
    if (mounted && ModalRoute.of(context)?.isCurrent != false) super.refreshScreenHeader();
  }

  @override
  ScreenHeaderInfo buildScreenHeader() {
    if (Responsive.isMobile(context)) {
      return ScreenHeaderInfo(
        title: _transNo == null ? 'New contra' : 'Contra',
        subtitle: _transNo == null ? 'Unsaved draft' : '${_isPosted ? 'Posted' : 'Draft'} · $_transNo',
        mobileBackgroundColor: pine,
      );
    }
    // Desktop-only consolidation into the TopBar (see PO/GRN/Sales Order
    // pilots).
    final showDesktopActions = !Responsive.isMobile(context);
    final canSaveNow = !_locked && (_isNew ? canAdd : canEdit);
    final showApproveNow = !_locked && canApprove && !_isNew;
    final showReverseNow = _locked && canApprove;
    final showCopyNow = !_locked && !_isNew;
    return ScreenHeaderInfo(
      title: _transNo ?? 'New Contra Voucher',
      subtitle: _flavorLabel,
      badgeText: _isPosted ? 'Posted' : 'Draft',
      badgeColor: _isPosted ? AppColors.positive : AppColors.secondary,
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

  FinanceVoucherRepository get _ds => ref.read(financeVoucherRepositoryProvider);

  String? _transNo;
  DateTime _transDate = DateTime.now();
  bool _isPosted = false;
  // Set only by _reverse() (client-side draft, see that method) so the
  // eventual Save carries this traceability tag through to
  // fn_save_finance_voucher's header JSONB — same key fn_reverse_voucher
  // itself used to set server-side. Cleared by _applyCopy().
  String? _reversalOfTransNo;
  String? _locationId;
  // Location picker only matters (and only renders) under INTER_ENTITY
  // accounting — see CLAUDE.md's "Inter-Location Model". Under SIMPLE
  // (the default) these stay at their defaults and nothing changes.
  String _interLocationModel = 'SIMPLE';
  List<Map<String, dynamic>> _accessibleLocations = const [];

  String _baseCcy = '';
  String _localCcy = '';
  List<Map<String, dynamic>> _allAccounts = [];

  // Only Cash/Bank accounts are pickable for FROM/TO — the mirror-image
  // exclusion of Journal Voucher's own picker, which excludes them.
  List<Map<String, dynamic>> get _cashBankAccounts =>
      _allAccounts.where((a) => (a['account_nature'] == 'Cash' || a['account_nature'] == 'Bank') && a['posting_allowed'] == true).toList();
  // The transfer-charge line needs a normal Expense/General account —
  // never Cash/Bank (that would just be a second, unrelated transfer).
  List<Map<String, dynamic>> get _chargeAccounts =>
      _allAccounts.where((a) => a['account_nature'] != 'Cash' && a['account_nature'] != 'Bank' && a['posting_allowed'] == true).toList();

  // ── FROM (money leaves — always CR) ──────────────────────────────────
  String? _fromAccountId;
  String _fromAccountDisplay = '';
  String _fromNature = '';
  String _fromCurrency = '';
  final _fromAmountCtrl = TextEditingController();
  final _baseRateCtrl = TextEditingController(text: '1');
  final _localRateCtrl = TextEditingController(text: '1');

  // ── TO (money arrives — always DR) ───────────────────────────────────
  String? _toAccountId;
  String _toAccountDisplay = '';
  String _toNature = '';
  String _toCurrency = '';
  final _toAmountCtrl = TextEditingController();
  double? _fromToRate; // system rate(Ccy_F -> Ccy_T) from the Exchange Rates master; null = none found
  bool _toAmountManuallyEdited = false;

  // Currency pairs the Exchange Rates master has no rate for on the voucher
  // date. A missing rate must block Save — silently falling back to 1 would
  // post e.g. 1 USD = 1 CDF.
  final Set<String> _missingRatePairs = {};

  // ── Exchange difference / transfer charge ────────────────────────────
  // The AMOUNT is never typed: it is always what's left between the From
  // amount and the To amount at the system rate (see _gap). Only the
  // account it is booked to is the user's choice.
  String? _chargeAccountId;
  String _chargeAccountDisplay = '';
  String _chargeAccountCurrency = '';
  double _chargePartyRateFetched = 1;
  bool _resolvingChargeDefault = false;
  bool _chargeDefaultTried = false;

  final _refNoCtrl = TextEditingController();
  DateTime? _refDate;
  final _remarksCtrl = TextEditingController();

  final _referenceNoFocusNode = FocusNode();
  final _refDateFocusNode = FocusNode();
  final _fromAccountFocusNode = FocusNode();
  final _fromAmountFocusNode = FocusNode();
  final _toAccountFocusNode = FocusNode();
  final _toAmountFocusNode = FocusNode();
  final _remarksFocusNode = FocusNode();

  bool _loading = true;
  String? _error;
  String? _actionError;
  bool _saving = false;
  bool _approving = false;
  final bool _reversing = false;
  bool _printing = false;

  String _preparedByName = '';
  String _approvedByName = '';

  bool get _isNew => _transNo == null;
  bool get _locked => _isPosted;

  // Phone-only state. _savedInput is the form as last saved: a changed
  // draft must be saved before Approve, which posts the server copy.
  bool _resolving = false;
  String? _notice;
  Timer? _noticeTimer;
  List<Object?>? _savedInput;

  double get _fromAmount => double.tryParse(_fromAmountCtrl.text) ?? 0;
  double get _toAmountEntered => double.tryParse(_toAmountCtrl.text) ?? 0;
  double get _baseRate => double.tryParse(_baseRateCtrl.text) ?? 1;
  double get _localRate => double.tryParse(_localRateCtrl.text) ?? 1;

  /// The To line's trans_amount, expressed back in the voucher's one
  /// trans_currency (Ccy_F) — NOT the same as _toAmountEntered whenever
  /// currencies differ. See docs/screens/contra_voucher.md Q2.
  double get _toTransAmount {
    if (_fromCurrency.isEmpty || _fromCurrency == _toCurrency) return _toAmountEntered;
    final r = _fromToRate;
    if (r == null || r == 0) return _fromAmount;
    return _toAmountEntered / r;
  }

  /// Positive = value was lost in transit (shortfall, DR charge line).
  /// Negative = a favorable variance (CR charge line). ~0 = no charge needed.
  double get _gap => _fromAmount - _toTransAmount;
  bool get _gapExists => _fromAccountId != null && _toAccountId != null && _fromAmount > 0 && _gap.abs() > 0.01;

  String? get _rateError => _missingRatePairs.isEmpty
      ? null
      : 'No exchange rate for ${_missingRatePairs.join(', ')} on ${_displayDate(_transDate)}. '
          'Add it under Finance → Exchange Rates, then Retry.';

  String get _differenceTitle {
    if (_fromCurrency == _toCurrency) return _gap > 0 ? 'Transfer Charge' : 'Excess Received';
    return _gap > 0 ? 'Exchange Loss / Transfer Charge' : 'Exchange Gain';
  }

  double get _chargePartyRate {
    if (_chargeAccountCurrency.isEmpty || _chargeAccountCurrency == _fromCurrency) return 1;
    if (_chargeAccountCurrency == _baseCcy) return _baseRate;
    if (_chargeAccountCurrency == _localCcy) return _localRate;
    return _chargePartyRateFetched;
  }

  String get _flavorLabel {
    if (_fromAccountId == null || _toAccountId == null) return 'Contra Voucher';
    final fromCash = _fromNature == 'Cash';
    final toCash = _toNature == 'Cash';
    if (fromCash && toCash) return 'Cash Transfer';
    if (!fromCash && !toCash) return 'Bank Transfer';
    if (fromCash && !toCash) return 'Deposit';
    return 'Withdrawal';
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _init();
      // Only auto-focus on a brand-new voucher — firing unconditionally
      // also grabbed focus while resuming an existing DRAFT, and since the
      // field's own key changes (key: ValueKey(accountDisplay)) once
      // _init() loads a non-empty From account, the newly-mounted,
      // now-focused FinanceAccountPicker opened its own options overlay
      // self-matching that same account — a real, user-visible "why did
      // the account picker just pop open on load" bug, caught by the
      // resume-flow test finding the account's display text rendered
      // twice (its own field value + the spurious overlay option).
      if (widget.editTransNo == null) _referenceNoFocusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _noticeTimer?.cancel();
    _fromAmountCtrl.dispose();
    _baseRateCtrl.dispose();
    _localRateCtrl.dispose();
    _toAmountCtrl.dispose();
    _refNoCtrl.dispose();
    _remarksCtrl.dispose();
    _referenceNoFocusNode.dispose();
    _refDateFocusNode.dispose();
    _fromAccountFocusNode.dispose();
    _fromAmountFocusNode.dispose();
    _toAccountFocusNode.dispose();
    _toAmountFocusNode.dispose();
    _remarksFocusNode.dispose();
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

      // Same fix as Expense/Journal Voucher's identical bug: a freshly-
      // created-then-saved-then-approved voucher (same screen instance)
      // has its trans_no in _transNo, not widget.editTransNo (immutable
      // constructor param) — re-reading only the latter silently skipped
      // this reload, so the post-approve status never reached the screen.
      final effectiveTransNo = widget.editTransNo ?? _transNo;
      final effectiveTransDate = widget.editTransNo != null ? widget.editTransDate : (_transNo != null ? _fmtDate(_transDate) : null);
      if (effectiveTransNo != null) {
        final header = await _ds.getHeader(clientId: session.clientId, companyId: session.companyId, transNo: effectiveTransNo, transDate: effectiveTransDate);
        if (header != null) {
          _transNo = header.transNo;
          _transDate = DateTime.parse(header.transDate);
          _isPosted = header.isPosted;
          _refNoCtrl.text = header.referenceNo;
          _refDate = header.referenceDate.isNotEmpty ? DateTime.tryParse(header.referenceDate) : null;
          _remarksCtrl.text = header.remarks;
          _locationId = header.locationId;

          final lines = await _ds.getLines(clientId: session.clientId, companyId: session.companyId, transNo: _transNo!, transDate: _fmtDate(_transDate));
          // Keyed by each line's own serial_no, not iteration order:
          // serial_no 1 = FROM, 2 = TO, 3 (if present) = the Transfer
          // Charge line — robust even in the rare "excess" case where the
          // charge line is itself CR.
          for (final l in lines) {
            final account = _allAccounts.firstWhere((a) => a['id'] == l.accountId, orElse: () => const {});
            final accCcy = (account['rim_currencies'] as Map<String, dynamic>?)?['currency_id'] as String? ?? '';
            if (l.serialNo == 1) {
              _fromAccountId = l.accountId;
              _fromAccountDisplay = account.isNotEmpty ? FinanceAccountPicker.displayString(account) : '';
              _fromNature = account['account_nature'] as String? ?? '';
              _fromCurrency = accCcy;
              _fromAmountCtrl.text = _fmtNum(l.transAmount);
              _baseRateCtrl.text = _fmtRate(l.baseRate);
              _localRateCtrl.text = _fmtRate(l.localRate);
            } else if (l.serialNo == 2) {
              _toAccountId = l.accountId;
              _toAccountDisplay = account.isNotEmpty ? FinanceAccountPicker.displayString(account) : '';
              _toNature = account['account_nature'] as String? ?? '';
              _toCurrency = accCcy;
              _toAmountCtrl.text = _fmtNum(l.partyAmount);
              _toAmountManuallyEdited = true;
              if (_fromCurrency != _toCurrency && l.transAmount > 0) {
                _fromToRate = l.partyAmount / l.transAmount;
              }
            } else {
              _chargeAccountId = l.accountId;
              _chargeAccountDisplay = account.isNotEmpty ? FinanceAccountPicker.displayString(account) : '';
              _chargeAccountCurrency = accCcy;
              _chargePartyRateFetched = l.partyRate;
            }
          }
          _preparedByName = header.createdByName;
          _approvedByName = header.postedByName;
        }
      }

      if (mounted) setState(() { _loading = false; _savedInput = _inputValues(); });
    } catch (e, st) {
      AppLogger.error('ContraVoucherLoad', e, st);
      if (mounted) {
        setState(() {
          _loading = false;
          _error = ErrorPresenter.format(e, action: 'load this voucher');
        });
      }
    }
  }

  // ── FROM / TO account selection ─────────────────────────────────────

  Future<void> _onFromSelected(Map<String, dynamic> account) async {
    setState(() {
      _fromAccountId = account['id'] as String?;
      _fromAccountDisplay = FinanceAccountPicker.displayString(account);
      _fromNature = account['account_nature'] as String? ?? '';
      _fromCurrency = (account['rim_currencies'] as Map<String, dynamic>?)?['currency_id'] as String? ?? '';
    });
    _chargeDefaultTried = false;
    await _refreshRates();
    _recomputeSuggestedToAmount();
    _syncDifferenceAccount();
    if (mounted) setState(() {});
    _fromAmountFocusNode.requestFocus();
  }

  /// Looks up one rate from the Exchange Rates master. Never defaults to 1:
  /// a missing rate is recorded in [_missingRatePairs] and blocks Save.
  Future<double?> _lookupRate(String from, String to) async {
    if (from == to) return 1;
    final session = ref.read(sessionProvider)!;
    final r = await _ds.fetchExchangeRate(companyId: session.companyId, locationId: _locationId!, fromCurrency: from, toCurrency: to, rateDate: _fmtDate(_transDate));
    if (r == null || r <= 0) {
      _missingRatePairs.add('$from → $to');
      return null;
    }
    return r;
  }

  /// Re-fetches every rate the voucher needs: From→Base and From→Local
  /// (silent — they only stamp base_amount/local_amount on the lines) and,
  /// once both accounts are picked, the From→To system rate the difference
  /// is measured against. Run on From/To pick, swap and voucher-date change.
  /// Pulled out of the account handlers so a date change or swap can refresh
  /// without faking up an account map — passing one with blank
  /// account_code/account_name into _onFromSelected once silently corrupted
  /// _fromAccountDisplay to "[] ".
  Future<void> _refreshRates() async {
    _missingRatePairs.clear();
    if (_locationId == null || _fromCurrency.isEmpty) return;
    final base = await _lookupRate(_fromCurrency, _baseCcy);
    if (base != null) _baseRateCtrl.text = _fmtRate(base);
    final local = await _lookupRate(_fromCurrency, _localCcy);
    if (local != null) _localRateCtrl.text = _fmtRate(local);
    if (_toAccountId != null && _toCurrency.isNotEmpty) {
      _fromToRate = await _lookupRate(_fromCurrency, _toCurrency);
    } else {
      _fromToRate = null;
    }
    if (mounted) setState(() {});
  }

  Future<void> _onToSelected(Map<String, dynamic> account) async {
    setState(() {
      _toAccountId = account['id'] as String?;
      _toAccountDisplay = FinanceAccountPicker.displayString(account);
      _toNature = account['account_nature'] as String? ?? '';
      _toCurrency = (account['rim_currencies'] as Map<String, dynamic>?)?['currency_id'] as String? ?? '';
      _toAmountManuallyEdited = false;
    });
    _chargeDefaultTried = false;
    await _refreshRates();
    _recomputeSuggestedToAmount();
    _syncDifferenceAccount();
    if (mounted) setState(() {});
    _toAmountFocusNode.requestFocus();
  }

  /// Pre-fills To Amount from From Amount x the fetched rate — a pure
  /// starting suggestion. Never overwrites a value the user already
  /// typed themselves (_toAmountManuallyEdited), matching Odoo's own
  /// "editable, not locked" idea this screen is built around.
  void _recomputeSuggestedToAmount() {
    if (_toAmountManuallyEdited || _fromAccountId == null || _toAccountId == null) return;
    if (_fromCurrency != _toCurrency && _fromToRate == null) return;
    final rate = _fromCurrency == _toCurrency ? 1.0 : _fromToRate!;
    _toAmountCtrl.text = _fmtNum(_fromAmount * rate);
  }

  void _onFromAmountChanged(String _) {
    _recomputeSuggestedToAmount();
    _syncDifferenceAccount();
    setState(() {});
  }

  void _onToAmountChanged(String _) {
    _toAmountManuallyEdited = true;
    _syncDifferenceAccount();
    setState(() {});
  }

  void _resetToSystemRate() {
    _toAmountManuallyEdited = false;
    _recomputeSuggestedToAmount();
    _syncDifferenceAccount();
    setState(() {});
  }

  Future<void> _onChargeSelected(Map<String, dynamic> account) async {
    final session = ref.read(sessionProvider)!;
    setState(() {
      _chargeAccountId = account['id'] as String?;
      _chargeAccountDisplay = FinanceAccountPicker.displayString(account);
      _chargeAccountCurrency = (account['rim_currencies'] as Map<String, dynamic>?)?['currency_id'] as String? ?? '';
    });
    if (_chargeAccountCurrency.isNotEmpty &&
        _chargeAccountCurrency != _fromCurrency &&
        _chargeAccountCurrency != _baseCcy &&
        _chargeAccountCurrency != _localCcy &&
        _locationId != null) {
      final r = await _ds.fetchExchangeRate(companyId: session.companyId, locationId: _locationId!, fromCurrency: _fromCurrency, toCurrency: _chargeAccountCurrency, rateDate: _fmtDate(_transDate));
      _chargePartyRateFetched = r ?? 1;
    }
    if (mounted) setState(() {});
  }

  /// Once a real exchange difference appears on a cross-currency transfer,
  /// pre-fills the account it is booked to with the company's Exchange
  /// Gain/Loss account. A same-currency difference is a plain fee (bank
  /// charge, courier, ...) with no sensible default — the user picks.
  void _syncDifferenceAccount() {
    if (_gapExists && _fromCurrency != _toCurrency && _chargeAccountId == null && !_chargeDefaultTried) {
      _chargeDefaultTried = true;
      unawaited(_resolveChargeAccountDefault());
    }
  }

  Future<void> _resolveChargeAccountDefault() async {
    if (_chargeAccountId != null || _resolvingChargeDefault) return; // never override a real pick
    _resolvingChargeDefault = true;
    final session = ref.read(sessionProvider)!;
    try {
      final id = await _ds.resolveCompanyAccountLink(clientId: session.clientId, companyId: session.companyId, linkKey: 'EXCHANGE_GAIN_LOSS_ACCOUNT');
      if (id == null || !mounted) return;
      final account = _allAccounts.firstWhere((a) => a['id'] == id, orElse: () => const {});
      if (account.isEmpty) return;
      setState(() {
        _chargeAccountId = id;
        _chargeAccountDisplay = FinanceAccountPicker.displayString(account);
        _chargeAccountCurrency = (account['rim_currencies'] as Map<String, dynamic>?)?['currency_id'] as String? ?? '';
      });
    } catch (_) {
      // No default configured — the user picks manually, same convention
      // as every other "callers must treat NULL as a hard requirement to
      // ask the user" account-link consumer in this app.
    } finally {
      _resolvingChargeDefault = false;
    }
  }

  Future<void> _swapFromTo() async {
    setState(() {
      final fId = _fromAccountId, fDisp = _fromAccountDisplay, fNat = _fromNature, fCcy = _fromCurrency;
      final fAmt = _fromAmountCtrl.text;
      _fromAccountId = _toAccountId; _fromAccountDisplay = _toAccountDisplay; _fromNature = _toNature; _fromCurrency = _toCurrency;
      _fromAmountCtrl.text = _toAmountCtrl.text;
      _toAccountId = fId; _toAccountDisplay = fDisp; _toNature = fNat; _toCurrency = fCcy;
      _toAmountCtrl.text = fAmt;
      _toAmountManuallyEdited = true;
    });
    await _refreshRates();
    _syncDifferenceAccount();
    if (mounted) setState(() {});
  }

  // ── Save / Approve / Copy / Reverse ─────────────────────────────────

  Future<bool> _saveDraft() async {
    if (_interLocationModel == 'INTER_ENTITY' && _locationId == null) {
      _showSnack('Select a location.', color: AppColors.negative);
      return false;
    }
    if (_fromAccountId == null || _toAccountId == null) {
      _showSnack('Pick both a From and a To account.', color: AppColors.negative);
      return false;
    }
    if (_fromAccountId == _toAccountId) {
      _showSnack('From and To must be different accounts.', color: AppColors.negative);
      return false;
    }
    if (_fromAmount <= 0 || _toAmountEntered <= 0) {
      _showSnack('Enter both amounts.', color: AppColors.negative);
      return false;
    }
    if (_rateError != null) {
      _showSnack(_rateError!, color: AppColors.negative);
      return false;
    }
    final needsCharge = _gapExists;
    if (needsCharge && _chargeAccountId == null) {
      _showSnack('The From and To amounts don\'t reconcile — pick an account for the $_differenceTitle to continue.', color: AppColors.negative);
      return false;
    }

    setState(() {
      _saving = true;
      _actionError = null;
    });
    final session = ref.read(sessionProvider)!;
    try {
      Map<String, dynamic> buildHeader() => {
            'client_id': session.clientId,
            'company_id': session.companyId,
            'location_id': _locationId,
            'trans_no': _transNo ?? '',
            'trans_date': _fmtDate(_transDate),
            'voucher_type_code': 'CTR',
            'is_on_account': true,
            'reference_no': _refNoCtrl.text.trim(),
            'reference_date': _refDate != null ? _fmtDate(_refDate!) : '',
            'remarks': _remarksCtrl.text.trim(),
            if (_reversalOfTransNo != null) 'reversal_of_trans_no': _reversalOfTransNo,
          };

      final lines = <Map<String, dynamic>>[
        {
          'serial_no': 1,
          'account_id': _fromAccountId,
          'trans_nature': 'CR',
          'trans_amount': _fromAmount,
          'trans_currency': _fromCurrency,
          'base_amount': _fromAmount * _baseRate,
          'base_rate': _baseRate,
          'local_amount': _fromAmount * _localRate,
          'local_rate': _localRate,
          'party_amount': _fromAmount,
          'party_currency': _fromCurrency,
          'party_rate': 1,
          'line_remarks': _flavorLabel,
        },
        {
          'serial_no': 2,
          'account_id': _toAccountId,
          'trans_nature': 'DR',
          'trans_amount': _toTransAmount,
          'trans_currency': _fromCurrency,
          'base_amount': _toTransAmount * _baseRate,
          'base_rate': _baseRate,
          'local_amount': _toTransAmount * _localRate,
          'local_rate': _localRate,
          'party_amount': _toAmountEntered,
          'party_currency': _toCurrency,
          'party_rate': _fromCurrency == _toCurrency ? 1 : (_fromToRate ?? 1),
          'line_remarks': _flavorLabel,
        },
      ];
      if (needsCharge) {
        final chargeAmt = _gap.abs();
        lines.add({
          'serial_no': 3,
          'account_id': _chargeAccountId,
          'trans_nature': _gap > 0 ? 'DR' : 'CR',
          'trans_amount': chargeAmt,
          'trans_currency': _fromCurrency,
          'base_amount': chargeAmt * _baseRate,
          'base_rate': _baseRate,
          'local_amount': chargeAmt * _localRate,
          'local_rate': _localRate,
          'party_amount': chargeAmt * _chargePartyRate,
          'party_currency': _chargeAccountCurrency.isEmpty ? _fromCurrency : _chargeAccountCurrency,
          'party_rate': _chargePartyRate,
          'line_remarks': _differenceTitle,
        });
      }

      if (session.offlineMode) {
        final localId = await ref.read(syncEngineProvider).queueDraft(
          documentType: 'FINANCE_VOUCHER',
          numberField: 'trans_no',
          endpoint: '/rpc/fn_save_finance_voucher',
          payload: {'p_header': buildHeader(), 'p_lines': lines, 'p_user_id': session.userId},
          cache: (id) => _ds.cacheVoucherLocally(effectiveTransNo: id, header: buildHeader(), lines: lines),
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

      final savedTransNo = await _ds.save(header: buildHeader(), lines: lines, userId: session.userId);
      await _ds.cacheVoucherLocally(effectiveTransNo: savedTransNo, header: buildHeader()..['trans_no'] = savedTransNo, lines: lines);

      if (mounted) {
        setState(() {
          _transNo = savedTransNo;
          _saving = false;
          _savedInput = _inputValues();
        });
        _showSnack('Contra Voucher $savedTransNo saved.', color: AppColors.positive);
      }
      return true;
    } catch (e, st) {
      AppLogger.error('ContraVoucherSave', e, st);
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
        title: const Text('Approve Contra Voucher'),
        content: const Text('Once approved, this voucher posts to the General Ledger and can no longer be edited. Continue?'),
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
      await _ds.post(clientId: session.clientId, companyId: session.companyId, locationId: _locationId!, transNo: _transNo!, transDate: _fmtDate(_transDate), postedBy: session.userId);
      if (mounted) {
        setState(() => _isPosted = true);
        _showSnack('Contra Voucher $_transNo approved.', color: AppColors.positive);
        await _init();
      }
    } catch (e, st) {
      AppLogger.error('ContraVoucherApprove', e, st);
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
      _isPosted = false;
      _reversalOfTransNo = null;
      _transDate = DateTime.now();
      _refNoCtrl.clear();
      _refDate = null;
    });
    _showSnack('Copied as a new unsaved draft — Save to assign a new voucher number.', color: AppColors.secondary);
  }

  // Client-side, mirroring _applyCopy() (no server round-trip until the
  // user hits Save/Approve) — replaces the old fn_reverse_voucher RPC call,
  // which flipped Dr/Cr AND posted the reversal atomically in one step, on
  // CURRENT_DATE, with zero chance to review or adjust the date first (real
  // bug reported live 2026-08-17, same fix applied across every voucher
  // screen using this pattern). Reusing _swapFromTo() — reversing a
  // transfer between two accounts genuinely IS swapping From/To, and that
  // method already correctly re-resolves base/local rates for the new From
  // currency. _reversalOfTransNo carries the traceability tag through to
  // buildHeader()'s payload once the user does Save.
  Future<void> _reverse() async {
    if (_transNo == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: Responsive.isMobile(context),
        title: const Text('Reverse Contra Voucher'),
        content: const Text(
            'Loads this voucher into a new unsaved draft with From/To swapped. Edit the date, amounts, or remarks as needed, then Save Draft / Approve whenever you\'re ready. Continue?'),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext, rootNavigator: true).pop(false), child: const Text('Cancel')),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: AppColors.negative), onPressed: () => Navigator.of(dialogContext, rootNavigator: true).pop(true), child: const Text('Reverse')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final originalTransNo = _transNo!;
    setState(() {
      _reversalOfTransNo = originalTransNo;
      _transNo = null;
      _isPosted = false;
      _transDate = DateTime.now();
      _refNoCtrl.clear();
      _refDate = null;
      _remarksCtrl.text = 'Reversal of $originalTransNo';
    });
    await _swapFromTo();
    if (mounted) _showSnack('Reversal loaded as a new unsaved draft, From/To swapped — edit as needed, then Save/Approve.', color: AppColors.secondary);
  }

  // ── Print ─────────────────────────────────────────────────────────────

  Map<String, dynamic> _buildPrintDocument(Map<String, dynamic> company) {
    final lines = <Map<String, dynamic>>[
      {'particulars': _fromAccountDisplay, 'amount': _fromAmount, 'party_amount': _fromAmount, 'remarks': 'From'},
      {'particulars': _toAccountDisplay, 'amount': _toTransAmount, 'party_amount': _toAmountEntered, 'remarks': 'To'},
    ];
    if (_gapExists && _chargeAccountId != null) {
      lines.add({'particulars': _chargeAccountDisplay, 'amount': _gap.abs(), 'party_amount': _gap.abs() * _chargePartyRate, 'remarks': _differenceTitle});
    }
    return {
      'company': company,
      'header': {
        'voucher_type_label': _flavorLabel,
        'voucher_no': _transNo ?? '',
        'trans_date': _displayDate(_transDate),
        'currency_line': _fromCurrency,
        'ref_no': _refNoCtrl.text,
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
      'lines': lines,
      'totals': {'total_display': AppNumberFormat.amount(_fromAmount, 'INTERNATIONAL')},
    };
  }

  Future<void> _print() async {
    if (_transNo == null) return;
    setState(() => _printing = true);
    try {
      final company = await ref.read(companyDetailsProvider.future) ?? <String, dynamic>{};
      final template = await ref.read(printTemplateProvider('VOUCHER').future);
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
      AppLogger.error('ContraVoucherPrint', e, st);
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

  String _fmtNum(double n) => n == 0 ? '' : (n.abs() < 1e9 ? _trimZeros(n) : n.toString());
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
    _transDate, _locationId, _refNoCtrl.text, _refDate, _remarksCtrl.text,
    _fromAccountId, _fromAmountCtrl.text, _toAccountId, _toAmountCtrl.text, _chargeAccountId,
  ];

  void _edit(VoidCallback update) => setState(update);

  Future<void> _whileResolving(Future<void> Function() work) async {
    if (_resolving) return;
    setState(() => _resolving = true);
    try {
      await work();
    } catch (e, st) {
      AppLogger.error('ContraVoucherTouch', e, st);
      if (mounted) _showSnack(ErrorPresenter.format(e, action: 'update this voucher'), color: AppColors.negative);
    } finally {
      if (mounted) setState(() => _resolving = false);
    }
  }

  Future<void> _pickRefDate() async {
    final d = await showDatePicker(context: context, initialDate: _refDate ?? DateTime.now(), firstDate: DateTime(2020), lastDate: DateTime(2100));
    if (d != null && mounted) setState(() => _refDate = d);
  }

  Future<void> _reviewTouch(_TouchContra view) async {
    if (_saving || _approving || _printing || _resolving) return;
    FocusScope.of(context).unfocus();
    for (final (label, ctrl) in [('paid', _fromAmountCtrl), ('received', _toAmountCtrl)]) {
      final text = ctrl.text.trim();
      if (text.isNotEmpty && (double.tryParse(text) == null || double.parse(text) < 0)) {
        _showSnack('Check the amount $label.', color: AppColors.negative);
        return;
      }
    }
    final online = ref.read(sessionProvider)?.offlineMode == false;
    final changed = !_isPosted && _transNo != null && !listEquals(_savedInput, _inputValues());
    final action = await drawer<_ContraAction>(context, 'Review contra',
        (_) => _ContraReview(view, changed: changed, online: online));
    if (action == null || !mounted || _saving || _approving || _printing) return;
    final canSaveNow = !_locked && (_isNew ? canAdd : canEdit);
    switch (action) {
      case _ContraAction.save:
        if (canSaveNow) await _saveDraft();
      case _ContraAction.approve:
        if (!canApprove || _locked || ref.read(sessionProvider)?.offlineMode != false) return;
        if (_isNew ? !canAdd : !listEquals(_savedInput, _inputValues())) return;
        await _approve();
      case _ContraAction.print:
        if (_transNo != null) await _print();
      case _ContraAction.copy:
        if (!_locked && !_isNew && canAdd) _applyCopy();
      case _ContraAction.reverse:
        if (_locked && canApprove) await _reverse();
    }
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(context: context, initialDate: _transDate, firstDate: DateTime(2020), lastDate: DateTime.now());
    if (d != null) {
      setState(() => _transDate = d);
      await _refreshRates();
      _recomputeSuggestedToAmount();
      _syncDifferenceAccount();
      if (mounted) setState(() {});
    }
  }

  // ── Build ─────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final isMobile = Responsive.isMobile(context);
    final canSave = !_locked && (_isNew ? canAdd : canEdit);
    final showCopy = !_locked && !_isNew;

    // Title/subtitle/status-badge/Print now live in the shared TopBar via
    // ScreenHeaderMixin — see CLAUDE.md's "Screen header" pattern. Copy/
    // Reverse/Save/Approve stay here as a slim body row (multi-button —
    // never moved into TopBar.actions).
    refreshScreenHeader();

    if (isMobile) {
      if (_loading) return const DocumentLoading();
      if (_error != null) return DocumentLoadProblem(_error!, _init);
      return _TouchContra(this,
          format: ref.read(sessionProvider)?.numberFormat ?? 'INTERNATIONAL',
          canSave: canSave, canApprove: canApprove, canCopy: showCopy && canAdd);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 16, 24, 40),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(_error!, style: const TextStyle(color: AppColors.negative))),
                    if (_actionError != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(_actionError!, style: const TextStyle(color: AppColors.negative))),
                    _buildHeaderMeta(isMobile),
                    const SizedBox(height: 16),
                    _buildTransferRow(isMobile),
                    _buildResetLink(),
                    _buildDifferenceSection(isMobile),
                    const SizedBox(height: 16),
                    _buildFooterFields(),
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

  Widget _buildHeaderMeta(bool isMobile) {
    final voucherNoField = SakalFieldCard.readOnly(label: 'Voucher No', value: _transNo ?? '—');
    final voucherDateField = SakalFieldCard.readOnly(label: 'Voucher Date', value: _displayDate(_transDate), onTap: !_locked ? _pickDate : null);
    final refNoField = SakalFieldCard(
      label: 'Reference No',
      editable: !_locked,
      child: TextFormField(
        controller: _refNoCtrl,
        focusNode: _referenceNoFocusNode,
        enabled: !_locked,
        decoration: SakalFieldCard.bareDecoration,
        textInputAction: TextInputAction.next,
        onFieldSubmitted: (_) => _refDateFocusNode.requestFocus(),
      ),
    );
    final refDateField = SakalFieldCard.readOnly(
      label: 'Reference Date',
      value: _refDate != null ? _displayDate(_refDate) : '—',
      focusNode: _refDateFocusNode,
      onTap: !_locked
          ? () async {
              final d = await showDatePicker(context: context, initialDate: _refDate ?? DateTime.now(), firstDate: DateTime(2020), lastDate: DateTime(2100));
              if (d != null) setState(() => _refDate = d);
              if (mounted && _fromAccountId == null) _fromAccountFocusNode.requestFocus();
            }
          : null,
    );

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
        initialValue: locationInitial,
        isExpanded: true,
        isDense: true,
        itemHeight: null,
        decoration: SakalFieldCard.bareDecoration,
        items: _accessibleLocations.map((l) => DropdownMenuItem(value: l['id'] as String, child: Text(l['location_name'] as String, overflow: TextOverflow.ellipsis))).toList(),
        onChanged: _locked ? null : (v) => setState(() => _locationId = v),
      ),
    );

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SakalFieldRow(isMobile: isMobile, children: [
        voucherNoField, voucherDateField,
        if (_interLocationModel == 'INTER_ENTITY') locationField,
      ]),
      const SizedBox(height: 12),
      SakalFieldRow(isMobile: isMobile, children: [refNoField, refDateField]),
      _buildRateStrip(isMobile),
    ]);
  }

  /// Read-only, informational: the system rate the difference is measured
  /// against (from the Exchange Rates master — never typed here), the rate
  /// the entered amounts actually imply, and how far apart they are.
  Widget _buildRateStrip(bool isMobile) {
    final bothPicked = _fromAccountId != null && _toAccountId != null;
    if (!bothPicked || _fromCurrency == _toCurrency) return const SizedBox.shrink();
    final err = _locked ? null : _rateError;
    if (err != null) {
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Text(err, style: const TextStyle(color: AppColors.negative, fontSize: 12)),
          TextButton(onPressed: _refreshRates, child: const Text('Retry')),
        ]),
      );
    }
    final rate = _fromToRate;
    if (rate == null) return const SizedBox.shrink();
    final disp = ContraMath.displayRate(fromCcy: _fromCurrency, toCcy: _toCurrency, rate: rate);
    final systemText = '1 ${disp.base} = ${AppNumberFormat.amount(disp.value, 'INTERNATIONAL')} ${disp.quote}';

    final hasAmounts = _fromAmount > 0 && _toAmountEntered > 0;
    String actualText = '—';
    double deviation = 0;
    if (hasAmounts) {
      final actual = ContraMath.actualRate(from: _fromAmount, to: _toAmountEntered);
      final shown = disp.base == _fromCurrency ? actual : 1 / actual;
      actualText = '1 ${disp.base} = ${AppNumberFormat.amount(shown, 'INTERNATIONAL')} ${disp.quote}';
      deviation = ContraMath.deviationPercent(from: _fromAmount, to: _toAmountEntered, rate: rate);
    }
    final warn = hasAmounts && deviation.abs() > 5;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SakalFieldRow(isMobile: isMobile, children: [
          SakalFieldCard.readOnly(label: 'Exchange Rate (system)', value: systemText),
          SakalFieldCard.readOnly(label: 'Actual Rate (from amounts)', value: actualText),
        ]),
        if (warn)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'The amounts differ from the system rate by ${deviation.abs().toStringAsFixed(1)}% — check for a typing mistake.',
              style: const TextStyle(color: AppColors.secondary, fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ),
      ]),
    );
  }

  Widget _buildTransferRow(bool isMobile) {
    final fromBlock = _buildAccountBlock(
      label: 'FROM', required: true,
      accounts: _cashBankAccounts,
      accountDisplay: _fromAccountDisplay,
      focusNode: _fromAccountFocusNode,
      onSelected: _onFromSelected,
      currency: _fromCurrency,
      amountLabel: 'Amount',
      amountCtrl: _fromAmountCtrl,
      amountFocusNode: _fromAmountFocusNode,
      onAmountChanged: _onFromAmountChanged,
      amountSubmitFocus: _toAccountFocusNode,
    );
    final toBlock = _buildAccountBlock(
      label: 'TO', required: true,
      accounts: _cashBankAccounts,
      accountDisplay: _toAccountDisplay,
      focusNode: _toAccountFocusNode,
      onSelected: _onToSelected,
      currency: _toCurrency,
      amountLabel: 'Amount Received',
      amountCtrl: _toAmountCtrl,
      amountFocusNode: _toAmountFocusNode,
      onAmountChanged: _onToAmountChanged,
      amountSubmitFocus: _remarksFocusNode,
    );

    if (isMobile) {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        fromBlock,
        Center(child: IconButton(onPressed: !_locked ? _swapFromTo : null, icon: const Icon(Icons.swap_vert), tooltip: 'Swap From/To', color: AppColors.primary)),
        toBlock,
      ]);
    }
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        Expanded(child: fromBlock),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: IconButton(onPressed: !_locked ? _swapFromTo : null, icon: const Icon(Icons.swap_horiz), tooltip: 'Swap From/To', color: AppColors.primary),
        ),
        Expanded(child: toBlock),
      ]),
    );
  }

  Widget _buildAccountBlock({
    required String label,
    required bool required,
    required List<Map<String, dynamic>> accounts,
    required String accountDisplay,
    required FocusNode focusNode,
    required ValueChanged<Map<String, dynamic>> onSelected,
    required String currency,
    required String amountLabel,
    required TextEditingController amountCtrl,
    required FocusNode amountFocusNode,
    required ValueChanged<String> onAmountChanged,
    required FocusNode amountSubmitFocus,
  }) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: const BorderSide(color: AppColors.border)),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.6, color: AppColors.textSecondary)),
          const SizedBox(height: 8),
          SakalFieldCard(
            label: 'Account',
            required: required,
            editable: !_locked,
            // key: ValueKey(accountDisplay) — SakalAutocomplete only reads
            // its initialValue once at first mount (documented gotcha);
            // without a changing key, a programmatic swap wouldn't visually
            // resync the field text. Same fix GRN's own picker already
            // uses (key: ValueKey(initialText)).
            child: FinanceAccountPicker(
              key: ValueKey(accountDisplay),
              accounts: accounts,
              initialValue: accountDisplay.isEmpty ? null : accountDisplay,
              enabled: !_locked,
              focusNode: focusNode,
              decoration: SakalFieldCard.bareDecoration,
              onSelected: onSelected,
            ),
          ),
          const SizedBox(height: 8),
          Row(children: [
            SizedBox(width: 90, child: SakalFieldCard.readOnly(label: 'Currency', value: currency.isEmpty ? '—' : currency)),
            const SizedBox(width: 8),
            Expanded(
              child: SakalFieldCard(
                label: amountLabel,
                editable: !_locked,
                numeric: true,
                child: TextFormField(
                  controller: amountCtrl,
                  focusNode: amountFocusNode,
                  enabled: !_locked,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,4}'))],
                  decoration: SakalFieldCard.bareDecoration,
                  textAlign: TextAlign.right,
                  onChanged: onAmountChanged,
                  textInputAction: TextInputAction.next,
                  onFieldSubmitted: (_) => amountSubmitFocus.requestFocus(),
                ),
              ),
            ),
          ]),
        ]),
      ),
    );
  }

  Widget _buildResetLink() {
    if (_locked || !_toAmountManuallyEdited || _fromAccountId == null || _toAccountId == null || _fromAmount <= 0) {
      return const SizedBox.shrink();
    }
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: _resetToSystemRate,
        icon: const Icon(Icons.restart_alt, size: 16),
        label: Text(_fromCurrency == _toCurrency ? 'Reset to From amount' : 'Reset to system rate'),
      ),
    );
  }

  String _differenceAmountText() {
    final gapFrom = _gap.abs();
    String f(double v) => AppNumberFormat.amount(v, 'INTERNATIONAL');
    if (_fromCurrency == _toCurrency) return '${f(gapFrom)} $_fromCurrency';
    final rate = _fromToRate ?? 0;
    final parts = <String>[
      '${f(ContraMath.gapInToCurrency(gapFrom, rate))} $_toCurrency',
      '${f(gapFrom)} $_fromCurrency',
    ];
    if (_baseCcy.isNotEmpty && _baseCcy != _fromCurrency && _baseCcy != _toCurrency) {
      parts.add('${f(gapFrom * _baseRate)} $_baseCcy');
    }
    return parts.join('  ·  ');
  }

  /// Shown only when the From and To amounts don't reconcile at the system
  /// rate. The amount is computed and read-only — typing one here used to be
  /// silently ignored at save; only the account it is booked to is editable.
  Widget _buildDifferenceSection(bool isMobile) {
    if (!_gapExists) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Card(
        elevation: 0,
        color: AppColors.background,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: const BorderSide(color: AppColors.border)),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(
              '$_differenceTitle  (${_gap > 0 ? 'Debit' : 'Credit'})',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 8),
            SakalFieldRow(isMobile: isMobile, children: [
              SakalFieldCard(
                label: 'Book to Account',
                required: true,
                editable: !_locked,
                child: FinanceAccountPicker(
                  key: ValueKey(_chargeAccountDisplay),
                  accounts: _chargeAccounts,
                  initialValue: _chargeAccountDisplay.isEmpty ? null : _chargeAccountDisplay,
                  enabled: !_locked,
                  decoration: SakalFieldCard.bareDecoration,
                  onSelected: _onChargeSelected,
                ),
              ),
              SakalFieldCard.readOnly(label: 'Amount', value: _differenceAmountText(), numeric: true),
            ]),
          ]),
        ),
      ),
    );
  }

  Widget _buildFooterFields() {
    return SakalFieldCard(
      label: 'Remarks',
      editable: !_locked,
      child: TextFormField(
        controller: _remarksCtrl,
        focusNode: _remarksFocusNode,
        enabled: !_locked,
        decoration: SakalFieldCard.bareDecoration,
        textInputAction: TextInputAction.done,
        onFieldSubmitted: (_) { if (!_saving) _saveDraft(); },
      ),
    );
  }
}
