import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/config/master_type_keys.dart';
import '../../../../core/errors/error_presenter.dart';
import '../../../../core/layout/screen_header.dart';
import '../../../../core/printing/print_engine.dart';
import '../../../../core/printing/print_template_provider.dart';
import '../../../../core/providers/master_cache_providers.dart';
import '../../../../core/providers/session_provider.dart';
import '../../../../core/router/route_names.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/theme_presets.dart';
import '../../../../core/utils/app_logger.dart';
import '../../../../core/utils/barcode_scan_field_controller.dart';
import '../../../../core/utils/product_barcode_search.dart';
import '../../../../core/utils/app_number_format.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../core/utils/screen_permission_mixin.dart';
import '../../../../core/sync/sync_engine.dart';
import '../../../../core/widgets/offline_banner.dart';
import '../../../../core/widgets/pending_sync_badge.dart';
import '../../../../core/widgets/sakal_autocomplete.dart';
import '../../../../core/widgets/sakal_field_card.dart';
import '../../../../core/widgets/sakal_field_row.dart';
import '../../../../core/widgets/sakal_financial_summary_card.dart';
import '../../../../core/widgets/sakal_header_action_button.dart';
import '../../../../core/widgets/mobile_document_widgets.dart';
import '../../../../core/widgets/mobile_document_picker.dart';
import '../../../../core/widgets/mobile_product_picker.dart';
import '../../../../core/utils/product_lookup.dart';
import '../../../../core/widgets/sakal_scrollable_table.dart';
import '../../../../core/widgets/sakal_table_header_bar.dart';
import '../../domain/repositories/grn_repository.dart';
import '../providers/grn_providers.dart';

part 'grn_phone.dart';

// ── UI-state row classes (live editing — not DB models) ──────────────────────

class _GrnBatchRow {
  final TextEditingController batchNoCtrl = TextEditingController();
  DateTime? expiryDate;
  DateTime? manufacturingDate;
  final TextEditingController qtyPackCtrl  = TextEditingController(text: '0');
  final TextEditingController qtyLooseCtrl = TextEditingController(text: '0');

  double get qtyPack  => double.tryParse(qtyPackCtrl.text) ?? 0;
  double get qtyLoose => double.tryParse(qtyLooseCtrl.text) ?? 0;

  void dispose() { batchNoCtrl.dispose(); qtyPackCtrl.dispose(); qtyLooseCtrl.dispose(); }
}

class _GrnSerialRow {
  final TextEditingController serialCtrl = TextEditingController();
  void dispose() => serialCtrl.dispose();
}

class _GrnLineRow {
  final itemKey = GlobalKey();
  String? productId;
  String  productDisplay = '';
  String  trackingType   = 'NONE'; // NONE / BATCH / SERIAL / BATCH_WITH_EXPIRY
  final TextEditingController barcodeCtrl = TextEditingController();
  final FocusNode barcodeFocusNode = FocusNode();
  BarcodeScanFieldController? barcodeScan; // wired once _onBarcodeSubmitted is in scope
  String? matchedBarcode; // the exact barcode string that resolved this line's product/UOM
  bool    descExpanded = false;
  final TextEditingController descCtrl = TextEditingController();
  String? uomId;
  // Units actually linked to this line's product (rim_product_uom), never
  // the full company-wide unit list — populated by _loadUomOptionsForLine.
  List<Map<String, dynamic>> uomOptions = [];
  bool    uomLoading = false;
  bool    convFactorLocked = false;
  final TextEditingController convFactorCtrl  = TextEditingController(text: '1');
  final TextEditingController qtyPackCtrl     = TextEditingController(text: '0');
  final TextEditingController qtyLooseCtrl    = TextEditingController(text: '0');
  final TextEditingController rateCtrl        = TextEditingController(text: '0');
  final TextEditingController discountPctCtrl = TextEditingController(text: '0');
  String? taxGroupId;
  String? departmentId;
  String? consumptionAreaId;

  // Against-PO traceability — null for a Direct-mode / manually-added line.
  String? sourcePoOrderNo;
  String? sourcePoOrderDate;
  int?    sourcePoLineSerial;

  // Cost-variance warning — allowedCostVariance from rim_products
  // (0 = not configured, check skipped); lastCostPrice from
  // rim_product_location.cost_price at this GRN's location, in base
  // currency (null = no prior stock/cost yet, nothing to compare against).
  double  allowedCostVariance = 0;
  double? lastCostPrice;

  final List<_GrnBatchRow>  batchRows  = [];
  final List<_GrnSerialRow> serialRows = [];

  // Computed by _recompute()
  double baseQty        = 0;
  double grossAmount    = 0;
  double discountAmount = 0;
  double taxableAmount  = 0;
  double taxAmount      = 0;
  double finalAmount    = 0;
  double chargeAmount   = 0;
  double landedAmount   = 0;

  bool get isFromPo => sourcePoOrderNo != null;

  double get qtyPack     => double.tryParse(qtyPackCtrl.text) ?? 0;
  double get qtyLoose    => double.tryParse(qtyLooseCtrl.text) ?? 0;
  double get convFactor  => double.tryParse(convFactorCtrl.text) ?? 1;
  double get rate        => double.tryParse(rateCtrl.text) ?? 0;
  double get discountPct => double.tryParse(discountPctCtrl.text) ?? 0;

  double get batchQtySum => batchRows.fold(0.0, (s, b) => s + b.qtyPack * convFactor + b.qtyLoose);

  void dispose() {
    barcodeScan?.dispose();
    barcodeCtrl.dispose(); barcodeFocusNode.dispose();
    descCtrl.dispose(); convFactorCtrl.dispose(); qtyPackCtrl.dispose();
    qtyLooseCtrl.dispose(); rateCtrl.dispose(); discountPctCtrl.dispose();
    for (final b in batchRows) { b.dispose(); }
    for (final s in serialRows) { s.dispose(); }
  }
}

class _GrnChargeRow {
  String  chargeId;
  String  chargeName;
  bool    isTaxable;
  String? taxId;
  String  nature;           // ADD / DEDUCT
  String? glAccountId;
  String  amountOrPercent;  // AMOUNT / PERCENT — locked from master
  String? sourcePoOrderNo;
  String? sourcePoOrderDate;
  final TextEditingController valueCtrl;

  double amount           = 0;
  double taxAmount        = 0;
  double allocationFactor = 0;

  _GrnChargeRow({
    required this.chargeId,
    required this.chargeName,
    required this.isTaxable,
    this.taxId,
    required this.nature,
    this.glAccountId,
    required this.amountOrPercent,
    this.sourcePoOrderNo,
    this.sourcePoOrderDate,
    String initialValue = '0',
  }) : valueCtrl = TextEditingController(text: initialValue);

  double get value => double.tryParse(valueCtrl.text) ?? 0;

  void dispose() => valueCtrl.dispose();
}

// ── Screen ────────────────────────────────────────────────────────────────────

class GrnEntryScreen extends ConsumerStatefulWidget {
  final String? editGrnNo;
  final String? editGrnDate;
  const GrnEntryScreen({super.key, this.editGrnNo, this.editGrnDate});

  @override
  ConsumerState<GrnEntryScreen> createState() => _GrnEntryScreenState();
}

class _GrnEntryScreenState extends ConsumerState<GrnEntryScreen>
    with ScreenPermissionMixin<GrnEntryScreen>, ScreenHeaderMixin<GrnEntryScreen> {
  // Same key as the list screen — entry screen is not itself a menu item,
  // per the shared ERP navigation pattern (Menu -> List -> Entry).
  @override String get screenName => RouteNames.goodsReceipt;

  @override
  ScreenHeaderInfo buildScreenHeader() {
    final locked = _status != 'DRAFT';
    // Desktop-only (user-confirmed) — all action buttons consolidated into
    // the TopBar via SakalHeaderActionButton for consistent label+icon
    // styling app-wide. Mobile keeps the body-level Wrap row (see
    // _buildActionButtons/build()) since there's no spare AppBar width
    // there — same reasoning as the company-name fix.
    final isOffline   = ref.read(sessionProvider)?.offlineMode ?? false;
    final canSaveNow   = _status == 'DRAFT' && (_grnNo == null ? canAdd : canEdit);
    final canApproveNow = _status == 'DRAFT' && !isOffline && canApprove && _grnNo != null;
    final showDesktopActions = !Responsive.isMobile(context);
    return ScreenHeaderInfo(
      mobileBackgroundColor: pine,
      title: _grnNo == null ? 'New Goods Receipt' :
          showDesktopActions ? 'Goods Receipt · $_grnNo' : 'Goods Receipt',
      subtitle: locked ? null : (_grnNo != null ? 'Draft' : 'Unsaved draft'),
      badgeText: locked ? _status : null,
      badgeColor: locked ? (_status == 'APPROVED' ? AppColors.positive : AppColors.secondary) : null,
      trailingBadge: _grnNo != null ? PendingSyncBadge(documentType: 'GRN', documentId: _grnNo!) : null,
      actions: showDesktopActions
          ? [
              if (canSaveNow)
                SakalHeaderActionButton(
                  key: const Key('btn_save'),
                  label: 'Save Draft', icon: Icons.save_outlined, kind: SakalActionKind.save,
                  loading: _saving, onPressed: _saving ? null : () => _saveDraft(),
                ),
              if (canApproveNow)
                SakalHeaderActionButton(
                  key: const Key('btn_approve'),
                  label: 'Approve', icon: Icons.check_circle_outline, kind: SakalActionKind.approve,
                  loading: _approving, onPressed: _approving ? null : _approveGrn,
                ),
              if (_grnNo != null)
                SakalHeaderActionButton(
                  label: 'Print', icon: Icons.print_outlined, kind: SakalActionKind.neutral,
                  loading: _printing, onPressed: _printing ? null : _printGrn,
                ),
            ]
          : (_grnNo != null ? [_buildPrintButton()] : const []),
    );
  }

  List<Object?>? _savedValues;
  bool _alertOpen = false;
  bool _initialDelivery = false;
  String get _format => ref.read(sessionProvider)?.numberFormat ?? 'INTERNATIONAL';
  GrnRepository get _ds => ref.read(grnRepositoryProvider);

  // ── Header state ─────────────────────────────────────────────────────────
  String?  _grnNo;
  DateTime _grnDate   = DateTime.now();
  String   _status    = 'DRAFT';
  String   _receiptMode = 'DIRECT'; // DIRECT / AGAINST_PO
  String?  _locationId;
  String?  _supplierId;
  String?  _supplierDisplay;
  final _supplierDeliveryNoCtrl = TextEditingController();
  DateTime? _supplierDeliveryDate;
  String?  _grnCurrencyId;
  String?  _grnCurrencyCode;
  final _rateToBaseCtrl  = TextEditingController(text: '1');
  final _rateToLocalCtrl = TextEditingController(text: '1');
  double   get _rateToBase  => double.tryParse(_rateToBaseCtrl.text) ?? 1;
  double   get _rateToLocal => double.tryParse(_rateToLocalCtrl.text) ?? 1;
  final _billToCtrl  = TextEditingController();
  final _shipToCtrl  = TextEditingController();
  final _remarksCtrl = TextEditingController();

  // ── Lines / Charges ───────────────────────────────────────────────────────
  final List<_GrnLineRow>   _lines   = [];
  final List<_GrnChargeRow> _charges = [];
  final Set<String> _consolidatedPoOrderNos = {};

  // ── Reference data ───────────────────────────────────────────────────────
  List<Map<String, dynamic>> _suppliers    = [];
  List<Map<String, dynamic>> _products     = [];
  List<Map<String, dynamic>> _uoms         = [];
  List<Map<String, dynamic>> _taxGroups    = [];
  List<Map<String, dynamic>> _additionalCharges = [];
  List<Map<String, dynamic>> _departments  = [];
  List<Map<String, dynamic>> _consumptionAreas = [];
  List<Map<String, dynamic>> _locations    = [];
  List<Map<String, dynamic>> _users        = [];
  // Resolved once in _loadExisting (against _users, already loaded before
  // it) — print's "Prepared By"/"Authorised Signatory" data supply.
  String? _preparedByName;
  String? _authorisedByName;
  Map<String, double> _taxGroupRatePct = {};
  Map<String, double> _taxRatePct      = {};
  String _baseCurrency  = '';
  String _localCurrency = '';

  bool    _loading = true;
  String? _error;
  bool    _saving  = false;
  bool    _approving = false;
  bool    _printing = false;
  bool    _consolidating = false;
  String? _actionError;

  // ── Posted journal entries (read-only, APPROVED GRNs only) ──────────────
  String? _postedVoucherNo;
  String? _postedVoucherDate;
  List<Map<String, dynamic>> _voucherLines = [];
  bool _loadingVoucherLines = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  @override
  void dispose() {
    _supplierDeliveryNoCtrl.dispose(); _rateToBaseCtrl.dispose(); _rateToLocalCtrl.dispose();
    _billToCtrl.dispose(); _shipToCtrl.dispose(); _remarksCtrl.dispose();
    for (final l in _lines) { l.dispose(); }
    for (final c in _charges) { c.dispose(); }
    super.dispose();
  }

  // ── Init ──────────────────────────────────────────────────────────────────

  Future<void> _init() async {
    setState(() { _loading = true; _error = null; });
    final session = ref.read(sessionProvider)!;
    _locationId = session.locationId;
    try {
      final results = await Future.wait<dynamic>([
        ref.read(accountsProvider.future),
        _ds.getProductsForPicker(clientId: session.clientId, companyId: session.companyId),
        _ds.getCommonMastersByType(clientId: session.clientId, companyId: session.companyId, typeKey: MasterTypeKey.unit),
        _ds.getTaxGroups(clientId: session.clientId, companyId: session.companyId),
        _ds.getAdditionalCharges(clientId: session.clientId, companyId: session.companyId),
        _ds.getCommonMastersByType(clientId: session.clientId, companyId: session.companyId, typeKey: MasterTypeKey.department),
        _ds.getCommonMastersByType(clientId: session.clientId, companyId: session.companyId, typeKey: MasterTypeKey.consumptionArea),
        ref.read(accessibleLocationsProvider.future),
        ref.read(baseCurrencyProvider.future),
        ref.read(localCurrencyProvider.future),
        _ds.getUsers(clientId: session.clientId, companyId: session.companyId),
      ]);

      final accounts = results[0] as List<Map<String, dynamic>>;
      _suppliers          = accounts.where((a) => a['account_nature'] == 'Supplier' && a['posting_allowed'] == true).toList();
      _products            = results[1] as List<Map<String, dynamic>>;
      _uoms                = results[2] as List<Map<String, dynamic>>;
      _taxGroups           = results[3] as List<Map<String, dynamic>>;
      _additionalCharges   = results[4] as List<Map<String, dynamic>>;
      _departments         = results[5] as List<Map<String, dynamic>>;
      _consumptionAreas    = results[6] as List<Map<String, dynamic>>;
      _locations           = results[7] as List<Map<String, dynamic>>;
      if (session.offlineMode && !_locations.any((l) => l['id'] == _locationId)) {
        _locationId = null;
      }
      _baseCurrency        = results[8] as String;
      _localCurrency       = results[9] as String;
      _users               = results[10] as List<Map<String, dynamic>>;

      await _loadTaxRates();

      if (widget.editGrnNo != null) {
        await _loadExisting(widget.editGrnNo!, widget.editGrnDate);
      } else if (mounted) {
        setState(() => _loading = false);
      }
    } catch (e) {
      if (mounted) setState(() { _loading = false; _error = 'Could not load data: $e'; });
    }
  }

  Future<void> _loadTaxRates() async {
    final today = _fmtDate(DateTime.now());
    final groupIds = _taxGroups.map((g) => g['id'] as String).toList();
    final memberMap = await _ds.getTaxGroupMemberTaxIds(groupIds);
    final chargeTaxIds = _additionalCharges
        .where((c) => c['is_taxable'] == true && c['tax_id'] != null)
        .map((c) => c['tax_id'] as String)
        .toSet();
    final allTaxIds = <String>{...memberMap.values.expand((v) => v), ...chargeTaxIds}.toList();
    _taxRatePct = await _ds.getTaxRatesByIds(taxIds: allTaxIds, asOfDate: today);
    _taxGroupRatePct = {
      for (final entry in memberMap.entries)
        entry.key: entry.value.fold<double>(0, (s, taxId) => s + (_taxRatePct[taxId] ?? 0)),
    };
  }

  Future<void> _loadExisting(String grnNo, [String? grnDate]) async {
    final session = ref.read(sessionProvider)!;
    try {
      final header = await _ds.getHeader(clientId: session.clientId, companyId: session.companyId,
          grnNo: grnNo, grnDate: grnDate);
      if (!mounted) return;
      if (header == null) {
        final mobile = Responsive.isMobile(context);
        setState(() { _loading = false; if (mobile) _error = 'Receipt unavailable'; });
        return;
      }
      final lines   = await _ds.getLines(clientId: session.clientId, companyId: session.companyId,
          grnNo: grnNo, grnDate: header.grnDate);
      final charges = await _ds.getCharges(clientId: session.clientId, companyId: session.companyId,
          grnNo: grnNo, grnDate: header.grnDate);

      for (final l in _lines) { l.dispose(); }
      for (final c in _charges) { c.dispose(); }
      _lines.clear();
      _charges.clear();
      _consolidatedPoOrderNos.clear();

      for (final l in lines) {
        final row = _newLineRow()
          ..matchedBarcode = l.barcode?.isNotEmpty == true ? l.barcode : null
          ..convFactorLocked = l.barcode?.isNotEmpty == true
          ..productId       = l.productId
          ..productDisplay  = l.productCode != null ? '[${l.productCode}] ${l.productName}' : ''
          ..uomId           = l.uomId
          ..taxGroupId      = l.taxGroupId
          ..departmentId    = l.departmentId
          ..consumptionAreaId = l.consumptionAreaId
          ..sourcePoOrderNo   = l.sourcePoOrderNo
          ..sourcePoOrderDate = l.sourcePoOrderDate
          ..sourcePoLineSerial = l.sourcePoLineSerial;
        row.descCtrl.text        = l.itemDescription ?? '';
        row.convFactorCtrl.text  = l.uomConversionFactor.toString();
        row.qtyPackCtrl.text     = l.qtyPack.toString();
        row.qtyLooseCtrl.text    = l.qtyLoose.toString();
        row.rateCtrl.text        = l.rate.toString();
        row.discountPctCtrl.text = l.discountPercent.toString();
        for (final b in l.batches) {
          final br = _GrnBatchRow()
            ..expiryDate = DateTime.tryParse(b.expiryDate ?? '')
            ..manufacturingDate = DateTime.tryParse(b.manufacturingDate ?? '');
          br.batchNoCtrl.text  = b.batchNo;
          br.qtyPackCtrl.text  = b.qtyPack.toString();
          br.qtyLooseCtrl.text = b.qtyLoose.toString();
          row.batchRows.add(br);
        }
        for (final s in l.serials) {
          final sr = _GrnSerialRow()..serialCtrl.text = s.serialNo;
          row.serialRows.add(sr);
        }
        row.trackingType = l.batches.isNotEmpty
            ? (row.batchRows.any((b) => b.expiryDate != null) ? 'BATCH_WITH_EXPIRY' : 'BATCH')
            : (l.serials.isNotEmpty ? 'SERIAL' : 'NONE');
        if (l.sourcePoOrderNo != null) _consolidatedPoOrderNos.add(l.sourcePoOrderNo!);
        _lines.add(row);
        if (row.productId != null) unawaited(_loadUomOptionsForLine(row, row.productId!, resetSelection: false));
      }

      for (final c in charges) {
        _charges.add(_GrnChargeRow(
          chargeId:        c.chargeId,
          chargeName:      c.chargeName,
          isTaxable:       c.isTaxable,
          taxId:           c.taxId,
          nature:          c.nature,
          glAccountId:     c.glAccountId,
          amountOrPercent: c.amountOrPercent,
          sourcePoOrderNo:   c.sourcePoOrderNo,
          sourcePoOrderDate: c.sourcePoOrderDate,
          initialValue:    (c.amountOrPercent == 'PERCENT' ? c.percent : c.amount)?.toString() ?? '0',
        ));
      }

      if (mounted) {
        setState(() {
          _grnNo            = header.grnNo;
          _grnDate          = DateTime.tryParse(header.grnDate) ?? DateTime.now();
          _status           = header.status;
          _receiptMode      = header.receiptMode;
          _locationId       = header.locationId;
          _supplierId       = header.supplierId;
          _supplierDisplay  = header.supplierName != null ? '[${header.supplierCode}] ${header.supplierName}' : '';
          _supplierDeliveryNoCtrl.text = header.supplierDeliveryNo ?? '';
          _supplierDeliveryDate = header.supplierDeliveryDate != null ? DateTime.tryParse(header.supplierDeliveryDate!) : null;
          _grnCurrencyId    = header.grnCurrencyId;
          _grnCurrencyCode  = header.grnCurrencyCode;
          _rateToBaseCtrl.text  = header.rateToBase.toString();
          _rateToLocalCtrl.text = header.rateToLocal.toString();
          _billToCtrl.text  = header.billTo ?? '';
          _shipToCtrl.text  = header.shipTo ?? '';
          _remarksCtrl.text = header.remarks ?? '';
          _postedVoucherNo   = header.postedVoucherNo;
          _postedVoucherDate = header.postedVoucherDate;
          _preparedByName   = _resolveUserName(header.createdBy);
          _authorisedByName = _resolveUserName(header.approvedBy);
          _initialDelivery = _supplierDeliveryDate != null || _supplierDeliveryNoCtrl.text.isNotEmpty;
          _savedValues = _formValues();
          _loading = false;
        });
      }
      if (_postedVoucherNo != null && _postedVoucherDate != null) {
        unawaited(_loadPostedVoucherLines());
      }
    } catch (e) {
      if (mounted) setState(() { _loading = false; _error = 'Could not load GRN: $e'; });
    }
  }

  Future<void> _loadPostedVoucherLines() async {
    if (_postedVoucherNo == null || _postedVoucherDate == null) return;
    setState(() => _loadingVoucherLines = true);
    final session = ref.read(sessionProvider)!;
    try {
      final lines = await _ds.getPostedVoucherLines(
        clientId: session.clientId, companyId: session.companyId,
        voucherNo: _postedVoucherNo!, voucherDate: _postedVoucherDate!,
      );
      if (mounted) setState(() { _voucherLines = lines; _loadingVoucherLines = false; });
    } catch (e) {
      if (mounted) setState(() => _loadingVoucherLines = false);
    }
  }

  // ── Lines / Charges management ───────────────────────────────────────────

  /// Constructs a fresh row with its barcode-scan Tab/Enter/no-op-on-
  /// unchanged behavior already wired (see BarcodeScanFieldController) —
  /// every creation site for a line row goes through this, never a bare
  /// `_GrnLineRow()`.
  _GrnLineRow _newLineRow() {
    final row = _GrnLineRow();
    row.barcodeScan = BarcodeScanFieldController(
      focusNode: row.barcodeFocusNode,
      controller: row.barcodeCtrl,
      onSubmit: (v) => _onBarcodeSubmitted(row, v),
    );
    return row;
  }

  bool _picking = false;
  bool get _canPickProduct => _receiptMode == 'DIRECT' && _status == 'DRAFT' &&
      !_picking && !_saving && !_approving && !_consolidating;

  void _setPicking(bool value) => setState(() => _picking = value);

  _GrnLineRow _insertLine() {
    final line = _newLineRow();
    setState(() => _lines.add(line));
    if (Responsive.isMobile(context)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final target = line.itemKey.currentContext;
        if (mounted && target != null) {
          Scrollable.ensureVisible(target, duration: DocumentUi.transition, alignment: 0.05);
        }
      });
    }
    return line;
  }

  void _removeLine(_GrnLineRow row) => setState(() { row.dispose(); _lines.remove(row); });

  void _addCharge() {
    if (_additionalCharges.isEmpty) return;
    final first = _additionalCharges.first;
    setState(() => _charges.add(_GrnChargeRow(
      chargeId:        first['id'] as String,
      chargeName:      first['charge_name'] as String,
      isTaxable:       first['is_taxable'] as bool? ?? false,
      taxId:           first['tax_id'] as String?,
      nature:          first['nature'] as String? ?? 'ADD',
      glAccountId:     first['default_gl_account_id'] as String?,
      amountOrPercent: first['amount_or_percent'] as String? ?? 'AMOUNT',
      initialValue:    ((first['amount_or_percent'] == 'PERCENT'
          ? first['default_percent'] : first['default_amount']) ?? 0).toString(),
    )));
  }

  void _removeCharge(_GrnChargeRow row) => setState(() { row.dispose(); _charges.remove(row); });

  bool _isDuplicateProduct(String productId, {required _GrnLineRow excluding}) =>
      _lines.any((l) => l != excluding && l.productId == productId);

  /// Cost-variance warning (advisory only — never blocks save/approve).
  /// Compares this line's rate, converted to base currency with the
  /// header's own rate_to_base, against the product's last moving-average
  /// cost at this location. Null = nothing to show: either the product has
  /// no allowed_cost_variance configured, or there's no prior cost/stock
  /// yet at this location to compare against.
  double? _costVariancePct(_GrnLineRow row) {
    final lastCost = row.lastCostPrice;
    if (lastCost == null || lastCost <= 0 || row.allowedCostVariance <= 0) return null;
    final newCostBase = row.rate * _rateToBase;
    final pct = ((newCostBase - lastCost).abs() / lastCost) * 100;
    return pct > row.allowedCostVariance ? pct : null;
  }

  Future<void> _onProductSelected(_GrnLineRow row, Map<String, dynamic> product, {bool fromBarcode = false}) async {
    final productId = product['id'] as String;
    if (_isDuplicateProduct(productId, excluding: row)) {
      _showSnack('This product is already on another line — edit that line\'s quantity instead.', color: AppColors.negative);
      return;
    }
    setState(() {
      if (row.productId != productId) {
        row.uomId = null;
        row.uomOptions = [];
      }
      row.productId      = productId;
      row.productDisplay = '[${product['product_code']}] ${product['product_name']}';
      row.descCtrl.text  = product['product_name'] as String? ?? '';
      row.trackingType   = product['tracking_type'] as String? ?? 'NONE';
      if (!fromBarcode) {
        row.matchedBarcode = null;
        row.barcodeCtrl.clear();
        row.convFactorLocked = false;
      }
      row.taxGroupId     = product['purchase_tax_group_id'] as String?;
      row.allowedCostVariance = (product['allowed_cost_variance'] as num? ?? 0).toDouble();
      final cost = (product['last_purchase_cost'] as num?) ?? (product['standard_cost'] as num?) ?? 0;
      row.rateCtrl.text  = cost.toString();
    });
    if (!fromBarcode) await _loadUomOptionsForLine(row, productId);
    await _loadLastCostPrice(row, productId);
  }

  // Loads the units actually linked to this product (never the full
  // company-wide unit list) and auto-selects its base unit — mirrors
  // Price Master's own getProductUoms-based load/default pattern.
  Future<void> _loadUomOptionsForLine(_GrnLineRow row, String productId, {bool resetSelection = true}) async {
    setState(() => row.uomLoading = true);
    try {
      final uoms = await _ds.getProductUoms(productId);
      if (!mounted) return;
      setState(() {
        row.uomOptions = uoms;
        row.uomLoading = false;
        if (resetSelection) {
          if (uoms.isNotEmpty) {
            final base = uoms.firstWhere((u) => u['is_base_uom'] == true, orElse: () => uoms.first);
            row.uomId = base['uom_id'] as String?;
            row.convFactorCtrl.text = (base['conversion_factor'] as num? ?? 1).toString();
          } else {
            row.uomId = null;
            row.convFactorCtrl.text = '1';
          }
        }
      });
    } catch (e, st) {
      AppLogger.error('GrnLoadUoms', e, st);
      if (mounted) {
        setState(() => row.uomLoading = false);
        _showSnack(ErrorPresenter.format(e, action: 'load units for "${row.productDisplay}"'), color: AppColors.negative);
      }
    }
  }

  /// Fetches this product's moving-average cost at the GRN's location, in
  /// base currency — the baseline the cost-variance warning compares
  /// against. No-op (leaves lastCostPrice null) until a location is picked.
  Future<void> _loadLastCostPrice(_GrnLineRow row, String productId) async {
    if (_locationId == null) return;
    try {
      final cost = await _ds.getProductLastCostPrice(productId: productId, locationId: _locationId!);
      if (mounted) setState(() => row.lastCostPrice = cost);
    } catch (_) { /* advisory only — a failed lookup just skips the warning */ }
  }

  Future<void> _onBarcodeSubmitted(_GrnLineRow row, String rawBarcode) async {
    final barcode = rawBarcode.trim();
    if (barcode.isEmpty) return;
    final session = ref.read(sessionProvider)!;
    Map<String, dynamic>? match;
    try {
      match = await _ds.getProductByBarcode(clientId: session.clientId, companyId: session.companyId, barcode: barcode);
    } catch (e, st) {
      AppLogger.error('GrnBarcodeLookup', e, st);
      if (mounted) _showSnack(ErrorPresenter.format(e, action: 'look up this barcode'), color: AppColors.negative);
      return;
    }
    if (!mounted) return;
    if (match == null) {
      _showSnack('No product found for barcode "$barcode".', color: AppColors.negative);
      return;
    }
    await _applyBarcode(row, match, barcode);
  }

  Future<void> _applyBarcode(_GrnLineRow row, ProductRow matchedProduct, String barcode) async {
    await _onProductSelected(row, matchedProduct, fromBarcode: true);
    if (mounted && _lines.contains(row) && row.productId == matchedProduct['id']) {
      // Populate uomOptions (for the dropdown's own label rendering) before
      // applying the barcode's authoritative uomId/factor on top.
      await _loadUomOptionsForLine(row, matchedProduct['id'] as String, resetSelection: false);
      if (!mounted || !_lines.contains(row) || row.productId != matchedProduct['id']) return;
      setState(() {
        row.uomId = (matchedProduct['matched_uom_id'] ?? matchedProduct['base_uom_id']) as String?;
        row.convFactorCtrl.text = (matchedProduct['matched_uom_conversion_factor'] as num? ?? 1).toString();
        if (row.uomId != null && !row.uomOptions.any((unit) => unit['uom_id'] == row.uomId)) {
          row.uomOptions = [...row.uomOptions, {
            'uom_id': row.uomId,
            'conversion_factor': matchedProduct['matched_uom_conversion_factor'] ?? 1,
            'uom': {'description': matchedProduct['matched_uom_label'] ?? matchedProduct['uom']?['description']},
          }];
        }
        row.convFactorLocked    = true;
        row.matchedBarcode      = barcode;
        row.barcodeCtrl.clear();
      });
    }
  }

  Future<void> _onSupplierSelected(Map<String, dynamic> account) async {
    setState(() {
      _supplierId      = account['id'] as String;
      _supplierDisplay = '[${account['account_code']}] ${account['account_name']}';
    });
    if (_receiptMode == 'AGAINST_PO') return; // currency comes from the consolidated PO(s) instead
    final currRel = account['rim_currencies'];
    final supplierCurrency = currRel is Map ? currRel['currency_id'] as String? : null;
    if (supplierCurrency != null) {
      final match = (await ref.read(currenciesProvider.future))
          .where((c) => c['currency_id'] == supplierCurrency).toList();
      if (match.isNotEmpty && mounted) {
        await _onCurrencySelected(match.first);
      }
    }
  }

  Future<void> _onCurrencySelected(Map<String, dynamic> currency) async {
    setState(() {
      _grnCurrencyId   = currency['id'] as String;
      _grnCurrencyCode = currency['currency_id'] as String;
      _rateToBaseCtrl.text  = '1';
      _rateToLocalCtrl.text = '1';
    });
    await _fetchRates();
  }

  Future<void> _fetchRates() async {
    if (_grnCurrencyCode == null) return;
    if (ref.read(sessionProvider)!.offlineMode) {
      // A previous location's rate or a placeholder 1 must never become a
      // conversion for a different currency. Keep manual GRN rates available.
      _rateToBaseCtrl.text = _grnCurrencyCode == _baseCurrency ? '1' : '';
      _rateToLocalCtrl.text = _grnCurrencyCode == _localCurrency ? '1' : '';
    }
    if (_locationId == null) return;
    final session = ref.read(sessionProvider)!;
    if (_grnCurrencyCode != _baseCurrency && _baseCurrency.isNotEmpty) {
      final r = await _ds.getExchangeRate(
        companyId: session.companyId, locationId: _locationId!,
        fromCurrency: _grnCurrencyCode!, toCurrency: _baseCurrency, rateDate: _fmtDate(_grnDate));
      if (mounted && r != null) setState(() => _rateToBaseCtrl.text = r.toString());
    } else if (mounted) {
      setState(() => _rateToBaseCtrl.text = '1');
    }
    if (_localCurrency.isNotEmpty) {
      final r = await _ds.getExchangeRate(
        companyId: session.companyId, locationId: _locationId!,
        fromCurrency: _grnCurrencyCode!, toCurrency: _localCurrency, rateDate: _fmtDate(_grnDate));
      if (mounted && r != null) setState(() => _rateToLocalCtrl.text = r.toString());
    }
  }

  // ── Against-PO consolidation ──────────────────────────────────────────────
  // Supplier -> Currency -> Purchase Order(s), fully chained the instant
  // Receipt Mode switches to AGAINST_PO. Supplier and Currency lock the
  // moment they're set here (see _modeLocked/_supplierCurrencyLocked) —
  // there's deliberately no half-configured resting state, so cancelling at
  // any step rolls the whole pick back to Direct mode.

  Future<void> _onReceiptModeChanged(String newMode) async {
    if (newMode == 'AGAINST_PO') {
      if (Responsive.isMobile(context) && _lines.isNotEmpty) {
        _showSnack('Remove the direct items before selecting a purchase order.');
        return;
      }
      setState(() => _receiptMode = 'AGAINST_PO');
      await _startAgainstPoWizard();
    } else {
      setState(() => _receiptMode = 'DIRECT');
    }
  }

  Future<void> _startAgainstPoWizard() async {
    final session = ref.read(sessionProvider)!;
    List<Map<String, dynamic>> suppliers;
    try {
      suppliers = await _ds.getSuppliersWithOpenPos(clientId: session.clientId, companyId: session.companyId);
    } catch (e, st) {
      AppLogger.error('GrnLoadSuppliersWithOpenPos', e, st);
      if (mounted) _showSnack(ErrorPresenter.format(e, action: 'load suppliers with open purchase orders'), color: AppColors.negative);
      if (mounted) setState(() => _receiptMode = 'DIRECT');
      return;
    }
    if (suppliers.isEmpty) {
      if (mounted) _showSnack('No suppliers have approved purchase orders pending receipt.', color: AppColors.secondary);
      if (mounted) setState(() => _receiptMode = 'DIRECT');
      return;
    }

    final picked = await _pickSupplierDialog(suppliers);
    if (picked == null) {
      if (mounted) setState(() => _receiptMode = 'DIRECT');
      return;
    }
    setState(() {
      _supplierId      = picked['id'] as String;
      _supplierDisplay = '[${picked['account_code']}] ${picked['account_name']}';
    });

    final proceeded = await _pickCurrencyThenPos(isInitialWizard: true);
    if (!proceeded && mounted) {
      setState(() {
        _receiptMode     = 'DIRECT';
        _supplierId      = null;
        _supplierDisplay = null;
      });
    }
  }

  Future<Map<String, dynamic>?> _pickSupplierDialog(List<Map<String, dynamic>> suppliers) {
    if (Responsive.isMobile(context)) {
      return DocumentPicker<Map<String, dynamic>>(
        title: 'Select Supplier',
        rows: suppliers,
        label: (s) => '[${s['account_code']}] ${s['account_name']}',
      ).pick(context);
    }
    return showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) {
        final searchCtrl = TextEditingController();
        return StatefulBuilder(builder: (context, setDialogState) {
          final q = searchCtrl.text.trim().toLowerCase();
          final filtered = q.isEmpty ? suppliers : suppliers.where((s) =>
              (s['account_code'] as String? ?? '').toLowerCase().contains(q) ||
              (s['account_name'] as String? ?? '').toLowerCase().contains(q)).toList();
          return AlertDialog(
            title: const Text('Select Supplier'),
            content: SizedBox(
              width: 420,
              height: 420,
              child: Column(children: [
                TextField(
                  controller: searchCtrl,
                  decoration: const InputDecoration(
                      hintText: 'Search supplier…', prefixIcon: Icon(Icons.search, size: 18), isDense: true),
                  onChanged: (_) => setDialogState(() {}),
                ),
                const SizedBox(height: 10),
                Expanded(child: ListView.separated(
                  itemCount: filtered.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final s = filtered[i];
                    return ListTile(
                      dense: true,
                      title: Text('[${s['account_code']}] ${s['account_name']}', style: const TextStyle(fontSize: 13)),
                      onTap: () => Navigator.of(dialogContext, rootNavigator: true).pop(s),
                    );
                  },
                )),
              ]),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.of(dialogContext, rootNavigator: true).pop(null),
                  child: const Text('Cancel')),
            ],
          );
        });
      },
    );
  }

  /// Resolves (or asks for, if the supplier has more than one) the currency
  /// among this supplier's open POs, then opens the PO picker filtered to
  /// it. Returns false if the chain was abandoned at any step, so the
  /// initial wizard knows to roll everything back.
  Future<MapEntry<String, String?>?> _pickOrderCurrency(Map<String, String?> byCurrency) {
    return Responsive.isMobile(context)
          ? DocumentPicker<MapEntry<String, String?>>(
              title: 'Select Currency', rows: byCurrency.entries.toList(),
              label: (currency) => currency.value ?? currency.key,
            ).pick(context)
          : showDialog<MapEntry<String, String?>>(
          context: context,
          builder: (dialogContext) => SimpleDialog(
            title: const Text('Select Currency'),
            children: byCurrency.entries.map((e) => SimpleDialogOption(
              onPressed: () => Navigator.of(dialogContext, rootNavigator: true).pop(e),
              child: Text(e.value ?? e.key, style: const TextStyle(fontSize: 14)),
            )).toList(),
          ),
        );
    }

  Future<bool> _pickCurrencyThenPos({required bool isInitialWizard}) async {
    final session = ref.read(sessionProvider)!;
    List<Map<String, dynamic>> openPos;
    try {
      openPos = await _ds.getOpenPurchaseOrdersForSupplier(
          clientId: session.clientId, companyId: session.companyId, supplierId: _supplierId!);
    } catch (e, st) {
      AppLogger.error('GrnLoadOpenPos', e, st);
      if (mounted) _showSnack(ErrorPresenter.format(e, action: 'load open purchase orders'), color: AppColors.negative);
      return false;
    }
    if (!isInitialWizard) {
      openPos = openPos.where((po) => !_consolidatedPoOrderNos.contains(po['order_no'] as String)).toList();
    }
    if (openPos.isEmpty) {
      if (mounted) {
        _showSnack(
            isInitialWizard ? 'This supplier has no open purchase orders pending receipt.'
                             : 'No further open purchase orders for this supplier.',
            color: AppColors.secondary);
      }
      return false;
    }

    var ccyId = _grnCurrencyId;
    if (ccyId == null) {
      final byCurrency = <String, String?>{};
      for (final po in openPos) {
        final id = po['po_currency_id'] as String?;
        if (id == null) continue;
        final currency = po['currency'];
        byCurrency[id] = currency is Map ? currency['currency_id'] as String? : null;
      }
      String? ccyCode;
      if (byCurrency.length <= 1) {
        ccyId   = byCurrency.keys.firstOrNull;
        ccyCode = ccyId != null ? byCurrency[ccyId] : null;
      } else {
        if (!mounted) return false;
        final picked = await _pickOrderCurrency(byCurrency);
      if (picked == null) return false;
        ccyId   = picked.key;
        ccyCode = picked.value;
      }
      if (ccyId != null) {
        if (mounted) setState(() { _grnCurrencyId = ccyId; _grnCurrencyCode = ccyCode; });
        // Rate defaults from the PO(s) actually consolidated below, not a
        // fresh market lookup — the PO's rate_to_base/rate_to_local is the
        // rate actually agreed with the supplier for this order; the user
        // can still edit it here if today's rate should apply instead.
      }
    }

    final candidates = openPos.where((po) => po['po_currency_id'] == ccyId).toList();
    if (candidates.isEmpty) return false;

    final selected = await _showPoPickerDialog(candidates);
    if (selected == null || selected.isEmpty) return false;
    await _consolidatePos(selected);
    return true;
  }

  /// "Add from PO" button — adds more purchase orders from the already-locked
  /// supplier+currency. Supplier/currency are never re-asked here.
  Future<void> _addMorePos() async {
    if (_supplierId == null) return;
    await _pickCurrencyThenPos(isInitialWizard: false);
  }

  Future<List<Map<String, dynamic>>?> _showPoPickerDialog(List<Map<String, dynamic>> openPos) {
    if (Responsive.isMobile(context)) {
      return DocumentPicker<Map<String, dynamic>>(
        title: 'Select Purchase Order(s)', multiple: true, rows: openPos,
        label: (po) => po['order_no'] as String,
        detail: (po) {
          final currency = po['currency'];
          final code = currency is Map ? currency['currency_id'] : null;
          return "${po['order_date']} · ${code ?? ''}";
        },
      ).open(context);
    }
    return showDialog<List<Map<String, dynamic>>>(
      context: context,
      builder: (dialogContext) {
        final chosen = <String>{};
        return StatefulBuilder(builder: (context, setDialogState) {
          return AlertDialog(
            title: const Text('Select Purchase Order(s)'),
            content: SizedBox(
              width: 420,
              child: ListView(
                shrinkWrap: true,
                children: openPos.map((po) {
                  final orderNo = po['order_no'] as String;
                  final currency = po['currency'];
                  final ccy = currency is Map ? currency['currency_id'] as String? : null;
                  return CheckboxListTile(
                    value: chosen.contains(orderNo),
                    title: Text(orderNo, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                    subtitle: Text('${po['order_date']} · ${ccy ?? ''}', style: const TextStyle(fontSize: 12)),
                    onChanged: (v) => setDialogState(() {
                      if (v == true) { chosen.add(orderNo); } else { chosen.remove(orderNo); }
                    }),
                  );
                }).toList(),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.of(dialogContext, rootNavigator: true).pop(null),
                  child: const Text('Cancel')),
              FilledButton(
                onPressed: chosen.isEmpty ? null : () => Navigator.of(dialogContext, rootNavigator: true)
                    .pop(openPos.where((po) => chosen.contains(po['order_no'])).toList()),
                child: const Text('Add Selected'),
              ),
            ],
          );
        });
      },
    );
  }

  Future<void> _consolidatePos(List<Map<String, dynamic>> pos) async {
    // Default the GRN's rate to the FIRST consolidated PO's own agreed
    // rate — only on the very first PO added to this GRN, so a later
    // "Add more POs" call never clobbers a rate the user may have already
    // edited. If multiple POs (rarely, in different rates) are picked at
    // once, the first one wins as the default; the user can still edit it.
    if (_consolidatedPoOrderNos.isEmpty && pos.isNotEmpty) {
      final rateToBase  = (pos.first['rate_to_base']  as num? ?? 1).toDouble();
      final rateToLocal = (pos.first['rate_to_local'] as num? ?? 1).toDouble();
      setState(() {
        _rateToBaseCtrl.text  = rateToBase.toString();
        _rateToLocalCtrl.text = rateToLocal.toString();
      });
    }
    setState(() => _consolidating = true);
    final session = ref.read(sessionProvider)!;
    var addedLines = 0;
    try {
      for (final po in pos) {
        final orderNo   = po['order_no'] as String;
        final orderDate = po['order_date'] as String;

        final pendingLines = await _ds.getPendingPoLines(
            clientId: session.clientId, companyId: session.companyId, orderNo: orderNo, orderDate: orderDate,
            excludeGrnNo: _grnNo);
        if (pendingLines.isEmpty) {
          if (mounted) _showSnack('$orderNo has no pending quantity left to receive.', color: AppColors.secondary);
          continue;
        }

        if (_billToCtrl.text.isEmpty || _shipToCtrl.text.isEmpty) {
          setState(() {
            if (_billToCtrl.text.isEmpty) _billToCtrl.text = po['bill_to'] as String? ?? '';
            if (_shipToCtrl.text.isEmpty) _shipToCtrl.text = po['ship_to'] as String? ?? '';
          });
        }

        for (final pl in pendingLines) {
          final product    = pl['product'] as Map<String, dynamic>?;
          final pending    = pl['pending_qty'] as double;
          final convFactor = (pl['uom_conversion_factor'] as num? ?? 1).toDouble();

          final row = _newLineRow()
            ..productId          = pl['product_id'] as String
            ..productDisplay     = product != null ? '[${product['product_code']}] ${product['product_name']}' : ''
            ..trackingType       = product?['tracking_type'] as String? ?? 'NONE'
            ..uomId              = pl['uom_id'] as String?
            ..convFactorLocked   = true
            ..taxGroupId         = pl['tax_group_id'] as String?
            ..departmentId       = pl['department_id'] as String?
            ..consumptionAreaId  = pl['consumption_area_id'] as String?
            ..sourcePoOrderNo    = orderNo
            ..sourcePoOrderDate  = orderDate
            ..sourcePoLineSerial = pl['serial_no'] as int?
            ..allowedCostVariance = (product?['allowed_cost_variance'] as num? ?? 0).toDouble();
          row.descCtrl.text       = pl['item_description'] as String? ?? '';
          row.convFactorCtrl.text = convFactor.toString();
          unawaited(_loadLastCostPrice(row, row.productId!));
          // Populate uomOptions (for the dropdown's own label rendering) —
          // the PO's own uomId/convFactor above are authoritative and kept
          // untouched (resetSelection: false).
          unawaited(_loadUomOptionsForLine(row, row.productId!, resetSelection: false));
          row.qtyPackCtrl.text    = convFactor > 0 ? (pending / convFactor).toStringAsFixed(4) : pending.toString();
          row.qtyLooseCtrl.text   = '0';
          row.rateCtrl.text       = (pl['rate'] as num? ?? 0).toString();
          row.discountPctCtrl.text = (pl['discount_percent'] as num? ?? 0).toString();
          _lines.add(row);
          addedLines++;
        }

        final poCharges = await _ds.getPoChargeLinesForOrder(
            clientId: session.clientId, companyId: session.companyId, orderNo: orderNo, orderDate: orderDate);
        for (final pc in poCharges) {
          _charges.add(_GrnChargeRow(
            chargeId:        pc['charge_id'] as String,
            chargeName:      pc['charge_name'] as String,
            isTaxable:       pc['is_taxable'] as bool? ?? false,
            taxId:           pc['tax_id'] as String?,
            nature:          pc['nature'] as String? ?? 'ADD',
            glAccountId:     pc['gl_account_id'] as String?,
            amountOrPercent: pc['amount_or_percent'] as String? ?? 'AMOUNT',
            sourcePoOrderNo:   orderNo,
            sourcePoOrderDate: orderDate,
            initialValue: ((pc['amount_or_percent'] == 'PERCENT' ? pc['percent'] : pc['amount']) ?? 0).toString(),
          ));
        }

        _consolidatedPoOrderNos.add(orderNo);
      }
      if (mounted) {
        setState(() {});
        if (addedLines > 0) _showSnack('Added $addedLines line(s) from the selected order(s).', color: AppColors.positive);
      }
    } catch (e, st) {
      AppLogger.error('GrnAddFromPo', e, st);
      if (mounted) _showSnack(ErrorPresenter.format(e, action: 'add lines from the selected purchase order'), color: AppColors.negative);
    } finally {
      if (mounted) setState(() => _consolidating = false);
    }
  }

  void _removeConsolidatedPo(String orderNo) {
    setState(() {
      _lines.where((l) => l.sourcePoOrderNo == orderNo).toList().forEach((l) { l.dispose(); _lines.remove(l); });
      _charges.where((c) => c.sourcePoOrderNo == orderNo).toList().forEach((c) { c.dispose(); _charges.remove(c); });
      _consolidatedPoOrderNos.remove(orderNo);
    });
  }

  // ── Batch / Serial management ────────────────────────────────────────────

  void _addBatchRow(_GrnLineRow line) => setState(() => line.batchRows.add(_GrnBatchRow()));
  void _removeBatchRow(_GrnLineRow line, _GrnBatchRow row) => setState(() { row.dispose(); line.batchRows.remove(row); });
  void _addSerialRow(_GrnLineRow line) => setState(() => line.serialRows.add(_GrnSerialRow()));
  void _removeSerialRow(_GrnLineRow line, _GrnSerialRow row) => setState(() { row.dispose(); line.serialRows.remove(row); });

  /// null = OK to save/approve; otherwise the reason it's blocked.
  String? _batchSerialError(_GrnLineRow row) {
    if (row.trackingType == 'BATCH' || row.trackingType == 'BATCH_WITH_EXPIRY') {
      if (row.batchRows.isEmpty) return null; // allowed to leave un-split at draft stage
      if ((row.batchQtySum - row.baseQty).abs() > 0.0001) {
        return 'Batch quantities for "${row.productDisplay}" total ${row.batchQtySum.toStringAsFixed(2)} '
            'but the line quantity is ${row.baseQty.toStringAsFixed(2)}.';
      }
      if (row.trackingType == 'BATCH_WITH_EXPIRY' && row.batchRows.any((b) => b.expiryDate == null)) {
        return 'Every batch on "${row.productDisplay}" needs an expiry date.';
      }
    } else if (row.trackingType == 'SERIAL') {
      if (row.serialRows.isEmpty) return null;
      if (row.serialRows.length != row.baseQty.round() || (row.baseQty - row.baseQty.roundToDouble()).abs() > 0.0001) {
        return 'Serial numbers for "${row.productDisplay}" (${row.serialRows.length}) must match the line quantity '
            '(${row.baseQty.toStringAsFixed(0)}).';
      }
      if (row.serialRows.any((s) => s.serialCtrl.text.trim().isEmpty)) {
        return 'Every serial row on "${row.productDisplay}" needs a serial number.';
      }
    }
    return null;
  }

  // ── Computed totals ───────────────────────────────────────────────────────

  void _recompute() {
    double grnValueBeforeCharges = 0;
    for (final l in _lines) {
      l.baseQty        = l.qtyPack * l.convFactor + l.qtyLoose;
      l.grossAmount    = l.baseQty * l.rate;
      l.discountAmount = l.grossAmount * l.discountPct / 100;
      l.taxableAmount  = l.grossAmount - l.discountAmount;
      final ratePct    = l.taxGroupId != null ? (_taxGroupRatePct[l.taxGroupId] ?? 0) : 0;
      l.taxAmount       = l.taxableAmount * ratePct / 100;
      l.finalAmount     = l.taxableAmount + l.taxAmount;
      grnValueBeforeCharges += l.taxableAmount;
    }

    for (final c in _charges) {
      c.amount = c.amountOrPercent == 'PERCENT'
          ? grnValueBeforeCharges * c.value / 100
          : c.value;
      final chargeRatePct = c.isTaxable && c.taxId != null ? (_taxRatePct[c.taxId] ?? 0) : 0;
      c.taxAmount        = c.amount * chargeRatePct / 100;
      c.allocationFactor = grnValueBeforeCharges > 0 ? c.amount / grnValueBeforeCharges : 0;
    }

    for (final l in _lines) {
      double share = 0;
      for (final c in _charges) {
        final signed = c.nature == 'DEDUCT' ? -c.allocationFactor : c.allocationFactor;
        share += signed * l.taxableAmount;
      }
      l.chargeAmount  = share;
      l.landedAmount  = l.finalAmount + l.chargeAmount;
    }
  }

  double get _grossTotal     => _lines.fold(0.0, (s, l) => s + l.grossAmount);
  double get _discountTotal  => _lines.fold(0.0, (s, l) => s + l.discountAmount);
  double get _itemTaxTotal   => _lines.fold(0.0, (s, l) => s + l.taxAmount);
  double get _chargesTotal   => _charges.fold(0.0, (s, c) => s + (c.nature == 'DEDUCT' ? -c.amount : c.amount));
  double get _chargeTaxTotal => _charges.fold(0.0, (s, c) => s + c.taxAmount);
  double get _grandTotal     => _lines.fold(0.0, (s, l) => s + l.finalAmount) + _chargesTotal + _chargeTaxTotal;

  // ── Save / Approve ────────────────────────────────────────────────────────

  String? get _orderLineError {
    if (_receiptMode != 'AGAINST_PO' || !Responsive.isMobile(context)) return null;
    final unlinked = _lines.any((l) => (l.sourcePoOrderNo ?? '').isEmpty ||
        (l.sourcePoOrderDate ?? '').isEmpty || l.sourcePoLineSerial == null);
    return unlinked ? 'Each item must come from a purchase order. Remove unlinked items and use Add from PO.' : null;
  }

  Future<bool> _saveDraft() async {
    if (_picking || _saving) return false;
    final orderError = _orderLineError;
    if (orderError != null) { _showSnack(orderError); return false; }
    if (_supplierId == null) { _showSnack('Select a supplier.'); return false; }
    if (_grnCurrencyId == null) { _showSnack('Select a currency.'); return false; }
    if (_locationId == null) { _showSnack('Select a location.'); return false; }
    if (ref.read(sessionProvider)!.offlineMode) {
      if (!_locations.any((l) => l['id'] == _locationId)) {
        _showSnack('Check your posting location and sync Locations & Currencies.');
        return false;
      }
      if ([_rateToBaseCtrl, _rateToLocalCtrl].any((ctrl) {
        final rate = double.tryParse(ctrl.text);
        return rate == null || !rate.isFinite || rate <= 0;
      })) {
        _showSnack('Enter the missing exchange rate or sync Locations & Currencies.');
        return false;
      }
    }
    final activeLines = _lines.where((l) => l.productId != null).toList();
    if (activeLines.isEmpty) { _showSnack('Add at least one line item.'); return false; }
    for (final l in activeLines) {
      final err = _batchSerialError(l);
      if (err != null) { _showSnack(err, color: AppColors.negative); return false; }
    }
    // Real bug found live (Sales Order/Quotation) applies here too: a
    // charge's Amount field accepted a negative number with no check.
    for (final c in _charges) {
      if (c.value < 0) { _showSnack('${c.chargeName}: amount cannot be negative.', color: AppColors.negative); return false; }
    }

    final submitted = _formValues();
    setState(() { _saving = true; _actionError = null; });
    final session = ref.read(sessionProvider)!;
    try {
      final header = {
        'client_id':             session.clientId,
        'company_id':            session.companyId,
        'location_id':           _locationId,
        'grn_no':                _grnNo ?? '',
        'grn_date':              _fmtDate(_grnDate),
        'supplier_id':           _supplierId,
        'receipt_mode':          _receiptMode,
        'supplier_delivery_no':  _supplierDeliveryNoCtrl.text,
        'supplier_delivery_date': _supplierDeliveryDate != null ? _fmtDate(_supplierDeliveryDate!) : '',
        'grn_currency_id':       _grnCurrencyId,
        'rate_to_base':          _rateToBase,
        'rate_to_local':         _rateToLocal,
        'gross_amount':          _grossTotal,
        'discount_amount':       _discountTotal,
        'charges_amount':        _chargesTotal,
        'item_tax_amount':       _itemTaxTotal,
        'charge_tax_amount':     _chargeTaxTotal,
        'grand_total':           _grandTotal,
        'bill_to':               _billToCtrl.text,
        'ship_to':               _shipToCtrl.text,
        'remarks':               _remarksCtrl.text,
      };

      var serial = 1;
      final lines = <Map<String, dynamic>>[];
      final batches = <Map<String, dynamic>>[];
      final serials = <Map<String, dynamic>>[];
      for (final l in activeLines) {
        final lineSerial = serial++;
        lines.add({
          'serial_no':              lineSerial,
          'product_id':             l.productId,
          'source_po_order_no':     l.sourcePoOrderNo ?? '',
          'source_po_order_date':   l.sourcePoOrderDate ?? '',
          'source_po_line_serial':  l.sourcePoLineSerial,
          'item_description':       l.descCtrl.text,
          'uom_id':                 l.uomId,
          'uom_conversion_factor':  l.convFactor,
          'qty_pack':               l.qtyPack,
          'qty_loose':              l.qtyLoose,
          'base_qty':               l.baseQty,
          'rate':                   l.rate,
          'gross_amount':           l.grossAmount,
          'discount_percent':       l.discountPct,
          'discount_amount':        l.discountAmount,
          'tax_group_id':           l.taxGroupId ?? '',
          'tax_amount':             l.taxAmount,
          'final_amount':           l.finalAmount,
          'base_amount':            l.finalAmount * _rateToBase,
          'local_amount':           l.finalAmount * _rateToLocal,
          'charge_amount':          l.chargeAmount,
          'landed_amount':          l.landedAmount,
          'department_id':          l.departmentId ?? '',
          'consumption_area_id':    l.consumptionAreaId ?? '',
          'barcode':                l.matchedBarcode ?? '',
        });
        for (final b in l.batchRows) {
          batches.add({
            'line_serial': lineSerial,
            'batch_no':    b.batchNoCtrl.text,
            'expiry_date': b.expiryDate != null ? _fmtDate(b.expiryDate!) : '',
            'manufacturing_date': b.manufacturingDate != null ? _fmtDate(b.manufacturingDate!) : '',
            'qty_pack':    b.qtyPack,
            'qty_loose':   b.qtyLoose,
            'base_qty':    b.qtyPack * l.convFactor + b.qtyLoose,
          });
        }
        for (final s in l.serialRows) {
          serials.add({'line_serial': lineSerial, 'serial_no': s.serialCtrl.text.trim()});
        }
      }

      var chargeSerial = 1;
      final charges = _charges.map((c) => {
        'serial_no':           chargeSerial++,
        'charge_id':           c.chargeId,
        'charge_name':         c.chargeName,
        'is_taxable':          c.isTaxable,
        'tax_id':              c.taxId ?? '',
        'nature':              c.nature,
        'gl_account_id':       c.glAccountId ?? '',
        'amount_or_percent':   c.amountOrPercent,
        'percent':             c.amountOrPercent == 'PERCENT' ? c.value : null,
        'amount':              c.amount,
        'tax_amount':          c.taxAmount,
        'allocation_factor':   c.allocationFactor,
        'source_po_order_no':  c.sourcePoOrderNo ?? '',
        'source_po_order_date': c.sourcePoOrderDate ?? '',
      }).toList();

      if (session.offlineMode) {
        final localId = await ref.read(syncEngineProvider).queueDraft(
          documentType: 'GRN', numberField: 'grn_no',
          endpoint:     '/rpc/fn_save_grn',
          payload:      {'p_header': header, 'p_lines': lines, 'p_batches': batches,
              'p_serials': serials, 'p_charges': charges, 'p_user_id': session.userId},
          cache: (id) => _ds.cacheGrnLocally(
            effectiveGrnNo: id, header: header, lines: lines, batches: batches, serials: serials, charges: charges),
        );
        if (mounted) {
          setState(() { _grnNo = localId; _savedValues = submitted; _saving = false; });
          _showSnack('Saved offline — will sync when online.', color: AppColors.secondary);
          return true;
        }
      } else {
        final grnNo = await _ds.save(
            header: header, lines: lines, batches: batches, serials: serials, charges: charges, userId: session.userId);
        unawaited(_ds.cacheGrnLocally(
            effectiveGrnNo: grnNo, header: header, lines: lines, batches: batches, serials: serials, charges: charges));
        if (mounted) {
          setState(() { _grnNo = grnNo; _savedValues = submitted; _saving = false; });
          _showSnack('Draft saved — $grnNo', color: AppColors.positive);
          return true;
        }
      }
    } catch (e, st) {
      AppLogger.error('GrnSave', e, st);
      if (mounted && Responsive.isMobile(context)) unawaited(_alert(ErrorPresenter.format(e, action: 'save this GRN')));
      if (mounted) setState(() { _saving = false; _actionError = ErrorPresenter.format(e, action: 'save this GRN'); });
    }
    return false;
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
        'grn_no':                _grnNo ?? '',
        'grn_date':              _displayDate(_grnDate),
        'status':                _status,
        'receipt_mode':          _receiptMode == 'AGAINST_PO' ? 'Against PO' : 'Direct',
        'supplier_name':         _supplierDisplay ?? '',
        'currency_code':         _grnCurrencyCode ?? '',
        'supplier_delivery_no':  _supplierDeliveryNoCtrl.text,
        'bill_to':               _billToCtrl.text,
        'ship_to':               _shipToCtrl.text,
        'remarks':               _remarksCtrl.text,
      },
      'signatures': {
        'prepared_by': _preparedByName,
        'authorised_by': _authorisedByName,
      },
      'lines': _lines.where((l) => l.productId != null).map((l) {
        final desc = l.productDisplay.contains('] ') ? l.productDisplay.split('] ').last : l.productDisplay;
        final uomLabel = _uoms.where((u) => u['id'] == l.uomId).map((u) => u['description'] as String).firstOrNull;
        return {
          'product_name': desc,
          'uom_label':    uomLabel ?? '',
          'base_qty':     l.baseQty,
          'rate':         l.rate,
          'final_amount': l.finalAmount,
        };
      }).toList(),
      'charges': _charges.map((c) => {'charge_name': c.chargeName, 'amount': c.amount}).toList(),
      'totals': {
        'gross_amount':    _grossTotal,
        'discount_amount': _discountTotal,
        'item_tax_amount': _itemTaxTotal,
        'charges_amount':  _chargesTotal,
        'grand_total':     _grandTotal,
      },
    };
  }

  Future<void> _printGrn() async {
    if (_grnNo == null) return;
    setState(() => _printing = true);
    try {
      final company  = await ref.read(companyDetailsProvider.future) ?? <String, dynamic>{};
      final template = await ref.read(printTemplateProvider('GRN').future);
      final document = _buildPrintDocument(company);
      final session = ref.read(sessionProvider);
      await PrintEngine.printDocument(
        template: template,
        document: document,
        filename: '$_grnNo.pdf',
        printedByName: session?.fullName,
        printedOn: DateTime.now(),
      );
    } catch (e, st) {
      AppLogger.error('GrnPrint', e, st);
      if (mounted) _showSnack(ErrorPresenter.format(e, action: 'print this document'), color: AppColors.negative);
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  // ── Approve ───────────────────────────────────────────────────────────────

  String? _validateForApprove() {
    final orderError = _orderLineError;
    if (orderError != null) return orderError;
    final activeLines = _lines.where((l) => l.productId != null).toList();
    if (activeLines.isEmpty) return 'Add at least one line item before approving.';
    for (final l in activeLines) {
      if (l.baseQty <= 0) return 'Every line needs a quantity greater than zero.';
      if (l.uomId == null) return 'Every line needs a UOM selected.';
      final err = _batchSerialError(l);
      if (err != null) return err;
    }
    return null;
  }

  Future<void> _approveGrn() async {
    final validationError = _validateForApprove();
    if (validationError != null) {
      _showSnack(validationError, color: AppColors.negative);
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        scrollable: Responsive.isMobile(context),
        title: const Text('Approve Goods Receipt'),
        content: const Text('Once approved, stock and cost will be posted and this GRN can no longer be edited. Continue?'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context, rootNavigator: true).pop(false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.of(context, rootNavigator: true).pop(true),
            style: FilledButton.styleFrom(backgroundColor: Responsive.isMobile(context) ? green : AppColors.secondary),
            child: const Text('Approve'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    if (_grnNo == null) {
      final saved = await _saveDraft();
      if (!saved) return;
    }

    final session = ref.read(sessionProvider)!;
    setState(() { _approving = true; _actionError = null; });
    try {
      await _ds.approve(
        clientId: session.clientId, companyId: session.companyId,
        grnNo: _grnNo!, grnDate: _fmtDate(_grnDate), approvedBy: session.userId);
      // Re-fetch the header for the posted_voucher_no/date fn_approve_grn just
      // assigned, so the Posted Journal Entries section can appear immediately
      // without a full page reload.
      final refreshed = await _ds.getHeader(
        clientId: session.clientId, companyId: session.companyId, grnNo: _grnNo!, grnDate: _fmtDate(_grnDate));
      if (mounted) {
        setState(() {
          _status = 'APPROVED';
          _approving = false;
          _postedVoucherNo   = refreshed?.postedVoucherNo;
          _postedVoucherDate = refreshed?.postedVoucherDate;
        });
        _showSnack('$_grnNo approved.', color: AppColors.positive);
      }
      if (_postedVoucherNo != null && _postedVoucherDate != null) {
        unawaited(_loadPostedVoucherLines());
      }
    } catch (e, st) {
      AppLogger.error('GrnApprove', e, st);
      if (mounted && Responsive.isMobile(context)) unawaited(_alert(ErrorPresenter.format(e, action: 'approve this GRN')));
      if (mounted) setState(() { _approving = false; _actionError = ErrorPresenter.format(e, action: 'approve this GRN'); });
    }
  }

  // ── Helpers ───────────────────────────────────────────────────────────────

  String _fmtDate(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  String _displayDate(DateTime? d) {
    if (d == null) return 'Select date';
    const m = ['', 'Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
    return '${d.day.toString().padLeft(2, '0')} ${m[d.month]} ${d.year}';
  }

  void _showSnack(String msg, {Color? color}) {
    if (!mounted) return;
    if (Responsive.isMobile(context) && (color == null || color == AppColors.negative)) {
      unawaited(_alert(msg));
      return;
    }
    final mobile = Responsive.isMobile(context);
    final room = MediaQuery.sizeOf(context).height - MediaQuery.viewInsetsOf(context).bottom;
    final aboveActions = mobile && room >= DocumentUi.target * 6;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg, maxLines: aboveActions ? 3 : null),
      behavior: aboveActions ? SnackBarBehavior.floating : null,
      margin: aboveActions ? DocumentUi.inset.copyWith(bottom: DocumentUi.target * 2 + DocumentUi.xl) : null,
      backgroundColor: mobile ? green : color,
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

    if (!_loading) _recompute();

    final canSave      = _status == 'DRAFT' && (_grnNo == null ? canAdd : canEdit);
    final showApprove  = _status == 'DRAFT' && !isOffline && canApprove && _grnNo != null;
    final locked       = _status != 'DRAFT';

    // The phone keeps Save Draft and Approve beside the receipt total.
    refreshScreenHeader();
    if (isMobile) {
      if (_loading) return const DocumentLoading();
      if (_error != null) return DocumentLoadProblem('Could not open this goods receipt. Please try again.', _init);
      return _PhoneReceipt(page: this, locked: locked || !canSave, save: canSave, approve: showApprove);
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
                      _buildHeaderCard(locked, isMobile),
                      const SizedBox(height: 16),
                      _buildAdditionalDetails(locked),
                      const SizedBox(height: 20),
                      if (_receiptMode == 'AGAINST_PO') ...[_buildConsolidationSection(locked), const SizedBox(height: 20)],
                      _buildLinesSection(locked, isMobile),
                      const SizedBox(height: 20),
                      _buildChargesSection(locked, isMobile),
                      const SizedBox(height: 12),
                      _buildTotalsBar(),
                      if (_status == 'APPROVED' && _postedVoucherNo != null) ...[
                        const SizedBox(height: 20),
                        _buildPostedVoucherSection(),
                      ],
                    ],
                  ),
                ),
        ),
      ],
    );
  }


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
    // Receipt Mode, Supplier and Currency all lock together the instant a
    // supplier is chosen for an Against-PO GRN — picking a supplier there
    // happens via the dedicated wizard (_startAgainstPoWizard), not by
    // typing into the header, and there's no supported way to change any of
    // the three afterward short of abandoning the draft.
    // Order consolidation requires the live list of pending order lines.
    final offline = ref.watch(sessionProvider)?.offlineMode ?? false;
    final modeLocked = offline || locked || _supplierId != null || (isMobile && _lines.isNotEmpty);
    final currencyLocked = locked || (_receiptMode == 'AGAINST_PO' && _supplierId != null);
    // Date locks once the document has a real number too, not just once
    // approved — a saved DRAFT's date should not be silently changeable
    // after the fact (real bug reported live).
    final dateLocked = locked || _grnNo != null;

    final receiptModeField = SakalFieldCard(
      label: 'Receipt Mode', required: true, editable: !modeLocked,
      child: DropdownButtonFormField<String>(
        decoration: bare, isExpanded: true, isDense: true, itemHeight: null, style: style,
        key: isMobile ? ValueKey(_receiptMode) : null,
        initialValue: _receiptMode,
        items: const [
          DropdownMenuItem(value: 'DIRECT', child: Text('Direct')),
          DropdownMenuItem(value: 'AGAINST_PO', child: Text('Against PO')),
        ],
        onChanged: modeLocked ? null : (v) => _onReceiptModeChanged(v!),
      ),
    );
    final grnNoField = SakalFieldCard.readOnly(label: 'GRN No', value: _grnNo ?? '(auto on save)');
    final grnDateField = SakalFieldCard(
      label: 'GRN Date', required: true, editable: !locked,
      child: InkWell(
        onTap: dateLocked ? null : () => _pickDate(_grnDate, (d) {
            setState(() => _grnDate = d);
            if (offline) _fetchRates();
          }),
        child: Row(children: [
          Expanded(child: Text(_displayDate(_grnDate), style: style)),
          Icon(Icons.calendar_today_outlined, size: 15, color: locked ? AppColors.textDisabled : AppColors.primary),
        ]),
      ),
    );

    // Against-PO picks its supplier through the dedicated wizard
    // (_startAgainstPoWizard) — the header field is read-only display for
    // that mode, never a free-text search, and locks immediately.
    final supplierField = _receiptMode == 'AGAINST_PO'
        ? SakalFieldCard.readOnly(
            label: 'Supplier',
            value: _supplierDisplay?.isNotEmpty == true ? _supplierDisplay! : '(select via wizard)',
          )
        : SakalFieldCard(
            label: 'Supplier', required: true, editable: !locked,
            child: KeyedSubtree(
              key: const Key('grn_supplier_picker'),
              child: _searchField<Map<String, dynamic>>(
                options: _suppliers,
                initialText: _supplierDisplay ?? '',
                locked: locked,
                displayString: (a) => '[${a['account_code']}] ${a['account_name']}',
                matches: (a, q) => (a['account_code'] as String? ?? '').toLowerCase().contains(q) ||
                    (a['account_name'] as String? ?? '').toLowerCase().contains(q),
                onSelected: (a) => _onSupplierSelected(a),
                onCleared: () => setState(() { _supplierId = null; _supplierDisplay = ''; }),
              ),
            ),
          );
    final locationField = SakalFieldCard(
      label: 'Location', required: true, editable: !locked,
      child: DropdownButtonFormField<String>(
        key: const Key('grn_location'),
        decoration: bare, isExpanded: true, isDense: true, itemHeight: null, style: style,
        initialValue: _locationId,
        hint: isMobile ? const DocumentText('Select location', color: muted) : null,
        items: _locations.map((l) => DropdownMenuItem(value: l['id'] as String,
            child: Text(l['location_name'] as String, overflow: TextOverflow.ellipsis, style: style))).toList(),
        onChanged: locked ? null : (v) {
          setState(() => _locationId = v);
          if (offline) _fetchRates();
        },
      ),
    );

    final currAsync = ref.watch(currenciesProvider);
    final currencyRow = currAsync.when(
      data: (currencies) {
        final currencyField = SakalFieldCard(
          label: 'Currency', required: true, editable: !currencyLocked,
          child: DropdownButtonFormField<String>(
            decoration: bare, isExpanded: true, isDense: true, itemHeight: null, style: style,
            initialValue: _grnCurrencyId,
            hint: isMobile ? const DocumentText('Select currency', color: muted) : null,
            items: currencies.map((c) => DropdownMenuItem(value: c['id'] as String,
                child: Text('${c['currency_id']} — ${c['currency_name']}', overflow: TextOverflow.ellipsis, style: style))).toList(),
            onChanged: currencyLocked ? null : (v) {
              final c = currencies.where((x) => x['id'] == v).firstOrNull;
              if (c != null) _onCurrencySelected(c);
            },
          ),
        );
        final rateBaseField = SakalFieldCard(
          label: isMobile ? 'Base rate ($_baseCurrency)' : 'Rate → Base ($_baseCurrency)', editable: !locked,
          child: TextFormField(
            controller: _rateToBaseCtrl, enabled: !locked,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: bare, style: style,
            onChanged: (_) => setState(() {}),
          ),
        );
        final rateLocalField = SakalFieldCard(
          label: isMobile ? 'Local rate ($_localCurrency)' : 'Rate → Local ($_localCurrency)', editable: !locked,
          child: TextFormField(
            controller: _rateToLocalCtrl, enabled: !locked,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: bare, style: style,
            onChanged: (_) => setState(() {}),
          ),
        );
        if (isMobile) {
          return Column(children: [
            currencyField,
            const SizedBox(height: DocumentUi.sm),
            _Fields([rateBaseField, rateLocalField]),
          ]);
        }
        return SakalFieldRow(isMobile: isMobile, children: [currencyField, rateBaseField, rateLocalField]);
      },
      loading: () => const SizedBox(height: 56, child: Center(child: CircularProgressIndicator(strokeWidth: 2))),
      error: (e, _) => Text('Could not load currencies: $e'),
    );

    final supplierDeliveryNoField = SakalFieldCard(
      label: 'Supplier Delivery No', editable: !locked,
      child: TextFormField(controller: _supplierDeliveryNoCtrl, enabled: !locked, decoration: bare, style: style),
    );
    final supplierDeliveryDateField = SakalFieldCard(
      label: 'Supplier Delivery Date', editable: !locked,
      child: InkWell(
        onTap: locked ? null : () => _pickDate(_supplierDeliveryDate, (d) => setState(() => _supplierDeliveryDate = d)),
        child: Row(children: [
          Expanded(child: Text(_displayDate(_supplierDeliveryDate), style: style)),
          Icon(Icons.calendar_today_outlined, size: 15, color: locked ? AppColors.textDisabled : AppColors.primary),
        ]),
      ),
    );

    if (isMobile) {
      final delivery = _Fields([supplierDeliveryNoField, supplierDeliveryDateField]);
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        DocumentPanel(Column(children: [
          if (_grnNo != null) ...[
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(Icons.tag_rounded, color: green, size: DocumentUi.icon),
              gap,
              Expanded(child: DocumentText(_grnNo!, color: green, bold: true, size: DocumentUi.title)),
            ]),
            space,
          ],
          _Fields([receiptModeField, grnDateField]),
          space, supplierField, space, locationField, space, currencyRow,
          if (_initialDelivery) ...[space, delivery],
        ])),
        if (!_initialDelivery) ...[
          space,
          DocumentSection(Icons.local_shipping_outlined, 'Delivery reference',
              Padding(padding: DocumentUi.inset, child: delivery)),
        ],
      ]);
    }

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: const BorderSide(color: AppColors.border)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SakalFieldRow(isMobile: isMobile, spans: const [2, 3, 3], children: [receiptModeField, grnNoField, grnDateField]),
          const SizedBox(height: 12),
          SakalFieldRow(isMobile: isMobile, spans: const [3, 2], children: [supplierField, locationField]),
          const SizedBox(height: 12),
          currencyRow,
          const SizedBox(height: 12),
          SakalFieldRow(isMobile: isMobile, children: [supplierDeliveryNoField, supplierDeliveryDateField]),
        ]),
      ),
    );
  }

  Widget _buildAdditionalDetails(bool locked) {
    final isCompact = ref.watch(isCompactDensityProvider);
    const bare  = SakalFieldCard.bareDecoration;
    final style = SakalFieldCard.valueTextStyle(isCompact);
    Widget multilineField(String label, TextEditingController ctrl) => SakalFieldCard(
      label: label, editable: !locked, height: 72,
      child: TextFormField(controller: ctrl, enabled: !locked, maxLines: 2, decoration: bare, style: style),
    );

    if (Responsive.isMobile(context)) {
      return DocumentSection(Icons.notes_rounded, 'Additional Details',
          Padding(padding: DocumentUi.inset, child: Column(children: [
            multilineField('Bill To', _billToCtrl), space, multilineField('Ship To', _shipToCtrl), space,
            multilineField('Remarks', _remarksCtrl),
          ])), note: 'Bill to, ship to and remarks');
    }
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: const BorderSide(color: AppColors.border)),
      child: ExpansionTile(
        title: const Text('Additional Details', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
        subtitle: const Text('Bill To / Ship To / Remarks', style: TextStyle(fontSize: 11)),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(children: [
              multilineField('Bill To', _billToCtrl),
              const SizedBox(height: 10),
              multilineField('Ship To', _shipToCtrl),
              const SizedBox(height: 10),
              multilineField('Remarks', _remarksCtrl),
            ]),
          ),
        ],
      ),
    );
  }

  // ── Against-PO consolidation section ─────────────────────────────────────

  Widget _buildConsolidationSection(bool locked) => Card(
    elevation: 0,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: const BorderSide(color: AppColors.border)),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Expanded(
              child: Text('Purchase Orders', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                  overflow: TextOverflow.ellipsis),
            ),
            if (!locked)
              TextButton.icon(
                onPressed: _consolidating ? null : _addMorePos,
                icon: _consolidating
                    ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.add, size: 16),
                label: const Text('Add from PO'),
              ),
          ]),
          const SizedBox(height: 8),
          if (_consolidatedPoOrderNos.isEmpty)
            const Text('No purchase orders consolidated yet.', style: TextStyle(fontSize: 12, color: AppColors.textSecondary))
          else
            Wrap(spacing: 8, runSpacing: 8, children: _consolidatedPoOrderNos.map((orderNo) {
              final poDate = _lines.where((l) => l.sourcePoOrderNo == orderNo).firstOrNull?.sourcePoOrderDate;
              return Chip(
                label: Text(poDate != null ? '$orderNo · $poDate' : orderNo, style: const TextStyle(fontSize: 12)),
                onDeleted: locked ? null : () => _removeConsolidatedPo(orderNo),
              );
            }).toList()),
        ],
      ),
    ),
  );

  // ── Lines section ────────────────────────────────────────────────────────

  Widget _buildLinesSection(bool locked, bool isMobile) {
    final companyEnablesBarcode = ref.read(sessionProvider)?.enableBarcode ?? false;
    final showLooseQty = (ref.read(sessionProvider)?.qtyEntryMode ?? 'PACK_AND_LOOSE') != 'PACK_ONLY';
    // Computed once, then embedded either as a plain vertical spread
    // (mobile) or wrapped in SakalScrollableTable (desktop) below — see
    // CLAUDE.md's "Line-items grid" mandatory pattern.
    final lineWidgets = _lines.asMap().entries.map((e) => _buildLineCard(e.value, e.key, locked, isMobile)).toList();
    if (isMobile) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: DocumentText('Items · ${_lines.length}', bold: true, size: DocumentUi.title)),
          if (!locked && _receiptMode == 'DIRECT' && _lines.isNotEmpty)
            DocumentAction('Add Item', _selectProduct, icon: Icons.add, key: const Key('btn_add_line')),
        ]),
        space,
        if (_lines.isEmpty && !locked && _receiptMode == 'DIRECT')
          DocumentAction('Add Item', _selectProduct, icon: Icons.add, key: const Key('btn_add_line'))
        else if (_lines.isEmpty)
          const DocumentText('No items received', color: muted)
        else
          ...lineWidgets,
      ]);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          const Text('Line Items', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
          const Spacer(),
          if (!locked) TextButton.icon(key: const Key('btn_add_line'), onPressed: _insertLine, icon: const Icon(Icons.add, size: 16), label: const Text('Add Item')),
        ]),
        const SizedBox(height: 8),
        if (_lines.isEmpty)
          const Padding(padding: EdgeInsets.all(16), child: Text('No line items yet.'))
        else
          SakalScrollableTable(
            header: _buildLinesHeader(companyEnablesBarcode, showLooseQty),
            rows: lineWidgets,
          ),
      ],
    );
  }

  // Header row for the desktop line-items table — same widths as
  // _buildLineCard's own desktop Row below, so the dark SakalTableHeaderBar
  // lines up column-for-column with the data. Template:
  // sales_invoice_entry_screen.dart's _buildLineItemsHeader (the original
  // correct implementation this pattern was ported from).
  Widget _buildLinesHeader(bool companyEnablesBarcode, bool showLooseQty) {
    return SakalTableHeaderBar(cells: [
      if (companyEnablesBarcode) ...[SizedBox(width: 160, child: SakalTableHeaderBar.label('Barcode')), const SizedBox(width: 8)],
      SizedBox(width: 260, child: SakalTableHeaderBar.label('Product')),
      const SizedBox(width: 8),
      SizedBox(width: 140, child: SakalTableHeaderBar.label('UOM')),
      const SizedBox(width: 8),
      SizedBox(width: 100, child: SakalTableHeaderBar.label('Conv. Factor')),
      const SizedBox(width: 8),
      SizedBox(width: 100, child: SakalTableHeaderBar.label(showLooseQty ? 'Qty Pack' : 'Quantity')),
      if (showLooseQty) ...[const SizedBox(width: 8), SizedBox(width: 100, child: SakalTableHeaderBar.label('Qty Loose'))],
      const SizedBox(width: 8),
      SizedBox(width: 100, child: SakalTableHeaderBar.label('Rate')),
      const SizedBox(width: 8),
      SizedBox(width: 100, child: SakalTableHeaderBar.label('Discount %')),
      const SizedBox(width: 8),
      SizedBox(width: 170, child: SakalTableHeaderBar.label('Tax Group')),
      const SizedBox(width: 8),
      SizedBox(width: 170, child: SakalTableHeaderBar.label('Department')),
      const SizedBox(width: 8),
      SizedBox(width: 170, child: SakalTableHeaderBar.label('Consumption Area')),
      const SizedBox(width: 40), // reserves the delete-icon column's width
    ]);
  }

  Widget _buildLineCard(_GrnLineRow row, int idx, bool locked, bool isMobile) {
    final isCompact = ref.watch(isCompactDensityProvider);
    const bare  = SakalFieldCard.bareDecoration;
    final style = SakalFieldCard.valueTextStyle(isCompact);
    final showLooseQty = (ref.read(sessionProvider)?.qtyEntryMode ?? 'PACK_AND_LOOSE') != 'PACK_ONLY';
    final showBarcode = !row.isFromPo && (ref.read(sessionProvider)?.enableBarcode ?? false);
    final rowLocked = locked; // product/uom stay non-editable for PO-derived lines regardless of status

    final barcodeField = SakalFieldCard(
      label: 'Scan/Enter Barcode', editable: !locked,
      showLabel: isMobile,
      child: TextFormField(
        controller: row.barcodeCtrl, focusNode: row.barcodeFocusNode, enabled: !locked, decoration: bare, style: style,
        onFieldSubmitted: row.barcodeScan!.handleFieldSubmitted,
      ),
    );
    final productField = row.isFromPo
        ? SakalFieldCard.readOnly(label: 'Product', value: row.productDisplay, showLabel: isMobile)
        : SakalFieldCard(
            label: 'Product', required: true, editable: !locked,
            showLabel: isMobile,
            child: KeyedSubtree(
              key: Key('grn_line_product_$idx'),
              child: _searchField<Map<String, dynamic>>(
                options: _products,
                initialText: row.productDisplay,
                locked: locked,
                displayString: (p) => '[${p['product_code']}] ${p['product_name']}',
                matches: (p, q) => productMatchesBarcodeQuery(p, q),
                onSelected: (p) => _onProductSelected(row, p),
                onCleared: () => setState(() { row.productId = null; row.productDisplay = ''; row.convFactorLocked = false; row.uomOptions = []; row.uomId = null; }),
              ),
            ),
          );
    final uomField = SakalFieldCard(
      label: 'UOM', editable: !(rowLocked || row.isFromPo || row.convFactorLocked),
      showLabel: isMobile,
      child: row.uomLoading
          ? const Center(child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)))
          : DropdownButtonFormField<String>(
              decoration: bare, isExpanded: true, isDense: true, itemHeight: null, style: style,
              initialValue: row.uomId,
              items: row.uomOptions.map((u) => DropdownMenuItem(value: u['uom_id'] as String,
                  child: Text((u['uom'] as Map<String, dynamic>?)?['description'] as String? ?? '',
                      overflow: TextOverflow.ellipsis, style: style))).toList(),
              onChanged: (rowLocked || row.isFromPo || row.convFactorLocked) ? null : (v) {
                final opt = row.uomOptions.firstWhere((u) => u['uom_id'] == v);
                setState(() {
                  row.uomId = v;
                  row.convFactorCtrl.text = (opt['conversion_factor'] as num? ?? 1).toString();
                });
              },
            ),
    );
    // Always derived — either from the picked UOM's own conversion_factor
    // (rim_product_uom), a barcode match, or a consolidated PO line —
    // never user-typed.
    final convFactorField = SakalFieldCard.readOnly(
      label: 'Conv. Factor',
      value: row.convFactorCtrl.text,
      numeric: true,
      showLabel: isMobile,
    );
    final qtyPackField = SakalFieldCard(
      label: showLooseQty ? 'Qty Pack' : 'Quantity', editable: !locked,
      showLabel: isMobile,
      child: TextFormField(
        key: Key('grn_line_qty_$idx'),
        controller: row.qtyPackCtrl, enabled: !locked,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: bare, style: style,
        onChanged: (_) => setState(() {}),
      ),
    );
    final qtyLooseField = SakalFieldCard(
      label: 'Qty Loose', editable: !locked,
      showLabel: isMobile,
      child: TextFormField(
        controller: row.qtyLooseCtrl, enabled: !locked,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: bare, style: style,
        onChanged: (_) => setState(() {}),
      ),
    );
    final variancePct = _costVariancePct(row);
    final breached    = variancePct != null;
    final rateField = SakalFieldCard(
      label: 'Rate', editable: !locked && !row.isFromPo,
      showLabel: isMobile,
      child: TextFormField(
        key: Key('grn_line_rate_$idx'),
        controller: row.rateCtrl, enabled: !locked && !row.isFromPo,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: bare.copyWith(
          suffixIcon: breached
              ? Tooltip(
                  message: 'Last cost: ${row.lastCostPrice!.toStringAsFixed(4)} $_baseCurrency\n'
                      '${variancePct.toStringAsFixed(1)}% variance (allowed ${row.allowedCostVariance.toStringAsFixed(1)}%)',
                  child: const Icon(Icons.warning_amber_rounded, size: 16, color: AppColors.negative),
                )
              : (row.isFromPo ? const Icon(Icons.lock_outline, size: 14, color: AppColors.textSecondary) : null),
        ),
        style: style.copyWith(color: breached ? AppColors.negative : null),
        onChanged: (_) => setState(() {}),
      ),
    );
    final discField = SakalFieldCard(
      label: 'Discount %', editable: !locked && !row.isFromPo,
      showLabel: isMobile,
      child: TextFormField(
        controller: row.discountPctCtrl, enabled: !locked && !row.isFromPo,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: bare, style: style,
        onChanged: (_) => setState(() {}),
      ),
    );
    final taxGroupField = SakalFieldCard(
      label: 'Tax Group', editable: !locked && !row.isFromPo,
      showLabel: isMobile,
      child: DropdownButtonFormField<String?>(
        decoration: bare, isExpanded: true, isDense: true, itemHeight: null, style: style,
        initialValue: row.taxGroupId,
        items: [
          const DropdownMenuItem(value: null, child: Text('No Tax')),
          ..._taxGroups.map((g) => DropdownMenuItem(value: g['id'] as String,
              child: Text(g['group_name'] as String, overflow: TextOverflow.ellipsis))),
        ],
        onChanged: (locked || row.isFromPo) ? null : (v) => setState(() => row.taxGroupId = v),
      ),
    );
    final departmentField = SakalFieldCard(
      label: 'Department', editable: !locked,
      showLabel: isMobile,
      child: DropdownButtonFormField<String?>(
        decoration: bare, isExpanded: true, isDense: true, itemHeight: null, style: style,
        initialValue: row.departmentId,
        items: [
          const DropdownMenuItem(value: null, child: Text('—')),
          ..._departments.map((d) => DropdownMenuItem(value: d['id'] as String,
              child: Text(d['description'] as String, overflow: TextOverflow.ellipsis))),
        ],
        onChanged: locked ? null : (v) => setState(() => row.departmentId = v),
      ),
    );
    final consumptionAreaField = SakalFieldCard(
      label: 'Consumption Area', editable: !locked,
      showLabel: isMobile,
      child: DropdownButtonFormField<String?>(
        decoration: bare, isExpanded: true, isDense: true, itemHeight: null, style: style,
        initialValue: row.consumptionAreaId,
        items: [
          const DropdownMenuItem(value: null, child: Text('—')),
          ..._consumptionAreas.map((d) => DropdownMenuItem(value: d['id'] as String,
              child: Text(d['description'] as String, overflow: TextOverflow.ellipsis))),
        ],
        onChanged: locked ? null : (v) => setState(() => row.consumptionAreaId = v),
      ),
    );

    final descBody = !row.isFromPo
        ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            InkWell(
              onTap: () => setState(() => row.descExpanded = !row.descExpanded),
              child: Row(children: [
                Icon(row.descExpanded ? Icons.arrow_drop_down : Icons.arrow_right, size: 18, color: AppColors.textSecondary),
                Expanded(child: Text(
                  row.descExpanded ? 'Item Description' : (row.descCtrl.text.isEmpty ? 'Item Description' : row.descCtrl.text),
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                )),
              ]),
            ),
            if (row.descExpanded) ...[
              const SizedBox(height: 4),
              TextFormField(controller: row.descCtrl, enabled: !locked,
                  decoration: const InputDecoration(border: OutlineInputBorder(), isDense: true, labelText: 'Item Description'),
                  style: const TextStyle(fontSize: 13)),
            ],
          ])
        : null;

    final amountFooter = Wrap(spacing: 16, runSpacing: 4, children: [
      _amountTag('Gross', row.grossAmount),
      _amountTag('Discount', row.discountAmount),
      _amountTag('Tax', row.taxAmount),
      _amountTag('Final', row.finalAmount, bold: true),
      _amountTag('+ Charges', row.chargeAmount),
      _amountTag('Landed', row.landedAmount, bold: true, color: AppColors.secondary),
    ]);

    if (isMobile) {
      return _ReceiptLine(
        key: row.itemKey,
        title: row.productDisplay.isEmpty ? 'Find product' : '${idx + 1}. ${row.productDisplay}',
        po: row.sourcePoOrderNo,
        remove: locked ? null : () => _removeLine(row),
        pick: locked || !_canPickProduct || row.isFromPo ? null : () => _selectProduct(row),
        fields: Column(children: [
          if (showBarcode && row.matchedBarcode != null && _receiptMode == 'DIRECT')
            DocumentText('Barcode · ${row.matchedBarcode}', color: muted),
          _Fields([uomField, convFactorField, qtyPackField, if (showLooseQty) qtyLooseField, rateField, discField]),
        ]),
        tracking: row.trackingType == 'NONE' ? null : _buildBatchSerialEditor(row, locked),
        details: Column(children: [
          taxGroupField, space, _Fields([departmentField, consumptionAreaField]),
          if (descBody != null) ...[space, descBody],
        ]),
        amounts: amountFooter,
      );
    }

    // Desktop — a continuous row under _buildLinesHeader's dark bar, same
    // left-to-right column order/widths as that header so the two stay
    // pixel-aligned (see the "Line-items grid" mandatory pattern in
    // CLAUDE.md). companyEnablesBarcode (not the per-row showBarcode) drives
    // the reserved column so a PO-derived line's blank cell still lines up
    // under the header rather than shifting every column after it.
    final companyEnablesBarcode = ref.read(sessionProvider)?.enableBarcode ?? false;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.border))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (row.isFromPo)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text('PO: ${row.sourcePoOrderNo}', style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
          ),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (companyEnablesBarcode) ...[
            SizedBox(width: 160, child: showBarcode ? barcodeField : const SizedBox.shrink()),
            const SizedBox(width: 8),
          ],
          SizedBox(width: 260, child: productField),
          const SizedBox(width: 8),
          SizedBox(width: 140, child: uomField),
          const SizedBox(width: 8),
          SizedBox(width: 100, child: convFactorField),
          const SizedBox(width: 8),
          SizedBox(width: 100, child: qtyPackField),
          if (showLooseQty) ...[const SizedBox(width: 8), SizedBox(width: 100, child: qtyLooseField)],
          const SizedBox(width: 8),
          SizedBox(width: 100, child: rateField),
          const SizedBox(width: 8),
          SizedBox(width: 100, child: discField),
          const SizedBox(width: 8),
          SizedBox(width: 170, child: taxGroupField),
          const SizedBox(width: 8),
          SizedBox(width: 170, child: departmentField),
          const SizedBox(width: 8),
          SizedBox(width: 170, child: consumptionAreaField),
          SizedBox(
            width: 40,
            child: locked ? null : IconButton(icon: const Icon(Icons.close, size: 18), onPressed: () => _removeLine(row), tooltip: 'Remove line'),
          ),
        ]),
        if (descBody != null) Padding(padding: const EdgeInsets.only(top: 8), child: descBody),
        if (row.trackingType != 'NONE') Padding(padding: const EdgeInsets.only(top: 8), child: _buildBatchSerialEditor(row, locked)),
        Padding(padding: const EdgeInsets.only(top: 8), child: amountFooter),
      ]),
    );
  }

  Widget _buildBatchSerialEditor(_GrnLineRow row, bool locked) {
    final isBatch = row.trackingType == 'BATCH' || row.trackingType == 'BATCH_WITH_EXPIRY';
    final withExpiry = row.trackingType == 'BATCH_WITH_EXPIRY';
    if (Responsive.isMobile(context)) {
      final entered = isBatch ? row.batchQtySum : row.serialRows.length.toDouble();
      final digits = isBatch ? 2 : 0;
      final valid = isBatch ? (entered - row.baseQty).abs() < 0.0001 : row.serialRows.length == row.baseQty.round();
      return DocumentPanel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        DocumentAmountRow(DocumentText(isBatch ? 'Batches' : 'Serial numbers', bold: true),
            '${entered.toStringAsFixed(digits)} / ${row.baseQty.toStringAsFixed(digits)}',
            color: valid ? green : DocumentUi.warning),
        if (isBatch)
          for (final b in row.batchRows) _buildBatchRow(row, b, withExpiry, locked)
        else
          for (final sr in row.serialRows) _buildSerialRow(row, sr, locked),
        if (!locked) TextButton.icon(
          icon: const Icon(Icons.add),
          onPressed: () => isBatch ? _addBatchRow(row) : _addSerialRow(row),
          label: Text(isBatch ? 'Add Batch' : 'Add Serial'),
        ),
      ]), color: DocumentUi.canvas);
    }
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text(isBatch ? 'Batches' : 'Serial Numbers',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
          const SizedBox(width: 10),
          Text(isBatch
              ? '${row.batchQtySum.toStringAsFixed(2)} / ${row.baseQty.toStringAsFixed(2)}'
              : '${row.serialRows.length} / ${row.baseQty.toStringAsFixed(0)}',
              style: TextStyle(fontSize: 11,
                  color: (isBatch ? (row.batchQtySum - row.baseQty).abs() < 0.0001 : row.serialRows.length == row.baseQty.round())
                      ? AppColors.positive : AppColors.negative)),
          const Spacer(),
          if (!locked) TextButton.icon(
            onPressed: () => isBatch ? _addBatchRow(row) : _addSerialRow(row),
            icon: const Icon(Icons.add, size: 14),
            label: Text(isBatch ? 'Add Batch' : 'Add Serial', style: const TextStyle(fontSize: 12)),
          ),
        ]),
        if (isBatch)
          ...row.batchRows.map((b) => _buildBatchRow(row, b, withExpiry, locked))
        else
          ...row.serialRows.map((s) => _buildSerialRow(row, s, locked)),
      ]),
    );
  }

  Widget _buildBatchRow(_GrnLineRow line, _GrnBatchRow b, bool withExpiry, bool locked) {
    final isCompact = ref.watch(isCompactDensityProvider);
    const bare  = SakalFieldCard.bareDecoration;
    final style = SakalFieldCard.valueTextStyle(isCompact);
    final batchNoField = SakalFieldCard(
      label: 'Batch No', editable: !locked,
      child: TextFormField(controller: b.batchNoCtrl, enabled: !locked, decoration: bare, style: style),
    );
    final expiryField = SakalFieldCard(
      label: 'Expiry Date', editable: !locked,
      child: InkWell(
        onTap: locked ? null : () => _pickDate(b.expiryDate, (d) => setState(() => b.expiryDate = d)),
        child: Row(children: [
          Expanded(child: Text(_displayDate(b.expiryDate), style: style)),
          Icon(Icons.calendar_today_outlined, size: 15, color: locked ? AppColors.textDisabled : AppColors.primary),
        ]),
      ),
    );
    final mfgField = SakalFieldCard(
      label: 'Manufacturing Date', editable: !locked,
      child: InkWell(
        onTap: locked ? null : () => _pickDate(b.manufacturingDate, (d) => setState(() => b.manufacturingDate = d)),
        child: Row(children: [
          Expanded(child: Text(_displayDate(b.manufacturingDate), style: style)),
          Icon(Icons.calendar_today_outlined, size: 15, color: locked ? AppColors.textDisabled : AppColors.primary),
        ]),
      ),
    );
    final qtyPackField = SakalFieldCard(
      label: 'Qty Pack', editable: !locked,
      child: TextFormField(
        controller: b.qtyPackCtrl, enabled: !locked,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: bare, style: style,
        onChanged: (_) => setState(() {}),
      ),
    );
    final qtyLooseField = SakalFieldCard(
      label: 'Qty Loose', editable: !locked,
      child: TextFormField(
        controller: b.qtyLooseCtrl, enabled: !locked,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: bare, style: style,
        onChanged: (_) => setState(() {}),
      ),
    );
    if (Responsive.isMobile(context)) {
      return Column(key: ObjectKey(b), crossAxisAlignment: CrossAxisAlignment.end, children: [
        space, batchNoField, const SizedBox(height: DocumentUi.sm),
        _Fields([if (withExpiry) expiryField, mfgField, qtyPackField, qtyLooseField]),
        if (!locked) TextButton.icon(icon: const Icon(Icons.close), label: const Text('Remove batch'),
            onPressed: () => _removeBatchRow(line, b)),
      ]);
    }
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            SizedBox(width: 140, child: batchNoField),
            if (withExpiry) SizedBox(width: 150, child: expiryField),
            SizedBox(width: 150, child: mfgField),
            SizedBox(width: 90, child: qtyPackField),
            SizedBox(width: 90, child: qtyLooseField),
          ]),
        ),
        if (!locked) Padding(
          padding: const EdgeInsets.only(left: 8, top: 4),
          child: IconButton(
            icon: const Icon(Icons.delete_outline, size: 16, color: AppColors.negative),
            onPressed: () => _removeBatchRow(line, b),
          ),
        ),
      ]),
    );
  }

  Widget _buildSerialRow(_GrnLineRow line, _GrnSerialRow s, bool locked) {
    final isCompact = ref.watch(isCompactDensityProvider);
    const bare  = SakalFieldCard.bareDecoration;
    final style = SakalFieldCard.valueTextStyle(isCompact);
    if (Responsive.isMobile(context)) {
      return Padding(key: ObjectKey(s), padding: const EdgeInsets.only(top: DocumentUi.sm),
        child: Row(children: [
          Expanded(child: SakalFieldCard(label: 'Serial No', editable: !locked,
            child: TextFormField(controller: s.serialCtrl, enabled: !locked, decoration: bare, style: style))),
          if (!locked) IconButton(tooltip: 'Remove serial', icon: const Icon(Icons.close, color: muted),
              onPressed: () => _removeSerialRow(line, s)),
        ]));
    }
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 200, child: SakalFieldCard(
          label: 'Serial No', editable: !locked,
          child: TextFormField(controller: s.serialCtrl, enabled: !locked, decoration: bare, style: style),
        )),
        if (!locked) Padding(
          padding: const EdgeInsets.only(left: 8, top: 4),
          child: IconButton(
            icon: const Icon(Icons.delete_outline, size: 16, color: AppColors.negative),
            onPressed: () => _removeSerialRow(line, s),
          ),
        ),
      ]),
    );
  }

  Widget _amountTag(String label, double value, {bool bold = false, Color? color}) => Text(
    '$label: ${value.toStringAsFixed(2)}',
    style: TextStyle(fontSize: 11, fontWeight: bold ? FontWeight.w700 : FontWeight.w400, color: Responsive.isMobile(context) ? (bold ? green : muted) : color ?? AppColors.textSecondary),
  );

  // ── Charges section ──────────────────────────────────────────────────────

  Widget _buildChargesSection(bool locked, bool isMobile) {
    final numberFormat = ref.watch(sessionProvider)?.numberFormat ?? 'INTERNATIONAL';
    final fieldTextStyle = SakalFieldCard.valueTextStyle(ref.watch(isCompactDensityProvider));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          if (!isMobile) const Text('Additional Charges', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
          const Spacer(),
          if (!locked && _additionalCharges.isNotEmpty)
            TextButton.icon(onPressed: _addCharge, icon: const Icon(Icons.add, size: 16), label: const Text('Add Charge')),
        ]),
        const SizedBox(height: 8),
        if (_charges.isEmpty)
          const Padding(padding: EdgeInsets.all(16), child: Text('No additional charges (freight, loading, handling…).'))
        else
          ..._charges.map((row) => Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: SakalFieldRow(isMobile: isMobile, spans: const [4, 3, 3, 2], children: [
                  row.sourcePoOrderNo != null
                      ? SakalFieldCard.readOnly(label: 'Charge Type (PO: ${row.sourcePoOrderNo})', value: row.chargeName)
                      : SakalFieldCard(
                          label: 'Charge Type', editable: !locked,
                          child: DropdownButtonFormField<String>(
                            decoration: SakalFieldCard.bareDecoration,
                            isExpanded: true, isDense: true, itemHeight: null,
                            style: fieldTextStyle,
                            initialValue: row.chargeId,
                            items: _additionalCharges.map((c) => DropdownMenuItem(value: c['id'] as String,
                                child: Text(c['charge_name'] as String, overflow: TextOverflow.ellipsis))).toList(),
                            onChanged: locked ? null : (v) {
                              final c = _additionalCharges.where((x) => x['id'] == v).firstOrNull;
                              if (c == null) return;
                              setState(() {
                                row.chargeId        = c['id'] as String;
                                row.chargeName      = c['charge_name'] as String;
                                row.isTaxable       = c['is_taxable'] as bool? ?? false;
                                row.taxId           = c['tax_id'] as String?;
                                row.nature          = c['nature'] as String? ?? 'ADD';
                                row.glAccountId     = c['default_gl_account_id'] as String?;
                                row.amountOrPercent = c['amount_or_percent'] as String? ?? 'AMOUNT';
                              });
                            },
                          ),
                        ),
                  SakalFieldCard(
                    label: row.amountOrPercent == 'PERCENT' ? 'Percent' : 'Amount', editable: !locked,
                    child: TextFormField(
                      controller: row.valueCtrl, enabled: !locked,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: SakalFieldCard.bareDecoration,
                      style: fieldTextStyle,
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  SakalFieldCard.readOnly(label: row.nature, value: AppNumberFormat.amount(row.amount, numberFormat), numeric: true),
                  if (row.isTaxable) SakalFieldCard.readOnly(label: 'Tax', value: AppNumberFormat.amount(row.taxAmount, numberFormat), numeric: true),
                ]),
              ),
              if (!locked) Padding(
                padding: const EdgeInsets.only(left: 8, top: 4),
                child: IconButton(
                  icon: const Icon(Icons.delete_outline, size: 18, color: AppColors.negative),
                  onPressed: () => _removeCharge(row),
                ),
              ),
            ]),
          )),
      ],
    );
  }

  // ── Totals bar ────────────────────────────────────────────────────────────

  Widget _buildTotalsBar() => SakalFinancialSummaryCard(
    backgroundColor: Responsive.isMobile(context) ? pine : null,
    adaptAmounts: Responsive.isMobile(context),
    currencyCode: _grnCurrencyCode ?? '',
    total: _grandTotal,
    rows: [
      SakalSummaryRow(label: 'Gross', value: _grossTotal),
      SakalSummaryRow(label: 'Discount', value: -_discountTotal, isNegative: true),
      SakalSummaryRow(label: 'Item Tax', value: _itemTaxTotal),
      SakalSummaryRow(label: 'Charges', value: _chargesTotal),
      SakalSummaryRow(label: 'Charge Tax', value: _chargeTaxTotal),
    ],
  );

  // ── Posted journal entries (read-only, APPROVED GRNs only) ──────────────

  Widget _buildPostedVoucherSection() {
    final numberFormat = ref.watch(sessionProvider)?.numberFormat ?? 'INTERNATIONAL';
    Widget cell(String text, {TextAlign align = TextAlign.left, bool bold = false}) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Text(text, textAlign: align,
          style: TextStyle(fontSize: 13, fontWeight: bold ? FontWeight.w700 : FontWeight.w400)),
    );

    double totalDebit = 0, totalCredit = 0;
    for (final l in _voucherLines) {
      final amount = (l['trans_amount'] as num? ?? 0).toDouble();
      if (l['trans_nature'] == 'DR') { totalDebit += amount; } else { totalCredit += amount; }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          const Text('Posted Journal Entries',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(color: AppColors.positive.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(4)),
            child: Text(_postedVoucherNo ?? '', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.positive)),
          ),
        ]),
        const SizedBox(height: 8),
        if (_loadingVoucherLines)
          const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
        else if (_voucherLines.isEmpty)
          const Padding(padding: EdgeInsets.all(16), child: Text('No journal entry lines found for this voucher.'))
        else
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: const BorderSide(color: AppColors.border)),
            clipBehavior: Clip.antiAlias,
            child: Column(children: [
              SakalTableHeaderBar(cells: [
                Expanded(flex: 3, child: SakalTableHeaderBar.label('Voucher No')),
                Expanded(flex: 2, child: SakalTableHeaderBar.label('Serial No')),
                Expanded(flex: 4, child: SakalTableHeaderBar.label('Ledger Name')),
                Expanded(flex: 2, child: SakalTableHeaderBar.label('Debit', textAlign: TextAlign.right)),
                Expanded(flex: 2, child: SakalTableHeaderBar.label('Credit', textAlign: TextAlign.right)),
              ]),
              for (var i = 0; i < _voucherLines.length; i++) Builder(builder: (_) {
                final l = _voucherLines[i];
                final account = l['account'] as Map<String, dynamic>?;
                final ledgerName = account != null ? '[${account['account_code']}] ${account['account_name']}' : '—';
                final amount = (l['trans_amount'] as num? ?? 0).toDouble();
                final isDr = l['trans_nature'] == 'DR';
                return Container(
                  color: i.isEven ? Colors.white : AppColors.background,
                  child: Row(children: [
                    Expanded(flex: 3, child: cell(l['trans_no'] as String? ?? '')),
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
                  const Expanded(flex: 9, child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    child: Text('Total', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                  )),
                  Expanded(flex: 2, child: cell(AppNumberFormat.amount(totalDebit, numberFormat), align: TextAlign.right, bold: true)),
                  Expanded(flex: 2, child: cell(AppNumberFormat.amount(totalCredit, numberFormat), align: TextAlign.right, bold: true)),
                ]),
              ),
            ]),
          ),
      ],
    );
  }

  // ── Action buttons ────────────────────────────────────────────────────────

  Widget _buildPrintButton() => Tooltip(
    message: _printing ? 'Preparing PDF…' : 'Print / Save as PDF',
    child: IconButton(
      icon: _printing
          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.sidebarText))
          : const Icon(Icons.print_outlined),
      color: Colors.white,
      onPressed: _printing ? null : _printGrn,
    ),
  );

  // Wrap, not Row — a bare Row with 2 buttons has no shrink/reflow
  // strategy (see the "Row & Column layout distribution" mandatory
  // pattern in CLAUDE.md); this was a latent instance of exactly that bug
  // class, fixed while this screen was already being touched.
  Widget _searchField<T extends Object>({
    required List<T> options,
    required String initialText,
    required bool locked,
    required String Function(T) displayString,
    required bool Function(T, String) matches,
    required void Function(T) onSelected,
    required VoidCallback onCleared,
  }) {
    final isCompact = ref.watch(isCompactDensityProvider);
    return SakalAutocomplete<T>(
      mobilePickerTitle: 'Select Supplier',
      key: ValueKey(initialText),
      initialValue: TextEditingValue(text: initialText),
      optionsBuilder: (v) {
        final q = v.text.toLowerCase().trim();
        final filtered = q.isEmpty ? options : options.where((o) => matches(o, q));
        return filtered.take(50);
      },
      displayStringForOption: displayString,
      enabled: !locked,
      onChanged: (v) { if (v.isEmpty) onCleared(); },
      decoration: Responsive.isMobile(context)
          ? SakalFieldCard.bareDecoration.copyWith(hintText: 'Select supplier')
          : SakalFieldCard.bareDecoration,
      style: SakalFieldCard.valueTextStyle(isCompact),
      onSelected: (o) { if (!locked) onSelected(o); },
    );
  }
}
