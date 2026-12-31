import 'dart:async';

import 'package:dio/dio.dart';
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
import '../../../../core/utils/quantity_text.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../core/utils/screen_permission_mixin.dart';
import '../../../../core/widgets/offline_banner.dart';
import '../../../../core/widgets/pending_sync_badge.dart';
import '../../../../core/widgets/sakal_autocomplete.dart';
import '../../../../core/widgets/sakal_field_card.dart';
import '../../../../core/widgets/sakal_field_row.dart';
import '../../../../core/widgets/sakal_header_action_button.dart';
import '../../../../core/utils/product_lookup.dart';
import '../../../../core/widgets/mobile_document_picker.dart';
import '../../../../core/widgets/mobile_document_widgets.dart';
import '../../../../core/widgets/mobile_product_picker.dart';
import '../../../../core/widgets/sakal_scrollable_table.dart';
import '../../../../core/widgets/sakal_table_header_bar.dart';
import '../../domain/repositories/stock_transfer_repository.dart';
import '../providers/stock_transfer_providers.dart';

part 'stock_transfer_phone.dart';

class _TransferBatchCandidate {
  final String batchNo;
  final String? expiryDate;
  final String? manufacturingDate;
  num availableBalance;
  final TextEditingController qtyCtrl = TextEditingController(text: '0');
  _TransferBatchCandidate({required this.batchNo, this.expiryDate, this.manufacturingDate, required this.availableBalance});
  double get allocatedQty => QuantityText.value(qtyCtrl.text);
  void dispose() => qtyCtrl.dispose();
}

class _TransferSerialCandidate {
  final String serialNo;
  bool selected = false;
  _TransferSerialCandidate({required this.serialNo});
}

class _TransferLineRow {
  String? sourceRequestLineSerial; // stringified int, matches the request line's own serial_no
  String? productId;
  String  productDisplay;
  String? uomId;
  String? uomLabel;
  double  uomConversionFactor;
  double requestRemainingQty; // 0 for DIRECT lines — no ceiling
  String trackingType;
  final TextEditingController qtyPackCtrl;
  final TextEditingController qtyLooseCtrl;
  final TextEditingController salesPriceCtrl = TextEditingController();
  final TextEditingController remarksCtrl = TextEditingController();
  final TextEditingController barcodeCtrl = TextEditingController();
  final FocusNode barcodeFocusNode = FocusNode();
  BarcodeScanFieldController? barcodeScan; // wired once _onBarcodeSubmitted is in scope
  String? matchedBarcode; // the exact barcode string that resolved this line's product/UOM (DIRECT mode only)
  num costPriceHint = 0;
  double chargeAmount = 0; // computed by apportionment, not user-editable
  List<_TransferBatchCandidate>  batchCandidates  = [];
  List<_TransferSerialCandidate> serialCandidates = [];
  bool candidatesLoaded = false;
  bool candidatesFailed = false;
  int? savedLineSerial;

  _TransferLineRow({
    this.sourceRequestLineSerial,
    this.productId,
    this.productDisplay = '',
    this.uomId,
    this.uomLabel,
    this.uomConversionFactor = 1,
    this.requestRemainingQty = 0,
    this.trackingType = 'NONE',
    double initialQtyPack = 0,
  }) : qtyPackCtrl = TextEditingController(text: initialQtyPack.toStringAsFixed(2)),
       qtyLooseCtrl = TextEditingController(text: '0');

  bool get isBatchTracked  => trackingType == 'BATCH' || trackingType == 'BATCH_WITH_EXPIRY';
  bool get isSerialTracked => trackingType == 'SERIAL';

  double get qtyPack  => QuantityText.value(qtyPackCtrl.text);
  double get qtyLoose => QuantityText.value(qtyLooseCtrl.text);
  double get baseQty  => qtyPack * uomConversionFactor + qtyLoose;
  double get salesPrice => QuantityText.value(salesPriceCtrl.text);
  double get batchQtySum => batchCandidates.fold(0.0, (s, b) => s + b.allocatedQty);
  int    get selectedSerialCount => serialCandidates.where((s) => s.selected).length;

  void dispose() {
    qtyPackCtrl.dispose();
    qtyLooseCtrl.dispose();
    salesPriceCtrl.dispose();
    remarksCtrl.dispose();
    barcodeScan?.dispose();
    barcodeCtrl.dispose();
    barcodeFocusNode.dispose();
    for (final b in batchCandidates) { b.dispose(); }
  }
}

class _TransferChargeRow {
  String chargeId;
  String chargeName;
  String nature;
  String? glAccountId;
  final TextEditingController amountCtrl;
  _TransferChargeRow({required this.chargeId, required this.chargeName, required this.nature, this.glAccountId, double amount = 0})
      : amountCtrl = TextEditingController(text: amount.toStringAsFixed(2));
  double get amount => QuantityText.value(amountCtrl.text);
  void dispose() => amountCtrl.dispose();
}

class StockTransferEntryScreen extends ConsumerStatefulWidget {
  final String? editTransferNo;
  final String? editTransferDate;
  const StockTransferEntryScreen({super.key, this.editTransferNo, this.editTransferDate});

  @override
  ConsumerState<StockTransferEntryScreen> createState() => _StockTransferEntryScreenState();
}

class _StockTransferEntryScreenState extends ConsumerState<StockTransferEntryScreen>
    with ScreenPermissionMixin<StockTransferEntryScreen>, ScreenHeaderMixin<StockTransferEntryScreen> {
  @override String get screenName => RouteNames.stockTransfers;

  @override
  void refreshScreenHeader() {
    if (mounted && ModalRoute.of(context)?.isCurrent != false) super.refreshScreenHeader();
  }

  @override
  ScreenHeaderInfo buildScreenHeader() {
    final badgeColor = _status == 'APPROVED' ? AppColors.positive : _status == 'CLOSED' ? AppColors.textSecondary : AppColors.secondary;
    final isOffline = ref.read(sessionProvider)?.offlineMode ?? false;
    final canSaveNow = _status == 'DRAFT' && (_isNew ? canAdd : canEdit);
    final canApproveNow = !isOffline && _status == 'DRAFT' && canApprove && !_isNew;
    final showDesktopActions = !Responsive.isMobile(context);
    return ScreenHeaderInfo(
      title: showDesktopActions
          ? (_transferNo != null ? 'Stock Transfer · $_transferNo' : 'New Stock Transfer')
          : (_transferNo ?? 'New stock transfer'),
      subtitle: !showDesktopActions && !_isNew
          ? (_status == 'DRAFT' ? 'Stock transfer · Draft' : 'Stock transfer')
          : _status == 'DRAFT' ? (_transferNo != null ? 'Draft' : 'Unsaved draft') : null,
      mobileBackgroundColor: pine,
      badgeText: _status != 'DRAFT' ? _status : null,
      badgeColor: _status != 'DRAFT' ? badgeColor : null,
      trailingBadge: _transferNo != null ? PendingSyncBadge(documentType: 'STOCK_TRANSFER', documentId: _transferNo!) : null,
      actions: showDesktopActions
          ? [
              if (canSaveNow) SakalHeaderActionButton(label: 'Save Draft', icon: Icons.save_outlined, kind: SakalActionKind.save, loading: _saving, onPressed: _saving ? null : () => _saveDraft()),
              if (canApproveNow) SakalHeaderActionButton(label: 'Approve', icon: Icons.check_circle_outline, kind: SakalActionKind.approve, loading: _approving, onPressed: _approving ? null : _approveTransfer),
              if (_transferNo != null) SakalHeaderActionButton(label: 'Print', icon: Icons.print_outlined, kind: SakalActionKind.neutral, loading: _printing, onPressed: _printing ? null : _printTransfer),
            ]
          : const [],
    );
  }

  StockTransferRepository get _ds => ref.read(stockTransferRepositoryProvider);

  String?  _transferNo;
  DateTime _transferDate = DateTime.now();
  String   _status = 'DRAFT';
  String?  _fromLocationId;
  String?  _toLocationId;
  String   _mode = 'DIRECT'; // DIRECT / AGAINST_REQUEST
  String?  _sourceRequestNo;
  String?  _sourceRequestDate;
  final _remarksCtrl = TextEditingController();

  List<Map<String, dynamic>> _locations = [];
  // Stock leaves the From location, so it must be one the user may post to;
  // To may be any location.
  List<Map<String, dynamic>> _fromLocations = [];
  String _interLocationModel = 'SIMPLE';
  List<Map<String, dynamic>> _fulfillableRequests = [];
  bool _loadingRequests = false;

  final List<_TransferLineRow>   _lines   = [];
  final List<_TransferChargeRow> _charges = [];
  List<Map<String, dynamic>> _additionalCharges = [];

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
  bool _selecting = false;
  bool _alertOpen = false;
  bool _dirty = false;
  void _updatePhone(VoidCallback update) => setState(update);
  int _priceRevision = 0;
  bool get _busy => _saving || _approving || _selecting;
  bool get _editable => _status == 'DRAFT' && (_isNew ? canAdd : canEdit);

  List<Map<String, dynamic>> _postedVouchers = [];
  final Map<String, List<Map<String, dynamic>>> _voucherLines = {};
  bool _loadingVoucherLines = false;

  bool get _isNew => _transferNo == null;
  bool get _requestLocked => _mode == 'AGAINST_REQUEST' && _sourceRequestNo != null;

  bool get _isLikelyInterEntity {
    if (_interLocationModel != 'INTER_ENTITY') return false;
    final from = _locations.where((l) => l['id'] == _fromLocationId).firstOrNull;
    final to   = _locations.where((l) => l['id'] == _toLocationId).firstOrNull;
    final fromGroup = from?['group_id'] as String?;
    final toGroup   = to?['group_id'] as String?;
    return fromGroup != null && toGroup != null && fromGroup != toGroup;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  @override
  void dispose() {
    _remarksCtrl.dispose();
    for (final l in _lines) { l.dispose(); }
    for (final c in _charges) { c.dispose(); }
    super.dispose();
  }

  Future<void> _init() async {
    final session = ref.read(sessionProvider)!;
    setState(() { _loading = true; _error = null; });
    try {
      for (final row in _lines) { row.dispose(); }
      for (final charge in _charges) { charge.dispose(); }
      _lines.clear();
      _charges.clear();
      _fromLocationId = session.locationId;
      final results = await Future.wait([
        _ds.getLocations(clientId: session.clientId, companyId: session.companyId),
        _ds.getInterLocationModel(clientId: session.clientId, companyId: session.companyId),
        _ds.getAdditionalCharges(clientId: session.clientId, companyId: session.companyId),
        _ds.getUsersForAutocomplete(clientId: session.clientId, companyId: session.companyId),
      ]);
      if (!mounted) return;
      _locations           = results[0] as List<Map<String, dynamic>>;
      _fromLocations       = onlyAccessibleLocations(_locations, await ref.read(accessibleLocationsProvider.future));
      _interLocationModel  = results[1] as String;
      _additionalCharges   = results[2] as List<Map<String, dynamic>>;
      _users               = results[3] as List<Map<String, dynamic>>;

      if (!mounted) return;
      final phone = Responsive.isMobile(context);
      if (phone && widget.editTransferNo == null && !_fromLocations.any((l) => l['id'] == _fromLocationId)) {
        _fromLocationId = null;
      }
      final existing = widget.editTransferNo ?? _transferNo;
      if (existing != null) {
        final header = await _ds.getHeader(
          clientId: session.clientId, companyId: session.companyId,
          transferNo: existing, transferDate: widget.editTransferDate ?? (_transferNo == null ? null : _fmtDate(_transferDate)),
        );
        if (!mounted) return;
        if (phone && header == null) throw StateError('Transfer unavailable');
        if (header != null) {
          _transferNo        = header['transfer_no'] as String;
          _transferDate       = DateTime.parse(header['transfer_date'] as String);
          _status              = header['status'] as String;
          _fromLocationId       = header['from_location_id'] as String?;
          _toLocationId          = header['to_location_id'] as String?;
          _mode                   = (header['against_request'] as bool? ?? false) ? 'AGAINST_REQUEST' : 'DIRECT';
          _sourceRequestNo          = header['source_request_no'] as String?;
          _sourceRequestDate         = header['source_request_date'] as String?;
          _remarksCtrl.text = header['remarks'] as String? ?? '';
          _preparedByName   = _resolveUserName(header['created_by'] as String?);
          _authorisedByName = _resolveUserName(header['approved_by'] as String?);

          final savedLines = await _ds.getLines(
            clientId: session.clientId, companyId: session.companyId,
            transferNo: _transferNo!, transferDate: _fmtDate(_transferDate),
          );
          if (!mounted) return;
          final newRows = <_TransferLineRow>[];
          for (final sl in savedLines) {
            final product = sl['product'] as Map<String, dynamic>?;
            final uom     = sl['uom'] as Map<String, dynamic>?;
            final row = _TransferLineRow(
              sourceRequestLineSerial: sl['source_request_line_serial']?.toString(),
              productId: sl['product_id'] as String?,
              productDisplay: product != null ? '[${product['product_code']}] ${product['product_name']}' : '',
              uomId: sl['uom_id'] as String?,
              uomLabel: uom?['description'] as String?,
              uomConversionFactor: (sl['uom_conversion_factor'] as num? ?? 1).toDouble(),
              trackingType: product?['tracking_type'] as String? ?? 'NONE',
              initialQtyPack: (sl['qty_pack'] as num? ?? 0).toDouble(),
            );
            row.matchedBarcode = sl['barcode'] as String?;
            row.savedLineSerial = (sl['serial_no'] as num?)?.toInt() ?? newRows.length + 1;
            _wireBarcodeScan(row);
            row.qtyLooseCtrl.text = (sl['qty_loose'] as num? ?? 0).toString();
            row.remarksCtrl.text = sl['remarks'] as String? ?? '';
            if (sl['sales_price'] != null) row.salesPriceCtrl.text = (sl['sales_price'] as num).toString();
            row.chargeAmount = (sl['charge_amount'] as num? ?? 0).toDouble();
            _lines.add(row);
            newRows.add(row);
          }

          final savedCharges = await _ds.getCharges(
            clientId: session.clientId, companyId: session.companyId,
            transferNo: _transferNo!, transferDate: _fmtDate(_transferDate),
          );
          if (!mounted) return;
          for (final sc in savedCharges) {
            _charges.add(_TransferChargeRow(
              chargeId: sc['charge_id'] as String, chargeName: sc['charge_name'] as String,
              nature: sc['nature'] as String? ?? 'ADD', glAccountId: sc['gl_account_id'] as String?,
              amount: (sc['amount'] as num? ?? 0).toDouble(),
            ));
          }

          if (phone && _requestLocked && _status == 'DRAFT' && _sourceRequestDate != null && !session.offlineMode) {
            await _restoreRequestLimits();
          }
          if (!mounted) return;
          for (final row in newRows) {
            if (row.isBatchTracked || row.isSerialTracked) {
              unawaited(_loadExistingCandidates(row, row.savedLineSerial!));
            }
          }
          unawaited(_refreshCostPrices());
        }
      }

      if (_mode == 'AGAINST_REQUEST' && !_requestLocked && _fromLocationId != null) {
        unawaited(_loadFulfillableRequests());
      }

      if (mounted) setState(() { _loading = false; _dirty = false; });
      if (mounted && _status == 'APPROVED') unawaited(_loadPostedVouchers());
    } catch (e) {
      if (mounted) setState(() { _loading = false; _error = ErrorPresenter.format(e, action: 'load this stock transfer'); });
    }
  }

  Future<void> _loadExistingCandidates(_TransferLineRow row, int lineSerial) async {
    final session = ref.read(sessionProvider)!;
    try {
      if (row.isBatchTracked) {
        final saved = await _ds.getTransferLineBatches(
          clientId: session.clientId, companyId: session.companyId,
          transferNo: _transferNo!, transferDate: _fmtDate(_transferDate), lineSerial: lineSerial,
        );
        final available = await _ds.getAvailableBatches(
          clientId: session.clientId, companyId: session.companyId, locationId: _fromLocationId!, productId: row.productId!,
        );
        final candidates = <String, _TransferBatchCandidate>{};
        for (final b in available) {
          candidates[b['batch_no'] as String] = _TransferBatchCandidate(
            batchNo: b['batch_no'] as String, expiryDate: b['expiry_date'] as String?,
            manufacturingDate: b['manufacturing_date'] as String?, availableBalance: b['balance'] as num? ?? 0,
          );
        }
        for (final s in saved) {
          final key = s['batch_no'] as String;
          candidates.putIfAbsent(key, () => _TransferBatchCandidate(
            batchNo: key, expiryDate: s['expiry_date'] as String?,
            manufacturingDate: s['manufacturing_date'] as String?, availableBalance: 0));
          candidates[key]!.qtyCtrl.text = (s['base_qty'] as num? ?? 0).toString();
        }
        if (mounted && _lines.contains(row) && row.savedLineSerial == lineSerial) setState(() { row.batchCandidates = candidates.values.toList(); row.candidatesLoaded = true; });
      } else if (row.isSerialTracked) {
        final saved = await _ds.getTransferLineSerials(
          clientId: session.clientId, companyId: session.companyId,
          transferNo: _transferNo!, transferDate: _fmtDate(_transferDate), lineSerial: lineSerial,
        );
        final savedSet = saved.map((s) => s['serial_no'] as String).toSet();
        final available = await _ds.getAvailableSerials(
          clientId: session.clientId, companyId: session.companyId, locationId: _fromLocationId!, productId: row.productId!,
        );
        final candidates = <String, _TransferSerialCandidate>{};
        for (final s in available) {
          candidates[s['serial_no'] as String] = _TransferSerialCandidate(serialNo: s['serial_no'] as String);
        }
        for (final s in savedSet) {
          candidates.putIfAbsent(s, () => _TransferSerialCandidate(serialNo: s));
          candidates[s]!.selected = true;
        }
        if (mounted && _lines.contains(row) && row.savedLineSerial == lineSerial) setState(() { row.serialCandidates = candidates.values.toList(); row.candidatesLoaded = true; });
      }
    } catch (e, st) {
      AppLogger.error('StockTransferLoadExistingCandidates', e, st);
      if (!mounted || !_lines.contains(row) || row.savedLineSerial != lineSerial) return;
      setState(() => row.candidatesFailed = true);
      _showSnack(ErrorPresenter.format(e, action: 'load batch/serial data for "${row.productDisplay}"'), color: AppColors.negative);
    }
  }

  Future<void> _loadPostedVouchers() async {
    final session = ref.read(sessionProvider)!;
    setState(() => _loadingVoucherLines = true);
    try {
      final vouchers = await _ds.getPostedVouchers(clientId: session.clientId, companyId: session.companyId, transferNo: _transferNo!);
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

  Future<void> _loadFulfillableRequests() async {
    final session = ref.read(sessionProvider)!;
    final from = _fromLocationId;
    if (from == null) return;
    setState(() => _loadingRequests = true);
    try {
      final rows = await _ds.getFulfillableRequests(clientId: session.clientId, companyId: session.companyId, fromLocationId: _fromLocationId!);
      if (mounted && _mode == 'AGAINST_REQUEST' && from == _fromLocationId) setState(() { _fulfillableRequests = rows; _loadingRequests = false; });
    } catch (e, st) {
      AppLogger.error('StockTransferLoadFulfillableRequests', e, st);
      if (mounted && _mode == 'AGAINST_REQUEST' && from == _fromLocationId) { setState(() => _loadingRequests = false); _showSnack(ErrorPresenter.format(e, action: 'load fulfillable requests'), color: AppColors.negative); }
    }
  }

  Future<void> _onModeChanged(String mode) async {
    if (mode == _mode) return;
    setState(() {
      _mode = mode;
      _loadingRequests = false;
      _sourceRequestNo = null; _sourceRequestDate = null;
      for (final l in _lines) { l.dispose(); }
      _lines.clear();
    });
    if (mode == 'AGAINST_REQUEST' && _fromLocationId != null) unawaited(_loadFulfillableRequests());
  }

  Future<void> _onFromLocationChanged(String? locId) async {
    setState(() {
      _fromLocationId = locId;
      _loadingRequests = false;
      _sourceRequestNo = null; _sourceRequestDate = null;
      for (final l in _lines) { l.dispose(); }
      _lines.clear();
      _fulfillableRequests = [];
    });
    if (_mode == 'AGAINST_REQUEST' && locId != null) unawaited(_loadFulfillableRequests());
  }

  Future<void> _selectRequest(Map<String, dynamic> req) async {
    final session = ref.read(sessionProvider)!;
    final from = _fromLocationId;
    final reqNo   = req['request_no'] as String;
    final reqDate = req['request_date'] as String;
    try {
      final reqLines = await _ds.getRequestLines(clientId: session.clientId, companyId: session.companyId, requestNo: reqNo, requestDate: reqDate);
      if (!mounted || _mode != 'AGAINST_REQUEST' || from != _fromLocationId) return;
      final touch = Responsive.isMobile(context);
      if (touch && !reqLines.any((l) => (l['base_qty'] as num? ?? 0) > (l['transferred_qty'] as num? ?? 0))) {
        _showSnack('This request has no remaining quantities. Choose another request.', color: AppColors.negative);
        unawaited(_loadFulfillableRequests());
        return;
      }
      for (final l in _lines) { l.dispose(); }
      _lines.clear();
      final newRows = <_TransferLineRow>[];
      setState(() {
        _sourceRequestNo = reqNo;
        _sourceRequestDate = reqDate;
        _toLocationId = req['to_location_id'] as String?;
        for (final rl in reqLines) {
          final remaining = (rl['base_qty'] as num? ?? 0).toDouble() - (rl['transferred_qty'] as num? ?? 0).toDouble();
          if (remaining <= 0) continue;
          final product = rl['product'] as Map<String, dynamic>?;
          final uom     = rl['uom'] as Map<String, dynamic>?;
          final row = _TransferLineRow(
            sourceRequestLineSerial: (rl['serial_no'] as int).toString(),
            productId: rl['product_id'] as String?,
            productDisplay: product != null ? '[${product['product_code']}] ${product['product_name']}' : '',
            uomId: rl['uom_id'] as String?,
            uomLabel: uom?['description'] as String?,
            uomConversionFactor: (rl['uom_conversion_factor'] as num? ?? 1).toDouble(),
            requestRemainingQty: remaining,
            trackingType: product?['tracking_type'] as String? ?? 'NONE',
            initialQtyPack: remaining,
          )..matchedBarcode = rl['barcode'] as String?;
          if (touch && row.uomConversionFactor > 1) {
            // Request ceilings are in base units. Do not treat them as packs.
            final packs = (remaining / row.uomConversionFactor).floor();
            row.qtyPackCtrl.text = packs.toString();
            if (session.qtyEntryMode != 'PACK_ONLY') {
              row.qtyLooseCtrl.text = (remaining - packs * row.uomConversionFactor).toString();
            }
          }
          _wireBarcodeScan(row);
          _lines.add(row);
          newRows.add(row);
        }
      });
      for (final row in newRows) {
        if (row.isBatchTracked || row.isSerialTracked) unawaited(_loadCandidatesForNewLine(row));
      }
      unawaited(_refreshCostPrices());
    } catch (e, st) {
      AppLogger.error('StockTransferLoadRequestLines', e, st);
      if (mounted) _showSnack(ErrorPresenter.format(e, action: 'load request lines'), color: AppColors.negative);
    }
  }

  /// Wires a row's barcode-scan Tab/Enter/no-op-on-unchanged behavior (see
  /// BarcodeScanFieldController) — called right after every
  /// `_TransferLineRow(...)` construction, never left unwired.
  void _wireBarcodeScan(_TransferLineRow row) {
    row.barcodeScan = BarcodeScanFieldController(
      focusNode: row.barcodeFocusNode,
      controller: row.barcodeCtrl,
      onSubmit: (v) => _onBarcodeSubmitted(row, v),
    );
  }

  void _addDirectLine() => setState(() {
    final row = _TransferLineRow();
    _wireBarcodeScan(row);
    _lines.add(row);
  });

  void _removeLine(_TransferLineRow row) {
    setState(() { _lines.remove(row); row.dispose(); _recalculateChargeApportionment(); });
    unawaited(_refreshCostPrices());
  }

  bool _isDuplicateProduct(String productId, {_TransferLineRow? excluding}) =>
      _lines.any((l) => l != excluding && l.productId == productId);

  Future<void> _onProductSelected(_TransferLineRow row, Map<String, dynamic> product) async {
    final productId = product['id'] as String;
    if (_isDuplicateProduct(productId, excluding: row)) {
      _showSnack('This product is already on another line — edit that line\'s quantity instead.', color: AppColors.negative);
      return;
    }
    setState(() {
      row.productId = productId;
      row.savedLineSerial = null;
      row.trackingType = product['tracking_type'] as String? ?? 'NONE';
      row.matchedBarcode = product['matched_barcode'] as String?;
      row.uomConversionFactor = (product['matched_uom_conversion_factor'] as num? ?? 1).toDouble();
      row.candidatesLoaded = false;
      row.candidatesFailed = false;
      for (final b in row.batchCandidates) { b.dispose(); }
      row.batchCandidates = [];
      row.serialCandidates = [];
      row.costPriceHint = 0;
      row.productDisplay = '[${product['product_code']}] ${product['product_name']}';
      row.uomId = (product['matched_uom_id'] ?? product['base_uom_id']) as String?;
      final uom = product['uom'] as Map<String, dynamic>?;
      row.uomLabel = (product['matched_uom_label'] ?? uom?['description']) as String?;
      _recalculateChargeApportionment();
    });
    if (row.isBatchTracked || row.isSerialTracked) unawaited(_loadCandidatesForNewLine(row));
    unawaited(_refreshCostPrices());
  }

  Future<void> _onBarcodeSubmitted(_TransferLineRow row, String rawBarcode) async {
    final barcode = rawBarcode.trim();
    if (barcode.isEmpty) return;
    final session = ref.read(sessionProvider)!;
    Map<String, dynamic>? match;
    try {
      match = await _ds.getProductByBarcode(clientId: session.clientId, companyId: session.companyId, barcode: barcode);
    } catch (e, st) {
      AppLogger.error('StockTransferBarcodeLookup', e, st);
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

  Future<void> _loadCandidatesForNewLine(_TransferLineRow row) async {
    final session = ref.read(sessionProvider)!;
    if (_fromLocationId == null || row.productId == null) return;
    final selected = row.productId;
    try {
      if (row.isBatchTracked) {
        final rows = await _ds.getAvailableBatches(clientId: session.clientId, companyId: session.companyId, locationId: _fromLocationId!, productId: row.productId!);
        final candidates = rows.map((b) => _TransferBatchCandidate(batchNo: b['batch_no'] as String, expiryDate: b['expiry_date'] as String?, manufacturingDate: b['manufacturing_date'] as String?, availableBalance: b['balance'] as num? ?? 0)).toList();
        if (mounted && _lines.contains(row) && selected == row.productId) setState(() { row.batchCandidates = candidates; row.candidatesLoaded = true; });
      } else if (row.isSerialTracked) {
        final rows = await _ds.getAvailableSerials(clientId: session.clientId, companyId: session.companyId, locationId: _fromLocationId!, productId: row.productId!);
        final candidates = rows.map((s) => _TransferSerialCandidate(serialNo: s['serial_no'] as String)).toList();
        if (mounted && _lines.contains(row) && selected == row.productId) setState(() { row.serialCandidates = candidates; row.candidatesLoaded = true; });
      }
    } catch (e, st) {
      AppLogger.error('StockTransferLoadCandidatesForNewLine', e, st);
      if (!mounted || !_lines.contains(row) || selected != row.productId) return;
      setState(() => row.candidatesFailed = true);
      _showSnack(ErrorPresenter.format(e, action: 'load batch/serial data for "${row.productDisplay}"'), color: AppColors.negative);
    }
  }

  Future<void> _refreshCostPrices() async {
    final session = ref.read(sessionProvider)!;
    final revision = ++_priceRevision;
    final ids = _lines.map((l) => l.productId).whereType<String>().toSet().toList();
    if (ids.isEmpty || _fromLocationId == null) return;
    try {
      final prices = await _ds.getCostPrices(clientId: session.clientId, companyId: session.companyId, locationId: _fromLocationId!, productIds: ids);
      if (!mounted || revision != _priceRevision) return;
      setState(() {
        for (final l in _lines) { if (l.productId != null) l.costPriceHint = prices[l.productId] ?? 0; }
        _recalculateChargeApportionment();
      });
    } catch (_) {
      // Display-only hint — save/approve still works without it.
    }
  }

  void _addCharge() {
    if (_additionalCharges.isEmpty) return;
    final first = _additionalCharges.first;
    setState(() {
      _charges.add(_TransferChargeRow(
        chargeId: first['id'] as String, chargeName: first['charge_name'] as String,
        nature: first['nature'] as String? ?? 'ADD', glAccountId: first['default_gl_account_id'] as String?,
      ));
      _recalculateChargeApportionment();
    });
  }

  void _removeCharge(_TransferChargeRow row) {
    setState(() { row.dispose(); _charges.remove(row); _recalculateChargeApportionment(); });
  }

  double _lineValueForApportion(_TransferLineRow l) => (_isLikelyInterEntity ? l.salesPrice : l.costPriceHint.toDouble()) * l.baseQty;

  double get _linesValueTotal => _lines.fold(0.0, (s, l) => s + _lineValueForApportion(l));
  double get _chargesTotal => _charges.fold(0.0, (s, c) => s + (c.nature == 'DEDUCT' ? -c.amount : c.amount));

  void _recalculateChargeApportionment() {
    if (_lines.isEmpty) return;
    final total = _linesValueTotal;
    final chargesTotal = _charges.fold(0.0, (s, c) => s + c.amount);
    for (final l in _lines) {
      final share = total > 0 ? _lineValueForApportion(l) / total : (1 / _lines.length);
      l.chargeAmount = chargesTotal * share;
    }
  }

  /// Mandatory allocation whenever baseQty > 0 — same reasoning as Material
  /// Issue/Purchase Return: leaving it unallocated would silently fall
  /// through into the plain aggregate movement, bypassing the strict check.
  String? _batchSerialError(_TransferLineRow row) {
    if (row.baseQty <= 0) return null;
    if (row.isBatchTracked) {
      if (row.batchCandidates.isEmpty) return 'No batches currently in stock for "${row.productDisplay}".';
      if ((row.batchQtySum - row.baseQty).abs() > 0.0001) {
        return 'Batch quantities for "${row.productDisplay}" total ${row.batchQtySum.toStringAsFixed(2)} but the transfer quantity is ${row.baseQty.toStringAsFixed(2)}.';
      }
    } else if (row.isSerialTracked) {
      if (row.serialCandidates.isEmpty) return 'No serial numbers currently in stock for "${row.productDisplay}".';
      if (row.selectedSerialCount != row.baseQty.round() || (row.baseQty - row.baseQty.roundToDouble()).abs() > 0.0001) {
        return 'Serial numbers selected for "${row.productDisplay}" (${row.selectedSerialCount}) must match the transfer quantity (${row.baseQty.toStringAsFixed(2)}).';
      }
    }
    return null;
  }

  String? _qtyError(_TransferLineRow row) {
    if (row.baseQty < 0) return 'Transfer qty for "${row.productDisplay}" cannot be negative.';
    if (_mode == 'AGAINST_REQUEST' && row.baseQty > row.requestRemainingQty + 0.0001) {
      return 'Transfer qty for "${row.productDisplay}" (${row.baseQty.toStringAsFixed(2)}) cannot exceed the request\'s remaining qty (${row.requestRemainingQty.toStringAsFixed(2)}).';
    }
    return null;
  }

  Future<bool> _saveDraft() async {
    if (_busy) return false;
    final badNumber = QuantityText.problem([
      for (final l in _lines) ...[
        ('Pack quantity', l.productDisplay, l.qtyPackCtrl.text),
        ('Loose quantity', l.productDisplay, l.qtyLooseCtrl.text),
        ('Sales price', l.productDisplay, l.salesPriceCtrl.text),
        for (final b in l.batchCandidates) ('Batch ${b.batchNo} quantity', l.productDisplay, b.qtyCtrl.text),
      ],
      for (final c in _charges) ('Amount', c.chargeName, c.amountCtrl.text),
    ]);
    if (badNumber != null) { _showSnack(badNumber, color: AppColors.negative); return false; }
    if (Responsive.isMobile(context) && !_canSubmitPhone()) return false;
    if (_fromLocationId == null || _toLocationId == null) { _showSnack('Select both From Location and To Location.', color: AppColors.negative); return false; }
    if (_fromLocationId == _toLocationId) { _showSnack('From Location and To Location cannot be the same.', color: AppColors.negative); return false; }
    final transferLines = _lines.where((l) => l.baseQty > 0).toList();
    if (transferLines.isEmpty) { _showSnack('Add at least one line with a transfer quantity.', color: AppColors.negative); return false; }
    for (final l in _lines) {
      final qtyErr = _qtyError(l);
      if (qtyErr != null) { _showSnack(qtyErr, color: AppColors.negative); return false; }
      final err = _batchSerialError(l);
      if (err != null) { _showSnack(err, color: AppColors.negative); return false; }
    }
    final stockErr = _batchStockError();
    if (stockErr != null) { _showSnack(stockErr, color: AppColors.negative); return false; }
    for (final c in _charges) {
      if (c.glAccountId == null) { _showSnack('Charge "${c.chargeName}" has no GL account configured.', color: AppColors.negative); return false; }
    }

    setState(() { _saving = true; _actionError = null; });
    final session = ref.read(sessionProvider)!;
    try {
      final batches = <Map<String, dynamic>>[];
      final serials = <Map<String, dynamic>>[];
      for (var i = 0; i < transferLines.length; i++) {
        final l = transferLines[i];
        final lineSerial = i + 1;
        if (l.isBatchTracked) {
          for (final b in l.batchCandidates.where((b) => b.allocatedQty > 0)) {
            batches.add({'line_serial': lineSerial, 'batch_no': b.batchNo, 'expiry_date': b.expiryDate, 'manufacturing_date': b.manufacturingDate, 'qty_pack': b.allocatedQty, 'qty_loose': 0, 'base_qty': b.allocatedQty});
          }
        } else if (l.isSerialTracked) {
          for (final s in l.serialCandidates.where((s) => s.selected)) {
            serials.add({'line_serial': lineSerial, 'serial_no': s.serialNo});
          }
        }
      }

      var chargeSerial = 1;
      final charges = _charges.map((c) => {
        'serial_no': chargeSerial++,
        'charge_id': c.chargeId, 'charge_name': c.chargeName, 'nature': c.nature, 'gl_account_id': c.glAccountId,
        'amount_or_percent': 'AMOUNT', 'percent': null, 'amount': c.amount,
      }).toList();

      final header = {
        'client_id':          session.clientId,
        'company_id':         session.companyId,
        'from_location_id':   _fromLocationId,
        'to_location_id':     _toLocationId,
        'transfer_no':        _transferNo,
        'transfer_date':      _fmtDate(_transferDate),
        'against_request':    _mode == 'AGAINST_REQUEST',
        'source_request_no':  _sourceRequestNo,
        'source_request_date': _sourceRequestDate,
        'remarks':            _remarksCtrl.text.trim(),
      };
      final lines = transferLines.asMap().entries.map((e) => {
        'serial_no':                    e.key + 1,
        'source_request_no':            _mode == 'AGAINST_REQUEST' ? _sourceRequestNo : null,
        'source_request_date':          _mode == 'AGAINST_REQUEST' ? _sourceRequestDate : null,
        'source_request_line_serial':   _mode == 'AGAINST_REQUEST' ? int.tryParse(e.value.sourceRequestLineSerial ?? '') : null,
        'product_id':                   e.value.productId,
        'uom_id':                       e.value.uomId,
        'uom_conversion_factor':        e.value.uomConversionFactor,
        'qty_pack':                     e.value.qtyPack,
        'qty_loose':                    e.value.qtyLoose,
        'base_qty':                     e.value.baseQty,
        'sales_price':                  _isLikelyInterEntity ? e.value.salesPrice : null,
        'charge_amount':                e.value.chargeAmount,
        'barcode':                      e.value.matchedBarcode ?? '',
        'remarks':                      e.value.remarksCtrl.text.trim(),
      }).toList();

      if (session.offlineMode) {
        final repository = _ds;
        final localId = await ref.read(syncEngineProvider).queueDraft(
          documentType: 'STOCK_TRANSFER',
          numberField: 'transfer_no',
          endpoint: '/rpc/fn_save_stock_transfer',
          payload: {'p_header': header, 'p_lines': lines, 'p_batches': batches, 'p_serials': serials, 'p_charges': charges, 'p_user_id': session.userId},
          cache: (id) => repository.cacheTransferLocally(
            effectiveTransferNo: id, header: header, lines: lines, batches: batches, serials: serials, charges: charges,
          ),
        );
        if (mounted) {
          setState(() { _transferNo = localId; _saving = false; _dirty = false; });
          _showSnack('Saved offline — will sync when online.', color: AppColors.secondary);
          return true;
        }
      } else {
        final repository = _ds;
        final transferNo = await repository.save(header: header, lines: lines, batches: batches, serials: serials, charges: charges, userId: session.userId);
        unawaited(repository.cacheTransferLocally(effectiveTransferNo: transferNo, header: header, lines: lines, batches: batches, serials: serials, charges: charges));
        if (mounted) {
          setState(() { _transferNo = transferNo; _saving = false; _dirty = false; });
          _showSnack('Stock Transfer $transferNo saved.', color: AppColors.positive);
        }
      }
      return true;
    } on DioException catch (e) {
      if (mounted) setState(() { _saving = false; _actionError = _serverError(e); });
      return false;
    } catch (e) {
      if (mounted) setState(() { _saving = false; _actionError = ErrorPresenter.format(e, action: 'save this transfer'); });
      return false;
    }
  }

  /// A transfer cannot send more from a batch than it holds now.
  String? _batchStockError() => BatchStock.overAllocated([
        for (final l in _lines.where((l) => l.isBatchTracked))
          for (final b in l.batchCandidates)
            (l.productId ?? '', b.batchNo, 'batch ${b.batchNo} of "${l.productDisplay}"', b.allocatedQty, b.availableBalance),
      ]);

  Future<void> _approveTransfer() async {
    if (_transferNo == null || !canApprove || _busy || _status != 'DRAFT' ||
        ref.read(sessionProvider)?.offlineMode != false) {
      return;
    }
    if (_transferDate.isAfter(DateTime.now())) {
      _showSnack('Transfer date cannot be in the future.', color: AppColors.negative);
      return;
    }
    // Approving a saved draft never passes through Save, so known problems
    // are checked here before anything is confirmed.
    final problem = _lines.map((l) => _qtyError(l) ?? _batchSerialError(l)).nonNulls.firstOrNull ??
        _batchStockError();
    if (problem != null) { _showSnack(problem, color: AppColors.negative); return; }

    final confirmation = Responsive.isMobile(context)
        ? _confirmApproval()
        : showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Approve Stock Transfer'),
        content: const Text('Once approved, stock will leave the From Location immediately and the appropriate journal entries will be posted to Finance. This transfer can no longer be edited. Continue?'),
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
    final confirmed = await confirmation;
    if (!mounted || confirmed != true || !canApprove || _status != 'DRAFT' ||
        ref.read(sessionProvider)?.offlineMode != false || _busy) {
      return;
    }

    final session = ref.read(sessionProvider)!;
    setState(() { _approving = true; _actionError = null; });
    try {
      await _ds.approve(
        clientId: session.clientId, companyId: session.companyId,
        transferNo: _transferNo!, transferDate: _fmtDate(_transferDate), approvedBy: session.userId,
      );
      if (mounted) {
        setState(() => _status = 'APPROVED');
        _showSnack('Stock Transfer $_transferNo approved.', color: AppColors.positive);
        await _init();
      }
    } on DioException catch (e) {
      if (mounted) setState(() { _actionError = _serverError(e); });
    } catch (e) {
      if (mounted) setState(() { _actionError = ErrorPresenter.format(e, action: 'approve this transfer'); });
    } finally {
      if (mounted) setState(() => _approving = false);
    }
  }

  String _serverError(DioException e) {
    final data = e.response?.data;
    if (data is Map && data['message'] is String) return data['message'] as String;
    return e.message ?? e.toString();
  }

  String _locationLabel(String? id) =>
      _locations.where((l) => l['id'] == id).firstOrNull?['location_name'] as String? ?? '';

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
      'transfer_no':        _transferNo ?? '',
      'transfer_date':      _displayDate(_transferDate),
      'status':             _status,
      'from_location_name': _locationLabel(_fromLocationId),
      'to_location_name':   _locationLabel(_toLocationId),
      'mode_label':         _mode == 'AGAINST_REQUEST' ? 'Against Request' : 'Direct',
      'remarks':            _remarksCtrl.text,
    },
    'lines': _lines.where((l) => l.baseQty > 0).map((l) => {
      'product_name': l.productDisplay.contains('] ') ? l.productDisplay.split('] ').last : l.productDisplay,
      'base_qty':     l.baseQty,
      'unit_value':   _isLikelyInterEntity ? l.salesPrice : l.costPriceHint.toDouble(),
      'charge_amount': l.chargeAmount,
    }).toList(),
    'charges': _charges.map((c) => {
      'charge_name': c.chargeName,
      'amount':      c.nature == 'DEDUCT' ? -c.amount : c.amount,
    }).toList(),
    'totals': {
      'charges_amount': _chargesTotal,
    },
    'signatures': {
      'prepared_by': _preparedByName,
      'authorised_by': _authorisedByName,
    },
  };

  Future<void> _printTransfer() async {
    if (_transferNo == null) return;
    setState(() => _printing = true);
    try {
      final company  = await ref.read(companyDetailsProvider.future) ?? <String, dynamic>{};
      final template = await ref.read(printTemplateProvider('STOCK_TRANSFER').future);
      final document = _buildPrintDocument(company);
      final session = ref.read(sessionProvider);
      await PrintEngine.printDocument(
        template: template,
        document: document,
        filename: '$_transferNo.pdf',
        printedByName: session?.fullName,
        printedOn: DateTime.now(),
      );
    } catch (e, st) {
      AppLogger.error('StockTransferPrint', e, st);
      if (mounted) _showSnack(ErrorPresenter.format(e, action: 'print this stock transfer'), color: AppColors.negative);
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
      color: green,
      onPressed: _printing || _busy ? null : _printTransfer,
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
    if (color == AppColors.negative && Responsive.isMobile(context)) {
      unawaited(_problem(msg));
      return;
    }
    final phone = Responsive.isMobile(context);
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

    // Title/subtitle/badge/Print live in the shared TopBar via
    // ScreenHeaderMixin (see CLAUDE.md's "Screen header" pattern) — only the
    // multi-button Save/Approve row stays here as body content.
    refreshScreenHeader();

    if (isMobile) {
      return _TransferPhone(page: this, save: canSave,
        approve: showApprove, loose: showLooseQty, barcode: showBarcode);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (isOffline) const OfflineBanner(),
        const Divider(height: 20),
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
                    if (_mode == 'AGAINST_REQUEST' && !_requestLocked) ...[
                      _buildRequestPickerCard(locked),
                      const SizedBox(height: 16),
                    ],
                    _buildLinesCard(locked, showLooseQty, showBarcode, isMobile),
                    const SizedBox(height: 16),
                    _buildChargesCard(locked, isMobile),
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
    final modeLocked = locked || _lines.isNotEmpty;
    // Date locks once the document has a real number too, not just once
    // approved — a saved DRAFT's date should not be silently changeable
    // after the fact (real bug reported live).
    final dateLocked = locked || _transferNo != null;

    final modeField = SakalFieldCard(
      label: 'Mode', editable: !modeLocked,
      child: DropdownButtonFormField<String>(
        decoration: bare, isExpanded: true, isDense: true, itemHeight: null, style: style,
        initialValue: _mode,
        items: const [
          DropdownMenuItem(value: 'DIRECT', child: Text('Direct')),
          DropdownMenuItem(value: 'AGAINST_REQUEST', child: Text('Against Request')),
        ],
        onChanged: modeLocked ? null : (v) => _onModeChanged(v!),
      ),
    );
    final fromField = SakalFieldCard(
      label: 'From Location', required: true, editable: !modeLocked,
      child: DropdownButtonFormField<String>(
        decoration: bare, isExpanded: true, isDense: true, itemHeight: null, style: style,
        initialValue: _fromLocationId,
        // Plus the document's own From location, so a receiving shop can open
        // an incoming transfer without the dropdown losing its selected value.
        items: [
          ..._fromLocations,
          ..._locations.where((l) => l['id'] == _fromLocationId && !_fromLocations.any((a) => a['id'] == _fromLocationId)),
        ].map((l) => DropdownMenuItem(value: l['id'] as String,
            child: Text(l['location_name'] as String, overflow: TextOverflow.ellipsis))).toList(),
        onChanged: modeLocked ? null : (v) => _onFromLocationChanged(v),
      ),
    );
    final toField = SakalFieldCard(
      label: 'To Location', required: true, editable: !(locked || _requestLocked),
      child: DropdownButtonFormField<String>(
        decoration: bare, isExpanded: true, isDense: true, itemHeight: null, style: style,
        initialValue: _toLocationId,
        items: _locations.map((l) => DropdownMenuItem(value: l['id'] as String,
            child: Text(l['location_name'] as String, overflow: TextOverflow.ellipsis))).toList(),
        onChanged: (locked || _requestLocked) ? null : (v) => setState(() => _toLocationId = v),
      ),
    );
    final transferNoField = SakalFieldCard.readOnly(label: 'Transfer No', value: _transferNo ?? '(auto on save)');
    final transferDateField = SakalFieldCard(
      label: 'Transfer Date', required: true, editable: !locked,
      child: InkWell(
        onTap: dateLocked ? null : () => _pickDate(_transferDate, (d) => setState(() => _transferDate = d)),
        child: Row(children: [
          Expanded(child: Text(_displayDate(_transferDate), style: style)),
          Icon(Icons.calendar_today_outlined, size: 15, color: locked ? AppColors.textDisabled : AppColors.primary),
        ]),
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
          SakalFieldRow(isMobile: isMobile, children: [modeField, fromField, toField]),
          const SizedBox(height: 12),
          SakalFieldRow(isMobile: isMobile, spans: const [3, 3, 6], children: [transferNoField, transferDateField, remarksField]),
        ]),
      ),
    );
  }

  Widget _buildRequestPickerCard(bool locked) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: const BorderSide(color: AppColors.border)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Fulfillable Stock Transfer Requests', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
          const SizedBox(height: 4),
          const Text('Approved or partially-transferred requests at this From Location.', style: TextStyle(fontSize: 11, color: AppColors.textSecondary)),
          const SizedBox(height: 12),
          if (_fromLocationId == null)
            const Text('Select a From Location first.', style: TextStyle(fontSize: 12, color: AppColors.textSecondary))
          else if (_loadingRequests)
            const Padding(padding: EdgeInsets.symmetric(vertical: 16), child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
          else if (_fulfillableRequests.isEmpty)
            const Text('No fulfillable requests at this location.', style: TextStyle(fontSize: 12, color: AppColors.textSecondary))
          else
            RadioGroup<String>(
              groupValue: _sourceRequestNo,
              onChanged: (v) {
                if (locked) return;
                final r = _fulfillableRequests.where((x) => x['request_no'] == v).firstOrNull;
                if (r != null) _selectRequest(r);
              },
              child: Column(children: _fulfillableRequests.map((r) {
                final to = r['to_location'] as Map<String, dynamic>?;
                return RadioListTile<String>(
                  dense: true, contentPadding: EdgeInsets.zero,
                  value: r['request_no'] as String,
                  title: Text(r['request_no'] as String, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                  subtitle: Text('${r['request_date']} · To ${to?['location_name'] ?? '—'} · ${r['status']}', style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
                );
              }).toList()),
            ),
        ]),
      ),
    );
  }

  Widget _buildLinesCard(bool locked, bool showLooseQty, bool showBarcode, bool isMobile) {
    // Per-row-optional columns (Cost / + Charges) only show when at least
    // one line actually populates them — computed once here, then rendered
    // as a blank placeholder cell (not omitted) on rows that don't apply,
    // so columns stay aligned. See "Line-items grid" pattern in CLAUDE.md.
    final showCostColumn   = _lines.any((l) => l.costPriceHint > 0);
    final showChargeColumn = _lines.any((l) => l.chargeAmount > 0);
    final lineWidgets = _lines.map((row) => _buildLineCard(row, locked, showLooseQty, showBarcode, isMobile, showCostColumn, showChargeColumn)).toList();
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: const BorderSide(color: AppColors.border)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Expanded(child: Text('Transfer Lines', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textPrimary))),
            if (_mode == 'DIRECT' && !locked) TextButton.icon(onPressed: _addDirectLine, icon: const Icon(Icons.add, size: 16), label: const Text('Add Line')),
          ]),
          const SizedBox(height: 8),
          if (_lines.isEmpty)
            Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(
                _mode == 'AGAINST_REQUEST' ? 'No lines yet — pick a request above.' : 'No lines yet — add a product.',
                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)))
          else if (isMobile)
            ...lineWidgets
          else
            SakalScrollableTable(
              header: _buildLinesHeader(showLooseQty, showBarcode, showCostColumn, showChargeColumn),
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
  Widget _buildLinesHeader(bool showLooseQty, bool showBarcode, bool showCostColumn, bool showChargeColumn) {
    return SakalTableHeaderBar(cells: [
      SizedBox(width: 240, child: SakalTableHeaderBar.label('Product')),
      if (_mode == 'DIRECT' && showBarcode) ...[const SizedBox(width: 8), SizedBox(width: 140, child: SakalTableHeaderBar.label('Scan'))],
      if (_mode == 'AGAINST_REQUEST') ...[const SizedBox(width: 8), SizedBox(width: 130, child: SakalTableHeaderBar.label('Remaining'))],
      const SizedBox(width: 8),
      SizedBox(width: 70, child: SakalTableHeaderBar.label('Unit')),
      const SizedBox(width: 8),
      SizedBox(width: 100, child: SakalTableHeaderBar.label(showLooseQty ? 'Qty Pack' : 'Quantity')),
      if (showLooseQty) ...[const SizedBox(width: 8), SizedBox(width: 100, child: SakalTableHeaderBar.label('Qty Loose'))],
      if (_isLikelyInterEntity) ...[const SizedBox(width: 8), SizedBox(width: 100, child: SakalTableHeaderBar.label('Sales Price'))],
      const SizedBox(width: 8),
      SizedBox(width: 160, child: SakalTableHeaderBar.label('Remarks')),
      if (showCostColumn) ...[const SizedBox(width: 8), SizedBox(width: 100, child: SakalTableHeaderBar.label('Cost'))],
      if (showChargeColumn) ...[const SizedBox(width: 8), SizedBox(width: 110, child: SakalTableHeaderBar.label('+ Charges'))],
      const SizedBox(width: 40), // reserves the delete-icon column's width
    ]);
  }

  Widget _buildLineCard(_TransferLineRow row, bool locked, bool showLooseQty, bool showBarcode, bool isMobile, bool showCostColumn, bool showChargeColumn) {
    final isCompact = ref.watch(isCompactDensityProvider);
    const bare  = SakalFieldCard.bareDecoration;
    final style = SakalFieldCard.valueTextStyle(isCompact);
    final numberFormat = ref.watch(sessionProvider)?.numberFormat ?? 'INTERNATIONAL';

    final productField = _mode == 'DIRECT'
        ? SakalFieldCard(
            label: 'Product', required: true, editable: !locked,
            showLabel: isMobile,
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
          )
        : SakalFieldCard.readOnly(label: 'Product', value: row.productDisplay.isEmpty ? '—' : row.productDisplay, showLabel: isMobile);
    final remainingField = SakalFieldCard.readOnly(
      label: 'Remaining',
      value: '${row.requestRemainingQty.toStringAsFixed(2)}${row.uomLabel != null ? ' ${row.uomLabel}' : ''}',
      showLabel: isMobile,
    );
    final barcodeField = SakalFieldCard(
      label: 'Scan/Enter Barcode', editable: !locked,
      showLabel: isMobile,
      child: TextFormField(
        controller: row.barcodeCtrl, focusNode: row.barcodeFocusNode, enabled: !locked, decoration: bare, style: style,
        onFieldSubmitted: row.barcodeScan!.handleFieldSubmitted,
      ),
    );
    final unitField = SakalFieldCard.readOnly(label: 'Unit', value: row.uomLabel ?? '—', showLabel: isMobile);
    final qtyPackField = SakalFieldCard(
      label: showLooseQty ? 'Qty Pack' : 'Quantity', editable: !locked,
      showLabel: isMobile,
      child: TextFormField(
        controller: row.qtyPackCtrl, enabled: !locked,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: bare, style: style,
        onChanged: (_) { setState(() {}); unawaited(_refreshCostPrices()); },
      ),
    );
    final qtyLooseField = SakalFieldCard(
      label: 'Qty Loose', editable: !locked,
      showLabel: isMobile,
      child: TextFormField(
        controller: row.qtyLooseCtrl, enabled: !locked,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: bare, style: style,
        onChanged: (_) { setState(() {}); unawaited(_refreshCostPrices()); },
      ),
    );
    final salesPriceField = SakalFieldCard(
      label: 'Sales Price', editable: !locked,
      showLabel: isMobile,
      child: TextFormField(
        controller: row.salesPriceCtrl, enabled: !locked,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: bare, style: style,
        onChanged: (_) => setState(_recalculateChargeApportionment),
      ),
    );
    final remarksField = SakalFieldCard(
      label: 'Remarks', editable: !locked,
      showLabel: isMobile,
      child: TextFormField(controller: row.remarksCtrl, enabled: !locked, decoration: bare, style: style),
    );

    final costField   = SakalFieldCard.readOnly(label: 'Cost', value: AppNumberFormat.amount(row.costPriceHint.toDouble(), numberFormat), numeric: true, showLabel: isMobile);
    final chargeField = SakalFieldCard.readOnly(label: '+ Charges', value: AppNumberFormat.amount(row.chargeAmount, numberFormat), numeric: true, showLabel: isMobile);
    final batchSerialBody = (row.isBatchTracked || row.isSerialTracked) ? _buildBatchSerialEditor(row, locked) : null;

    // Desktop — a continuous row under _buildLinesHeader's dark bar, same
    // left-to-right column order/widths as that header (see the "Line-items
    // grid" mandatory pattern in CLAUDE.md). showCostColumn/showChargeColumn
    // are screen-wide (any row has a value) — a row without one still gets a
    // blank placeholder cell so columns stay aligned.
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.border))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 240, child: productField),
          if (_mode == 'DIRECT' && showBarcode) ...[const SizedBox(width: 8), SizedBox(width: 140, child: barcodeField)],
          if (_mode == 'AGAINST_REQUEST') ...[const SizedBox(width: 8), SizedBox(width: 130, child: remainingField)],
          const SizedBox(width: 8),
          SizedBox(width: 70, child: unitField),
          const SizedBox(width: 8),
          SizedBox(width: 100, child: qtyPackField),
          if (showLooseQty) ...[const SizedBox(width: 8), SizedBox(width: 100, child: qtyLooseField)],
          if (_isLikelyInterEntity) ...[const SizedBox(width: 8), SizedBox(width: 100, child: salesPriceField)],
          const SizedBox(width: 8),
          SizedBox(width: 160, child: remarksField),
          if (showCostColumn) ...[
            const SizedBox(width: 8),
            SizedBox(width: 100, child: row.costPriceHint > 0 ? costField : const SizedBox.shrink()),
          ],
          if (showChargeColumn) ...[
            const SizedBox(width: 8),
            SizedBox(width: 110, child: row.chargeAmount > 0 ? chargeField : const SizedBox.shrink()),
          ],
          SizedBox(
            width: 40,
            child: (_mode == 'DIRECT' && !locked) ? IconButton(icon: const Icon(Icons.close, size: 18), onPressed: () => _removeLine(row), tooltip: 'Remove line') : null,
          ),
        ]),
        if (batchSerialBody != null) Padding(padding: const EdgeInsets.only(top: 8), child: batchSerialBody),
      ]),
    );
  }

  Widget _buildBatchSerialEditor(_TransferLineRow row, bool locked) {
    final isCompact = ref.watch(isCompactDensityProvider);
    final style = SakalFieldCard.valueTextStyle(isCompact);
    final isBatch = row.isBatchTracked;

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
              style: style,
              onChanged: (_) => setState(() {}),
            ),
          )).toList();
      return Wrap(spacing: 10, runSpacing: 10, children: fields.map((f) => SizedBox(width: 220, child: f)).toList());
    }

    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: AppColors.background, borderRadius: BorderRadius.circular(6), border: Border.all(color: AppColors.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text(isBatch ? 'Select Batches to Transfer' : 'Select Serial Numbers to Transfer',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
          const SizedBox(width: 10),
          Text(isBatch ? '${row.batchQtySum.toStringAsFixed(2)} / ${row.baseQty.toStringAsFixed(2)}' : '${row.selectedSerialCount} / ${row.baseQty.toStringAsFixed(0)}',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600,
                  color: (isBatch ? (row.batchQtySum - row.baseQty).abs() < 0.0001 : row.selectedSerialCount == row.baseQty.round()) ? AppColors.positive : AppColors.negative)),
        ]),
        const SizedBox(height: 8),
        if (isBatch && row.batchCandidates.isEmpty)
          const Text('No batches currently in stock.', style: TextStyle(fontSize: 11, color: AppColors.negative))
        else if (!isBatch && row.serialCandidates.isEmpty)
          const Text('No serial numbers currently in stock.', style: TextStyle(fontSize: 11, color: AppColors.negative))
        else if (isBatch)
          batchFields()
        else
          Wrap(spacing: 8, runSpacing: 8, children: row.serialCandidates.map((s) => FilterChip(
                label: Text(s.serialNo, style: const TextStyle(fontSize: 12)),
                selected: s.selected,
                onSelected: locked ? null : (v) => setState(() => s.selected = v),
              )).toList()),
      ]),
    );
  }

  Widget _buildChargesCard(bool locked, bool isMobile) {
    final isCompact = ref.watch(isCompactDensityProvider);
    const bare  = SakalFieldCard.bareDecoration;
    final style = SakalFieldCard.valueTextStyle(isCompact);
    final numberFormat = ref.watch(sessionProvider)?.numberFormat ?? 'INTERNATIONAL';
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: const BorderSide(color: AppColors.border)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Expanded(child: Text('Additional Charges', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textPrimary))),
            if (!locked && _additionalCharges.isNotEmpty) TextButton.icon(onPressed: _addCharge, icon: const Icon(Icons.add, size: 16), label: const Text('Add Charge')),
          ]),
          const SizedBox(height: 4),
          Text(_isLikelyInterEntity ? 'Deferred to Stock Receipt — posted once the receiving group records the purchase.' : 'Posted immediately with this transfer\'s journal entry.',
              style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
          const SizedBox(height: 12),
          if (_charges.isEmpty)
            const Text('No additional charges (freight, loading, handling…).', style: TextStyle(fontSize: 12, color: AppColors.textSecondary))
          else
            ..._charges.map((row) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: SakalFieldRow(isMobile: isMobile, spans: const [6, 3, 3], children: [
                    SakalFieldCard(
                      label: 'Charge Type', editable: !locked,
                      child: DropdownButtonFormField<String>(
                        decoration: bare, isExpanded: true, isDense: true, itemHeight: null, style: style,
                        initialValue: row.chargeId,
                        items: _additionalCharges.map((c) => DropdownMenuItem(value: c['id'] as String,
                            child: Text(c['charge_name'] as String, overflow: TextOverflow.ellipsis))).toList(),
                        onChanged: locked ? null : (v) {
                          final c = _additionalCharges.where((x) => x['id'] == v).firstOrNull;
                          if (c == null) return;
                          setState(() {
                            row.chargeId = c['id'] as String;
                            row.chargeName = c['charge_name'] as String;
                            row.nature = c['nature'] as String? ?? 'ADD';
                            row.glAccountId = c['default_gl_account_id'] as String?;
                          });
                        },
                      ),
                    ),
                    SakalFieldCard.readOnly(label: 'Nature', value: row.nature),
                    SakalFieldCard(
                      label: 'Amount', editable: !locked,
                      child: TextFormField(
                        controller: row.amountCtrl, enabled: !locked,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: bare, style: style,
                        onChanged: (_) => setState(_recalculateChargeApportionment),
                      ),
                    ),
                  ]),
                ),
                if (!locked) Padding(
                  padding: const EdgeInsets.only(left: 8, top: 4),
                  child: IconButton(icon: const Icon(Icons.delete_outline, size: 18, color: AppColors.negative), onPressed: () => _removeCharge(row)),
                ),
              ]),
            )),
          if (_charges.isNotEmpty) ...[
            const Divider(height: 20),
            Align(alignment: Alignment.centerRight, child: Text('Total Charges: ${AppNumberFormat.amount(_chargesTotal, numberFormat)}',
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.textPrimary))),
          ],
        ]),
      ),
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
            final voucherType = v['voucher_type_code'] as String? ?? '';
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
                    child: Text(voucherType, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.primary)),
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
