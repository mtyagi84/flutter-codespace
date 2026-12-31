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
import '../../../../core/widgets/sakal_autocomplete.dart';
import '../../../../core/widgets/sakal_field_card.dart';
import '../../../../core/widgets/sakal_field_row.dart';
import '../../../../core/widgets/sakal_header_action_button.dart';
import '../../../../core/widgets/sakal_table_header_bar.dart';
import '../../domain/repositories/purchase_invoice_repository.dart';
import '../providers/purchase_invoice_providers.dart';

part 'purchase_invoice_phone.dart';

class PurchaseInvoiceEntryScreen extends ConsumerStatefulWidget {
  final String? editInvoiceNo;
  final String? editInvoiceDate;
  const PurchaseInvoiceEntryScreen({super.key, this.editInvoiceNo, this.editInvoiceDate});

  @override
  ConsumerState<PurchaseInvoiceEntryScreen> createState() => _PurchaseInvoiceEntryScreenState();
}

class _PurchaseInvoiceEntryScreenState extends ConsumerState<PurchaseInvoiceEntryScreen>
    with ScreenPermissionMixin<PurchaseInvoiceEntryScreen>, ScreenHeaderMixin<PurchaseInvoiceEntryScreen> {
  // Entry screen is not itself a menu item — Menu -> List -> Entry pattern.
  @override String get screenName => RouteNames.purchaseInvoices;

  @override
  ScreenHeaderInfo buildScreenHeader() {
    final isOffline = ref.read(sessionProvider)?.offlineMode ?? false;
    final canSaveNow    = !isOffline && _status == 'DRAFT' && (_isNew ? canAdd : canEdit);
    final canApproveNow = !isOffline && _status == 'DRAFT' && canApprove && !_isNew;
    final showDesktopActions = !Responsive.isMobile(context);
    if (!showDesktopActions) {
      return ScreenHeaderInfo(
        title: _invoiceNo ?? 'New purchase bill',
        subtitle: _status == 'DRAFT' ? 'Purchase bill · Draft' : 'Purchase bill',
        badgeText: _status == 'APPROVED' ? 'Approved' : null,
        badgeColor: _status == 'APPROVED' ? AppColors.positive : null,
        mobileBackgroundColor: pine,
        actions: const [],
      );
    }
    return ScreenHeaderInfo(
      title: _invoiceNo != null ? 'Purchase Bill · $_invoiceNo' : 'New Purchase Bill',
      subtitle: _status != 'APPROVED' ? (_invoiceNo != null ? 'Draft' : 'Unsaved draft') : null,
      badgeText: _status == 'APPROVED' ? _status : null,
      badgeColor: _status == 'APPROVED' ? AppColors.positive : null,
      actions: showDesktopActions
          ? [
              if (canSaveNow) SakalHeaderActionButton(label: 'Save Draft', icon: Icons.save_outlined, kind: SakalActionKind.save, loading: _saving, onPressed: _busy ? null : () => _saveDraft()),
              if (canApproveNow) SakalHeaderActionButton(label: 'Approve', icon: Icons.check_circle_outline, kind: SakalActionKind.approve, loading: _approving, onPressed: _busy ? null : _approveInvoice),
              if (_invoiceNo != null) SakalHeaderActionButton(label: 'Print', icon: Icons.print_outlined, kind: SakalActionKind.neutral, loading: _printing, onPressed: _printing ? null : _printInvoice),
            ]
          : const [],
    );
  }

  @override
  void refreshScreenHeader() {
    if (mounted && ModalRoute.of(context)?.isCurrent != false) super.refreshScreenHeader();
  }

  PurchaseInvoiceRepository get _ds => ref.read(purchaseInvoiceRepositoryProvider);

  // ── Header state ─────────────────────────────────────────────────────────
  String?  _invoiceNo;
  DateTime _invoiceDate = DateTime.now();
  String   _status      = 'DRAFT';
  String?  _locationId;

  String?  _supplierId;
  String?  _supplierDisplay;
  final _supplierInvoiceNoCtrl = TextEditingController();
  DateTime? _supplierInvoiceDate;

  String?  _invoiceCurrencyId;
  String?  _invoiceCurrencyCode;
  final _rateToBaseCtrl  = TextEditingController(text: '1');
  final _rateToLocalCtrl = TextEditingController(text: '1');
  double   get _rateToBase  => QuantityText.parse(_rateToBaseCtrl.text) ?? 1;
  double   get _rateToLocal => QuantityText.parse(_rateToLocalCtrl.text) ?? 1;

  final _taxableAmountCtrl = TextEditingController(text: '0');
  final _taxAmountCtrl     = TextEditingController(text: '0');
  double get _taxableAmount => QuantityText.value(_taxableAmountCtrl.text);
  double get _taxAmount     => QuantityText.value(_taxAmountCtrl.text);
  final _remarksCtrl = TextEditingController();

  // ── GRN picker ────────────────────────────────────────────────────────────
  List<Map<String, dynamic>> _suppliers    = [];
  List<Map<String, dynamic>> _pendingGrns  = [];
  List<Map<String, dynamic>> _users        = [];
  // Resolved once in _init (against _users, already loaded before it) —
  // print's "Prepared By"/"Authorised Signatory" data supply.
  String? _preparedByName;
  String? _authorisedByName;
  final Set<String> _selectedGrnKeys = {};

  String _grnKey(Map<String, dynamic> g) => '${g['grn_no']}|${g['grn_date']}';

  bool    _loading = true;
  String? _error;
  String? _actionError;
  bool    _saving   = false;
  bool    _approving = false;
  bool    _loadingGrns = false;
  bool    _recomputing = false;

  // ── Posted Journal Entries (GRN entry screen's own pattern) ───────────────
  String? _postedVoucherNo;
  String? _postedVoucherDate;
  List<Map<String, dynamic>> _voucherLines = [];
  bool    _loadingVoucherLines = false;

  // ── Print ─────────────────────────────────────────────────────────────────
  bool _printing = false;

  bool get _isNew => _invoiceNo == null;

  // Phone state. _dirty: something changed since the last load or save.
  bool _dirty = false;
  bool _alertOpen = false;
  int  _loadVersion = 0;
  int  _defaultsVersion = 0;
  void _updatePhone(VoidCallback update) => setState(update);
  bool get _busy => _saving || _approving || _loadingGrns || _recomputing;
  bool get _editable => !(ref.read(sessionProvider)?.offlineMode ?? false) &&
      _status == 'DRAFT' && (_isNew ? canAdd : canEdit);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  @override
  void dispose() {
    _supplierInvoiceNoCtrl.dispose();
    _rateToBaseCtrl.dispose();
    _rateToLocalCtrl.dispose();
    _taxableAmountCtrl.dispose();
    _taxAmountCtrl.dispose();
    _remarksCtrl.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    final version = ++_loadVersion;
    final session = ref.read(sessionProvider)!;
    setState(() { _loading = true; _error = null; });
    try {
      _locationId = session.locationId;
      _suppliers = await _ds.getSuppliersWithPendingGrns(
          clientId: session.clientId, companyId: session.companyId);
      _users = await _ds.getUsers(clientId: session.clientId, companyId: session.companyId);

      if (widget.editInvoiceNo != null) {
        final header = await _ds.getHeader(
          clientId: session.clientId, companyId: session.companyId,
          invoiceNo: widget.editInvoiceNo!, invoiceDate: widget.editInvoiceDate,
        );
        if (version != _loadVersion) return;
        if (header == null) {
          if (mounted) setState(() { _loading = false; _error = 'This purchase bill could not be found. It may have been removed.'; });
          return;
        }
        {
          _invoiceNo           = header.invoiceNo;
          _invoiceDate         = DateTime.parse(header.invoiceDate);
          _status              = header.status;
          _locationId          = header.locationId;
          _supplierId          = header.supplierId;
          _supplierDisplay     = header.supplierName != null ? '[${header.supplierCode}] ${header.supplierName}' : '';
          _supplierInvoiceNoCtrl.text = header.supplierInvoiceNo;
          _supplierInvoiceDate = DateTime.parse(header.supplierInvoiceDate);
          _invoiceCurrencyId   = header.invoiceCurrencyId;
          _invoiceCurrencyCode = header.invoiceCurrencyCode;
          _rateToBaseCtrl.text  = header.rateToBase.toString();
          _rateToLocalCtrl.text = header.rateToLocal.toString();
          _taxableAmountCtrl.text = header.taxableAmount.toString();
          _taxAmountCtrl.text     = header.taxAmount.toString();
          _remarksCtrl.text    = header.remarks ?? '';
          _postedVoucherNo     = header.postedVoucherNo;
          _postedVoucherDate   = header.postedVoucherDate;
          _preparedByName   = _resolveUserName(header.createdBy);
          _authorisedByName = _resolveUserName(header.approvedBy);

          if (_supplierId != null) {
            _pendingGrns = await _ds.getPendingGrnsForSupplier(
              clientId: session.clientId, companyId: session.companyId,
              supplierId: _supplierId!, excludeInvoiceNo: _invoiceNo,
            );
            _selectedGrnKeys
              ..clear()
              ..addAll(_pendingGrns
                .where((g) => g['billed_invoice_no'] == _invoiceNo)
                .map(_grnKey));
          }
        }
      }
      if (!mounted || version != _loadVersion) return;
      setState(() { _loading = false; _dirty = false; });
      if (_postedVoucherNo != null && _postedVoucherDate != null) {
        unawaited(_loadPostedVoucherLines());
      }
    } catch (e, st) {
      AppLogger.error('PurchaseInvoiceLoad', e, st);
      if (mounted && version == _loadVersion) {
        setState(() { _loading = false; _error = ErrorPresenter.format(e, action: 'load this purchase bill'); });
      }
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

  // ── Supplier selection ────────────────────────────────────────────────────

  Future<void> _onSupplierSelected(Map<String, dynamic> supplier) async {
    if (_busy || !_editable) return;
    _defaultsVersion++;
    setState(() {
      _dirty = true;
      _supplierId      = supplier['id'] as String;
      _supplierDisplay = '[${supplier['account_code']}] ${supplier['account_name']}';
      _selectedGrnKeys.clear();
      _invoiceCurrencyId   = null;
      _invoiceCurrencyCode = null;
      _pendingGrns = [];
      _loadingGrns = true;
    });
    final session = ref.read(sessionProvider)!;
    try {
      final rows = await _ds.getPendingGrnsForSupplier(
        clientId: session.clientId, companyId: session.companyId,
        supplierId: _supplierId!, excludeInvoiceNo: _invoiceNo,
      );
      if (mounted && _supplierId == supplier['id']) setState(() { _pendingGrns = rows; _loadingGrns = false; });
    } catch (e, st) {
      AppLogger.error('PurchaseInvoiceLoadPendingGrns', e, st);
      if (mounted) { setState(() => _loadingGrns = false); _showSnack(ErrorPresenter.format(e, action: 'load pending GRNs'), color: AppColors.negative); }
    }
  }

  // ── GRN checkbox toggle ───────────────────────────────────────────────────

  Future<void> _toggleGrn(Map<String, dynamic> grn, bool checked) async {
    if (_saving || _approving || _loadingGrns || !_editable) return;
    final key = _grnKey(grn);
    setState(() {
      _dirty = true;
      if (checked) {
        _selectedGrnKeys.add(key);
        // First GRN checked locks the bill's currency + defaults its rate —
        // same "inherit, don't re-fetch" precedent as GRN inheriting the PO's
        // own rate.
        if (_invoiceCurrencyId == null) {
          _invoiceCurrencyId   = grn['grn_currency_id'] as String?;
          final currency = grn['currency'] as Map<String, dynamic>?;
          _invoiceCurrencyCode = currency?['currency_id'] as String?;
          _rateToBaseCtrl.text  = (grn['rate_to_base']  as num? ?? 1).toString();
          _rateToLocalCtrl.text = (grn['rate_to_local'] as num? ?? 1).toString();
        }
      } else {
        _selectedGrnKeys.remove(key);
        if (_selectedGrnKeys.isEmpty) { _invoiceCurrencyId = null; _invoiceCurrencyCode = null; }
      }
    });
    await _recomputeDefaults();
  }

  List<Map<String, dynamic>> get _selectableGrns => _invoiceCurrencyId == null
      ? _pendingGrns
      : _pendingGrns.where((g) => g['grn_currency_id'] == _invoiceCurrencyId).toList();

  /// Refreshes the suggested taxable/tax amounts from the currently-checked
  /// GRNs — reads the exact same sums the backend will post, so the user
  /// just validates against the supplier's paper invoice and only edits on
  /// a genuine mismatch.
  Future<void> _recomputeDefaults() async {
    // Ticking GRNs quickly starts several lookups; only the last one counts.
    final version = ++_defaultsVersion;
    if (_selectedGrnKeys.isEmpty) {
      setState(() { _taxableAmountCtrl.text = '0'; _taxAmountCtrl.text = '0'; _recomputing = false; });
      return;
    }
    setState(() => _recomputing = true);
    final session = ref.read(sessionProvider)!;
    final refs = _pendingGrns.where((g) => _selectedGrnKeys.contains(_grnKey(g))).map((g) => {
      'grn_no':   g['grn_no'] as String,
      'grn_date': g['grn_date'] as String,
    }).toList();
    try {
      final defaults = await _ds.getGrnBillingDefaults(
        clientId: session.clientId, companyId: session.companyId, grnRefs: refs);
      if (mounted && version == _defaultsVersion) {
        setState(() {
          _taxableAmountCtrl.text = defaults['taxable_amount']!.toStringAsFixed(2);
          _taxAmountCtrl.text     = defaults['tax_amount']!.toStringAsFixed(2);
          _recomputing = false;
        });
      }
    } catch (e, st) {
      AppLogger.error('PurchaseInvoiceComputeTotals', e, st);
      if (mounted && version == _defaultsVersion) { setState(() => _recomputing = false); _showSnack(ErrorPresenter.format(e, action: 'compute totals'), color: AppColors.negative); }
    }
  }

  // ── Save / Approve ────────────────────────────────────────────────────────

  Future<bool> _saveDraft() async {
    if (_busy || !_editable) return false;
    if (_supplierId == null) { _showSnack('Select a supplier.', color: AppColors.negative); return false; }
    if (_selectedGrnKeys.isEmpty) { _showSnack('Select at least one GRN.', color: AppColors.negative); return false; }
    if (_supplierInvoiceNoCtrl.text.trim().isEmpty) { _showSnack('Enter the supplier\'s invoice number.', color: AppColors.negative); return false; }
    if (_supplierInvoiceDate == null) { _showSnack('Enter the supplier\'s invoice date.', color: AppColors.negative); return false; }
    final badNumber = QuantityText.problem([
      ('Rate to base', 'this bill', _rateToBaseCtrl.text),
      ('Rate to local', 'this bill', _rateToLocalCtrl.text),
      ('Taxable amount', 'this bill', _taxableAmountCtrl.text),
      ('VAT / tax amount', 'this bill', _taxAmountCtrl.text),
    ]);
    if (badNumber != null) { _showSnack(badNumber, color: AppColors.negative); return false; }
    if (_rateToBase <= 0 || _rateToLocal <= 0) {
      _showSnack('Exchange rates must be more than zero.', color: AppColors.negative);
      return false;
    }

    setState(() { _saving = true; _actionError = null; });
    final session = ref.read(sessionProvider)!;
    final refs = _pendingGrns.where((g) => _selectedGrnKeys.contains(_grnKey(g))).map((g) => {
      'grn_no':   g['grn_no'] as String,
      'grn_date': g['grn_date'] as String,
    }).toList();
    try {
      final invoiceNo = await _ds.save(
        header: {
          'client_id':             session.clientId,
          'company_id':            session.companyId,
          'location_id':           _locationId,
          'invoice_no':            _invoiceNo,
          'invoice_date':          _fmtDate(_invoiceDate),
          'supplier_id':           _supplierId,
          'supplier_invoice_no':   _supplierInvoiceNoCtrl.text.trim(),
          'supplier_invoice_date': _fmtDate(_supplierInvoiceDate!),
          'invoice_currency_id':   _invoiceCurrencyId,
          'rate_to_base':          _rateToBase,
          'rate_to_local':         _rateToLocal,
          'taxable_amount':        _taxableAmount,
          'tax_amount':            _taxAmount,
          'invoice_total':         _taxableAmount + _taxAmount,
          'remarks':               _remarksCtrl.text.trim(),
        },
        grnRefs: refs,
        userId: session.userId,
      );
      if (mounted) {
        setState(() { _invoiceNo = invoiceNo; _saving = false; _dirty = false; });
        _showSnack('Purchase Bill $invoiceNo saved.', color: AppColors.positive);
      }
      return true;
    } catch (e, st) {
      AppLogger.error('PurchaseInvoiceSave', e, st);
      if (mounted) setState(() { _saving = false; _actionError = ErrorPresenter.format(e, action: 'save this purchase bill'); });
      return false;
    }
  }

  Future<void> _approveInvoice() async {
    if (_busy || _invoiceNo == null || !canApprove || _status != 'DRAFT') return;
    if (ref.read(sessionProvider)?.offlineMode ?? false) return;

    // Plain if/else: the dialog's context is never used after an await.
    final bool? confirmed;
    if (Responsive.isMobile(context)) {
      confirmed = await _confirmApproval();
    } else {
      confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Approve Purchase Bill'),
        content: const Text('Once approved, the Purchase Accrual clearing, Input VAT and Supplier payable will be '
            'posted to Finance and this bill can no longer be edited. Continue?'),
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

    // Approval posts the SAVED bill, so what is on screen is saved first.
    // A user who may approve but not edit approves the saved bill; their
    // fields are locked, so there is nothing unsaved.
    if (_editable && !await _saveDraft()) return;
    if (!mounted) return;

    setState(() { _approving = true; _actionError = null; });
    final session = ref.read(sessionProvider)!;
    try {
      await _ds.approve(
        clientId: session.clientId, companyId: session.companyId,
        invoiceNo: _invoiceNo!, invoiceDate: _fmtDate(_invoiceDate), approvedBy: session.userId,
      );
      if (mounted) {
        setState(() { _status = 'APPROVED'; _approving = false; });
        _showSnack('Purchase Bill $_invoiceNo approved.', color: AppColors.positive);
        await _init();
      }
    } catch (e, st) {
      AppLogger.error('PurchaseInvoiceApprove', e, st);
      if (mounted) setState(() { _actionError = ErrorPresenter.format(e, action: 'approve this purchase bill'); });
    } finally {
      // Real bug, fixed live: this only reset _approving inside the catch
      // block — the success path never reset it, so a successful approve
      // left the button stuck showing a busy spinner forever (the invoice
      // itself WAS approved server-side, only the UI never reflected it).
      if (mounted) setState(() => _approving = false);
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
    final linkedGrns = _pendingGrns.where((g) => _selectedGrnKeys.contains(_grnKey(g)));
    return {
      'company': company,
      'header': {
        'invoice_no':            _invoiceNo ?? '',
        'invoice_date':          _displayDate(_invoiceDate),
        'status':                _status,
        'supplier_name':         _supplierDisplay ?? '',
        'currency_code':         _invoiceCurrencyCode ?? '',
        'supplier_invoice_no':   _supplierInvoiceNoCtrl.text,
        'supplier_invoice_date': _displayDate(_supplierInvoiceDate),
        'remarks':               _remarksCtrl.text,
      },
      'signatures': {
        'prepared_by': _preparedByName,
        'authorised_by': _authorisedByName,
      },
      'grns': linkedGrns.map((g) {
        final currency = g['currency'] as Map<String, dynamic>?;
        return {
          'grn_no':        g['grn_no'] as String? ?? '',
          'grn_date':      g['grn_date'] as String? ?? '',
          'currency_code': currency?['currency_id'] as String? ?? '',
        };
      }).toList(),
      'totals': {
        'taxable_amount': _taxableAmount,
        'tax_amount':     _taxAmount,
        'invoice_total':  _taxableAmount + _taxAmount,
      },
    };
  }

  Future<void> _printInvoice() async {
    if (_invoiceNo == null) return;
    setState(() => _printing = true);
    try {
      final company  = await ref.read(companyDetailsProvider.future) ?? <String, dynamic>{};
      final template = await ref.read(printTemplateProvider('PURCHASE_INVOICE').future);
      final document = _buildPrintDocument(company);
      final session = ref.read(sessionProvider);
      await PrintEngine.printDocument(
        template: template,
        document: document,
        filename: '$_invoiceNo.pdf',
        printedByName: session?.fullName,
        printedOn: DateTime.now(),
      );
    } catch (e, st) {
      AppLogger.error('PurchaseInvoicePrint', e, st);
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
      onPressed: _printing || _busy ? null : _printInvoice,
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

    final canSave     = !isOffline && _status == 'DRAFT' && (_isNew ? canAdd : canEdit);
    final showApprove = !isOffline && _status == 'DRAFT' && canApprove && !_isNew;
    final locked      = _status != 'DRAFT' || !canSave;

    // Title/subtitle/status-badge/Print now live in the shared TopBar via
    // ScreenHeaderMixin — see CLAUDE.md's "Screen header" pattern. Save/
    // Approve stay here as a slim body row (same reasoning as GRN Entry's
    // own migration).
    refreshScreenHeader();
    // AppShell already owns the mobile offline banner.
    if (isMobile) {
      return _BillPhone(page: this, edit: !locked, save: canSave, approve: showApprove, offline: isOffline);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (isOffline) const OfflineBanner(),

        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : isOffline
                  ? _offlineNotice()
                  : SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 40),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (_error != null) ...[_errorBanner(_error!, onRetry: _init), const SizedBox(height: 16)],
                          if (_actionError != null) ...[_errorBanner(_actionError!), const SizedBox(height: 16)],
                          _buildHeaderCard(locked, isMobile),
                          const SizedBox(height: 16),
                          _buildGrnPickerCard(locked),
                          const SizedBox(height: 16),
                          _buildTotalsCard(locked, isMobile),
                          if (_status == 'APPROVED' && _postedVoucherNo != null) ...[
                            const SizedBox(height: 16),
                            _buildPostedVoucherSection(),
                          ],
                        ],
                      ),
                    ),
        ),
      ],
    );
  }

  Widget _offlineNotice() => const Center(
    child: Padding(
      padding: EdgeInsets.all(24),
      child: Text('Purchase Bill needs a live connection — it checks GRNs\' current billing status in real time.',
          textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
    ),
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
    final dateLocked = locked || _invoiceNo != null;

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
    final billNoField = SakalFieldCard.readOnly(label: 'Bill No', value: _invoiceNo ?? '(auto on save)');
    final billDateField = SakalFieldCard(
      label: 'Bill Date', required: true, editable: !locked,
      child: InkWell(
        onTap: dateLocked ? null : () => _pickDate(_invoiceDate, (d) => setState(() { _invoiceDate = d; _dirty = true; })),
        child: Row(children: [
          Expanded(child: Text(_displayDate(_invoiceDate), style: style)),
          Icon(Icons.calendar_today_outlined, size: 15, color: locked ? AppColors.textDisabled : AppColors.primary),
        ]),
      ),
    );

    final supplierInvoiceNoField = SakalFieldCard(
      label: 'Supplier Invoice No', required: true, editable: !locked,
      child: TextFormField(controller: _supplierInvoiceNoCtrl, enabled: !locked, decoration: bare, style: style,
          onChanged: (_) => setState(() => _dirty = true)),
    );
    final supplierInvoiceDateField = SakalFieldCard(
      label: 'Supplier Invoice Date', required: true, editable: !locked,
      child: InkWell(
        onTap: locked ? null : () => _pickDate(_supplierInvoiceDate, (d) => setState(() { _supplierInvoiceDate = d; _dirty = true; })),
        child: Row(children: [
          Expanded(child: Text(_displayDate(_supplierInvoiceDate), style: style)),
          Icon(Icons.calendar_today_outlined, size: 15, color: locked ? AppColors.textDisabled : AppColors.primary),
        ]),
      ),
    );

    final currAsync = ref.watch(currenciesProvider);
    final currencyRow = currAsync.when(
      data: (currencies) {
        final selectedCurrency = currencies.where((c) => c['id'] == _invoiceCurrencyId).firstOrNull;
        final currencyField = SakalFieldCard.readOnly(
          label: 'Currency (inherited from GRN)',
          value: selectedCurrency != null ? '${selectedCurrency['currency_id']} — ${selectedCurrency['currency_name']}' : '—',
        );
        final rateBaseField = SakalFieldCard(
          label: 'Rate → Base', editable: !locked,
          child: TextFormField(
            controller: _rateToBaseCtrl, enabled: !locked,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: bare, style: style,
            onChanged: (_) => setState(() => _dirty = true),
          ),
        );
        final rateLocalField = SakalFieldCard(
          label: 'Rate → Local', editable: !locked,
          child: TextFormField(
            controller: _rateToLocalCtrl, enabled: !locked,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: bare, style: style,
            onChanged: (_) => setState(() => _dirty = true),
          ),
        );
        return SakalFieldRow(isMobile: isMobile, children: [currencyField, rateBaseField, rateLocalField]);
      },
      loading: () => const SizedBox(height: 56, child: Center(child: CircularProgressIndicator(strokeWidth: 2))),
      error: (e, _) => const Text('Could not load currencies. Check your connection and reopen the bill.'),
    );

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: const BorderSide(color: AppColors.border)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SakalFieldRow(isMobile: isMobile, spans: const [7, 5], children: [supplierField, billNoField]),
          if (supplierLocked && !locked) const Padding(
            padding: EdgeInsets.only(top: 4),
            child: Text('Supplier locked once a GRN is picked', style: TextStyle(fontSize: 11, color: AppColors.textSecondary)),
          ),
          const SizedBox(height: 12),
          SakalFieldRow(isMobile: isMobile, children: [billDateField, supplierInvoiceNoField, supplierInvoiceDateField]),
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
          const Text('Pending GRNs', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
          const SizedBox(height: 4),
          if (_supplierId == null)
            const Text('Select a supplier to see their approved, not-yet-billed GRNs.',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary))
          else if (_loadingGrns)
            const Padding(padding: EdgeInsets.symmetric(vertical: 16), child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
          else if (_selectableGrns.isEmpty)
            const Text('No pending GRNs for this supplier.', style: TextStyle(fontSize: 12, color: AppColors.textSecondary))
          else
            ..._selectableGrns.map((g) {
              final key = _grnKey(g);
              final currency = g['currency'] as Map<String, dynamic>?;
              return CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _selectedGrnKeys.contains(key),
                onChanged: locked ? null : (v) => _toggleGrn(g, v ?? false),
                title: Text(g['grn_no'] as String, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                subtitle: Text(
                    '${g['grn_date']} · ${currency?['currency_id'] ?? ''}',
                    style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
              );
            }),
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
      label: 'VAT / Tax Amount', editable: !locked,
      child: TextFormField(
        controller: _taxAmountCtrl, enabled: !locked,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: bare, style: style,
        onChanged: (_) => setState(() => _dirty = true),
      ),
    );
    final totalField = SakalFieldCard.readOnly(
      label: 'Invoice Total',
      value: '${_invoiceCurrencyCode ?? ''} ${AppNumberFormat.amount(_taxableAmount + _taxAmount, numberFormat)}',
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
          Row(children: [
            const Text('Amounts', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textPrimary)),
            const SizedBox(width: 8),
            if (_recomputing) const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2)),
          ]),
          const SizedBox(height: 4),
          const Text('Auto-filled from the selected GRN(s) — validate against the supplier\'s paper invoice and edit only if it differs.',
              style: TextStyle(fontSize: 11, color: AppColors.textSecondary)),
          const SizedBox(height: 12),
          SakalFieldRow(isMobile: isMobile, children: [taxableField, taxField, totalField]),
          const SizedBox(height: 12),
          remarksField,
        ]),
      ),
    );
  }

  // ── Posted Journal Entries — same pattern as GRN entry screen ────────────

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
}
