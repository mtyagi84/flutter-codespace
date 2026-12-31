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
import '../../domain/repositories/stock_transfer_request_repository.dart';
import '../providers/stock_transfer_request_providers.dart';

part 'stock_transfer_request_phone.dart';

class _RequestLineRow implements DisposableRow {
  String? productId;
  String  productDisplay = '';
  final TextEditingController barcodeCtrl = TextEditingController();
  final FocusNode barcodeFocusNode = FocusNode();
  BarcodeScanFieldController? barcodeScan; // wired once _onBarcodeSubmitted is in scope
  String? matchedBarcode; // the exact barcode string that resolved this line's product/UOM
  String? uomId;
  String? uomLabel;
  double  uomConversionFactor = 1;
  final TextEditingController qtyPackCtrl  = TextEditingController(text: '0');
  final TextEditingController qtyLooseCtrl = TextEditingController(text: '0');
  final TextEditingController remarksCtrl  = TextEditingController();
  double transferredQty = 0; // rollup, only set when reloading an existing line

  double get qtyPack  => QuantityText.value(qtyPackCtrl.text);
  double get qtyLoose => QuantityText.value(qtyLooseCtrl.text);
  double get baseQty  => qtyPack * uomConversionFactor + qtyLoose;

  @override
  void dispose() {
    barcodeScan?.dispose();
    barcodeCtrl.dispose();
    barcodeFocusNode.dispose();
    qtyPackCtrl.dispose();
    qtyLooseCtrl.dispose();
    remarksCtrl.dispose();
  }
}

class StockTransferRequestEntryScreen extends ConsumerStatefulWidget {
  final String? editRequestNo;
  final String? editRequestDate;
  const StockTransferRequestEntryScreen({super.key, this.editRequestNo, this.editRequestDate});

  @override
  ConsumerState<StockTransferRequestEntryScreen> createState() => _StockTransferRequestEntryScreenState();
}

class _StockTransferRequestEntryScreenState extends ConsumerState<StockTransferRequestEntryScreen>
    with ScreenPermissionMixin<StockTransferRequestEntryScreen>, ScreenHeaderMixin<StockTransferRequestEntryScreen>,
        DeferredRowDisposal<StockTransferRequestEntryScreen> {
  @override String get screenName => RouteNames.stockTransferRequests;

  @override
  ScreenHeaderInfo buildScreenHeader() {
    final badgeColor = _status == 'CLOSED' ? AppColors.textSecondary : AppColors.positive;
    final isOffline = ref.read(sessionProvider)?.offlineMode ?? false;
    final canSaveNow = _status == 'DRAFT' && (_isNew ? canAdd : canEdit);
    final canApproveNow = !isOffline && _status == 'DRAFT' && canApprove && !_isNew;
    final showDesktopActions = !Responsive.isMobile(context);
    return ScreenHeaderInfo(
      title: showDesktopActions
          ? (_requestNo != null ? 'Stock Transfer Request · $_requestNo' : 'New Stock Transfer Request')
          : (_requestNo ?? 'New transfer request'),
      subtitle: !showDesktopActions && !_isNew
          ? (_status == 'DRAFT' ? 'Transfer request · Draft' : 'Transfer request')
          : _status == 'DRAFT' ? (_requestNo != null ? 'Draft' : 'Unsaved draft') : null,
      mobileBackgroundColor: pine,
      badgeText: _status != 'DRAFT' ? _status.replaceAll('_', ' ') : null,
      badgeColor: _status != 'DRAFT' ? badgeColor : null,
      trailingBadge: _requestNo != null ? PendingSyncBadge(documentType: 'STOCK_TRANSFER_REQUEST', documentId: _requestNo!) : null,
      actions: showDesktopActions
          ? [
              if (canSaveNow) SakalHeaderActionButton(label: 'Save Draft', icon: Icons.save_outlined, kind: SakalActionKind.save, loading: _saving, onPressed: _saving ? null : () => _saveDraft()),
              if (canApproveNow) SakalHeaderActionButton(label: 'Approve', icon: Icons.check_circle_outline, kind: SakalActionKind.approve, loading: _approving, onPressed: _approving ? null : _approve),
              if (_requestNo != null) SakalHeaderActionButton(label: 'Print', icon: Icons.print_outlined, kind: SakalActionKind.neutral, loading: _printing, onPressed: _printing ? null : _printRequest),
            ]
          : const [],
    );
  }

  @override
  void refreshScreenHeader() {
    if (mounted && ModalRoute.of(context)?.isCurrent != false) super.refreshScreenHeader();
  }

  StockTransferRequestRepository get _ds => ref.read(stockTransferRequestRepositoryProvider);

  String?  _requestNo;
  DateTime _requestDate = DateTime.now();
  String   _status = 'DRAFT';
  String?  _fromLocationId;
  String?  _toLocationId;
  final _remarksCtrl = TextEditingController();

  List<Map<String, dynamic>> _locations = [];
  final List<_RequestLineRow> _lines = [];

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

  bool get _isNew => _requestNo == null;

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
    // Re-running after Approve must not keep the previous lines, and must
    // reload a request created in this same session (no editRequestNo).
    final existing = widget.editRequestNo ?? _requestNo;
    final existingDate = widget.editRequestDate ?? (_requestNo != null ? _fmtDate(_requestDate) : null);
    setState(() {
      _loading = true; _error = null;
      for (final l in _lines) { deferRowDisposal(l); }
      _lines.clear();
    });
    try {
      if (existing == null) _fromLocationId = session.locationId;
      _locations = await _ds.getLocations(clientId: session.clientId, companyId: session.companyId);
      _users = await _ds.getUsersForAutocomplete(clientId: session.clientId, companyId: session.companyId);
      if (!mounted) return;

      if (existing != null) {
        final header = await _ds.getHeader(
          clientId: session.clientId, companyId: session.companyId,
          requestNo: existing, requestDate: existingDate,
        );
        if (!mounted) return;
        if (header == null && Responsive.isMobile(context)) {
          throw StateError('This transfer request could not be found.');
        }
        if (header != null) {
          _requestNo      = header['request_no'] as String;
          _requestDate    = DateTime.parse(header['request_date'] as String);
          _status         = header['status'] as String;
          _fromLocationId = header['from_location_id'] as String?;
          _toLocationId   = header['to_location_id'] as String?;
          _remarksCtrl.text = header['remarks'] as String? ?? '';
          _preparedByName   = _resolveUserName(header['created_by'] as String?);
          _authorisedByName = _resolveUserName(header['approved_by'] as String?);

          final savedLines = await _ds.getLines(
            clientId: session.clientId, companyId: session.companyId,
            requestNo: _requestNo!, requestDate: _fmtDate(_requestDate),
          );
          if (!mounted) return;
          for (final sl in savedLines) {
            final product = sl['product'] as Map<String, dynamic>?;
            final uom     = sl['uom'] as Map<String, dynamic>?;
            final row = _newLineRow()
              ..productId = sl['product_id'] as String?
              ..productDisplay = product != null ? '[${product['product_code']}] ${product['product_name']}' : ''
              ..uomId = sl['uom_id'] as String?
              ..uomLabel = uom?['description'] as String?
              ..uomConversionFactor = (sl['uom_conversion_factor'] as num? ?? 1).toDouble()
              ..matchedBarcode = (sl['barcode'] as String?)?.isEmpty == true ? null : sl['barcode'] as String?
              ..transferredQty = (sl['transferred_qty'] as num? ?? 0).toDouble();
            row.qtyPackCtrl.text = (sl['qty_pack'] as num? ?? 0).toString();
            row.qtyLooseCtrl.text = (sl['qty_loose'] as num? ?? 0).toString();
            row.remarksCtrl.text = sl['remarks'] as String? ?? '';
            _lines.add(row);
          }
        }
      }
      if (mounted) setState(() { _loading = false; _dirty = false; });
    } catch (e, st) {
      AppLogger.error('StockTransferRequestLoad', e, st);
      if (mounted) setState(() { _loading = false; _error = ErrorPresenter.format(e, action: 'load this transfer request'); });
    }
  }

  /// Constructs a fresh row with its barcode-scan Tab/Enter/no-op-on-
  /// unchanged behavior already wired (see BarcodeScanFieldController) —
  /// every creation site for a line row goes through this, never a bare
  /// `_RequestLineRow()`.
  _RequestLineRow _newLineRow() {
    final row = _RequestLineRow();
    row.barcodeScan = BarcodeScanFieldController(
      focusNode: row.barcodeFocusNode,
      controller: row.barcodeCtrl,
      onSubmit: (v) => _onBarcodeSubmitted(row, v),
    );
    return row;
  }

  void _addLine() => setState(() => _lines.add(_newLineRow()));

  void _removeLine(_RequestLineRow row) {
    setState(() => _lines.remove(row));
    deferRowDisposal(row);
  }

  bool _isDuplicateProduct(String productId, {_RequestLineRow? excluding}) =>
      _lines.any((l) => l != excluding && l.productId == productId);

  Future<void> _onProductSelected(_RequestLineRow row, Map<String, dynamic> product) async {
    final productId = product['id'] as String;
    if (_isDuplicateProduct(productId, excluding: row)) {
      _showSnack('This product is already on another line — edit that line\'s quantity instead.', color: AppColors.negative);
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
    });
  }

  Future<void> _onBarcodeSubmitted(_RequestLineRow row, String rawBarcode) async {
    final barcode = rawBarcode.trim();
    if (barcode.isEmpty) return;
    final session = ref.read(sessionProvider)!;
    Map<String, dynamic>? match;
    try {
      match = await _ds.getProductByBarcode(clientId: session.clientId, companyId: session.companyId, barcode: barcode);
    } catch (e, st) {
      AppLogger.error('StockTransferRequestBarcodeLookup', e, st);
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

  Future<bool> _saveDraft() async {
    if (_busy || !_editable) return false;
    final badNumber = QuantityText.problem([
      for (final l in _lines) ...[
        ('Pack quantity', l.productDisplay, l.qtyPackCtrl.text),
        ('Loose quantity', l.productDisplay, l.qtyLooseCtrl.text),
      ],
    ]);
    if (badNumber != null) { _showSnack(badNumber, color: AppColors.negative); return false; }
    if (_fromLocationId == null || _toLocationId == null) {
      _showSnack('Select both From Location and To Location.', color: AppColors.negative);
      return false;
    }
    if (_fromLocationId == _toLocationId) {
      _showSnack('From Location and To Location cannot be the same.', color: AppColors.negative);
      return false;
    }
    final validLines = _lines.where((l) => l.productId != null && l.baseQty > 0).toList();
    if (validLines.isEmpty) { _showSnack('Add at least one line with a product and quantity.', color: AppColors.negative); return false; }

    setState(() { _saving = true; _actionError = null; });
    final session = ref.read(sessionProvider)!;
    try {
      final header = {
        'client_id':        session.clientId,
        'company_id':       session.companyId,
        'from_location_id': _fromLocationId,
        'to_location_id':   _toLocationId,
        'request_no':       _requestNo,
        'request_date':     _fmtDate(_requestDate),
        'remarks':          _remarksCtrl.text.trim(),
      };
      final lines = validLines.asMap().entries.map((e) => {
        'serial_no':              e.key + 1,
        'product_id':             e.value.productId,
        'uom_id':                 e.value.uomId,
        'uom_conversion_factor':  e.value.uomConversionFactor,
        'qty_pack':               e.value.qtyPack,
        'qty_loose':              e.value.qtyLoose,
        'base_qty':               e.value.baseQty,
        'barcode':                e.value.matchedBarcode ?? '',
        'remarks':                e.value.remarksCtrl.text.trim(),
      }).toList();

      // The local copy also keeps the product names and unit, so a request
      // reopened offline still shows what it asks for.
      final cachedLines = [
        for (var i = 0; i < lines.length; i++)
          {
            ...lines[i],
            'product_code': _productCode(validLines[i].productDisplay),
            'product_name': _productName(validLines[i].productDisplay),
            'uom_label': validLines[i].uomLabel ?? '',
          },
      ];
      final repository = _ds;
      if (session.offlineMode) {
        // queueDraft re-uses the pending entry when a LOCAL draft is saved
        // again, instead of queueing a second copy.
        final localId = await ref.read(syncEngineProvider).queueDraft(
          documentType: 'STOCK_TRANSFER_REQUEST',
          numberField:  'request_no',
          endpoint:     '/rpc/fn_save_stock_transfer_request',
          payload:      {'p_header': header, 'p_lines': lines, 'p_user_id': session.userId},
          cache: (id) => repository.cacheRequestLocally(effectiveRequestNo: id, header: header, lines: cachedLines),
        );
        if (mounted) {
          setState(() { _requestNo = localId; _saving = false; _dirty = false; });
          _showSnack('Saved offline — will sync when online.', color: AppColors.secondary);
          return true;
        }
      } else {
        final requestNo = await _ds.save(header: header, lines: lines, userId: session.userId);
        unawaited(repository.cacheRequestLocally(effectiveRequestNo: requestNo, header: header, lines: cachedLines));
        if (mounted) {
          setState(() { _requestNo = requestNo; _saving = false; _dirty = false; });
          _showSnack('Stock Transfer Request $requestNo saved.', color: AppColors.positive);
        }
      }
      return true;
    } catch (e, st) {
      AppLogger.error('StockTransferRequestSave', e, st);
      if (mounted) setState(() { _saving = false; _actionError = ErrorPresenter.format(e, action: 'save this transfer request'); });
      return false;
    }
  }

  String _productCode(String display) => RegExp(r'^\[(.*?)\] ').firstMatch(display)?.group(1) ?? '';

  String _productName(String display) =>
      display.contains('] ') ? display.substring(display.indexOf('] ') + 2) : display;

  Future<void> _approve() async {
    final phone = Responsive.isMobile(context);
    if (_busy) return;
    if (phone && (_isNew || !canApprove || _status != 'DRAFT' ||
        (ref.read(sessionProvider)?.offlineMode ?? false))) {
      return;
    }
    if (_requestNo == null) {
      final saved = await _saveDraft();
      if (!saved) return;
    }
    if (!mounted) return;
    if (_requestDate.isAfter(DateTime.now())) {
      _showSnack('Request date cannot be in the future.', color: AppColors.negative);
      return;
    }

    // Plain if/else: the dialog's context is never used after an await.
    final bool? confirmed;
    if (phone) {
      confirmed = await _confirmApproval();
    } else {
      confirmed = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('Approve Stock Transfer Request'),
          content: const Text('Once approved, this request becomes available for Stock Transfer and can no longer be edited. Continue?'),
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
        requestNo: _requestNo!, requestDate: _fmtDate(_requestDate),
        approvedBy: session.userId,
      );
      if (mounted) {
        setState(() => _status = 'APPROVED');
        _showSnack('Stock Transfer Request $_requestNo approved.', color: AppColors.positive);
        await _init();
      }
    } catch (e, st) {
      AppLogger.error('StockTransferRequestApprove', e, st);
      if (mounted) setState(() { _actionError = ErrorPresenter.format(e, action: 'approve this transfer request'); });
    } finally {
      if (mounted) setState(() => _approving = false);
    }
  }

  String _locationLabel(String? id) =>
      _locations.firstWhere((l) => l['id'] == id, orElse: () => const {})['location_name'] as String? ?? '';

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
      'request_no':        _requestNo ?? '',
      'request_date':      _displayDate(_requestDate),
      'status':            _status,
      'from_location_name': _locationLabel(_fromLocationId),
      'to_location_name':   _locationLabel(_toLocationId),
      'remarks':            _remarksCtrl.text,
    },
    'lines': _lines.where((l) => l.productId != null && l.baseQty > 0).map((l) => {
      'product_name': l.productDisplay.contains('] ') ? l.productDisplay.split('] ').last : l.productDisplay,
      'uom_label':    l.uomLabel ?? '',
      'base_qty':     l.baseQty,
      'remarks':      l.remarksCtrl.text,
    }).toList(),
    'signatures': {
      'prepared_by': _preparedByName,
      'authorised_by': _authorisedByName,
    },
  };

  Future<void> _printRequest() async {
    if (_requestNo == null) return;
    setState(() => _printing = true);
    try {
      final company  = await ref.read(companyDetailsProvider.future) ?? <String, dynamic>{};
      final template = await ref.read(printTemplateProvider('STOCK_TRANSFER_REQUEST').future);
      final document = _buildPrintDocument(company);
      final session = ref.read(sessionProvider);
      await PrintEngine.printDocument(
        template: template,
        document: document,
        filename: '$_requestNo.pdf',
        printedByName: session?.fullName,
        printedOn: DateTime.now(),
      );
    } catch (e, st) {
      AppLogger.error('StockTransferRequestPrint', e, st);
      if (mounted) _showSnack(ErrorPresenter.format(e, action: 'print this stock transfer request'), color: AppColors.negative);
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
      onPressed: _printing || _busy ? null : _printRequest,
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
    final d = await showDatePicker(context: context, initialDate: current ?? DateTime.now(),
        firstDate: DateTime(2020), lastDate: DateTime.now());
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
    // AppShell already owns the mobile offline banner.
    if (isMobile) {
      return _RequestPhone(page: this, save: canSave, approve: showApprove, loose: showLooseQty, barcode: showBarcode);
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
                    _buildLinesCard(locked, showLooseQty, showBarcode, isMobile),
                  ]),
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

  Widget _buildHeaderCard(bool locked, bool isMobile) {
    final isCompact = ref.watch(isCompactDensityProvider);
    const bare  = SakalFieldCard.bareDecoration;
    final style = SakalFieldCard.valueTextStyle(isCompact);
    // Date locks once the document has a real number too, not just once
    // approved — a saved DRAFT's date should not be silently changeable
    // after the fact (real bug reported live).
    final dateLocked = locked || _requestNo != null;

    final fromLocationField = SakalFieldCard(
      label: 'From Location', required: true, editable: !locked,
      child: DropdownButtonFormField<String>(
        decoration: bare, isExpanded: true, isDense: true, itemHeight: null, style: style,
        initialValue: _fromLocationId,
        items: _locations.map((l) => DropdownMenuItem(value: l['id'] as String,
            child: Text(l['location_name'] as String, overflow: TextOverflow.ellipsis, style: style))).toList(),
        onChanged: locked ? null : (v) => setState(() => _fromLocationId = v),
      ),
    );
    final toLocationField = SakalFieldCard(
      label: 'To Location', required: true, editable: !locked,
      child: DropdownButtonFormField<String>(
        decoration: bare, isExpanded: true, isDense: true, itemHeight: null, style: style,
        initialValue: _toLocationId,
        items: _locations.map((l) => DropdownMenuItem(value: l['id'] as String,
            child: Text(l['location_name'] as String, overflow: TextOverflow.ellipsis, style: style))).toList(),
        onChanged: locked ? null : (v) => setState(() => _toLocationId = v),
      ),
    );
    final requestNoField = SakalFieldCard.readOnly(label: 'Request No', value: _requestNo ?? '(auto on save)');
    final requestDateField = SakalFieldCard(
      label: 'Request Date', required: true, editable: !locked,
      child: InkWell(
        onTap: dateLocked ? null : () => _pickDate(_requestDate, (d) => setState(() => _requestDate = d)),
        child: Row(children: [
          Expanded(child: Text(_displayDate(_requestDate), style: style)),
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
          SakalFieldRow(isMobile: isMobile, children: [fromLocationField, toLocationField]),
          const SizedBox(height: 12),
          SakalFieldRow(isMobile: isMobile, spans: const [2, 2, 3], children: [requestNoField, requestDateField, remarksField]),
        ]),
      ),
    );
  }

  Widget _buildLinesCard(bool locked, bool showLooseQty, bool showBarcode, bool isMobile) {
    // Transferred is a per-row-optional column — computed once here, then
    // rendered as a blank placeholder cell (not omitted) on rows where it
    // doesn't apply, so columns stay aligned. See "Line-items grid" pattern
    // in CLAUDE.md.
    final showTransferredColumn = _lines.any((l) => l.transferredQty > 0);
    final lineWidgets = _lines.asMap().entries.map((e) => _buildLineCard(e.value, e.key, locked, showLooseQty, showBarcode, isMobile, showTransferredColumn)).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          const Expanded(child: Text('Lines', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textPrimary))),
          if (!locked) TextButton.icon(onPressed: _addLine, icon: const Icon(Icons.add, size: 16), label: const Text('Add Line')),
        ]),
        const SizedBox(height: 8),
        if (_lines.isEmpty)
          const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('No lines yet — add a product.',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary)))
        else
          SakalScrollableTable(
            header: _buildLinesHeader(showLooseQty, showBarcode, showTransferredColumn),
            rows: lineWidgets,
          ),
      ],
    );
  }

  // Header row for the desktop line-items table — same widths as
  // _buildLineCard's own desktop Row below, so the dark SakalTableHeaderBar
  // lines up column-for-column with the data. Template:
  // sales_invoice_entry_screen.dart's _buildLineItemsHeader.
  Widget _buildLinesHeader(bool showLooseQty, bool showBarcode, bool showTransferredColumn) {
    return SakalTableHeaderBar(cells: [
      if (showBarcode) ...[SizedBox(width: 160, child: SakalTableHeaderBar.label('Scan/Enter Barcode')), const SizedBox(width: 8)],
      SizedBox(width: 260, child: SakalTableHeaderBar.label('Product')),
      const SizedBox(width: 8),
      SizedBox(width: 100, child: SakalTableHeaderBar.label('Unit')),
      const SizedBox(width: 8),
      SizedBox(width: 100, child: SakalTableHeaderBar.label(showLooseQty ? 'Qty Pack' : 'Quantity')),
      if (showLooseQty) ...[const SizedBox(width: 8), SizedBox(width: 100, child: SakalTableHeaderBar.label('Qty Loose'))],
      const SizedBox(width: 8),
      SizedBox(width: 220, child: SakalTableHeaderBar.label('Remarks')),
      if (showTransferredColumn) ...[const SizedBox(width: 8), SizedBox(width: 130, child: SakalTableHeaderBar.label('Transferred'))],
      const SizedBox(width: 40), // reserves the delete-icon column's width
    ]);
  }

  Widget _buildLineCard(_RequestLineRow row, int idx, bool locked, bool showLooseQty, bool showBarcode, bool isMobile, bool showTransferredColumn) {
    final isCompact = ref.watch(isCompactDensityProvider);
    const bare  = SakalFieldCard.bareDecoration;
    final style = SakalFieldCard.valueTextStyle(isCompact);

    final barcodeField = SakalFieldCard(
      label: 'Scan/Enter Barcode', editable: !locked,
      showLabel: isMobile,
      child: TextFormField(
        controller: row.barcodeCtrl, focusNode: row.barcodeFocusNode, enabled: !locked, decoration: bare, style: style,
        onFieldSubmitted: row.barcodeScan!.handleFieldSubmitted,
      ),
    );
    final productField = SakalFieldCard(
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
    );
    final unitField = SakalFieldCard.readOnly(label: 'Unit', value: row.uomLabel ?? '—', showLabel: isMobile);
    final qtyPackField = SakalFieldCard(
      label: showLooseQty ? 'Qty Pack' : 'Quantity', editable: !locked,
      showLabel: isMobile,
      child: TextFormField(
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
    final remarksField = SakalFieldCard(
      label: 'Remarks', editable: !locked,
      showLabel: isMobile,
      child: TextFormField(controller: row.remarksCtrl, enabled: !locked, decoration: bare, style: style),
    );

    // Desktop — a continuous row under _buildLinesHeader's dark bar, same
    // left-to-right column order/widths as that header (see the "Line-items
    // grid" mandatory pattern in CLAUDE.md).
    final transferredField = SakalFieldCard.readOnly(label: 'Transferred', value: row.transferredQty.toStringAsFixed(2), showLabel: isMobile);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.border))),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (showBarcode) ...[SizedBox(width: 160, child: barcodeField), const SizedBox(width: 8)],
        SizedBox(width: 260, child: productField),
        const SizedBox(width: 8),
        SizedBox(width: 100, child: unitField),
        const SizedBox(width: 8),
        SizedBox(width: 100, child: qtyPackField),
        if (showLooseQty) ...[const SizedBox(width: 8), SizedBox(width: 100, child: qtyLooseField)],
        const SizedBox(width: 8),
        SizedBox(width: 220, child: remarksField),
        if (showTransferredColumn) ...[
          const SizedBox(width: 8),
          SizedBox(width: 130, child: row.transferredQty > 0 ? transferredField : const SizedBox.shrink()),
        ],
        SizedBox(
          width: 40,
          child: locked ? null : IconButton(icon: const Icon(Icons.close, size: 18), onPressed: () => _removeLine(row), tooltip: 'Remove line'),
        ),
      ]),
    );
  }
}
