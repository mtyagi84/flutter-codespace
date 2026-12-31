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
import '../../../../core/widgets/mobile_document_widgets.dart';
import '../../../../core/widgets/offline_banner.dart';
import '../../../../core/widgets/pending_sync_badge.dart';
import '../../../../core/widgets/sakal_field_card.dart';
import '../../../../core/widgets/sakal_field_row.dart';
import '../../../../core/widgets/sakal_header_action_button.dart';
import '../../../../core/widgets/sakal_scrollable_table.dart';
import '../../../../core/widgets/sakal_table_header_bar.dart';
import '../../domain/repositories/material_issue_repository.dart';
import '../providers/material_issue_providers.dart';

part 'material_issue_phone.dart';

/// A batch currently in stock for this product/location — the candidate
/// list for a batch-tracked issue line. Unlike Purchase Return (which
/// returns to a SPECIFIC receiving line), Material Issue draws from
/// whatever is currently on hand, so candidates come from the live balance
/// view, not any one originating document.
class _IssueBatchCandidate {
  final String batchNo;
  final String? expiryDate;
  final String? manufacturingDate;
  num availableBalance;
  // False when no balance was fetched (an offline draft) — not a known zero.
  bool balanceKnown = true;
  final TextEditingController qtyCtrl = TextEditingController(text: '0');

  _IssueBatchCandidate({required this.batchNo, this.expiryDate, this.manufacturingDate, required this.availableBalance});

  double get allocatedQty => QuantityText.value(qtyCtrl.text);
  void dispose() => qtyCtrl.dispose();
}

class _IssueSerialCandidate {
  final String serialNo;
  bool selected = false;
  _IssueSerialCandidate({required this.serialNo});
}

class _IssueLineRow implements DisposableRow {
  final String sourceRequisitionNo;
  final String sourceRequisitionDate;
  final int    sourceRequisitionLineSerial;
  final String productId;
  final String productDisplay;
  final String? uomId;
  final String? uomLabel;
  final double uomConversionFactor;
  final double requisitionRemainingQty; // base_qty - issued_qty on the requisition line
  final String? departmentId;
  final String? departmentLabel;
  final String? consumptionAreaId;
  final String? consumptionAreaLabel;
  final String? barcode; // carried forward from the source requisition line, if any
  final String trackingType;
  final TextEditingController qtyPackCtrl;
  final TextEditingController qtyLooseCtrl;
  List<_IssueBatchCandidate>  batchCandidates  = [];
  List<_IssueSerialCandidate> serialCandidates = [];
  bool candidatesLoaded = false;
  bool candidatesFailed = false;
  int? savedLineSerial;

  _IssueLineRow({
    required this.sourceRequisitionNo,
    required this.sourceRequisitionDate,
    required this.sourceRequisitionLineSerial,
    required this.productId,
    required this.productDisplay,
    this.uomId,
    this.uomLabel,
    this.uomConversionFactor = 1,
    required this.requisitionRemainingQty,
    this.departmentId,
    this.departmentLabel,
    this.consumptionAreaId,
    this.consumptionAreaLabel,
    this.barcode,
    this.trackingType = 'NONE',
    bool packOnly = false,
  }) : qtyPackCtrl = TextEditingController(),
       qtyLooseCtrl = TextEditingController(text: '0') {
    fill(requisitionRemainingQty, packOnly);
  }

  /// The quantity filled in from the requisition or the saved draft — used
  /// exactly until the user edits either field (see PackSplit).
  late PackSplit filled;
  bool get _untouched => filled.shows(qtyPackCtrl.text, qtyLooseCtrl.text);

  /// Splits a base quantity into packs + loose for this line's unit, so a
  /// carton line never shows its piece count in the Pack field.
  void fill(double base, bool packOnly) => show(PackSplit.of(base, uomConversionFactor, packOnly: packOnly));

  void show(PackSplit split) {
    filled = split;
    qtyPackCtrl.text = split.packText;
    qtyLooseCtrl.text = split.looseText;
  }

  bool get isBatchTracked  => trackingType == 'BATCH' || trackingType == 'BATCH_WITH_EXPIRY';
  bool get isSerialTracked => trackingType == 'SERIAL';

  double get qtyPack  => _untouched ? filled.pack : QuantityText.value(qtyPackCtrl.text);
  double get qtyLoose => _untouched ? filled.loose : QuantityText.value(qtyLooseCtrl.text);
  double get baseQty  => _untouched ? filled.base : qtyPack * uomConversionFactor + qtyLoose;
  double get batchQtySum => batchCandidates.fold(0.0, (s, b) => s + b.allocatedQty);
  int    get selectedSerialCount => serialCandidates.where((s) => s.selected).length;

  @override
  void dispose() {
    qtyPackCtrl.dispose();
    qtyLooseCtrl.dispose();
    for (final b in batchCandidates) { b.dispose(); }
  }
}

class MaterialIssueEntryScreen extends ConsumerStatefulWidget {
  final String? editIssueNo;
  final String? editIssueDate;
  const MaterialIssueEntryScreen({super.key, this.editIssueNo, this.editIssueDate});

  @override
  ConsumerState<MaterialIssueEntryScreen> createState() => _MaterialIssueEntryScreenState();
}

class _MaterialIssueEntryScreenState extends ConsumerState<MaterialIssueEntryScreen>
    with ScreenPermissionMixin<MaterialIssueEntryScreen>, ScreenHeaderMixin<MaterialIssueEntryScreen>,
        DeferredRowDisposal<MaterialIssueEntryScreen> {
  @override String get screenName => RouteNames.materialIssues;

  @override
  ScreenHeaderInfo buildScreenHeader() {
    final locked = _status != 'DRAFT';
    final isOffline = ref.read(sessionProvider)?.offlineMode ?? false;
    final canSaveNow    = _status == 'DRAFT' && (_isNew ? canAdd : canEdit);
    final canApproveNow = !isOffline && _status == 'DRAFT' && canApprove && !_isNew;
    final showDesktopActions = !Responsive.isMobile(context);
    return ScreenHeaderInfo(
      title: showDesktopActions
          ? (_issueNo != null ? 'Material Issue · $_issueNo' : 'New Material Issue')
          : (_issueNo ?? 'New material issue'),
      subtitle: !showDesktopActions && !_isNew
          ? (_status == 'DRAFT' ? 'Material issue · Draft' : 'Material issue')
          : locked ? null : (_issueNo != null ? 'Draft' : 'Unsaved draft'),
      mobileBackgroundColor: pine,
      badgeText: locked ? _status : null,
      badgeColor: locked ? AppColors.positive : null,
      trailingBadge: _issueNo != null ? PendingSyncBadge(documentType: 'MATERIAL_ISSUE', documentId: _issueNo!) : null,
      actions: showDesktopActions
          ? [
              if (canSaveNow) SakalHeaderActionButton(label: 'Save Draft', icon: Icons.save_outlined, kind: SakalActionKind.save, loading: _saving, onPressed: _saving ? null : () => _saveDraft()),
              if (canApproveNow) SakalHeaderActionButton(label: 'Approve', icon: Icons.check_circle_outline, kind: SakalActionKind.approve, loading: _approving, onPressed: _approving ? null : _approveIssue),
              if (_issueNo != null) SakalHeaderActionButton(label: 'Print', icon: Icons.print_outlined, kind: SakalActionKind.neutral, loading: _printing, onPressed: _printing ? null : _printIssue),
            ]
          : const [],
    );
  }

  @override
  void refreshScreenHeader() {
    if (mounted && ModalRoute.of(context)?.isCurrent != false) super.refreshScreenHeader();
  }

  MaterialIssueRepository get _ds => ref.read(materialIssueRepositoryProvider);

  String?  _issueNo;
  DateTime _issueDate = DateTime.now();
  String   _status = 'DRAFT';
  String?  _locationId;
  String?  _locationName;
  final _remarksCtrl = TextEditingController();

  List<Map<String, dynamic>> _pendingRequisitions = [];
  final Set<String> _selectedRequisitionKeys = {};
  final List<_IssueLineRow> _lines = [];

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

  bool get _isNew => _issueNo == null;

  bool _selecting = false;
  bool _alertOpen = false;
  bool _dirty = false;
  void _updatePhone(VoidCallback update) => setState(update);
  bool get _busy => _saving || _approving || _selecting;
  bool get _editable => _status == 'DRAFT' && (_isNew ? canAdd : canEdit);
  bool get _packOnly => ref.read(sessionProvider)?.qtyEntryMode == 'PACK_ONLY';

  String _reqKey(Map<String, dynamic> r) => '${r['requisition_no']}|${r['requisition_date']}';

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
    // Re-running after Approve must not keep the previous lines, and must
    // reload an issue created in this same session.
    final existing = widget.editIssueNo ?? _issueNo;
    final existingDate = widget.editIssueDate ?? (_issueNo != null ? _fmtDate(_issueDate) : null);
    setState(() {
      _loading = true; _error = null;
      for (final l in _lines) { deferRowDisposal(l); }
      _lines.clear();
      _selectedRequisitionKeys.clear();
    });
    try {
      if (existing == null) _locationId = session.locationId;
      _users = await _ds.getUsersForAutocomplete(clientId: session.clientId, companyId: session.companyId);
      if (!mounted) return;

      if (existing != null) {
        final header = await _ds.getHeader(
          clientId: session.clientId, companyId: session.companyId,
          issueNo: existing, issueDate: existingDate,
        );
        if (!mounted) return;
        if (header == null && Responsive.isMobile(context)) {
          throw StateError('This material issue could not be found.');
        }
        if (header != null) {
          _issueNo    = header['issue_no'] as String;
          _issueDate  = DateTime.parse(header['issue_date'] as String);
          _status     = header['status'] as String;
          _locationId = header['location_id'] as String?;
          _locationName = (header['location'] as Map<String, dynamic>?)?['location_name'] as String?;
          _remarksCtrl.text = header['remarks'] as String? ?? '';
          _preparedByName   = _resolveUserName(header['created_by'] as String?);
          _authorisedByName = _resolveUserName(header['approved_by'] as String?);
          // Before this, a reopened issue showed no lines at all.
          await _restoreLines(session);
          if (!mounted) return;
        }
      }

      if (_locationId != null && _status == 'DRAFT' && !session.offlineMode) {
        _pendingRequisitions = await _ds.getFulfillableRequisitions(
          clientId: session.clientId, companyId: session.companyId, locationId: _locationId!,
        );
      }

      if (mounted) setState(() { _loading = false; _dirty = false; });
      if (_status == 'APPROVED') unawaited(_loadPostedVouchers());
    } catch (e, st) {
      AppLogger.error('MaterialIssueLoad', e, st);
      if (mounted) setState(() { _loading = false; _error = ErrorPresenter.format(e, action: 'load this material issue'); });
    }
  }

  Future<void> _restoreLines(UserSession session) async {
    final saved = await _ds.getLines(
      clientId: session.clientId, companyId: session.companyId,
      issueNo: _issueNo!, issueDate: _fmtDate(_issueDate),
    );
    final draft = _status == 'DRAFT';
    // Requisitions only count an issue once it is approved, so a draft may
    // still issue up to what the requisition has left.
    final remaining = <String, double>{};
    if (draft && !session.offlineMode) {
      final sources = {for (final l in saved) '${l['source_requisition_no']}|${l['source_requisition_date']}'};
      for (final key in sources) {
        final parts = key.split('|');
        final reqLines = await _ds.getRequisitionLines(
          clientId: session.clientId, companyId: session.companyId, requisitionNo: parts[0], requisitionDate: parts[1],
        );
        for (final rl in reqLines) {
          remaining['$key|${rl['serial_no']}'] =
              (rl['base_qty'] as num? ?? 0).toDouble() - (rl['issued_qty'] as num? ?? 0).toDouble();
        }
      }
    }
    if (!mounted) return;
    final restored = <(_IssueLineRow, List<Map<String, dynamic>>, List<Map<String, dynamic>>)>[];
    for (final sl in saved) {
      final product = sl['product'] as Map<String, dynamic>?;
      final reqNo = sl['source_requisition_no'] as String? ?? '';
      final reqDate = sl['source_requisition_date'] as String? ?? '';
      final lineSerial = (sl['source_requisition_line_serial'] as num? ?? 0).toInt();
      final base = (sl['base_qty'] as num? ?? 0).toDouble();
      final row = _IssueLineRow(
        sourceRequisitionNo: reqNo, sourceRequisitionDate: reqDate,
        sourceRequisitionLineSerial: lineSerial,
        productId: sl['product_id'] as String,
        productDisplay: product != null && '${product['product_code'] ?? ''}${product['product_name'] ?? ''}'.isNotEmpty
            ? '[${product['product_code']}] ${product['product_name']}' : '',
        uomId: sl['uom_id'] as String?,
        uomLabel: (sl['uom'] as Map<String, dynamic>?)?['description'] as String?,
        uomConversionFactor: (sl['uom_conversion_factor'] as num? ?? 1).toDouble(),
        requisitionRemainingQty: remaining['$reqNo|$reqDate|$lineSerial'] ?? base,
        departmentId: sl['department_id'] as String?,
        departmentLabel: (sl['department'] as Map<String, dynamic>?)?['description'] as String?,
        consumptionAreaId: sl['consumption_area_id'] as String?,
        consumptionAreaLabel: (sl['area'] as Map<String, dynamic>?)?['description'] as String?,
        barcode: sl['barcode'] as String?,
        trackingType: product?['tracking_type'] as String? ?? 'NONE',
      )..savedLineSerial = (sl['serial_no'] as num?)?.toInt();
      row.show(PackSplit.saved(
        base: base,
        pack: (sl['qty_pack'] as num? ?? 0).toDouble(),
        loose: (sl['qty_loose'] as num? ?? 0).toDouble(),
      ));
      _lines.add(row);
      _selectedRequisitionKeys.add('$reqNo|$reqDate');
      restored.add((row,
          List<Map<String, dynamic>>.from(sl['batches'] as List? ?? const []),
          List<Map<String, dynamic>>.from(sl['serials'] as List? ?? const [])));
    }
    for (final (row, batches, serials) in restored) {
      if (!row.isBatchTracked && !row.isSerialTracked) continue;
      if (draft && !session.offlineMode) {
        unawaited(_loadCandidates(row, savedBatches: batches, savedSerials: serials));
      } else {
        // Approved, or offline: no live balance, so none is assumed.
        _applySavedAllocation(row, batches, serials, balanceKnown: false);
        row.candidatesLoaded = true;
      }
    }
  }

  void _applySavedAllocation(_IssueLineRow row, List<Map<String, dynamic>> batches, List<Map<String, dynamic>> serials,
      {bool balanceKnown = true}) {
    for (final b in batches) {
      final no = b['batch_no'] as String;
      var candidate = row.batchCandidates.where((c) => c.batchNo == no).firstOrNull;
      if (candidate == null) {
        // Already issued from this batch, so it may no longer show as in stock.
        candidate = _IssueBatchCandidate(
          batchNo: no, expiryDate: b['expiry_date'] as String?,
          manufacturingDate: b['manufacturing_date'] as String?, availableBalance: 0,
        )..balanceKnown = balanceKnown;
        row.batchCandidates.add(candidate);
      }
      final qty = (b['base_qty'] as num? ?? 0).toDouble();
      candidate.qtyCtrl.text = qty == qty.roundToDouble() ? qty.toStringAsFixed(0) : qty.toString();
    }
    for (final s in serials) {
      final no = s['serial_no'] as String;
      var candidate = row.serialCandidates.where((c) => c.serialNo == no).firstOrNull;
      if (candidate == null) {
        candidate = _IssueSerialCandidate(serialNo: no);
        row.serialCandidates.add(candidate);
      }
      candidate.selected = true;
    }
  }

  Future<void> _loadPostedVouchers() async {
    final session = ref.read(sessionProvider)!;
    setState(() => _loadingVoucherLines = true);
    try {
      final vouchers = await _ds.getPostedVouchers(clientId: session.clientId, companyId: session.companyId, issueNo: _issueNo!);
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

  Future<void> _toggleRequisition(Map<String, dynamic> req, bool checked) async {
    final session = ref.read(sessionProvider)!;
    final reqNo   = req['requisition_no'] as String;
    final reqDate = req['requisition_date'] as String;

    if (!_editable) return;
    final key = _reqKey(req);
    if (checked) {
      if (_selectedRequisitionKeys.contains(key)) return;
      setState(() => _selectedRequisitionKeys.add(key));
      try {
        final reqLines = await _ds.getRequisitionLines(
          clientId: session.clientId, companyId: session.companyId, requisitionNo: reqNo, requisitionDate: reqDate,
        );
        // Ignore the answer if the requisition was unticked while it loaded.
        if (!mounted || !_selectedRequisitionKeys.contains(key) ||
            _lines.any((l) => l.sourceRequisitionNo == reqNo && l.sourceRequisitionDate == reqDate)) {
          return;
        }
        final newLines = <_IssueLineRow>[];
        final packOnly = _packOnly;
        setState(() {
          _dirty = true;
          for (final rl in reqLines) {
            final remaining = (rl['base_qty'] as num? ?? 0).toDouble() - (rl['issued_qty'] as num? ?? 0).toDouble();
            if (remaining <= 0) continue; // fully issued already — nothing left on this line
            final product    = rl['product'] as Map<String, dynamic>?;
            final uom        = rl['uom'] as Map<String, dynamic>?;
            final department = rl['department'] as Map<String, dynamic>?;
            final area       = rl['area'] as Map<String, dynamic>?;
            final row = _IssueLineRow(
              sourceRequisitionNo: reqNo, sourceRequisitionDate: reqDate,
              sourceRequisitionLineSerial: rl['serial_no'] as int,
              productId: rl['product_id'] as String,
              productDisplay: product != null ? '[${product['product_code']}] ${product['product_name']}' : '',
              uomId: rl['uom_id'] as String?,
              uomLabel: uom?['description'] as String?,
              uomConversionFactor: (rl['uom_conversion_factor'] as num? ?? 1).toDouble(),
              requisitionRemainingQty: remaining,
              departmentId: rl['department_id'] as String?,
              departmentLabel: department?['description'] as String?,
              consumptionAreaId: rl['consumption_area_id'] as String?,
              consumptionAreaLabel: area?['description'] as String?,
              barcode: rl['barcode'] as String?,
              trackingType: product?['tracking_type'] as String? ?? 'NONE',
              packOnly: packOnly,
            );
            _lines.add(row);
            newLines.add(row);
          }
        });
        for (final row in newLines) {
          if (row.isBatchTracked || row.isSerialTracked) unawaited(_loadCandidates(row));
        }
      } catch (e, st) {
        AppLogger.error('MaterialIssueLoadRequisitionLines', e, st);
        if (mounted) {
          setState(() => _selectedRequisitionKeys.remove(key));
          _showSnack(ErrorPresenter.format(e, action: 'load requisition lines'), color: AppColors.negative);
        }
      }
    } else {
      final removed = _lines.where((l) => l.sourceRequisitionNo == reqNo && l.sourceRequisitionDate == reqDate).toList();
      setState(() {
        _dirty = true;
        _selectedRequisitionKeys.remove(key);
        _lines.removeWhere(removed.contains);
      });
      removed.forEach(deferRowDisposal);
    }
  }

  void _removeLine(_IssueLineRow row) {
    setState(() => _lines.remove(row));
    deferRowDisposal(row);
  }

  Future<void> _loadCandidates(_IssueLineRow row,
      {List<Map<String, dynamic>> savedBatches = const [], List<Map<String, dynamic>> savedSerials = const []}) async {
    final session = ref.read(sessionProvider)!;
    bool current() => mounted && _lines.contains(row);
    try {
      if (row.isBatchTracked) {
        final rows = await _ds.getAvailableBatches(
          clientId: session.clientId, companyId: session.companyId, locationId: _locationId!, productId: row.productId,
        );
        final candidates = rows.map((b) => _IssueBatchCandidate(
          batchNo: b['batch_no'] as String,
          expiryDate: b['expiry_date'] as String?,
          manufacturingDate: b['manufacturing_date'] as String?,
          availableBalance: b['balance'] as num? ?? 0,
        )).toList();
        if (!current()) { for (final c in candidates) { c.dispose(); } return; }
        setState(() {
          for (final b in row.batchCandidates) { b.dispose(); }
          row.batchCandidates = candidates;
          _applySavedAllocation(row, savedBatches, const []);
          row.candidatesLoaded = true;
          row.candidatesFailed = false;
        });
      } else if (row.isSerialTracked) {
        final rows = await _ds.getAvailableSerials(
          clientId: session.clientId, companyId: session.companyId, locationId: _locationId!, productId: row.productId,
        );
        final candidates = rows.map((s) => _IssueSerialCandidate(serialNo: s['serial_no'] as String)).toList();
        if (!current()) return;
        setState(() {
          row.serialCandidates = candidates;
          _applySavedAllocation(row, const [], savedSerials);
          row.candidatesLoaded = true;
          row.candidatesFailed = false;
        });
      }
    } catch (e, st) {
      AppLogger.error('MaterialIssueLoadBatchSerial', e, st);
      if (current()) setState(() => row.candidatesFailed = true);
      if (mounted) _showSnack(ErrorPresenter.format(e, action: 'load batch/serial data for "${row.productDisplay}"'), color: AppColors.negative);
    }
  }

  /// Mandatory allocation whenever issueQty > 0 — same reasoning as
  /// Purchase Return: leaving it unallocated would silently fall through
  /// fn_approve_material_issue's v_has_batches/v_has_serials check into the
  /// plain aggregate movement, bypassing the strict per-batch/serial check.
  String? _batchSerialError(_IssueLineRow row) {
    if (row.baseQty <= 0) return null;
    if (row.isBatchTracked) {
      if (row.batchCandidates.isEmpty) return 'No batches currently in stock for "${row.productDisplay}".';
      if ((row.batchQtySum - row.baseQty).abs() > 0.0001) {
        return 'Batch quantities for "${row.productDisplay}" total ${row.batchQtySum.toStringAsFixed(2)} but the issue quantity is ${row.baseQty.toStringAsFixed(2)}.';
      }
    } else if (row.isSerialTracked) {
      if (row.serialCandidates.isEmpty) return 'No serial numbers currently in stock for "${row.productDisplay}".';
      if (row.selectedSerialCount != row.baseQty.round() || (row.baseQty - row.baseQty.roundToDouble()).abs() > 0.0001) {
        return 'Serial numbers selected for "${row.productDisplay}" (${row.selectedSerialCount}) must match the issue quantity (${row.baseQty.toStringAsFixed(2)}).';
      }
    }
    return null;
  }

  String? _approvalProblem() {
    for (final l in _lines) {
      final problem = _qtyError(l) ?? _batchSerialError(l);
      if (problem != null) return problem;
    }
    return _batchStockError();
  }

  String? _batchStockError() => BatchStock.overAllocated([
        for (final l in _lines.where((l) => l.isBatchTracked && l.baseQty > 0))
          for (final b in l.batchCandidates)
            (l.productId, b.batchNo, 'batch ${b.batchNo} of "${l.productDisplay}"', b.allocatedQty,
                b.balanceKnown ? b.availableBalance : null),
      ]);

  String? _qtyError(_IssueLineRow row) {
    if (row.baseQty < 0) return 'Issue qty for "${row.productDisplay}" cannot be negative.';
    if (row.baseQty > row.requisitionRemainingQty + 0.0001) {
      return 'Issue qty for "${row.productDisplay}" (${row.baseQty.toStringAsFixed(2)}) cannot exceed the requisition\'s remaining qty (${row.requisitionRemainingQty.toStringAsFixed(2)}).';
    }
    return null;
  }

  Future<bool> _saveDraft() async {
    if (_busy || !_editable) return false;
    if (_locationId == null) { _showSnack('Select a From Location.', color: AppColors.negative); return false; }
    final badNumber = QuantityText.problem([
      for (final l in _lines) ...[
        ('Issue pack', l.productDisplay, l.qtyPackCtrl.text),
        ('Issue loose', l.productDisplay, l.qtyLooseCtrl.text),
        for (final b in l.batchCandidates) ('Batch ${b.batchNo} quantity', l.productDisplay, b.qtyCtrl.text),
      ],
    ]);
    if (badNumber != null) { _showSnack(badNumber, color: AppColors.negative); return false; }
    final issuableLines = _lines.where((l) => l.baseQty > 0).toList();
    if (issuableLines.isEmpty) { _showSnack('Enter an issue quantity for at least one line.', color: AppColors.negative); return false; }
    for (final l in _lines) {
      final qtyErr = _qtyError(l);
      if (qtyErr != null) { _showSnack(qtyErr, color: AppColors.negative); return false; }
      final err = _batchSerialError(l);
      if (err != null) { _showSnack(err, color: AppColors.negative); return false; }
    }
    final stockErr = _batchStockError();
    if (stockErr != null) { _showSnack(stockErr, color: AppColors.negative); return false; }

    setState(() { _saving = true; _actionError = null; });
    final session = ref.read(sessionProvider)!;
    try {
      final batches = <Map<String, dynamic>>[];
      final serials = <Map<String, dynamic>>[];
      for (var i = 0; i < issuableLines.length; i++) {
        final l = issuableLines[i];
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
        'client_id':   session.clientId,
        'company_id':  session.companyId,
        'location_id': _locationId,
        'issue_no':    _issueNo,
        'issue_date':  _fmtDate(_issueDate),
        'remarks':     _remarksCtrl.text.trim(),
      };
      final lines = issuableLines.asMap().entries.map((e) => {
        'serial_no':                     e.key + 1,
        'source_requisition_no':          e.value.sourceRequisitionNo,
        'source_requisition_date':        e.value.sourceRequisitionDate,
        'source_requisition_line_serial': e.value.sourceRequisitionLineSerial,
        'product_id':                     e.value.productId,
        'uom_id':                         e.value.uomId,
        'uom_conversion_factor':          e.value.uomConversionFactor,
        'qty_pack':                       e.value.qtyPack,
        'qty_loose':                      e.value.qtyLoose,
        'base_qty':                       e.value.baseQty,
        'department_id':                  e.value.departmentId,
        'consumption_area_id':            e.value.consumptionAreaId,
        'barcode':                        e.value.barcode ?? '',
      }).toList();

      // The local copy also keeps the product names, so a draft reopened
      // offline still shows what it is issuing.
      final cachedLines = [
        for (var i = 0; i < lines.length; i++)
          {
            ...lines[i],
            'product_code': _productCode(issuableLines[i].productDisplay),
            'product_name': _productName(issuableLines[i].productDisplay),
            'uom_label': issuableLines[i].uomLabel ?? '',
          },
      ];
      final repository = _ds;
      if (session.offlineMode) {
        // queueDraft re-uses the pending entry when a LOCAL draft is saved
        // again, instead of queueing a second copy.
        final localId = await ref.read(syncEngineProvider).queueDraft(
          documentType: 'MATERIAL_ISSUE',
          numberField:  'issue_no',
          endpoint:     '/rpc/fn_save_material_issue',
          payload:      {'p_header': header, 'p_lines': lines, 'p_batches': batches, 'p_serials': serials, 'p_user_id': session.userId},
          cache: (id) => repository.cacheIssueLocally(effectiveIssueNo: id, header: header, lines: cachedLines, batches: batches, serials: serials),
        );
        if (mounted) {
          setState(() {
            _issueNo = localId; _saving = false; _dirty = false;
            for (var i = 0; i < issuableLines.length; i++) { issuableLines[i].savedLineSerial = i + 1; }
          });
          _showSnack('Saved offline — will sync when online.', color: AppColors.secondary);
          return true;
        }
      } else {
        final issueNo = await _ds.save(header: header, lines: lines, batches: batches, serials: serials, userId: session.userId);
        unawaited(repository.cacheIssueLocally(effectiveIssueNo: issueNo, header: header, lines: cachedLines, batches: batches, serials: serials));
        if (mounted) {
          setState(() {
            _issueNo = issueNo; _saving = false; _dirty = false;
            for (var i = 0; i < issuableLines.length; i++) { issuableLines[i].savedLineSerial = i + 1; }
          });
          _showSnack('Material Issue $issueNo saved.', color: AppColors.positive);
        }
      }
      return true;
    } catch (e, st) {
      AppLogger.error('MaterialIssueSave', e, st);
      if (mounted) setState(() { _saving = false; _actionError = ErrorPresenter.format(e, action: 'save this material issue'); });
      return false;
    }
  }

  String _productCode(String display) {
    final m = RegExp(r'^\[(.*?)\] ').firstMatch(display);
    return m?.group(1) ?? '';
  }

  String _productName(String display) =>
      display.contains('] ') ? display.substring(display.indexOf('] ') + 2) : display;

  Future<void> _approveIssue() async {
    final phone = Responsive.isMobile(context);
    if (_busy) return;
    if (phone && (_isNew || !canApprove || _status != 'DRAFT' ||
        (ref.read(sessionProvider)?.offlineMode ?? false))) {
      return;
    }
    if (_issueNo == null) {
      final saved = await _saveDraft();
      if (!saved) return;
    }
    if (!mounted) return;
    if (_issueDate.isAfter(DateTime.now())) {
      _showSnack('Issue date cannot be in the future.', color: AppColors.negative);
      return;
    }
    // Approving a saved draft never passes through Save, so the known
    // problems are checked here too, before anything is confirmed. The
    // server still checks live stock for changes made by someone else.
    final problem = _approvalProblem();
    if (problem != null) { _showSnack(problem, color: AppColors.negative); return; }

    // Plain if/else: the dialog's context is never used after an await.
    final bool? confirmed;
    if (phone) {
      confirmed = await _confirmApproval();
    } else {
      confirmed = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('Approve Material Issue'),
          content: const Text('Once approved, stock will be reduced and the Consumption Expense/Stock entry will be posted to Finance. This issue can no longer be edited. Continue?'),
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
        issueNo: _issueNo!, issueDate: _fmtDate(_issueDate), approvedBy: session.userId,
      );
      if (mounted) {
        setState(() => _status = 'APPROVED');
        _showSnack('Material Issue $_issueNo approved.', color: AppColors.positive);
        await _init();
      }
    } catch (e, st) {
      AppLogger.error('MaterialIssueApprove', e, st);
      if (mounted) setState(() { _actionError = ErrorPresenter.format(e, action: 'approve this material issue'); });
    } finally {
      if (mounted) setState(() => _approving = false);
    }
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
      'issue_no':      _issueNo ?? '',
      'issue_date':    _displayDate(_issueDate),
      'status':        _status,
      'location_name': _locationName ?? '',
      'remarks':       _remarksCtrl.text,
    },
    'lines': _lines.map((l) => {
      'product_name':          l.productDisplay.contains('] ') ? l.productDisplay.split('] ').last : l.productDisplay,
      'source_requisition_no': l.sourceRequisitionNo,
      'issue_qty':             l.baseQty,
      'department_name':       l.departmentLabel ?? '',
      'area_name':             l.consumptionAreaLabel ?? '',
    }).toList(),
    'signatures': {
      'prepared_by': _preparedByName,
      'authorised_by': _authorisedByName,
    },
  };

  Future<void> _printIssue() async {
    if (_issueNo == null) return;
    setState(() => _printing = true);
    try {
      final company  = await ref.read(companyDetailsProvider.future) ?? <String, dynamic>{};
      final template = await ref.read(printTemplateProvider('MATERIAL_ISSUE').future);
      final document = _buildPrintDocument(company);
      final session = ref.read(sessionProvider);
      await PrintEngine.printDocument(
        template: template,
        document: document,
        filename: '$_issueNo.pdf',
        printedByName: session?.fullName,
        printedOn: DateTime.now(),
      );
    } catch (e, st) {
      AppLogger.error('MaterialIssuePrint', e, st);
      if (mounted) _showSnack(ErrorPresenter.format(e, action: 'print this material issue'), color: AppColors.negative);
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
      onPressed: _printing || _busy ? null : _printIssue,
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

    // Title/subtitle/status-badge/Print now live in the shared TopBar via
    // ScreenHeaderMixin — see CLAUDE.md's "Screen header" pattern. Save/
    // Approve stay here as a slim body row.
    refreshScreenHeader();
    // AppShell already owns the mobile offline banner.
    if (isMobile) {
      final location = _locationName ??
          ref.watch(accessibleLocationsProvider).valueOrNull
              ?.where((l) => l['id'] == _locationId).firstOrNull?['location_name'] as String? ??
          '';
      return _IssuePhone(page: this, save: canSave, approve: showApprove, loose: showLooseQty, location: location);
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
                    _buildRequisitionPickerCard(locked),
                    const SizedBox(height: 16),
                    _buildLinesCard(locked, showLooseQty, isMobile),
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
    // Date locks once the document has a real number too, not just once
    // approved — a saved DRAFT's date should not be silently changeable
    // after the fact (real bug reported live).
    final dateLocked = locked || _issueNo != null;

    final issueNoField = SakalFieldCard.readOnly(label: 'Issue No', value: _issueNo ?? '(auto on save)');
    final issueDateField = SakalFieldCard(
      label: 'Issue Date', required: true, editable: !locked,
      child: InkWell(
        onTap: dateLocked ? null : () => _pickDate(_issueDate, (d) => setState(() => _issueDate = d)),
        child: Row(children: [
          Expanded(child: Text(_displayDate(_issueDate), style: style)),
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
        child: SakalFieldRow(isMobile: isMobile, spans: const [3, 3, 6], children: [issueNoField, issueDateField, remarksField]),
      ),
    );
  }

  Widget _buildRequisitionPickerCard(bool locked) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: const BorderSide(color: AppColors.border)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Fulfillable Requisitions', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
          const SizedBox(height: 4),
          const Text('Approved or partially-issued requisitions at this location.', style: TextStyle(fontSize: 11, color: AppColors.textSecondary)),
          const SizedBox(height: 12),
          if (_locationId == null)
            const Text('Set a From Location first.', style: TextStyle(fontSize: 12, color: AppColors.textSecondary))
          else if (_pendingRequisitions.isEmpty)
            const Text('No fulfillable requisitions at this location.', style: TextStyle(fontSize: 12, color: AppColors.textSecondary))
          else
            ..._pendingRequisitions.map((r) {
              final key = _reqKey(r);
              return CheckboxListTile(
                dense: true, contentPadding: EdgeInsets.zero, controlAffinity: ListTileControlAffinity.leading,
                value: _selectedRequisitionKeys.contains(key),
                onChanged: locked ? null : (v) => _toggleRequisition(r, v ?? false),
                title: Text(r['requisition_no'] as String, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                subtitle: Text('${r['requisition_date']} · ${r['requested_by'] ?? ''} · ${r['status']}',
                    style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
              );
            }),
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
          const Text('Issue Lines', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
          const SizedBox(height: 4),
          const Text('Remaining requested quantity is pre-filled — reduce or zero a line you\'re not issuing yet.',
              style: TextStyle(fontSize: 11, color: AppColors.textSecondary)),
          const SizedBox(height: 12),
          if (_lines.isEmpty)
            const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('No lines yet — pick a requisition above.', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)))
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
  // lines up column-for-column with the data. Template:
  // sales_invoice_entry_screen.dart's _buildLineItemsHeader.
  Widget _buildLinesHeader(bool showLooseQty) {
    return SakalTableHeaderBar(cells: [
      Expanded(flex: 3, child: SakalTableHeaderBar.label('Product')),
      const SizedBox(width: 8),
      Expanded(flex: 2, child: SakalTableHeaderBar.label('Source Requisition')),
      const SizedBox(width: 8),
      Expanded(flex: 2, child: SakalTableHeaderBar.label('Department / Area')),
      const SizedBox(width: 8),
      SizedBox(width: 70, child: SakalTableHeaderBar.label('Unit')),
      const SizedBox(width: 8),
      SizedBox(width: 110, child: SakalTableHeaderBar.label(showLooseQty ? 'Issue Qty Pack' : 'Issue Qty')),
      if (showLooseQty) ...[const SizedBox(width: 8), SizedBox(width: 110, child: SakalTableHeaderBar.label('Issue Qty Loose'))],
      const SizedBox(width: 40), // reserves the delete-icon column's width
    ]);
  }

  Widget _buildLineCard(_IssueLineRow row, bool locked, bool showLooseQty, bool isMobile) {
    final isCompact = ref.watch(isCompactDensityProvider);
    const bare  = SakalFieldCard.bareDecoration;
    final style = SakalFieldCard.valueTextStyle(isCompact);

    final productField = SakalFieldCard.readOnly(label: 'Product', value: row.productDisplay.isEmpty ? '—' : row.productDisplay, showLabel: isMobile);
    final sourceField = SakalFieldCard.readOnly(
      label: 'Source Requisition',
      value: 'Req ${row.sourceRequisitionNo} · Remaining ${row.requisitionRemainingQty.toStringAsFixed(2)}${row.uomLabel != null ? ' ${row.uomLabel}' : ''}',
      showLabel: isMobile,
    );
    final deptAreaField = SakalFieldCard.readOnly(
      label: 'Department / Area',
      value: '${row.departmentLabel ?? '—'} / ${row.consumptionAreaLabel ?? '—'}',
      showLabel: isMobile,
    );
    final unitField = SakalFieldCard.readOnly(label: 'Unit', value: row.uomLabel ?? '—', showLabel: isMobile);
    final qtyPackField = SakalFieldCard(
      label: showLooseQty ? 'Issue Qty Pack' : 'Issue Qty', editable: !locked,
      showLabel: isMobile,
      child: TextFormField(
        controller: row.qtyPackCtrl, enabled: !locked,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: bare, style: style,
        onChanged: (_) => setState(() {}),
      ),
    );
    final qtyLooseField = SakalFieldCard(
      label: 'Issue Qty Loose', editable: !locked,
      showLabel: isMobile,
      child: TextFormField(
        controller: row.qtyLooseCtrl, enabled: !locked,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: bare, style: style,
        onChanged: (_) => setState(() {}),
      ),
    );

    final batchSerialBody = (row.isBatchTracked || row.isSerialTracked) ? _buildBatchSerialEditor(row, locked, isMobile) : null;

    // Desktop — a continuous row under _buildLinesHeader's dark bar, same
    // left-to-right column order/widths as that header (see the "Line-items
    // grid" mandatory pattern in CLAUDE.md).
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.border))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(flex: 3, child: productField),
          const SizedBox(width: 8),
          Expanded(flex: 2, child: sourceField),
          const SizedBox(width: 8),
          Expanded(flex: 2, child: deptAreaField),
          const SizedBox(width: 8),
          SizedBox(width: 70, child: unitField),
          const SizedBox(width: 8),
          SizedBox(width: 110, child: qtyPackField),
          if (showLooseQty) ...[const SizedBox(width: 8), SizedBox(width: 110, child: qtyLooseField)],
          SizedBox(
            width: 40,
            child: locked ? null : IconButton(icon: const Icon(Icons.close, size: 18), onPressed: () => _removeLine(row), tooltip: 'Remove line'),
          ),
        ]),
        if (batchSerialBody != null) Padding(padding: const EdgeInsets.only(top: 8), child: batchSerialBody),
      ]),
    );
  }

  Widget _buildBatchSerialEditor(_IssueLineRow row, bool locked, bool isMobile) {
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
              onChanged: (_) => setState(() {}),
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
      decoration: BoxDecoration(color: AppColors.background, borderRadius: BorderRadius.circular(6), border: Border.all(color: AppColors.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text(isBatch ? 'Select Batches to Issue' : 'Select Serial Numbers to Issue',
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
                    child: const Text('Material Consumption Voucher', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.primary)),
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
