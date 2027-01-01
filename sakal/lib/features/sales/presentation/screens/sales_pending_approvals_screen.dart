import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/widgets/mobile_document_widgets.dart';
import 'sales_touch_form.dart';
import '../../../../core/layout/screen_header.dart';
import '../../../../core/providers/master_cache_providers.dart';
import '../../../../core/providers/session_provider.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/theme_presets.dart';
import '../../../../core/utils/app_number_format.dart';
import '../../../../core/utils/responsive.dart';
import '../../../../core/utils/screen_permission_mixin.dart';
import '../../../../core/widgets/sakal_field_card.dart';
import '../providers/sales_invoice_providers.dart';
import '../providers/sales_return_providers.dart';
import '../providers/sales_delivery_providers.dart';
import '../providers/cash_receipt_providers.dart';

/// One DRAFT document awaiting online approval, tagged by which module it
/// came from. Replaces the old Sales-Invoice-only Manager Review screen —
/// same purpose (offline-synced Direct-mode/Save drafts awaiting posting,
/// plus the rare online race-condition failure), now shared across every
/// module that queues an offline Save but never an offline Approve.
class _ReviewItem {
  final String documentType; // 'SALES_INVOICE' | 'SALES_RETURN' | 'SALES_DELIVERY' | 'CASH_RECEIPT'
  final Map<String, dynamic> doc;
  final String docNo;
  final String docDate;
  List<Map<String, dynamic>> lines = [];
  _ReviewItem({required this.documentType, required this.doc, required this.docNo, required this.docDate});

  String get key => '$documentType|$docNo';
}

/// Sales — Pending Approvals. Online-only, remote/PostgREST-only (never
/// reads a device's own not-yet-synced local queue — that stays visible
/// only to its own device via each list screen's "Pending sync" badge, a
/// deliberately different concern). Shows each line's live stock position
/// as a read-only preview for outward-moving documents (Invoice, Delivery);
/// Sales Return's own lines are inward and carry no such warning. No new
/// stock-check logic anywhere here — fn_post_stock_movement's existing
/// negative-stock rules are the real, authoritative check at Approve.
class SalesPendingApprovalsScreen extends ConsumerStatefulWidget {
  const SalesPendingApprovalsScreen({super.key});

  @override
  ConsumerState<SalesPendingApprovalsScreen> createState() => _SalesPendingApprovalsScreenState();
}

class _SalesPendingApprovalsScreenState extends ConsumerState<SalesPendingApprovalsScreen>
    with ScreenPermissionMixin<SalesPendingApprovalsScreen>, ScreenHeaderMixin<SalesPendingApprovalsScreen> {
  @override
  String get screenName => '/sales/pending-approvals';

  @override
  void refreshScreenHeader() {
    if (mounted && ModalRoute.of(context)?.isCurrent != false) super.refreshScreenHeader();
  }


  @override
  ScreenHeaderInfo buildScreenHeader() => ScreenHeaderInfo(
        title: 'Pending Approvals',
        helpText: 'DRAFT Invoices, Returns, Deliveries, and Cash Receipts awaiting online approval.',
    mobileBackgroundColor: pine,
    actions: (!Responsive.isMobile(context) && _items.isNotEmpty && canApprove)
            ? [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: FilledButton.icon(
                    icon: const Icon(Icons.playlist_add_check, size: 16),
                    label: const Text('Post All Eligible'),
                    onPressed: _postAllEligible,
                  ),
                ),
              ]
            : const [],
      );

  String? _locationId;
  List<_ReviewItem> _items = [];
  final Map<String, num> _stockByKey = {}; // '$documentType|$docNo|$productId' -> current_stock
  final Set<String> _posting = {};
  final Map<String, String> _rowErrors = {};
  bool _loading = false;
  String? _error;

  Future<void> _onLocationChanged(String? locationId) async {
    setState(() { _query = ''; _locationId = locationId; _items = []; _stockByKey.clear(); _rowErrors.clear(); });
    if (locationId != null) await _load();
  }

  Future<void> _load() async {
    if (_locationId == null) return;
    final session = ref.read(sessionProvider)!;
    final invoiceDs  = ref.read(salesInvoiceRepositoryProvider);
    final returnDs   = ref.read(salesReturnRepositoryProvider);
    final deliveryDs = ref.read(salesDeliveryRepositoryProvider);
    final receiptDs  = ref.read(cashReceiptRepositoryProvider);
    setState(() { _loading = true; _error = null; _query = ''; _stockByKey.clear(); _rowErrors.clear(); });
    try {
      final results = await Future.wait([
        invoiceDs.listDraftInvoicesForReview(clientId: session.clientId, companyId: session.companyId, locationId: _locationId!),
        returnDs.listDraftReturnsForReview(clientId: session.clientId, companyId: session.companyId, locationId: _locationId!),
        deliveryDs.listDraftDeliveriesForReview(clientId: session.clientId, companyId: session.companyId, locationId: _locationId!),
        receiptDs.listDraftReceiptsForReview(clientId: session.clientId, companyId: session.companyId, locationId: _locationId!),
      ]);
      final invoices  = results[0];
      final returns   = results[1];
      final deliveries = results[2];
      final receipts  = results[3];

      final items = <_ReviewItem>[
        ...invoices.map((d) => _ReviewItem(documentType: 'SALES_INVOICE', doc: d, docNo: d['invoice_no'] as String, docDate: d['invoice_date'] as String)),
        ...returns.map((d) => _ReviewItem(documentType: 'SALES_RETURN', doc: d, docNo: d['return_no'] as String, docDate: d['return_date'] as String)),
        ...deliveries.map((d) => _ReviewItem(documentType: 'SALES_DELIVERY', doc: d, docNo: d['delivery_no'] as String, docDate: d['delivery_date'] as String)),
        ...receipts.map((d) => _ReviewItem(documentType: 'CASH_RECEIPT', doc: d, docNo: d['receipt_no'] as String, docDate: d['receipt_date'] as String)),
      ]..sort((a, b) => a.docDate.compareTo(b.docDate));

      for (final item in items) {
        switch (item.documentType) {
          case 'SALES_INVOICE':
            item.lines = await invoiceDs.getLines(clientId: session.clientId, companyId: session.companyId, invoiceNo: item.docNo, invoiceDate: item.docDate);
            for (final l in item.lines) {
              final stock = await invoiceDs.getStockPreview(clientId: session.clientId, companyId: session.companyId, locationId: _locationId!, productId: l['product_id'] as String);
              _stockByKey['${item.key}|${l['product_id']}'] = (stock?['current_stock'] as num?) ?? 0;
            }
            break;
          case 'SALES_RETURN':
            item.lines = await returnDs.getLines(clientId: session.clientId, companyId: session.companyId, returnNo: item.docNo, returnDate: item.docDate);
            break;
          case 'SALES_DELIVERY':
            item.lines = await deliveryDs.getLines(clientId: session.clientId, companyId: session.companyId, deliveryNo: item.docNo, deliveryDate: item.docDate);
            for (final l in item.lines) {
              final stock = await deliveryDs.getStockPreview(clientId: session.clientId, companyId: session.companyId, locationId: _locationId!, productId: l['product_id'] as String);
              _stockByKey['${item.key}|${l['product_id']}'] = (stock?['current_stock'] as num?) ?? 0;
            }
            break;
          case 'CASH_RECEIPT':
            // No stock preview — this document never touches stock.
            item.lines = await receiptDs.getLines(clientId: session.clientId, companyId: session.companyId, receiptNo: item.docNo, receiptDate: item.docDate);
            break;
        }
      }
      if (mounted) setState(() { _items = items; _loading = false; });
    } catch (e) {
      if (mounted) setState(() { _loading = false; _error = 'Could not load pending approvals: $e'; });
    }
  }

  Future<void> _postItem(_ReviewItem item) async {
    if (!mounted || !canApprove || _posting.contains(item.key)) return;
    if (Responsive.isMobile(context) && ref.read(sessionProvider)!.offlineMode) return;
    final session = ref.read(sessionProvider)!;
    setState(() { _posting.add(item.key); _rowErrors.remove(item.key); });
    try {
      switch (item.documentType) {
        case 'SALES_INVOICE':
          await ref.read(salesInvoiceRepositoryProvider).approve(
            clientId: session.clientId, companyId: session.companyId,
            invoiceNo: item.docNo, invoiceDate: item.docDate, approvedBy: session.userId,
          );
          break;
        case 'SALES_RETURN':
          await ref.read(salesReturnRepositoryProvider).approve(
            clientId: session.clientId, companyId: session.companyId,
            returnNo: item.docNo, returnDate: item.docDate, approvedBy: session.userId,
          );
          break;
        case 'SALES_DELIVERY':
          await ref.read(salesDeliveryRepositoryProvider).approve(
            clientId: session.clientId, companyId: session.companyId,
            deliveryNo: item.docNo, deliveryDate: item.docDate, approvedBy: session.userId,
          );
          break;
        case 'CASH_RECEIPT':
          await ref.read(cashReceiptRepositoryProvider).approve(
            clientId: session.clientId, companyId: session.companyId,
            receiptNo: item.docNo, receiptDate: item.docDate, approvedBy: session.userId,
          );
          break;
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${item.docNo} posted.'), backgroundColor: AppColors.positive),
        );
        setState(() { _items.removeWhere((i) => i.key == item.key); _posting.remove(item.key); });
      }
    } on DioException catch (e) {
      final data = e.response?.data;
      if (mounted) {
        setState(() {
          _posting.remove(item.key);
          _rowErrors[item.key] = data is Map && data['message'] is String ? data['message'] as String : 'Post failed.';
        });
      }
    } catch (e) {
      if (mounted) setState(() { _posting.remove(item.key); _rowErrors[item.key] = 'Unexpected error: $e'; });
    }
  }

  Future<void> _postAllEligible() async {
    for (final item in List<_ReviewItem>.from(_items)) {
      if (!mounted) return;
      if (_posting.contains(item.key)) continue;
      await _postItem(item);
    }
  }

  String _typeLabel(String t) => switch (t) {
    'SALES_INVOICE' => 'Sales Invoice',
    'SALES_RETURN' => 'Sales Return',
    'SALES_DELIVERY' => 'Sales Delivery',
    'CASH_RECEIPT' => 'Cash Receipt',
    _ => t,
  };

  String _query = '';
  bool _confirming = false;
  bool get _showParts => ref.read(sessionProvider)?.enablePartNumber ?? false;

  Future<void> _confirmPost([_ReviewItem? item]) async {
    if (_confirming || _posting.isNotEmpty || _loading || !canApprove || _items.isEmpty) return;
    final session = ref.read(sessionProvider)!;
    if (session.offlineMode || (item == null && _query.isNotEmpty)) return;
    setState(() => _confirming = true);
    try {
      final selected = item == null ? _items : [item];
      final confirmed = await salesReview(context, 'Review posting', [
        for (final row in selected)
          DocumentPair(_typeLabel(row.documentType), '${row.docNo} · ${row.docDate}'),
        const DocumentNote('Posting approves the selected documents. Check the items and stock before continuing.'),
      ], item == null ? 'Post all eligible' : 'Post document');
      if (!confirmed || !mounted || session != ref.read(sessionProvider) || !canApprove) return;
      if (item == null) {
        await _postAllEligible();
      } else {
        await _postItem(item);
      }
    } finally {
      if (mounted) setState(() => _confirming = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Title/subtitle/Post All Eligible button live in the shared TopBar via
    // ScreenHeaderMixin (see CLAUDE.md's "Screen header" pattern) — not
    // rendered here as body content.
    refreshScreenHeader();
    final locationsAsync = ref.watch(accessibleLocationsProvider);
    final isMobile = Responsive.isMobile(context);

    if (isMobile) {
      final session = ref.watch(sessionProvider)!;
      final busy = _loading || _posting.isNotEmpty || _confirming;
      final filtered = _items.where((row) => [
        row.docNo, _typeLabel(row.documentType), row.doc['customer']?['account_name'], row.doc['party_name'],
        row.doc['invoice_no'], for (final l in row.lines) ...[
          l['inv_bill_no'], l['product']?['product_name'], l['product']?['product_code'],
          if (session.enablePartNumber) l['product']?['part_number'],
        ],
      ].whereType<String>().any((v) => v.toLowerCase().contains(_query))).toList();
      return DocumentWorkspace(child: SafeArea(top: false, child: Column(children: [
        Expanded(child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: DocumentUi.inset.copyWith(top: DocumentUi.md, bottom: DocumentUi.lg),
          children: [
            if (session.offlineMode) const DocumentNote('Go online to review and post documents.')
            else ...[
              locationsAsync.when(
                loading: () => const LinearProgressIndicator(),
                error: (_, __) => TextButton(onPressed: () => ref.invalidate(accessibleLocationsProvider),
                  child: const Text('Retry loading locations')),
                data: (locations) => Row(children: [
                  Expanded(child: DropdownButtonFormField<String>(
                    decoration: const InputDecoration(labelText: 'Location', filled: true),
                    isExpanded: true, initialValue: _locationId,
                    items: [for (final l in locations) DropdownMenuItem(value: l['id'] as String,
                      child: Text(l['location_name'] as String, overflow: TextOverflow.ellipsis))],
                    onChanged: busy ? null : _onLocationChanged,
                  )),
                  IconButton(onPressed: _locationId == null || busy ? null : _load,
                    tooltip: 'Refresh', icon: const Icon(Icons.refresh, color: green)),
                ]),
              ),
              space,
              if (_locationId == null) const DocumentNote('Choose a location to see its pending documents.')
              else if (_loading) const LinearProgressIndicator()
              else if (_error != null) TextButton(onPressed: _load, child: const Text('Couldn’t load approvals. Try again'))
              else if (_items.isEmpty) const DocumentNote('No pending documents at this location.')
              else ...[
                TextField(key: ValueKey(_locationId), enabled: !busy, decoration: const InputDecoration(
                  hintText: 'Document, customer or item', prefixIcon: Icon(Icons.search)),
                  onChanged: (q) => setState(() => _query = q.trim().toLowerCase())),
                space,
                DocumentText('${filtered.length} of ${_items.length} pending', bold: true),
                space,
                for (final item in filtered)
                  _ApprovalCard(key: ValueKey(item.key), page: this, item: item,
                    enabled: canApprove && !busy, numberFormat: session.numberFormat),
              ],
            ],
          ],
        )),
        if (!session.offlineMode && canApprove && _items.isNotEmpty && _error == null &&
            !_loading && _query.isEmpty && MediaQuery.viewInsetsOf(context).bottom == 0)
          DocumentBottom(DocumentAction('Post all eligible', busy ? null : () => _confirmPost(),
            icon: Icons.playlist_add_check)),
      ])));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
          child: locationsAsync.when(
            loading: () => const LinearProgressIndicator(),
            error: (_, __) => const Text('Could not load locations.', style: TextStyle(color: AppColors.negative)),
            data: (locations) => SizedBox(
              width: isMobile ? double.infinity : 320,
              child: SakalFieldCard(
                label: 'Location',
                editable: true,
                child: DropdownButtonFormField<String>(
                  decoration: SakalFieldCard.bareDecoration,
                  isExpanded: true, isDense: true, itemHeight: null,
                  initialValue: _locationId,
                  style: SakalFieldCard.valueTextStyle(ref.watch(isCompactDensityProvider)),
                  items: locations.map((l) => DropdownMenuItem(value: l['id'] as String, child: Text(l['location_name'] as String, overflow: TextOverflow.ellipsis))).toList(),
                  onChanged: _onLocationChanged,
                ),
              ),
            ),
          ),
        ),
        Expanded(
          child: _locationId == null
              ? const Center(child: Text('Pick a location to review its pending documents.', style: TextStyle(color: AppColors.textSecondary)))
              : _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? Center(child: Text(_error!, style: const TextStyle(color: AppColors.negative)))
                      : _items.isEmpty
                          ? const Center(child: Text('No documents pending approval at this location.', style: TextStyle(color: AppColors.textSecondary)))
                          : ListView.builder(
                              padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                              itemCount: _items.length,
                              itemBuilder: (context, i) => _buildItemCard(_items[i], isMobile),
                            ),
        ),
      ],
    );
  }

  Widget _buildItemCard(_ReviewItem item, bool isMobile) {
    final isPosting = _posting.contains(item.key);
    final rowError = _rowErrors[item.key];
    final numberFormat = ref.read(sessionProvider)?.numberFormat ?? 'INTERNATIONAL';
    final isOutward = item.documentType == 'SALES_INVOICE' || item.documentType == 'SALES_DELIVERY';

    Widget titleText;
    Widget subtitleText;
    switch (item.documentType) {
      case 'CASH_RECEIPT':
        final customer = item.doc['customer'] as Map<String, dynamic>?;
        final local = (item.doc['local_amount'] as num?) ?? 0;
        final base = (item.doc['base_amount'] as num?) ?? 0;
        titleText = Text('${item.docNo} — ${customer?['account_name'] ?? '—'}', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14));
        subtitleText = Text('${_typeLabel(item.documentType)} · ${item.docDate}'
            '${local > 0 ? ' · ${AppNumberFormat.amount(local, numberFormat)} local' : ''}'
            '${base > 0 ? ' · ${AppNumberFormat.amount(base, numberFormat)} base' : ''}',
            style: const TextStyle(fontSize: 12, color: AppColors.textSecondary));
        break;
      case 'SALES_INVOICE':
        final customer = item.doc['customer'] as Map<String, dynamic>?;
        final currency = item.doc['currency'] as Map<String, dynamic>?;
        titleText = Text('${item.docNo} — ${customer?['account_name'] ?? item.doc['party_name'] ?? '—'}', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14));
        subtitleText = Text('${_typeLabel(item.documentType)} · ${item.doc['sale_type']} · ${item.doc['invoice_mode']} · ${item.docDate}'
            ' · ${currency?['currency_id'] ?? ''} ${AppNumberFormat.amount((item.doc['grand_total'] as num?) ?? 0, numberFormat)}',
            style: const TextStyle(fontSize: 12, color: AppColors.textSecondary));
        break;
      case 'SALES_RETURN':
        final customer = item.doc['customer'] as Map<String, dynamic>?;
        titleText = Text('${item.docNo} — ${customer?['account_name'] ?? '—'}', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14));
        subtitleText = Text('${_typeLabel(item.documentType)} · Against ${item.doc['invoice_no']} · ${item.docDate}'
            ' · Total ${AppNumberFormat.amount((item.doc['return_total'] as num?) ?? 0, numberFormat)}',
            style: const TextStyle(fontSize: 12, color: AppColors.textSecondary));
        break;
      case 'SALES_DELIVERY':
      default:
        final customer = item.doc['customer'] as Map<String, dynamic>?;
        titleText = Text('${item.docNo} — ${customer?['account_name'] ?? '—'}', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14));
        subtitleText = Text('${_typeLabel(item.documentType)} · Against ${item.doc['invoice_no']} · ${item.docDate}',
            style: const TextStyle(fontSize: 12, color: AppColors.textSecondary));
        break;
    }

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: const BorderSide(color: AppColors.border)),
      child: ExpansionTile(
        title: titleText,
        subtitle: subtitleText,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (item.documentType == 'CASH_RECEIPT')
                ...item.lines.map((l) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(children: [
                        Expanded(flex: 3, child: Text('${l['inv_bill_no']} (${l['inv_bill_date']})', style: const TextStyle(fontSize: 13))),
                        Expanded(
                            flex: 1,
                            child: Text(
                              '${AppNumberFormat.amount((l['applied_amount_local'] as num?) ?? 0, numberFormat)} local',
                              style: const TextStyle(fontSize: 12),
                              textAlign: TextAlign.right,
                            )),
                      ]),
                    ))
              else
              ...item.lines.map((l) {
                final product = l['product'] as Map<String, dynamic>?;
                final productLabel = Text(product == null ? '—' : '[${product['product_code']}] ${product['product_name']}', style: const TextStyle(fontSize: 13));
                final qty = (l['base_qty'] as num?) ?? 0;
                final qtyLabel = Text('Qty: ${AppNumberFormat.amount(qty, numberFormat)}', style: const TextStyle(fontSize: 12), textAlign: TextAlign.right);

                if (!isOutward) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: isMobile
                        ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [productLabel, qtyLabel])
                        : Row(children: [Expanded(flex: 3, child: productLabel), Expanded(flex: 1, child: qtyLabel)]),
                  );
                }

                final currentStock = _stockByKey['${item.key}|${l['product_id']}'] ?? 0;
                final insufficient = currentStock < qty;
                final onHandLabel = Text(
                  'On hand: ${AppNumberFormat.amount(currentStock, numberFormat)}',
                  style: TextStyle(fontSize: 12, color: insufficient ? AppColors.negative : AppColors.textSecondary, fontWeight: insufficient ? FontWeight.w700 : FontWeight.normal),
                  textAlign: TextAlign.right,
                );
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: isMobile
                      ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          productLabel,
                          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [qtyLabel, onHandLabel]),
                        ])
                      : Row(children: [
                          Expanded(flex: 3, child: productLabel),
                          Expanded(flex: 1, child: qtyLabel),
                          Expanded(flex: 2, child: onHandLabel),
                        ]),
                );
              }),
              if (rowError != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(rowError, style: const TextStyle(fontSize: 12, color: AppColors.negative))),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  onPressed: (!canApprove || isPosting) ? null : () => _postItem(item),
                  child: isPosting
                      ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Text('Post'),
                ),
              ),
            ]),
          ),
        ],
      ),
    );
  }
}

class _ApprovalCard extends StatelessWidget {
  const _ApprovalCard({super.key, required this.page, required this.item, required this.enabled,
    required this.numberFormat});
  final _SalesPendingApprovalsScreenState page;
  final _ReviewItem item;
  final bool enabled;
  final String numberFormat;
  String amount(dynamic value) => AppNumberFormat.amount((value as num?) ?? 0, numberFormat);

  @override
  Widget build(BuildContext context) {
    final doc = item.doc;
    final info = [
      if (page._rowErrors.containsKey(item.key)) 'Posting failed',
      item.docDate, if (doc['sale_type'] != null) doc['sale_type'], if (doc['invoice_mode'] != null) doc['invoice_mode'],
      if (item.documentType != 'SALES_INVOICE' && doc['invoice_no'] != null) 'Against ${doc['invoice_no']}',
      if (doc['grand_total'] != null) "${doc['currency']?['currency_id'] ?? ''} ${amount(doc['grand_total'])}",
      if (doc['return_total'] != null) "Total ${amount(doc['return_total'])}",
      if ((doc['local_amount'] ?? 0) > 0) "${amount(doc['local_amount'])} local",
      if ((doc['base_amount'] ?? 0) > 0) "${amount(doc['base_amount'])} base",
    ].join(' · ');
    return Padding(padding:const EdgeInsets.only(bottom:DocumentUi.md),
      child:DocumentPanel(DocumentExpansionTile(
        title:DocumentText('${page._typeLabel(item.documentType)} · ${item.docNo}',bold:true),
        subtitle:DocumentText("${doc['customer']?['account_name'] ?? doc['party_name'] ?? '—'}\n$info",color:muted),
        children:[
          for(final line in item.lines) _ApprovalLine(line, item, page, numberFormat),
          if(page._rowErrors[item.key] case final String error) DocumentNote(error),
          if(page.canApprove) Padding(padding:const EdgeInsets.all(DocumentUi.md),
            child:DocumentAction(page._posting.contains(item.key) ? 'Posting…' : 'Review & post',
              enabled ? ()=>page._confirmPost(item) : null,icon:Icons.done)),
        ],
      ),padding: EdgeInsets.zero));
  }
}

class _ApprovalLine extends StatelessWidget {
  const _ApprovalLine(this.line,this.item,this.page,this.numberFormat);
  final Map<String,dynamic> line;
  final _ReviewItem item;
  final _SalesPendingApprovalsScreenState page;
  final String numberFormat;
  @override
  Widget build(BuildContext context) {
    final product = line['product'];
    final showParts = page._showParts;
    final qty = (line['base_qty'] as num?) ?? 0;
    final stock = page._stockByKey['${item.key}|${line['product_id']}'];
    return Padding(padding: DocumentUi.inset.copyWith(bottom: DocumentUi.sm),
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        if(item.documentType == 'CASH_RECEIPT')
          DocumentPair.amount("${line['inv_bill_no']} · ${line['inv_bill_date']}",
            "${AppNumberFormat.amount(line['applied_amount_local'] ?? 0,numberFormat)} local")
        else ...[
          DocumentText("${product?['product_code'] ?? ''} ${product?['product_name'] ?? '—'}",bold:true),
          if (showParts && product?['part_number'] != null)
            DocumentText("Part ${product['part_number']}",color:muted,size:DocumentUi.label),
          Wrap(alignment:WrapAlignment.spaceBetween,spacing: DocumentUi.sm,children:[
            DocumentText('Qty ${AppNumberFormat.amount(qty,numberFormat)}'),
            if(stock != null) DocumentText('On hand ${AppNumberFormat.amount(stock,numberFormat)}',
              color:stock < qty ? DocumentUi.warning : muted,bold:stock < qty),
          ]),
        ],
      ]));
  }
}
