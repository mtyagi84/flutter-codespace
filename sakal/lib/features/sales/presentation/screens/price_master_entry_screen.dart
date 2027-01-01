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
import '../../../../core/utils/barcode_scan_field_controller.dart';
import '../../../../core/utils/product_barcode_search.dart';
import '../../../../core/utils/deferred_row_disposal.dart';
import '../../../../core/utils/product_lookup.dart';
import '../../../../core/utils/quantity_text.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../core/widgets/sakal_header_action_button.dart';
import '../../../../core/utils/screen_permission_mixin.dart';
import '../../../../core/widgets/mobile_document_picker.dart';
import '../../../../core/widgets/mobile_document_widgets.dart';
import '../../../../core/widgets/mobile_product_picker.dart';
import '../../../../core/widgets/offline_banner.dart';
import '../../../../core/widgets/pending_sync_badge.dart';
import '../../../../core/widgets/sakal_autocomplete.dart';
import '../../../../core/widgets/sakal_field_card.dart';
import '../../../../core/widgets/sakal_field_row.dart';
import '../../../../core/widgets/sakal_table_header_bar.dart';
import '../../../../core/widgets/sakal_scrollable_table.dart';
import '../../domain/repositories/price_master_repository.dart';
import '../providers/price_master_providers.dart';

part 'price_master_phone.dart';

class _PriceLineRow implements DisposableRow {
  String? productId;
  String  productDisplay = '';
  // Product's own rim_products.cost_currency_id — needed for the Cost
  // Price three-way currency rule (see docs/screens/sales_price_master.md
  // §4). Fetched alongside the product, never re-derived.
  String? costCurrencyId;
  List<Map<String, dynamic>> uomOptions = [];
  bool    uomLoading = false;
  String? uomId;
  String? uomLabel;
  double  uomConversionFactor = 1;
  // What was actually scanned to build/identify this line — audit only,
  // null if the line was added via the Product Autocomplete instead.
  String? barcode;
  bool    costLoading = false;
  double  costPrice = 0;
  bool    syncing = false; // guards the Margin% <-> Selling Price recompute loop
  // Only the newest cost lookup for this line is applied.
  int     costVersion = 0;
  final TextEditingController marginPercentCtrl = TextEditingController();
  final TextEditingController sellingPriceCtrl  = TextEditingController(text: '0');
  final FocusNode marginFocusNode = FocusNode();
  String? belowCostReasonId;
  // No taxGroupId — rim_products.sales_tax_group_id is already the
  // authoritative link, resolved at the point of sale by a future Sales
  // Order/Invoice, not carried on this line.
  bool    isTaxInclusive = false;
  final TextEditingController remarksCtrl = TextEditingController();

  double get sellingPrice => QuantityText.value(sellingPriceCtrl.text);
  bool get isBelowCost => costPrice > 0 && sellingPrice < costPrice;

  @override
  void dispose() {
    sellingPriceCtrl.dispose();
    marginPercentCtrl.dispose();
    marginFocusNode.dispose();
    remarksCtrl.dispose();
  }
}

class PriceMasterEntryScreen extends ConsumerStatefulWidget {
  final String? editEntryNo;
  final String? editEntryDate;
  const PriceMasterEntryScreen({super.key, this.editEntryNo, this.editEntryDate});

  @override
  ConsumerState<PriceMasterEntryScreen> createState() => _PriceMasterEntryScreenState();
}

class _PriceMasterEntryScreenState extends ConsumerState<PriceMasterEntryScreen>
    with ScreenPermissionMixin<PriceMasterEntryScreen>, ScreenHeaderMixin<PriceMasterEntryScreen>, DeferredRowDisposal<PriceMasterEntryScreen> {
  @override String get screenName => RouteNames.salesPriceMaster;

  @override
  ScreenHeaderInfo buildScreenHeader() {
    // Desktop: Save Draft / Approve in the TopBar like the transaction entry
    // screens; phones keep the body-level button row (no spare AppBar width).
    final isOffline   = ref.read(sessionProvider)?.offlineMode ?? false;
    final canSave     = _status == 'DRAFT' && (_isNew ? canAdd : canEdit);
    final showApprove = !isOffline && _status == 'DRAFT' && canApprove && !_isNew;
    final desktop     = !Responsive.isMobile(context);
    if (!desktop) {
      return ScreenHeaderInfo(
        title: _entryNo ?? 'New price batch',
        subtitle: _status == 'DRAFT' ? 'Price master · Draft' : 'Price master',
        badgeText: _status == 'APPROVED' ? 'Approved' : null,
        badgeColor: _status == 'APPROVED' ? AppColors.positive : null,
        mobileBackgroundColor: pine,
        actions: const [],
      );
    }
    return ScreenHeaderInfo(
      title: _entryNo != null ? 'Sales Price Master · $_entryNo' : 'New Price Master Batch',
      subtitle: _status != 'APPROVED' ? (_entryNo != null ? 'Draft' : 'Unsaved draft') : null,
      badgeText: _status == 'APPROVED' ? 'APPROVED' : null,
      badgeColor: _status == 'APPROVED' ? AppColors.positive : null,
      trailingBadge: _entryNo != null ? PendingSyncBadge(documentType: 'PRICE_MASTER', documentId: _entryNo!) : null,
      actions: [
        if (desktop && canSave)
          SakalHeaderActionButton(
            label: 'Save Draft', icon: Icons.save_outlined, kind: SakalActionKind.save,
            loading: _saving, onPressed: _busy ? null : _saveDraft,
          ),
        if (desktop && showApprove)
          SakalHeaderActionButton(
            label: 'Approve', icon: Icons.check_circle_outline, kind: SakalActionKind.approve,
            loading: _approving, onPressed: _busy ? null : _approve,
          ),
        if (_entryNo != null) _buildPrintButton(),
      ],
    );
  }

  @override
  void refreshScreenHeader() {
    if (mounted && ModalRoute.of(context)?.isCurrent != false) super.refreshScreenHeader();
  }

  PriceMasterRepository get _ds => ref.read(priceMasterRepositoryProvider);

  String?  _entryNo;
  DateTime _entryDate     = DateTime.now();
  DateTime _effectiveDate = DateTime.now();
  String   _status = 'DRAFT';
  String?  _locationId;
  String   _priceType = 'GENERIC'; // GENERIC | CUSTOMER
  String?  _customerId;
  String   _customerDisplay = '';
  String?  _priceCurrencyId;
  String?  _priceCurrencyCode;
  final _rateToBaseCtrl  = TextEditingController(text: '1');
  final _rateToLocalCtrl = TextEditingController(text: '1');
  final _scanCtrl = TextEditingController();
  final _scanFocusNode = FocusNode();
  late final BarcodeScanFieldController _scan = BarcodeScanFieldController(
    focusNode: _scanFocusNode,
    controller: _scanCtrl,
    onSubmit: _onHeaderScanSubmitted,
  );
  final _remarksCtrl = TextEditingController();

  List<Map<String, dynamic>> _locations  = [];
  List<Map<String, dynamic>> _currencies = [];
  String _baseCurrency  = '';
  String _localCurrency = '';
  List<Map<String, dynamic>> _products   = [];
  List<Map<String, dynamic>> _belowCostReasons = [];
  List<Map<String, dynamic>> _users = [];
  final List<_PriceLineRow> _lines = [];

  // Resolved once in _loadExisting (against _users, already loaded before
  // it) — print's "Prepared By"/"Authorised Signatory" data supply.
  String? _preparedByName;
  String? _authorisedByName;

  bool    _loading = true;
  String? _error;
  String? _actionError;
  bool    _saving = false;
  bool    _approving = false;
  bool    _printing = false;

  bool get _isNew => _entryNo == null;

  // Phone state. _dirty: something changed since the last load or save.
  bool _dirty = false;
  bool _alertOpen = false;
  bool _picking = false;
  void _updatePhone(VoidCallback update) => setState(update);
  bool get _busy => _saving || _approving || _picking;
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
    _scan.dispose();
    _scanCtrl.dispose();
    _scanFocusNode.dispose();
    _remarksCtrl.dispose();
    for (final l in _lines) { l.dispose(); }
    disposeDeferredRows();
    super.dispose();
  }

  Future<void> _init() async {
    setState(() { _loading = true; _error = null; });
    final session = ref.read(sessionProvider)!;
    _locationId = session.locationId;
    try {
      final results = await Future.wait<dynamic>([
        _ds.getProductsForPicker(clientId: session.clientId, companyId: session.companyId),
        _ds.getReasons(clientId: session.clientId, companyId: session.companyId),
        ref.read(accessibleLocationsProvider.future),
        ref.read(currenciesProvider.future),
        ref.read(baseCurrencyProvider.future),
        ref.read(localCurrencyProvider.future),
        _ds.getUsers(clientId: session.clientId, companyId: session.companyId),
      ]);
      _products         = results[0] as List<Map<String, dynamic>>;
      _belowCostReasons = results[1] as List<Map<String, dynamic>>;
      _locations        = results[2] as List<Map<String, dynamic>>;
      _currencies       = results[3] as List<Map<String, dynamic>>;
      _baseCurrency     = results[4] as String;
      _localCurrency    = results[5] as String;
      _users            = results[6] as List<Map<String, dynamic>>;

      if (widget.editEntryNo != null) {
        await _loadExisting(widget.editEntryNo!, widget.editEntryDate);
      } else {
        // Default Currency to the company's base currency (rate stays 1,
        // no fetch needed since currency == base).
        final baseMatch = _currencies.where((c) => c['currency_id'] == _baseCurrency).toList();
        if (baseMatch.isNotEmpty) {
          _priceCurrencyId   = baseMatch.first['id'] as String;
          _priceCurrencyCode = _baseCurrency;
        }
        // Deliberately no auto-added first line here (unlike Sales
        // Quotation/Stock Adjustment) — Price Type and Location must stay
        // pickable until the user actually adds a line, since adding one
        // locks both.
        if (mounted) setState(() => _loading = false);
      }
    } catch (e, st) {
      AppLogger.error('PriceMasterLoad', e, st);
      if (mounted) setState(() { _loading = false; _error = ErrorPresenter.format(e, action: 'load this data'); });
    }
  }

  Future<void> _loadExisting(String entryNo, [String? entryDate]) async {
    final session = ref.read(sessionProvider)!;
    final header = await _ds.getHeader(
      clientId: session.clientId, companyId: session.companyId,
      entryNo: entryNo, entryDate: entryDate,
    );
    if (!mounted) return;
    if (header == null) {
      // It used to open as a blank new batch with no word of what happened.
      setState(() { _loading = false; _error = 'This price batch could not be found. It may have been removed.'; });
      return;
    }

    final customer = header['customer'] as Map<String, dynamic>?;
    final currency = header['currency'] as Map<String, dynamic>?;
    _entryNo         = header['entry_no'] as String;
    _entryDate       = DateTime.parse(header['entry_date'] as String);
    _effectiveDate   = DateTime.tryParse(header['effective_date'] as String? ?? '') ?? _effectiveDate;
    _status          = header['status'] as String;
    _locationId      = header['location_id'] as String? ?? _locationId;
    _priceType       = header['price_type'] as String? ?? 'GENERIC';
    _customerId      = header['customer_id'] as String?;
    _customerDisplay = customer != null ? '[${customer['account_code']}] ${customer['account_name']}' : '';
    _priceCurrencyId   = header['price_currency_id'] as String?;
    _priceCurrencyCode = currency?['currency_id'] as String?;
    _rateToBaseCtrl.text  = (header['rate_to_base']  as num? ?? 1).toString();
    _rateToLocalCtrl.text = (header['rate_to_local'] as num? ?? 1).toString();
    _remarksCtrl.text = header['remarks'] as String? ?? '';
    _preparedByName   = _resolveUserName(header['created_by'] as String?);
    _authorisedByName = _resolveUserName(header['approved_by'] as String?);

    final savedLines = await _ds.getLines(
      clientId: session.clientId, companyId: session.companyId,
      entryNo: _entryNo!, entryDate: _fmtDate(_entryDate),
    );
    for (final l in _lines) { deferRowDisposal(l); }
    _lines.clear();
    for (final sl in savedLines) {
      final product = sl['product'] as Map<String, dynamic>?;
      final uom     = sl['uom'] as Map<String, dynamic>?;
      final row = _PriceLineRow()
        ..productId = sl['product_id'] as String?
        ..productDisplay = product != null ? '[${product['product_code']}] ${product['product_name']}' : ''
        ..costCurrencyId = product?['cost_currency_id'] as String?
        ..uomId = sl['uom_id'] as String?
        ..uomLabel = uom?['description'] as String?
        ..uomConversionFactor = (sl['uom_conversion_factor'] as num? ?? 1).toDouble()
        ..barcode = sl['barcode'] as String?
        ..costPrice = (sl['cost_price'] as num? ?? 0).toDouble()
        ..belowCostReasonId = sl['below_cost_reason_id'] as String?
        ..isTaxInclusive = sl['is_tax_inclusive'] as bool? ?? false;
      row.sellingPriceCtrl.text = (sl['selling_price'] as num? ?? 0).toString();
      final margin = sl['margin_percent'] as num?;
      row.marginPercentCtrl.text = margin != null ? margin.toString() : '';
      row.remarksCtrl.text = sl['remarks'] as String? ?? '';
      _lines.add(row);
      if (row.productId != null) unawaited(_loadUomOptions(row, row.productId!, resetSelection: false));
    }

    if (mounted) setState(() { _loading = false; _dirty = false; });
  }

  void _addLine() {
    if (_locationId == null) {
      _showSnack('Select a Location first.', color: AppColors.negative);
      return;
    }
    setState(() { _lines.add(_PriceLineRow()); _dirty = true; });
  }

  // Deferred disposal — row.marginFocusNode may still be focused/attached
  // to a widget in the current frame; disposing it synchronously here was
  // a real crash risk (see DeferredRowDisposal).
  void _removeLine(_PriceLineRow row) {
    if (_busy || !_editable) return;
    setState(() { _lines.remove(row); _dirty = true; });
    deferRowDisposal(row);
  }

  bool _isDuplicatePair(String productId, String uomId, {_PriceLineRow? excluding}) =>
      _lines.any((l) => l != excluding && l.productId == productId && l.uomId == uomId);

  Future<void> _loadUomOptions(_PriceLineRow row, String productId, {bool resetSelection = true}) async {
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
            row.uomLabel = (base['uom'] as Map<String, dynamic>?)?['description'] as String?;
            row.uomConversionFactor = (base['conversion_factor'] as num? ?? 1).toDouble();
          } else {
            row.uomId = null;
            row.uomLabel = null;
            row.uomConversionFactor = 1;
          }
        }
      });
    } catch (e, st) {
      AppLogger.error('PriceMasterLoadUoms', e, st);
      if (mounted) {
        setState(() => row.uomLoading = false);
        _showSnack(ErrorPresenter.format(e, action: 'load pack sizes for "${row.productDisplay}"'), color: AppColors.negative);
      }
    }
  }

  Future<void> _onProductSelected(_PriceLineRow row, Map<String, dynamic> product) async {
    setState(() {
      _dirty = true;
      row.productId = product['id'] as String;
      row.productDisplay = '[${product['product_code']}] ${product['product_name']}';
      row.costCurrencyId = product['cost_currency_id'] as String?;
      row.uomOptions = [];
      row.uomId = null;
      row.uomLabel = null;
    });
    await _loadUomOptions(row, row.productId!);
    await _refreshLineCost(row);
  }

  void _onUomSelected(_PriceLineRow row, Map<String, dynamic> uomOption) {
    final uomId = uomOption['uom_id'] as String;
    if (row.productId != null && _isDuplicatePair(row.productId!, uomId, excluding: row)) {
      _showSnack('This product + UOM is already on another line in this batch.', color: AppColors.negative);
      return;
    }
    setState(() {
      _dirty = true;
      row.uomId = uomId;
      row.uomLabel = (uomOption['uom'] as Map<String, dynamic>?)?['description'] as String?;
      row.uomConversionFactor = (uomOption['conversion_factor'] as num? ?? 1).toDouble();
    });
  }

  void _onPriceTypeChanged(String type) {
    if (_lines.isNotEmpty) return; // segmented button is disabled by then anyway
    setState(() {
      _priceType = type;
      if (type == 'GENERIC') {
        _customerId = null;
        _customerDisplay = '';
      }
    });
  }

  String? _duplicatePairError(List<_PriceLineRow> validLines) {
    for (var i = 0; i < validLines.length; i++) {
      for (var j = i + 1; j < validLines.length; j++) {
        if (validLines[i].productId == validLines[j].productId && validLines[i].uomId == validLines[j].uomId) {
          return '${validLines[i].productDisplay} already has a price for this UOM on another line.';
        }
      }
    }
    return null;
  }

  String? _duplicateBarcodeError(List<_PriceLineRow> validLines) {
    final seen = <String>{};
    for (final l in validLines) {
      final bc = l.barcode;
      if (bc == null || bc.isEmpty) continue;
      if (!seen.add(bc)) return 'Barcode "$bc" is scanned onto more than one line in this batch.';
    }
    return null;
  }

  String? _belowCostReasonMissingError(List<_PriceLineRow> validLines) {
    for (final l in validLines) {
      if (l.isBelowCost && (l.belowCostReasonId == null || l.belowCostReasonId!.isEmpty)) {
        return '${l.productDisplay} is priced below cost — choose a reason.';
      }
    }
    return null;
  }

  // ── Currency / Rate / Cost Price (three-way rule) ───────────────────────

  Future<void> _onCurrencySelected(Map<String, dynamic> currency) async {
    setState(() {
      _priceCurrencyId   = currency['id'] as String;
      _priceCurrencyCode = currency['currency_id'] as String;
      _rateToBaseCtrl.text  = '1';
      _rateToLocalCtrl.text = '1';
    });
    await _fetchRates();
    // Currency is NOT locked once lines exist (unlike Location/Price Type) —
    // re-resolve every existing line's Cost Price against the new currency.
    for (final row in _lines) {
      if (row.productId != null) unawaited(_refreshLineCost(row));
    }
  }

  Future<void> _fetchRates() async {
    if (_priceCurrencyCode == null || _locationId == null) return;
    final session = ref.read(sessionProvider)!;
    if (_priceCurrencyCode != _baseCurrency && _baseCurrency.isNotEmpty) {
      final r = await _ds.getExchangeRate(
        companyId: session.companyId, locationId: _locationId!,
        fromCurrency: _priceCurrencyCode!, toCurrency: _baseCurrency, rateDate: _fmtDate(_entryDate));
      if (mounted && r != null) setState(() => _rateToBaseCtrl.text = r.toString());
    } else if (mounted) {
      setState(() => _rateToBaseCtrl.text = '1');
    }
    if (_localCurrency.isNotEmpty) {
      final r = await _ds.getExchangeRate(
        companyId: session.companyId, locationId: _locationId!,
        fromCurrency: _priceCurrencyCode!, toCurrency: _localCurrency, rateDate: _fmtDate(_entryDate));
      if (mounted && r != null) setState(() => _rateToLocalCtrl.text = r.toString());
    }
  }

  /// Three-way Cost Price rule (docs/screens/sales_price_master.md §4):
  /// 1. Currency == base            -> rim_product_location.cost_price
  /// 2. Currency == product's own cost_currency_id -> cost_price_specific
  /// 3. Anything else               -> cost_price / header's own rate_to_base
  /// (never a fresh fn_get_exchange_rate lookup for #3 — reuse the header's
  /// already-confirmed rate, same rule GRN's migration 057 fix established).
  Future<void> _refreshLineCost(_PriceLineRow row) async {
    if (row.productId == null || _locationId == null) return;
    final version = ++row.costVersion;
    setState(() => row.costLoading = true);
    final session = ref.read(sessionProvider)!;
    try {
      final pl = await _ds.getProductLocationCost(
        clientId: session.clientId, companyId: session.companyId,
        locationId: _locationId!, productId: row.productId!,
      );
      final costBase      = (pl?['cost_price'] as num? ?? 0).toDouble();
      final costSpecific  = (pl?['cost_price_specific'] as num?)?.toDouble();
      double resolvedCost;
      if (_priceCurrencyCode != null && _priceCurrencyCode == _baseCurrency) {
        resolvedCost = costBase;
      } else if (_priceCurrencyId != null && row.costCurrencyId != null &&
          _priceCurrencyId == row.costCurrencyId && costSpecific != null) {
        resolvedCost = costSpecific;
      } else {
        final rate = QuantityText.parse(_rateToBaseCtrl.text) ?? 1;
        resolvedCost = rate > 0 ? costBase / rate : costBase;
      }
      // A currency or rate change started a newer lookup; this one is stale.
      if (!mounted || version != row.costVersion || !_lines.contains(row)) return;
      setState(() {
        row.costPrice = resolvedCost;
        row.costLoading = false;
      });
      _onSellingPriceChanged(row); // recompute margin against the new cost
    } catch (e, st) {
      AppLogger.error('PriceMasterRefreshCost', e, st);
      if (mounted && version == row.costVersion) {
        setState(() => row.costLoading = false);
        _showSnack(ErrorPresenter.format(e, action: 'load cost for "${row.productDisplay}"'), color: AppColors.negative);
      }
    }
  }

  // ── Margin % <-> Selling Price, markup-on-cost ───────────────────────────

  void _onSellingPriceChanged(_PriceLineRow row) {
    if (row.syncing) return;
    row.syncing = true;
    if (row.costPrice > 0) {
      final margin = (row.sellingPrice - row.costPrice) / row.costPrice * 100;
      final marginStr = margin.toStringAsFixed(2);
      if (row.marginPercentCtrl.text != marginStr) row.marginPercentCtrl.text = marginStr;
    }
    row.syncing = false;
    setState(() => _dirty = true); // refresh below-cost-reason visibility
  }

  void _onMarginChanged(_PriceLineRow row) {
    if (row.syncing || row.costPrice <= 0) return;
    row.syncing = true;
    final margin = double.tryParse(row.marginPercentCtrl.text) ?? 0;
    final selling = row.costPrice * (1 + margin / 100);
    final sellingStr = selling.toStringAsFixed(4);
    if (row.sellingPriceCtrl.text != sellingStr) row.sellingPriceCtrl.text = sellingStr;
    row.syncing = false;
    setState(() {});
  }

  // ── Barcode / Part Number header scan ────────────────────────────────────

  Future<void> _onHeaderScanSubmitted(String raw) async {
    final code = raw.trim();
    if (code.isEmpty) return;
    final session = ref.read(sessionProvider)!;
    Map<String, dynamic>? match;
    try {
      match = await _ds.getProductByCode(
        clientId: session.clientId, companyId: session.companyId,
        code: code, tryPartNumber: session.enablePartNumber,
      );
    } catch (e, st) {
      AppLogger.error('PriceMasterScanLookup', e, st);
      if (mounted) _showSnack(ErrorPresenter.format(e, action: 'look up this code'), color: AppColors.negative);
      return;
    }
    if (!mounted) return;
    if (match == null) { _showSnack('No product found for "$code".', color: AppColors.negative); _scanCtrl.clear(); return; }
    final matchedProduct = match;

    final productId    = matchedProduct['id'] as String;
    final matchedUomId = matchedProduct['matched_uom_id'] as String? ?? matchedProduct['base_uom_id'] as String?;
    final existing = _lines.where((l) => l.productId == productId && l.uomId == matchedUomId).toList();
    if (existing.isNotEmpty) {
      // Already priced in this batch — jump straight to its Margin % field
      // rather than creating a duplicate line (also how a duplicate-scan is
      // naturally handled — no separate logic needed).
      _scanCtrl.clear();
      FocusScope.of(context).requestFocus(existing.first.marginFocusNode);
      return;
    }

    if (_locationId == null) {
      _showSnack('Select a Location first.', color: AppColors.negative);
      return;
    }

    final row = _PriceLineRow()
      ..productId = productId
      ..productDisplay = '[${matchedProduct['product_code']}] ${matchedProduct['product_name']}'
      ..costCurrencyId = matchedProduct['cost_currency_id'] as String?
      ..barcode = code;
    setState(() => _lines.add(row));

    final matchedConversionFactor = matchedProduct['matched_uom_conversion_factor'] as num?;
    await _loadUomOptions(row, productId, resetSelection: matchedUomId == null);
    if (matchedUomId != null) {
      setState(() {
        row.uomId = matchedUomId;
        row.uomLabel = matchedProduct['matched_uom_label'] as String? ?? row.uomLabel;
        row.uomConversionFactor = (matchedConversionFactor ?? 1).toDouble();
      });
    }
    await _refreshLineCost(row);
    _scanCtrl.clear();
  }

  // ── Save / Approve ───────────────────────────────────────────────────────

  /// The first price that is not a usable number, or null.
  String? _numberProblem(List<_PriceLineRow> lines) {
    final bad = QuantityText.problem([
      ('Rate to base', 'this batch', _rateToBaseCtrl.text),
      ('Rate to local', 'this batch', _rateToLocalCtrl.text),
      for (final l in lines) ('Selling price', l.productDisplay, l.sellingPriceCtrl.text),
    ]);
    if (bad != null) return bad;
    if ((QuantityText.parse(_rateToBaseCtrl.text) ?? 0) <= 0 || (QuantityText.parse(_rateToLocalCtrl.text) ?? 0) <= 0) {
      return 'Exchange rates must be more than zero.';
    }
    for (final l in lines) {
      // Margin may be negative (a price below cost), so only its form is checked.
      final m = l.marginPercentCtrl.text.trim();
      if (m.isNotEmpty && double.tryParse(m) == null) {
        return 'Margin % for ${l.productDisplay} is "$m", which is not a number.';
      }
      if (l.sellingPrice <= 0) return 'Enter a selling price for ${l.productDisplay}.';
    }
    return null;
  }

  Future<bool> _saveDraft() async {
    if (_busy || !_editable) return false;
    if (_locationId == null) {
      _showSnack('Select a Location.', color: AppColors.negative);
      return false;
    }
    if (_priceCurrencyId == null) {
      _showSnack('Select a Currency.', color: AppColors.negative);
      return false;
    }
    if (_priceType == 'CUSTOMER' && _customerId == null) {
      _showSnack('Select a customer, or switch to Generic.', color: AppColors.negative);
      return false;
    }
    final validLines = _lines.where((l) => l.productId != null && l.uomId != null).toList();
    if (validLines.isEmpty) {
      _showSnack('Add at least one line with a product and UOM.', color: AppColors.negative);
      return false;
    }
    final dupError = _duplicatePairError(validLines);
    if (dupError != null) {
      _showSnack(dupError, color: AppColors.negative);
      return false;
    }
    final dupBarcodeError = _duplicateBarcodeError(validLines);
    if (dupBarcodeError != null) {
      _showSnack(dupBarcodeError, color: AppColors.negative);
      return false;
    }
    final numberError = _numberProblem(validLines);
    if (numberError != null) {
      _showSnack(numberError, color: AppColors.negative);
      return false;
    }
    final belowCostError = _belowCostReasonMissingError(validLines);
    if (belowCostError != null) {
      _showSnack(belowCostError, color: AppColors.negative);
      return false;
    }

    setState(() { _saving = true; _actionError = null; });
    final session = ref.read(sessionProvider)!;
    try {
      final header = {
        'client_id':         session.clientId,
        'company_id':        session.companyId,
        'entry_no':          _entryNo,
        'entry_date':        _fmtDate(_entryDate),
        'location_id':       _locationId,
        'price_type':        _priceType,
        'customer_id':       _priceType == 'CUSTOMER' ? _customerId : null,
        'effective_date':    _fmtDate(_effectiveDate),
        'price_currency_id': _priceCurrencyId,
        'rate_to_base':      QuantityText.parse(_rateToBaseCtrl.text) ?? 1,
        'rate_to_local':     QuantityText.parse(_rateToLocalCtrl.text) ?? 1,
        'remarks':           _remarksCtrl.text.trim(),
      };
      final lines = validLines.asMap().entries.map((e) => {
        'serial_no':             e.key + 1,
        'product_id':            e.value.productId,
        'uom_id':                e.value.uomId,
        'uom_conversion_factor': e.value.uomConversionFactor,
        'barcode':               e.value.barcode,
        'cost_price':            e.value.costPrice,
        'margin_percent':        double.tryParse(e.value.marginPercentCtrl.text),
        'selling_price':         e.value.sellingPrice,
        'below_cost_reason_id':  e.value.belowCostReasonId,
        'is_tax_inclusive':      e.value.isTaxInclusive,
        'remarks':               e.value.remarksCtrl.text.trim(),
      }).toList();

      if (session.offlineMode) {
        // queueDraft re-uses the pending entry when a LOCAL draft is saved
        // again; enqueue() queued another copy on every offline save.
        final repository = _ds;
        final localId = await ref.read(syncEngineProvider).queueDraft(
          documentType: 'PRICE_MASTER',
          numberField:  'entry_no',
          endpoint:     '/rpc/fn_save_price_master_batch',
          payload:      {'p_header': header, 'p_lines': lines, 'p_user_id': session.userId},
          cache: (id) => repository.cacheBatchLocally(effectiveEntryNo: id, header: header, lines: lines),
        );
        if (mounted) {
          setState(() { _entryNo = localId; _saving = false; _dirty = false; });
          _showSnack('Saved offline — will sync when online.', color: AppColors.secondary);
          return true;
        }
      } else {
        final entryNo = await _ds.save(header: header, lines: lines, userId: session.userId);
        unawaited(_ds.cacheBatchLocally(effectiveEntryNo: entryNo, header: header, lines: lines));
        if (mounted) {
          setState(() { _entryNo = entryNo; _saving = false; _dirty = false; });
          _showSnack('Price Master batch $entryNo saved.', color: AppColors.positive);
        }
      }
      return true;
    } catch (e, st) {
      AppLogger.error('PriceMasterSave', e, st);
      if (mounted) setState(() { _saving = false; _actionError = ErrorPresenter.format(e, action: 'save this batch'); });
      return false;
    }
  }

  Future<void> _approve() async {
    if (_busy || _entryNo == null || !canApprove || _status != 'DRAFT') return;
    if (ref.read(sessionProvider)?.offlineMode ?? false) return;

    // Plain if/else: the dialog's context is never used after an await.
    final bool? confirmed;
    if (Responsive.isMobile(context)) {
      confirmed = await _confirmApproval();
    } else {
      confirmed = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('Approve Price Master Batch'),
          content: const Text('Once approved, these prices become eligible for use once their Effective Date '
              'arrives, and this batch can no longer be edited. Continue?'),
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

    // Approval posts the SAVED batch, so what is on screen is saved first —
    // approving used to send the older server copy when prices were edited.
    // A user who may approve but not edit approves the saved batch.
    if (_editable && !await _saveDraft()) return;
    if (!mounted) return;

    final session = ref.read(sessionProvider)!;
    setState(() { _approving = true; _actionError = null; });
    try {
      await _ds.approve(
        clientId: session.clientId, companyId: session.companyId,
        entryNo: _entryNo!, entryDate: _fmtDate(_entryDate), approvedBy: session.userId,
      );
      if (mounted) {
        setState(() { _status = 'APPROVED'; _approving = false; });
        _showSnack('Price Master batch $_entryNo approved.', color: AppColors.positive);
        await _loadExisting(_entryNo!, _fmtDate(_entryDate));
      }
    } catch (e, st) {
      AppLogger.error('PriceMasterApprove', e, st);
      if (mounted) setState(() { _actionError = ErrorPresenter.format(e, action: 'approve this batch'); });
    } finally {
      if (mounted && _approving) setState(() => _approving = false);
    }
  }

  // ── Print ─────────────────────────────────────────────────────────────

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
    final match = _users.firstWhere((u) => u['id'] == userId, orElse: () => const {});
    return match['full_name'] as String?;
  }

  Map<String, dynamic> _buildPrintDocument(Map<String, dynamic> company) => {
    'company': company,
    'header': {
      'entry_no':         _entryNo ?? '',
      'entry_date':       _displayDate(_entryDate),
      'effective_date':   _displayDate(_effectiveDate),
      'status':           _status,
      'location_name':    _locationLabel(_locationId),
      'price_type_label': _priceType == 'GENERIC' ? 'Generic' : 'Customer-Specific',
      'customer_name':    _priceType == 'CUSTOMER' ? _customerDisplay : '',
      'currency_code':    _priceCurrencyCode ?? '',
      'remarks':          _remarksCtrl.text,
    },
    'lines': _lines.map((l) => {
      'product_name':   l.productDisplay.contains('] ') ? l.productDisplay.split('] ').last : l.productDisplay,
      'uom_label':      l.uomLabel ?? '',
      'cost_price':     l.costPrice,
      'margin_percent': double.tryParse(l.marginPercentCtrl.text) ?? 0,
      'selling_price':  l.sellingPrice,
    }).toList(),
    'signatures': {
      'prepared_by':   _preparedByName,
      'authorised_by': _authorisedByName,
    },
  };

  Future<void> _printBatch() async {
    if (_entryNo == null) return;
    setState(() => _printing = true);
    try {
      final company  = await ref.read(companyDetailsProvider.future) ?? <String, dynamic>{};
      final template = await ref.read(printTemplateProvider('PRICE_MASTER').future);
      final document = _buildPrintDocument(company);
      final session = ref.read(sessionProvider);
      await PrintEngine.printDocument(
        template: template,
        document: document,
        filename: '$_entryNo.pdf',
        printedByName: session?.fullName,
        printedOn: DateTime.now(),
      );
    } catch (e, st) {
      AppLogger.error('PriceMasterPrint', e, st);
      if (mounted) _showSnack(ErrorPresenter.format(e, action: 'print this batch'), color: AppColors.negative);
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
      onPressed: _printing || _busy ? null : _printBatch,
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

  // Effective Date deliberately has no firstDate/lastDate bound — scheduling
  // a future price list is the entire point of this screen; a backdated
  // correction is likewise allowed since nothing here posts to the books.
  Future<void> _pickDate(DateTime? current, ValueChanged<DateTime> onPicked, {bool bounded = true}) async {
    final d = await showDatePicker(
      context: context, initialDate: current ?? DateTime.now(),
      firstDate: bounded ? DateTime(2020) : DateTime(1900),
      lastDate:  bounded ? DateTime(2100) : DateTime(2200),
    );
    if (d != null) onPicked(d);
  }

  @override
  Widget build(BuildContext context) {
    // Title/status badge/Print now live in the shared TopBar via
    // ScreenHeaderMixin — see CLAUDE.md's "Screen header" pattern. The
    // Save/Approve action buttons deliberately stay here as their own body
    // row (both can be visible at once, and the AppBar's actions row has
    // no reflow mechanism).
    refreshScreenHeader();
    final session   = ref.watch(sessionProvider);
    final isOffline = session?.offlineMode ?? false;
    final isMobile  = Responsive.isMobile(context);
    final showBarcode = session?.enableBarcode ?? false;
    final showPartNo  = session?.enablePartNumber ?? false;
    final showScan    = showBarcode || showPartNo;

    final canSave     = _status == 'DRAFT' && (_isNew ? canAdd : canEdit);
    final showApprove = !isOffline && _status == 'DRAFT' && canApprove && !_isNew;
    final locked      = _status != 'DRAFT' || !canSave;

    // AppShell already owns the mobile offline banner.
    if (isMobile) {
      return _PricePhone(page: this, edit: !locked, save: canSave, approve: showApprove, scan: showBarcode);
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
                    _buildHeaderCard(locked, isMobile, showScan),
                    const SizedBox(height: 16),
                    _buildLinesCard(locked, isMobile),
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

  Widget _buildHeaderCard(bool locked, bool isMobile, bool showScan) {
    final isCompact = ref.watch(isCompactDensityProvider);
    const bare  = SakalFieldCard.bareDecoration;
    final style = SakalFieldCard.valueTextStyle(isCompact);
    final priceTypeLocked = locked || _lines.isNotEmpty;
    final locationLocked  = locked || _lines.isNotEmpty;
    final showRate = _priceCurrencyCode != null && _priceCurrencyCode != _baseCurrency;

    final entryNoField = SakalFieldCard.readOnly(label: 'Entry No', value: _entryNo ?? '(auto on save)');
    final entryDateField = SakalFieldCard(
      label: 'Entry Date', required: true, editable: !locked,
      child: InkWell(
        onTap: locked ? null : () => _pickDate(_entryDate, (d) {
          setState(() => _entryDate = d);
          unawaited(_fetchRates());
        }),
        child: Row(children: [
          Expanded(child: Text(_displayDate(_entryDate), style: style)),
          Icon(Icons.calendar_today_outlined, size: 15, color: locked ? AppColors.textDisabled : AppColors.primary),
        ]),
      ),
    );
    final effDateField = SakalFieldCard(
      label: 'Effective Date', required: true, editable: !locked,
      child: InkWell(
        onTap: locked ? null : () => _pickDate(_effectiveDate, (d) => setState(() => _effectiveDate = d), bounded: false),
        child: Row(children: [
          Expanded(child: Text(_displayDate(_effectiveDate), style: style)),
          Icon(Icons.event_outlined, size: 15, color: locked ? AppColors.textDisabled : AppColors.primary),
        ]),
      ),
    );

    final locationField = SakalFieldCard(
      label: 'Location', required: true, editable: !locationLocked,
      child: DropdownButtonFormField<String>(
        decoration: bare, isExpanded: true, isDense: true, itemHeight: null, style: style,
        initialValue: _locationId,
        items: _locations.map((l) => DropdownMenuItem(value: l['id'] as String,
            child: Text(l['location_name'] as String, overflow: TextOverflow.ellipsis, style: style))).toList(),
        onChanged: locationLocked ? null : (v) {
          setState(() => _locationId = v);
          unawaited(_fetchRates());
        },
      ),
    );
    final currencyField = SakalFieldCard(
      label: 'Currency', required: true, editable: !locked,
      child: DropdownButtonFormField<String>(
        decoration: bare, isExpanded: true, isDense: true, itemHeight: null, style: style,
        initialValue: _priceCurrencyId,
        items: _currencies.map((c) => DropdownMenuItem(value: c['id'] as String,
            child: Text(c['currency_id'] as String, style: style))).toList(),
        onChanged: locked ? null : (v) {
          final c = _currencies.firstWhere((e) => e['id'] == v);
          unawaited(_onCurrencySelected(c));
        },
      ),
    );
    final rateField = SakalFieldCard(
      label: 'Rate to Base ($_baseCurrency)', editable: !locked && showRate,
      child: TextFormField(
        controller: _rateToBaseCtrl, enabled: !locked && showRate,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: bare, style: style,
        onChanged: (_) {
          setState(() {});
          for (final row in _lines) {
            if (row.productId != null) unawaited(_refreshLineCost(row));
          }
        },
      ),
    );

    final customerField = SakalFieldCard(
      label: 'Customer', required: true, editable: !locked,
      child: SakalAutocomplete<Map<String, dynamic>>(
        initialValue: TextEditingValue(text: _customerDisplay),
        displayStringForOption: (a) => '[${a['account_code']}] ${a['account_name']}',
        optionsBuilder: (v) async {
          if (locked) return const [];
          final accounts = await ref.read(accountsProvider.future);
          // posting_allowed=false rows are the Customer group/parent node
          // itself (Chart of Accounts hierarchy), not a real customer to
          // price for -- same fix as Sales Order/Quotation/Invoice.
          final customers = accounts.where((a) => a['account_nature'] == 'Customer' && a['posting_allowed'] == true);
          final q = v.text.toLowerCase().trim();
          if (q.isEmpty) return customers;
          return customers.where((a) =>
              (a['account_code'] as String).toLowerCase().contains(q) ||
              (a['account_name'] as String).toLowerCase().contains(q));
        },
        onSelected: (a) => setState(() {
          _customerId = a['id'] as String;
          _customerDisplay = '[${a['account_code']}] ${a['account_name']}';
        }),
        enabled: !locked,
        decoration: bare,
        style: style,
      ),
    );

    final scanField = SakalFieldCard(
      label: 'Scan Barcode / Part Number', editable: !locked,
      child: TextFormField(
        controller: _scanCtrl, focusNode: _scanFocusNode, enabled: !locked,
        decoration: bare.copyWith(prefixIcon: const Icon(Icons.qr_code_scanner, size: 18)),
        style: style,
        onFieldSubmitted: _scan.handleFieldSubmitted,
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
          SakalFieldRow(isMobile: isMobile, children: [entryNoField, entryDateField, effDateField]),
          const SizedBox(height: 12),
          SakalFieldRow(isMobile: isMobile, children: [locationField, currencyField, rateField]),
          if (locationLocked && !locked)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text('Location is locked once a line has been added — remove all lines to change it.',
                  style: TextStyle(fontSize: 11, color: AppColors.textSecondary)),
            ),
          const SizedBox(height: 12),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'GENERIC', label: Text('Generic'), icon: Icon(Icons.public, size: 16)),
              ButtonSegment(value: 'CUSTOMER', label: Text('Customer-Specific'), icon: Icon(Icons.person_outline, size: 16)),
            ],
            selected: {_priceType},
            onSelectionChanged: priceTypeLocked ? null : (s) => _onPriceTypeChanged(s.first),
            style: const ButtonStyle(visualDensity: VisualDensity.compact),
          ),
          if (priceTypeLocked && !locked)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text('Price Type is locked once a line has been added — remove all lines to change it.',
                  style: TextStyle(fontSize: 11, color: AppColors.textSecondary)),
            ),
          if (_priceType == 'CUSTOMER') ...[
            const SizedBox(height: 12),
            isMobile ? customerField : SizedBox(width: 400, child: customerField),
          ],
          if (showScan) ...[
            const SizedBox(height: 12),
            isMobile ? scanField : SizedBox(width: 320, child: scanField),
          ],
          const SizedBox(height: 12),
          SizedBox(width: double.infinity, child: remarksField),
        ]),
      ),
    );
  }

  // Header row for the desktop line-items table — same SizedBox widths as
  // the per-line desktop Row below, so the dark SakalTableHeaderBar lines
  // up column-for-column with the data underneath.
  Widget _buildLinesHeader(bool showBelowCostReason) {
    return SakalTableHeaderBar(cells: [
      SizedBox(width: 220, child: SakalTableHeaderBar.label('Product')),
      const SizedBox(width: 8),
      SizedBox(width: 140, child: SakalTableHeaderBar.label('UOM')),
      const SizedBox(width: 8),
      SizedBox(width: 100, child: SakalTableHeaderBar.label('Cost Price')),
      const SizedBox(width: 8),
      SizedBox(width: 90, child: SakalTableHeaderBar.label('Margin %')),
      const SizedBox(width: 8),
      SizedBox(width: 110, child: SakalTableHeaderBar.label('Selling Price')),
      if (showBelowCostReason) ...[const SizedBox(width: 8), SizedBox(width: 180, child: SakalTableHeaderBar.label('Below-Cost Reason'))],
      const SizedBox(width: 8),
      SizedBox(width: 150, child: SakalTableHeaderBar.label('Incl. Tax')),
      const SizedBox(width: 40), // reserves the delete-icon column's width
    ]);
  }

  Widget _buildLinesCard(bool locked, bool isMobile) {
    final isCompact = ref.watch(isCompactDensityProvider);
    const bare  = SakalFieldCard.bareDecoration;
    final style = SakalFieldCard.valueTextStyle(isCompact);
    // Whether ANY line currently requires a below-cost reason — computed
    // once so the header (fixed columns) and every row stay column-aligned
    // instead of drifting per-line.
    final showBelowCostReason = _lines.any((r) => r.isBelowCost);
    // Computed once, then embedded either as a plain vertical spread
    // (mobile) or wrapped in SakalScrollableTable (desktop) below — a
    // desktop table this wide can exceed real desktop widths, not just
    // narrow test viewports, and a Row/Column can't reflow its own
    // columns onto multiple lines and stay a valid table, so horizontal
    // scroll is the fix here (see CLAUDE.md's "Line-items grid" pattern).
    final lineWidgets = _lines.asMap().entries.map((entry) {
              final row = entry.value;

              final productField = SakalFieldCard(
                label: 'Product', required: true, editable: !locked,
                showLabel: isMobile,
                child: SakalAutocomplete<Map<String, dynamic>>(
                  key: ValueKey('${row.hashCode}-${row.productDisplay}'),
                  initialValue: TextEditingValue(text: row.productDisplay),
                  displayStringForOption: (p) => '[${p['product_code']}] ${p['product_name']}',
                  optionsBuilder: (v) {
                    if (locked) return const [];
                    final q = v.text.toLowerCase().trim();
                    if (q.isEmpty) return _products;
                    return _products.where((p) => productMatchesBarcodeQuery(p, q));
                  },
                  onSelected: (p) => _onProductSelected(row, p),
                  enabled: !locked,
                  decoration: bare,
                  style: style,
                ),
              );
              final uomField = SakalFieldCard(
                label: 'UOM', required: true, editable: !locked && row.productId != null,
                showLabel: isMobile,
                child: row.uomLoading
                    ? const Center(child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)))
                    : DropdownButtonFormField<String>(
                        decoration: bare, isExpanded: true, isDense: true, itemHeight: null, style: style,
                        initialValue: row.uomId,
                        items: row.uomOptions.map((u) => DropdownMenuItem(
                            value: u['uom_id'] as String,
                            child: Text((u['uom'] as Map<String, dynamic>?)?['description'] as String? ?? '',
                                overflow: TextOverflow.ellipsis, style: style))).toList(),
                        onChanged: (locked || row.productId == null) ? null : (v) {
                          final opt = row.uomOptions.firstWhere((u) => u['uom_id'] == v);
                          _onUomSelected(row, opt);
                        },
                      ),
              );
              final costPriceField = row.costLoading
                  ? SakalFieldCard(label: 'Cost Price', showLabel: isMobile, child: const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)))
                  : SakalFieldCard.readOnly(label: 'Cost Price', value: row.costPrice.toStringAsFixed(2), numeric: true, showLabel: isMobile);
              final marginField = SakalFieldCard(
                label: 'Margin %', editable: !locked && row.costPrice > 0,
                showLabel: isMobile,
                child: TextFormField(
                  controller: row.marginPercentCtrl, enabled: !locked && row.costPrice > 0,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                  decoration: bare, focusNode: row.marginFocusNode, style: style,
                  onChanged: locked ? null : (_) => _onMarginChanged(row),
                ),
              );
              final sellingPriceField = SakalFieldCard(
                label: 'Selling Price', required: true, editable: !locked,
                showLabel: isMobile,
                child: TextFormField(
                  controller: row.sellingPriceCtrl, enabled: !locked,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: bare, style: style,
                  onChanged: locked ? null : (_) => _onSellingPriceChanged(row),
                ),
              );
              final belowCostReasonField = SakalFieldCard(
                label: 'Below-Cost Reason', required: true, editable: !locked,
                showLabel: isMobile,
                child: DropdownButtonFormField<String>(
                  decoration: bare, isExpanded: true, isDense: true, itemHeight: null, style: style,
                  initialValue: row.belowCostReasonId,
                  items: _belowCostReasons.map((r) => DropdownMenuItem(value: r['id'] as String,
                      child: Text(r['description'] as String, overflow: TextOverflow.ellipsis, style: style))).toList(),
                  onChanged: locked ? null : (v) => setState(() => row.belowCostReasonId = v),
                ),
              );
              final taxInclusiveField = Row(mainAxisSize: MainAxisSize.min, children: [
                // A fixed-size SizedBox forces the Checkbox into a tight
                // 24x24 layout box regardless of platform/theme tap-target
                // defaults — visualDensity/materialTapTargetSize alone
                // still left enough slack to overflow the column at some
                // font scales (real bug caught live 2026-08-07).
                SizedBox(
                  width: 24, height: 24,
                  child: Checkbox(
                    value: row.isTaxInclusive,
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    onChanged: locked ? null : (v) => setState(() => row.isTaxInclusive = v ?? false),
                  ),
                ),
                const SizedBox(width: 4),
                const Text('Incl. Tax', style: TextStyle(fontSize: 12)),
              ]);
              final scannedTag = (row.barcode != null && row.barcode!.isNotEmpty)
                  ? Row(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.qr_code, size: 14, color: AppColors.textSecondary),
                      const SizedBox(width: 4),
                      Text('Scanned: ${row.barcode}', style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
                    ])
                  : null;

              // Desktop — a continuous row under _buildLinesHeader's dark
              // bar, same left-to-right column order/widths as that header.
              return Container(
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.border))),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    SizedBox(width: 220, child: productField),
                    const SizedBox(width: 8),
                    SizedBox(width: 140, child: uomField),
                    const SizedBox(width: 8),
                    SizedBox(width: 100, child: costPriceField),
                    const SizedBox(width: 8),
                    SizedBox(width: 90, child: marginField),
                    const SizedBox(width: 8),
                    SizedBox(width: 110, child: sellingPriceField),
                    if (showBelowCostReason) ...[
                      const SizedBox(width: 8),
                      SizedBox(width: 180, child: row.isBelowCost ? belowCostReasonField : const SizedBox.shrink()),
                    ],
                    const SizedBox(width: 8),
                    SizedBox(width: 150, child: taxInclusiveField),
                    SizedBox(
                      width: 40,
                      child: locked ? null : IconButton(icon: const Icon(Icons.close, size: 18), onPressed: () => _removeLine(row), tooltip: 'Remove line'),
                    ),
                  ]),
                  if (scannedTag != null) Padding(padding: const EdgeInsets.only(top: 6), child: scannedTag),
                ]),
              );
            }).toList();
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: const BorderSide(color: AppColors.border)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Expanded(child: Text('Lines', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textPrimary))),
            if (!locked) TextButton.icon(onPressed: _addLine, icon: const Icon(Icons.add, size: 16), label: const Text('Add Line')),
          ]),
          const SizedBox(height: 8),
          if (_lines.isEmpty)
            const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('No lines yet — add a product or scan a barcode.',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary)))
          else
            SakalScrollableTable(
              header: _buildLinesHeader(showBelowCostReason),
              rows: lineWidgets,
            ),
        ]),
      ),
    );
  }
}
