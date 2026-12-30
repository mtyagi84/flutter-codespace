part of 'sales_delivery_entry_screen.dart';

typedef _Data = Map<String, dynamic>;
typedef _Lot = (String, String?);

Set<String> _codes(_Data line, _Data? product) {
  final unit = line['uom_id'];
  final values = [
    line['barcode'],
    if (unit != null && unit == product?['base_uom_id']) product?['barcode'],
    for (final u in product?['uoms'] as List? ?? const [])
      if (unit != null && u['uom_id'] == unit) u['barcode'],
  ];
  return values.whereType<String>().map((s) => s.trim()).where((s) => s.isNotEmpty).toSet();
}

bool _validQty(String text) {
  final value = double.tryParse(text);
  return text.isEmpty ||
      (value != null && value.isFinite && value >= 0 && double.tryParse(value.toStringAsFixed(4)) == value);
}

extension _Tracking on _SalesDeliveryEntryScreenState {
  List<TextEditingController> get _shipFields => [
        _shipToLocationNameCtrl,
        _shipToAddressLine1Ctrl,
        _shipToAddressLine2Ctrl,
        _shipToContactPersonCtrl,
        _shipToContactPhoneCtrl,
      ];

  List<Object?> _snapshot() => [
        _invoiceNo,
        _invoiceDate,
        _deliveryDate,
        _shipToLocationId,
        _shipToCityId,
        _reason,
        for (final c in [
          ..._shipFields,
          _vehicleNoCtrl,
          _transporterNameCtrl,
          _driverNameCtrl,
          _driverPhoneCtrl,
          _receivedByNameCtrl,
          _remarksCtrl
        ])
          c.text,
        for (final r in _lines) ...[
          (r.invoiceLineSerial, r.qtyPackCtrl.text, r.qtyLooseCtrl.text),
          for (final b in r.batchCandidates)
            if (b.allocatedQty != 0) (b.batchNo, b.expiryDate, b.qtyCtrl.text),
          for (final s in r.serialCandidates)
            if (s.selected) s.serialNo,
        ]
      ];

  // Read the saved snapshot once. Only drafts also need the current dispatch stock.
  Future<void> _prepareTracking(List<_SDLineRow> lines, {required bool restoring}) async {
    final rows = lines.where((r) => r.tracked).toList();
    if (rows.isEmpty) return;
    final session = ref.read(sessionProvider)!;
    final repo = _ds;
    final readOnly = _status != 'DRAFT';
    final client = session.clientId, company = session.companyId;
    final date = _fmtDate(_deliveryDate);
    final stock = <String, List<_Data>>{};
    final saved = <bool, List<_Data>>{};
    try {
      if (restoring) {
        for (final batches in rows.map((r) => r.isBatchTracked).toSet()) {
          final fetch = batches ? repo.getDeliveryLineBatches : repo.getDeliveryLineSerials;
          saved[batches] =
              await fetch(clientId: client, companyId: company, deliveryNo: _deliveryNo!, deliveryDate: date);
        }
      }
      if (!readOnly) {
        // Limit simultaneous requests on large invoices.
        for (final group in rows.map((r) => r.productId).toSet().slices(4)) {
          await Future.wait(group.map((id) async {
            final batch = rows.firstWhere((r) => r.productId == id).isBatchTracked;
            final fetch = batch ? repo.getBatchStockBalance : repo.getSerialStockStatus;
            try {
              stock[id] =
                  await fetch(clientId: client, companyId: company, locationId: _locationId!, productId: id);
            } catch (e, st) {
              AppLogger.error('SalesDeliveryAvailability', e, st);
              for (final r in rows.where((r) => r.productId == id)) {
                r.loadError = 'Stock unavailable. Check your connection and retry.';
              }
            }
          }));
          if (!mounted) return;
        }
      }
      if (!mounted) return;
      for (final r in rows.where(_lines.contains)) {
        if (r.loadError != null && !restoring) continue;
        final history =
            saved[r.isBatchTracked]?.where((e) => e['line_serial'] == r.existingLineSerialNo).toList() ??
                <_Data>[];
        final available = stock[r.productId] ?? const <_Data>[];
        _restore(r, available, history);
        r.candidatesLoaded = r.loadError == null;
        if (!restoring) _autoAllocateFefo(r);
      }
    } catch (e, st) {
      AppLogger.error('SalesDeliveryTracking', e, st);
      rethrow;
    }
  }

  void _restore(_SDLineRow row, List<_Data> available, List<_Data> history) {
    for (final b in row.batchCandidates) {
      b.dispose();
    }
    row.batchCandidates.clear();
    if (row.isSerialTracked) {
      final selected = history.map((e) => e['serial_no'] as String).toSet();
      final live = available.map((e) => e['serial_no'] as String).toSet();
      row.serialCandidates = [
        for (final s in {...live, ...selected})
          _SDSerialCandidate(serialNo: s, available: live.contains(s))..selected = selected.contains(s),
      ];
      return;
    }
    _Lot key(_Data e) => (e['batch_no'] as String, e['expiry_date'] as String?);
    final live = {for (final e in available) key(e): e};
    final saved = {for (final e in history) key(e): e};
    for (final lot in {...live.keys, ...saved.keys}) {
      final batch = _SDBatchCandidate(
          batchNo: lot.$1,
          expiryDate: lot.$2,
          manufacturingDate: (saved[lot] ?? live[lot])!['manufacturing_date'] as String?,
          availableBalance: live[lot]?['balance'] as num? ?? 0);
      batch.qtyCtrl.text = _qty(saved[lot]?['base_qty'] as num? ?? 0);
      row.batchCandidates.add(batch);
    }
  }

  Future<void> _retryStock(_SDLineRow row) async {
    _update(() {
      row.loadError = null;
      _loadingInvoiceLines = true;
    });
    try {
      await _prepareTracking([row], restoring: row.existingLineSerialNo != null);
    } catch (_) {
      row.loadError = 'Could not load saved tracking details. Retry.';
    } finally {
      if (mounted) _update(() => _loadingInvoiceLines = false);
    }
  }

  Iterable<_SDLineRow> _others(_SDLineRow row) =>
      _lines.where((r) => r != row && r.productId == row.productId);

  Set<String> _usedSerials(_SDLineRow row) => {
        for (final r in _others(row))
          for (final s in r.serialCandidates)
            if (s.selected) s.serialNo,
      };

  double _remaining(_SDLineRow row, _SDBatchCandidate lot) {
    var remaining = lot.availableBalance.toDouble();
    for (final r in _others(row)) {
      for (final b in r.batchCandidates) {
        if (b.batchNo == lot.batchNo && b.expiryDate == lot.expiryDate) remaining -= b.allocatedQty;
      }
    }
    return remaining;
  }

  void _autoAllocateFefo(_SDLineRow row) {
    if (!row.candidatesLoaded || !row.deliveryQty.isFinite) return;
    var left = row.deliveryQty;
    // v_batch_stock_balance is ordered by expiry date with undated lots last.
    for (final b in row.batchCandidates) {
      final free = _remaining(row, b);
      final take = left <= 0 || free <= 0 ? 0.0 : (left < free ? left : free);
      b.qtyCtrl.text = _qty(take);
      left -= b.allocatedQty;
    }
    final used = _usedSerials(row);
    for (final s in row.serialCandidates) {
      s.selected = s.available && left >= 1 && !used.contains(s.serialNo);
      if (s.selected) left--;
    }
  }

  String? _validationError() {
    if (_invoiceNo == null) return 'Select an invoice to deliver against.';
    if (_lines.isEmpty) return 'Enter a delivery quantity for at least one line.';
    final serials = <(String, String)>{};
    for (final r in _lines) {
      final issue = _qtyError(r) ?? _batchSerialError(r);
      if (issue != null) return issue;
      for (final b in r.batchCandidates) {
        if (!_validQty(b.qtyCtrl.text)) return 'Check the quantity for batch ${b.batchNo}.';
        if (b.allocatedQty > 0 && b.allocatedQty > _remaining(r, b) + 0.00001) {
          return 'Batch ${b.batchNo} exceeds available stock across delivery lines.';
        }
      }
      for (final s in r.serialCandidates) {
        if (s.selected && !serials.add((r.productId, s.serialNo))) {
          return 'Serial ${s.serialNo} is already on another delivery line.';
        }
      }
    }
    return null;
  }
}
