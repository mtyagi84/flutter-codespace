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
import '../../../master/data/models/item_category_model.dart';
import '../../../master/data/models/product_model.dart';
import '../../../master/presentation/providers/item_categories_providers.dart';
import '../../domain/repositories/stock_count_repository.dart';
import '../providers/stock_count_providers.dart';

part 'stock_count_phone.dart';

/// A NEW batch being physically found — pure free-text new-lot entry
/// (GRN-style), same shape regardless of whether the system already knows
/// this lot. Deliberately NO existing-lot candidate picker anywhere in
/// this screen — Stock Count is a blind count, so nothing here may show
/// what the system currently expects.
class _NewBatchEntry implements DisposableRow {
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

class _NewSerialEntry implements DisposableRow {
  final TextEditingController serialCtrl = TextEditingController();
  @override
  void dispose() => serialCtrl.dispose();
}

/// One row per product in the worksheet's fixed scope. is_counted is the
/// authoritative "row touched" flag — untouched rows stay is_counted=false
/// forever, never silently treated as a confirmed-zero count.
class _WorksheetRow implements DisposableRow {
  final String productId;
  final String productCode;
  final String productName;
  final String trackingType;
  final String? uomId;
  final String? uomLabel;
  final double  uomConversionFactor;
  final String? catalogBarcode;    // product master's own barcode — scan-MATCH key only, never saved as-is
  final String? catalogPartNumber; // product master's own part number — scan-MATCH key only, never saved as-is

  bool isCounted = false;
  // Counted only because a batch/serial row was added — removing the last
  // such row makes the product uncounted again, never a silent zero.
  bool countedByRows = false;
  String? scannedCode; // the code the counter actually scanned to reach this row, if any — this is what gets saved for traceability
  final TextEditingController qtyPackCtrl  = TextEditingController(text: '0');
  final TextEditingController qtyLooseCtrl = TextEditingController(text: '0');
  final List<_NewBatchEntry>  batches = [];
  final List<_NewSerialEntry> serials = [];
  final GlobalKey rowKey = GlobalKey();
  bool highlighted = false;

  _WorksheetRow({
    required this.productId,
    required this.productCode,
    required this.productName,
    required this.trackingType,
    this.uomId,
    this.uomLabel,
    this.uomConversionFactor = 1,
    this.catalogBarcode,
    this.catalogPartNumber,
    this.scannedCode,
  });

  bool get isBatchTracked  => trackingType == 'BATCH' || trackingType == 'BATCH_WITH_EXPIRY';
  bool get isSerialTracked => trackingType == 'SERIAL';

  double get qtyPack  => QuantityText.value(qtyPackCtrl.text);
  double get qtyLoose => QuantityText.value(qtyLooseCtrl.text);

  double get baseQty {
    if (isBatchTracked) return batches.fold(0.0, (s, b) => s + b.qtyPack * uomConversionFactor + b.qtyLoose);
    // Only serial numbers actually entered count — the same rows the save sends.
    if (isSerialTracked) return serials.where((s) => s.serialCtrl.text.trim().isNotEmpty).length.toDouble();
    return qtyPack * uomConversionFactor + qtyLoose;
  }

  @override
  void dispose() {
    qtyPackCtrl.dispose(); qtyLooseCtrl.dispose();
    for (final b in batches) { b.dispose(); }
    for (final s in serials) { s.dispose(); }
  }
}

class StockCountEntryScreen extends ConsumerStatefulWidget {
  final String? editCountNo;
  final String? editCountDate;
  const StockCountEntryScreen({super.key, this.editCountNo, this.editCountDate});

  @override
  ConsumerState<StockCountEntryScreen> createState() => _StockCountEntryScreenState();
}

class _StockCountEntryScreenState extends ConsumerState<StockCountEntryScreen>
    with ScreenPermissionMixin<StockCountEntryScreen>, ScreenHeaderMixin<StockCountEntryScreen>,
        DeferredRowDisposal<StockCountEntryScreen> {
  @override String get screenName => RouteNames.stockCount;

  @override
  ScreenHeaderInfo buildScreenHeader() {
    final locked = _status != 'DRAFT';
    final statusColor = _status == 'SUBMITTED' ? AppColors.secondary : AppColors.positive;
    final showDesktopActions = !Responsive.isMobile(context);
    final canSaveNow = _status == 'DRAFT' && (_isNew ? canAdd : canEdit) && _hasStarted;
    // Submit goes to the server; a count kept offline is saved and sent later.
    final canSubmitNow = _status == 'DRAFT' && canApprove && _hasStarted &&
        !(ref.read(sessionProvider)?.offlineMode ?? false);
    return ScreenHeaderInfo(
      title: showDesktopActions
          ? (_countNo != null ? 'Stock Count · $_countNo' : 'New Stock Count')
          : (_countNo ?? 'New stock count'),
      subtitle: !showDesktopActions && !_isNew
          ? (_status == 'DRAFT' ? 'Stock count · Draft' : 'Stock count')
          : locked ? null : (_countNo != null ? 'Draft' : 'Unsaved draft'),
      mobileBackgroundColor: pine,
      badgeText: locked ? _status : null,
      badgeColor: locked ? statusColor : null,
      trailingBadge: _countNo != null ? PendingSyncBadge(documentType: 'STOCK_COUNT', documentId: _countNo!) : null,
      actions: showDesktopActions
          ? [
              if (_countNo != null) _buildPrintButton(),
              if (canSaveNow)
                SakalHeaderActionButton(
                  label: 'Save Draft', icon: Icons.save_outlined, kind: SakalActionKind.save,
                  loading: _saving, onPressed: _saving ? null : () => _saveDraft(),
                ),
              if (canSubmitNow)
                SakalHeaderActionButton(
                  label: 'Submit', icon: Icons.task_alt, kind: SakalActionKind.save,
                  loading: _submitting, onPressed: _submitting ? null : _submitCount,
                ),
            ]
          : const [],
    );
  }

  @override
  void refreshScreenHeader() {
    if (mounted && ModalRoute.of(context)?.isCurrent != false) super.refreshScreenHeader();
  }

  StockCountRepository get _ds => ref.read(stockCountRepositoryProvider);

  String?  _countNo;
  DateTime _countDate = DateTime.now();
  String   _status = 'DRAFT';
  String?  _locationId;
  String?  _categoryId;
  String   _categoryDisplay = '';
  String?  _natureFilter;
  final _remarksCtrl = TextEditingController();
  final _scanCtrl = TextEditingController();
  final _searchCtrl = TextEditingController();
  final _scrollController = ScrollController();

  List<Map<String, dynamic>> _locations = [];
  List<ItemCategoryModel> _categories = [];
  Map<String, String> _categoryPaths = {};
  List<Map<String, dynamic>> _users = [];
  final List<_WorksheetRow> _lines = [];

  // Resolved once in _init (against _users, already loaded before it) —
  // print's "Prepared By"/"Authorised Signatory" data supply. Stock Count
  // has no approve step of its own (only Submit), so authorised_by binds
  // to submitted_by — the closest equivalent on this document.
  String? _preparedByName;
  String? _authorisedByName;

  bool    _loading = true;
  bool    _starting = false;
  String? _error;
  String? _actionError;
  bool    _saving = false;
  bool    _submitting = false;
  bool    _printing = false;
  String  _search = '';

  bool get _isNew => _countNo == null;
  bool get _hasStarted => _lines.isNotEmpty;

  bool _selecting = false;
  bool _alertOpen = false;
  bool _dirty = false;
  String _phoneFilter = 'ALL'; // ALL | TODO | DONE
  _WorksheetRow? _focusRow;    // the product the counter just scanned or picked
  void _updatePhone(VoidCallback update) => setState(update);
  bool get _busy => _saving || _submitting || _starting || _selecting;
  bool get _editable => _status == 'DRAFT' && (_isNew ? canAdd : canEdit);

  static const double _kEstimatedRowHeight = 64;

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(() => setState(() => _search = _searchCtrl.text.trim().toLowerCase()));
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  @override
  void dispose() {
    _remarksCtrl.dispose();
    _scanCtrl.dispose();
    _searchCtrl.dispose();
    _scrollController.dispose();
    for (final l in _lines) { l.dispose(); }
    disposeDeferredRows();
    super.dispose();
  }

  Future<void> _init() async {
    final session = ref.read(sessionProvider)!;
    // Re-running after Submit must reload a count created in this session.
    final existing = widget.editCountNo ?? _countNo;
    final existingDate = widget.editCountDate ?? (_countNo != null ? _fmtDate(_countDate) : null);
    setState(() { _loading = true; _error = null; });
    try {
      if (existing == null) _locationId = session.locationId;
      _locations  = onlyAccessibleLocations(
          await _ds.getLocations(clientId: session.clientId, companyId: session.companyId),
          await ref.read(accessibleLocationsProvider.future));
      _categories = await ref.read(itemCategoriesRepositoryProvider).getCategories(clientId: session.clientId, companyId: session.companyId);
      _categoryPaths = _buildCategoryPaths(_categories);
      _users = await _ds.getUsers(clientId: session.clientId, companyId: session.companyId);
      if (!mounted) return;

      if (existing != null) {
        final header = await _ds.getHeader(
          clientId: session.clientId, companyId: session.companyId,
          countNo: existing, countDate: existingDate,
        );
        if (!mounted) return;
        if (header == null && Responsive.isMobile(context)) {
          throw StateError('This stock count could not be found.');
        }
        if (header != null) {
          _countNo      = header['count_no'] as String;
          _countDate    = DateTime.parse(header['count_date'] as String);
          _status       = header['status'] as String;
          _locationId   = header['location_id'] as String?;
          _categoryId   = header['category_filter_id'] as String?;
          _natureFilter = header['nature_filter'] as String?;
          _remarksCtrl.text = header['remarks'] as String? ?? '';
          if (_categoryId != null) _categoryDisplay = _categoryPaths[_categoryId] ?? '';
          _preparedByName   = _resolveUserName(header['created_by'] as String?);
          _authorisedByName = _resolveUserName(header['submitted_by'] as String?);

          final savedLines = await _ds.getLines(
            clientId: session.clientId, companyId: session.companyId,
            countNo: _countNo!, countDate: _fmtDate(_countDate),
          );
          if (!mounted) return;
          for (final l in _lines) { deferRowDisposal(l); }
          _lines.clear();
          _focusRow = null;
          for (final sl in savedLines) {
            final product = sl['product'] as Map<String, dynamic>?;
            final uom     = sl['uom'] as Map<String, dynamic>?;
            final row = _WorksheetRow(
              productId: sl['product_id'] as String,
              productCode: product?['product_code'] as String? ?? '',
              productName: product?['product_name'] as String? ?? '',
              trackingType: product?['tracking_type'] as String? ?? 'NONE',
              uomId: sl['uom_id'] as String?,
              uomLabel: uom?['description'] as String?,
              uomConversionFactor: (sl['uom_conversion_factor'] as num? ?? 1).toDouble(),
              catalogBarcode: product?['barcode'] as String?,
              catalogPartNumber: product?['part_number'] as String?,
              scannedCode: (sl['barcode'] as String?)?.isEmpty == true ? null : sl['barcode'] as String?,
            )..isCounted = sl['is_counted'] as bool? ?? false;
            row.qtyPackCtrl.text  = ((sl['counted_qty_pack'] as num?) ?? 0).toString();
            row.qtyLooseCtrl.text = ((sl['counted_qty_loose'] as num?) ?? 0).toString();
            _lines.add(row);

            if (row.isCounted && (row.isBatchTracked || row.isSerialTracked)) {
              unawaited(_loadSavedBatchSerial(row, (sl['serial_no'] as num).toInt()));
            }
          }
        }
      }

      if (mounted) setState(() { _loading = false; _dirty = false; });
    } catch (e, st) {
      AppLogger.error('StockCountLoad', e, st);
      if (mounted) setState(() { _loading = false; _error = ErrorPresenter.format(e, action: 'load this stock count'); });
    }
  }

  Future<void> _loadSavedBatchSerial(_WorksheetRow row, int lineSerial) async {
    final session = ref.read(sessionProvider)!;
    try {
      if (row.isBatchTracked) {
        final saved = await _ds.getLineBatches(
          clientId: session.clientId, companyId: session.companyId,
          countNo: _countNo!, countDate: _fmtDate(_countDate), lineSerial: lineSerial,
        );
        final rows = saved.map((b) {
          final r = _NewBatchEntry()
            ..batchNoCtrl.text = b['batch_no'] as String? ?? ''
            ..expiryDate = b['expiry_date'] != null ? DateTime.tryParse(b['expiry_date'] as String) : null
            ..manufacturingDate = b['manufacturing_date'] != null ? DateTime.tryParse(b['manufacturing_date'] as String) : null;
          r.qtyPackCtrl.text = ((b['qty_pack'] as num?) ?? 0).toString();
          r.qtyLooseCtrl.text = ((b['qty_loose'] as num?) ?? 0).toString();
          return r;
        }).toList();
        if (!mounted || !_lines.contains(row)) { for (final b in rows) { b.dispose(); } return; }
        setState(() => row.batches.addAll(rows));
      } else if (row.isSerialTracked) {
        final saved = await _ds.getLineSerials(
          clientId: session.clientId, companyId: session.companyId,
          countNo: _countNo!, countDate: _fmtDate(_countDate), lineSerial: lineSerial,
        );
        final rows = saved.map((s) => _NewSerialEntry()..serialCtrl.text = s['serial_no'] as String? ?? '').toList();
        if (!mounted || !_lines.contains(row)) { for (final s in rows) { s.dispose(); } return; }
        setState(() => row.serials.addAll(rows));
      }
    } catch (e, st) {
      AppLogger.error('StockCountLoadSavedBatchSerial', e, st);
      if (mounted) _showSnack(ErrorPresenter.format(e, action: 'load batch/serial data for "${row.productName}"'), color: AppColors.negative);
    }
  }

  Map<String, String> _buildCategoryPaths(List<ItemCategoryModel> cats) {
    final byId = {for (final c in cats) if (c.id != null) c.id!: c};
    String path(String id) {
      final c = byId[id];
      if (c == null) return '';
      if (c.parentId == null) return c.categoryName;
      final p = path(c.parentId!);
      return p.isEmpty ? c.categoryName : '$p › ${c.categoryName}';
    }
    return {for (final c in cats) if (c.id != null) c.id!: path(c.id!)};
  }

  Future<void> _startCount() async {
    if (_busy || !_editable || _hasStarted) return;
    if (_locationId == null) { _showSnack('Select a Store/Location.', color: AppColors.negative); return; }
    final session = ref.read(sessionProvider)!;
    setState(() => _starting = true);
    try {
      final products = await _ds.getEligibleProducts(
        clientId: session.clientId, companyId: session.companyId,
        categoryId: _categoryId, nature: _natureFilter,
      );
      if (products.isEmpty) {
        if (mounted) { _showSnack('No products match this filter.', color: AppColors.negative); setState(() => _starting = false); }
        return;
      }
      if (!mounted) return;
      for (final l in _lines) { deferRowDisposal(l); }
      _lines.clear();
      for (final p in products) {
        final uom = p['uom'] as Map<String, dynamic>?;
        _lines.add(_WorksheetRow(
          productId: p['product_id'] as String,
          productCode: p['product_code'] as String? ?? '',
          productName: p['product_name'] as String? ?? '',
          trackingType: p['tracking_type'] as String? ?? 'NONE',
          uomId: p['base_uom_id'] as String?,
          // fn_stock_count_eligible_products returns the unit as uom_label.
          uomLabel: (p['uom_label'] ?? uom?['description']) as String?,
          catalogBarcode: p['barcode'] as String?,
          catalogPartNumber: p['part_number'] as String?,
        ));
      }
      // _saveDraft refuses while busy, so _starting drops first.
      setState(() => _starting = false);
      final saved = await _saveDraft(showSnack: false);
      if (mounted) {
        if (saved) _showSnack('Count started with ${_lines.length} product(s) in scope.', color: AppColors.positive);
      }
    } catch (e, st) {
      AppLogger.error('StockCountStart', e, st);
      if (mounted) { setState(() => _starting = false); _showSnack(ErrorPresenter.format(e, action: 'start this count'), color: AppColors.negative); }
    }
  }

  void _addNewBatch(_WorksheetRow row) => setState(() { row.batches.add(_NewBatchEntry()); _countByRows(row); });
  void _removeNewBatch(_WorksheetRow row, _NewBatchEntry b) {
    setState(() { row.batches.remove(b); _uncountIfEmpty(row); });
    deferRowDisposal(b);
  }
  void _addNewSerial(_WorksheetRow row) => setState(() { row.serials.add(_NewSerialEntry()); _countByRows(row); });

  void _countByRows(_WorksheetRow row) {
    if (row.isCounted) return;
    row.isCounted = true;
    row.countedByRows = true;
  }

  /// Back to "not counted" when the rows that made it counted are all gone.
  /// An explicit None found or an earlier count stays counted.
  void _uncountIfEmpty(_WorksheetRow row) {
    if (row.countedByRows && row.batches.isEmpty && row.serials.isEmpty) {
      row.isCounted = false;
      row.countedByRows = false;
    }
  }
  void _removeNewSerial(_WorksheetRow row, _NewSerialEntry s) {
    setState(() { row.serials.remove(s); _uncountIfEmpty(row); });
    deferRowDisposal(s);
  }

  void _markCountedNoneFound(_WorksheetRow row) => setState(() {
    row.isCounted = true;
    row.countedByRows = false;
    row.batches.forEach(deferRowDisposal);
    row.serials.forEach(deferRowDisposal);
    row.batches.clear();
    row.serials.clear();
    row.qtyPackCtrl.text = '0';
    row.qtyLooseCtrl.text = '0';
  });

  // ── Scan-to-jump — local lookup only, never a remote call. The worksheet
  //    is a closed universe once started (blind count). ────────────────────
  Future<void> _onScanSubmitted(String raw) async {
    final code = raw.trim();
    if (code.isEmpty) return;
    final matches = _lines.where((l) => l.catalogBarcode == code || l.catalogPartNumber == code).toList();
    if (matches.isEmpty) {
      _showSnack('Product not in this count\'s scope: "$code".', color: AppColors.negative);
      _scanCtrl.clear();
      return;
    }
    final row = matches.first;
    final index = _lines.indexOf(row);
    setState(() { row.highlighted = true; row.scannedCode = code; });
    if (_scrollController.hasClients) {
      unawaited(_scrollController.animateTo(
        (index * _kEstimatedRowHeight).clamp(0, _scrollController.position.maxScrollExtent),
        duration: const Duration(milliseconds: 300), curve: Curves.easeInOut,
      ));
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = row.rowKey.currentContext;
      if (ctx != null) Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 200));
    });
    Timer(const Duration(seconds: 2), () { if (mounted) setState(() => row.highlighted = false); });
    _scanCtrl.clear();
  }

  List<_WorksheetRow> get _filteredLines {
    if (_search.isEmpty) return _lines;
    return _lines.where((l) => l.productCode.toLowerCase().contains(_search) || l.productName.toLowerCase().contains(_search)).toList();
  }

  Future<bool> _saveDraft({bool showSnack = true}) async {
    if (_busy || !_editable) return false;
    final badNumber = QuantityText.problem([
      for (final l in _lines.where((l) => l.isCounted)) ...[
        ('Counted pack', '[${l.productCode}] ${l.productName}', l.qtyPackCtrl.text),
        ('Counted loose', '[${l.productCode}] ${l.productName}', l.qtyLooseCtrl.text),
        for (final b in l.batches) ...[
          ('Batch pack quantity', '[${l.productCode}] ${l.productName}', b.qtyPackCtrl.text),
          ('Batch loose quantity', '[${l.productCode}] ${l.productName}', b.qtyLooseCtrl.text),
        ],
      ],
    ]);
    if (badNumber != null) { _showSnack(badNumber, color: AppColors.negative); return false; }
    if (_locationId == null) { _showSnack('Select a Store/Location.', color: AppColors.negative); return false; }
    if (_lines.isEmpty) { _showSnack('Start a count first.', color: AppColors.negative); return false; }
    final problem = _lotError();
    if (problem != null) { _showSnack(problem, color: AppColors.negative); return false; }

    setState(() { _saving = true; _actionError = null; });
    final session = ref.read(sessionProvider)!;
    try {
      final batches = <Map<String, dynamic>>[];
      final serials = <Map<String, dynamic>>[];
      for (var i = 0; i < _lines.length; i++) {
        final l = _lines[i];
        final lineSerial = i + 1;
        if (!l.isCounted) continue;
        if (l.isBatchTracked) {
          for (final b in l.batches.where((b) => (b.qtyPack * l.uomConversionFactor + b.qtyLoose) > 0)) {
            batches.add({
              'line_serial': lineSerial, 'batch_no': b.batchNoCtrl.text.trim(),
              'expiry_date': b.expiryDate != null ? _fmtDate(b.expiryDate!) : null,
              'manufacturing_date': b.manufacturingDate != null ? _fmtDate(b.manufacturingDate!) : null,
              'qty_pack': b.qtyPack, 'qty_loose': b.qtyLoose, 'base_qty': b.qtyPack * l.uomConversionFactor + b.qtyLoose,
            });
          }
        } else if (l.isSerialTracked) {
          for (final s in l.serials.where((s) => s.serialCtrl.text.trim().isNotEmpty)) {
            serials.add({'line_serial': lineSerial, 'serial_no': s.serialCtrl.text.trim()});
          }
        }
      }

      final header = {
        'client_id':          session.clientId,
        'company_id':         session.companyId,
        'location_id':        _locationId,
        'count_no':           _countNo,
        'count_date':         _fmtDate(_countDate),
        'category_filter_id': _categoryId,
        'nature_filter':      _natureFilter,
        'remarks':            _remarksCtrl.text.trim(),
      };
      final lines = _lines.asMap().entries.map((e) => {
        'serial_no':              e.key + 1,
        'product_id':             e.value.productId,
        'uom_id':                 e.value.uomId,
        'uom_conversion_factor':  e.value.uomConversionFactor,
        'is_counted':             e.value.isCounted,
        'counted_qty_pack':       e.value.isCounted ? e.value.qtyPack : null,
        'counted_qty_loose':      e.value.isCounted ? e.value.qtyLoose : null,
        'counted_base_qty':       e.value.isCounted ? e.value.baseQty : null,
        'barcode':                e.value.scannedCode ?? '',
      }).toList();

      final repository = _ds;
      if (session.offlineMode) {
        // queueDraft re-uses the pending entry when a LOCAL draft is saved
        // again, instead of queueing a second copy of the whole worksheet.
        final localId = await ref.read(syncEngineProvider).queueDraft(
          documentType: 'STOCK_COUNT',
          numberField:  'count_no',
          endpoint:     '/rpc/fn_save_stock_count',
          payload:      {'p_header': header, 'p_lines': lines, 'p_batches': batches, 'p_serials': serials, 'p_user_id': session.userId},
          cache: (id) => repository.cacheStockCountLocally(effectiveCountNo: id, header: header, lines: lines, batches: batches, serials: serials),
        );
        if (mounted) {
          setState(() { _countNo = localId; _saving = false; _dirty = false; });
          if (showSnack) _showSnack('Saved offline — will sync when online.', color: AppColors.secondary);
          return true;
        }
      } else {
        final countNo = await repository.save(header: header, lines: lines, batches: batches, serials: serials, userId: session.userId);
        unawaited(repository.cacheStockCountLocally(effectiveCountNo: countNo, header: header, lines: lines, batches: batches, serials: serials));
        if (mounted) {
          setState(() { _countNo = countNo; _saving = false; _dirty = false; });
          if (showSnack) _showSnack('Stock Count $countNo saved.', color: AppColors.positive);
        }
      }
      return true;
    } catch (e, st) {
      AppLogger.error('StockCountSave', e, st);
      if (mounted) setState(() { _saving = false; _actionError = ErrorPresenter.format(e, action: 'save this stock count'); });
      return false;
    }
  }

  /// A found batch needs its number, and one serial can only be found once.
  String? _lotError() {
    for (final l in _lines.where((l) => l.isCounted)) {
      final name = '[${l.productCode}] ${l.productName}';
      if (l.isBatchTracked && l.batches.any((b) =>
          b.batchNoCtrl.text.trim().isEmpty && b.qtyPack * l.uomConversionFactor + b.qtyLoose > 0)) {
        return 'Enter a batch number for every batch of "$name".';
      }
      if (l.isSerialTracked) {
        if (l.serials.any((s) => s.serialCtrl.text.trim().isEmpty)) {
          return 'Enter a serial number in every serial row of "$name", or remove the empty row.';
        }
        final typed = l.serials.map((s) => s.serialCtrl.text.trim()).where((s) => s.isNotEmpty).toList();
        if (typed.toSet().length != typed.length) return 'Serial numbers for "$name" must be different.';
      }
    }
    return null;
  }

  Future<void> _submitCount() async {
    final phone = Responsive.isMobile(context);
    if (_busy) return;
    if (ref.read(sessionProvider)?.offlineMode ?? false) {
      _showSnack('Submit needs a connection. Save the count now and submit it when you are back online.', color: AppColors.negative);
      return;
    }
    // On a phone the counter confirms first, then the count saves and submits.
    if (phone && await _confirmSubmit() != true) return;
    if (!mounted) return;
    // A user who may submit but not edit submits the saved count as it is;
    // their fields are locked, so there is nothing unsaved to lose.
    if (_editable) {
      final saved = await _saveDraft(showSnack: false);
      if (!saved) return;
    } else if (_isNew) {
      _showSnack('Save this count before submitting it. You do not have permission to create a count.', color: AppColors.negative);
      return;
    }
    if (_countNo == null) return;
    if (!mounted) return;

    final confirmed = phone ? true : await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Submit Stock Count'),
        content: const Text('Once submitted, this count can no longer be edited. A manager will review it together with any other counts of this location. Continue?'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context, rootNavigator: true).pop(false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.of(context, rootNavigator: true).pop(true),
            style: FilledButton.styleFrom(backgroundColor: AppColors.secondary),
            child: const Text('Submit'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    final session = ref.read(sessionProvider)!;
    setState(() { _submitting = true; _actionError = null; });
    try {
      await _ds.submit(clientId: session.clientId, companyId: session.companyId, countNo: _countNo!, countDate: _fmtDate(_countDate), userId: session.userId);
      if (mounted) {
        setState(() => _status = 'SUBMITTED');
        _showSnack('Stock Count $_countNo submitted.', color: AppColors.positive);
        await _init();
      }
    } catch (e, st) {
      AppLogger.error('StockCountSubmit', e, st);
      if (mounted) setState(() { _actionError = ErrorPresenter.format(e, action: 'submit this stock count'); });
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  String _locationLabel(String? id) {
    if (id == null) return '';
    final match = _locations.where((l) => l['id'] == id).toList();
    return match.isNotEmpty ? match.first['location_name'] as String? ?? '' : '';
  }

  // _users is loaded once in _init() (getUsers, id+full_name) — reused here
  // rather than a fresh query, same as every other UUID->name resolution
  // already done on this screen.
  String? _resolveUserName(String? userId) {
    if (userId == null) return null;
    return _users.where((u) => u['id'] == userId).firstOrNull?['full_name'] as String?;
  }

  Map<String, dynamic> _buildPrintDocument(Map<String, dynamic> company) => {
    'company': company,
    'header': {
      'count_no':   _countNo ?? '',
      'count_date': _displayDate(_countDate),
      'status':     _status,
      'location_name': _locationLabel(_locationId),
      'category':   _categoryDisplay,
      'remarks':    _remarksCtrl.text,
    },
    'lines': _lines.where((l) => l.isCounted).map((l) => {
      'product_name': '[${l.productCode}] ${l.productName}',
      'counted_qty':  l.baseQty,
    }).toList(),
    'signatures': {
      'prepared_by':   _preparedByName,
      'authorised_by': _authorisedByName,
    },
  };

  Future<void> _printCount() async {
    if (_countNo == null) return;
    setState(() => _printing = true);
    try {
      final company  = await ref.read(companyDetailsProvider.future) ?? <String, dynamic>{};
      final template = await ref.read(printTemplateProvider('STOCK_COUNT').future);
      final document = _buildPrintDocument(company);
      final session = ref.read(sessionProvider);
      await PrintEngine.printDocument(
        template: template,
        document: document,
        filename: '$_countNo.pdf',
        printedByName: session?.fullName,
        printedOn: DateTime.now(),
      );
    } catch (e, st) {
      AppLogger.error('StockCountPrint', e, st);
      if (mounted) _showSnack(ErrorPresenter.format(e, action: 'print this stock count'), color: AppColors.negative);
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
      onPressed: _printing || _busy ? null : _printCount,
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
    final showPartNo   = session?.enablePartNumber ?? false;
    final showScan     = showBarcode || showPartNo;

    final canSave     = _status == 'DRAFT' && (_isNew ? canAdd : canEdit);
    final showSubmit  = _status == 'DRAFT' && canApprove && _hasStarted && !isOffline;
    // Without edit rights nothing can be saved, so nothing may be changed.
    final locked      = _status != 'DRAFT' || !canSave;

    // Title/subtitle/status-badge/Print now live in the shared TopBar via
    // ScreenHeaderMixin — see CLAUDE.md's "Screen header" pattern. Save/
    // Submit stay here as a slim body row.
    refreshScreenHeader();
    // AppShell already owns the mobile offline banner.
    if (isMobile) {
      // The camera reads barcodes only; part numbers are found by search.
      return _CountPhone(page: this, save: canSave, submit: showSubmit, loose: showLooseQty, scan: showBarcode);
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
                    if (!_hasStarted && !locked)
                      Center(child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 40),
                        child: FilledButton.icon(
                          onPressed: _starting ? null : _startCount,
                          icon: _starting ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.play_arrow),
                          label: const Text('Start Count'),
                        ),
                      ))
                    else
                      _buildLinesCard(locked, showLooseQty, showScan, isMobile),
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
    final filtersLocked = locked || _hasStarted; // scope is fixed once the worksheet is built

    final countNoField = SakalFieldCard.readOnly(label: 'Count No', value: _countNo ?? '(auto on save)');
    final locationField = SakalFieldCard(
      label: 'Store / Location', required: true, editable: !filtersLocked,
      child: DropdownButtonFormField<String>(
        decoration: bare, isExpanded: true, isDense: true, itemHeight: null, style: style,
        initialValue: _locationId,
        items: _locations.map((l) => DropdownMenuItem(value: l['id'] as String,
            child: Text(l['location_name'] as String, overflow: TextOverflow.ellipsis, style: style))).toList(),
        onChanged: filtersLocked ? null : (v) => setState(() => _locationId = v),
      ),
    );
    final dateField = SakalFieldCard(
      label: 'Count Date', required: true, editable: !locked,
      child: InkWell(
        onTap: locked ? null : () => _pickDate(_countDate, (d) => setState(() => _countDate = d)),
        child: Row(children: [
          Expanded(child: Text(_displayDate(_countDate), style: style)),
          Icon(Icons.calendar_today_outlined, size: 15, color: locked ? AppColors.textDisabled : AppColors.primary),
        ]),
      ),
    );
    final categoryField = SakalFieldCard(
      label: 'Category (All if blank)', editable: !filtersLocked,
      child: SakalAutocomplete<ItemCategoryModel>(
        key: ValueKey('$_categoryId-$_categoryDisplay'),
        initialValue: TextEditingValue(text: _categoryDisplay),
        displayStringForOption: (c) => _categoryPaths[c.id] ?? c.categoryName,
        optionsBuilder: (v) {
          if (filtersLocked) return const [];
          if (v.text.isEmpty) return _categories;
          final s = v.text.toLowerCase();
          return _categories.where((c) => (_categoryPaths[c.id] ?? c.categoryName).toLowerCase().contains(s));
        },
        onSelected: (c) => setState(() { _categoryId = c.id; _categoryDisplay = _categoryPaths[c.id] ?? c.categoryName; }),
        enabled: !filtersLocked,
        decoration: bare.copyWith(
          suffixIcon: (_categoryId != null && !filtersLocked)
              ? IconButton(icon: const Icon(Icons.clear, size: 16), onPressed: () => setState(() { _categoryId = null; _categoryDisplay = ''; }))
              : null,
        ),
        style: style,
      ),
    );
    final natureField = SakalFieldCard(
      label: 'Item Type (All if blank)', editable: !filtersLocked,
      child: DropdownButtonFormField<String?>(
        decoration: bare, isExpanded: true, isDense: true, itemHeight: null, style: style,
        initialValue: _natureFilter,
        items: [
          DropdownMenuItem(value: null, child: Text('All Types', style: style)),
          ...ProductModel.natureLabels.entries.map((e) => DropdownMenuItem(value: e.key, child: Text(e.value, style: style))),
        ],
        onChanged: filtersLocked ? null : (v) => setState(() => _natureFilter = v),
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
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SakalFieldRow(isMobile: isMobile, spans: const [2, 2, 2], children: [countNoField, locationField, dateField]),
          const SizedBox(height: 12),
          SakalFieldRow(isMobile: isMobile, spans: const [3, 2, 3], children: [categoryField, natureField, remarksField]),
        ]),
      ),
    );
  }

  Widget _buildLinesCard(bool locked, bool showLooseQty, bool showScan, bool isMobile) {
    final isCompact = ref.watch(isCompactDensityProvider);
    const bare  = SakalFieldCard.bareDecoration;
    final style = SakalFieldCard.valueTextStyle(isCompact);
    final rows = _filteredLines;
    final countedN = _lines.where((l) => l.isCounted).length;
    // Computed once, then embedded either as a plain vertical spread
    // (mobile) or wrapped in SakalScrollableTable (desktop) below — a
    // desktop table this wide can exceed real desktop widths, not just
    // narrow test viewports, so horizontal scroll is the fix here (see
    // CLAUDE.md's "Line-items grid" pattern). Each row already carries its
    // own highlight-border Container from _buildWorksheetRow — unchanged.
    final lineWidgets = rows.map((r) => _buildWorksheetRow(r, locked, showLooseQty, isMobile)).toList();

    final scanField = SakalFieldCard(
      label: 'Scan Barcode/Part Number', editable: !locked,
      child: TextFormField(
        controller: _scanCtrl, enabled: !locked,
        decoration: bare.copyWith(prefixIcon: const Icon(Icons.qr_code_scanner, size: 16)),
        style: style,
        onFieldSubmitted: _onScanSubmitted,
      ),
    );
    final searchField = SakalFieldCard(
      label: 'Search Product', editable: true,
      child: TextField(
        controller: _searchCtrl,
        decoration: bare.copyWith(
          prefixIcon: const Icon(Icons.search, size: 16),
          suffixIcon: _search.isNotEmpty ? IconButton(icon: const Icon(Icons.clear, size: 14), onPressed: _searchCtrl.clear) : null,
        ),
        style: style,
      ),
    );

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: const BorderSide(color: AppColors.border)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text('Worksheet — $countedN of ${_lines.length} counted',
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textPrimary))),
          ]),
          const SizedBox(height: 8),
          Wrap(spacing: 10, runSpacing: 8, children: [
            if (showScan) SizedBox(width: 240, child: scanField),
            SizedBox(width: 240, child: searchField),
          ]),
          const SizedBox(height: 10),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 600),
            child: SingleChildScrollView(
              controller: _scrollController,
              child: SakalScrollableTable(
                header: _buildLinesHeader(showLooseQty),
                rows: lineWidgets,
              ),
            ),
          ),
        ]),
      ),
    );
  }

  // Header row for the desktop worksheet table — same widths as
  // _buildWorksheetRow's own desktop Row below, so the dark
  // SakalTableHeaderBar lines up column-for-column with the data
  // underneath. Template: sales_invoice_entry_screen.dart's
  // _buildLineItemsHeader / grn_entry_screen.dart's _buildLinesHeader.
  Widget _buildLinesHeader(bool showLooseQty) {
    return SakalTableHeaderBar(cells: [
      const SizedBox(width: 28),
      const SizedBox(width: 8),
      Expanded(flex: 3, child: SakalTableHeaderBar.label('Product')),
      const SizedBox(width: 8),
      SizedBox(width: 90, child: SakalTableHeaderBar.label('Unit')),
      const SizedBox(width: 8),
      SizedBox(width: 120, child: SakalTableHeaderBar.label(showLooseQty ? 'Qty Pack' : 'Quantity')),
      if (showLooseQty) ...[const SizedBox(width: 8), SizedBox(width: 120, child: SakalTableHeaderBar.label('Qty Loose'))],
    ]);
  }

  Widget _buildWorksheetRow(_WorksheetRow row, bool locked, bool showLooseQty, bool isMobile) {
    final isCompact = ref.watch(isCompactDensityProvider);
    const bare  = SakalFieldCard.bareDecoration;
    final style = SakalFieldCard.valueTextStyle(isCompact);
    final isTracked = row.isBatchTracked || row.isSerialTracked;

    final unitField = SakalFieldCard.readOnly(label: 'Unit', value: row.uomLabel ?? '—', showLabel: isMobile);
    final qtyPackField = SakalFieldCard(
      label: showLooseQty ? 'Qty Pack' : 'Quantity', editable: !locked, numeric: true,
      showLabel: isMobile,
      child: TextFormField(
        controller: row.qtyPackCtrl, enabled: !locked,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        textAlign: TextAlign.right,
        decoration: bare, style: style,
        onChanged: (v) => setState(() => row.isCounted = true),
      ),
    );
    final qtyLooseField = SakalFieldCard(
      label: 'Qty Loose', editable: !locked, numeric: true,
      showLabel: isMobile,
      child: TextFormField(
        controller: row.qtyLooseCtrl, enabled: !locked,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        textAlign: TextAlign.right,
        decoration: bare, style: style,
        onChanged: (v) => setState(() => row.isCounted = true),
      ),
    );

    final trackedSubtitle = isTracked
        ? (row.isBatchTracked
            ? '${row.batches.length} batch(es) — total ${row.baseQty.toStringAsFixed(2)}'
            : '${row.baseQty.toInt()} serial(s)')
        : null;
    final body = isTracked ? _buildBatchSerialEditor(row, locked, showLooseQty) : null;

    final Widget content;
    {
      // Desktop — a continuous row under _buildLinesHeader's dark bar, same
      // left-to-right column order/widths as that header so the two stay
      // pixel-aligned (see the "Line-items grid" mandatory pattern in
      // CLAUDE.md). A tracked line's Unit/Qty cells are blanked (never
      // populated) rather than omitted, so later columns don't shift — the
      // batch/serial editor renders as extra body content below the row
      // instead, same convention as GRN/Sales Invoice's own extraBody.
      content = Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.border))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            SizedBox(
              width: 28,
              child: Icon(
                row.isCounted ? Icons.check_circle : Icons.radio_button_unchecked,
                size: 18,
                color: row.isCounted ? AppColors.positive : AppColors.textSecondary,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 3,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text('[${row.productCode}] ${row.productName}',
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600), overflow: TextOverflow.ellipsis),
                if (trackedSubtitle != null)
                  Text(trackedSubtitle, style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
              ]),
            ),
            const SizedBox(width: 8),
            SizedBox(width: 90, child: isTracked ? const SizedBox.shrink() : unitField),
            const SizedBox(width: 8),
            SizedBox(width: 120, child: isTracked ? const SizedBox.shrink() : qtyPackField),
            if (showLooseQty) ...[
              const SizedBox(width: 8),
              SizedBox(width: 120, child: isTracked ? const SizedBox.shrink() : qtyLooseField),
            ],
          ]),
          if (body != null) Padding(padding: const EdgeInsets.only(top: 8), child: body),
        ]),
      );
    }

    return Container(
      key: row.rowKey,
      margin: const EdgeInsets.only(bottom: 4),
      padding: row.highlighted ? const EdgeInsets.all(2) : EdgeInsets.zero,
      decoration: row.highlighted
          ? BoxDecoration(border: Border.all(color: AppColors.secondary, width: 2), borderRadius: BorderRadius.circular(12))
          : null,
      child: content,
    );
  }

  Widget _buildBatchSerialEditor(_WorksheetRow row, bool locked, bool showLooseQty) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text(row.isBatchTracked ? 'Batches' : 'Serial Numbers',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
          const Spacer(),
          if (!locked)
            TextButton.icon(
              onPressed: () => row.isBatchTracked ? _addNewBatch(row) : _addNewSerial(row),
              icon: const Icon(Icons.add, size: 14),
              label: Text(row.isBatchTracked ? 'Add Batch' : 'Add Serial', style: const TextStyle(fontSize: 12)),
            ),
          if (!locked && !row.isCounted)
            TextButton.icon(
              onPressed: () => _markCountedNoneFound(row),
              icon: const Icon(Icons.block, size: 14, color: AppColors.negative),
              label: const Text('None Found', style: TextStyle(fontSize: 12, color: AppColors.negative)),
            ),
        ]),
        if (row.isBatchTracked)
          ...row.batches.map((b) => _buildNewBatchRow(row, b, showLooseQty, locked))
        else
          ...row.serials.map((s) => _buildNewSerialRow(row, s, locked)),
      ]),
    );
  }

  Widget _buildNewBatchRow(_WorksheetRow row, _NewBatchEntry b, bool showLooseQty, bool locked) {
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
          Expanded(child: Text(b.expiryDate != null ? _displayDate(b.expiryDate) : '—', style: style)),
          Icon(Icons.calendar_today_outlined, size: 15, color: locked ? AppColors.textDisabled : AppColors.primary),
        ]),
      ),
    );
    final mfgField = SakalFieldCard(
      label: 'Manufacturing Date', editable: !locked,
      child: InkWell(
        onTap: locked ? null : () => _pickDate(b.manufacturingDate, (d) => setState(() => b.manufacturingDate = d)),
        child: Row(children: [
          Expanded(child: Text(b.manufacturingDate != null ? _displayDate(b.manufacturingDate) : '—', style: style)),
          Icon(Icons.calendar_today_outlined, size: 15, color: locked ? AppColors.textDisabled : AppColors.primary),
        ]),
      ),
    );
    final unitField = SakalFieldCard.readOnly(label: 'Unit', value: row.uomLabel ?? '—');
    final qtyPackField = SakalFieldCard(
      label: showLooseQty ? 'Qty Pack' : 'Qty', editable: !locked, numeric: true,
      child: TextFormField(
        controller: b.qtyPackCtrl, enabled: !locked,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        textAlign: TextAlign.right,
        decoration: bare, style: style,
        onChanged: (_) => setState(() {}),
      ),
    );
    final qtyLooseField = SakalFieldCard(
      label: 'Qty Loose', editable: !locked, numeric: true,
      child: TextFormField(
        controller: b.qtyLooseCtrl, enabled: !locked,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        textAlign: TextAlign.right,
        decoration: bare, style: style,
        onChanged: (_) => setState(() {}),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            SizedBox(width: 140, child: batchNoField),
            SizedBox(width: 150, child: expiryField),
            SizedBox(width: 160, child: mfgField),
            SizedBox(width: 80, child: unitField),
            SizedBox(width: 100, child: qtyPackField),
            if (showLooseQty) SizedBox(width: 100, child: qtyLooseField),
          ]),
        ),
        if (!locked)
          Padding(
            padding: const EdgeInsets.only(left: 8, top: 4),
            child: IconButton(
              icon: const Icon(Icons.delete_outline, size: 16, color: AppColors.negative),
              onPressed: () => _removeNewBatch(row, b),
            ),
          ),
      ]),
    );
  }

  Widget _buildNewSerialRow(_WorksheetRow row, _NewSerialEntry s, bool locked) {
    final isCompact = ref.watch(isCompactDensityProvider);
    const bare  = SakalFieldCard.bareDecoration;
    final style = SakalFieldCard.valueTextStyle(isCompact);
    final serialField = SakalFieldCard(
      label: 'Serial No', editable: !locked,
      child: TextFormField(controller: s.serialCtrl, enabled: !locked, decoration: bare, style: style, onChanged: (_) => setState(() {})),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(children: [
        SizedBox(width: 200, child: serialField),
        if (!locked) IconButton(icon: const Icon(Icons.delete_outline, size: 16, color: AppColors.negative), onPressed: () => _removeNewSerial(row, s)),
      ]),
    );
  }
}
