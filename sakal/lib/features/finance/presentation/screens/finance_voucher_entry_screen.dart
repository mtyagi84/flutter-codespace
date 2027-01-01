import 'dart:async';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/errors/error_presenter.dart';
import '../../../../core/providers/session_provider.dart';
import '../../../../core/sync/sync_engine.dart';
import '../../../../core/utils/app_logger.dart';
import '../../../../core/utils/deferred_row_disposal.dart';
import '../../data/models/finance_voucher_model.dart';
import '../../../../core/layout/screen_header.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/theme_presets.dart';
import '../../../../core/utils/app_number_format.dart';
import '../../../../core/utils/voucher_logic.dart';
import '../../../../core/models/menu_models.dart';
import '../../../../core/providers/master_cache_providers.dart'
    show accountsProvider, baseCurrencyProvider, localCurrencyProvider,
         paymentModesProvider, companyDetailsProvider,
         interLocationModelProvider, userAccessibleLocationsProvider;
import '../../../../core/printing/print_engine.dart';
import '../../../../core/printing/print_template_provider.dart';
import '../../../../core/router/route_names.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../core/widgets/mobile_document_picker.dart';
import '../../../../core/widgets/mobile_document_widgets.dart';
import '../../../../core/widgets/offline_banner.dart';
import '../../../../core/widgets/pending_sync_badge.dart';
import '../../../../core/widgets/sakal_autocomplete.dart';
import '../../../../core/widgets/sakal_field_card.dart';
import '../../../../core/widgets/sakal_field_row.dart';
import '../../../../core/widgets/sakal_header_action_button.dart';
import '../../../../core/widgets/sakal_line_item_card.dart';
import '../providers/finance_voucher_providers.dart';
import '../widgets/finance_touch.dart';

part 'finance_voucher_touch.dart';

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

// ── Data models ───────────────────────────────────────────────────────────────

class _BillRow implements DisposableRow {
  final String  transNo;
  final String  transDate;
  final String  invBillNo;
  final String? invBillDate;
  final double  billAmount;
  final double  settledAmount;
  final double  balanceAmount;
  final String  partyCurrency;
  final TextEditingController payTransCtrl;

  _BillRow({
    required this.transNo,
    required this.transDate,
    required this.invBillNo,
    this.invBillDate,
    required this.billAmount,
    required this.settledAmount,
    required this.balanceAmount,
    required this.partyCurrency,
    double initialPay = 0,
  }) : payTransCtrl = TextEditingController(
           text: initialPay > 0 ? initialPay.toStringAsFixed(2) : '');

  double get payTrans => double.tryParse(payTransCtrl.text) ?? 0;
  @override
  void dispose() => payTransCtrl.dispose();
}

class _AccountLine implements DisposableRow {
  String? accountId;
  String? accountName;
  String  accountCurrency; // ledger currency of this account
  double  partyRate;       // fn_get_rate(trans → accountCurrency)
  final TextEditingController amountCtrl;
  final TextEditingController remarksCtrl;

  _AccountLine({
    this.accountId,
    this.accountName,
    this.accountCurrency = '',
    this.partyRate       = 1.0,
    String amount  = '',
    String remarks = '',
  })  : amountCtrl  = TextEditingController(text: amount),
        remarksCtrl = TextEditingController(text: remarks);

  double get amount => double.tryParse(amountCtrl.text) ?? 0;
  @override
  void dispose() { amountCtrl.dispose(); remarksCtrl.dispose(); }
}

// ── Screen ────────────────────────────────────────────────────────────────────

class FinanceVoucherEntryScreen extends ConsumerStatefulWidget {
  final String? initialVoucherType;
  final String? editTransNo;
  final String? editTransDate;

  const FinanceVoucherEntryScreen({
    super.key,
    this.initialVoucherType,
    this.editTransNo,
    this.editTransDate,
  });

  @override
  ConsumerState<FinanceVoucherEntryScreen> createState() =>
      _FinanceVoucherEntryScreenState();
}

class _FinanceVoucherEntryScreenState
    extends ConsumerState<FinanceVoucherEntryScreen>
    with ScreenHeaderMixin<FinanceVoucherEntryScreen>, DeferredRowDisposal<FinanceVoucherEntryScreen> {
  @override
  ScreenHeaderInfo buildScreenHeader() {
    String title;
    if (_voucherNo != null) {
      title = '${_typeLabels[_voucherType] ?? 'Voucher'}  ·  $_voucherNo';
    } else if (_voucherType != null) {
      title = 'New ${_typeLabels[_voucherType] ?? 'Voucher'}';
    } else {
      title = 'New Finance Voucher';
    }
    if (Responsive.isMobile(context)) {
      final type = _typeLabels[_voucherType]?.replaceFirst(' Voucher', '') ?? 'voucher';
      return ScreenHeaderInfo(
        title: _voucherNo == null ? 'New $type' : type,
        subtitle: _voucherNo == null ? 'Unsaved draft' : '${_isPosted ? 'Posted' : 'Draft'} · $_voucherNo',
        mobileBackgroundColor: pine,
      );
    }
    final isOffline = ref.watch(sessionProvider)?.offlineMode ?? false;
    final menus = ref.watch(menuProvider);
    final feature = _findFeature(menus, RouteNames.voucherList);
    final canSaveNow = feature != null && !_isPosted && (_voucherNo == null ? feature.addAllowed : feature.editAllowed);
    final canApproveNow = feature != null && !_isPosted && !isOffline && feature.approveAllowed;
    final showCopyNow = _voucherNo != null && _isOnAccount;
    return ScreenHeaderInfo(
      title: title,
      subtitle: _isPosted ? null : (_voucherNo != null ? 'Draft' : 'Unsaved draft'),
      badgeText: _isPosted ? 'POSTED — read only' : null,
      badgeColor: _isPosted ? AppColors.positive : null,
      trailingBadge: (!_isPosted && _voucherNo != null)
          ? PendingSyncBadge(documentType: 'FINANCE_VOUCHER', documentId: _voucherNo!)
          : null,
      actions: [
        if (showCopyNow)
          SakalHeaderActionButton(label: 'Copy', icon: Icons.copy_outlined, kind: SakalActionKind.neutral, onPressed: _applyCopy),
        if (canSaveNow)
          SakalHeaderActionButton(label: 'Save Draft', icon: Icons.save_outlined, kind: SakalActionKind.save, loading: _saving, onPressed: (_saving || _posting) ? null : _saveDraft),
        if (canApproveNow)
          SakalHeaderActionButton(label: 'Post Voucher', icon: Icons.check_circle_outline, kind: SakalActionKind.save, loading: _posting, onPressed: (_saving || _posting) ? null : _postVoucher),
        if (_voucherNo != null)
          SakalHeaderActionButton(label: 'Print', icon: Icons.print_outlined, kind: SakalActionKind.neutral, loading: _printing, onPressed: _printing ? null : _printVoucher),
      ],
    );
  }

  // ── Header ────────────────────────────────────────────────────────────────
  String?   _voucherType;
  String?   _voucherNo;
  DateTime  _transDate  = DateTime.now();
  bool      _isOnAccount = false;
  bool      _isPosted    = false;
  // Defaults from session.locationId (see _init()); every existing
  // session.locationId call site in this file is replaced with _locationId
  // so a picked location — not just the session default — actually flows
  // into exchange-rate lookups, pending-bills, save, and post.
  String?   _locationId;
  // Location picker only matters (and only renders) under INTER_ENTITY
  // accounting — see CLAUDE.md's "Inter-Location Model". Under SIMPLE
  // (the default) these stay at their defaults and nothing changes.
  String    _interLocationModel = 'SIMPLE';
  List<Map<String, dynamic>> _accessibleLocations = const [];

  // ── Cash / Bank (header level) ────────────────────────────────────────────
  String?   _cashBankId;
  String    _transCurrency = '';
  final     _rateCtrl = TextEditingController(text: '1');
  final     _rateFocusNode = FocusNode();
  double get _rate => double.tryParse(_rateCtrl.text) ?? 1.0;
  // Tracks the last confirmed display rate so proportional scaling is correct
  // when the user manually overrides the header rate.
  double    _confirmedDisplayRate = 1.0;

  // ── Payment details ───────────────────────────────────────────────────────
  String?   _paymentMode;
  final     _refNoCtrl    = TextEditingController();
  DateTime? _refDate;
  final     _remarksCtrl  = TextEditingController();
  final     _chequeNoCtrl = TextEditingController();
  DateTime? _chequeDate;

  // ── Against Bill ──────────────────────────────────────────────────────────
  String?   _partyId;
  String?   _partyName;
  String    _partyNature   = '';   // 'Customer' or 'Supplier'
  String    _partyCurrency = '';
  double    _partyRate     = 1.0;
  List<_BillRow> _bills        = [];
  bool           _loadingBills = false;

  // ── On Account ────────────────────────────────────────────────────────────
  List<_AccountLine> _accountLines = [_AccountLine()];

  // ── Master data ───────────────────────────────────────────────────────────
  List<Map<String, dynamic>> _cashAccounts  = [];
  List<Map<String, dynamic>> _bankAccounts  = [];
  List<Map<String, dynamic>> _partyAccounts = [];
  List<Map<String, dynamic>> _otherAccounts = [];
  List<Map<String, dynamic>> _paymentModes  = [];
  String _baseCurrency  = '';
  String _localCurrency = '';
  double _localRate     = 1.0;

  // ── Audit names (for print) ───────────────────────────────────────────────
  String  _preparedBy   = '';
  String  _authorisedBy = '';

  // ── UI state ──────────────────────────────────────────────────────────────
  bool    _loading     = true;
  String? _error;
  bool    _saving      = false;
  bool    _posting     = false;
  bool    _printing    = false;
  List<Object?>? _savedInput;
  String? _billError;
  int _billRequest = 0;
  bool _fetchingRates = false;
  Timer? _noticeTimer;
  String? _notice;

  final _billSearch = TextEditingController();
  String get _billQuery => _billSearch.text.trim().toLowerCase();
  String? _actionError;

  static const _supportedTypes = ['CRV', 'BRV', 'CPV', 'BPV'];
  static const _typeLabels = {
    'CRV': 'Cash Receipt Voucher',
    'BRV': 'Bank Receipt Voucher',
    'CPV': 'Cash Payment Voucher',
    'BPV': 'Bank Payment Voucher',
  };

  @override
  void initState() {
    super.initState();
    _rateFocusNode.addListener(() {
      if (!_rateFocusNode.hasFocus) _onRateConfirmed();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  @override
  void dispose() {
    _noticeTimer?.cancel();
    _billSearch.dispose();
    _rateCtrl.dispose();
    _rateFocusNode.dispose();
    _refNoCtrl.dispose();
    _remarksCtrl.dispose();
    _chequeNoCtrl.dispose();
    for (final b in _bills) { b.dispose(); }
    for (final l in _accountLines) { l.dispose(); }
    disposeDeferredRows();
    super.dispose();
  }

  // ── Init ──────────────────────────────────────────────────────────────────

  Future<void> _init() async {
    setState(() { _loading = true; _error = null; });
    final session = ref.read(sessionProvider)!;
    try {
      _locationId = session.locationId;
      _interLocationModel = await ref.read(interLocationModelProvider.future);
      if (_interLocationModel == 'INTER_ENTITY') {
        _accessibleLocations = await ref.read(userAccessibleLocationsProvider.future);
      }
      // accountsProvider handles the offline/online branch (and offline
      // caching) centrally now — see core/providers/master_cache_providers.dart.
      final accounts = await ref.read(accountsProvider.future);
      List<Map<String, dynamic>> modes;
      String base;
      String local;

      if (session.offlineMode) {
        // Payment modes and currencies aren't needed offline — vouchers stay
        // PENDING until synced, so there's nothing to pick a mode/rate for yet.
        modes = [];
        base  = '';
        local = '';
      } else {
        final futures = await Future.wait<dynamic>([
          ref.read(paymentModesProvider.future),
          ref.read(baseCurrencyProvider.future),
          ref.read(localCurrencyProvider.future),
        ]);
        modes = futures[0] as List<Map<String, dynamic>>;
        base  = futures[1] as String;
        local = futures[2] as String;
      }

      if (!mounted) return;

      setState(() {
        _baseCurrency  = base;
        _localCurrency = local;
        _cashAccounts  = accounts.where((a) => a['account_nature'] == 'Cash' && a['posting_allowed'] == true).toList();
        _bankAccounts  = accounts.where((a) => a['account_nature'] == 'Bank' && a['posting_allowed'] == true).toList();
        _partyAccounts = accounts.where((a) {
          final n = a['account_nature'] as String?;
          return (n == 'Customer' || n == 'Supplier') && a['posting_allowed'] == true;
        }).toList();
        _otherAccounts = accounts.where((a) {
          final n = a['account_nature'] as String?;
          return n != 'Cash' && n != 'Bank' && a['posting_allowed'] == true;
        }).toList();
        _paymentModes  = modes;
      });

      if (widget.editTransNo != null) {
        await _loadExisting(widget.editTransNo!, widget.editTransDate);
      } else {
        if (widget.initialVoucherType != null) {
          _applyVoucherType(widget.initialVoucherType!);
        }
        setState(() => _loading = false);
      }
    } catch (e, st) {
      AppLogger.error('FinanceVoucherLoad', e, st);
      if (mounted) {
        setState(() {
          _loading = false;
          _error   = ErrorPresenter.format(e, action: 'load this data');
        });
      }
    }
  }

  // ── Apply voucher type ─────────────────────────────────────────────────────

  void _applyVoucherType(String type) {
    _billSearch.clear();
    // Deferred disposal — a row's FocusNode/controller may still be attached
    // to a widget in the current frame; never dispose it synchronously right
    // before the setState below replaces _bills/_accountLines wholesale.
    for (final b in _bills) { deferRowDisposal(b); }
    for (final l in _accountLines) { deferRowDisposal(l); }
    setState(() {
      _billRequest++;
      _billError = null;
      _loadingBills = false;
      _voucherType   = type;
      _cashBankId             = null;
      _transCurrency          = '';
      _rateCtrl.text          = '1';
      _confirmedDisplayRate   = 1.0;
      _localRate              = 1.0;
      _paymentMode            = isCashVoucher(type) ? 'CASH' : null;
      _isOnAccount   = false;
      _partyId       = null;
      _partyName     = null;
      _partyNature   = '';
      _partyCurrency = '';
      _partyRate     = 1.0;
      _bills         = [];
      _accountLines  = [_AccountLine()];
    });
  }

  // ── Load existing voucher ─────────────────────────────────────────────────

  Future<void> _loadExisting(String voucherNo, [String? transDate]) async {
    final session  = ref.read(sessionProvider)!;
    final repo     = ref.read(financeVoucherRepositoryProvider);
    try {
      // Sequential: get header first to obtain trans_date, then fetch lines
      // by the composite key (trans_no, trans_date) — trans_no alone is not
      // unique after period resets (migration 021).
      final header = await repo.getHeader(
        clientId:  session.clientId,
        companyId: session.companyId,
        transNo:   voucherNo,
        transDate: transDate,
      );
      if (!mounted) return;
      if (header == null) {
        setState(() {
          _loading = false;
          _error = 'This voucher could not be found.';
        });
        return;
      }
      // Defense-in-depth: this screen only knows how to render CRV/BRV/CPV/
      // BPV (see _supportedTypes) — a JV/CTR/EXV row should never reach here
      // (the list screen's own query is the real fix, see
      // finance_voucher_remote_ds.dart), but if one ever does, fail with a
      // clear message instead of crashing the Voucher Type dropdown's
      // "exactly one matching item" assertion.
      if (!_supportedTypes.contains(header.voucherTypeCode)) {
        setState(() {
          _loading = false;
          _error = 'This document (${header.voucherTypeCode} ${header.transNo}) is not a Payment/Receipt '
              'Voucher — open it from the correct screen (Journal Entry / Contra Voucher / Expense Voucher) instead.';
        });
        return;
      }
      final lineObjs = await repo.getLines(
        clientId:  session.clientId,
        companyId: session.companyId,
        transNo:   voucherNo,
        transDate: header.transDate,
      );
      if (!mounted) return;
      _billError = null;
      _billSearch.clear();

      final vt   = header.voucherTypeCode;
      final isOA = header.isOnAccount;

      // Line 1 = cash / bank entry
      final line1           = lineObjs.isNotEmpty ? lineObjs.first : null;
      final transCurrency   = line1?.transCurrency ?? _baseCurrency;
      final cashBankId      = line1?.accountId.isEmpty == true ? null : line1?.accountId;
      final storedBaseRate  = line1?.baseRate ?? 1.0;
      final restoredLocalRate = line1?.localRate ?? 1.0;
      // Display rate "1 base = X trans" = 1 / storedBaseRate (when trans ≠ base)
      final displayRate = (storedBaseRate > 0 && transCurrency != _baseCurrency)
          ? 1.0 / storedBaseRate
          : 1.0;

      final restObjs = lineObjs.length > 1 ? lineObjs.sublist(1) : <FinanceVoucherLine>[];

      void applyHeader() {
        _voucherType       = vt;
        _voucherNo         = voucherNo;
        _transDate         = DateTime.parse(header.transDate);
        _isPosted          = header.isPosted;
        _paymentMode       = header.paymentModeCode.isEmpty ? null : header.paymentModeCode;
        _refNoCtrl.text    = header.referenceNo;
        _chequeNoCtrl.text = header.chequeNo;
        _remarksCtrl.text  = header.remarks;
        if (header.referenceDate.isNotEmpty) {
          _refDate = DateTime.tryParse(header.referenceDate);
        }
        if (header.chequeDate.isNotEmpty) {
          _chequeDate = DateTime.tryParse(header.chequeDate);
        }
        _locationId           = header.locationId;
        _cashBankId           = cashBankId;
        _transCurrency        = transCurrency;
        _rateCtrl.text        = _fmtRate(displayRate);
        _confirmedDisplayRate = displayRate;
        _localRate            = restoredLocalRate;
        _isOnAccount          = isOA;
        _preparedBy           = header.createdByName;
        _authorisedBy         = header.postedByName;
        _loading              = false;
      }

      if (!isOA) {
        // Against Bill — restore party + bills
        final firstParty = restObjs.isNotEmpty ? restObjs.first : null;
        final partyId    = firstParty?.accountId.isEmpty == true ? null : firstParty?.accountId;
        final partyCurr  = firstParty?.partyCurrency ?? _baseCurrency;
        final partyRate  = firstParty?.partyRate ?? 1.0;
        final partyAcc   = partyId != null
            ? _partyAccounts.where((a) => a['id'] == partyId).firstOrNull
            : null;

        final savedPaid = <String, double>{};
        for (final row in restObjs) {
          if (row.invBillNo.isNotEmpty && row.transAmount > 0) {
            savedPaid[row.invBillNo] = row.transAmount;
          }
        }

        setState(() {
          applyHeader();
          _partyId       = partyId;
          _partyName     = partyAcc?['account_name'] as String?;
          _partyNature   = partyAcc?['account_nature'] as String? ?? '';
          _partyCurrency = partyCurr;
          _partyRate     = partyRate;
        });

        if (header.isPosted && Responsive.isMobile(context)) {
          // A settled bill can disappear from today's pending lookup. The
          // immutable voucher lines are the source for history and printing.
          _bills = [for (final l in restObjs) _BillRow(
            transNo: voucherNo, transDate: header.transDate,
            invBillNo: l.invBillNo, invBillDate: l.invBillDate,
            billAmount: 0, settledAmount: 0, balanceAmount: 0, partyCurrency: l.partyCurrency,
          )..payTransCtrl.text = l.transAmount.toString()];
        } else if (partyId != null) {
          await _loadPendingBills(savedPaid: savedPaid);
        }
      } else {
        // On Account — restore account lines
        for (final l in _accountLines) { deferRowDisposal(l); }
        final loaded = restObjs.map((row) {
          final accId = row.accountId.isEmpty ? null : row.accountId;
          final acc   = _otherAccounts.where((a) => a['id'] == accId).firstOrNull;
          return _AccountLine(
            accountId:       accId,
            accountName:     acc?['account_name'] as String?,
            accountCurrency: acc != null ? _extractCurrency(acc) : '',
            partyRate:       row.partyRate,
            amount:          row.transAmount.toString(),
            remarks:         row.lineRemarks,
          );
        }).toList();

        setState(() {
          applyHeader();
          _accountLines = loaded.isNotEmpty ? loaded : [_AccountLine()];
        });
      }
      if (mounted) _savedInput = _inputValues();
    } catch (e, st) {
      AppLogger.error('FinanceVoucherLoadExisting', e, st);
      if (mounted) {
        setState(() {
          _loading = false;
          _error   = ErrorPresenter.format(e, action: 'load this voucher');
        });
      }
    }
  }

  // ── Copy voucher ─────────────────────────────────────────────────────────

  void _applyCopy() {
    setState(() {
      _voucherNo    = null;           // becomes a new unsaved draft
      _transDate    = DateTime.now(); // default to today
      _isPosted     = false;
      _refNoCtrl.clear();
      _refDate      = null;
      _chequeNoCtrl.clear();
      _chequeDate   = null;
      // _accountLines, cash/bank, type, currency, rate, remarks: kept as-is
    });
    _showSnack('Copied — edit as needed and save as a new draft.',
        color: AppColors.secondary);
  }

  // ── Print voucher ─────────────────────────────────────────────────────────

  // Voucher On Account and Against Bill rows are normalized into one common
  // {particulars, amount, party_amount, remarks} shape here — see
  // lib/core/printing/default_templates/voucher_default_template.dart for
  // why (v1 simplification; a richer dual-mode layout can be built once the
  // template designer exists).
  static const _voucherTypeLabels = {
    'CRV': 'CASH RECEIPT VOUCHER',
    'BRV': 'BANK RECEIPT VOUCHER',
    'CPV': 'CASH PAYMENT VOUCHER',
    'BPV': 'BANK PAYMENT VOUCHER',
  };

  Map<String, dynamic> _buildPrintDocument(Map<String, dynamic> company) {
    final tc = _transCurrency.isEmpty ? _baseCurrency : _transCurrency;

    final cashAcc = _cashBankList.where((a) => a['id'] == _cashBankId).firstOrNull;
    final cashBankDisplay = cashAcc != null
        ? '[${cashAcc['account_code']}] ${cashAcc['account_name']}' : '';

    final modeEntry = _paymentModes.where((m) => m['payment_mode_code'] == _paymentMode).firstOrNull;
    final modeName  = modeEntry?['payment_mode_name'] as String? ?? _paymentMode ?? '';

    final showRate = _transCurrency.isNotEmpty && _transCurrency != _baseCurrency;

    final List<Map<String, dynamic>> rows;
    if (_isOnAccount) {
      rows = _accountLines.where((l) => l.accountId != null && l.amount > 0).map((l) {
        final lineCurr = l.accountCurrency.isEmpty ? _baseCurrency : l.accountCurrency;
        final partyAmt = l.amount * l.partyRate;
        return {
          'particulars':  l.accountName ?? '',
          'amount':       l.amount,
          // Same fix as the on-screen Party Amt field (2026-09-13): never
          // gate this behind a cross-currency check -- partyAmt is always a
          // valid converted value (rate=1.0 when currencies match), and the
          // "Against Bill" branch just below never gated this either.
          'party_amount': partyAmt > 0 ? '${partyAmt.toStringAsFixed(2)} $lineCurr' : '—',
          'remarks':      l.remarksCtrl.text,
        };
      }).toList();
    } else {
      rows = _bills.where((b) => b.payTrans > 0).map((b) {
        final dateStr = (b.invBillDate ?? '').length >= 10
            ? b.invBillDate!.substring(0, 10) : (b.invBillDate ?? '');
        return {
          'particulars':  '${b.invBillNo} ($dateStr)',
          'amount':       b.payTrans,
          'party_amount': '${(b.payTrans * _partyRate).toStringAsFixed(2)} ${b.partyCurrency}',
          'remarks':      _isPosted && Responsive.isMobile(context) ? '' : 'Balance: ${b.balanceAmount.toStringAsFixed(2)}',
        };
      }).toList();
    }

    return {
      'company': company,
      'header': {
        'voucher_type_label': _voucherTypeLabels[_voucherType] ?? _voucherType ?? '',
        'voucher_no':         _voucherNo ?? '',
        'trans_date':         _displayDate(_transDate),
        'cash_bank_account':  cashBankDisplay,
        'payment_mode':       modeName,
        'ref_no':             _refNoCtrl.text,
        'currency_line':      showRate
            ? 'Currency: $tc (1 $_baseCurrency = ${_fmtRate(_confirmedDisplayRate)} $tc)' : '',
        'remarks':            _remarksCtrl.text,
        // Against Bill only — shown via a showWhen condition in the
        // template, same as the old builder's "Party: X" line above the
        // bill table.
        'is_on_account_str':  _isOnAccount.toString(),
        'party_name':         _partyName ?? '',
      },
      'lines': rows,
      'totals': {'total_display': '${_totalTransAmount.toStringAsFixed(2)} $tc'},
      'signatures': {'prepared_by': _preparedBy, 'authorised_by': _authorisedBy},
    };
  }

  Future<void> _printVoucher() async {
    if (_voucherNo == null || _voucherType == null) return;
    setState(() => _printing = true);
    try {
      final company  = await ref.read(companyDetailsProvider.future) ?? <String, dynamic>{};
      final template = await ref.read(printTemplateProvider('VOUCHER').future);
      if (!mounted) return;
      final document = _buildPrintDocument(company);
      final session = ref.read(sessionProvider);
      await PrintEngine.printDocument(
          template: template,
          document: document,
          filename: '$_voucherType-$_voucherNo.pdf',
          printedByName: session?.fullName,
          printedOn: DateTime.now());
    } catch (e, st) {
      AppLogger.error('FinanceVoucherPrint', e, st);
      if (mounted) _showSnack(ErrorPresenter.format(e, action: 'print this voucher'), color: AppColors.negative);
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  // ── Header rate confirmed — cascade proportionally to all line party rates ─

  void _onRateConfirmed() {
    if (!mounted) return;
    final newRate = _rate;
    final tc = _transCurrency.isEmpty ? _baseCurrency : _transCurrency;
    // Nothing to cascade when trans == base (no conversion in header).
    if (newRate <= 0 || _confirmedDisplayRate <= 0 ||
        newRate == _confirmedDisplayRate || tc == _baseCurrency) { return; }

    // Scale factor: new_party_rate = old × (old_display / new_display)
    // Proof: party_rate(CDF→X) = (1/display_rate) × (USD→X_constant)
    // Changing display_rate scales all party rates by the same ratio.
    final ratio = _confirmedDisplayRate / newRate;

    setState(() {
      // On Account lines
      for (final line in _accountLines) {
        final lc = line.accountCurrency.isEmpty ? _baseCurrency : line.accountCurrency;
        if (lc.isEmpty || lc == tc) continue; // same currency — always 1.0, skip
        line.partyRate = line.partyRate * ratio;
      }
      // Against Bill party rate
      if (_partyCurrency.isNotEmpty && _partyCurrency != tc) {
        _partyRate = _partyRate * ratio;
      }
      _confirmedDisplayRate = newRate;
    });
  }

  // ── Cash / Bank account selected ──────────────────────────────────────────

  Future<void> _onCashBankSelected(Map<String, dynamic> account) async {
    final currency = _extractCurrency(account);
    setState(() {
      _cashBankId           = account['id'] as String;
      _transCurrency        = currency;
      _rateCtrl.text        = '1';
      _confirmedDisplayRate = 1.0;
      _localRate            = 1.0;
    });
    await _fetchRatesForTrans(currency);
  }

  // ── Party selected ────────────────────────────────────────────────────────

  Future<void> _onPartySelected(Map<String, dynamic> account) async {
    _billSearch.clear();
    final currency = _extractCurrency(account);
    final nature   = account['account_nature'] as String? ?? '';
    final billOk   = _voucherType == null || canSettleAgainstBill(_voucherType!, nature);
    // Deferred disposal — see _applyVoucherType's comment above.
    for (final b in _bills) { deferRowDisposal(b); }
    setState(() {
      _partyId       = account['id']           as String;
      _partyName     = account['account_name'] as String;
      _partyNature   = nature;
      _partyCurrency = currency;
      _partyRate     = 1.0;
      _bills         = [];
      // Force On Account when this party type cannot be settled against a bill.
      if (!billOk) _isOnAccount = true;
    });
    final trans = _transCurrency.isEmpty ? _baseCurrency : _transCurrency;
    final rate = await _fetchCrossRate(trans, currency);
    if (!mounted || _partyId != account['id']) return;
    if (rate != null) setState(() => _partyRate = rate);
    // Only load pending bills when Against Bill mode is active.
    if (!_isOnAccount) await _loadPendingBills();
  }

  // ── Exchange rate helpers ─────────────────────────────────────────────────

  // Calls fn_get_exchange_rate(from → to) — handles same, reverse, cross.
  Future<double?> _fetchCrossRate(String from, String to) async {
    if (from.isEmpty || to.isEmpty || from == to) return 1.0;
    final session = ref.read(sessionProvider)!;
    if (_locationId == null) return null;
    try {
      return await ref.read(financeVoucherRepositoryProvider).fetchExchangeRate(
        companyId:    session.companyId,
        locationId:   _locationId!,
        fromCurrency: from,
        toCurrency:   to,
        rateDate:     _fmtDate(_transDate),
      );
    } catch (e, st) {
      AppLogger.warn('FinanceVoucherFetchRate', e, st: st);
      return null;
    }
  }

  // Fetches the display rate ("1 base = X trans") and the local rate
  // whenever the transaction currency changes.
  Future<void> _fetchRatesForTrans(String transCurrency) async {
    if (transCurrency.isEmpty) return;
    // Display rate: "1 base = X trans" — only show / fetch when trans ≠ base
    if (transCurrency != _baseCurrency && _baseCurrency.isNotEmpty) {
      final dr = await _fetchCrossRate(_baseCurrency, transCurrency);
      if (!mounted || _transCurrency != transCurrency) return;
      if (dr != null) { setState(() {
        _rateCtrl.text        = _fmtRate(dr);
        _confirmedDisplayRate = dr;
      }); }
    }
    // Local rate: fn_get_rate(trans → local) — always fetch
    if (_localCurrency.isNotEmpty) {
      final lr = await _fetchCrossRate(transCurrency, _localCurrency);
      if (mounted && lr != null) { setState(() => _localRate = lr); }
    }
  }

  // ── Load pending bills ────────────────────────────────────────────────────

  Future<void> _loadPendingBills({Map<String, double>? savedPaid}) async {
    if (_partyId == null) return;
    final session = ref.read(sessionProvider)!;
    if (_locationId == null) return;
    final request = ++_billRequest;
    setState(() { _loadingBills = true; _billError = null; });
    try {
      final rows = await ref.read(financeVoucherRepositoryProvider).getPendingBills(
        companyId:  session.companyId,
        locationId: _locationId!,
        accountId:  _partyId!,
      );
      if (!mounted || request != _billRequest) return;
      // Deferred disposal — see _applyVoucherType's comment above.
      for (final b in _bills) { deferRowDisposal(b); }
      setState(() {
        _bills = rows.map((r) {
          final bn = r['inv_bill_no'] as String? ?? '';
          return _BillRow(
            transNo:       r['trans_no']        as String? ?? '',
            transDate:     r['trans_date']      as String? ?? '',
            invBillNo:     bn,
            invBillDate:   r['inv_bill_date']   as String?,
            billAmount:    (r['bill_amount']    as num? ?? 0).toDouble(),
            settledAmount: (r['settled_amount'] as num? ?? 0).toDouble(),
            balanceAmount: (r['balance_amount'] as num? ?? 0).toDouble(),
            partyCurrency: r['party_currency']  as String? ?? _partyCurrency,
            initialPay:    savedPaid?[bn] ?? 0,
          );
        }).toList();
        _loadingBills = false;
        if (savedPaid != null && savedPaid.keys.any((no) => !_bills.any((b) => b.invBillNo == no))) {
          _billError = 'A saved allocation is missing from the pending bills. Check the original bill before continuing.';
        }
      });
    } catch (e, st) {
      AppLogger.error('FinanceVoucherLoadPendingBills', e, st);
      if (!mounted || request != _billRequest) return;
      setState(() {
        _loadingBills = false;
        _billError = 'Could not load pending bills.';
      });
    }
  }

  // ── Computed totals ───────────────────────────────────────────────────────

  double get _totalTransAmount {
    if (!_isOnAccount) {
      return _bills.fold(0.0, (s, b) => s + b.payTrans);
    }
    return _accountLines.fold(0.0, (s, l) => s + l.amount);
  }

  // balance in party currency → balance in trans currency
  // partyRate = fn_get_rate(trans → party), so trans = party / partyRate
  double _balanceTrans(double balanceParty) {
    if (_partyRate <= 0) return balanceParty;
    return balanceParty / _partyRate;
  }

  // trans amount → party currency amount
  // party_amount = trans_amount × partyRate
  double _payParty(double payTrans) => payTrans * _partyRate;

  // ── Save draft ────────────────────────────────────────────────────────────

  Future<bool> _saveDraft() async {
    final session  = ref.read(sessionProvider)!;
    final isOffline = session.offlineMode;
    if (_voucherType == null) { _showSnack('Select a voucher type first.'); return false; }
    if (_cashBankId == null)  { _showSnack('Select a cash / bank account.'); return false; }
    if (!_isOnAccount && _partyId == null) {
      _showSnack('Select a customer or supplier for Against Bill mode.');
      return false;
    }
    if (_paymentMode == 'CHEQUE' && _chequeNoCtrl.text.trim().isEmpty) {
      _showSnack('Enter a cheque number for Cheque payment mode.');
      return false;
    }
    if (_totalTransAmount <= 0) { _showSnack('Enter at least one payment amount.'); return false; }
    if (_interLocationModel == 'INTER_ENTITY' && _locationId == null) {
      _showSnack('Select a location.');
      return false;
    }

    setState(() { _saving = true; _actionError = null; });
    try {
      final tc        = _transCurrency.isEmpty ? _baseCurrency : _transCurrency;
      final displayRate = _rate; // "1 base = X trans" (UI display value)
      // base_rate = fn_get_rate(trans → base) = 1/displayRate; always multiply formula
      final baseRate  = (tc == _baseCurrency || displayRate <= 0) ? 1.0 : 1.0 / displayRate;
      final n1        = line1Nature(_voucherType!);
      final n2        = counterNature(n1);
      final total     = _totalTransAmount;

      final header = {
        'client_id':         session.clientId,
        'company_id':        session.companyId,
        'location_id':       _locationId,
        'trans_no':          _voucherNo ?? '',
        'trans_date':        _fmtDate(_transDate),
        'voucher_type_code': _voucherType,
        'payment_mode_code': _paymentMode ?? '',
        'is_on_account':     _isOnAccount,
        'reference_no':      _refNoCtrl.text,
        'reference_date':    _refDate != null ? _fmtDate(_refDate!) : '',
        'cheque_no':         _chequeNoCtrl.text,
        'cheque_date':       _chequeDate != null ? _fmtDate(_chequeDate!) : '',
        'remarks':           _remarksCtrl.text,
      };

      final lines = <Map<String, dynamic>>[];

      // Line 1 — cash / bank (always in trans_currency, so party = trans)
      lines.add({
        'serial_no':      1,
        'account_id':     _cashBankId,
        'trans_nature':   n1,
        'trans_amount':   total,
        'trans_currency': tc,
        'base_amount':    toBaseAmount(total, baseRate),
        'base_rate':      baseRate,
        'local_amount':   toLocalAmount(total, _localRate),
        'local_rate':     _localRate,
        'party_amount':   total,
        'party_currency': tc,
        'party_rate':     1.0,
        'inv_bill_no':    '',
        'inv_bill_date':  '',
        'line_remarks':   '',
      });

      // Lines 2+ — bills or on-account
      var serial = 2;
      if (!_isOnAccount) {
        for (final bill in _bills) {
          if (bill.payTrans <= 0) continue;
          final payTrans = bill.payTrans;
          lines.add({
            'serial_no':      serial++,
            'account_id':     _partyId,
            'trans_nature':   n2,
            'trans_amount':   payTrans,
            'trans_currency': tc,
            'base_amount':    toBaseAmount(payTrans, baseRate),
            'base_rate':      baseRate,
            'local_amount':   toLocalAmount(payTrans, _localRate),
            'local_rate':     _localRate,
            'party_amount':   _payParty(payTrans),  // trans × partyRate
            'party_currency': _partyCurrency.isEmpty ? tc : _partyCurrency,
            'party_rate':     _partyRate,
            'inv_bill_no':    bill.invBillNo,
            'inv_bill_date':  bill.invBillDate ?? '',
            'line_remarks':   '',
          });
        }
      } else {
        for (final line in _accountLines) {
          if (line.accountId == null || line.amount <= 0) continue;
          final lineCurr = line.accountCurrency.isEmpty ? _baseCurrency : line.accountCurrency;
          lines.add({
            'serial_no':      serial++,
            'account_id':     line.accountId,
            'trans_nature':   n2,
            'trans_amount':   line.amount,
            'trans_currency': tc,
            'base_amount':    toBaseAmount(line.amount, baseRate),
            'base_rate':      baseRate,
            'local_amount':   toLocalAmount(line.amount, _localRate),
            'local_rate':     _localRate,
            'party_amount':   line.amount * line.partyRate,
            'party_currency': lineCurr,
            'party_rate':     line.partyRate,
            'inv_bill_no':    '',
            'inv_bill_date':  '',
            'line_remarks':   line.remarksCtrl.text,
          });
        }
      }

      if (lines.length < 2) {
        _showSnack('Add at least one payment line.');
        setState(() => _saving = false);
        return false;
      }

      if (isOffline) {
        // Offline: enqueue for later sync; use a local UUID as document ID.
        // A second offline save replaces the pending payload instead of
        // queueing a duplicate voucher under a new local id.
        final localId = await ref.read(syncEngineProvider).queueDraft(
          documentType: 'FINANCE_VOUCHER',
          numberField:  'trans_no',
          endpoint:     '/rpc/fn_save_finance_voucher',
          payload:      {'p_header': header, 'p_lines': lines, 'p_user_id': session.userId},
          // Cache locally so the voucher is readable in the entry screen while still offline.
          cache: (id) => ref.read(financeVoucherRepositoryProvider).cacheVoucherLocally(
            effectiveTransNo: id, header: header, lines: lines),
        );
        if (mounted) {
          setState(() { _voucherNo = localId; _saving = false; _savedInput = _inputValues(); });
          _showSnack('Saved offline — will sync when online.',
              color: AppColors.secondary);
          return true;
        }
      } else {
        final isNewVoucher = _voucherNo == null;
        final transNo = await ref.read(financeVoucherRepositoryProvider).save(
          header: header,
          lines:  lines,
          userId: session.userId,
        );
        // Cache for offline access in subsequent sessions.
        unawaited(ref.read(financeVoucherRepositoryProvider).cacheVoucherLocally(
          effectiveTransNo: transNo,
          header: header,
          lines:  lines,
        ));
        if (mounted) {
          setState(() {
            _voucherNo  = transNo;
            _savedInput = _inputValues();
            _saving     = false;
            if (isNewVoucher) _preparedBy = session.fullName;
          });
          _showSnack('Draft saved — $transNo', color: AppColors.positive);
          return true;
        }
      }
    } catch (e, st) {
      AppLogger.error('FinanceVoucherSave', e, st);
      if (mounted) {
        setState(() {
          _saving      = false;
          _actionError = ErrorPresenter.format(e, action: 'save the voucher');
        });
        if (Responsive.isMobile(context)) _showSnack(_actionError!);
      }
    }
    return false;
  }

  // ── Post voucher ──────────────────────────────────────────────────────────

  Future<void> _postVoucher() async {
    final touch = Responsive.isMobile(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        scrollable: touch,
        title: const Text('Post Voucher'),
        content: const Text(
            'Once posted this voucher is locked permanently. Continue?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context, rootNavigator: true).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context, rootNavigator: true).pop(true),
            style: touch ? null : FilledButton.styleFrom(backgroundColor: AppColors.secondary),
            child: const Text('Post'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    if (touch && (ref.read(sessionProvider)?.offlineMode != false ||
        _findFeature(ref.read(menuProvider), RouteNames.voucherList)?.approveAllowed != true)) {
      return;
    }

    if (_voucherNo == null) {
      final saved = await _saveDraft();
      if (!saved || !mounted) return;
    }

    final session = ref.read(sessionProvider)!;
    if (touch && session.offlineMode) return;
    setState(() { _posting = true; _actionError = null; });
    try {
      await ref.read(financeVoucherRepositoryProvider).post(
        clientId:   session.clientId,
        companyId:  session.companyId,
        locationId: _locationId ?? '',
        transNo:    _voucherNo!,
        transDate:  _fmtDate(_transDate),
        postedBy:   session.userId,
      );
      if (mounted) {
        setState(() {
          _isPosted     = true;
          _posting      = false;
          _authorisedBy = session.fullName;
        });
        _showSnack('$_voucherNo posted successfully.', color: AppColors.positive);
      }
    } catch (e, st) {
      AppLogger.error('FinanceVoucherPost', e, st);
      if (mounted) {
        setState(() {
          _posting     = false;
          _actionError = ErrorPresenter.format(e, action: 'post the voucher');
        });
        if (Responsive.isMobile(context)) _showSnack(_actionError!);
      }
    }
  }

  // ── Helpers ───────────────────────────────────────────────────────────────

  String _extractCurrency(Map<String, dynamic> account) {
    final rel = account['rim_currencies'];
    if (rel is Map) return rel['currency_id'] as String? ?? _baseCurrency;
    return _baseCurrency;
  }

  String _extractParentName(Map<String, dynamic> account) {
    final rel = account['parent'];
    if (rel is Map) return rel['account_name'] as String? ?? '';
    return '';
  }

  String _displayAccount(Map<String, dynamic> a) =>
      '[${a['account_code']}] ${a['account_name']}';

  String _findAccountDisplay(List<Map<String, dynamic>> list, String id) {
    final acc = list.where((a) => a['id'] == id).firstOrNull;
    return acc != null ? _displayAccount(acc) : '';
  }

  Widget _buildAccountSearch({
    required List<Map<String, dynamic>> accounts,
    required String? selectedId,
    required bool locked,
    required InputDecoration decoration,
    required void Function(Map<String, dynamic>) onSelected,
    required VoidCallback onCleared,
    TextStyle? style,
    String? keyValue,
  }) {
    return SakalAutocomplete<Map<String, dynamic>>(
      key: ValueKey(keyValue ?? selectedId ?? 'none'),
      initialValue: TextEditingValue(
        text: selectedId != null
            ? _findAccountDisplay(accounts, selectedId)
            : '',
      ),
      optionsBuilder: (textEditingValue) {
        final q = textEditingValue.text.toLowerCase().trim();
        final filtered = q.isEmpty
            ? accounts
            : accounts.where((a) =>
                (a['account_code'] as String? ?? '').toLowerCase().contains(q) ||
                (a['account_name']  as String? ?? '').toLowerCase().contains(q));
        return filtered.take(50);
      },
      displayStringForOption: _displayAccount,
      enabled: !locked,
      onChanged: (v) { if (v.isEmpty) onCleared(); },
      decoration: decoration,
      style: style ?? const TextStyle(fontSize: 13),
      optionBuilder: (context, a, isHighlighted) {
        final parentName = _extractParentName(a);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_displayAccount(a), style: const TextStyle(fontSize: 13)),
            if (parentName.isNotEmpty)
              Text(parentName,
                  style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
          ],
        );
      },
      onSelected: (a) { if (!locked) onSelected(a); },
    );
  }

  String _fmtDate(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  String _displayDate(DateTime? d) {
    if (d == null) return 'Select date';
    const m = ['', 'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
                'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${d.day.toString().padLeft(2, '0')} ${m[d.month]} ${d.year}';
  }

  String _fmtRate(double r) {
    if (r >= 1000) return r.toStringAsFixed(2);
    if (r >= 1)    return r.toStringAsFixed(4);
    return r.toStringAsFixed(8);
  }

  void _showSnack(String msg, {Color? color}) {
    if (!mounted) return;
    if (Responsive.isMobile(context) && (color == null || color == AppColors.negative)) {
      showDialog<bool>(context: context,
        builder: (_) => DocumentProblemDialog(title: 'Check voucher', message: msg));
      return;
    }
    if (Responsive.isMobile(context)) {
      // Scaffold snackbars obscure the pinned Review button.
      _noticeTimer?.cancel();
      setState(() => _notice = msg);
      _noticeTimer = Timer(const Duration(seconds: 4), () {
        if (mounted) setState(() => _notice = null);
      });
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg), backgroundColor: color));
  }

  Future<void> _pickDate(DateTime? current, ValueChanged<DateTime> onPicked) async {
    final d = await showDatePicker(
      context: context,
      initialDate: current ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate:  DateTime(2099),
    );
    if (d != null) onPicked(d);
  }

  List<Map<String, dynamic>> get _cashBankList =>
      _voucherType == null ? [] :
      isCashVoucher(_voucherType!) ? _cashAccounts : _bankAccounts;

  // Whether "Against Bill" mode is valid for the current voucher type + party type.
  bool get _canAgainstBill =>
      _voucherType == null || canSettleAgainstBill(_voucherType!, _partyNature);

  // Party accounts eligible for Against Bill for the current voucher type.
  // Receipt → Customers only; Payment → Suppliers only.
  List<Map<String, dynamic>> get _eligiblePartyAccounts {
    if (_voucherType == null) return _partyAccounts;
    final wantNature = isReceiptVoucher(_voucherType!) ? 'Customer' : 'Supplier';
    return _partyAccounts
        .where((a) => (a['account_nature'] as String?) == wantNature)
        .toList();
  }

  // Compare only editable data. A changed saved draft must be saved before
  // Post, since the repository posts by document key, not the form payload.
  List<Object?> _inputValues() => [
    _voucherType, _transDate, _locationId, _cashBankId, _rateCtrl.text,
    _paymentMode, _chequeNoCtrl.text, _chequeDate, _refNoCtrl.text, _refDate,
    _remarksCtrl.text, _isOnAccount,
    if (_isOnAccount)
      for (final l in _accountLines) (l.accountId, l.amountCtrl.text, l.remarksCtrl.text, l.partyRate)
    else ...[
      _partyId, _partyRate,
      for (final b in _bills) (b.invBillNo, b.payTransCtrl.text),
    ],
  ];

  void _edit(VoidCallback update) => setState(update);

  Future<void> _withRates(Future<void> Function() load) async {
    setState(() => _fetchingRates = true);
    try {
      await load();
    } finally {
      if (mounted) setState(() => _fetchingRates = false);
    }
  }

  Future<void> _selectCashBank(Map<String, dynamic> account) async {
    final before = _transCurrency.isEmpty ? _baseCurrency : _transCurrency;
    await _onCashBankSelected(account);
    if (!mounted || _transCurrency == before) return;
    // Current allocations may have been entered before choosing a bank.
    if (_partyId != null) {
      final rate = await _fetchCrossRate(_transCurrency, _partyCurrency);
      if (!mounted) return;
      if (rate != null) setState(() => _partyRate = rate);
    }
    for (final line in _accountLines) {
      if (line.accountId == null) continue;
      final rate = await _fetchCrossRate(_transCurrency, line.accountCurrency);
      if (!mounted) return;
      if (rate != null) setState(() => line.partyRate = rate);
    }
  }

  void _clearParty() {
    _billSearch.clear();
    _billRequest++;
    for (final b in _bills) { deferRowDisposal(b); }
    setState(() {
      _partyId = null;
      _partyName = null;
      _partyNature = '';
      _partyCurrency = '';
      _partyRate = 1;
      _bills = [];
      _billError = null;
      _loadingBills = false;
    });
  }

  Future<void> _selectLine(_AccountLine line, Map<String, dynamic> account) async {
    final currency = _extractCurrency(account);
    final trans = _transCurrency.isEmpty ? _baseCurrency : _transCurrency;
    final rate = await _fetchCrossRate(trans, currency);
    if (!mounted || !_accountLines.contains(line)) return;
    setState(() {
      line.accountId = account['id'] as String;
      line.accountName = account['account_name'] as String?;
      line.accountCurrency = currency;
      line.partyRate = rate ?? 1.0;
    });
  }

  void _removeLine(_AccountLine line) {
    setState(() => _accountLines.remove(line));
    deferRowDisposal(line);
  }

  Future<void> _review(_TouchVoucher view) async {
    if (_saving || _posting || _printing || _fetchingRates || _loadingBills) return;
    FocusScope.of(context).unfocus();
    _onRateConfirmed();
    final changed = !_isPosted && _voucherNo != null && !listEquals(_savedInput, _inputValues());
    final action = await drawer<_VoucherAction>(context, 'Review voucher',
        (_) => _ReviewVoucher(view, changed: changed));
    if (action == null || !mounted || _saving || _posting || _printing) return;
    final feature = _findFeature(ref.read(menuProvider), RouteNames.voucherList);
    if (feature == null) return;
    final canSave = !_isPosted && (_voucherNo == null ? feature.addAllowed : feature.editAllowed);
    switch (action) {
      case _VoucherAction.copy:
        if (_voucherNo != null && _isOnAccount && feature.addAllowed && feature.copyAllowed) _applyCopy();
        return;
      case _VoucherAction.print:
        if (_voucherNo != null) await _printVoucher();
        return;
      case _VoucherAction.save:
      case _VoucherAction.post:
        if (_isPosted || (_voucherNo == null && !canSave)) return;
        if (_isOnAccount && _accountLines.any((l) => l.accountId == null && l.amount > 0)) {
          _showSnack('Select an account for each amount.');
          return;
        }
        if (action == _VoucherAction.save) {
          if (canSave) await _saveDraft();
        } else if (feature.approveAllowed && ref.read(sessionProvider)?.offlineMode == false &&
            (_voucherNo == null || listEquals(_savedInput, _inputValues()))) {
          await _postVoucher();
        }
    }
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final session   = ref.watch(sessionProvider);
    final isOffline = session?.offlineMode ?? false;
    final isMobile  = Responsive.isMobile(context);
    final menus     = ref.watch(menuProvider);
    final feature   = _findFeature(menus, RouteNames.voucherList);

    if (feature == null) {
      return const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.lock_outline, size: 48, color: Color(0xFFADB5BD)),
            SizedBox(height: 12),
            Text('You do not have access to this screen.',
                style: TextStyle(color: Color(0xFF6B7280))),
          ],
        ),
      );
    }

    final canSave    = !_isPosted &&
        (_voucherNo == null ? feature.addAllowed : feature.editAllowed);
    final canApprove = !_isPosted && !isOffline && feature.approveAllowed;
    final locked     = !canSave;

    refreshScreenHeader();

    if (isMobile) {
      if (_loading) return const DocumentLoading();
      if (_error != null) return DocumentLoadProblem(_error!, _init);
      return _TouchVoucher(this, format: session?.numberFormat ?? 'INTERNATIONAL',
        canSave: canSave, canPost: canApprove && (canSave || _voucherNo != null),
        canCopy: feature.addAllowed && feature.copyAllowed && _voucherNo != null && _isOnAccount);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (isOffline) const OfflineBanner(),

        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 40),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_error != null) ...[
                        _errorBanner(_error!, onRetry: _init),
                        const SizedBox(height: 16),
                      ],
                      if (_actionError != null) ...[
                        _errorBanner(_actionError!),
                        const SizedBox(height: 16),
                      ],
                      _buildHeaderCard(locked, isMobile),
                      const SizedBox(height: 16),
                      if (!_isOnAccount) _buildAgainstBillSection(locked, isMobile),
                      if (_isOnAccount)  _buildOnAccountSection(locked, isMobile),
                      const SizedBox(height: 16),
                      _buildTotalsBar(),
                    ],
                  ),
                ),
        ),
      ],
    );
  }

  // ── Header card ───────────────────────────────────────────────────────────

  Widget _buildHeaderCard(bool locked, bool isMobile) {
    final isCompact = ref.watch(isCompactDensityProvider);
    const bare  = SakalFieldCard.bareDecoration;
    final style = SakalFieldCard.valueTextStyle(isCompact);
    final isCash = _voucherType != null && isCashVoucher(_voucherType!);
    final showRateField = _transCurrency.isNotEmpty && _transCurrency != _baseCurrency;

    final voucherTypeField = SakalFieldCard(
      label: 'Voucher Type', required: true, editable: !locked,
      child: DropdownButtonFormField<String>(
        decoration: bare, isExpanded: true, isDense: true, itemHeight: null, style: style,
        initialValue: _voucherType,
        items: _supportedTypes.map((t) => DropdownMenuItem(
          value: t,
          child: Text('$t — ${_typeLabels[t]}', overflow: TextOverflow.ellipsis, style: style),
        )).toList(),
        onChanged: locked ? null : (v) { if (v != null) _applyVoucherType(v); },
      ),
    );
    final voucherNoField = SakalFieldCard.readOnly(label: 'Voucher No', value: _voucherNo ?? '(auto on save)');
    final dateField = SakalFieldCard(
      label: 'Date', required: true, editable: !locked,
      child: InkWell(
        onTap: locked ? null : () => _pickDate(_transDate, (d) => setState(() => _transDate = d)),
        child: Row(children: [
          Expanded(child: Text(_displayDate(_transDate), style: style)),
          Icon(Icons.calendar_today_outlined, size: 15, color: locked ? AppColors.textDisabled : AppColors.primary),
        ]),
      ),
    );

    final cashBankField = SakalFieldCard(
      label: isCash ? 'Cash Account' : 'Bank Account', required: true, editable: !locked,
      child: _buildAccountSearch(
        accounts: _cashBankList,
        selectedId: _cashBankId,
        locked: locked,
        decoration: bare,
        style: style,
        onSelected: _onCashBankSelected,
        onCleared: () => setState(() {
          _cashBankId    = null;
          _transCurrency = '';
          _rateCtrl.text = '1';
        }),
      ),
    );
    final currencyField = SakalFieldCard.readOnly(
        label: 'Currency', value: _transCurrency.isEmpty ? '—' : _transCurrency);
    final rateField = SakalFieldCard(
      label: showRateField ? '1 $_baseCurrency = ' : 'Rate', editable: !locked && showRateField,
      child: TextFormField(
        controller: _rateCtrl,
        focusNode: _rateFocusNode,
        enabled: !locked && showRateField,
        decoration: bare.copyWith(hintText: '1.0'),
        style: style,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d.]'))],
        onChanged: (_) => setState(() {}),
        onEditingComplete: _onRateConfirmed,
      ),
    );

    final paymentModeField = SakalFieldCard(
      label: 'Payment Mode', editable: !locked && !isCash,
      child: DropdownButtonFormField<String>(
        decoration: bare, isExpanded: true, isDense: true, itemHeight: null, style: style,
        initialValue: _paymentMode,
        items: _paymentModes.map((m) => DropdownMenuItem(
          value: m['payment_mode_code'] as String,
          child: Text(m['payment_mode_name'] as String, overflow: TextOverflow.ellipsis, style: style),
        )).toList(),
        onChanged: (locked || isCash) ? null : (v) => setState(() => _paymentMode = v),
      ),
    );
    final refNoField = SakalFieldCard(
      label: 'Ref No', editable: !locked,
      child: TextFormField(controller: _refNoCtrl, enabled: !locked, decoration: bare, style: style),
    );
    final refDateField = SakalFieldCard(
      label: 'Ref Date', editable: !locked,
      child: InkWell(
        onTap: locked ? null : () => _pickDate(_refDate, (d) => setState(() => _refDate = d)),
        child: Row(children: [
          Expanded(child: Text(_displayDate(_refDate), style: style)),
          Icon(Icons.calendar_today_outlined, size: 15, color: locked ? AppColors.textDisabled : AppColors.primary),
        ]),
      ),
    );
    final remarksField = SakalFieldCard(
      label: 'Remarks', editable: !locked,
      child: TextFormField(controller: _remarksCtrl, enabled: !locked, decoration: bare, style: style),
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
      editable: !locked,
      child: DropdownButtonFormField<String>(
        key: ValueKey(_locationId),
        decoration: bare, isExpanded: true, isDense: true, itemHeight: null, style: style,
        initialValue: locationInitial,
        items: _accessibleLocations.map((l) => DropdownMenuItem(value: l['id'] as String, child: Text(l['location_name'] as String, overflow: TextOverflow.ellipsis, style: style))).toList(),
        onChanged: locked ? null : (v) => setState(() => _locationId = v),
      ),
    );

    final chequeNoField = SakalFieldCard(
      label: 'Cheque No', editable: !locked,
      child: TextFormField(controller: _chequeNoCtrl, enabled: !locked, decoration: bare, style: style),
    );
    final chequeDateField = SakalFieldCard(
      label: 'Cheque Date', editable: !locked,
      child: InkWell(
        onTap: locked
            ? null
            : () => _pickDate(_chequeDate ?? _transDate, (d) => setState(() => _chequeDate = d)),
        child: Row(children: [
          Expanded(child: Text(_displayDate(_chequeDate), style: style)),
          Icon(Icons.calendar_today_outlined, size: 15, color: locked ? AppColors.textDisabled : AppColors.primary),
        ]),
      ),
    );

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: const BorderSide(color: AppColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(children: [
          SakalFieldRow(isMobile: isMobile, spans: const [4, 3, 3], children: [voucherTypeField, voucherNoField, dateField]),
          const SizedBox(height: 12),
          SakalFieldRow(isMobile: isMobile, spans: const [6, 2, 4], children: [cashBankField, currencyField, rateField]),
          const SizedBox(height: 12),
          SakalFieldRow(isMobile: isMobile, children: [
            paymentModeField, refNoField, refDateField, remarksField,
            if (_interLocationModel == 'INTER_ENTITY') locationField,
          ]),

          // Cheque row — only for CHEQUE payment mode
          if (_paymentMode == 'CHEQUE') ...[
            const SizedBox(height: 12),
            SakalFieldRow(isMobile: isMobile, children: [chequeNoField, chequeDateField]),
          ],

          const SizedBox(height: 12),
          _buildModeToggle(locked),
        ]),
      ),
    );
  }

  // Against Bill | On Account toggle — Against Bill is only valid for
  // Receipt+Customer or Payment+Supplier; "On Account" locks once bills are
  // loaded to prevent orphaning settlement data.
  Widget _buildModeToggle(bool locked) {
    final billAllowed = _canAgainstBill;
    final whyDisabled = _partyNature.isNotEmpty && !billAllowed
        ? ((_voucherType == 'CRV' || _voucherType == 'BRV')
            ? 'Receipts from suppliers cannot be settled against a bill'
            : 'Payments to customers cannot be settled against a bill')
        : null;
    final billsLoaded = !_isOnAccount && _bills.isNotEmpty;
    return RadioGroup<bool>(
      groupValue: _isOnAccount,
      onChanged: (v) {
        if (v == null) return;
        if (v == false && (locked || !billAllowed)) return;
        if (v == true && (locked || billsLoaded)) return;
        setState(() => _isOnAccount = v);
      },
      child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        const Radio<bool>(
          value: false,
        ),
        Text(
          'Against Bill',
          style: TextStyle(
              fontSize: 13,
              color: (locked || !billAllowed)
                  ? AppColors.textDisabled
                  : AppColors.textPrimary),
        ),
        if (whyDisabled != null) ...[
          const SizedBox(width: 4),
          Tooltip(
            message: whyDisabled,
            child: const Icon(Icons.info_outline,
                size: 14, color: AppColors.textSecondary),
          ),
        ],
        const SizedBox(width: 20),
        const Radio<bool>(
          value: true,
        ),
        Text('On Account',
            style: TextStyle(
                fontSize: 13,
                color: (locked || billsLoaded)
                    ? AppColors.textDisabled
                    : AppColors.textPrimary)),
        if (billsLoaded) ...[
          const SizedBox(width: 4),
          const Tooltip(
            message: 'Bills are loaded — clear the party to switch to On Account',
            child: Icon(Icons.lock_outline,
                size: 14, color: AppColors.textSecondary),
          ),
        ],
      ]),
    );
  }

  // ── Against Bill section ──────────────────────────────────────────────────

  Widget _buildAgainstBillSection(bool locked, bool isMobile) {
    final isCompact = ref.watch(isCompactDensityProvider);
    const bare  = SakalFieldCard.bareDecoration;
    final style = SakalFieldCard.valueTextStyle(isCompact);
    final transCurr = _transCurrency.isEmpty ? _baseCurrency : _transCurrency;
    final partyCurr = _partyCurrency.isEmpty ? transCurr : _partyCurrency;

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: const BorderSide(color: AppColors.border)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SakalFieldCard(
              label: _voucherType == null
                  ? 'Customer / Supplier'
                  : isReceiptVoucher(_voucherType!)
                      ? 'Customer'
                      : 'Supplier',
              required: true, editable: !locked,
              child: _buildAccountSearch(
                accounts: _eligiblePartyAccounts,
                selectedId: _partyId,
                locked: locked,
                decoration: bare,
                style: style,
                onSelected: _onPartySelected,
                onCleared: () {
                  // Deferred disposal — see _applyVoucherType's comment above.
                  for (final b in _bills) { deferRowDisposal(b); }
                  setState(() {
                    _partyId       = null;
                    _partyName     = null;
                    _partyCurrency = '';
                    _partyRate     = 1.0;
                    _bills         = [];
                  });
                },
              ),
            ),

            if (_partyCurrency.isNotEmpty && _partyCurrency != transCurr) ...[
              const SizedBox(height: 6),
              Text(
                'Party currency: $_partyCurrency  ·  '
                '1 $transCurr = ${_fmtRate(_partyRate)} $_partyCurrency',
                style: const TextStyle(
                    fontSize: 11, color: AppColors.textSecondary),
              ),
            ],

            const SizedBox(height: 16),

            if (_partyId == null)
              const Text(
                'Select a customer or supplier to see pending bills.',
                style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
              )
            else if (_loadingBills)
              const Center(
                  child: Padding(
                      padding: EdgeInsets.all(24),
                      child: CircularProgressIndicator()))
            else if (_bills.isEmpty)
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.grey.shade50,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.border),
                ),
                child: const Text('No pending bills found for this party.',
                    style: TextStyle(
                        fontSize: 13, color: AppColors.textSecondary)),
              )
            else ...[
              const Text('Pending Bills',
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppColors.primary)),
              const SizedBox(height: 8),
              ..._bills.map((b) => _buildBillCard(b, locked, transCurr, partyCurr)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildBillCard(_BillRow bill, bool locked, String transCurr, String partyCurr) {
    final isCompact = ref.watch(isCompactDensityProvider);
    final style = SakalFieldCard.valueTextStyle(isCompact);
    final numberFormat = ref.watch(sessionProvider)?.numberFormat ?? 'INTERNATIONAL';
    final balTrans = _balanceTrans(bill.balanceAmount);
    final payParty = _payParty(bill.payTrans);
    final dateStr  = bill.transDate.length >= 10
        ? bill.transDate.substring(0, 10)
        : bill.transDate;

    return SakalLineItemCard(
      title: bill.invBillNo,
      subtitle: 'Bill Date: $dateStr',
      fields: [
        SizedBox(width: 130, height: 56, child: SakalFieldCard.readOnly(
            label: 'Bill Amt ($partyCurr)', value: AppNumberFormat.amount(bill.billAmount, numberFormat), numeric: true)),
        SizedBox(width: 130, height: 56, child: SakalFieldCard.readOnly(
            label: 'Paid ($partyCurr)', value: AppNumberFormat.amount(bill.settledAmount, numberFormat), numeric: true)),
        SizedBox(width: 130, height: 56, child: SakalFieldCard.readOnly(
            label: 'Balance ($partyCurr)', value: AppNumberFormat.amount(bill.balanceAmount, numberFormat), numeric: true)),
        SizedBox(width: 130, height: 56, child: SakalFieldCard.readOnly(
            label: 'Balance ($transCurr)', value: AppNumberFormat.amount(balTrans, numberFormat), numeric: true)),
        SizedBox(width: 140, child: SakalFieldCard(
          label: 'Pay ($transCurr)', editable: !locked, numeric: true,
          child: TextFormField(
            controller: bill.payTransCtrl,
            enabled: !locked,
            textAlign: TextAlign.right,
            decoration: SakalFieldCard.bareDecoration,
            style: style,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d.]'))],
            onChanged: (_) => setState(() {}),
          ),
        )),
        SizedBox(width: 130, height: 56, child: SakalFieldCard.readOnly(
            label: 'Pay ($partyCurr)', value: AppNumberFormat.amount(payParty, numberFormat), numeric: true)),
      ],
    );
  }

  // ── On Account section ────────────────────────────────────────────────────

  Widget _buildOnAccountSection(bool locked, bool isMobile) {
    final n2   = _voucherType != null
        ? counterNature(line1Nature(_voucherType!))
        : '—';
    final verb = n2 == 'DR' ? 'Debit' : 'Credit';

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: const BorderSide(color: AppColors.border)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Text('$verb Accounts',
                  style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: AppColors.primary)),
              const Spacer(),
              if (!locked)
                TextButton.icon(
                  onPressed: () =>
                      setState(() => _accountLines.add(_AccountLine())),
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('Add Line', style: TextStyle(fontSize: 13)),
                ),
            ]),
            const SizedBox(height: 8),
            if (_accountLines.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text('No lines yet.', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
              )
            else
              ..._accountLines.asMap().entries.map((e) => _buildAccountLineCard(e.key, e.value, locked)),
          ],
        ),
      ),
    );
  }

  Widget _buildAccountLineCard(int i, _AccountLine line, bool locked) {
    final isCompact = ref.watch(isCompactDensityProvider);
    const bare  = SakalFieldCard.bareDecoration;
    final style = SakalFieldCard.valueTextStyle(isCompact);
    final numberFormat = ref.watch(sessionProvider)?.numberFormat ?? 'INTERNATIONAL';
    final tc = _transCurrency.isEmpty ? _baseCurrency : _transCurrency;
    final lineCurr    = line.accountCurrency.isEmpty ? _baseCurrency : line.accountCurrency;
    final partyAmt    = line.amount * line.partyRate;

    final accountField = SakalFieldCard(
      label: 'Account', required: true, editable: !locked,
      child: _buildAccountSearch(
        accounts: _otherAccounts
            .where((a) => !_accountLines
                .where((l) => l != line)
                .any((l) => l.accountId == a['id'] as String))
            .toList(),
        selectedId: line.accountId,
        locked: locked,
        keyValue: '${i}_${line.accountId ?? 'none'}',
        decoration: bare,
        style: style,
        onSelected: (a) {
          final acCurr = _extractCurrency(a);
          final trans  = _transCurrency.isEmpty ? _baseCurrency : _transCurrency;
          setState(() {
            line.accountId       = a['id'] as String;
            line.accountName     = a['account_name'] as String?;
            line.accountCurrency = acCurr;
            line.partyRate       = acCurr == trans ? 1.0 : 1.0;
          });
          if (acCurr.isNotEmpty && acCurr != trans) {
            unawaited(_fetchCrossRate(trans, acCurr).then((r) {
              if (mounted && r != null) setState(() => line.partyRate = r);
            }));
          }
        },
        onCleared: () => setState(() {
          line.accountId       = null;
          line.accountName     = null;
          line.accountCurrency = '';
        }),
      ),
    );
    // Amount — always in transaction currency, no suffix badge
    final amountField = SakalFieldCard(
      label: 'Amount ($tc)', editable: !locked, numeric: true,
      child: TextFormField(
        controller: line.amountCtrl,
        enabled: !locked,
        textAlign: TextAlign.right,
        decoration: bare,
        style: style,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d.]'))],
        onChanged: (_) => setState(() {}),
      ),
    );
    // Party Amount — read-only, shows the amount converted into the account's
    // own currency. Real bug fixed 2026-09-13: this used to be gated behind
    // `isCrossCurr`, so it stayed blank ("—") whenever the selected account's
    // currency happened to match the transaction currency -- the common case
    // -- even though `partyAmt` (amount × partyRate) is always a valid,
    // correct value regardless of whether the two currencies match (partyRate
    // is 1.0 in the same-currency case, so partyAmt just equals amount, which
    // is exactly what should display). Always show it once an amount is
    // entered.
    final partyAmountField = SakalFieldCard.readOnly(
      label: 'Party Amt',
      value: partyAmt > 0
          ? '${AppNumberFormat.amount(partyAmt, numberFormat)} $lineCurr'
          : '—',
      numeric: true,
    );
    final remarksField = SakalFieldCard(
      label: 'Remarks', editable: !locked,
      child: TextFormField(controller: line.remarksCtrl, enabled: !locked, decoration: bare, style: style),
    );

    return SakalLineItemCard(
      title: line.accountName ?? 'Line ${i + 1}',
      onDelete: (!locked && _accountLines.length > 1)
          ? () {
              // Deferred disposal — see _applyVoucherType's comment above.
              final removed = _accountLines.removeAt(i);
              deferRowDisposal(removed);
              setState(() {});
            }
          : null,
      fields: const [],
      body: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 4, child: accountField),
                const SizedBox(width: 8),
                SizedBox(width: 150, child: amountField),
                const SizedBox(width: 8),
                SizedBox(width: 150, height: 56, child: partyAmountField),
                const SizedBox(width: 8),
                Expanded(flex: 3, child: remarksField),
              ],
            ),
    );
  }

  // ── Totals bar ────────────────────────────────────────────────────────────

  Widget _buildTotalsBar() {
    final total     = _totalTransAmount;
    final curr      = _transCurrency.isEmpty ? _baseCurrency : _transCurrency;
    final partyCurr = _partyCurrency.isEmpty ? curr : _partyCurrency;
    final hasAmount = total > 0;
    final numberFormat = ref.watch(sessionProvider)?.numberFormat ?? 'INTERNATIONAL';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: hasAmount
            ? AppColors.positive.withValues(alpha: 0.06)
            : Colors.grey.shade50,
        border: Border.all(
          color: hasAmount
              ? AppColors.positive.withValues(alpha: 0.3)
              : AppColors.border,
        ),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(children: [
        const Text('Total: ',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
        Text('${AppNumberFormat.amount(total, numberFormat)} $curr',
            style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.primary)),
        // In Against Bill mode show party total when party currency differs
        if (!_isOnAccount &&
            partyCurr.isNotEmpty &&
            partyCurr != curr &&
            total > 0) ...[
          const SizedBox(width: 8),
          Text('= ${AppNumberFormat.amount(_payParty(total), numberFormat)} $partyCurr',
              style: const TextStyle(
                  fontSize: 13, color: AppColors.textSecondary)),
        ],
        const Spacer(),
        if (hasAmount) ...[
          const Icon(Icons.check_circle_outline,
              size: 16, color: AppColors.positive),
          const SizedBox(width: 4),
          const Text('Balanced',
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.positive)),
        ] else
          const Text('Enter amounts',
              style: TextStyle(
                  fontSize: 13, color: AppColors.textSecondary)),
      ]),
    );
  }

  // ── Utility widgets ───────────────────────────────────────────────────────

  Widget _errorBanner(String msg, {VoidCallback? onRetry}) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    decoration: BoxDecoration(
      color: AppColors.negative.withValues(alpha: 0.08),
      border: Border.all(color: AppColors.negative.withValues(alpha: 0.3)),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Row(children: [
      const Icon(Icons.error_outline, color: AppColors.negative, size: 18),
      const SizedBox(width: 10),
      Expanded(
          child: Text(msg,
              style: const TextStyle(color: AppColors.negative, fontSize: 13))),
      if (onRetry != null)
        TextButton(onPressed: onRetry, child: const Text('Retry')),
    ]),
  );

}
