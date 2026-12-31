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
import '../../../../core/utils/barcode_scan_field_controller.dart';
import '../../../../core/utils/app_number_format.dart';
import '../../../../core/utils/deferred_row_disposal.dart';
import '../../../../core/utils/product_lookup.dart';
import '../../../../core/utils/quantity_text.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../core/utils/screen_permission_mixin.dart';
import '../../../../core/widgets/mobile_document_picker.dart';
import '../../../../core/widgets/mobile_document_widgets.dart';
import '../../../../core/widgets/mobile_product_picker.dart';
import '../../../../core/widgets/offline_banner.dart';
import '../../../../core/widgets/pending_sync_badge.dart';
import '../../../../core/widgets/sakal_autocomplete.dart';
import '../../../../core/widgets/sakal_field_card.dart';
import '../../../../core/widgets/sakal_field_row.dart';
import '../../../../core/widgets/sakal_header_action_button.dart';
import '../../../../core/widgets/sakal_scrollable_table.dart';
import '../../../../core/widgets/sakal_table_header_bar.dart';
import '../../domain/repositories/stock_adjustment_repository.dart';
import '../providers/stock_adjustment_providers.dart';

part 'stock_adjustment_phone.dart';

/// A NEW batch/serial being created on a '+' (increase) line — same shape
/// as GRN's own new-lot entry, since increasing stock for a batch/serial-
/// tracked product is exactly like receiving it: the user types the lot
/// identity fresh.
class _AdjNewBatchRow implements DisposableRow {
  final TextEditingController batchNoCtrl = TextEditingController();
  DateTime? expiryDate;
  DateTime? manufacturingDate;
  final TextEditingController qtyPackCtrl  = TextEditingController(text: '0');
  final TextEditingController qtyLooseCtrl = TextEditingController(text: '0');

  double get qtyPack  => QuantityText.value(qtyPackCtrl.text);
  double get qtyLoose => QuantityText.value(qtyLooseCtrl.text);

  @override
  void dispose() { batchNoCtrl.dispose(); qtyPackCtrl.dispose(); qtyLooseCtrl.dispose(); }
}

class _AdjNewSerialRow implements DisposableRow {
  final TextEditingController serialCtrl = TextEditingController();
  @override
  void dispose() => serialCtrl.dispose();
}

/// An EXISTING batch/serial on hand — the candidate list for a '-'
/// (decrease) line, same shape as Material Issue's own picker (based on
/// live on-hand balance, not any originating document).
class _AdjBatchCandidate implements DisposableRow {
  final String batchNo;
  final String? expiryDate;
  final String? manufacturingDate;
  num availableBalance;
  final TextEditingController qtyCtrl = TextEditingController(text: '0');

  _AdjBatchCandidate({required this.batchNo, this.expiryDate, this.manufacturingDate, required this.availableBalance});

  double get allocatedQty => QuantityText.value(qtyCtrl.text);
  @override
  void dispose() => qtyCtrl.dispose();
}

class _AdjSerialCandidate {
  final String serialNo;
  bool selected = false;
  _AdjSerialCandidate({required this.serialNo});
}

class _AdjLineRow implements DisposableRow {
  String? productId;
  String  productDisplay = '';
  final TextEditingController barcodeCtrl = TextEditingController();
  final FocusNode barcodeFocusNode = FocusNode();
  BarcodeScanFieldController? barcodeScan; // wired once _onBarcodeSubmitted is in scope
  String? matchedBarcode;
  String  trackingType = 'NONE';
  String? uomId;
  String? uomLabel;
  double  uomConversionFactor = 1;
  final TextEditingController qtyPackCtrl  = TextEditingController(text: '0');
  final TextEditingController qtyLooseCtrl = TextEditingController(text: '0');
  String  adjustFlag = '+';
  double? systemQty;
  String? reasonId; // optional per-line override of the header reason
  final TextEditingController remarksCtrl = TextEditingController();

  // '+' direction: new lots being created.
  final List<_AdjNewBatchRow>  newBatchRows  = [];
  final List<_AdjNewSerialRow> newSerialRows = [];

  // '-' direction: existing lots on hand.
  List<_AdjBatchCandidate>  batchCandidates  = [];
  List<_AdjSerialCandidate> serialCandidates = [];
  bool candidatesLoaded = false;
  bool candidatesFailed = false;
  int? savedLineSerial;

  double get qtyPack     => QuantityText.value(qtyPackCtrl.text);
  double get qtyLoose    => QuantityText.value(qtyLooseCtrl.text);
  double get baseQty     => qtyPack * uomConversionFactor + qtyLoose;

  bool get isBatchTracked  => trackingType == 'BATCH' || trackingType == 'BATCH_WITH_EXPIRY';
  bool get isSerialTracked => trackingType == 'SERIAL';
  bool get isIncrease      => adjustFlag == '+';

  double get newBatchQtySum      => newBatchRows.fold(0.0, (s, b) => s + b.qtyPack * uomConversionFactor + b.qtyLoose);
  double get existingBatchQtySum => batchCandidates.fold(0.0, (s, b) => s + b.allocatedQty);
  int    get selectedExistingSerialCount => serialCandidates.where((s) => s.selected).length;

  @override
  void dispose() {
    barcodeScan?.dispose();
    barcodeCtrl.dispose(); barcodeFocusNode.dispose();
    qtyPackCtrl.dispose(); qtyLooseCtrl.dispose(); remarksCtrl.dispose();
    for (final b in newBatchRows) { b.dispose(); }
    for (final s in newSerialRows) { s.dispose(); }
    for (final b in batchCandidates) { b.dispose(); }
  }
}

class StockAdjustmentEntryScreen extends ConsumerStatefulWidget {
  final String? editAdjustmentNo;
  final String? editAdjustmentDate;
  const StockAdjustmentEntryScreen({super.key, this.editAdjustmentNo, this.editAdjustmentDate});

  @override
  ConsumerState<StockAdjustmentEntryScreen> createState() => _StockAdjustmentEntryScreenState();
}

class _StockAdjustmentEntryScreenState extends ConsumerState<StockAdjustmentEntryScreen>
    with ScreenPermissionMixin<StockAdjustmentEntryScreen>, ScreenHeaderMixin<StockAdjustmentEntryScreen>,
        DeferredRowDisposal<StockAdjustmentEntryScreen> {
  @override String get screenName => RouteNames.stockAdjustments;

  @override
  ScreenHeaderInfo buildScreenHeader() {
    final locked = _status != 'DRAFT';
    final isOffline = ref.read(sessionProvider)?.offlineMode ?? false;
    final canSaveNow = _status == 'DRAFT' && (_isNew ? canAdd : canEdit);
    final canApproveNow = !isOffline && _status == 'DRAFT' && canApprove && !_isNew;
    final showDesktopActions = !Responsive.isMobile(context);
    return ScreenHeaderInfo(
      title: showDesktopActions
          ? (_adjustmentNo != null ? 'Stock Adjustment · $_adjustmentNo' : 'New Stock Adjustment')
          : (_adjustmentNo ?? 'New stock adjustment'),
      subtitle: !showDesktopActions && !_isNew
          ? (_status == 'DRAFT' ? 'Stock adjustment · Draft' : 'Stock adjustment')
          : locked ? null : (_adjustmentNo != null ? 'Draft' : 'Unsaved draft'),
      mobileBackgroundColor: pine,
      badgeText: locked ? _status : null,
      badgeColor: locked ? AppColors.positive : null,
      trailingBadge: _adjustmentNo != null ? PendingSyncBadge(documentType: 'STOCK_ADJUSTMENT', documentId: _adjustmentNo!) : null,
      actions: showDesktopActions
          ? [
              if (canSaveNow) SakalHeaderActionButton(label: 'Save Draft', icon: Icons.save_outlined, kind: SakalActionKind.save, loading: _saving, onPressed: _saving ? null : () => _saveDraft()),
              if (canApproveNow) SakalHeaderActionButton(label: 'Approve', icon: Icons.check_circle_outline, kind: SakalActionKind.approve, loading: _approving, onPressed: _approving ? null : _approveAdjustment),
              if (_adjustmentNo != null) SakalHeaderActionButton(label: 'Print', icon: Icons.print_outlined, kind: SakalActionKind.neutral, loading: _printing, onPressed: _printing ? null : _printAdjustment),
            ]
          : const [],
    );
  }

  @override
  void refreshScreenHeader() {
    if (mounted && ModalRoute.of(context)?.isCurrent != false) super.refreshScreenHeader();
  }

  StockAdjustmentRepository get _ds => ref.read(stockAdjustmentRepositoryProvider);

  String?  _adjustmentNo;
  DateTime _adjustmentDate = DateTime.now();
  String   _status = 'DRAFT';
  String?  _locationId;
  String?  _reasonId;
  final _remarksCtrl = TextEditingController();

  List<Map<String, dynamic>> _locations = [];
  List<Map<String, dynamic>> _reasons   = [];
  final List<_AdjLineRow> _lines = [];

  List<Map<String, dynamic>> _users = [];
  // Resolved once in _init (against _users, already loaded before it) —
  // print's "Prepared By"/"Authorised Signatory" data supply.
  String? _preparedByName;
  String? _authorisedByName;

  bool    _loading = true;
  String? _error;
  String? _actionError;
  bool    _saving = false;
  bool    _approving = false;
  bool    _printing = false;

  List<Map<String, dynamic>> _postedVouchers = [];
  final Map<String, List<Map<String, dynamic>>> _voucherLines = {};
  bool _loadingVoucherLines = false;

  bool get _isNew => _adjustmentNo == null;

  bool _selecting = false;
  bool _alertOpen = false;
  bool _dirty = false;
  void _updatePhone(VoidCallback update) => setState(update);
  bool get _busy => _saving || _approving || _selecting;
  bool get _editable => _status == 'DRAFT' && (_isNew ? canAdd : canEdit);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  @override
  void dispose() {
    _remarksCtrl.dispose();
    for (final l in _lines) { l.dispose(); }
    disposeDeferredRows();
    super.dispose();
  }

  Future<void> _init() async {
    final session = ref.read(sessionProvider)!;
    // Re-running after Approve must reload an adjustment created in this
    // same session, and must not keep the previous lines.
    final existing = widget.editAdjustmentNo ?? _adjustmentNo;
    final existingDate = widget.editAdjustmentDate ?? (_adjustmentNo != null ? _fmtDate(_adjustmentDate) : null);
    setState(() {
      _loading = true; _error = null;
      for (final l in _lines) { deferRowDisposal(l); }
      _lines.clear();
    });
    try {
      if (existing == null) _locationId = session.locationId;

      _locations = onlyAccessibleLocations(
          await _ds.getLocations(clientId: session.clientId, companyId: session.companyId),
          await ref.read(accessibleLocationsProvider.future));
      _reasons   = await _ds.getReasons(clientId: session.clientId, companyId: session.companyId);
      _users     = await _ds.getUsersForAutocomplete(clientId: session.clientId, companyId: session.companyId);
      if (!mounted) return;

      if (existing != null) {
        final header = await _ds.getHeader(
          clientId: session.clientId, companyId: session.companyId,
          adjustmentNo: existing, adjustmentDate: existingDate,
        );
        if (!mounted) return;
        if (header == null && Responsive.isMobile(context)) {
          throw StateError('This stock adjustment could not be found.');
        }
        if (header != null) {
          _adjustmentNo   = header['adjustment_no'] as String;
          _adjustmentDate = DateTime.parse(header['adjustment_date'] as String);
          _status         = header['status'] as String;
          _locationId     = header['location_id'] as String?;
          _reasonId       = header['reason_id'] as String?;
          _remarksCtrl.text = header['remarks'] as String? ?? '';
          _preparedByName   = _resolveUserName(header['created_by'] as String?);
          _authorisedByName = _resolveUserName(header['approved_by'] as String?);

          final savedLines = await _ds.getLines(
            clientId: session.clientId, companyId: session.companyId,
            adjustmentNo: _adjustmentNo!, adjustmentDate: _fmtDate(_adjustmentDate),
          );
          if (!mounted) return;
          for (final sl in savedLines) {
            final product = sl['product'] as Map<String, dynamic>?;
            final uom     = sl['uom'] as Map<String, dynamic>?;
            final row = _newLineRow()
              ..productId = sl['product_id'] as String?
              ..productDisplay = product != null ? '[${product['product_code']}] ${product['product_name']}' : ''
              ..trackingType = product?['tracking_type'] as String? ?? 'NONE'
              ..uomId = sl['uom_id'] as String?
              ..uomLabel = uom?['description'] as String?
              ..uomConversionFactor = (sl['uom_conversion_factor'] as num? ?? 1).toDouble()
              ..adjustFlag = sl['adjust_flag'] as String? ?? '+'
              ..systemQty = (sl['system_qty'] as num?)?.toDouble()
              ..matchedBarcode = (sl['barcode'] as String?)?.isEmpty == true ? null : sl['barcode'] as String?
              ..reasonId = (sl['reason_id'] as String?)?.isEmpty == true ? null : sl['reason_id'] as String?;
            row.qtyPackCtrl.text = ((sl['qty_pack'] as num?) ?? 0).toString();
            row.qtyLooseCtrl.text = ((sl['qty_loose'] as num?) ?? 0).toString();
            row.remarksCtrl.text = sl['remarks'] as String? ?? '';
            _lines.add(row);

            if (row.isBatchTracked || row.isSerialTracked) {
              unawaited(_loadSavedBatchSerial(row, (sl['serial_no'] as num).toInt()));
            }
          }
        }
      }

      if (mounted) setState(() { _loading = false; _dirty = false; });
      if (_status == 'APPROVED') unawaited(_loadPostedVouchers());
    } catch (e, st) {
      AppLogger.error('StockAdjustmentLoad', e, st);
      if (mounted) setState(() { _loading = false; _error = ErrorPresenter.format(e, action: 'load this stock adjustment'); });
    }
  }

  Future<void> _loadSavedBatchSerial(_AdjLineRow row, int lineSerial) async {
    final session = ref.read(sessionProvider)!;
    row.savedLineSerial = lineSerial;
    try {
      if (row.isBatchTracked) {
        final saved = await _ds.getLineBatches(
          clientId: session.clientId, companyId: session.companyId,
          adjustmentNo: _adjustmentNo!, adjustmentDate: _fmtDate(_adjustmentDate), lineSerial: lineSerial,
        );
        if (row.isIncrease) {
          final rows = saved.map((b) {
            final r = _AdjNewBatchRow()
              ..batchNoCtrl.text = b['batch_no'] as String? ?? ''
              ..expiryDate = b['expiry_date'] != null ? DateTime.tryParse(b['expiry_date'] as String) : null
              ..manufacturingDate = b['manufacturing_date'] != null ? DateTime.tryParse(b['manufacturing_date'] as String) : null;
            r.qtyPackCtrl.text = ((b['qty_pack'] as num?) ?? 0).toString();
            r.qtyLooseCtrl.text = ((b['qty_loose'] as num?) ?? 0).toString();
            return r;
          }).toList();
          if (!mounted || !_lines.contains(row)) { for (final b in rows) { b.dispose(); } return; }
          setState(() => row.newBatchRows.addAll(rows));
        } else {
          final available = await _ds.getAvailableBatches(
            clientId: session.clientId, companyId: session.companyId, locationId: _locationId!, productId: row.productId!,
          );
          final candidates = available.map((b) => _AdjBatchCandidate(
            batchNo: b['batch_no'] as String, expiryDate: b['expiry_date'] as String?,
            manufacturingDate: b['manufacturing_date'] as String?, availableBalance: b['balance'] as num? ?? 0,
          )).toList();
          for (final saved1 in saved) {
            final match = candidates.where((c) => c.batchNo == saved1['batch_no']).toList();
            final qty = ((saved1['qty_pack'] as num?) ?? 0) + ((saved1['qty_loose'] as num?) ?? 0);
            if (match.isNotEmpty) {
              match.first.qtyCtrl.text = qty.toString();
            } else {
              // No longer in stock, so it has nothing left to take out.
              candidates.add(_AdjBatchCandidate(batchNo: saved1['batch_no'] as String, expiryDate: saved1['expiry_date'] as String?,
                manufacturingDate: saved1['manufacturing_date'] as String?, availableBalance: 0)
                ..qtyCtrl.text = qty.toString());
            }
          }
          if (!mounted || !_lines.contains(row)) { for (final c in candidates) { c.dispose(); } return; }
          setState(() { row.batchCandidates = candidates; row.candidatesLoaded = true; row.candidatesFailed = false; });
        }
      } else if (row.isSerialTracked) {
        final saved = await _ds.getLineSerials(
          clientId: session.clientId, companyId: session.companyId,
          adjustmentNo: _adjustmentNo!, adjustmentDate: _fmtDate(_adjustmentDate), lineSerial: lineSerial,
        );
        if (row.isIncrease) {
          final rows = saved.map((s) => _AdjNewSerialRow()..serialCtrl.text = s['serial_no'] as String? ?? '').toList();
          if (!mounted || !_lines.contains(row)) { for (final s in rows) { s.dispose(); } return; }
          setState(() => row.newSerialRows.addAll(rows));
        } else {
          final available = await _ds.getAvailableSerials(
            clientId: session.clientId, companyId: session.companyId, locationId: _locationId!, productId: row.productId!,
          );
          final savedSerials = saved.map((s) => s['serial_no'] as String).toSet();
          final candidates = available.map((s) => _AdjSerialCandidate(serialNo: s['serial_no'] as String)
            ..selected = savedSerials.contains(s['serial_no'])).toList();
          for (final sv in savedSerials) {
            if (!candidates.any((c) => c.serialNo == sv)) {
              candidates.add(_AdjSerialCandidate(serialNo: sv)..selected = true);
            }
          }
          if (mounted && _lines.contains(row)) {
            setState(() { row.serialCandidates = candidates; row.candidatesLoaded = true; row.candidatesFailed = false; });
          }
        }
      }
    } catch (e, st) {
      AppLogger.error('StockAdjustmentLoadSavedBatchSerial', e, st);
      if (mounted && _lines.contains(row)) setState(() => row.candidatesFailed = true);
      if (mounted) _showSnack(ErrorPresenter.format(e, action: 'load batch/serial data for "${row.productDisplay}"'), color: AppColors.negative);
    }
  }

  Future<void> _loadPostedVouchers() async {
    final session = ref.read(sessionProvider)!;
    setState(() => _loadingVoucherLines = true);
    try {
      final vouchers = await _ds.getPostedVouchers(clientId: session.clientId, companyId: session.companyId, adjustmentNo: _adjustmentNo!);
      final lines = <String, List<Map<String, dynamic>>>{};
      for (final v in vouchers) {
        lines[v['trans_no'] as String] = await _ds.getPostedVoucherLines(
          clientId: session.clientId, companyId: session.companyId,
          voucherNo: v['trans_no'] as String, voucherDate: v['trans_date'] as String,
        );
      }
      if (mounted) setState(() { _postedVouchers = vouchers; _voucherLines..clear()..addAll(lines); _loadingVoucherLines = false; });
    } catch (e) {
      if (mounted) setState(() => _loadingVoucherLines = false);
    }
  }

  /// Constructs a fresh row with its barcode-scan Tab/Enter/no-op-on-
  /// unchanged behavior already wired (see BarcodeScanFieldController) —
  /// every creation site for a line row goes through this, never a bare
  /// `_AdjLineRow()`.
  _AdjLineRow _newLineRow() {
    final row = _AdjLineRow();
    row.barcodeScan = BarcodeScanFieldController(
      focusNode: row.barcodeFocusNode,
      controller: row.barcodeCtrl,
      onSubmit: (v) => _onBarcodeSubmitted(row, v),
    );
    return row;
  }

  void _addLine() => setState(() => _lines.add(_newLineRow()));
  void _removeLine(_AdjLineRow row) {
    setState(() => _lines.remove(row));
    deferRowDisposal(row);
  }

  bool _isDuplicateProduct(String productId, {_AdjLineRow? excluding}) =>
      _lines.any((l) => l != excluding && l.productId == productId);

  Future<void> _onProductSelected(_AdjLineRow row, Map<String, dynamic> product) async {
    final productId = product['id'] as String;
    if (_isDuplicateProduct(productId, excluding: row)) {
      _showSnack('This product is already on another line — edit that line instead.', color: AppColors.negative);
      return;
    }
    setState(() {
      row.productId = productId;
      row.productDisplay = '[${product['product_code']}] ${product['product_name']}';
      // The phone picker resolves a scanned pack barcode to its own unit.
      row.uomId = (product['matched_uom_id'] ?? product['base_uom_id']) as String?;
      row.uomConversionFactor = (product['matched_uom_conversion_factor'] as num? ?? 1).toDouble();
      row.matchedBarcode = product['matched_barcode'] as String?;
      final uom = product['uom'] as Map<String, dynamic>?;
      row.uomLabel = (product['matched_uom_label'] ?? uom?['description']) as String?;
      row.trackingType = product['tracking_type'] as String? ?? 'NONE';
      row.systemQty = null;
    });
    unawaited(_refreshSystemQty(row));
    if (row.isBatchTracked || row.isSerialTracked) unawaited(_onDirectionChanged(row));
  }

  Future<void> _onBarcodeSubmitted(_AdjLineRow row, String rawBarcode) async {
    final barcode = rawBarcode.trim();
    if (barcode.isEmpty) return;
    final session = ref.read(sessionProvider)!;
    Map<String, dynamic>? match;
    try {
      match = await _ds.getProductByBarcode(clientId: session.clientId, companyId: session.companyId, barcode: barcode);
    } catch (e, st) {
      AppLogger.error('StockAdjustmentBarcodeLookup', e, st);
      if (mounted) _showSnack(ErrorPresenter.format(e, action: 'look up this barcode'), color: AppColors.negative);
      return;
    }
    if (!mounted) return;
    if (match == null) { _showSnack('No product found for barcode "$barcode".', color: AppColors.negative); return; }
    final matchedProduct = match;
    await _onProductSelected(row, matchedProduct);
    if (mounted && row.productId == matchedProduct['id']) {
      setState(() {
        row.uomId = matchedProduct['matched_uom_id'] as String? ?? row.uomId;
        row.uomConversionFactor = (matchedProduct['matched_uom_conversion_factor'] as num? ?? 1).toDouble();
        row.matchedBarcode = barcode;
        row.barcodeCtrl.clear();
      });
    }
  }

  Future<void> _refreshSystemQty(_AdjLineRow row) async {
    if (row.productId == null || _locationId == null) return;
    final session = ref.read(sessionProvider)!;
    try {
      final qty = await _ds.getCurrentStock(
        clientId: session.clientId, companyId: session.companyId, locationId: _locationId!, productId: row.productId!,
      );
      final product = row.productId;
      if (mounted && _lines.contains(row) && row.productId == product) setState(() => row.systemQty = qty.toDouble());
    } catch (_) { /* advisory only */ }
  }

  /// Re-derives the batch/serial editor when direction flips: '+' starts
  /// with one empty new-lot row; '-' loads current on-hand candidates.
  Future<void> _onDirectionChanged(_AdjLineRow row) async {
    // Disposed after the frame: these fields may still be on screen.
    row.newBatchRows.forEach(deferRowDisposal);
    row.newSerialRows.forEach(deferRowDisposal);
    row.batchCandidates.forEach(deferRowDisposal);
    row.newBatchRows.clear();
    row.newSerialRows.clear();
    row.batchCandidates = [];
    row.serialCandidates = [];
    row.candidatesLoaded = false;
    row.candidatesFailed = false;
    final flag = row.adjustFlag, product = row.productId;
    bool current() => mounted && _lines.contains(row) && row.adjustFlag == flag && row.productId == product;

    if (row.isIncrease) {
      if (row.isBatchTracked) row.newBatchRows.add(_AdjNewBatchRow());
      if (row.isSerialTracked) row.newSerialRows.add(_AdjNewSerialRow());
      if (mounted) setState(() {});
      return;
    }

    if (!row.isBatchTracked && !row.isSerialTracked) return;
    if (row.productId == null || _locationId == null) return;
    final session = ref.read(sessionProvider)!;
    try {
      if (row.isBatchTracked) {
        final rows = await _ds.getAvailableBatches(
          clientId: session.clientId, companyId: session.companyId, locationId: _locationId!, productId: row.productId!,
        );
        final candidates = rows.map((b) => _AdjBatchCandidate(
          batchNo: b['batch_no'] as String, expiryDate: b['expiry_date'] as String?,
          manufacturingDate: b['manufacturing_date'] as String?, availableBalance: b['balance'] as num? ?? 0,
        )).toList();
        if (!current()) { for (final c in candidates) { c.dispose(); } return; }
        setState(() { row.batchCandidates = candidates; row.candidatesLoaded = true; });
      } else {
        final rows = await _ds.getAvailableSerials(
          clientId: session.clientId, companyId: session.companyId, locationId: _locationId!, productId: row.productId!,
        );
        final candidates = rows.map((s) => _AdjSerialCandidate(serialNo: s['serial_no'] as String)).toList();
        if (current()) setState(() { row.serialCandidates = candidates; row.candidatesLoaded = true; });
      }
    } catch (e, st) {
      AppLogger.error('StockAdjustmentLoadDirectionCandidates', e, st);
      if (current()) setState(() => row.candidatesFailed = true);
      if (mounted) _showSnack(ErrorPresenter.format(e, action: 'load batch/serial data for "${row.productDisplay}"'), color: AppColors.negative);
    }
  }

  void _addNewBatchRow(_AdjLineRow row) => setState(() => row.newBatchRows.add(_AdjNewBatchRow()));
  void _removeNewBatchRow(_AdjLineRow row, _AdjNewBatchRow b) {
    setState(() => row.newBatchRows.remove(b));
    deferRowDisposal(b);
  }
  void _addNewSerialRow(_AdjLineRow row) => setState(() => row.newSerialRows.add(_AdjNewSerialRow()));
  void _removeNewSerialRow(_AdjLineRow row, _AdjNewSerialRow s) {
    setState(() => row.newSerialRows.remove(s));
    deferRowDisposal(s);
  }

  /// Mandatory allocation whenever baseQty > 0 — same reasoning as every
  /// other batch/serial-tracked module in this schema: leaving it
  /// unallocated would silently fall through fn_approve_stock_adjustment's
  /// v_has_batches/v_has_serials check into the plain aggregate movement.
  String? _batchSerialError(_AdjLineRow row) {
    if (row.baseQty <= 0) return null;
    if (row.isBatchTracked) {
      final sum = row.isIncrease ? row.newBatchQtySum : row.existingBatchQtySum;
      if (row.isIncrease && row.newBatchRows.isEmpty) return 'Enter at least one batch for "${row.productDisplay}".';
      // The server needs a batch number for every new lot that has a quantity.
      if (row.isIncrease && row.newBatchRows.any((b) =>
          b.batchNoCtrl.text.trim().isEmpty && b.qtyPack * row.uomConversionFactor + b.qtyLoose > 0)) {
        return 'Enter a batch number for every new batch of "${row.productDisplay}".';
      }
      if (!row.isIncrease && row.batchCandidates.isEmpty) return 'No batches currently in stock for "${row.productDisplay}".';
      if ((sum - row.baseQty).abs() > 0.0001) {
        return 'Batch quantities for "${row.productDisplay}" total ${sum.toStringAsFixed(2)} but the adjustment quantity is ${row.baseQty.toStringAsFixed(2)}.';
      }
    } else if (row.isSerialTracked) {
      final count = row.isIncrease ? row.newSerialRows.where((s) => s.serialCtrl.text.trim().isNotEmpty).length : row.selectedExistingSerialCount;
      if (row.isIncrease && row.newSerialRows.isEmpty) return 'Enter at least one serial number for "${row.productDisplay}".';
      if (row.isIncrease) {
        final typed = row.newSerialRows.map((s) => s.serialCtrl.text.trim()).where((s) => s.isNotEmpty).toList();
        if (typed.toSet().length != typed.length) return 'Serial numbers for "${row.productDisplay}" must be different.';
      }
      if (!row.isIncrease && row.serialCandidates.isEmpty) return 'No serial numbers currently in stock for "${row.productDisplay}".';
      if (count != row.baseQty.round() || (row.baseQty - row.baseQty.roundToDouble()).abs() > 0.0001) {
        return 'Serial numbers for "${row.productDisplay}" ($count) must match the adjustment quantity (${row.baseQty.toStringAsFixed(2)}).';
      }
    }
    return null;
  }

  Future<bool> _saveDraft() async {
    if (_busy || !_editable) return false;
    final badNumber = QuantityText.problem([
      for (final l in _lines) ...[
        ('Pack quantity', l.productDisplay, l.qtyPackCtrl.text),
        ('Loose quantity', l.productDisplay, l.qtyLooseCtrl.text),
        for (final b in l.newBatchRows) ...[
          ('Batch pack quantity', l.productDisplay, b.qtyPackCtrl.text),
          ('Batch loose quantity', l.productDisplay, b.qtyLooseCtrl.text),
        ],
        for (final b in l.batchCandidates) ('Batch ${b.batchNo} quantity', l.productDisplay, b.qtyCtrl.text),
      ],
    ]);
    if (badNumber != null) { _showSnack(badNumber, color: AppColors.negative); return false; }
    if (_locationId == null) { _showSnack('Select a Store/Location.', color: AppColors.negative); return false; }
    if (_reasonId == null) { _showSnack('Select a Reason.', color: AppColors.negative); return false; }
    final adjustableLines = _lines.where((l) => l.productId != null && l.baseQty > 0).toList();
    if (adjustableLines.isEmpty) { _showSnack('Add at least one line with a product and quantity.', color: AppColors.negative); return false; }
    for (final l in adjustableLines) {
      final err = _batchSerialError(l);
      if (err != null) { _showSnack(err, color: AppColors.negative); return false; }
    }
    final stockErr = _batchStockError(adjustableLines);
    if (stockErr != null) { _showSnack(stockErr, color: AppColors.negative); return false; }

    setState(() { _saving = true; _actionError = null; });
    final session = ref.read(sessionProvider)!;
    try {
      final batches = <Map<String, dynamic>>[];
      final serials = <Map<String, dynamic>>[];
      for (var i = 0; i < adjustableLines.length; i++) {
        final l = adjustableLines[i];
        final lineSerial = i + 1;
        if (l.isBatchTracked) {
          if (l.isIncrease) {
            for (final b in l.newBatchRows.where((b) => (b.qtyPack * l.uomConversionFactor + b.qtyLoose) > 0)) {
              batches.add({
                'line_serial': lineSerial, 'batch_no': b.batchNoCtrl.text.trim(),
                'expiry_date': b.expiryDate != null ? _fmtDate(b.expiryDate!) : null,
                'manufacturing_date': b.manufacturingDate != null ? _fmtDate(b.manufacturingDate!) : null,
                'qty_pack': b.qtyPack, 'qty_loose': b.qtyLoose, 'base_qty': b.qtyPack * l.uomConversionFactor + b.qtyLoose,
              });
            }
          } else {
            for (final b in l.batchCandidates.where((b) => b.allocatedQty > 0)) {
              batches.add({'line_serial': lineSerial, 'batch_no': b.batchNo, 'expiry_date': b.expiryDate, 'manufacturing_date': b.manufacturingDate, 'qty_pack': b.allocatedQty, 'qty_loose': 0, 'base_qty': b.allocatedQty});
            }
          }
        } else if (l.isSerialTracked) {
          if (l.isIncrease) {
            for (final s in l.newSerialRows.where((s) => s.serialCtrl.text.trim().isNotEmpty)) {
              serials.add({'line_serial': lineSerial, 'serial_no': s.serialCtrl.text.trim()});
            }
          } else {
            for (final s in l.serialCandidates.where((s) => s.selected)) {
              serials.add({'line_serial': lineSerial, 'serial_no': s.serialNo});
            }
          }
        }
      }

      final header = {
        'client_id':       session.clientId,
        'company_id':      session.companyId,
        'location_id':     _locationId,
        'adjustment_no':   _adjustmentNo,
        'adjustment_date': _fmtDate(_adjustmentDate),
        'reason_id':       _reasonId,
        'remarks':         _remarksCtrl.text.trim(),
      };
      final lines = adjustableLines.asMap().entries.map((e) => {
        'serial_no':              e.key + 1,
        'product_id':             e.value.productId,
        'uom_id':                 e.value.uomId,
        'uom_conversion_factor':  e.value.uomConversionFactor,
        'qty_pack':               e.value.qtyPack,
        'qty_loose':              e.value.qtyLoose,
        'base_qty':               e.value.baseQty,
        'adjust_flag':            e.value.adjustFlag,
        'system_qty':             e.value.systemQty,
        'barcode':                e.value.matchedBarcode ?? '',
        'reason_id':              e.value.reasonId ?? '',
        'remarks':                e.value.remarksCtrl.text.trim(),
      }).toList();

      // The local copy also keeps the product names, unit and tracking, so a
      // draft reopened offline still shows what it adjusts.
      final cachedLines = [
        for (var i = 0; i < lines.length; i++)
          {
            ...lines[i],
            'product_code': _productCode(adjustableLines[i].productDisplay),
            'product_name': _productName(adjustableLines[i].productDisplay),
            'uom_label': adjustableLines[i].uomLabel ?? '',
            'tracking_type': adjustableLines[i].trackingType,
          },
      ];
      final repository = _ds;
      if (session.offlineMode) {
        // queueDraft re-uses the pending entry when a LOCAL draft is saved
        // again, instead of queueing a second copy.
        final localId = await ref.read(syncEngineProvider).queueDraft(
          documentType: 'STOCK_ADJUSTMENT',
          numberField:  'adjustment_no',
          endpoint:     '/rpc/fn_save_stock_adjustment',
          payload:      {'p_header': header, 'p_lines': lines, 'p_batches': batches, 'p_serials': serials, 'p_user_id': session.userId},
          cache: (id) => repository.cacheAdjustmentLocally(effectiveAdjustmentNo: id, header: header, lines: cachedLines, batches: batches, serials: serials),
        );
        if (mounted) {
          setState(() { _adjustmentNo = localId; _saving = false; _dirty = false; });
          _showSnack('Saved offline — will sync when online.', color: AppColors.secondary);
          return true;
        }
      } else {
        final adjustmentNo = await _ds.save(header: header, lines: lines, batches: batches, serials: serials, userId: session.userId);
        unawaited(repository.cacheAdjustmentLocally(effectiveAdjustmentNo: adjustmentNo, header: header, lines: cachedLines, batches: batches, serials: serials));
        if (mounted) {
          setState(() { _adjustmentNo = adjustmentNo; _saving = false; _dirty = false; });
          _showSnack('Stock Adjustment $adjustmentNo saved.', color: AppColors.positive);
        }
      }
      return true;
    } catch (e, st) {
      AppLogger.error('StockAdjustmentSave', e, st);
      if (mounted) setState(() { _saving = false; _actionError = ErrorPresenter.format(e, action: 'save this stock adjustment'); });
      return false;
    }
  }

  String _productCode(String display) => RegExp(r'^\[(.*?)\] ').firstMatch(display)?.group(1) ?? '';

  String _productName(String display) =>
      display.contains('] ') ? display.substring(display.indexOf('] ') + 2) : display;

  /// A decrease cannot take more from a batch than it holds now.
  String? _batchStockError(List<_AdjLineRow> lines) => BatchStock.overAllocated([
        for (final l in lines.where((l) => l.isBatchTracked && !l.isIncrease))
          for (final b in l.batchCandidates)
            (l.productId!, b.batchNo, 'batch ${b.batchNo} of "${l.productDisplay}"', b.allocatedQty, b.availableBalance),
      ]);

  Future<void> _approveAdjustment() async {
    final phone = Responsive.isMobile(context);
    if (_busy) return;
    if (phone && (_isNew || !canApprove || _status != 'DRAFT' ||
        (ref.read(sessionProvider)?.offlineMode ?? false))) {
      return;
    }
    if (_adjustmentNo == null) {
      final saved = await _saveDraft();
      if (!saved) return;
    }
    if (!mounted) return;
    if (_adjustmentDate.isAfter(DateTime.now())) {
      _showSnack('Adjustment date cannot be in the future.', color: AppColors.negative);
      return;
    }
    // Approving a saved draft never passes through Save, so known problems
    // are checked here before anything is confirmed.
    final lines = _lines.where((l) => l.productId != null && l.baseQty > 0).toList();
    final problem = lines.map(_batchSerialError).nonNulls.firstOrNull ?? _batchStockError(lines);
    if (problem != null) { _showSnack(problem, color: AppColors.negative); return; }

    // Plain if/else: the dialog's context is never used after an await.
    final bool? confirmed;
    if (phone) {
      confirmed = await _confirmApproval();
    } else {
      confirmed = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('Approve Stock Adjustment'),
          content: const Text('Once approved, stock will be updated and the Stock/Stock Adjustment entry will be posted to Finance. This adjustment can no longer be edited. Continue?'),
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

    final session = ref.read(sessionProvider)!;
    setState(() { _approving = true; _actionError = null; });
    try {
      await _ds.approve(
        clientId: session.clientId, companyId: session.companyId,
        adjustmentNo: _adjustmentNo!, adjustmentDate: _fmtDate(_adjustmentDate), approvedBy: session.userId,
      );
      if (mounted) {
        setState(() => _status = 'APPROVED');
        _showSnack('Stock Adjustment $_adjustmentNo approved.', color: AppColors.positive);
        await _init();
      }
    } catch (e, st) {
      AppLogger.error('StockAdjustmentApprove', e, st);
      if (mounted) setState(() { _actionError = ErrorPresenter.format(e, action: 'approve this stock adjustment'); });
    } finally {
      if (mounted) setState(() => _approving = false);
    }
  }

  String _locationLabel(String? id) {
    if (id == null) return '';
    final match = _locations.where((l) => l['id'] == id).toList();
    return match.isNotEmpty ? match.first['location_name'] as String? ?? '' : '';
  }

  String _reasonLabel(String? id) {
    if (id == null) return '';
    final match = _reasons.where((r) => r['id'] == id).toList();
    return match.isNotEmpty ? match.first['description'] as String? ?? '' : '';
  }

  // _users is loaded once in _init (getUsersForAutocomplete, id+full_name)
  // — reused here rather than a fresh query, same as every other
  // UUID->name resolution already done on this screen.
  String? _resolveUserName(String? userId) {
    if (userId == null) return null;
    return _users.where((u) => u['id'] == userId).firstOrNull?['full_name'] as String?;
  }

  Map<String, dynamic> _buildPrintDocument(Map<String, dynamic> company) => {
    'company': company,
    'header': {
      'adjustment_no':   _adjustmentNo ?? '',
      'adjustment_date': _displayDate(_adjustmentDate),
      'status':          _status,
      'location_name':   _locationLabel(_locationId),
      'reason':          _reasonLabel(_reasonId),
      'remarks':         _remarksCtrl.text,
    },
    'lines': _lines.map((l) => {
      'product_name': l.productDisplay.contains('] ') ? l.productDisplay.split('] ').last : l.productDisplay,
      'direction':    l.isIncrease ? 'Increase' : 'Decrease',
      'base_qty':     l.baseQty,
      'system_qty':   l.systemQty ?? 0,
    }).toList(),
    'signatures': {
      'prepared_by': _preparedByName,
      'authorised_by': _authorisedByName,
    },
  };

  Future<void> _printAdjustment() async {
    if (_adjustmentNo == null) return;
    setState(() => _printing = true);
    try {
      final company  = await ref.read(companyDetailsProvider.future) ?? <String, dynamic>{};
      final template = await ref.read(printTemplateProvider('STOCK_ADJUSTMENT').future);
      final document = _buildPrintDocument(company);
      final session = ref.read(sessionProvider);
      await PrintEngine.printDocument(
        template: template,
        document: document,
        filename: '$_adjustmentNo.pdf',
        printedByName: session?.fullName,
        printedOn: DateTime.now(),
      );
    } catch (e, st) {
      AppLogger.error('StockAdjustmentPrint', e, st);
      if (mounted) _showSnack(ErrorPresenter.format(e, action: 'print this stock adjustment'), color: AppColors.negative);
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
      onPressed: _printing || _busy ? null : _printAdjustment,
    ),
  );

  String _fmtDate(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  String _displayDate(DateTime? d) {
    if (d == null) return 'Select date';
    const m = ['', 'Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
    return '${d.day.toString().padLeft(2, '0')} ${m[d.month]} ${d.year}';
  }

  void _showSnack(String msg, {Color? color}) {
    if (!mounted) return;
    final phone = Responsive.isMobile(context);
    if (color == AppColors.negative && phone) {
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
    final d = await showDatePicker(context: context, initialDate: current ?? DateTime.now(), firstDate: DateTime(2020), lastDate: DateTime.now());
    if (d != null) onPicked(d);
  }

  @override
  Widget build(BuildContext context) {
    final session   = ref.watch(sessionProvider);
    final isOffline = session?.offlineMode ?? false;
    final isMobile  = Responsive.isMobile(context);
    final showLooseQty = (session?.qtyEntryMode ?? 'PACK_AND_LOOSE') != 'PACK_ONLY';
    final showBarcode  = session?.enableBarcode ?? false;

    final canSave     = _status == 'DRAFT' && (_isNew ? canAdd : canEdit);
    final showApprove = !isOffline && _status == 'DRAFT' && canApprove && !_isNew;
    final locked      = _status != 'DRAFT';

    // Title/subtitle/status-badge/Print now live in the shared TopBar via
    // ScreenHeaderMixin — see CLAUDE.md's "Screen header" pattern. Save/
    // Approve stay here as a slim body row.
    refreshScreenHeader();
    // AppShell already owns the mobile offline banner.
    if (isMobile) {
      return _AdjustmentPhone(page: this, save: canSave, approve: showApprove, loose: showLooseQty, barcode: showBarcode);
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
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (_error != null) ...[_errorBanner(_error!, onRetry: _init), const SizedBox(height: 16)],
                    if (_actionError != null) ...[_errorBanner(_actionError!), const SizedBox(height: 16)],
                    _buildHeaderCard(locked, isMobile),
                    const SizedBox(height: 16),
                    _buildLinesCard(locked, showLooseQty, showBarcode, isMobile),
                    if (_status == 'APPROVED' && _postedVouchers.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      _buildPostedVouchersSection(),
                    ],
                  ]),
                ),
        ),
      ],
    );
  }

  Widget _errorBanner(String msg, {VoidCallback? onRetry}) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    decoration: BoxDecoration(color: AppColors.negative.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(8), border: Border.all(color: AppColors.negative.withValues(alpha: 0.3))),
    child: Row(children: [
      const Icon(Icons.error_outline, color: AppColors.negative, size: 18),
      const SizedBox(width: 10),
      Expanded(child: Text(msg, style: const TextStyle(fontSize: 13, color: AppColors.negative))),
      if (onRetry != null) TextButton(onPressed: onRetry, child: const Text('Retry')),
    ]),
  );

  Widget _buildHeaderCard(bool locked, bool isMobile) {
    final isCompact = ref.watch(isCompactDensityProvider);
    const bare  = SakalFieldCard.bareDecoration;
    final style = SakalFieldCard.valueTextStyle(isCompact);

    final adjustmentNoField = SakalFieldCard.readOnly(label: 'Adjustment No', value: _adjustmentNo ?? '(auto on save)');
    final locationField = SakalFieldCard(
      label: 'Store / Location', required: true, editable: !locked,
      child: DropdownButtonFormField<String>(
        decoration: bare, isExpanded: true, isDense: true, itemHeight: null, style: style,
        initialValue: _locationId,
        items: _locations.map((l) => DropdownMenuItem(value: l['id'] as String,
            child: Text(l['location_name'] as String, overflow: TextOverflow.ellipsis))).toList(),
        onChanged: locked ? null : (v) => setState(() => _locationId = v),
      ),
    );
    final dateField = SakalFieldCard(
      label: 'Adjustment Date', required: true, editable: !locked,
      child: InkWell(
        onTap: locked ? null : () => _pickDate(_adjustmentDate, (d) => setState(() => _adjustmentDate = d)),
        child: Row(children: [
          Expanded(child: Text(_displayDate(_adjustmentDate), style: style)),
          Icon(Icons.calendar_today_outlined, size: 15, color: locked ? AppColors.textDisabled : AppColors.primary),
        ]),
      ),
    );
    final reasonField = SakalFieldCard(
      label: 'Reason', required: true, editable: !locked,
      child: DropdownButtonFormField<String>(
        decoration: bare, isExpanded: true, isDense: true, itemHeight: null, style: style,
        initialValue: _reasonId,
        items: _reasons.map((r) => DropdownMenuItem(value: r['id'] as String,
            child: Text(r['description'] as String, overflow: TextOverflow.ellipsis))).toList(),
        onChanged: locked ? null : (v) => setState(() => _reasonId = v),
      ),
    );
    final remarksField = SakalFieldCard(
      label: 'Remarks', editable: !locked,
      child: TextFormField(controller: _remarksCtrl, enabled: !locked, decoration: bare, style: style),
    );

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: const BorderSide(color: AppColors.border)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(children: [
          SakalFieldRow(isMobile: isMobile, children: [adjustmentNoField, locationField, dateField]),
          const SizedBox(height: 12),
          SakalFieldRow(isMobile: isMobile, spans: const [5, 7], children: [reasonField, remarksField]),
        ]),
      ),
    );
  }

  Widget _buildLinesCard(bool locked, bool showLooseQty, bool showBarcode, bool isMobile) {
    final lineWidgets = _lines.map((row) => _buildLineCard(row, locked, showLooseQty, showBarcode, isMobile)).toList();
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: const BorderSide(color: AppColors.border)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Expanded(child: Text('Adjustment Lines', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textPrimary))),
            if (!locked) TextButton.icon(onPressed: _addLine, icon: const Icon(Icons.add, size: 16), label: const Text('Add Line')),
          ]),
          const SizedBox(height: 8),
          if (_lines.isEmpty)
            const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('No lines yet — add a product.',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary)))
          else
            SakalScrollableTable(
              header: _buildLinesHeader(showLooseQty, showBarcode),
              rows: lineWidgets,
            ),
        ]),
      ),
    );
  }

  // Header row for the desktop line-items table — same widths as
  // _buildLineCard's own desktop Row below, so the dark SakalTableHeaderBar
  // lines up column-for-column with the data. Template:
  // sales_invoice_entry_screen.dart's _buildLineItemsHeader.
  Widget _buildLinesHeader(bool showLooseQty, bool showBarcode) {
    return SakalTableHeaderBar(cells: [
      SizedBox(width: 240, child: SakalTableHeaderBar.label('Product')),
      if (showBarcode) ...[const SizedBox(width: 8), SizedBox(width: 140, child: SakalTableHeaderBar.label('Scan/Enter Barcode'))],
      const SizedBox(width: 8),
      SizedBox(width: 130, child: SakalTableHeaderBar.label('Direction')),
      const SizedBox(width: 8),
      SizedBox(width: 70, child: SakalTableHeaderBar.label('Unit')),
      const SizedBox(width: 8),
      SizedBox(width: 100, child: SakalTableHeaderBar.label(showLooseQty ? 'Qty Pack' : 'Quantity')),
      if (showLooseQty) ...[const SizedBox(width: 8), SizedBox(width: 100, child: SakalTableHeaderBar.label('Qty Loose'))],
      const SizedBox(width: 8),
      SizedBox(width: 180, child: SakalTableHeaderBar.label('Reason (override)')),
      const SizedBox(width: 8),
      SizedBox(width: 160, child: SakalTableHeaderBar.label('Remarks')),
      const SizedBox(width: 40), // reserves the delete-icon column's width
    ]);
  }

  Widget _buildLineCard(_AdjLineRow row, bool locked, bool showLooseQty, bool showBarcode, bool isMobile) {
    final isCompact = ref.watch(isCompactDensityProvider);
    const bare  = SakalFieldCard.bareDecoration;
    final style = SakalFieldCard.valueTextStyle(isCompact);

    final productField = SakalFieldCard(
      label: 'Product', required: true, editable: !locked, showLabel: isMobile,
      child: SakalAutocomplete<Map<String, dynamic>>(
        key: ValueKey('${row.hashCode}-${row.productDisplay}'),
        initialValue: TextEditingValue(text: row.productDisplay),
        displayStringForOption: (p) => '[${p['product_code']}] ${p['product_name']}',
        optionsBuilder: (v) async {
          if (locked) return const [];
          final session = ref.read(sessionProvider)!;
          return _ds.getProductsForPicker(clientId: session.clientId, companyId: session.companyId, search: v.text);
        },
        onSelected: (p) => _onProductSelected(row, p),
        enabled: !locked,
        decoration: bare,
        style: style,
      ),
    );
    final barcodeField = SakalFieldCard(
      label: 'Scan/Enter Barcode', editable: !locked, showLabel: isMobile,
      child: TextFormField(
        controller: row.barcodeCtrl, focusNode: row.barcodeFocusNode, enabled: !locked, decoration: bare, style: style,
        onFieldSubmitted: row.barcodeScan!.handleFieldSubmitted,
      ),
    );
    final directionField = SakalFieldCard(
      label: 'Direction', editable: !locked, showLabel: isMobile,
      child: DropdownButtonFormField<String>(
        decoration: bare, isExpanded: true, isDense: true, itemHeight: null, style: style,
        initialValue: row.adjustFlag,
        items: const [
          DropdownMenuItem(value: '+', child: Text('+ Increase')),
          DropdownMenuItem(value: '-', child: Text('- Decrease')),
        ],
        onChanged: locked ? null : (v) {
          setState(() => row.adjustFlag = v ?? '+');
          unawaited(_onDirectionChanged(row));
        },
      ),
    );
    final unitField = SakalFieldCard.readOnly(label: 'Unit', value: row.uomLabel ?? '—', showLabel: isMobile);
    final qtyPackField = SakalFieldCard(
      label: showLooseQty ? 'Qty Pack' : 'Quantity', editable: !locked, showLabel: isMobile,
      child: TextFormField(
        controller: row.qtyPackCtrl, enabled: !locked,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: bare, style: style,
        onChanged: (_) => setState(() {}),
      ),
    );
    final qtyLooseField = SakalFieldCard(
      label: 'Qty Loose', editable: !locked, showLabel: isMobile,
      child: TextFormField(
        controller: row.qtyLooseCtrl, enabled: !locked,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: bare, style: style,
        onChanged: (_) => setState(() {}),
      ),
    );
    final reasonOverrideField = SakalFieldCard(
      label: 'Reason (override)', editable: !locked, showLabel: isMobile,
      child: DropdownButtonFormField<String>(
        decoration: bare, isExpanded: true, isDense: true, itemHeight: null, style: style,
        initialValue: row.reasonId,
        items: _reasons.map((r) => DropdownMenuItem(value: r['id'] as String,
            child: Text(r['description'] as String, overflow: TextOverflow.ellipsis))).toList(),
        onChanged: locked ? null : (v) => setState(() => row.reasonId = v),
      ),
    );
    final remarksField = SakalFieldCard(
      label: 'Remarks', editable: !locked, showLabel: isMobile,
      child: TextFormField(controller: row.remarksCtrl, enabled: !locked, decoration: bare, style: style),
    );

    final batchSerialBody = (row.isBatchTracked || row.isSerialTracked) ? _buildBatchSerialEditor(row, locked, showLooseQty) : null;

    // Desktop — a continuous row under _buildLinesHeader's dark bar, same
    // left-to-right column order/widths as that header (see the "Line-items
    // grid" mandatory pattern in CLAUDE.md).
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.border))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 240, child: productField),
          if (showBarcode) ...[const SizedBox(width: 8), SizedBox(width: 140, child: barcodeField)],
          const SizedBox(width: 8),
          SizedBox(width: 130, child: directionField),
          const SizedBox(width: 8),
          SizedBox(width: 70, child: unitField),
          const SizedBox(width: 8),
          SizedBox(width: 100, child: qtyPackField),
          if (showLooseQty) ...[const SizedBox(width: 8), SizedBox(width: 100, child: qtyLooseField)],
          const SizedBox(width: 8),
          SizedBox(width: 180, child: reasonOverrideField),
          const SizedBox(width: 8),
          SizedBox(width: 160, child: remarksField),
          SizedBox(
            width: 40,
            child: locked ? null : IconButton(icon: const Icon(Icons.close, size: 18), onPressed: () => _removeLine(row), tooltip: 'Remove line'),
          ),
        ]),
        if (batchSerialBody != null) Padding(padding: const EdgeInsets.only(top: 8), child: batchSerialBody),
      ]),
    );
  }

  Widget _buildBatchSerialEditor(_AdjLineRow row, bool locked, bool showLooseQty) {
    final isCompact = ref.watch(isCompactDensityProvider);
    final style = SakalFieldCard.valueTextStyle(isCompact);
    final isBatch = row.isBatchTracked;

    if (row.isIncrease) {
      // '+' : new lot entry, GRN-style.
      return Container(
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: AppColors.background, borderRadius: BorderRadius.circular(6), border: Border.all(color: AppColors.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text(isBatch ? 'New Batches' : 'New Serial Numbers',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
            const SizedBox(width: 10),
            Text(isBatch
                ? '${row.newBatchQtySum.toStringAsFixed(2)} / ${row.baseQty.toStringAsFixed(2)}'
                : '${row.newSerialRows.length} / ${row.baseQty.toStringAsFixed(0)}',
                style: TextStyle(fontSize: 11,
                    color: (isBatch ? (row.newBatchQtySum - row.baseQty).abs() < 0.0001 : row.newSerialRows.length == row.baseQty.round())
                        ? AppColors.positive : AppColors.negative)),
            const Spacer(),
            if (!locked) TextButton.icon(
              onPressed: () => isBatch ? _addNewBatchRow(row) : _addNewSerialRow(row),
              icon: const Icon(Icons.add, size: 14),
              label: Text(isBatch ? 'Add Batch' : 'Add Serial', style: const TextStyle(fontSize: 12)),
            ),
          ]),
          if (isBatch)
            ...row.newBatchRows.map((b) => Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Wrap(spacing: 8, runSpacing: 8, children: [
                    SizedBox(width: 140, child: SakalFieldCard(
                      label: 'Batch No', editable: !locked,
                      child: TextFormField(controller: b.batchNoCtrl, enabled: !locked, decoration: SakalFieldCard.bareDecoration, style: style),
                    )),
                    SizedBox(width: 150, child: SakalFieldCard(
                      label: 'Expiry Date', editable: !locked,
                      child: InkWell(
                        onTap: locked ? null : () => _pickDate(b.expiryDate, (d) => setState(() => b.expiryDate = d)),
                        child: Row(children: [
                          Expanded(child: Text(_displayDate(b.expiryDate), style: style)),
                          Icon(Icons.calendar_today_outlined, size: 15, color: locked ? AppColors.textDisabled : AppColors.primary),
                        ]),
                      ),
                    )),
                    SizedBox(width: 150, child: SakalFieldCard(
                      label: 'Manufacturing Date', editable: !locked,
                      child: InkWell(
                        onTap: locked ? null : () => _pickDate(b.manufacturingDate, (d) => setState(() => b.manufacturingDate = d)),
                        child: Row(children: [
                          Expanded(child: Text(_displayDate(b.manufacturingDate), style: style)),
                          Icon(Icons.calendar_today_outlined, size: 15, color: locked ? AppColors.textDisabled : AppColors.primary),
                        ]),
                      ),
                    )),
                    SizedBox(width: 100, child: SakalFieldCard(
                      label: showLooseQty ? 'Qty Pack' : 'Qty', editable: !locked,
                      child: TextFormField(controller: b.qtyPackCtrl, enabled: !locked,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: SakalFieldCard.bareDecoration, style: style,
                          onChanged: (_) => setState(() {})),
                    )),
                    if (showLooseQty) SizedBox(width: 100, child: SakalFieldCard(
                      label: 'Qty Loose', editable: !locked,
                      child: TextFormField(controller: b.qtyLooseCtrl, enabled: !locked,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: SakalFieldCard.bareDecoration, style: style,
                          onChanged: (_) => setState(() {})),
                    )),
                  ]),
                ),
                if (!locked) Padding(
                  padding: const EdgeInsets.only(left: 8, top: 4),
                  child: IconButton(icon: const Icon(Icons.delete_outline, size: 16, color: AppColors.negative), onPressed: () => _removeNewBatchRow(row, b)),
                ),
              ]),
            ))
          else
            ...row.newSerialRows.map((s) => Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 200, child: SakalFieldCard(
                  label: 'Serial No', editable: !locked,
                  child: TextFormField(controller: s.serialCtrl, enabled: !locked, decoration: SakalFieldCard.bareDecoration, style: style,
                      onChanged: (_) => setState(() {})),
                )),
                if (!locked) Padding(
                  padding: const EdgeInsets.only(left: 8, top: 4),
                  child: IconButton(icon: const Icon(Icons.delete_outline, size: 16, color: AppColors.negative), onPressed: () => _removeNewSerialRow(row, s)),
                ),
              ]),
            )),
        ]),
      );
    }

    // '-' : existing on-hand candidates, Material-Issue-style.
    if (!row.candidatesLoaded) {
      return const Padding(padding: EdgeInsets.only(top: 10), child: LinearProgressIndicator());
    }

    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: AppColors.background, borderRadius: BorderRadius.circular(6), border: Border.all(color: AppColors.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text(isBatch ? 'Select Batches to Reduce' : 'Select Serial Numbers to Reduce',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
          const SizedBox(width: 10),
          Text(isBatch ? '${row.existingBatchQtySum.toStringAsFixed(2)} / ${row.baseQty.toStringAsFixed(2)}' : '${row.selectedExistingSerialCount} / ${row.baseQty.toStringAsFixed(0)}',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600,
                  color: (isBatch ? (row.existingBatchQtySum - row.baseQty).abs() < 0.0001 : row.selectedExistingSerialCount == row.baseQty.round()) ? AppColors.positive : AppColors.negative)),
        ]),
        const SizedBox(height: 8),
        if (isBatch && row.batchCandidates.isEmpty)
          const Text('No batches currently in stock.', style: TextStyle(fontSize: 11, color: AppColors.negative))
        else if (!isBatch && row.serialCandidates.isEmpty)
          const Text('No serial numbers currently in stock.', style: TextStyle(fontSize: 11, color: AppColors.negative))
        else if (isBatch)
          ...row.batchCandidates.map((b) => Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Wrap(spacing: 10, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              SizedBox(width: 130, child: Text(b.batchNo, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500))),
              SizedBox(width: 150, child: Text('Available: ${b.availableBalance.toStringAsFixed(2)}${b.expiryDate != null ? ' · Exp ${b.expiryDate}' : ''}',
                  style: const TextStyle(fontSize: 11, color: AppColors.textSecondary))),
              SizedBox(width: 100, child: SakalFieldCard(
                label: 'Reduce Qty', editable: !locked,
                child: TextFormField(
                  controller: b.qtyCtrl, enabled: !locked,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: SakalFieldCard.bareDecoration, style: style,
                  onChanged: (_) => setState(() {}),
                ),
              )),
            ]),
          ))
        else
          ...row.serialCandidates.map((s) => Padding(
            padding: const EdgeInsets.only(top: 2),
            child: CheckboxListTile(
              dense: true, contentPadding: EdgeInsets.zero, controlAffinity: ListTileControlAffinity.leading,
              value: s.selected,
              onChanged: locked ? null : (v) => setState(() => s.selected = v ?? false),
              title: Text(s.serialNo, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500)),
            ),
          )),
      ]),
    );
  }

  Widget _buildPostedVouchersSection() {
    final numberFormat = ref.watch(sessionProvider)?.numberFormat ?? 'INTERNATIONAL';
    Widget cell(String text, {TextAlign align = TextAlign.left, bool bold = false}) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Text(text, textAlign: align, style: TextStyle(fontSize: 13, fontWeight: bold ? FontWeight.w700 : FontWeight.w400)),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Posted Journal Entries', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.textPrimary)),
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
                    decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(4)),
                    child: const Text('Stock Adjustment Voucher', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.primary)),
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
                      decoration: BoxDecoration(color: AppColors.primary.withValues(alpha: 0.06), border: const Border(top: BorderSide(color: AppColors.border))),
                      child: Row(children: [
                        const Expanded(flex: 6, child: Padding(padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10), child: Text('Total', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)))),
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
