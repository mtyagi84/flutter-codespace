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
import '../../../../core/utils/app_number_format.dart';
import '../../../../core/utils/quantity_text.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../core/utils/screen_permission_mixin.dart';
import '../../../../core/widgets/mobile_document_picker.dart';
import '../../../../core/widgets/mobile_document_widgets.dart';
import '../../../../core/widgets/offline_banner.dart';
import '../../../../core/widgets/pending_sync_badge.dart';
import '../../../../core/widgets/sakal_field_card.dart';
import '../../../../core/widgets/sakal_field_row.dart';
import '../../../../core/widgets/sakal_header_action_button.dart';
import '../../../../core/widgets/sakal_scrollable_table.dart';
import '../../../../core/widgets/sakal_table_header_bar.dart';
import '../../domain/repositories/stock_receipt_repository.dart';
import '../providers/stock_receipt_providers.dart';

part 'stock_receipt_phone.dart';

/// A batch the source transfer actually dispatched — the candidate list for
/// a batch-tracked receipt line. Unlike Material Issue (draws from whatever
/// is currently on hand), these specific units are in transit, not yet in
/// any location's own stock, so the only valid candidates are exactly what
/// was sent (fn_approve_stock_receipt's own model, see migration 074).
class _ReceiptBatchCandidate {
  final String batchNo;
  final String? expiryDate;
  final String? manufacturingDate;
  final num dispatchedQty;
  final TextEditingController qtyCtrl;
  _ReceiptBatchCandidate({required this.batchNo, this.expiryDate, this.manufacturingDate, required this.dispatchedQty})
      : qtyCtrl = TextEditingController(text: dispatchedQty.toStringAsFixed(2));
  double get allocatedQty => QuantityText.value(qtyCtrl.text);
  void dispose() => qtyCtrl.dispose();
}

class _ReceiptSerialCandidate {
  final String serialNo;
  bool selected;
  _ReceiptSerialCandidate({required this.serialNo, this.selected = true});
}

class _ReceiptLineRow {
  final int    sourceTransferLineSerial;
  final String productId;
  final String productDisplay;
  final String? uomId;
  final String? uomLabel;
  final double uomConversionFactor;
  final double dispatchedQty; // ceiling — the transfer line's own base_qty
  final String? barcode; // carried forward from the source transfer line, if any
  final String trackingType;
  final TextEditingController qtyPackCtrl;
  final TextEditingController qtyLooseCtrl;
  final TextEditingController remarksCtrl = TextEditingController();
  List<_ReceiptBatchCandidate>  batchCandidates  = [];
  List<_ReceiptSerialCandidate> serialCandidates = [];
  bool candidatesLoaded = false;
  bool candidatesFailed = false;
  int? savedLineSerial;

  _ReceiptLineRow({
    required this.sourceTransferLineSerial,
    required this.productId,
    required this.productDisplay,
    this.uomId,
    this.uomLabel,
    this.uomConversionFactor = 1,
    required this.dispatchedQty,
    this.barcode,
    this.trackingType = 'NONE',
    required this.filled,
  }) : qtyPackCtrl = TextEditingController(text: filled.packText),
       qtyLooseCtrl = TextEditingController(text: filled.looseText);

  /// The quantity filled in from the transfer or the saved draft — used
  /// exactly until the user edits either field.
  final PackSplit filled;
  bool get _untouched => filled.shows(qtyPackCtrl.text, qtyLooseCtrl.text);

  bool get isBatchTracked  => trackingType == 'BATCH' || trackingType == 'BATCH_WITH_EXPIRY';
  bool get isSerialTracked => trackingType == 'SERIAL';

  double get qtyPack  => _untouched ? filled.pack : QuantityText.value(qtyPackCtrl.text);
  double get qtyLoose => _untouched ? filled.loose : QuantityText.value(qtyLooseCtrl.text);
  double get receivedQty  => _untouched ? filled.base : qtyPack * uomConversionFactor + qtyLoose;
  double get shortfallQty => dispatchedQty - receivedQty;
  double get batchQtySum => batchCandidates.fold(0.0, (s, b) => s + b.allocatedQty);
  int    get selectedSerialCount => serialCandidates.where((s) => s.selected).length;

  void dispose() {
    qtyPackCtrl.dispose();
    qtyLooseCtrl.dispose();
    remarksCtrl.dispose();
    for (final b in batchCandidates) { b.dispose(); }
  }
}

class StockReceiptEntryScreen extends ConsumerStatefulWidget {
  final String? editReceiptNo;
  final String? editReceiptDate;
  const StockReceiptEntryScreen({super.key, this.editReceiptNo, this.editReceiptDate});

  @override
  ConsumerState<StockReceiptEntryScreen> createState() => _StockReceiptEntryScreenState();
}

class _StockReceiptEntryScreenState extends ConsumerState<StockReceiptEntryScreen>
    with ScreenPermissionMixin<StockReceiptEntryScreen>, ScreenHeaderMixin<StockReceiptEntryScreen> {
  @override String get screenName => RouteNames.stockReceipts;

  @override
  void refreshScreenHeader() {
    if (mounted && ModalRoute.of(context)?.isCurrent != false) super.refreshScreenHeader();
  }

  @override
  ScreenHeaderInfo buildScreenHeader() {
    final isOffline = ref.read(sessionProvider)?.offlineMode ?? false;
    final canSaveNow = _status == 'DRAFT' && (_isNew ? canAdd : canEdit);
    final canApproveNow = !isOffline && _status == 'DRAFT' && canApprove && !_isNew;
    final showDesktopActions = !Responsive.isMobile(context);
    return ScreenHeaderInfo(
      title: showDesktopActions
          ? (_receiptNo != null ? 'Stock Receipt · $_receiptNo' : 'New Stock Receipt')
          : (_receiptNo ?? 'New stock receipt'),
      subtitle: !showDesktopActions && !_isNew
          ? (_status == 'DRAFT' ? 'Stock receipt · Draft' : 'Stock receipt')
          : _status == 'APPROVED' ? null : (_receiptNo != null ? 'Draft' : 'Unsaved draft'),
      mobileBackgroundColor: pine,
      badgeText: _status == 'APPROVED' ? 'APPROVED' : null,
      badgeColor: _status == 'APPROVED' ? AppColors.positive : null,
      trailingBadge: _receiptNo != null ? PendingSyncBadge(documentType: 'STOCK_RECEIPT', documentId: _receiptNo!) : null,
      actions: showDesktopActions
          ? [
              if (canSaveNow) SakalHeaderActionButton(label: 'Save Draft', icon: Icons.save_outlined, kind: SakalActionKind.save, loading: _saving, onPressed: _saving ? null : () => _saveDraft()),
              if (canApproveNow) SakalHeaderActionButton(label: 'Approve', icon: Icons.check_circle_outline, kind: SakalActionKind.approve, loading: _approving, onPressed: _approving ? null : _approveReceipt),
              if (_receiptNo != null) SakalHeaderActionButton(label: 'Print', icon: Icons.print_outlined, kind: SakalActionKind.neutral, loading: _printing, onPressed: _printing ? null : _printReceipt),
            ]
          : const [],
    );
  }

  StockReceiptRepository get _ds => ref.read(stockReceiptRepositoryProvider);

  String?  _receiptNo;
  DateTime _receiptDate = DateTime.now();
  String   _status = 'DRAFT';
  String?  _sourceTransferNo;
  String?  _sourceTransferDate;
  String?  _fromLocationName;
  String?  _toLocationName;
  final _remarksCtrl = TextEditingController();

  List<Map<String, dynamic>> _receivableTransfers = [];
  bool _loadingTransfers = false;
  final List<_ReceiptLineRow> _lines = [];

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
  bool get _busy => _saving || _approving || _selecting;
  bool get _editable => _status == 'DRAFT' && (_isNew ? canAdd : canEdit);

  List<Map<String, dynamic>> _postedVouchers = [];
  final Map<String, List<Map<String, dynamic>>> _voucherLines = {};
  bool _loadingVoucherLines = false;

  bool get _isNew => _receiptNo == null;
  bool get _transferLocked => _sourceTransferNo != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  @override
  void dispose() {
    _remarksCtrl.dispose();
    for (final l in _lines) { l.dispose(); }
    super.dispose();
  }

  Future<void> _init() async {
    final session = ref.read(sessionProvider)!;
    setState(() { _loading = true; _error = null; });
    try {
      for (final l in _lines) { l.dispose(); }
      _lines.clear();
      _users = await _ds.getUsersForAutocomplete(clientId: session.clientId, companyId: session.companyId);
      if (!mounted) return;
      final phone = Responsive.isMobile(context);
      final existing = widget.editReceiptNo ?? _receiptNo;
      if (existing != null) {
        final header = await _ds.getHeader(
          clientId: session.clientId, companyId: session.companyId,
          receiptNo: existing, receiptDate: widget.editReceiptDate ?? (_receiptNo == null ? null : _fmtDate(_receiptDate)),
        );
        if (!mounted) return;
        if (phone && header == null) throw StateError('Receipt unavailable');
        if (header != null) {
          _receiptNo          = header['receipt_no'] as String;
          _receiptDate         = DateTime.parse(header['receipt_date'] as String);
          _status               = header['status'] as String;
          _sourceTransferNo      = header['source_transfer_no'] as String?;
          _sourceTransferDate     = header['source_transfer_date'] as String?;
          final from = header['from_location'] as Map<String, dynamic>?;
          final to   = header['to_location'] as Map<String, dynamic>?;
          _fromLocationName = from?['location_name'] as String?;
          _toLocationName   = to?['location_name'] as String?;
          _remarksCtrl.text = header['remarks'] as String? ?? '';
          _preparedByName   = _resolveUserName(header['created_by'] as String?);
          _authorisedByName = _resolveUserName(header['approved_by'] as String?);

          // Fetch the transfer's own lines first — they're the source of
          // truth for each line's dispatched-qty ceiling.
          final transferLines = await _ds.getTransferLines(
            clientId: session.clientId, companyId: session.companyId,
            transferNo: _sourceTransferNo!, transferDate: _sourceTransferDate!,
          );
          final dispatchedQtyBySerial = { for (final tl in transferLines) tl['serial_no'] as int: (tl['base_qty'] as num? ?? 0).toDouble() };
          final barcodeBySerial = { for (final tl in transferLines) tl['serial_no'] as int: tl['barcode'] as String? };

          final savedLines = await _ds.getLines(
            clientId: session.clientId, companyId: session.companyId,
            receiptNo: _receiptNo!, receiptDate: _fmtDate(_receiptDate),
          );
          if (!mounted) return;
          final newRows = <_ReceiptLineRow>[];
          for (final sl in savedLines) {
            final product = sl['product'] as Map<String, dynamic>?;
            final uom     = sl['uom'] as Map<String, dynamic>?;
            final sourceSerial = sl['source_transfer_line_serial'] as int;
            final row = _ReceiptLineRow(
              sourceTransferLineSerial: sourceSerial,
              productId: sl['product_id'] as String,
              productDisplay: product != null ? '[${product['product_code']}] ${product['product_name']}' : '',
              uomId: sl['uom_id'] as String?,
              uomLabel: uom?['description'] as String?,
              uomConversionFactor: (sl['uom_conversion_factor'] as num? ?? 1).toDouble(),
              dispatchedQty: dispatchedQtyBySerial[sourceSerial] ?? 0,
              barcode: barcodeBySerial[sourceSerial],
              trackingType: product?['tracking_type'] as String? ?? 'NONE',
              filled: PackSplit.saved(
                base: (sl['received_base_qty'] as num?)?.toDouble() ??
                    (sl['received_qty_pack'] as num? ?? 0).toDouble() * (sl['uom_conversion_factor'] as num? ?? 1).toDouble() +
                        (sl['received_qty_loose'] as num? ?? 0).toDouble(),
                pack: (sl['received_qty_pack'] as num? ?? 0).toDouble(),
                loose: (sl['received_qty_loose'] as num? ?? 0).toDouble(),
              ),
            );
            row.remarksCtrl.text = sl['remarks'] as String? ?? '';
            row.savedLineSerial = (sl['serial_no'] as num?)?.toInt() ?? newRows.length + 1;
            _lines.add(row);
            newRows.add(row);
          }

          for (final row in newRows) {
            if (row.isBatchTracked || row.isSerialTracked) {
              unawaited(_loadExistingCandidates(row, row.savedLineSerial!));
            }
          }
        }
      } else {
        unawaited(_loadReceivableTransfers());
      }

      if (mounted) setState(() { _loading = false; _dirty = false; });
      if (mounted && _status == 'APPROVED') unawaited(_loadPostedVouchers());
    } catch (e, st) {
      AppLogger.error('StockReceiptInit', e, st);
      if (mounted) setState(() { _loading = false; _error = ErrorPresenter.format(e, action: 'load this stock receipt'); });
    }
  }

  Future<void> _loadReceivableTransfers() async {
    final session = ref.read(sessionProvider)!;
    setState(() => _loadingTransfers = true);
    try {
      final rows = await _ds.getReceivableTransfers(clientId: session.clientId, companyId: session.companyId);
      if (mounted) setState(() { _receivableTransfers = rows; _loadingTransfers = false; });
    } catch (e, st) {
      AppLogger.error('StockReceiptLoadReceivableTransfers', e, st);
      if (mounted) { setState(() => _loadingTransfers = false); _showSnack(ErrorPresenter.format(e, action: 'load receivable transfers'), color: AppColors.negative); }
    }
  }

  Future<void> _selectTransfer(Map<String, dynamic> transfer) async {
    final session = ref.read(sessionProvider)!;
    final transferNo   = transfer['transfer_no'] as String;
    final transferDate = transfer['transfer_date'] as String;
    try {
      final transferLines = await _ds.getTransferLines(
        clientId: session.clientId, companyId: session.companyId, transferNo: transferNo, transferDate: transferDate,
      );
      if (!mounted || !_editable) return;
      for (final l in _lines) { l.dispose(); }
      _lines.clear();
      final newRows = <_ReceiptLineRow>[];
      final from = transfer['from_location'] as Map<String, dynamic>?;
      final to   = transfer['to_location'] as Map<String, dynamic>?;
      setState(() {
        _sourceTransferNo   = transferNo;
        _sourceTransferDate = transferDate;
        _fromLocationName   = from?['location_name'] as String?;
        _toLocationName     = to?['location_name'] as String?;
        for (final tl in transferLines) {
          final product = tl['product'] as Map<String, dynamic>?;
          final uom     = tl['uom'] as Map<String, dynamic>?;
          final dispatched = (tl['base_qty'] as num? ?? 0).toDouble();
          final factor = (tl['uom_conversion_factor'] as num? ?? 1).toDouble();
          // Dispatched qty is in base units; split it into packs + loose,
          // keeping the exact base quantity (see PackSplit).
          final packOnly = session.qtyEntryMode == 'PACK_ONLY';
          final row = _ReceiptLineRow(
            sourceTransferLineSerial: tl['serial_no'] as int,
            productId: tl['product_id'] as String,
            productDisplay: product != null ? '[${product['product_code']}] ${product['product_name']}' : '',
            uomId: tl['uom_id'] as String?,
            uomLabel: uom?['description'] as String?,
            uomConversionFactor: (tl['uom_conversion_factor'] as num? ?? 1).toDouble(),
            dispatchedQty: (tl['base_qty'] as num? ?? 0).toDouble(),
            barcode: tl['barcode'] as String?,
            trackingType: product?['tracking_type'] as String? ?? 'NONE',
            // Default to fully received — user reduces to record a shortfall.
            filled: PackSplit.of(dispatched, factor, packOnly: packOnly),
          );
          _lines.add(row);
          newRows.add(row);
        }
      });
      for (final row in newRows) {
        if (row.isBatchTracked || row.isSerialTracked) unawaited(_loadCandidatesForNewLine(row));
      }
    } catch (e, st) {
      AppLogger.error('StockReceiptLoadTransferLines', e, st);
      if (mounted) _showSnack(ErrorPresenter.format(e, action: 'load transfer lines'), color: AppColors.negative);
    }
  }

  Future<void> _loadCandidatesForNewLine(_ReceiptLineRow row) async {
    final session = ref.read(sessionProvider)!;
    bool current() => mounted && _lines.contains(row);
    try {
      if (row.isBatchTracked) {
        final rows = await _ds.getDispatchedBatches(
          clientId: session.clientId, companyId: session.companyId,
          transferNo: _sourceTransferNo!, transferDate: _sourceTransferDate!, lineSerial: row.sourceTransferLineSerial,
        );
        final candidates = rows.map((b) => _ReceiptBatchCandidate(
          batchNo: b['batch_no'] as String, expiryDate: b['expiry_date'] as String?,
          manufacturingDate: b['manufacturing_date'] as String?, dispatchedQty: b['base_qty'] as num? ?? 0,
        )).toList();
        if (current()) setState(() { row.batchCandidates = candidates; row.candidatesLoaded = true; });
      } else if (row.isSerialTracked) {
        final rows = await _ds.getDispatchedSerials(
          clientId: session.clientId, companyId: session.companyId,
          transferNo: _sourceTransferNo!, transferDate: _sourceTransferDate!, lineSerial: row.sourceTransferLineSerial,
        );
        final candidates = rows.map((s) => _ReceiptSerialCandidate(serialNo: s['serial_no'] as String)).toList();
        if (current()) setState(() { row.serialCandidates = candidates; row.candidatesLoaded = true; });
      }
    } catch (e, st) {
      AppLogger.error('StockReceiptLoadCandidatesForNewLine', e, st);
      if (!current()) return;
      setState(() => row.candidatesFailed = true);
      _showSnack(ErrorPresenter.format(e, action: 'load batch/serial data for "${row.productDisplay}"'), color: AppColors.negative);
    }
  }

  Future<void> _loadExistingCandidates(_ReceiptLineRow row, int lineSerial) async {
    final session = ref.read(sessionProvider)!;
    bool current() => mounted && _lines.contains(row) && row.savedLineSerial == lineSerial;
    try {
      if (row.isBatchTracked) {
        final dispatched = await _ds.getDispatchedBatches(
          clientId: session.clientId, companyId: session.companyId,
          transferNo: _sourceTransferNo!, transferDate: _sourceTransferDate!, lineSerial: row.sourceTransferLineSerial,
        );
        final saved = await _ds.getReceiptLineBatches(
          clientId: session.clientId, companyId: session.companyId,
          receiptNo: _receiptNo!, receiptDate: _fmtDate(_receiptDate), lineSerial: lineSerial,
        );
        final savedMap = { for (final s in saved) s['batch_no'] as String: s['base_qty'] as num? ?? 0 };
        final candidates = dispatched.map((b) {
          final batchNo = b['batch_no'] as String;
          final c = _ReceiptBatchCandidate(batchNo: batchNo, expiryDate: b['expiry_date'] as String?, manufacturingDate: b['manufacturing_date'] as String?, dispatchedQty: b['base_qty'] as num? ?? 0);
          if (savedMap.containsKey(batchNo)) c.qtyCtrl.text = savedMap[batchNo].toString();
          return c;
        }).toList();
        if (current()) setState(() { row.batchCandidates = candidates; row.candidatesLoaded = true; });
      } else if (row.isSerialTracked) {
        final dispatched = await _ds.getDispatchedSerials(
          clientId: session.clientId, companyId: session.companyId,
          transferNo: _sourceTransferNo!, transferDate: _sourceTransferDate!, lineSerial: row.sourceTransferLineSerial,
        );
        final saved = await _ds.getReceiptLineSerials(
          clientId: session.clientId, companyId: session.companyId,
          receiptNo: _receiptNo!, receiptDate: _fmtDate(_receiptDate), lineSerial: lineSerial,
        );
        final savedSet = saved.map((s) => s['serial_no'] as String).toSet();
        final candidates = dispatched.map((s) => _ReceiptSerialCandidate(serialNo: s['serial_no'] as String, selected: savedSet.contains(s['serial_no']))).toList();
        if (current()) setState(() { row.serialCandidates = candidates; row.candidatesLoaded = true; });
      }
    } catch (e, st) {
      AppLogger.error('StockReceiptLoadExistingCandidates', e, st);
      if (!current()) return;
      setState(() => row.candidatesFailed = true);
      _showSnack(ErrorPresenter.format(e, action: 'load batch/serial data for "${row.productDisplay}"'), color: AppColors.negative);
    }
  }

  Future<void> _loadPostedVouchers() async {
    final session = ref.read(sessionProvider)!;
    setState(() => _loadingVoucherLines = true);
    try {
      final vouchers = await _ds.getPostedVouchers(clientId: session.clientId, companyId: session.companyId, receiptNo: _receiptNo!);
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

  /// Mandatory allocation whenever receivedQty > 0 — same reasoning as
  /// Material Issue/Purchase Return: leaving it unallocated would silently
  /// fall through into the plain aggregate movement, bypassing the strict
  /// per-batch/serial check.
  String? _batchSerialError(_ReceiptLineRow row) {
    if (row.receivedQty <= 0) return null;
    if (row.isBatchTracked) {
      if ((row.batchQtySum - row.receivedQty).abs() > 0.0001) {
        return 'Batch quantities for "${row.productDisplay}" total ${row.batchQtySum.toStringAsFixed(2)} but the received quantity is ${row.receivedQty.toStringAsFixed(2)}.';
      }
      for (final b in row.batchCandidates) {
        if (b.allocatedQty > b.dispatchedQty + 0.0001) {
          return 'Batch ${b.batchNo} for "${row.productDisplay}": received qty cannot exceed the dispatched qty (${b.dispatchedQty}).';
        }
      }
    } else if (row.isSerialTracked) {
      if (row.selectedSerialCount != row.receivedQty.round() || (row.receivedQty - row.receivedQty.roundToDouble()).abs() > 0.0001) {
        return 'Serial numbers selected for "${row.productDisplay}" (${row.selectedSerialCount}) must match the received quantity (${row.receivedQty.toStringAsFixed(2)}).';
      }
    }
    return null;
  }

  String? _qtyError(_ReceiptLineRow row) {
    if (row.receivedQty < 0) return 'Received qty for "${row.productDisplay}" cannot be negative.';
    if (row.receivedQty > row.dispatchedQty + 0.0001) {
      return 'Received qty for "${row.productDisplay}" (${row.receivedQty.toStringAsFixed(2)}) cannot exceed the dispatched qty (${row.dispatchedQty.toStringAsFixed(2)}).';
    }
    return null;
  }

  Future<bool> _saveDraft() async {
    if (_busy || !_editable) return false;
    if (_sourceTransferNo == null) { _showSnack('Select a Stock Transfer to receive.', color: AppColors.negative); return false; }
    if (_lines.isEmpty) { _showSnack('The selected transfer has no lines.', color: AppColors.negative); return false; }
    final badNumber = QuantityText.problem([
      for (final l in _lines) ...[
        ('Received pack', l.productDisplay, l.qtyPackCtrl.text),
        ('Received loose', l.productDisplay, l.qtyLooseCtrl.text),
        for (final b in l.batchCandidates) ('Batch ${b.batchNo} quantity', l.productDisplay, b.qtyCtrl.text),
      ],
    ]);
    if (badNumber != null) { _showSnack(badNumber, color: AppColors.negative); return false; }
    for (final l in _lines) {
      final qtyErr = _qtyError(l);
      if (qtyErr != null) { _showSnack(qtyErr, color: AppColors.negative); return false; }
      final err = _batchSerialError(l);
      if (err != null) { _showSnack(err, color: AppColors.negative); return false; }
    }

    setState(() { _saving = true; _actionError = null; });
    final session = ref.read(sessionProvider)!;
    try {
      final batches = <Map<String, dynamic>>[];
      final serials = <Map<String, dynamic>>[];
      for (var i = 0; i < _lines.length; i++) {
        final l = _lines[i];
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

      final header = {
        'client_id':            session.clientId,
        'company_id':           session.companyId,
        'receipt_no':           _receiptNo,
        'receipt_date':         _fmtDate(_receiptDate),
        'source_transfer_no':   _sourceTransferNo,
        'source_transfer_date': _sourceTransferDate,
        'remarks':              _remarksCtrl.text.trim(),
      };
      final lines = _lines.asMap().entries.map((e) => {
        'serial_no':                   e.key + 1,
        'source_transfer_line_serial': e.value.sourceTransferLineSerial,
        'product_id':                  e.value.productId,
        'uom_id':                      e.value.uomId,
        'uom_conversion_factor':       e.value.uomConversionFactor,
        'received_qty_pack':           e.value.qtyPack,
        'received_qty_loose':          e.value.qtyLoose,
        'received_base_qty':           e.value.receivedQty,
        'barcode':                     e.value.barcode ?? '',
        'remarks':                     e.value.remarksCtrl.text.trim(),
      }).toList();

      if (session.offlineMode) {
        final repository = _ds;
        // queueDraft re-uses the pending entry when a LOCAL draft is saved
        // again, instead of queueing a second copy.
        final localId = await ref.read(syncEngineProvider).queueDraft(
          documentType: 'STOCK_RECEIPT',
          numberField: 'receipt_no',
          endpoint: '/rpc/fn_save_stock_receipt',
          payload: {'p_header': header, 'p_lines': lines, 'p_batches': batches, 'p_serials': serials, 'p_user_id': session.userId},
          cache: (id) => repository.cacheReceiptLocally(effectiveReceiptNo: id, header: header, lines: lines, batches: batches, serials: serials),
        );
        if (mounted) {
          setState(() { _receiptNo = localId; _saving = false; _dirty = false; });
          _showSnack('Saved offline — will sync when online.', color: AppColors.secondary);
          return true;
        }
      } else {
        final repository = _ds;
        final receiptNo = await repository.save(header: header, lines: lines, batches: batches, serials: serials, userId: session.userId);
        unawaited(repository.cacheReceiptLocally(effectiveReceiptNo: receiptNo, header: header, lines: lines, batches: batches, serials: serials));
        if (mounted) {
          setState(() {
            _receiptNo = receiptNo; _saving = false; _dirty = false;
            for (var i = 0; i < _lines.length; i++) { _lines[i].savedLineSerial = i + 1; }
          });
          _showSnack('Stock Receipt $receiptNo saved.', color: AppColors.positive);
        }
      }
      return true;
    } on DioException catch (e, st) {
      AppLogger.error('StockReceiptSave', e, st);
      if (mounted) setState(() { _saving = false; _actionError = _serverError(e); });
      return false;
    } catch (e, st) {
      AppLogger.error('StockReceiptSave', e, st);
      if (mounted) setState(() { _saving = false; _actionError = ErrorPresenter.format(e, action: 'save this receipt'); });
      return false;
    }
  }

  Future<void> _approveReceipt() async {
    final phone = Responsive.isMobile(context);
    if (phone && (_receiptNo == null || !canApprove || _busy || _status != 'DRAFT' ||
        ref.read(sessionProvider)?.offlineMode != false)) {
      return;
    }
    if (_receiptNo == null) {
      final saved = await _saveDraft();
      if (!saved) return;
    }
    if (!mounted) return;
    if (_receiptDate.isAfter(DateTime.now())) {
      _showSnack('Receipt date cannot be in the future.', color: AppColors.negative);
      return;
    }

    final hasShortfall = _lines.any((l) => l.shortfallQty > 0.0001);
    // Plain if/else: the dialog's context is never used after an await.
    final bool? confirmed;
    if (phone) {
      confirmed = await _confirmApproval(hasShortfall);
    } else {
      confirmed = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('Approve Stock Receipt'),
          content: Text(hasShortfall
              ? 'Once approved, stock will be added to the To Location and the transfer will close. The shortfall on one or more lines will be written off to the Stock Transfer Loss account immediately and finally. This receipt can no longer be edited. Continue?'
              : 'Once approved, stock will be added to the To Location and the transfer will close. This receipt can no longer be edited. Continue?'),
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
    if (!mounted || confirmed != true || _status != 'DRAFT' || _busy) return;

    final session = ref.read(sessionProvider)!;
    setState(() { _approving = true; _actionError = null; });
    try {
      await _ds.approve(
        clientId: session.clientId, companyId: session.companyId,
        receiptNo: _receiptNo!, receiptDate: _fmtDate(_receiptDate), approvedBy: session.userId,
      );
      if (mounted) {
        setState(() => _status = 'APPROVED');
        _showSnack('Stock Receipt $_receiptNo approved.', color: AppColors.positive);
        await _init();
      }
    } on DioException catch (e, st) {
      AppLogger.error('StockReceiptApprove', e, st);
      if (mounted) setState(() { _actionError = _serverError(e); });
    } catch (e, st) {
      AppLogger.error('StockReceiptApprove', e, st);
      if (mounted) setState(() { _actionError = ErrorPresenter.format(e, action: 'approve this receipt'); });
    } finally {
      if (mounted) setState(() => _approving = false);
    }
  }

  String _serverError(DioException e) {
    final data = e.response?.data;
    if (data is Map && data['message'] is String) return data['message'] as String;
    return e.message ?? e.toString();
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
      'receipt_no':          _receiptNo ?? '',
      'receipt_date':        _displayDate(_receiptDate),
      'status':              _status,
      'source_transfer_no':  _sourceTransferNo ?? '',
      'from_location_name':  _fromLocationName ?? '',
      'to_location_name':    _toLocationName ?? '',
      'remarks':             _remarksCtrl.text,
    },
    'lines': _lines.map((l) => {
      'product_name':    l.productDisplay.contains('] ') ? l.productDisplay.split('] ').last : l.productDisplay,
      'dispatched_qty':  l.dispatchedQty,
      'received_qty':    l.receivedQty,
      'shortfall_qty':   l.shortfallQty,
    }).toList(),
    'signatures': {
      'prepared_by': _preparedByName,
      'authorised_by': _authorisedByName,
    },
  };

  Future<void> _printReceipt() async {
    if (_receiptNo == null) return;
    setState(() => _printing = true);
    try {
      final company  = await ref.read(companyDetailsProvider.future) ?? <String, dynamic>{};
      final template = await ref.read(printTemplateProvider('STOCK_RECEIPT').future);
      final document = _buildPrintDocument(company);
      final session = ref.read(sessionProvider);
      await PrintEngine.printDocument(
        template: template,
        document: document,
        filename: '$_receiptNo.pdf',
        printedByName: session?.fullName,
        printedOn: DateTime.now(),
      );
    } catch (e, st) {
      AppLogger.error('StockReceiptPrint', e, st);
      if (mounted) _showSnack(ErrorPresenter.format(e, action: 'print this stock receipt'), color: AppColors.negative);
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
      onPressed: _printing || _busy ? null : _printReceipt,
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

    final canSave     = _status == 'DRAFT' && (_isNew ? canAdd : canEdit);
    final showApprove = !isOffline && _status == 'DRAFT' && canApprove && !_isNew;
    final locked      = _status != 'DRAFT';

    // Title/subtitle/badge/Print live in the shared TopBar via
    // ScreenHeaderMixin (see CLAUDE.md's "Screen header" pattern) — only the
    // multi-button Save/Approve row stays here as body content.
    refreshScreenHeader();

    if (isMobile) {
      return _ReceiptPhone(page: this, save: canSave, approve: showApprove, loose: showLooseQty);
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
                    if (!_transferLocked) ...[
                      _buildTransferPickerCard(locked),
                      const SizedBox(height: 16),
                    ],
                    if (_lines.isNotEmpty) _buildLinesCard(locked, showLooseQty, isMobile),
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
    final style = SakalFieldCard.valueTextStyle(isCompact);
    // Date locks once the document has a real number too, not just once
    // approved — a saved DRAFT's date should not be silently changeable
    // after the fact (real bug reported live).
    final dateLocked = locked || _receiptNo != null;

    final sourceTransferField = SakalFieldCard.readOnly(label: 'Source Transfer', value: _sourceTransferNo ?? '(select below)');
    final fromLocationField   = SakalFieldCard.readOnly(label: 'From Location', value: _fromLocationName ?? '—');
    final toLocationField     = SakalFieldCard.readOnly(label: 'To Location', value: _toLocationName ?? '—');

    final receiptNoField = SakalFieldCard.readOnly(label: 'Receipt No', value: _receiptNo ?? '(auto on save)');
    final receiptDateField = SakalFieldCard(
      label: 'Receipt Date', required: true, editable: !locked,
      child: InkWell(
        onTap: dateLocked ? null : () => _pickDate(_receiptDate, (d) => setState(() => _receiptDate = d)),
        child: Row(children: [
          Expanded(child: Text(_displayDate(_receiptDate), style: style)),
          Icon(Icons.calendar_today_outlined, size: 15, color: locked ? AppColors.textDisabled : AppColors.primary),
        ]),
      ),
    );
    final remarksField = SakalFieldCard(
      label: 'Remarks', editable: !locked,
      child: TextFormField(controller: _remarksCtrl, enabled: !locked, decoration: SakalFieldCard.bareDecoration, style: style),
    );

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: const BorderSide(color: AppColors.border)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SakalFieldRow(isMobile: isMobile, children: [sourceTransferField, fromLocationField, toLocationField]),
          const SizedBox(height: 12),
          SakalFieldRow(isMobile: isMobile, spans: const [2, 2, 3], children: [receiptNoField, receiptDateField, remarksField]),
        ]),
      ),
    );
  }

  Widget _buildTransferPickerCard(bool locked) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: const BorderSide(color: AppColors.border)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Approved Stock Transfers Awaiting Receipt', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
          const SizedBox(height: 4),
          const Text('Pick the transfer this receipt confirms — one receipt per transfer.', style: TextStyle(fontSize: 11, color: AppColors.textSecondary)),
          const SizedBox(height: 12),
          if (_loadingTransfers)
            const Padding(padding: EdgeInsets.symmetric(vertical: 16), child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
          else if (_receivableTransfers.isEmpty)
            const Text('No approved transfers awaiting receipt.', style: TextStyle(fontSize: 12, color: AppColors.textSecondary))
          else
            RadioGroup<String>(
              groupValue: _sourceTransferNo,
              onChanged: (v) {
                if (locked) return;
                final t = _receivableTransfers.where((x) => x['transfer_no'] == v).firstOrNull;
                if (t != null) _selectTransfer(t);
              },
              child: Column(children: _receivableTransfers.map((t) {
                final from = t['from_location'] as Map<String, dynamic>?;
                final to   = t['to_location'] as Map<String, dynamic>?;
                return RadioListTile<String>(
                  dense: true, contentPadding: EdgeInsets.zero,
                  value: t['transfer_no'] as String,
                  title: Text(t['transfer_no'] as String, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                  subtitle: Text('${t['transfer_date']} · ${from?['location_name'] ?? '—'} → ${to?['location_name'] ?? '—'}',
                      style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
                );
              }).toList()),
            ),
        ]),
      ),
    );
  }

  Widget _buildLinesCard(bool locked, bool showLooseQty, bool isMobile) {
    final lineWidgets = _lines.map((row) => _buildLineCard(row, locked, showLooseQty, isMobile)).toList();
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: const BorderSide(color: AppColors.border)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Receipt Lines', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
          const SizedBox(height: 4),
          const Text('Dispatched quantity is pre-filled as fully received — reduce a line to record a shortfall.',
              style: TextStyle(fontSize: 11, color: AppColors.textSecondary)),
          const SizedBox(height: 12),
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
  // lines up column-for-column with the data. Template:
  // sales_invoice_entry_screen.dart's _buildLineItemsHeader.
  Widget _buildLinesHeader(bool showLooseQty) {
    return SakalTableHeaderBar(cells: [
      SizedBox(width: 240, child: SakalTableHeaderBar.label('Product')),
      const SizedBox(width: 8),
      SizedBox(width: 140, child: SakalTableHeaderBar.label('Dispatched')),
      const SizedBox(width: 8),
      SizedBox(width: 70, child: SakalTableHeaderBar.label('Unit')),
      const SizedBox(width: 8),
      SizedBox(width: 110, child: SakalTableHeaderBar.label(showLooseQty ? 'Received Qty Pack' : 'Received Qty')),
      if (showLooseQty) ...[const SizedBox(width: 8), SizedBox(width: 110, child: SakalTableHeaderBar.label('Received Qty Loose'))],
    ]);
  }

  Widget _buildLineCard(_ReceiptLineRow row, bool locked, bool showLooseQty, bool isMobile) {
    final isCompact = ref.watch(isCompactDensityProvider);
    final style = SakalFieldCard.valueTextStyle(isCompact);

    final productField = SakalFieldCard.readOnly(label: 'Product', value: row.productDisplay.isEmpty ? '—' : row.productDisplay, showLabel: isMobile);
    final dispatchedField = SakalFieldCard.readOnly(
        label: 'Dispatched', value: '${row.dispatchedQty.toStringAsFixed(2)}${row.uomLabel != null ? ' ${row.uomLabel}' : ''}', showLabel: isMobile);
    final unitField = SakalFieldCard.readOnly(label: 'Unit', value: row.uomLabel ?? '—', showLabel: isMobile);
    final qtyPackField = SakalFieldCard(
      label: showLooseQty ? 'Received Qty Pack' : 'Received Qty', editable: !locked,
      showLabel: isMobile,
      child: TextFormField(
        controller: row.qtyPackCtrl, enabled: !locked,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: SakalFieldCard.bareDecoration, style: style,
        onChanged: (_) => setState(() {}),
      ),
    );
    final qtyLooseField = SakalFieldCard(
      label: 'Received Qty Loose', editable: !locked,
      showLabel: isMobile,
      child: TextFormField(
        controller: row.qtyLooseCtrl, enabled: !locked,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: SakalFieldCard.bareDecoration, style: style,
        onChanged: (_) => setState(() {}),
      ),
    );

    final extraBody = (row.shortfallQty > 0.0001 || row.isBatchTracked || row.isSerialTracked)
        ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (row.shortfallQty > 0.0001)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text('Shortfall ${row.shortfallQty.toStringAsFixed(2)} — will be written off',
                    style: const TextStyle(fontSize: 11, color: AppColors.negative, fontWeight: FontWeight.w600)),
              ),
            if (row.isBatchTracked || row.isSerialTracked) _buildBatchSerialEditor(row, locked),
          ])
        : null;

    // Desktop — a continuous row under _buildLinesHeader's dark bar, same
    // left-to-right column order/widths as that header (see the "Line-items
    // grid" mandatory pattern in CLAUDE.md).
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.border))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 240, child: productField),
          const SizedBox(width: 8),
          SizedBox(width: 140, child: dispatchedField),
          const SizedBox(width: 8),
          SizedBox(width: 70, child: unitField),
          const SizedBox(width: 8),
          SizedBox(width: 110, child: qtyPackField),
          if (showLooseQty) ...[const SizedBox(width: 8), SizedBox(width: 110, child: qtyLooseField)],
        ]),
        if (extraBody != null) Padding(padding: const EdgeInsets.only(top: 8), child: extraBody),
      ]),
    );
  }

  // ── Batch / Serial picker (per receipt line) ─────────────────────────────
  // A picker against exactly what the source Transfer dispatched (see
  // _ReceiptBatchCandidate's own doc comment) — never free-text new-lot
  // entry, since these units already exist in transit.

  Widget _buildBatchSerialEditor(_ReceiptLineRow row, bool locked) {
    final isBatch = row.isBatchTracked;
    final fieldTextStyle = SakalFieldCard.valueTextStyle(ref.watch(isCompactDensityProvider));

    if (!row.candidatesLoaded) {
      return const Padding(padding: EdgeInsets.only(top: 10), child: SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2)));
    }

    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: AppColors.background, borderRadius: BorderRadius.circular(6), border: Border.all(color: AppColors.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text(isBatch ? 'Confirm Batches Received' : 'Confirm Serial Numbers Received',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
          const SizedBox(width: 10),
          Text(isBatch ? '${row.batchQtySum.toStringAsFixed(2)} / ${row.receivedQty.toStringAsFixed(2)}' : '${row.selectedSerialCount} / ${row.receivedQty.toStringAsFixed(0)}',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600,
                  color: (isBatch ? (row.batchQtySum - row.receivedQty).abs() < 0.0001 : row.selectedSerialCount == row.receivedQty.round()) ? AppColors.positive : AppColors.negative)),
        ]),
        const SizedBox(height: 8),
        if (isBatch)
          Wrap(spacing: 10, runSpacing: 10, children: row.batchCandidates.map((b) => SizedBox(
            width: 220,
            child: SakalFieldCard(
              label: '${b.batchNo} · dispatched ${b.dispatchedQty.toStringAsFixed(2)}${b.expiryDate != null ? ' · Exp ${b.expiryDate}' : ''}',
              editable: !locked,
              child: TextFormField(
                controller: b.qtyCtrl, enabled: !locked,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: SakalFieldCard.bareDecoration,
                style: fieldTextStyle,
                onChanged: (_) => setState(() {}),
              ),
            ),
          )).toList())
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
