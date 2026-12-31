import 'dart:async';

import 'package:flutter/material.dart';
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
import '../../../../core/theme/theme_presets.dart';
import '../../../../core/utils/app_logger.dart';
import '../../../../core/utils/app_number_format.dart';
import '../../../../core/utils/deferred_row_disposal.dart';
import '../../../../core/utils/quantity_text.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../core/utils/screen_permission_mixin.dart';
import '../../../../core/widgets/mobile_document_picker.dart';
import '../../../../core/widgets/mobile_document_widgets.dart';
import '../../../../core/widgets/offline_banner.dart';
import '../../../../core/widgets/pending_sync_badge.dart';
import '../../../../core/widgets/sakal_autocomplete.dart';
import '../../../../core/widgets/sakal_field_card.dart';
import '../../../../core/widgets/sakal_field_row.dart';
import '../../../../core/widgets/sakal_header_action_button.dart';
import '../../../../core/widgets/sakal_scrollable_table.dart';
import '../../../../core/widgets/sakal_table_header_bar.dart';
import '../../domain/repositories/purchase_return_repository.dart';
import '../providers/purchase_return_providers.dart';

part 'purchase_return_phone.dart';

/// One batch this GRN line originally received — the user allocates however
/// much of the line's return qty comes from this specific batch. Balance is
/// a UX hint only; the real block is fn_post_stock_movement's strict
/// per-batch check (migration 063) at Approve time.
class _ReturnBatchCandidate {
  final String batchNo;
  final String? expiryDate;
  final String? manufacturingDate;
  final double receivedQty;
  num availableBalance = 0;
  // False until the live balance is fetched: an unknown balance is not zero.
  bool balanceKnown = false;
  final TextEditingController qtyCtrl = TextEditingController(text: '0');

  _ReturnBatchCandidate({required this.batchNo, this.expiryDate, this.manufacturingDate, required this.receivedQty});

  double get allocatedQty => QuantityText.value(qtyCtrl.text);
  void dispose() => qtyCtrl.dispose();
}

/// One serial this GRN line originally received — the user checks which
/// exact units are going back. status is a UX hint only, same caveat as
/// _ReturnBatchCandidate.
class _ReturnSerialCandidate {
  final String serialNo;
  String status;
  bool selected = false;

  _ReturnSerialCandidate({required this.serialNo, this.status = 'IN_STOCK'});
}

class _ReturnLineRow implements DisposableRow {
  final String sourceGrnNo;
  final String sourceGrnDate;
  final int    sourceGrnLineSerial;
  final String productId;
  final String productDisplay;
  final String? uomId;
  final String? uomLabel;
  final double uomConversionFactor;
  final double grnQty;         // the GRN line's original received qty
  final double rate;
  final String? taxGroupId;
  final double grnTaxAmount;   // the GRN line's own estimated tax (deferred at GRN time)
  final bool   isBilled;       // whether the source GRN has already been billed
  final bool   hasSourcePo;    // whether the source GRN line traces to a PO
  final String? barcode;       // carried forward from the source GRN line, if any
  final String trackingType;   // NONE / BATCH / BATCH_WITH_EXPIRY / SERIAL
  final int?   existingLineSerialNo; // this line's own serial_no if reloaded from a saved return, else null (brand-new line)
  final TextEditingController qtyPackCtrl;
  final TextEditingController qtyLooseCtrl;
  List<_ReturnBatchCandidate>  batchCandidates  = [];
  List<_ReturnSerialCandidate> serialCandidates = [];
  bool candidatesLoaded = false;

  _ReturnLineRow({
    required this.sourceGrnNo,
    required this.sourceGrnDate,
    required this.sourceGrnLineSerial,
    required this.productId,
    required this.productDisplay,
    this.uomId,
    this.uomLabel,
    this.uomConversionFactor = 1,
    required this.grnQty,
    required this.rate,
    this.taxGroupId,
    this.grnTaxAmount = 0,
    required this.isBilled,
    required this.hasSourcePo,
    this.barcode,
    this.trackingType = 'NONE',
    this.existingLineSerialNo,
    double? initialQtyPack,
    double initialQtyLoose = 0,
  }) : qtyPackCtrl = TextEditingController(text: (initialQtyPack ?? grnQty).toStringAsFixed(2)),
       qtyLooseCtrl = TextEditingController(text: initialQtyLoose.toStringAsFixed(2));

  bool get isBatchTracked  => trackingType == 'BATCH' || trackingType == 'BATCH_WITH_EXPIRY';
  bool get isSerialTracked => trackingType == 'SERIAL';

  double get qtyPack  => QuantityText.value(qtyPackCtrl.text);
  double get qtyLoose => QuantityText.value(qtyLooseCtrl.text);
  double get returnQty => qtyPack * uomConversionFactor + qtyLoose;
  double get grossAmount => returnQty * rate;
  double get suggestedTaxAmount => grnQty > 0 ? grnTaxAmount * (returnQty / grnQty) : 0;
  double get batchQtySum => batchCandidates.fold(0.0, (s, b) => s + b.allocatedQty);
  int    get selectedSerialCount => serialCandidates.where((s) => s.selected).length;

  @override
  void dispose() {
    qtyPackCtrl.dispose();
    qtyLooseCtrl.dispose();
    for (final b in batchCandidates) { b.dispose(); }
  }
}

class _ReturnChargeRow implements DisposableRow {
  final String sourceGrnNo;
  final String sourceGrnDate;
  final String chargeId;
  final String chargeName;
  final bool   isTaxable;
  final String? taxId;
  final String nature;
  final String? glAccountId;
  final double taxAmount;
  final TextEditingController amountCtrl;

  _ReturnChargeRow({
    required this.sourceGrnNo,
    required this.sourceGrnDate,
    required this.chargeId,
    required this.chargeName,
    required this.isTaxable,
    this.taxId,
    required this.nature,
    this.glAccountId,
    this.taxAmount = 0,
    required double initialAmount,
  }) : amountCtrl = TextEditingController(text: initialAmount.toStringAsFixed(2));

  double get amount => QuantityText.value(amountCtrl.text);

  @override
  void dispose() => amountCtrl.dispose();
}

class PurchaseReturnEntryScreen extends ConsumerStatefulWidget {
  final String? editReturnNo;
  final String? editReturnDate;
  const PurchaseReturnEntryScreen({super.key, this.editReturnNo, this.editReturnDate});

  @override
  ConsumerState<PurchaseReturnEntryScreen> createState() => _PurchaseReturnEntryScreenState();
}

class _PurchaseReturnEntryScreenState extends ConsumerState<PurchaseReturnEntryScreen>
    with ScreenPermissionMixin<PurchaseReturnEntryScreen>, ScreenHeaderMixin<PurchaseReturnEntryScreen>,
        DeferredRowDisposal<PurchaseReturnEntryScreen> {
  // Entry screen is not itself a menu item — Menu -> List -> Entry pattern.
  @override String get screenName => RouteNames.purchaseReturns;

  @override
  ScreenHeaderInfo buildScreenHeader() {
    final isOffline = ref.read(sessionProvider)?.offlineMode ?? false;
    final canSaveNow     = _status == 'DRAFT' && (_isNew ? canAdd : canEdit);
    final canApproveNow  = !isOffline && _status == 'DRAFT' && canApprove && !_isNew;
    final showDesktopActions = !Responsive.isMobile(context);
    if (!showDesktopActions) {
      return ScreenHeaderInfo(
        title: _returnNo ?? 'New purchase return',
        subtitle: _status == 'DRAFT' ? 'Purchase return · Draft' : 'Purchase return',
        badgeText: _status == 'APPROVED' ? 'Approved' : null,
        badgeColor: _status == 'APPROVED' ? AppColors.positive : null,
        mobileBackgroundColor: pine,
        actions: const [],
      );
    }
    return ScreenHeaderInfo(
      title: _returnNo != null ? 'Purchase Return · $_returnNo' : 'New Purchase Return',
      subtitle: _status != 'APPROVED' ? (_returnNo != null ? 'Draft' : 'Unsaved draft') : null,
      badgeText: _status == 'APPROVED' ? _status : null,
      badgeColor: _status == 'APPROVED' ? AppColors.positive : null,
      trailingBadge: _returnNo != null ? PendingSyncBadge(documentType: 'PURCHASE_RETURN', documentId: _returnNo!) : null,
      actions: showDesktopActions
          ? [
              if (canSaveNow) SakalHeaderActionButton(label: 'Save Draft', icon: Icons.save_outlined, kind: SakalActionKind.save, loading: _saving, onPressed: _busy ? null : () => _saveDraft()),
              if (canApproveNow) SakalHeaderActionButton(label: 'Approve', icon: Icons.check_circle_outline, kind: SakalActionKind.approve, loading: _approving, onPressed: _busy ? null : _approveReturn),
              if (_returnNo != null) SakalHeaderActionButton(label: 'Print', icon: Icons.print_outlined, kind: SakalActionKind.neutral, loading: _printing, onPressed: _printing ? null : _printReturn),
            ]
          : const [],
    );
  }

  @override
  void refreshScreenHeader() {
    if (mounted && ModalRoute.of(context)?.isCurrent != false) super.refreshScreenHeader();
  }

  PurchaseReturnRepository get _ds => ref.read(purchaseReturnRepositoryProvider);

  // ── Header state ─────────────────────────────────────────────────────────
  String?  _returnNo;
  DateTime _returnDate = DateTime.now();
  String   _status     = 'DRAFT';
  String?  _locationId;

  String?  _supplierId;
  String?  _supplierDisplay;

  String?  _returnCurrencyId;
  String?  _returnCurrencyCode;
  final _rateToBaseCtrl  = TextEditingController(text: '1');
  final _rateToLocalCtrl = TextEditingController(text: '1');
  double   get _rateToBase  => QuantityText.parse(_rateToBaseCtrl.text) ?? 1;
  double   get _rateToLocal => QuantityText.parse(_rateToLocalCtrl.text) ?? 1;

  final _taxableAmountCtrl = TextEditingController(text: '0');
  final _taxAmountCtrl     = TextEditingController(text: '0');
  double get _taxableAmount => QuantityText.value(_taxableAmountCtrl.text);
  double get _taxAmount     => QuantityText.value(_taxAmountCtrl.text);
  String? _reason;
  List<String> _reasons = [];
  final _remarksCtrl = TextEditingController();

  // ── GRN picker + lines/charges ────────────────────────────────────────────
  List<Map<String, dynamic>> _suppliers   = [];
  List<Map<String, dynamic>> _pendingGrns = [];
  List<Map<String, dynamic>> _users       = [];
  // Resolved once in _init (against _users, already loaded before it) —
  // print's "Prepared By"/"Authorised Signatory" data supply.
  String? _preparedByName;
  String? _authorisedByName;
  Set<String> _fullyReturnedGrnKeys = {};
  final Set<String> _selectedGrnKeys = {};
  final List<_ReturnLineRow> _lines = [];
  final List<_ReturnChargeRow> _charges = [];

  String _grnKey(Map<String, dynamic> g) => '${g['grn_no']}|${g['grn_date']}';

  bool    _loading = true;
  String? _error;
  String? _actionError;
  bool    _saving    = false;
  bool    _approving = false;
  bool    _loadingGrns = false;
  bool    _printing  = false;

  // ── Posted Journal Entries — a return can post BOTH a JV and an SDN ──────
  List<Map<String, dynamic>> _postedVouchers = [];
  final Map<String, List<Map<String, dynamic>>> _voucherLines = {};
  bool _loadingVoucherLines = false;

  bool get _isNew => _returnNo == null;

  // Phone state. _dirty: something changed since the last load or save.
  bool _dirty = false;
  bool _alertOpen = false;
  // A GRN's lines are being fetched after a tick; other ticks wait.
  bool _ticking = false;
  int  _loadVersion = 0;
  void _updatePhone(VoidCallback update) => setState(update);
  bool get _busy => _saving || _approving || _loadingGrns || _ticking;
  bool get _editable => _status == 'DRAFT' && (_isNew ? canAdd : canEdit);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  @override
  void dispose() {
    _rateToBaseCtrl.dispose();
    _rateToLocalCtrl.dispose();
    _taxableAmountCtrl.dispose();
    _taxAmountCtrl.dispose();
    _remarksCtrl.dispose();
    for (final l in _lines) { l.dispose(); }
    for (final c in _charges) { c.dispose(); }
    disposeDeferredRows();
    super.dispose();
  }

  Future<void> _init() async {
    final version = ++_loadVersion;
    final session = ref.read(sessionProvider)!;
    setState(() { _loading = true; _error = null; });
    try {
      _locationId = session.locationId;
      _suppliers = await _ds.getSuppliersWithApprovedGrns(
          clientId: session.clientId, companyId: session.companyId);
      final reasonRows = await _ds.getCommonMastersByType(
          clientId: session.clientId, companyId: session.companyId, typeKey: 'PURCHASE_RETURN_REASON');
      _reasons = reasonRows.map((r) => r['description'] as String).toList();
      _users = await _ds.getUsers(clientId: session.clientId, companyId: session.companyId);

      // Falls back to the local _returnNo/_returnDate (not just
      // widget.editReturnNo/editReturnDate) so a re-fetch after
      // Approve/Save-then-Approve on a brand-new return -- where the widget
      // itself was built with editReturnNo: null and never gets rebuilt
      // with the newly-assigned number -- still actually reloads the
      // header and picks up the new status. Without this, _status stayed
      // stuck on 'DRAFT' after a successful Approve in the same session,
      // leaving Save Draft/Approve visible on an already-approved return.
      final effectiveReturnNo = widget.editReturnNo ?? _returnNo;
      if (effectiveReturnNo != null) {
        final header = await _ds.getHeader(
          clientId: session.clientId, companyId: session.companyId,
          returnNo: effectiveReturnNo, returnDate: widget.editReturnDate ?? _fmtDate(_returnDate),
        );
        if (version != _loadVersion) return;
        if (header == null) {
          if (mounted) setState(() { _loading = false; _error = 'This purchase return could not be found. It may have been removed.'; });
          return;
        }
        {
          _returnNo           = header.returnNo;
          _returnDate         = DateTime.parse(header.returnDate);
          _status             = header.status;
          _locationId         = header.locationId;
          _supplierId         = header.supplierId;
          _supplierDisplay    = header.supplierName != null ? '[${header.supplierCode}] ${header.supplierName}' : '';
          _returnCurrencyId   = header.returnCurrencyId;
          _returnCurrencyCode = header.returnCurrencyCode;
          _rateToBaseCtrl.text  = header.rateToBase.toString();
          _rateToLocalCtrl.text = header.rateToLocal.toString();
          _taxableAmountCtrl.text = header.taxableAmount.toString();
          _taxAmountCtrl.text     = header.taxAmount.toString();
          _reason             = header.reason;
          _remarksCtrl.text   = header.remarks ?? '';
          _preparedByName   = _resolveUserName(header.createdBy);
          _authorisedByName = _resolveUserName(header.approvedBy);

          if (_supplierId != null) {
            _pendingGrns = await _ds.getGrnsForSupplier(
              clientId: session.clientId, companyId: session.companyId, supplierId: _supplierId!,
            );
            _fullyReturnedGrnKeys = await _ds.getFullyReturnedGrnKeys(
              clientId: session.clientId, companyId: session.companyId,
            );
          }

          await _loadExistingLinesAndCharges(session);
        }
      }
      if (!mounted || version != _loadVersion) return;
      setState(() { _loading = false; _dirty = false; });
      if (_status == 'APPROVED') {
        unawaited(_loadPostedVouchers());
      }
    } catch (e, st) {
      AppLogger.error('PurchaseReturnLoad', e, st);
      if (mounted && version == _loadVersion) {
        setState(() { _loading = false; _error = ErrorPresenter.format(e, action: 'load this purchase return'); });
      }
    }
  }

  /// Reloads this return's own previously-saved lines/charges — needed both
  /// to re-open a DRAFT for further editing and to display an APPROVED
  /// return (view + print). Each saved line only stores its own qty/product/
  /// source-GRN reference (rid_purchase_return_lines) — the rest of the
  /// display data (product name, UOM, rate, tax group, whether the GRN is
  /// billed/traces to a PO) is looked up fresh from the source GRN's own
  /// lines, same data getGrnLines already returns when a GRN is freshly
  /// picked, so both code paths end up with an identically-shaped row.
  /// The GRN line's own `rate` is the GROSS per-unit price, before any
  /// line-level discount — using it directly here would credit the supplier
  /// for more than they were actually billed for the returned units. Derives
  /// the net-of-discount, net-of-tax unit price the same way GRN's own
  /// landed-cost fix does: (final_amount - tax_amount) / base_qty, since
  /// final_amount is already net-of-discount + tax and both are already
  /// fetched by getGrnLines. Never includes the GRN's apportioned charge —
  /// that's handled separately by this screen's own Additional Charges
  /// section, already proportional to the returned quantity.
  static double _netUnitRate(Map<String, dynamic> gl) {
    final baseQty = (gl['base_qty'] as num? ?? 0).toDouble();
    final finalNum = gl['final_amount'] as num?;
    // Without the GRN's own net amount the gross rate is the safe value; a
    // missing final_amount once worked out as (0 - tax) / qty, a negative rate.
    if (baseQty <= 0 || finalNum == null) return (gl['rate'] as num? ?? 0).toDouble();
    final finalAmount = finalNum.toDouble();
    final taxAmount = (gl['tax_amount'] as num? ?? 0).toDouble();
    return (finalAmount - taxAmount) / baseQty;
  }

  Future<void> _loadExistingLinesAndCharges(UserSession session) async {
    final savedLines = await _ds.getReturnLines(
      clientId: session.clientId, companyId: session.companyId,
      returnNo: _returnNo!, returnDate: _fmtDate(_returnDate),
    );

    // This function previously only ever appended — fine the first time
    // _init() runs, but _init() is also called a SECOND time after a
    // successful Approve (to pick up the new status), which would
    // silently duplicate every already-loaded line/charge on screen.
    _lines.forEach(deferRowDisposal);
    _charges.forEach(deferRowDisposal);
    _lines.clear();
    _charges.clear();
    _selectedGrnKeys.clear();

    if (savedLines.isEmpty) return;

    final grnKeys = <String>{};
    for (final l in savedLines) { grnKeys.add('${l['source_grn_no']}|${l['source_grn_date']}'); }

    final grnLinesByKey = <String, List<Map<String, dynamic>>>{};
    for (final key in grnKeys) {
      final parts = key.split('|');
      grnLinesByKey[key] = await _ds.getGrnLines(
        clientId: session.clientId, companyId: session.companyId, grnNo: parts[0], grnDate: parts[1],
      );
    }

    final newLines = <_ReturnLineRow>[];
    for (final sl in savedLines) {
      final grnNo   = sl['source_grn_no'] as String;
      final grnDate = sl['source_grn_date'] as String;
      final key     = '$grnNo|$grnDate';
      final grn     = _pendingGrns.firstWhere(
        (g) => g['grn_no'] == grnNo && g['grn_date'] == grnDate,
        orElse: () => const {},
      );
      final isBilled = grn['billed_invoice_no'] != null;
      final gl = (grnLinesByKey[key] ?? const []).firstWhere(
        (g) => g['serial_no'] == sl['source_grn_line_serial'],
        orElse: () => const {},
      );
      final product = gl['product'] as Map<String, dynamic>?;
      final uom     = gl['uom'] as Map<String, dynamic>?;
      final row = _ReturnLineRow(
        sourceGrnNo: grnNo, sourceGrnDate: grnDate,
        sourceGrnLineSerial: sl['source_grn_line_serial'] as int,
        productId: sl['product_id'] as String,
        productDisplay: product != null ? '[${product['product_code']}] ${product['product_name']}' : '',
        uomId: gl['uom_id'] as String?,
        uomLabel: uom?['description'] as String?,
        uomConversionFactor: (gl['uom_conversion_factor'] as num? ?? 1).toDouble(),
        grnQty: (gl['base_qty'] as num? ?? 0).toDouble(),
        rate: _netUnitRate(gl),
        taxGroupId: gl['tax_group_id'] as String?,
        grnTaxAmount: (gl['tax_amount'] as num? ?? 0).toDouble(),
        isBilled: isBilled,
        hasSourcePo: gl['source_po_order_no'] != null,
        barcode: gl['barcode'] as String?,
        trackingType: product?['tracking_type'] as String? ?? 'NONE',
        existingLineSerialNo: sl['serial_no'] as int,
        initialQtyPack: (sl['qty_pack'] as num? ?? sl['base_qty'] as num? ?? 0).toDouble(),
        initialQtyLoose: (sl['qty_loose'] as num? ?? 0).toDouble(),
      );
      _lines.add(row);
      newLines.add(row);
      _selectedGrnKeys.add(key);
    }

    final savedCharges = await _ds.getReturnCharges(
      clientId: session.clientId, companyId: session.companyId,
      returnNo: _returnNo!, returnDate: _fmtDate(_returnDate),
    );
    for (final sc in savedCharges) {
      _charges.add(_ReturnChargeRow(
        sourceGrnNo: sc['source_grn_no'] as String? ?? '',
        sourceGrnDate: sc['source_grn_date'] as String? ?? '',
        chargeId: sc['charge_id'] as String,
        chargeName: sc['charge_name'] as String,
        isTaxable: sc['is_taxable'] as bool? ?? false,
        taxId: sc['tax_id'] as String?,
        nature: sc['nature'] as String? ?? 'ADD',
        glAccountId: sc['gl_account_id'] as String?,
        taxAmount: (sc['tax_amount'] as num? ?? 0).toDouble(),
        initialAmount: (sc['amount'] as num? ?? 0).toDouble(),
      ));
    }

    for (final row in newLines) {
      if (row.isBatchTracked || row.isSerialTracked) unawaited(_loadCandidates(row));
    }
  }

  Future<void> _loadPostedVouchers() async {
    final session = ref.read(sessionProvider)!;
    setState(() => _loadingVoucherLines = true);
    try {
      final vouchers = await _ds.getPostedVouchers(
        clientId: session.clientId, companyId: session.companyId, returnNo: _returnNo!,
      );
      final lines = <String, List<Map<String, dynamic>>>{};
      for (final v in vouchers) {
        lines[v['trans_no'] as String] = await _ds.getPostedVoucherLines(
          clientId: session.clientId, companyId: session.companyId,
          voucherNo: v['trans_no'] as String, voucherDate: v['trans_date'] as String,
        );
      }
      if (mounted) {
        setState(() {
          _postedVouchers = vouchers;
          _voucherLines
            ..clear()
            ..addAll(lines);
          _loadingVoucherLines = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _loadingVoucherLines = false);
    }
  }

  // ── Supplier selection ────────────────────────────────────────────────────

  Future<void> _onSupplierSelected(Map<String, dynamic> supplier) async {
    if (_busy || !_editable) return;
    setState(() {
      _dirty = true;
      _supplierId      = supplier['id'] as String;
      _supplierDisplay = '[${supplier['account_code']}] ${supplier['account_name']}';
      _selectedGrnKeys.clear();
      _returnCurrencyId   = null;
      _returnCurrencyCode = null;
      _lines.forEach(deferRowDisposal);
      _charges.forEach(deferRowDisposal);
      _lines.clear();
      _charges.clear();
      _pendingGrns = [];
      _loadingGrns = true;
    });
    final session = ref.read(sessionProvider)!;
    try {
      final rows = await _ds.getGrnsForSupplier(
        clientId: session.clientId, companyId: session.companyId, supplierId: _supplierId!,
      );
      final fullyReturned = await _ds.getFullyReturnedGrnKeys(
        clientId: session.clientId, companyId: session.companyId,
      );
      if (mounted && _supplierId == supplier['id']) {
        setState(() { _pendingGrns = rows; _fullyReturnedGrnKeys = fullyReturned; _loadingGrns = false; });
      }
    } catch (e, st) {
      AppLogger.error('PurchaseReturnLoadGrns', e, st);
      if (mounted) { setState(() => _loadingGrns = false); _showSnack(ErrorPresenter.format(e, action: 'load GRNs'), color: AppColors.negative); }
    }
  }

  List<Map<String, dynamic>> get _selectableGrns => _returnCurrencyId == null
      ? _pendingGrns
      : _pendingGrns.where((g) => g['grn_currency_id'] == _returnCurrencyId).toList();

  // ── GRN checkbox toggle ───────────────────────────────────────────────────

  Future<void> _toggleGrn(Map<String, dynamic> grn, bool checked) async {
    if (_busy || !_editable) return;
    final session = ref.read(sessionProvider)!;
    final grnNo   = grn['grn_no'] as String;
    final grnDate = grn['grn_date'] as String;
    final isBilled = grn['billed_invoice_no'] != null;

    if (checked) {
      if (_selectedGrnKeys.contains(_grnKey(grn))) return;
      setState(() {
        _dirty = true;
        _ticking = true;
        _selectedGrnKeys.add(_grnKey(grn));
        if (_returnCurrencyId == null) {
          _returnCurrencyId   = grn['grn_currency_id'] as String?;
          final currency = grn['currency'] as Map<String, dynamic>?;
          _returnCurrencyCode = currency?['currency_id'] as String?;
          // Default to the FIRST selected GRN's own confirmed rate rather
          // than leaving the field's literal '1' default — same rate-
          // inheritance convention already used by GRN's own Against-PO
          // consolidation and Purchase Bill (see CLAUDE.md "Rate
          // inheritance"). Without this, every return silently posted its
          // base-currency GL lines at rate 1 regardless of the GRN's real
          // currency, a real bug found live leaving the Supplier/Stock/VAT
          // accounts un-zeroed in base currency after a full return.
          final grnRateToBase  = (grn['rate_to_base'] as num?)?.toDouble();
          final grnRateToLocal = (grn['rate_to_local'] as num?)?.toDouble();
          if (grnRateToBase != null) _rateToBaseCtrl.text = grnRateToBase.toString();
          if (grnRateToLocal != null) _rateToLocalCtrl.text = grnRateToLocal.toString();
        }
      });
      try {
        final grnLines   = await _ds.getGrnLines(clientId: session.clientId, companyId: session.companyId, grnNo: grnNo, grnDate: grnDate);
        final grnCharges = await _ds.getGrnCharges(clientId: session.clientId, companyId: session.companyId, grnNo: grnNo, grnDate: grnDate);
        // Only what's still returnable should be suggested — a GRN line may
        // already have been partially returned in an earlier, separate
        // Purchase Return document. Same "APPROVED returns only" definition
        // fn_approve_purchase_return itself enforces server-side.
        final alreadyReturned = await _ds.getAlreadyReturnedQtyByGrnLine(clientId: session.clientId, companyId: session.companyId, grnNo: grnNo, grnDate: grnDate);
        if (!mounted) return;
        // Changing the supplier clears the ticks, so a stale answer is dropped.
        if (!_selectedGrnKeys.contains(_grnKey(grn))) {
          setState(() => _ticking = false);
          return;
        }
        final newLines = <_ReturnLineRow>[];
        setState(() {
          _ticking = false;
          for (final gl in grnLines) {
            final product = gl['product'] as Map<String, dynamic>?;
            final uom     = gl['uom'] as Map<String, dynamic>?;
            final grnLineQty = (gl['base_qty'] as num? ?? 0).toDouble();
            final remainingQty = (grnLineQty - (alreadyReturned[gl['serial_no'] as int] ?? 0)).clamp(0, grnLineQty);
            final row = _ReturnLineRow(
              sourceGrnNo: grnNo, sourceGrnDate: grnDate,
              sourceGrnLineSerial: gl['serial_no'] as int,
              initialQtyPack: remainingQty.toDouble(),
              productId: gl['product_id'] as String,
              productDisplay: product != null ? '[${product['product_code']}] ${product['product_name']}' : '',
              uomId: gl['uom_id'] as String?,
              uomLabel: uom?['description'] as String?,
              uomConversionFactor: (gl['uom_conversion_factor'] as num? ?? 1).toDouble(),
              grnQty: (gl['base_qty'] as num? ?? 0).toDouble(),
              rate: _netUnitRate(gl),
              taxGroupId: gl['tax_group_id'] as String?,
              grnTaxAmount: (gl['tax_amount'] as num? ?? 0).toDouble(),
              isBilled: isBilled,
              hasSourcePo: gl['source_po_order_no'] != null,
              barcode: gl['barcode'] as String?,
              trackingType: product?['tracking_type'] as String? ?? 'NONE',
            );
            _lines.add(row);
            newLines.add(row);
          }
          for (final gc in grnCharges) {
            _charges.add(_ReturnChargeRow(
              sourceGrnNo: grnNo, sourceGrnDate: grnDate,
              chargeId: gc['charge_id'] as String,
              chargeName: gc['charge_name'] as String,
              isTaxable: gc['is_taxable'] as bool? ?? false,
              taxId: gc['tax_id'] as String?,
              nature: gc['nature'] as String? ?? 'ADD',
              glAccountId: gc['gl_account_id'] as String?,
              taxAmount: (gc['tax_amount'] as num? ?? 0).toDouble(),
              initialAmount: (gc['amount'] as num? ?? 0).toDouble(),
            ));
          }
        });
        _recomputeTotals();
        for (final row in newLines) {
          if (row.isBatchTracked || row.isSerialTracked) unawaited(_loadCandidates(row));
        }
      } catch (e, st) {
        AppLogger.error('PurchaseReturnLoadGrnLines', e, st);
        if (mounted) {
          // Untick it again: a ticked GRN with no lines would save nothing.
          setState(() {
            _ticking = false;
            _selectedGrnKeys.remove(_grnKey(grn));
            if (_selectedGrnKeys.isEmpty) { _returnCurrencyId = null; _returnCurrencyCode = null; }
          });
          _showSnack(ErrorPresenter.format(e, action: 'load GRN lines'), color: AppColors.negative);
        }
      }
    } else {
      setState(() {
        _dirty = true;
        _selectedGrnKeys.remove(_grnKey(grn));
        _lines.removeWhere((l) { if (l.sourceGrnNo == grnNo && l.sourceGrnDate == grnDate) { deferRowDisposal(l); return true; } return false; });
        _charges.removeWhere((c) { if (c.sourceGrnNo == grnNo && c.sourceGrnDate == grnDate) { deferRowDisposal(c); return true; } return false; });
        if (_selectedGrnKeys.isEmpty) { _returnCurrencyId = null; _returnCurrencyCode = null; }
      });
      _recomputeTotals();
    }
  }

  void _removeLine(_ReturnLineRow row) {
    if (_busy || !_editable) return;
    setState(() { _lines.remove(row); _dirty = true; });
    deferRowDisposal(row);
    _recomputeTotals();
  }

  /// Fetches this line's batch/serial candidates (what the source GRN line
  /// originally received) plus each one's CURRENT balance/status — a UX
  /// hint only, so the user doesn't attempt an over-return that would just
  /// fail server-side (fn_post_stock_movement's strict check, migration 063).
  /// When row.existingLineSerialNo is set (reloading a saved return), also
  /// pre-fills each candidate with what was actually saved before.
  Future<void> _loadCandidates(_ReturnLineRow row) async {
    final session = ref.read(sessionProvider)!;
    try {
      if (row.isBatchTracked) {
        final rows = await _ds.getGrnLineBatches(
          clientId: session.clientId, companyId: session.companyId,
          grnNo: row.sourceGrnNo, grnDate: row.sourceGrnDate, lineSerial: row.sourceGrnLineSerial,
        );
        Map<String, num> savedByBatch = const {};
        if (row.existingLineSerialNo != null) {
          final saved = await _ds.getReturnLineBatches(
            clientId: session.clientId, companyId: session.companyId,
            returnNo: _returnNo!, returnDate: _fmtDate(_returnDate), lineSerial: row.existingLineSerialNo!,
          );
          savedByBatch = {for (final s in saved) (s['batch_no'] as String): (s['base_qty'] as num? ?? 0)};
        }
        final candidates = <_ReturnBatchCandidate>[];
        for (final b in rows) {
          final c = _ReturnBatchCandidate(
            batchNo: b['batch_no'] as String,
            expiryDate: b['expiry_date'] as String?,
            manufacturingDate: b['manufacturing_date'] as String?,
            receivedQty: (b['base_qty'] as num? ?? 0).toDouble(),
          );
          c.availableBalance = await _ds.getBatchBalance(
            clientId: session.clientId, companyId: session.companyId,
            locationId: _locationId!, productId: row.productId, batchNo: c.batchNo,
          );
          c.balanceKnown = true;
          final saved = savedByBatch[c.batchNo];
          if (saved != null) c.qtyCtrl.text = saved.toDouble().toStringAsFixed(2);
          candidates.add(c);
        }
        if (!mounted || !_lines.contains(row)) { for (final c in candidates) { c.dispose(); } return; }
        setState(() { row.batchCandidates = candidates; row.candidatesLoaded = true; });
      } else if (row.isSerialTracked) {
        final rows = await _ds.getGrnLineSerials(
          clientId: session.clientId, companyId: session.companyId,
          grnNo: row.sourceGrnNo, grnDate: row.sourceGrnDate, lineSerial: row.sourceGrnLineSerial,
        );
        Set<String> savedSerials = const {};
        if (row.existingLineSerialNo != null) {
          final saved = await _ds.getReturnLineSerials(
            clientId: session.clientId, companyId: session.companyId,
            returnNo: _returnNo!, returnDate: _fmtDate(_returnDate), lineSerial: row.existingLineSerialNo!,
          );
          savedSerials = saved.map((s) => s['serial_no'] as String).toSet();
        }
        final candidates = <_ReturnSerialCandidate>[];
        for (final s in rows) {
          final serialNo = s['serial_no'] as String;
          final status = await _ds.getSerialStatus(
            clientId: session.clientId, companyId: session.companyId,
            locationId: _locationId!, productId: row.productId, serialNo: serialNo,
          );
          candidates.add(_ReturnSerialCandidate(serialNo: serialNo, status: status)..selected = savedSerials.contains(serialNo));
        }
        if (mounted) setState(() { row.serialCandidates = candidates; row.candidatesLoaded = true; });
      }
    } catch (e, st) {
      AppLogger.error('PurchaseReturnLoadBatchSerial', e, st);
      if (mounted) _showSnack(ErrorPresenter.format(e, action: 'load batch/serial data for "${row.productDisplay}"'), color: AppColors.negative);
    }
  }

  /// Unlike GRN's own _batchSerialError (which allows leaving a line
  /// un-split at draft stage, since a GRN can still be edited later),
  /// Purchase Return REQUIRES a full batch/serial allocation whenever
  /// returnQty > 0 — a return's whole point is reversing a specific,
  /// identifiable lot/unit, and leaving it unallocated would silently fall
  /// through fn_approve_purchase_return's v_has_batches/v_has_serials check
  /// into the plain aggregate stock movement, which is exactly the weaker,
  /// flag-gated check the strict per-batch/serial rule (migration 063) was
  /// built to bypass.
  String? _batchSerialError(_ReturnLineRow row) {
    if (row.returnQty <= 0) return null;
    if (row.isBatchTracked) {
      if (row.batchCandidates.isEmpty) return 'No batches found for "${row.productDisplay}" on GRN ${row.sourceGrnNo}.';
      for (final b in row.batchCandidates) {
        if (b.allocatedQty > b.receivedQty + 0.0001) {
          return 'Batch ${b.batchNo} of "${row.productDisplay}" received only ${b.receivedQty.toStringAsFixed(2)} '
              'on GRN ${row.sourceGrnNo}, but ${b.allocatedQty.toStringAsFixed(2)} is being returned.';
        }
      }
      final short = BatchStock.overAllocated([
        for (final b in row.batchCandidates)
          (row.productId, b.batchNo, 'batch ${b.batchNo} of "${row.productDisplay}"', b.allocatedQty,
              b.balanceKnown ? b.availableBalance : null),
      ]);
      if (short != null) return short;
      if ((row.batchQtySum - row.returnQty).abs() > 0.0001) {
        return 'Batch quantities for "${row.productDisplay}" total ${row.batchQtySum.toStringAsFixed(2)} '
            'but the return quantity is ${row.returnQty.toStringAsFixed(2)}.';
      }
    } else if (row.isSerialTracked) {
      if (row.serialCandidates.isEmpty) return 'No serial numbers found for "${row.productDisplay}" on GRN ${row.sourceGrnNo}.';
      if (row.selectedSerialCount != row.returnQty.round() || (row.returnQty - row.returnQty.roundToDouble()).abs() > 0.0001) {
        return 'Serial numbers selected for "${row.productDisplay}" (${row.selectedSerialCount}) must match the return quantity '
            '(${row.returnQty.toStringAsFixed(2)}).';
      }
    }
    return null;
  }

  /// A line's return qty can never exceed what that GRN line originally
  /// received — found live: the qty field had no upper bound at all.
  /// This is a basic client-side sanity check only; the authoritative check
  /// (cumulative across every other APPROVED return against the same GRN
  /// line, not just this one document) is fn_approve_purchase_return's own
  /// RETURN_QTY_EXCEEDS_RECEIVED, still enforced server-side at Approve.
  String? _qtyError(_ReturnLineRow row) {
    if (row.returnQty < 0) return 'Return qty for "${row.productDisplay}" cannot be negative.';
    if (row.returnQty > row.grnQty + 0.0001) {
      return 'Return qty for "${row.productDisplay}" (${row.returnQty.toStringAsFixed(2)}) '
          'cannot exceed what GRN ${row.sourceGrnNo} received (${row.grnQty.toStringAsFixed(2)}).';
    }
    return null;
  }

  /// Suggested taxable/tax totals — computed fresh from the GRN lines' own
  /// rate/tax data (never derived from a Bill's posted totals), so this
  /// works identically whether a GRN was billed alone or with others.
  /// Always overwrites the fields (same precedent as Purchase Bill's own
  /// _recomputeDefaults) — the user re-validates against the real debit
  /// note after every GRN/qty change.
  void _recomputeTotals() {
    final taxable = _lines.fold(0.0, (s, l) => s + l.grossAmount);
    // Only a BILLED line has real posted VAT to reverse -- an unbilled
    // GRN's own tax_amount is just the still-deferred GR/IR estimate (see
    // fn_approve_purchase_return's own NO_BILLED_LINES_FOR_TAX guard,
    // which checks the identical billed-only condition server-side).
    // Summing every line regardless of isBilled left a return that only
    // touches unbilled GRNs with a non-zero suggested tax_amount and no
    // way to approve it -- a real bug, not the backend guard being wrong.
    final tax = _lines.where((l) => l.isBilled).fold(0.0, (s, l) => s + l.suggestedTaxAmount);
    setState(() {
      _taxableAmountCtrl.text = taxable.toStringAsFixed(2);
      _taxAmountCtrl.text     = tax.toStringAsFixed(2);
    });
  }

  // ── Save / Approve ────────────────────────────────────────────────────────

  Future<bool> _saveDraft() async {
    if (_busy || !_editable) return false;
    final badNumber = QuantityText.problem([
      ('Rate to base', 'this return', _rateToBaseCtrl.text),
      ('Rate to local', 'this return', _rateToLocalCtrl.text),
      ('Taxable amount', 'this return', _taxableAmountCtrl.text),
      ('VAT / tax amount', 'this return', _taxAmountCtrl.text),
      for (final l in _lines) ...[
        ('Return quantity', l.productDisplay, l.qtyPackCtrl.text),
        ('Loose quantity', l.productDisplay, l.qtyLooseCtrl.text),
        for (final b in l.batchCandidates) ('Batch ${b.batchNo} quantity', l.productDisplay, b.qtyCtrl.text),
      ],
      for (final c in _charges) ('Amount', c.chargeName, c.amountCtrl.text),
    ]);
    if (badNumber != null) { _showSnack(badNumber, color: AppColors.negative); return false; }
    if (_rateToBase <= 0 || _rateToLocal <= 0) {
      _showSnack('Exchange rates must be more than zero.', color: AppColors.negative);
      return false;
    }
    if (_supplierId == null) { _showSnack('Select a supplier.', color: AppColors.negative); return false; }
    if (_lines.where((l) => l.returnQty > 0).isEmpty) { _showSnack('Enter a return quantity for at least one line.', color: AppColors.negative); return false; }

    for (final l in _lines) {
      final qtyErr = _qtyError(l);
      if (qtyErr != null) { _showSnack(qtyErr, color: AppColors.negative); return false; }
      final err = _batchSerialError(l);
      if (err != null) { _showSnack(err, color: AppColors.negative); return false; }
    }
    // Real bug found live (Sales Order/Quotation) applies here too: a
    // charge's Amount field accepted a negative number with no check.
    for (final c in _charges) {
      if (c.amount < 0) { _showSnack('${c.chargeName}: amount cannot be negative.', color: AppColors.negative); return false; }
    }

    setState(() { _saving = true; _actionError = null; });
    final session = ref.read(sessionProvider)!;
    try {
      final returnableLines = _lines.where((l) => l.returnQty > 0).toList();
      final batches = <Map<String, dynamic>>[];
      final serials = <Map<String, dynamic>>[];
      for (var i = 0; i < returnableLines.length; i++) {
        final l = returnableLines[i];
        final lineSerial = i + 1;
        if (l.isBatchTracked) {
          for (final b in l.batchCandidates.where((b) => b.allocatedQty > 0)) {
            batches.add({
              'line_serial': lineSerial,
              'batch_no':    b.batchNo,
              'expiry_date': b.expiryDate,
              'manufacturing_date': b.manufacturingDate,
              'qty_pack':    b.allocatedQty,
              'qty_loose':   0,
              'base_qty':    b.allocatedQty,
            });
          }
        } else if (l.isSerialTracked) {
          for (final s in l.serialCandidates.where((s) => s.selected)) {
            serials.add({'line_serial': lineSerial, 'serial_no': s.serialNo});
          }
        }
      }

      final header = {
        'client_id':           session.clientId,
        'company_id':          session.companyId,
        'location_id':         _locationId,
        'return_no':           _returnNo,
        'return_date':         _fmtDate(_returnDate),
        'supplier_id':         _supplierId,
        'return_currency_id':  _returnCurrencyId,
        'rate_to_base':        _rateToBase,
        'rate_to_local':       _rateToLocal,
        'taxable_amount':      _taxableAmount,
        'tax_amount':          _taxAmount,
        'return_total':        _taxableAmount + _taxAmount,
        'reason':              _reason ?? '',
        'remarks':             _remarksCtrl.text.trim(),
      };
      final lines = returnableLines.asMap().entries.map((e) => {
        'serial_no':              e.key + 1,
        'source_grn_no':          e.value.sourceGrnNo,
        'source_grn_date':        e.value.sourceGrnDate,
        'source_grn_line_serial': e.value.sourceGrnLineSerial,
        'product_id':             e.value.productId,
        'uom_id':                 e.value.uomId,
        'uom_conversion_factor':  e.value.uomConversionFactor,
        'qty_pack':               e.value.qtyPack,
        'qty_loose':              e.value.qtyLoose,
        'base_qty':               e.value.returnQty,
        'rate':                   e.value.rate,
        'tax_group_id':           e.value.taxGroupId,
        'gross_amount':           e.value.grossAmount,
        'tax_amount':             e.value.suggestedTaxAmount,
        'final_amount':           e.value.grossAmount + e.value.suggestedTaxAmount,
        'barcode':                e.value.barcode ?? '',
      }).toList();
      final charges = _charges.asMap().entries.map((e) => {
        'serial_no':       e.key + 1,
        'charge_id':       e.value.chargeId,
        'charge_name':     e.value.chargeName,
        'is_taxable':      e.value.isTaxable,
        'tax_id':          e.value.taxId,
        'nature':          e.value.nature,
        'gl_account_id':   e.value.glAccountId,
        'amount':          e.value.amount,
        'tax_amount':      e.value.taxAmount,
        'source_grn_no':   e.value.sourceGrnNo,
        'source_grn_date': e.value.sourceGrnDate,
      }).toList();

      if (session.offlineMode) {
        // queueDraft re-uses the pending entry when a LOCAL draft is saved
        // again; enqueue() queued a second copy on every offline save.
        final repository = _ds;
        final localId = await ref.read(syncEngineProvider).queueDraft(
          documentType: 'PURCHASE_RETURN',
          numberField:  'return_no',
          endpoint:     '/rpc/fn_save_purchase_return',
          payload:      {'p_header': header, 'p_lines': lines, 'p_batches': batches, 'p_serials': serials, 'p_charges': charges, 'p_user_id': session.userId},
          cache: (id) => repository.cacheReturnLocally(effectiveReturnNo: id, header: header, lines: lines, batches: batches, serials: serials, charges: charges),
        );
        if (mounted) {
          setState(() { _returnNo = localId; _saving = false; _dirty = false; });
          _showSnack('Saved offline — will sync when online.', color: AppColors.secondary);
          return true;
        }
      } else {
        final returnNo = await _ds.save(header: header, lines: lines, batches: batches, serials: serials, charges: charges, userId: session.userId);
        unawaited(_ds.cacheReturnLocally(effectiveReturnNo: returnNo, header: header, lines: lines, batches: batches, serials: serials, charges: charges));
        if (mounted) {
          setState(() { _returnNo = returnNo; _saving = false; _dirty = false; });
          _showSnack('Purchase Return $returnNo saved.', color: AppColors.positive);
        }
      }
      return true;
    } catch (e, st) {
      AppLogger.error('PurchaseReturnSave', e, st);
      if (mounted) setState(() { _saving = false; _actionError = ErrorPresenter.format(e, action: 'save this purchase return'); });
      return false;
    }
  }

  Future<void> _approveReturn() async {
    if (_busy || _returnNo == null || !canApprove || _status != 'DRAFT') return;
    if (ref.read(sessionProvider)?.offlineMode ?? false) return;
    final phone = Responsive.isMobile(context);

    // Plain if/else: the dialog's context is never used after an await.
    final bool? confirmed;
    if (phone) {
      confirmed = await _confirmApproval();
    } else {
      confirmed = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('Approve Purchase Return'),
          content: const Text('Once approved, stock will be reduced and the Accrual/Supplier/VAT reversal will be posted '
              'to Finance. This return can no longer be edited. Continue?'),
          actions: [
            TextButton(onPressed: () => Navigator.of(context, rootNavigator: true).pop(false), child: const Text('Cancel')),
            FilledButton(
              onPressed: () => Navigator.of(context, rootNavigator: true).pop(true),
              style: FilledButton.styleFrom(backgroundColor: AppColors.secondary),
              child: const Text('Approve'),
            ),
          ],
        ),
      );
    }
    if (confirmed != true || !mounted || _busy) return;

    var reopenPo = false;
    if (_lines.any((l) => l.hasSourcePo && l.returnQty > 0)) {
      final bool? reopen;
      if (phone) {
        reopen = await _askReopenPo();
      } else {
        reopen = await showDialog<bool>(
          context: context,
          builder: (_) => AlertDialog(
            title: const Text('Reopen Purchase Order?'),
            content: const Text('One or more returned lines came from a Purchase Order. Reopen it so it becomes eligible '
                'for further GRNs again? (Received quantity is adjusted either way — this only affects whether the PO\'s '
                'own status re-opens.)'),
            actions: [
              TextButton(onPressed: () => Navigator.of(context, rootNavigator: true).pop(false), child: const Text('No')),
              FilledButton(onPressed: () => Navigator.of(context, rootNavigator: true).pop(true), child: const Text('Yes, Reopen')),
            ],
          ),
        );
      }
      if (!mounted) return;
      reopenPo = reopen ?? false;
    }

    // Approval posts the SAVED return, so what is on screen is saved first —
    // approving used to send the older server copy when edits were unsaved.
    // A user who may approve but not edit approves the saved return; their
    // fields are locked, so there is nothing unsaved.
    if (_editable && !await _saveDraft()) return;
    if (!mounted) return;

    final session = ref.read(sessionProvider)!;
    setState(() { _approving = true; _actionError = null; });
    try {
      await _ds.approve(
        clientId: session.clientId, companyId: session.companyId,
        returnNo: _returnNo!, returnDate: _fmtDate(_returnDate),
        reopenPo: reopenPo, approvedBy: session.userId,
      );
      if (mounted) {
        // Set directly: _init() reports its own load errors in _error, so
        // the status must not depend on that reload succeeding.
        setState(() { _status = 'APPROVED'; _approving = false; });
        _showSnack('Purchase Return $_returnNo approved.', color: AppColors.positive);
        await _init();
      }
    } catch (e, st) {
      AppLogger.error('PurchaseReturnApprove', e, st);
      if (mounted) setState(() { _actionError = ErrorPresenter.format(e, action: 'approve this purchase return'); });
    } finally {
      if (mounted && _approving) setState(() => _approving = false);
    }
  }

  // ── Print ─────────────────────────────────────────────────────────────────

  // _users is loaded once in _init() (getUsers, id+full_name) — reused here
  // rather than a fresh query, same as every other UUID->name resolution
  // already done on this screen.
  String? _resolveUserName(String? userId) {
    if (userId == null) return null;
    final match = _users.firstWhere((u) => u['id'] == userId, orElse: () => const {});
    return match['full_name'] as String?;
  }

  Map<String, dynamic> _buildPrintDocument(Map<String, dynamic> company) {
    return {
      'company': company,
      'header': {
        'return_no':    _returnNo ?? '',
        'return_date':  _displayDate(_returnDate),
        'status':       _status,
        'supplier_name': _supplierDisplay ?? '',
        'currency_code': _returnCurrencyCode ?? '',
        'reason':       _reason ?? '',
        'remarks':      _remarksCtrl.text,
      },
      'signatures': {
        'prepared_by': _preparedByName,
        'authorised_by': _authorisedByName,
      },
      'lines': _lines.where((l) => l.returnQty > 0).map((l) => {
        'product_name': l.productDisplay.contains('] ') ? l.productDisplay.split('] ').last : l.productDisplay,
        'source_grn_no': l.sourceGrnNo,
        'return_qty':   l.returnQty,
        'rate':         l.rate,
        'final_amount': l.grossAmount + l.suggestedTaxAmount,
      }).toList(),
      'totals': {
        'taxable_amount': _taxableAmount,
        'tax_amount':     _taxAmount,
        'return_total':   _taxableAmount + _taxAmount,
      },
    };
  }

  Future<void> _printReturn() async {
    if (_returnNo == null) return;
    setState(() => _printing = true);
    try {
      final company  = await ref.read(companyDetailsProvider.future) ?? <String, dynamic>{};
      final template = await ref.read(printTemplateProvider('PURCHASE_RETURN').future);
      final document = _buildPrintDocument(company);
      final session = ref.read(sessionProvider);
      await PrintEngine.printDocument(
        template: template,
        document: document,
        filename: '$_returnNo.pdf',
        printedByName: session?.fullName,
        printedOn: DateTime.now(),
      );
    } catch (e, st) {
      AppLogger.error('PurchaseReturnPrint', e, st);
      if (mounted) _showSnack(ErrorPresenter.format(e, action: 'print this document'), color: AppColors.negative);
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  Widget _buildPrintButton() => Tooltip(
    message: _printing ? 'Preparing PDF…' : 'Print / Save as PDF',
    child: IconButton(
      icon: _printing
          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
          : const Icon(Icons.print_outlined),
      color: Responsive.isMobile(context) ? green : AppColors.primary,
      onPressed: _printing || _busy ? null : _printReturn,
    ),
  );

  // ── Helpers ───────────────────────────────────────────────────────────────

  String _fmtDate(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  String _displayDate(DateTime? d) {
    if (d == null) return 'Select date';
    const m = ['', 'Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
    return '${d.day.toString().padLeft(2, '0')} ${m[d.month]} ${d.year}';
  }

  void _showSnack(String msg, {Color? color}) {
    if (!mounted) return;
    final phone = Responsive.isMobile(context);
    if (phone && color != AppColors.positive && color != AppColors.secondary) {
      unawaited(_problem(msg));
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    if (phone) messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: phone ? pine : color,
      behavior: phone ? SnackBarBehavior.floating : null,
      margin: phone ? const EdgeInsets.fromLTRB(
        DocumentUi.edge, DocumentUi.sm, DocumentUi.edge, DocumentUi.reviewHeight,
      ) : null,
    ));
  }

  Future<void> _pickDate(DateTime? current, ValueChanged<DateTime> onPicked) async {
    final d = await showDatePicker(context: context, initialDate: current ?? DateTime.now(),
        firstDate: DateTime(2020), lastDate: DateTime(2099));
    if (d != null) onPicked(d);
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final session   = ref.watch(sessionProvider);
    final isOffline = session?.offlineMode ?? false;
    final isMobile  = Responsive.isMobile(context);
    final showLooseQty = (session?.qtyEntryMode ?? 'PACK_AND_LOOSE') != 'PACK_ONLY';

    final canSave     = _status == 'DRAFT' && (_isNew ? canAdd : canEdit);
    final showApprove = !isOffline && _status == 'DRAFT' && canApprove && !_isNew;
    final locked      = _status != 'DRAFT' || !canSave;

    // Title/subtitle/status-badge/Print now live in the shared TopBar via
    // ScreenHeaderMixin — see CLAUDE.md's "Screen header" pattern. Save/
    // Approve stay here as a slim body row (same reasoning as GRN Entry's
    // own migration).
    refreshScreenHeader();
    // AppShell already owns the mobile offline banner.
    if (isMobile) {
      return _ReturnPhone(page: this, edit: !locked, save: canSave, approve: showApprove,
          offline: isOffline, loose: showLooseQty);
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
                      if (_error != null) ...[_errorBanner(_error!, onRetry: _init), const SizedBox(height: 16)],
                      if (_actionError != null) ...[_errorBanner(_actionError!), const SizedBox(height: 16)],
                      if (isOffline && _isNew) ...[_offlineNewReturnNotice(), const SizedBox(height: 16)],
                      _buildHeaderCard(locked, isMobile),
                      const SizedBox(height: 16),
                      _buildGrnPickerCard(locked),
                      const SizedBox(height: 16),
                      _buildLinesCard(locked, showLooseQty, isMobile),
                      const SizedBox(height: 16),
                      _buildChargesCard(locked, isMobile),
                      const SizedBox(height: 16),
                      _buildTotalsCard(locked, isMobile),
                      if (_status == 'APPROVED' && _postedVouchers.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        _buildPostedVouchersSection(),
                      ],
                    ],
                  ),
                ),
        ),
      ],
    );
  }

  /// Starting a brand-new return needs a live supplier/GRN picker — this
  /// module doesn't cache those (unlike its own header/lines, which DO work
  /// offline once loaded). Shown only for a new, not-yet-saved return; an
  /// already-loaded draft can still be edited and saved offline normally.
  Widget _offlineNewReturnNotice() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    decoration: BoxDecoration(
      color: AppColors.secondary.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: AppColors.secondary.withValues(alpha: 0.3)),
    ),
    child: const Row(children: [
      Icon(Icons.info_outline, color: AppColors.secondary, size: 18),
      SizedBox(width: 10),
      Expanded(child: Text(
          'Starting a new return needs a live connection to pick a supplier/GRN — an already-loaded draft can still be edited and saved offline.',
          style: TextStyle(fontSize: 12, color: AppColors.textSecondary))),
    ]),
  );

  Widget _errorBanner(String msg, {VoidCallback? onRetry}) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    decoration: BoxDecoration(
      color: AppColors.negative.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: AppColors.negative.withValues(alpha: 0.3)),
    ),
    child: Row(children: [
      const Icon(Icons.error_outline, color: AppColors.negative, size: 18),
      const SizedBox(width: 10),
      Expanded(child: Text(msg, style: const TextStyle(fontSize: 13, color: AppColors.negative))),
      if (onRetry != null) TextButton(onPressed: onRetry, child: const Text('Retry')),
    ]),
  );

  // ── Header card ───────────────────────────────────────────────────────────

  Widget _buildHeaderCard(bool locked, bool isMobile) {
    final isCompact = ref.watch(isCompactDensityProvider);
    const bare  = SakalFieldCard.bareDecoration;
    final style = SakalFieldCard.valueTextStyle(isCompact);
    final supplierLocked = locked || _selectedGrnKeys.isNotEmpty;
    // Date locks once the document has a real number too, not just once
    // approved — a saved DRAFT's date should not be silently changeable
    // after the fact (real bug reported live).
    final dateLocked = locked || _returnNo != null;

    final supplierField = SakalFieldCard(
      label: 'Supplier', required: true, editable: !supplierLocked,
      child: SakalAutocomplete<Map<String, dynamic>>(
        key: ValueKey(_supplierDisplay ?? ''),
        initialValue: TextEditingValue(text: _supplierDisplay ?? ''),
        displayStringForOption: (s) => '[${s['account_code']}] ${s['account_name']}',
        optionsBuilder: (v) {
          if (supplierLocked) return const [];
          final q = v.text.toLowerCase().trim();
          return q.isEmpty ? _suppliers : _suppliers.where((s) =>
              (s['account_code'] as String? ?? '').toLowerCase().contains(q) ||
              (s['account_name'] as String? ?? '').toLowerCase().contains(q));
        },
        onSelected: (s) => _onSupplierSelected(s),
        enabled: !supplierLocked,
        decoration: bare,
        style: style,
      ),
    );
    final returnNoField = SakalFieldCard.readOnly(label: 'Return No', value: _returnNo ?? '(auto on save)');
    final returnDateField = SakalFieldCard(
      label: 'Return Date', required: true, editable: !locked,
      child: InkWell(
        onTap: dateLocked ? null : () => _pickDate(_returnDate, (d) => setState(() { _returnDate = d; _dirty = true; })),
        child: Row(children: [
          Expanded(child: Text(_displayDate(_returnDate), style: style)),
          Icon(Icons.calendar_today_outlined, size: 15, color: locked ? AppColors.textDisabled : AppColors.primary),
        ]),
      ),
    );

    final currAsync = ref.watch(currenciesProvider);
    final currencyRow = currAsync.when(
      data: (currencies) {
        final selectedCurrency = currencies.where((c) => c['id'] == _returnCurrencyId).firstOrNull;
        final currencyField = SakalFieldCard.readOnly(
          label: 'Currency (inherited from GRN)',
          value: selectedCurrency != null ? '${selectedCurrency['currency_id']} — ${selectedCurrency['currency_name']}' : '—',
        );
        final reasonOptions = <String>{
          ..._reasons,
          if (_reason != null && _reason!.isNotEmpty) _reason!,
        }.toList();
        final reasonField = SakalFieldCard(
          label: 'Reason', editable: !locked,
          child: DropdownButtonFormField<String>(
            decoration: bare, isExpanded: true, isDense: true, itemHeight: null, style: style,
            initialValue: (_reason != null && _reason!.isNotEmpty) ? _reason : null,
            items: reasonOptions.map((r) => DropdownMenuItem(value: r,
                child: Text(r, overflow: TextOverflow.ellipsis, style: style))).toList(),
            onChanged: locked ? null : (v) => setState(() { _reason = v; _dirty = true; }),
          ),
        );
        return SakalFieldRow(isMobile: isMobile, children: [currencyField, reasonField]);
      },
      loading: () => const SizedBox(height: 56, child: Center(child: CircularProgressIndicator(strokeWidth: 2))),
      error: (e, _) => const Text('Could not load currencies. Check your connection and reopen the return.'),
    );

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: const BorderSide(color: AppColors.border)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SakalFieldRow(isMobile: isMobile, spans: const [5, 3, 4], children: [supplierField, returnNoField, returnDateField]),
          if (supplierLocked && !locked) const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text('Supplier locked once a GRN is picked', style: TextStyle(fontSize: 11, color: AppColors.textSecondary)),
          ),
          const SizedBox(height: 12),
          currencyRow,
        ]),
      ),
    );
  }

  // ── GRN picker card ───────────────────────────────────────────────────────

  Widget _buildGrnPickerCard(bool locked) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: const BorderSide(color: AppColors.border)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Approved GRNs', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
          const SizedBox(height: 4),
          if (_supplierId == null)
            const Text('Select a supplier to see their approved GRNs (billed or not).',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary))
          else if (_loadingGrns)
            const Padding(padding: EdgeInsets.symmetric(vertical: 16), child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
          else if (_selectableGrns.isEmpty)
            const Text('No approved GRNs for this supplier.', style: TextStyle(fontSize: 12, color: AppColors.textSecondary))
          else
            ..._selectableGrns.map((g) {
              final key = _grnKey(g);
              final currency = g['currency'] as Map<String, dynamic>?;
              final isBilled = g['billed_invoice_no'] != null;
              final isSelected = _selectedGrnKeys.contains(key);
              // Fully returned GRNs have nothing left to give — disabled
              // going forward, but a GRN already picked onto THIS document
              // (e.g. re-opening a draft that already fully returned it)
              // stays interactive so the user can still remove it.
              final isFullyReturned = _fullyReturnedGrnKeys.contains(key) && !isSelected;
              return CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: isSelected,
                onChanged: (locked || isFullyReturned) ? null : (v) => _toggleGrn(g, v ?? false),
                title: Row(children: [
                  Text(g['grn_no'] as String, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500,
                      color: isFullyReturned ? AppColors.textDisabled : null)),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: (isBilled ? AppColors.positive : AppColors.secondary).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(isBilled ? 'Billed' : 'Not Billed',
                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600,
                            color: isBilled ? AppColors.positive : AppColors.secondary)),
                  ),
                  if (isFullyReturned) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: AppColors.negative.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const Text('Fully Returned',
                          style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: AppColors.negative)),
                    ),
                  ],
                ]),
                subtitle: Text(
                    '${g['grn_date']} · ${currency?['currency_id'] ?? ''}',
                    style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
              );
            }),
        ]),
      ),
    );
  }

  // ── Lines card ────────────────────────────────────────────────────────────

  Widget _buildLinesCard(bool locked, bool showLooseQty, bool isMobile) {
    // Computed once, then embedded either as a plain vertical spread
    // (mobile) or wrapped in SakalScrollableTable (desktop) below — see
    // CLAUDE.md's "Line-items grid" mandatory pattern.
    final lineWidgets = _lines.map((row) => _buildLineCard(row, locked, showLooseQty, isMobile)).toList();
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: const BorderSide(color: AppColors.border)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Return Lines', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
          const SizedBox(height: 4),
          const Text('GRN quantity is pre-filled as the return quantity — reduce, zero, or remove a line you don\'t want to return.',
              style: TextStyle(fontSize: 11, color: AppColors.textSecondary)),
          const SizedBox(height: 12),
          if (_lines.isEmpty)
            const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('No lines yet — pick a GRN above.',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary)))
          else
            SakalScrollableTable(
              header: _buildLinesHeader(showLooseQty),
              rows: lineWidgets,
            ),
        ]),
      ),
    );
  }

  // Header row for the desktop line-items table — same widths as
  // _buildLineCard's own desktop Row below, so the dark SakalTableHeaderBar
  // lines up column-for-column with the data. Template: sales_invoice_entry_screen.dart's
  // _buildLineItemsHeader / grn_entry_screen.dart's _buildLinesHeader.
  Widget _buildLinesHeader(bool showLooseQty) {
    return SakalTableHeaderBar(cells: [
      SizedBox(width: 260, child: SakalTableHeaderBar.label('Product')),
      const SizedBox(width: 8),
      SizedBox(width: 70, child: SakalTableHeaderBar.label('Unit')),
      const SizedBox(width: 8),
      SizedBox(width: 110, child: SakalTableHeaderBar.label(showLooseQty ? 'Return Qty Pack' : 'Return Qty')),
      if (showLooseQty) ...[const SizedBox(width: 8), SizedBox(width: 110, child: SakalTableHeaderBar.label('Return Qty Loose'))],
      const SizedBox(width: 8),
      SizedBox(width: 100, child: SakalTableHeaderBar.label('Rate')),
      const SizedBox(width: 8),
      SizedBox(width: 110, child: SakalTableHeaderBar.label('Amount')),
      const SizedBox(width: 40), // reserves the delete-icon column's width
    ]);
  }

  Widget _buildLineCard(_ReturnLineRow row, bool locked, bool showLooseQty, bool isMobile) {
    final isCompact = ref.watch(isCompactDensityProvider);
    const bare  = SakalFieldCard.bareDecoration;
    final style = SakalFieldCard.valueTextStyle(isCompact);
    final numberFormat = ref.watch(sessionProvider)?.numberFormat ?? 'INTERNATIONAL';

    final productField = SakalFieldCard.readOnly(label: 'Product', value: row.productDisplay.isEmpty ? 'Line' : row.productDisplay, showLabel: isMobile);
    final unitField = SakalFieldCard.readOnly(label: 'Unit', value: row.uomLabel ?? '—', showLabel: isMobile);
    final qtyPackField = SakalFieldCard(
      label: showLooseQty ? 'Return Qty Pack' : 'Return Qty', editable: !locked,
      showLabel: isMobile,
      child: TextFormField(
        controller: row.qtyPackCtrl, enabled: !locked,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: bare, style: style,
        onChanged: (_) { _dirty = true; _recomputeTotals(); },
      ),
    );
    final qtyLooseField = SakalFieldCard(
      label: 'Return Qty Loose', editable: !locked,
      showLabel: isMobile,
      child: TextFormField(
        controller: row.qtyLooseCtrl, enabled: !locked,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: bare, style: style,
        onChanged: (_) { _dirty = true; _recomputeTotals(); },
      ),
    );
    final rateField = SakalFieldCard.readOnly(label: 'Rate', value: AppNumberFormat.amount(row.rate, numberFormat), numeric: true, showLabel: isMobile);
    final amountField = SakalFieldCard.readOnly(
      label: 'Amount', value: AppNumberFormat.amount(row.grossAmount + row.suggestedTaxAmount, numberFormat), numeric: true, showLabel: isMobile);

    final taxInfoText = Text(
      row.suggestedTaxAmount > 0
          ? 'Taxable ${AppNumberFormat.amount(row.grossAmount, numberFormat)} · VAT ${AppNumberFormat.amount(row.suggestedTaxAmount, numberFormat)} '
              '· Total ${AppNumberFormat.amount(row.grossAmount + row.suggestedTaxAmount, numberFormat)}'
          : (row.isBilled ? 'No VAT on this line' : 'Not yet billed — VAT deferred'),
      style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
    );

    final batchSerialEditor = (row.isBatchTracked || row.isSerialTracked) ? _buildBatchSerialEditor(row, locked, isMobile) : null;

    // Desktop — a continuous row under _buildLinesHeader's dark bar, same
    // left-to-right column order/widths as that header so the two stay
    // pixel-aligned (see the "Line-items grid" mandatory pattern in CLAUDE.md).
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.border))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text('GRN ${row.sourceGrnNo} · Received ${row.grnQty.toStringAsFixed(2)}${row.uomLabel != null ? ' ${row.uomLabel}' : ''}',
              style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
        ),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 260, child: productField),
          const SizedBox(width: 8),
          SizedBox(width: 70, child: unitField),
          const SizedBox(width: 8),
          SizedBox(width: 110, child: qtyPackField),
          if (showLooseQty) ...[const SizedBox(width: 8), SizedBox(width: 110, child: qtyLooseField)],
          const SizedBox(width: 8),
          SizedBox(width: 100, child: rateField),
          const SizedBox(width: 8),
          SizedBox(width: 110, child: amountField),
          SizedBox(
            width: 40,
            child: locked ? null : IconButton(icon: const Icon(Icons.close, size: 18), onPressed: () => _removeLine(row), tooltip: 'Remove line'),
          ),
        ]),
        Padding(padding: const EdgeInsets.only(top: 8), child: taxInfoText),
        if (batchSerialEditor != null) batchSerialEditor,
      ]),
    );
  }

  // ── Batch / Serial picker (per return line) ──────────────────────────────
  // Unlike GRN's free-text batch/serial entry (a GRN is CREATING new
  // batches/serials), this is a PICKER against what the source GRN line
  // already received — the user allocates the return qty across known
  // lots/units, never invents a new batch/serial number here.

  Widget _buildBatchSerialEditor(_ReturnLineRow row, bool locked, bool isMobile) {
    final isBatch = row.isBatchTracked;
    final fieldTextStyle = SakalFieldCard.valueTextStyle(ref.watch(isCompactDensityProvider));

    if (!row.candidatesLoaded) {
      return const Padding(padding: EdgeInsets.only(top: 10), child: LinearProgressIndicator());
    }

    Widget batchFields() {
      final fields = row.batchCandidates.map((b) => SakalFieldCard(
            label: '${b.batchNo} (avail ${b.availableBalance})${b.expiryDate != null ? ' · exp ${b.expiryDate}' : ''}',
            editable: !locked,
            child: TextFormField(
              controller: b.qtyCtrl, enabled: !locked, keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: SakalFieldCard.bareDecoration,
              style: fieldTextStyle,
              onChanged: (_) => setState(() => _dirty = true),
            ),
          )).toList();
      if (isMobile || fields.length <= 4) {
        return SakalFieldRow(isMobile: isMobile, children: fields);
      }
      return Wrap(spacing: 10, runSpacing: 10, children: fields.map((f) => SizedBox(width: 220, child: f)).toList());
    }

    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text(isBatch ? 'Select Batches to Return' : 'Select Serial Numbers to Return',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
          const SizedBox(width: 10),
          Text(isBatch
              ? '${row.batchQtySum.toStringAsFixed(2)} / ${row.returnQty.toStringAsFixed(2)}'
              : '${row.selectedSerialCount} / ${row.returnQty.toStringAsFixed(0)}',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600,
                  color: (isBatch ? (row.batchQtySum - row.returnQty).abs() < 0.0001
                                  : row.selectedSerialCount == row.returnQty.round())
                      ? AppColors.positive : AppColors.negative)),
        ]),
        const SizedBox(height: 8),
        if (isBatch && row.batchCandidates.isEmpty)
          const Text('No batches found on the source GRN line.', style: TextStyle(fontSize: 11, color: AppColors.negative))
        else if (!isBatch && row.serialCandidates.isEmpty)
          const Text('No serial numbers found on the source GRN line.', style: TextStyle(fontSize: 11, color: AppColors.negative))
        else if (isBatch)
          batchFields()
        else
          Wrap(spacing: 8, runSpacing: 8, children: row.serialCandidates.map((s) => FilterChip(
                label: Text(s.serialNo, style: const TextStyle(fontSize: 12)),
                selected: s.selected,
                onSelected: (locked || s.status != 'IN_STOCK') ? null : (v) => setState(() { s.selected = v; _dirty = true; }),
                tooltip: s.status != 'IN_STOCK' ? 'Not currently in stock — already sold, transferred, or returned' : null,
              )).toList()),
      ]),
    );
  }

  // ── Charges card ──────────────────────────────────────────────────────────

  Widget _buildChargesCard(bool locked, bool isMobile) {
    final isCompact = ref.watch(isCompactDensityProvider);
    const bare  = SakalFieldCard.bareDecoration;
    final style = SakalFieldCard.valueTextStyle(isCompact);
    if (_charges.isEmpty) return const SizedBox.shrink();
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: const BorderSide(color: AppColors.border)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Additional Charges', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
          const SizedBox(height: 4),
          const Text('Pulled from the selected GRN(s) as a default — edit if this return doesn\'t carry the full charge.',
              style: TextStyle(fontSize: 11, color: AppColors.textSecondary)),
          const SizedBox(height: 12),
          ..._charges.map((row) => Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: SakalFieldRow(isMobile: isMobile, spans: const [8, 4], children: [
              SakalFieldCard.readOnly(label: 'Charge (${row.sourceGrnNo})', value: row.chargeName),
              SakalFieldCard(
                label: 'Amount', editable: !locked,
                child: TextFormField(
                  controller: row.amountCtrl, enabled: !locked,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: bare, style: style,
                  onChanged: (_) => _dirty = true,
                ),
              ),
            ]),
          )),
        ]),
      ),
    );
  }

  // ── Totals card ───────────────────────────────────────────────────────────

  Widget _buildTotalsCard(bool locked, bool isMobile) {
    final isCompact = ref.watch(isCompactDensityProvider);
    const bare  = SakalFieldCard.bareDecoration;
    final style = SakalFieldCard.valueTextStyle(isCompact);
    final numberFormat = ref.watch(sessionProvider)?.numberFormat ?? 'INTERNATIONAL';

    final taxableField = SakalFieldCard(
      label: 'Taxable Amount', editable: !locked,
      child: TextFormField(
        controller: _taxableAmountCtrl, enabled: !locked,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: bare, style: style,
        onChanged: (_) => setState(() => _dirty = true),
      ),
    );
    final taxField = SakalFieldCard(
      label: 'VAT / Tax Amount (billed portion only)', editable: !locked,
      child: TextFormField(
        controller: _taxAmountCtrl, enabled: !locked,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: bare, style: style,
        onChanged: (_) => setState(() => _dirty = true),
      ),
    );
    final totalField = SakalFieldCard.readOnly(
      label: 'Return Total',
      value: '${_returnCurrencyCode ?? ''} ${AppNumberFormat.amount(_taxableAmount + _taxAmount, numberFormat)}',
    );
    final remarksField = SakalFieldCard(
      label: 'Remarks', editable: !locked, height: 72,
      child: TextFormField(controller: _remarksCtrl, enabled: !locked, maxLines: 2, decoration: bare, style: style,
          onChanged: (_) => _dirty = true),
    );

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: const BorderSide(color: AppColors.border)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Amounts', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
          const SizedBox(height: 4),
          const Text('Auto-filled from the return lines — validate against the supplier\'s debit note and edit only if it differs.',
              style: TextStyle(fontSize: 11, color: AppColors.textSecondary)),
          const SizedBox(height: 12),
          SakalFieldRow(isMobile: isMobile, children: [taxableField, taxField, totalField]),
          const SizedBox(height: 12),
          remarksField,
        ]),
      ),
    );
  }

  // ── Posted Journal Entries — up to two vouchers (JV + SDN) ───────────────

  Widget _buildPostedVouchersSection() {
    final numberFormat = ref.watch(sessionProvider)?.numberFormat ?? 'INTERNATIONAL';
    Widget cell(String text, {TextAlign align = TextAlign.left, bool bold = false}) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Text(text, textAlign: align,
          style: TextStyle(fontSize: 13, fontWeight: bold ? FontWeight.w700 : FontWeight.w400)),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Posted Journal Entries',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
        const SizedBox(height: 8),
        if (_loadingVoucherLines)
          const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
        else
          ..._postedVouchers.map((v) {
            final transNo = v['trans_no'] as String;
            final lines = _voucherLines[transNo] ?? [];
            double totalDebit = 0, totalCredit = 0;
            for (final l in lines) {
              final amount = (l['trans_amount'] as num? ?? 0).toDouble();
              if (l['trans_nature'] == 'DR') { totalDebit += amount; } else { totalCredit += amount; }
            }
            return Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: (v['voucher_type_code'] == 'SDN' ? AppColors.secondary : AppColors.primary).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(v['voucher_type_code'] == 'SDN' ? 'Supplier Debit Note' : 'Journal Voucher',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700,
                            color: v['voucher_type_code'] == 'SDN' ? AppColors.secondary : AppColors.primary)),
                  ),
                  const SizedBox(width: 10),
                  Text(transNo, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.positive)),
                ]),
                const SizedBox(height: 8),
                Card(
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: const BorderSide(color: AppColors.border)),
                  clipBehavior: Clip.antiAlias,
                  child: Column(children: [
                    SakalTableHeaderBar(cells: [
                      Expanded(flex: 2, child: SakalTableHeaderBar.label('Serial No')),
                      Expanded(flex: 4, child: SakalTableHeaderBar.label('Ledger Name')),
                      Expanded(flex: 2, child: SakalTableHeaderBar.label('Debit', textAlign: TextAlign.right)),
                      Expanded(flex: 2, child: SakalTableHeaderBar.label('Credit', textAlign: TextAlign.right)),
                    ]),
                    for (var i = 0; i < lines.length; i++) Builder(builder: (_) {
                      final l = lines[i];
                      final account = l['account'] as Map<String, dynamic>?;
                      final ledgerName = account != null ? '[${account['account_code']}] ${account['account_name']}' : '—';
                      final amount = (l['trans_amount'] as num? ?? 0).toDouble();
                      final isDr = l['trans_nature'] == 'DR';
                      return Container(
                        color: i.isEven ? Colors.white : AppColors.background,
                        child: Row(children: [
                          Expanded(flex: 2, child: cell('${l['serial_no']}')),
                          Expanded(flex: 4, child: cell(ledgerName)),
                          Expanded(flex: 2, child: cell(isDr ? AppNumberFormat.amount(amount, numberFormat) : '—', align: TextAlign.right)),
                          Expanded(flex: 2, child: cell(!isDr ? AppNumberFormat.amount(amount, numberFormat) : '—', align: TextAlign.right)),
                        ]),
                      );
                    }),
                    Container(
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.06),
                        border: const Border(top: BorderSide(color: AppColors.border)),
                      ),
                      child: Row(children: [
                        const Expanded(flex: 6, child: Padding(
                          padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          child: Text('Total', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                        )),
                        Expanded(flex: 2, child: cell(AppNumberFormat.amount(totalDebit, numberFormat), align: TextAlign.right, bold: true)),
                        Expanded(flex: 2, child: cell(AppNumberFormat.amount(totalCredit, numberFormat), align: TextAlign.right, bold: true)),
                      ]),
                    ),
                  ]),
                ),
              ]),
            );
          }),
      ],
    );
  }
}
