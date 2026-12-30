import 'dart:async';

import 'package:collection/collection.dart';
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
import '../../../../core/widgets/mobile_document_picker.dart';
import '../../../../core/widgets/mobile_document_widgets.dart';
import '../../../../core/widgets/mobile_product_scanner.dart';
import '../../../../core/widgets/pending_sync_badge.dart';
import 'package:flutter/foundation.dart' show listEquals;
import '../../../../core/utils/responsive.dart';
import '../../../../core/utils/screen_permission_mixin.dart';
import '../../../../core/widgets/sakal_autocomplete.dart';
import '../../../../core/widgets/sakal_field_card.dart';
import '../../../../core/widgets/sakal_field_row.dart';
import '../../../../core/widgets/sakal_header_action_button.dart';
import '../../../../core/widgets/sakal_line_item_card.dart';
import '../../../../core/widgets/sakal_table_header_bar.dart';
import '../../../../core/widgets/sakal_scrollable_table.dart';
import '../../domain/repositories/sales_delivery_repository.dart';
import '../providers/sales_delivery_providers.dart';

part 'sales_delivery_phone.dart';
part 'sales_delivery_allocation.dart';
part 'sales_delivery_tracking.dart';

String _qty(num n) {
  final text=n.toStringAsFixed(4);
  return text.endsWith('00') ? n.toStringAsFixed(2) : text.replaceFirst(RegExp(r'0+$'), '');
}

/// A batch currently in stock at this location — candidates come from LIVE
/// stock (v_batch_stock_balance), never from the source invoice (a DEFERRED
/// invoice never stages rid_transaction_line_batches at all). availableBalance
/// is a UX hint only; the real block is fn_post_stock_movement's strict
/// per-batch check at Approve.
class _SDBatchCandidate {
  final String batchNo;
  final String? expiryDate;
  final String? manufacturingDate;
  final num availableBalance;
  final TextEditingController qtyCtrl = TextEditingController(text: '0');
  _SDBatchCandidate({required this.batchNo, this.expiryDate, this.manufacturingDate, required this.availableBalance});
  double get allocatedQty => double.tryParse(qtyCtrl.text) ?? 0;
  void dispose() => qtyCtrl.dispose();
}

class _SDSerialCandidate {
  final String serialNo;
  bool selected = false;
  final bool available;
  _SDSerialCandidate({required this.serialNo, this.available = true});
}

class _SDLineRow {
  final int invoiceLineSerial;
  final String productId;
  final String productDisplay;
  final String? uomId;
  final String? uomLabel;
  final double uomConversionFactor;
  // Keep the ERP's exact base quantity when its 4-place pack representation
  // cannot be multiplied back exactly (e.g. 13 units in boxes of 12).
  final double? originalBase;
  final double? originalPack;
  final double originalLoose;
  final double pendingQty; // invoice line's own base_qty - delivered_qty
  final String? barcode;
  final String trackingType;
  final String? partNumber;
  final Set<String> codes;
  String? loadError;
  bool get tracked => isBatchTracked || isSerialTracked;
  final int? existingLineSerialNo;
  final TextEditingController qtyPackCtrl;
  final TextEditingController qtyLooseCtrl;
  List<_SDBatchCandidate>  batchCandidates  = [];
  List<_SDSerialCandidate> serialCandidates = [];
  bool manualAllocation = false;
  bool candidatesLoaded = false;

  _SDLineRow({
    required this.invoiceLineSerial,
    required this.productId,
    required this.productDisplay,
    this.uomId,
    this.uomLabel,
    this.uomConversionFactor = 1,
    required this.pendingQty,
    this.barcode,
    this.partNumber,
    this.codes = const {},
    this.trackingType = 'NONE',
    this.existingLineSerialNo,
    this.originalBase,
    double? initialQtyPack,
    double initialQtyLoose = 0,
  }) : originalPack = initialQtyPack == null ? null : double.parse(_qty(initialQtyPack)),
       originalLoose = double.parse(_qty(initialQtyLoose)),
       qtyPackCtrl = TextEditingController(text: _qty(initialQtyPack ?? pendingQty)),
       qtyLooseCtrl = TextEditingController(text: _qty(initialQtyLoose));

  bool get isBatchTracked  => trackingType == 'BATCH' || trackingType == 'BATCH_WITH_EXPIRY';
  bool get isSerialTracked => trackingType == 'SERIAL';

  double get qtyPack  => double.tryParse(qtyPackCtrl.text) ?? 0;
  double get qtyLoose => double.tryParse(qtyLooseCtrl.text) ?? 0;
  // The ERP stores the delivered base quantity to four decimal places.
  double get _calculatedQty => double.parse((qtyPack * uomConversionFactor + qtyLoose).toStringAsFixed(4));
  bool get packRounded => originalBase != null && qtyPack == originalPack && qtyLoose == originalLoose &&
      (_calculatedQty - originalBase!).abs() > 0.00001 &&
      (_calculatedQty - originalBase!).abs() <= 0.00005 * uomConversionFactor + 0.00005;
  double get deliveryQty => packRounded ? originalBase! : _calculatedQty;
  double get batchQtySum => batchCandidates.fold(0.0, (s, b) => s + b.allocatedQty);
  int    get selectedSerialCount => serialCandidates.where((s) => s.selected).length;

  void dispose() {
    qtyPackCtrl.dispose();
    qtyLooseCtrl.dispose();
    for (final b in batchCandidates) { b.dispose(); }
  }
}

class SalesDeliveryEntryScreen extends ConsumerStatefulWidget {
  final String? editDeliveryNo;
  final String? editDeliveryDate;
  const SalesDeliveryEntryScreen({super.key, this.editDeliveryNo, this.editDeliveryDate});

  @override
  ConsumerState<SalesDeliveryEntryScreen> createState() => _SalesDeliveryEntryScreenState();
}

class _SalesDeliveryEntryScreenState extends ConsumerState<SalesDeliveryEntryScreen>
    with ScreenPermissionMixin<SalesDeliveryEntryScreen>, ScreenHeaderMixin<SalesDeliveryEntryScreen> {
  // Entry screen is not itself a menu item — Menu -> List -> Entry pattern.
  @override String get screenName => RouteNames.salesDeliveries;

  @override
  ScreenHeaderInfo buildScreenHeader() {
    final canSaveNow    = _status == 'DRAFT' && (_isNew ? canAdd : canEdit);
    final canApproveNow = _status == 'DRAFT' && canApprove && !_isNew;
    final showDesktopActions = !Responsive.isMobile(context);
    return ScreenHeaderInfo(
      mobileBackgroundColor: pine,
      title: !showDesktopActions && _deliveryNo != null ? _deliveryNo! : _deliveryNo != null ? 'Sales Delivery · $_deliveryNo' : 'New Sales Delivery',
      subtitle: _status != 'APPROVED' ? (_deliveryNo != null ? 'Draft' : 'Unsaved draft') : null,
      badgeText: _status == 'APPROVED' ? _status : null,
      badgeColor: _status == 'APPROVED' ? (showDesktopActions ? AppColors.positive : mint) : null,
      trailingBadge: !showDesktopActions && _deliveryNo != null
          ? PendingSyncBadge(documentType: 'SALES_DELIVERY', documentId: _deliveryNo!) : null,
      actions: showDesktopActions
          ? [
              if (canSaveNow) SakalHeaderActionButton(label: 'Save Draft', icon: Icons.save_outlined, kind: SakalActionKind.save, loading: _saving, onPressed: _saving ? null : () => _saveDraft()),
              if (canApproveNow) SakalHeaderActionButton(label: 'Approve', icon: Icons.check_circle_outline, kind: SakalActionKind.approve, loading: _approving, onPressed: _approving ? null : _approveDelivery),
              if (_deliveryNo != null) SakalHeaderActionButton(label: 'Print', icon: Icons.print_outlined, kind: SakalActionKind.neutral, loading: _printing, onPressed: _printing ? null : _printDelivery),
            ]
          : const [],
    );
  }

  SalesDeliveryRepository get _ds => ref.read(salesDeliveryRepositoryProvider);

  String?  _deliveryNo;
  DateTime _deliveryDate = DateTime.now();
  String   _status       = 'DRAFT';
  String?  _locationId;
  String?  _locationName;

  String?  _invoiceNo;
  String?  _invoiceDate;
  String?  _customerId;
  String?  _customerDisplay;

  // Ship-to snapshot — copied from a saved rim_customer_delivery_locations
  // row (or typed ad-hoc), never a live FK read at print time.
  String?  _shipToLocationId;
  final _shipToLocationNameCtrl = TextEditingController();
  final _shipToAddressLine1Ctrl = TextEditingController();
  final _shipToAddressLine2Ctrl = TextEditingController();
  String?  _shipToCityId;
  final _shipToContactPersonCtrl = TextEditingController();
  final _shipToContactPhoneCtrl  = TextEditingController();
  List<Map<String, dynamic>> _customerDeliveryLocations = [];

  // Transport Details (optional, migration 101 — generic table).
  final _vehicleNoCtrl       = TextEditingController();
  final _transporterNameCtrl = TextEditingController();
  final _driverNameCtrl      = TextEditingController();
  final _driverPhoneCtrl     = TextEditingController();

  final _receivedByNameCtrl = TextEditingController();
  String? _reason;
  final _remarksCtrl = TextEditingController();

  List<Map<String, dynamic>> _invoiceOptions = [];
  final List<_SDLineRow> _lines = [];

  bool    _loading = true;
  String? _error;
  String? _actionError;
  bool    _saving    = false;
  bool    _approving = false;
  bool    _loadingInvoiceLines = false;
  bool    _printing  = false;

  List<Map<String, dynamic>> _postedVouchers = [];
  final Map<String, List<Map<String, dynamic>>> _voucherLines = {};

  // _users loaded once in _init (getUsersForAutocomplete) — resolves real
  // prepared_by/authorised_by names for print, same pattern Sales Invoice
  // uses (never Material Issue's own known-broken silent-blank pattern).
  List<Map<String, dynamic>> _users = [];
  String? _createdByUserId;
  String? _approvedByUserId;
  String? _resolveUserName(String? userId) {
    if (userId == null) return null;
    final match = _users.firstWhere((u) => u['id'] == userId, orElse: () => const {});
    return match['full_name'] as String?;
  }

  final _removed = <_SDLineRow>[];
  void _discardRemoved() {
    for (final row in _removed) { row.dispose(); }
    _removed.clear();
  }

  _SDLineRow? _highlighted;
  bool _showingError = false;
  bool get _busy => _loading || _saving || _approving || _printing || _loadingInvoiceLines;
  bool get _editable => _status == 'DRAFT' && (_isNew ? canAdd : canEdit);
  List<Object?> _saved = const [];
  void _update(VoidCallback change) => setState(change);

  bool get _isNew => _deliveryNo == null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  @override
  void dispose() {
    _discardRemoved();
    _shipToLocationNameCtrl.dispose();
    _shipToAddressLine1Ctrl.dispose();
    _shipToAddressLine2Ctrl.dispose();
    _shipToContactPersonCtrl.dispose();
    _shipToContactPhoneCtrl.dispose();
    _vehicleNoCtrl.dispose();
    _transporterNameCtrl.dispose();
    _driverNameCtrl.dispose();
    _driverPhoneCtrl.dispose();
    _receivedByNameCtrl.dispose();
    _remarksCtrl.dispose();
    for (final l in _lines) { l.dispose(); }
    super.dispose();
  }

  Future<void> _init() async {
    if (!mounted) return;
    final session = ref.read(sessionProvider)!;
    setState(() { _loading = true; _error = null; });
    try {
      _locationId = session.locationId;
      _users = await _ds.getUsersForAutocomplete(clientId: session.clientId, companyId: session.companyId);

      if (!mounted) return;
      final existingNo = _deliveryNo ?? widget.editDeliveryNo;
      if (existingNo != null) {
        final header = await _ds.getHeader(
          clientId: session.clientId, companyId: session.companyId,
          deliveryNo: existingNo, deliveryDate: _deliveryNo == null ? widget.editDeliveryDate : _fmtDate(_deliveryDate),
        );
        if (!mounted) return;
        if (header == null) {
          setState(() { _loading = false; _error = 'Delivery not found.'; });
          return;
        } else {
          _deliveryNo   = header['delivery_no'] as String;
          _deliveryDate = DateTime.parse(header['delivery_date'] as String);
          _status       = header['status'] as String;
          _locationId   = header['location_id'] as String?;
          final location = header['location'] as Map<String, dynamic>?;
          _locationName = location?['location_name'] as String?;
          _invoiceNo    = header['invoice_no'] as String;
          _invoiceDate  = header['invoice_date'] as String;
          _customerId   = header['customer_id'] as String?;
          final customer = header['customer'] as Map<String, dynamic>?;
          _customerDisplay = customer != null ? '[${customer['account_code']}] ${customer['account_name']}' : '';
          _shipToLocationId = header['ship_to_location_id'] as String?;
          _shipToLocationNameCtrl.text = header['ship_to_location_name'] as String? ?? '';
          _shipToAddressLine1Ctrl.text = header['ship_to_address_line1'] as String? ?? '';
          _shipToAddressLine2Ctrl.text = header['ship_to_address_line2'] as String? ?? '';
          _shipToCityId = header['ship_to_city_id'] as String?;
          _shipToContactPersonCtrl.text = header['ship_to_contact_person'] as String? ?? '';
          _shipToContactPhoneCtrl.text  = header['ship_to_contact_phone'] as String? ?? '';
          _receivedByNameCtrl.text = header['received_by_name'] as String? ?? '';
          _reason = header['reason'] as String?;
          _remarksCtrl.text = header['remarks'] as String? ?? '';
          _createdByUserId  = header['created_by'] as String?;
          _approvedByUserId = header['approved_by'] as String?;

          await Future.wait([
            if (_customerId != null && _editable) _loadCustomerDeliveryLocations(),
            _loadTransportDetails(),
            _loadExistingLines(session),
          ]);
        }
      }
      if (!mounted) return;
      setState(() { _saved = _snapshot(); _loading = false; });
      if (_status == 'APPROVED') unawaited(_loadPostedVouchers());
    } catch (e, st) {
      AppLogger.error('SalesDeliveryLoadHeader', e, st);
      if (mounted) setState(() { _loading = false; _error = ErrorPresenter.format(e, action: 'load this sales delivery'); });
    }
  }

  Future<void> _loadExistingLines(UserSession session) async {
    final savedLines = await _ds.getLines(
      clientId: session.clientId, companyId: session.companyId,
      deliveryNo: _deliveryNo!, deliveryDate: _fmtDate(_deliveryDate),
    );
    if (!mounted) return;
    final invoiceLines = await _ds.getInvoiceLines(
      clientId: session.clientId, companyId: session.companyId,
      invoiceNo: _invoiceNo!, invoiceDate: _invoiceDate!,
    );

    if (!mounted) return;
    for (final old in _lines) { old.dispose(); }
    _lines.clear();
    final newLines = <_SDLineRow>[];
    for (final sl in savedLines) {
      final il = invoiceLines.firstWhere(
        (l) => l['serial_no'] == sl['invoice_line_serial'],
        orElse: () => const {},
      );
      if (_status == 'DRAFT' && (il.isEmpty || (il['product_id'] != null && il['product_id'] != sl['product_id']))) {
        throw StateError('The source invoice line is missing or its product has changed.');
      }
      final product = (il['product'] ?? sl['product']) as Map<String, dynamic>?;
      final uom = sl['uom'] as Map<String, dynamic>?;
      final invoicedBaseQty = (il['base_qty'] as num? ?? 0).toDouble();
      final deliveredQty    = (il['delivered_qty'] as num? ?? 0).toDouble();
      final row = _SDLineRow(
        invoiceLineSerial: sl['invoice_line_serial'] as int,
        productId: sl['product_id'] as String,
        productDisplay: product != null ? '[${product['product_code']}] ${product['product_name']}' : '',
        uomId: sl['uom_id'] as String?,
        uomLabel: uom?['description'] as String?,
        uomConversionFactor: (sl['uom_conversion_factor'] as num? ?? 1).toDouble(),
        // fn_approve_sales_delivery increments delivered_qty only on approval.
        pendingQty: invoicedBaseQty - deliveredQty,
        barcode: sl['barcode'] as String? ?? il['barcode'] as String?,
        codes: {..._codes(il, product), if (sl['barcode']?.toString().trim().isNotEmpty == true) sl['barcode'].toString().trim()},
        partNumber: product?['part_number'] as String?,
        trackingType: product?['tracking_type'] as String? ?? 'UNKNOWN',
        existingLineSerialNo: sl['serial_no'] as int,
        originalBase: (sl['base_qty'] as num?)?.toDouble(),
        initialQtyPack: (sl['qty_pack'] as num? ?? sl['base_qty'] as num? ?? 0).toDouble(),
        initialQtyLoose: (sl['qty_loose'] as num? ?? 0).toDouble(),
      );
      _lines.add(row);
      newLines.add(row);
    }
    await _prepareTracking(newLines, restoring: true);
  }

  Future<void> _loadPostedVouchers() async {
    final session = ref.read(sessionProvider)!;
    try {
      final vouchers = await _ds.getPostedVouchers(
        clientId: session.clientId, companyId: session.companyId, deliveryNo: _deliveryNo!,
      );
      final lines = <String, List<Map<String, dynamic>>>{};
      for (final v in vouchers) {
        lines[v['trans_no'] as String] = await _ds.getPostedVoucherLines(
          clientId: session.clientId, companyId: session.companyId,
          voucherNo: v['trans_no'] as String, voucherDate: v['trans_date'] as String,
        );
      }
      if (mounted) setState(() { _postedVouchers = vouchers; _voucherLines..clear()..addAll(lines); });
    } catch (_) { /* best-effort */ }
  }

  Future<void> _loadCustomerDeliveryLocations() async {
    final session = ref.read(sessionProvider)!;
    final customerId = _customerId;
    if (customerId == null) return;
    try {
      final rows = await _ds.getCustomerDeliveryLocations(
        clientId: session.clientId, companyId: session.companyId, customerId: _customerId!,
      );
      if (!mounted || _customerId != customerId) return;
      setState(() => _customerDeliveryLocations = rows);
      // Pre-fill the default location on a brand-new delivery only — never
      // silently overwrite an already-chosen/typed ship-to on reopen.
      if (_isNew && _shipFields.every((c) => c.text.isEmpty)) {
        final def = rows.firstWhereOrNull((r) => r['is_default'] == true) ?? rows.firstOrNull;
        if (def != null) _applyShipToLocation(def);
      }
    } catch (_) { /* best-effort */ }
  }

  void _applyShipToLocation(Map<String, dynamic> loc) {
    setState(() {
      _shipToLocationId = loc['id'] as String?;
      _shipToLocationNameCtrl.text = loc['location_name'] as String? ?? '';
      _shipToAddressLine1Ctrl.text = loc['address_line1'] as String? ?? '';
      _shipToAddressLine2Ctrl.text = loc['address_line2'] as String? ?? '';
      _shipToCityId = loc['city_id'] as String?;
      _shipToContactPersonCtrl.text = loc['contact_person'] as String? ?? '';
      _shipToContactPhoneCtrl.text  = loc['contact_phone'] as String? ?? '';
    });
  }

  Future<void> _loadTransportDetails() async {
    final session = ref.read(sessionProvider)!;
    if (_deliveryNo == null) return;
    try {
      final t = await _ds.getTransportDetails(
        clientId: session.clientId, companyId: session.companyId,
        deliveryNo: _deliveryNo!, deliveryDate: _fmtDate(_deliveryDate),
      );
      if (t != null && mounted) {
        setState(() {
          _vehicleNoCtrl.text       = t['vehicle_no'] as String? ?? '';
          _transporterNameCtrl.text = t['transporter_name'] as String? ?? '';
          _driverNameCtrl.text      = t['driver_name'] as String? ?? '';
          _driverPhoneCtrl.text     = t['driver_phone'] as String? ?? '';
        });
      }
    } catch (_) { /* best-effort, optional field */ }
  }

  // ── Invoice selection ─────────────────────────────────────────────────────

  Future<void> _searchInvoices(String query) async {
    final session = ref.read(sessionProvider)!;
    try {
      final rows = await _ds.getPendingDeliveryInvoices(
        clientId: session.clientId, companyId: session.companyId, search: query,
      );
      if (mounted) setState(() => _invoiceOptions = rows);
    } catch (_) { /* picker is best-effort */ }
  }

  Future<void> _onInvoiceSelected(Map<String, dynamic> invoice) async {
    final session = ref.read(sessionProvider)!;
    setState(() {
      _discardRemoved();
      _highlighted = null;
      if (_customerId != invoice['customer_id']) {
        _customerDeliveryLocations = [];
        _shipToLocationId = null;
        _shipToCityId = null;
        for (final field in _shipFields) { field.clear(); }
      }
      _invoiceNo   = invoice['invoice_no'] as String;
      _invoiceDate = invoice['invoice_date'] as String;
      _customerId  = invoice['customer_id'] as String?;
      final customer = invoice['customer'] as Map<String, dynamic>?;
      _customerDisplay = customer != null ? '[${customer['account_code']}] ${customer['account_name']}' : '';
      _locationId = invoice['location_id'] as String?;
      final location = invoice['location'] as Map<String, dynamic>?;
      _locationName = location?['location_name'] as String?;
      for (final l in _lines) { l.dispose(); }
      _lines.clear();
      _loadingInvoiceLines = true;
    });
    final destinations = _loadCustomerDeliveryLocations();
    final number = _invoiceNo, date = _invoiceDate;
    try {
      final invoiceLines = await _ds.getInvoiceLines(
        clientId: session.clientId, companyId: session.companyId,
        invoiceNo: _invoiceNo!, invoiceDate: _invoiceDate!,
      );
      if (!mounted || _invoiceNo != number || _invoiceDate != date) return;
      final newLines = <_SDLineRow>[];
      setState(() {
        for (final il in invoiceLines) {
          final invoicedBaseQty = (il['base_qty'] as num? ?? 0).toDouble();
          final deliveredQty    = (il['delivered_qty'] as num? ?? 0).toDouble();
          final pending = invoicedBaseQty - deliveredQty;
          if (pending <= 0) continue; // fully delivered already — nothing left to offer
          final product = il['product'] as Map<String, dynamic>?;
          final uom = il['uom'] as Map<String, dynamic>?;
          final factor = (il['uom_conversion_factor'] as num? ?? 1).toDouble();
          if (factor <= 0) throw StateError('Check the invoice unit conversion factor.');
          // Pending is always in base units. For whole packs, show any remainder separately.
          final split = session.qtyEntryMode != 'PACK_ONLY' && factor > 1;
          final packs = split ? (pending / factor).floorToDouble() : pending / factor;
          final row = _SDLineRow(
            invoiceLineSerial: il['serial_no'] as int,
            productId: il['product_id'] as String,
            productDisplay: product != null ? '[${product['product_code']}] ${product['product_name']}' : '',
            uomId: il['uom_id'] as String?,
            uomLabel: uom?['description'] as String?,
            uomConversionFactor: factor,
            pendingQty: pending,
            originalBase: double.parse(_qty(pending)),
            initialQtyPack: packs,
            initialQtyLoose: split ? pending - packs * factor : 0,
            codes: _codes(il, product),
            partNumber: product?['part_number'] as String?,
            barcode: il['barcode'] as String?,
            trackingType: product?['tracking_type'] as String? ?? 'UNKNOWN',
          );
          _lines.add(row);
          newLines.add(row);
        }
      });
      await Future.wait([destinations, _prepareTracking(newLines, restoring: false)]);
      if (mounted && number == _invoiceNo && date == _invoiceDate) setState(() => _loadingInvoiceLines = false);
    } catch (e, st) {
      AppLogger.error('SalesDeliveryLoadInvoiceLines', e, st);
      if (mounted && number == _invoiceNo && date == _invoiceDate) { setState(() {
        for (final line in _lines) { line.dispose(); }
        _lines.clear();
        _loadingInvoiceLines = false;
      }); _showSnack(ErrorPresenter.format(e, action: 'load invoice lines'), color: AppColors.negative); }
    }
  }

  void _removeLine(_SDLineRow row) {
    setState(() { _lines.remove(row); row.dispose(); });
  }

  /// Mandatory whenever delivery qty > 0 on a tracked line — same strictness
  /// as every other consolidation-shaped module in this schema.
  String? _batchSerialError(_SDLineRow row) {
    if (row.deliveryQty <= 0) return null;
    if (row.tracked && !row.candidatesLoaded) return 'Reload tracking details for ${row.productDisplay}.';
    if (row.serialCandidates.any((s) => s.selected && !s.available)) {
      return 'Remove unavailable serial numbers for ${row.productDisplay}.';
    }
    if (row.isBatchTracked) {
      if (row.batchCandidates.isEmpty) return 'No stock found for "${row.productDisplay}".';
      if ((row.batchQtySum - row.deliveryQty).abs() > 0.00001) {
        return 'Batch quantities for "${row.productDisplay}" total ${_qty(row.batchQtySum)} '
            'but the delivery quantity is ${_qty(row.deliveryQty)}.';
      }
    } else if (row.isSerialTracked) {
      if (row.serialCandidates.isEmpty) return 'No in-stock serial numbers found for "${row.productDisplay}".';
      if (row.selectedSerialCount != row.deliveryQty.round() || (row.deliveryQty - row.deliveryQty.roundToDouble()).abs() > 0.00001) {
        return 'Serial numbers selected for "${row.productDisplay}" (${row.selectedSerialCount}) must match the delivery quantity '
            '(${_qty(row.deliveryQty)}).';
      }
    }
    return null;
  }

  /// Zero/negative delivery qty is never allowed (req: user cannot deliver
  /// zero qty) — also enforced server-side (DELIVERY_QTY_ZERO_NOT_ALLOWED)
  /// as defense-in-depth.
  String? _qtyError(_SDLineRow row) {
    if (!row.tracked && row.trackingType != 'NONE') {
      return 'Tracking information is missing for invoice line ${row.invoiceLineSerial}. Reopen the delivery to check the product.';
    }
    if (!_validQty(row.qtyPackCtrl.text) || !_validQty(row.qtyLooseCtrl.text)) {
      return 'Check quantities for ${row.productDisplay}. Use up to four decimal places.';
    }
    if (!row.deliveryQty.isFinite || row.uomConversionFactor <= 0) return 'Check the invoice unit and delivery quantity.';
    if (row.deliveryQty <= 0) return 'Delivery qty for "${row.productDisplay}" must be greater than zero — remove the line instead of leaving it at zero.';
    if (row.deliveryQty > row.pendingQty + 0.00001) {
      return 'Delivery qty for "${row.productDisplay}" (${_qty(row.deliveryQty)}) '
          'cannot exceed what remains pending (${_qty(row.pendingQty)}).';
    }
    return null;
  }

  // ── Save / Approve ────────────────────────────────────────────────────────

  Future<bool> _saveDraft() async {
    if (_busy || !_editable || _error != null) return false;
    if (_localDraft && ref.read(sessionProvider)?.offlineMode != true) {
      _showSnack('Wait for this local delivery to sync before editing.', color: AppColors.negative);
      return false;
    }
    final error = _validationError();
    if (error != null) { _showSnack(error, color: AppColors.negative); return false; }

    setState(() { _saving = true; _actionError = null; });
    final session = ref.read(sessionProvider)!;
    try {
      final deliverableLines = _lines.where((l) => l.deliveryQty > 0).toList();
      final batches = <Map<String, dynamic>>[];
      final serials = <Map<String, dynamic>>[];
      for (var i = 0; i < deliverableLines.length; i++) {
        final l = deliverableLines[i];
        final lineSerial = i + 1;
        if (l.isBatchTracked) {
          for (final b in l.batchCandidates.where((b) => b.allocatedQty > 0)) {
            batches.add({
              'line_serial': lineSerial, 'batch_no': b.batchNo, 'expiry_date': b.expiryDate,
              'manufacturing_date': b.manufacturingDate,
              'qty_pack': b.allocatedQty, 'qty_loose': 0, 'base_qty': b.allocatedQty,
            });
          }
        } else if (l.isSerialTracked) {
          for (final s in l.serialCandidates.where((s) => s.selected)) {
            serials.add({'line_serial': lineSerial, 'serial_no': s.serialNo});
          }
        }
      }

      final header = {
        'client_id':              session.clientId,
        'company_id':             session.companyId,
        'delivery_no':            _deliveryNo,
        'delivery_date':          _fmtDate(_deliveryDate),
        'invoice_no':             _invoiceNo,
        'invoice_date':           _invoiceDate,
        'ship_to_location_id':    _shipToLocationId,
        'ship_to_location_name':  _shipToLocationNameCtrl.text.trim(),
        'ship_to_address_line1':  _shipToAddressLine1Ctrl.text.trim(),
        'ship_to_address_line2':  _shipToAddressLine2Ctrl.text.trim(),
        'ship_to_city_id':        _shipToCityId,
        'ship_to_contact_person': _shipToContactPersonCtrl.text.trim(),
        'ship_to_contact_phone':  _shipToContactPhoneCtrl.text.trim(),
        'received_by_name':       _receivedByNameCtrl.text.trim(),
        'reason':                 _reason ?? '',
        'remarks':                _remarksCtrl.text.trim(),
      };
      final lines = deliverableLines.asMap().entries.map((e) => {
        'serial_no':             e.key + 1,
        'invoice_line_serial':   e.value.invoiceLineSerial,
        'product_id':            e.value.productId,
        'barcode':               e.value.barcode ?? '',
        'uom_id':                e.value.uomId,
        'uom_conversion_factor': e.value.uomConversionFactor,
        'qty_pack':              e.value.qtyPack,
        'qty_loose':             e.value.qtyLoose,
        'base_qty':              e.value.deliveryQty,
      }).toList();
      final transport = (_vehicleNoCtrl.text.trim().isEmpty &&
              _transporterNameCtrl.text.trim().isEmpty &&
              _driverNameCtrl.text.trim().isEmpty &&
              _driverPhoneCtrl.text.trim().isEmpty)
          ? null
          : {
              'vehicle_no':       _vehicleNoCtrl.text.trim(),
              'transporter_name': _transporterNameCtrl.text.trim(),
              'driver_name':      _driverNameCtrl.text.trim(),
              'driver_phone':     _driverPhoneCtrl.text.trim(),
            };

      if (session.offlineMode) {
        final repository = _ds;
        final localId = await ref.read(syncEngineProvider).queueDraft(
          documentType: 'SALES_DELIVERY',
          numberField: 'delivery_no',
          cache: (id) => repository.cacheDeliveryLocally(effectiveDeliveryNo: id, header: header, lines: lines),
          endpoint: '/rpc/fn_save_sales_delivery',
          payload: {'p_header': header, 'p_lines': lines, 'p_batches': batches, 'p_serials': serials, 'p_transport': transport, 'p_user_id': session.userId},
        );
        if (mounted) {
          setState(() { _deliveryNo = localId; _discardRemoved(); _saved = _snapshot(); _saving = false; });
          _showSnack('Saved offline as $localId — will sync when online, then wait for Pending Approvals to post.', color: AppColors.secondary);
        }
        return true;
      }

      final deliveryNo = await _ds.save(header: header, lines: lines, batches: batches, serials: serials, transport: transport, userId: session.userId);
      if (mounted) {
        setState(() { _deliveryNo = deliveryNo; _discardRemoved(); _saved = _snapshot(); _saving = false; });
        _showSnack('Sales Delivery $deliveryNo saved.', color: AppColors.positive);
      }
      return true;
    } on DioException catch (e) {
      if (mounted) setState(() { _saving = false; _actionError = _serverError(e); });
      return false;
    } catch (e, st) {
      AppLogger.error('SalesDeliverySave', e, st);
      if (mounted) setState(() { _saving = false; _actionError = ErrorPresenter.format(e, action: 'save this sales delivery'); });
      return false;
    }
  }

  Future<void> _approveDelivery() async {
    if (_busy || !canApprove || _status != 'DRAFT' || _error != null || _localDraft) return;
    final session = ref.read(sessionProvider)!;
    if (_isNew) return;
    if (session.offlineMode) {
      _showSnack('Approval requires an online connection.', color: AppColors.negative);
      return;
    }
    final touch = Responsive.isMobile(context);
    if (touch) {
      final issue = !listEquals(_saved, _snapshot())
          ? 'Save your changes before approving this delivery.' : _validationError();
      if (issue != null) { _showSnack(issue, color: AppColors.negative); return; }
    }
    final confirmed = await (touch ? _confirmDelivery() : showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Approve Sales Delivery'),
        content: const Text('Once approved, stock will be dispatched and a Cost of Sales entry will be posted to Finance. '
            'This delivery can no longer be edited. Continue?'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context, rootNavigator: true).pop(false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.of(context, rootNavigator: true).pop(true),
            style: FilledButton.styleFrom(backgroundColor: AppColors.secondary),
            child: const Text('Approve'),
          ),
        ],
      ),
    ));
    if (!mounted || confirmed != true || _busy || !canApprove || _status != 'DRAFT') return;
    if (ref.read(sessionProvider)?.offlineMode != false) return;

    setState(() { _approving = true; _actionError = null; });
    try {
      await _ds.approve(
        clientId: session.clientId, companyId: session.companyId,
        deliveryNo: _deliveryNo!, deliveryDate: _fmtDate(_deliveryDate), approvedBy: session.userId,
      );
      if (mounted) {
        // Real bug fixed 2026-09-13: this used to rely ENTIRELY on _init()'s
        // re-fetch to pick up the new status -- if that reload raced or
        // transiently failed, _status stayed 'DRAFT' in memory even though
        // the backend had already approved, leaving Save Draft/Approve
        // visibly enabled. Set it directly here first, matching the proven
        // pattern GRN's own _approveGrn() already uses (`_status =
        // 'APPROVED'` in the same setState as the success path) -- the
        // buttons hide immediately and correctly regardless of what the
        // follow-up reload does.
        setState(() => _status = 'APPROVED');
        _showSnack('Sales Delivery $_deliveryNo approved.', color: AppColors.positive);
        await _init();
      }
    } on DioException catch (e) {
      if (mounted) setState(() { _actionError = _serverError(e); });
    } catch (e, st) {
      AppLogger.error('SalesDeliveryApprove', e, st);
      if (mounted) setState(() { _actionError = ErrorPresenter.format(e, action: 'approve this sales delivery'); });
    } finally {
      if (mounted) setState(() => _approving = false);
    }
  }

  String _serverError(DioException e) {
    final data = e.response?.data;
    if (data is Map && data['message'] is String) return data['message'] as String;
    return e.message ?? e.toString();
  }

  // ── Print ─────────────────────────────────────────────────────────────────

  Map<String, dynamic> _buildPrintDocument(Map<String, dynamic> company) {
    return {
      'company': company,
      'header': {
        'delivery_no':            _deliveryNo ?? '',
        'delivery_date':          _displayDate(_deliveryDate),
        'status':                 _status,
        'invoice_no':             _invoiceNo ?? '',
        'invoice_date':           _invoiceDate ?? '',
        'customer_name':          _customerDisplay ?? '',
        'location_name':          _locationName ?? '',
        'ship_to_location_name':  _shipToLocationNameCtrl.text,
        'ship_to_address_line1':  _shipToAddressLine1Ctrl.text,
        'ship_to_address_line2':  _shipToAddressLine2Ctrl.text,
        'ship_to_contact_person': _shipToContactPersonCtrl.text,
        'ship_to_contact_phone':  _shipToContactPhoneCtrl.text,
        'received_by_name':       _receivedByNameCtrl.text,
        'vehicle_no':             _vehicleNoCtrl.text,
        'transporter_name':       _transporterNameCtrl.text,
        'driver_name':            _driverNameCtrl.text,
        'driver_phone':           _driverPhoneCtrl.text,
        'reason':                 _reason ?? '',
        'remarks':                _remarksCtrl.text,
        'signatures': {
          'prepared_by':   _resolveUserName(_createdByUserId) ?? '',
          'authorised_by': _resolveUserName(_approvedByUserId) ?? '',
        },
      },
      'lines': _lines.where((l) => l.deliveryQty > 0).map((l) => {
        'product_name': l.productDisplay.contains('] ') ? l.productDisplay.split('] ').last : l.productDisplay,
        'barcode':      l.barcode ?? '',
        'uom_name':     l.uomLabel ?? '',
        'qty_pack':     l.qtyPack,
        'qty_loose':    l.qtyLoose,
        'base_qty':     l.deliveryQty,
      }).toList(),
      'totals': {},
    };
  }

  Future<void> _printDelivery() async {
    if (_deliveryNo == null) return;
    setState(() => _printing = true);
    try {
      final company  = await ref.read(companyDetailsProvider.future) ?? <String, dynamic>{};
      final template = await ref.read(printTemplateProvider('SALES_DELIVERY').future);
      final document = _buildPrintDocument(company);
      final session = ref.read(sessionProvider);
      await PrintEngine.printDocument(
        template: template,
        document: document,
        filename: '$_deliveryNo.pdf',
        printedByName: session?.fullName,
        printedOn: DateTime.now(),
      );
    } catch (e, st) {
      AppLogger.error('SalesDeliveryPrint', e, st);
      if (mounted) _showSnack(ErrorPresenter.format(e, action: 'print this delivery'), color: AppColors.negative);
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
      onPressed: _busy ? null : _printDelivery,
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
    if (color == AppColors.negative && Responsive.isMobile(context)) {
      if (!_showingError) {
        _showingError = true;
        showDialog<void>(context: context, builder: (_) =>
          DocumentProblemDialog(title: 'Check delivery', message: msg))
            .whenComplete(() => _showingError = false);
      }
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg), backgroundColor: color));
  }

  Future<void> _pickDate(DateTime? current, ValueChanged<DateTime> onPicked) async {
    // No future dates — hard client-side guard mirroring the server's own
    // unconditional FUTURE_DATE_NOT_ALLOWED check at Approve.
    final d = await showDatePicker(context: context, initialDate: current ?? DateTime.now(),
        firstDate: DateTime(2020), lastDate: DateTime.now());
    if (mounted && d != null) onPicked(d);
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    refreshScreenHeader();
    final isMobile = Responsive.isMobile(context);
    final showLooseQty = (ref.watch(sessionProvider)?.qtyEntryMode ?? 'PACK_AND_LOOSE') != 'PACK_ONLY';

    if (isMobile) {
      final session = ref.watch(sessionProvider)!;
      return _DeliveryPhone(this, session);
    }
    final locked = _status != 'DRAFT';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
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
                      _buildLinesCard(locked, showLooseQty, isMobile),
                      const SizedBox(height: 16),
                      _buildShipToCard(locked, isMobile),
                      const SizedBox(height: 16),
                      _buildTransportCard(locked, isMobile),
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
    final invoiceLocked = locked || _lines.isNotEmpty || !_isNew;
    // Date locks once the document has a real number too, not just once
    // approved — a saved DRAFT's date should not be silently changeable
    // after the fact (real bug reported live).
    final dateLocked = locked || _deliveryNo != null;

    final invoiceField = SakalFieldCard(
      label: 'Invoice', required: true, editable: !invoiceLocked,
      child: SakalAutocomplete<Map<String, dynamic>>(
        key: ValueKey(_invoiceNo ?? ''),
        initialValue: TextEditingValue(text: _invoiceNo != null ? '$_invoiceNo — ${_customerDisplay ?? ''}' : ''),
        displayStringForOption: (i) {
          final c = i['customer'] as Map<String, dynamic>?;
          final loc = i['location'] as Map<String, dynamic>?;
          final pending = (i['pending_qty'] as num?)?.toStringAsFixed(2) ?? '';
          return '${i['invoice_no']} — ${c != null ? '[${c['account_code']}] ${c['account_name']}' : ''}'
              '${loc != null ? ' · ${loc['location_name']}' : ''} · Pending $pending';
        },
        optionsBuilder: (v) {
          if (invoiceLocked) return const [];
          unawaited(_searchInvoices(v.text));
          return _invoiceOptions;
        },
        onSelected: (i) => _onInvoiceSelected(i),
        enabled: !invoiceLocked,
        decoration: bare,
        style: style,
      ),
    );
    final deliveryNoField = SakalFieldCard.readOnly(label: 'Delivery No', value: _deliveryNo ?? '(auto on save)');
    final deliveryDateField = SakalFieldCard(
      label: 'Delivery Date', required: true, editable: !locked,
      child: InkWell(
        onTap: dateLocked ? null : () => _pickDate(_deliveryDate, (d) => setState(() => _deliveryDate = d)),
        child: Row(children: [
          Expanded(child: Text(_displayDate(_deliveryDate), style: style)),
          Icon(Icons.calendar_today_outlined, size: 15, color: locked ? AppColors.textDisabled : AppColors.primary),
        ]),
      ),
    );
    final customerField = SakalFieldCard.readOnly(label: 'Customer', value: _customerDisplay ?? '—');
    // Dispatch location is always as-per-invoice — displayed, never editable.
    final locationField = SakalFieldCard.readOnly(label: 'Dispatch Location', value: _locationName ?? '—');
    final receivedByField = SakalFieldCard(
      label: 'Received By', editable: !locked,
      child: TextFormField(
        controller: _receivedByNameCtrl, enabled: !locked, decoration: bare, style: style,
      ),
    );
    final reasonField = SakalFieldCard(
      label: 'Reason', editable: !locked,
      child: TextFormField(
        initialValue: _reason,
        enabled: !locked, decoration: bare, style: style,
        onChanged: (v) => _reason = v,
      ),
    );
    final remarksField = SakalFieldCard(
      label: 'Remarks', editable: !locked,
      child: TextFormField(
        controller: _remarksCtrl, enabled: !locked, decoration: bare, style: style,
      ),
    );

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: const BorderSide(color: AppColors.border)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SakalFieldRow(isMobile: isMobile, children: [invoiceField, deliveryNoField, deliveryDateField]),
          const SizedBox(height: 12),
          SakalFieldRow(isMobile: isMobile, children: [customerField, locationField, receivedByField]),
          const SizedBox(height: 12),
          SakalFieldRow(isMobile: isMobile, children: [reasonField, remarksField]),
        ]),
      ),
    );
  }

  // ── Ship-To card ──────────────────────────────────────────────────────────

  Widget _buildShipToCard(bool locked, bool isMobile) {
    final isCompact = ref.watch(isCompactDensityProvider);
    const bare  = SakalFieldCard.bareDecoration;
    final style = SakalFieldCard.valueTextStyle(isCompact);

    final pickerField = SakalFieldCard(
      label: 'Saved Delivery Location', editable: !locked,
      child: DropdownButtonFormField<String?>(
        initialValue: _shipToLocationId,
        isExpanded: true, isDense: true, itemHeight: null,
        decoration: bare, style: style,
        items: [
          const DropdownMenuItem(value: null, child: Text('— Type address manually —')),
          ..._customerDeliveryLocations.map((l) => DropdownMenuItem(value: l['id'] as String, child: Text(l['location_name'] as String, overflow: TextOverflow.ellipsis))),
        ],
        onChanged: locked ? null : (v) {
          final loc = _customerDeliveryLocations.firstWhereOrNull((l) => l['id'] == v);
          if (loc != null) _applyShipToLocation(loc);
        },
      ),
    );
    final addr1Field = SakalFieldCard(
      label: 'Address Line 1', editable: !locked,
      child: TextFormField(controller: _shipToAddressLine1Ctrl, enabled: !locked, decoration: bare, style: style),
    );
    final addr2Field = SakalFieldCard(
      label: 'Address Line 2', editable: !locked,
      child: TextFormField(controller: _shipToAddressLine2Ctrl, enabled: !locked, decoration: bare, style: style),
    );
    final contactPersonField = SakalFieldCard(
      label: 'Contact Person', editable: !locked,
      child: TextFormField(controller: _shipToContactPersonCtrl, enabled: !locked, decoration: bare, style: style),
    );
    final contactPhoneField = SakalFieldCard(
      label: 'Contact Phone', editable: !locked,
      child: TextFormField(controller: _shipToContactPhoneCtrl, enabled: !locked, decoration: bare, style: style),
    );

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: const BorderSide(color: AppColors.border)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Ship To', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
          const SizedBox(height: 4),
          const Text('Defaults to the customer\'s saved delivery address, if one exists — editable per delivery.',
              style: TextStyle(fontSize: 11, color: AppColors.textSecondary)),
          const SizedBox(height: 12),
          SakalFieldRow(isMobile: isMobile, children: [pickerField]),
          const SizedBox(height: 12),
          SakalFieldRow(isMobile: isMobile, children: [addr1Field, addr2Field]),
          const SizedBox(height: 12),
          SakalFieldRow(isMobile: isMobile, children: [contactPersonField, contactPhoneField]),
        ]),
      ),
    );
  }

  // ── Transport Details card (optional) ────────────────────────────────────

  Widget _buildTransportCard(bool locked, bool isMobile) {
    final isCompact = ref.watch(isCompactDensityProvider);
    const bare  = SakalFieldCard.bareDecoration;
    final style = SakalFieldCard.valueTextStyle(isCompact);

    final vehicleField = SakalFieldCard(
      label: 'Vehicle No', editable: !locked,
      child: TextFormField(controller: _vehicleNoCtrl, enabled: !locked, decoration: bare, style: style),
    );
    final transporterField = SakalFieldCard(
      label: 'Transporter', editable: !locked,
      child: TextFormField(controller: _transporterNameCtrl, enabled: !locked, decoration: bare, style: style),
    );
    final driverField = SakalFieldCard(
      label: 'Driver Name', editable: !locked,
      child: TextFormField(controller: _driverNameCtrl, enabled: !locked, decoration: bare, style: style),
    );
    final driverPhoneField = SakalFieldCard(
      label: 'Driver Phone', editable: !locked,
      child: TextFormField(controller: _driverPhoneCtrl, enabled: !locked, decoration: bare, style: style),
    );

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: const BorderSide(color: AppColors.border)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Transport Details', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
          const SizedBox(height: 4),
          const Text('Optional.', style: TextStyle(fontSize: 11, color: AppColors.textSecondary)),
          const SizedBox(height: 12),
          SakalFieldRow(isMobile: isMobile, children: [vehicleField, transporterField]),
          const SizedBox(height: 12),
          SakalFieldRow(isMobile: isMobile, children: [driverField, driverPhoneField]),
        ]),
      ),
    );
  }

  // ── Lines card ────────────────────────────────────────────────────────────

  Widget _buildLinesCard(bool locked, bool showLooseQty, bool isMobile) {
    // Computed once, then embedded either as a plain vertical spread
    // (mobile) or wrapped in SakalScrollableTable (desktop) below — a
    // desktop table this wide can exceed real desktop widths, not just
    // narrow test viewports, and a Row/Column can't reflow its own
    // columns onto multiple lines and stay a valid table, so horizontal
    // scroll is the fix here (see CLAUDE.md's "Line-items grid" pattern).
    final lineWidgets = _lines.map((row) => _buildLineCard(row, locked, showLooseQty, isMobile)).toList();
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: const BorderSide(color: AppColors.border)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Delivery Lines', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
          const SizedBox(height: 4),
          const Text('Pending quantity is pre-filled — reduce or remove a line you don\'t want to deliver yet.',
              style: TextStyle(fontSize: 11, color: AppColors.textSecondary)),
          const SizedBox(height: 12),
          if (_loadingInvoiceLines)
            const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
          else if (_lines.isEmpty)
            const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('No lines yet — pick an invoice above.',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary)))
          else if (isMobile)
            ...lineWidgets
          else
            SakalScrollableTable(
              header: _buildLinesHeader(showLooseQty),
              rows: lineWidgets,
            ),
        ]),
      ),
    );
  }

  // Header row for the desktop line-items table — same SizedBox widths as
  // _buildLineCard's own desktop Row below, so the dark SakalTableHeaderBar
  // lines up column-for-column with the data underneath.
  Widget _buildLinesHeader(bool showLooseQty) {
    return SakalTableHeaderBar(cells: [
      SizedBox(width: 220, child: SakalTableHeaderBar.label('Product')),
      const SizedBox(width: 8),
      SizedBox(width: 90, child: SakalTableHeaderBar.label('Pending')),
      const SizedBox(width: 8),
      SizedBox(width: 70, child: SakalTableHeaderBar.label('Unit')),
      const SizedBox(width: 8),
      SizedBox(width: 130, child: SakalTableHeaderBar.label('Barcode')),
      const SizedBox(width: 8),
      SizedBox(width: 110, child: SakalTableHeaderBar.label(showLooseQty ? 'Delivery Qty Pack' : 'Delivery Qty')),
      if (showLooseQty) ...[const SizedBox(width: 8), SizedBox(width: 110, child: SakalTableHeaderBar.label('Delivery Qty Loose'))],
      const SizedBox(width: 40), // reserves the delete-icon column's width
    ]);
  }

  Widget _buildLineCard(_SDLineRow row, bool locked, bool showLooseQty, bool isMobile) {
    final isCompact = ref.watch(isCompactDensityProvider);
    const bare  = SakalFieldCard.bareDecoration;
    final style = SakalFieldCard.valueTextStyle(isCompact);

    final productField = SakalFieldCard.readOnly(label: 'Product', value: row.productDisplay.isEmpty ? '—' : row.productDisplay, showLabel: isMobile);
    final pendingField = SakalFieldCard.readOnly(
        label: 'Pending', value: '${_qty(row.pendingQty)}${row.uomLabel != null ? ' ${row.uomLabel}' : ''}', showLabel: isMobile);
    final unitField = SakalFieldCard.readOnly(label: 'Unit', value: row.uomLabel ?? '—', showLabel: isMobile);
    final barcodeField = SakalFieldCard.readOnly(label: 'Barcode', value: (row.barcode?.isNotEmpty ?? false) ? row.barcode! : '—', showLabel: isMobile);
    final qtyPackField = SakalFieldCard(
      label: showLooseQty ? 'Delivery Qty Pack' : 'Delivery Qty', editable: !locked,
      showLabel: isMobile,
      child: TextFormField(
        controller: row.qtyPackCtrl, enabled: !locked,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: bare, style: style,
        onChanged: (_) { setState(() {}); if (row.isBatchTracked || row.isSerialTracked) _autoAllocateFefo(row); },
      ),
    );
    final qtyLooseField = SakalFieldCard(
      label: 'Delivery Qty Loose', editable: !locked,
      showLabel: isMobile,
      child: TextFormField(
        controller: row.qtyLooseCtrl, enabled: !locked,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: bare, style: style,
        onChanged: (_) { setState(() {}); if (row.isBatchTracked || row.isSerialTracked) _autoAllocateFefo(row); },
      ),
    );
    final batchSerialBody = row.isBatchTracked || row.isSerialTracked
        ? _buildBatchSerialEditor(row, locked, isMobile)
        : const SizedBox.shrink();

    if (isMobile) {
      // 2-column grid for secondary fields instead of a loose Wrap.
      final secondaryFields = <Widget>[
        unitField,
        barcodeField,
        qtyPackField,
        if (showLooseQty) qtyLooseField,
      ];
      final pairedRows = <Widget>[];
      for (var i = 0; i < secondaryFields.length; i += 2) {
        pairedRows.add(SakalFieldRow(
          isMobile: true,
          children: secondaryFields.sublist(i, (i + 2).clamp(0, secondaryFields.length)),
        ));
        if (i + 2 < secondaryFields.length) pairedRows.add(const SizedBox(height: 8));
      }
      return SakalLineItemCard(
        title: row.productDisplay.isEmpty ? 'Line' : row.productDisplay,
        subtitle: 'Pending ${_qty(row.pendingQty)}${row.uomLabel != null ? ' ${row.uomLabel}' : ''}',
        onDelete: locked ? null : () => _removeLine(row),
        fields: const [],
        body: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ...pairedRows,
          if (row.isBatchTracked || row.isSerialTracked) ...[const SizedBox(height: 8), batchSerialBody],
        ]),
      );
    }

    // Desktop — a continuous row under _buildLinesHeader's dark bar, same
    // left-to-right column order/widths as that header.
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.border))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 220, child: productField),
          const SizedBox(width: 8),
          SizedBox(width: 90, child: pendingField),
          const SizedBox(width: 8),
          SizedBox(width: 70, child: unitField),
          const SizedBox(width: 8),
          SizedBox(width: 130, child: barcodeField),
          const SizedBox(width: 8),
          SizedBox(width: 110, child: qtyPackField),
          if (showLooseQty) ...[const SizedBox(width: 8), SizedBox(width: 110, child: qtyLooseField)],
          SizedBox(
            width: 40,
            child: locked ? null : IconButton(icon: const Icon(Icons.close, size: 18), onPressed: () => _removeLine(row), tooltip: 'Remove line'),
          ),
        ]),
        if (row.isBatchTracked || row.isSerialTracked) Padding(padding: const EdgeInsets.only(top: 8), child: batchSerialBody),
      ]),
    );
  }

  // ── Batch / Serial picker (per delivery line, FEFO from live stock) ──────

  Widget _buildBatchSerialEditor(_SDLineRow row, bool locked, bool isMobile) {
    final isBatch = row.isBatchTracked;
    final fieldTextStyle = SakalFieldCard.valueTextStyle(ref.watch(isCompactDensityProvider));

    if (row.loadError != null) {
      return TextButton(onPressed: _busy ? null : () => _retryStock(row), child: Text(row.loadError!));
    }
    if (!row.candidatesLoaded) {
      return const Padding(padding: EdgeInsets.only(top: 10), child: LinearProgressIndicator());
    }

    Widget batchFields() {
      final fields = row.batchCandidates.map((b) => SakalFieldCard(
            label: '${b.batchNo} (avail ${b.availableBalance})'
                '${b.manufacturingDate != null ? ' · mfg ${b.manufacturingDate}' : ''}'
                '${b.expiryDate != null ? ' · exp ${b.expiryDate}' : ''}',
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
      return Wrap(spacing: 10, runSpacing: 10, children: fields.map((f) => SizedBox(width: 240, child: f)).toList());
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
          Text(isBatch ? 'Batches to Deliver (FEFO auto-allocated)' : 'Serial Numbers to Deliver (FEFO auto-allocated)',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.textSecondary)),
          const SizedBox(width: 10),
          Text(isBatch
              ? '${_qty(row.batchQtySum)} / ${_qty(row.deliveryQty)}'
              : '${row.selectedSerialCount} / ${row.deliveryQty.toStringAsFixed(0)}',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600,
                  color: (isBatch ? (row.batchQtySum - row.deliveryQty).abs() < 0.0001
                                  : row.selectedSerialCount == row.deliveryQty.round())
                      ? AppColors.positive : AppColors.negative)),
          const Spacer(),
          TextButton.icon(
            onPressed: locked ? null : () => setState(() => _autoAllocateFefo(row)),
            icon: const Icon(Icons.auto_fix_high, size: 14),
            label: const Text('Reset to FEFO', style: TextStyle(fontSize: 11)),
          ),
        ]),
        const SizedBox(height: 8),
        if (isBatch && row.batchCandidates.isEmpty)
          const Text('No stock found for this product at this location.', style: TextStyle(fontSize: 11, color: AppColors.negative))
        else if (!isBatch && row.serialCandidates.isEmpty)
          const Text('No in-stock serial numbers found for this product at this location.', style: TextStyle(fontSize: 11, color: AppColors.negative))
        else if (isBatch)
          batchFields()
        else
          Wrap(spacing: 8, runSpacing: 8, children: row.serialCandidates.map((s) => FilterChip(
                label: Text(s.serialNo, style: const TextStyle(fontSize: 12)),
                selected: s.selected,
                onSelected: locked || (!s.available && !s.selected) ? null : (v) => setState(() => s.selected = v),
              )).toList()),
      ]),
    );
  }

  // ── Posted Journal Entries ────────────────────────────────────────────────

  Widget _buildPostedVouchersSection() {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: const BorderSide(color: AppColors.border)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Posted Journal Entries', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
          const SizedBox(height: 12),
          ..._postedVouchers.map((v) {
            final lines = _voucherLines[v['trans_no']] ?? const [];
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${v['voucher_type_code']} · ${v['trans_no']}',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.primary)),
                const SizedBox(height: 6),
                ...lines.map((l) {
                  final acc = l['account'] as Map<String, dynamic>?;
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(children: [
                      Expanded(child: Text(acc != null ? '[${acc['account_code']}] ${acc['account_name']}' : '—', style: const TextStyle(fontSize: 12))),
                      SizedBox(width: 50, child: Text(l['trans_nature'] as String? ?? '', style: const TextStyle(fontSize: 12))),
                      SizedBox(width: 90, child: Text(((l['trans_amount'] as num?) ?? 0).toStringAsFixed(2), textAlign: TextAlign.right, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
                    ]),
                  );
                }),
              ]),
            );
          }),
        ]),
      ),
    );
  }
}
