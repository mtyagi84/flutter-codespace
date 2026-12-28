import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/mobile_document_theme.dart';
import '../utils/product_lookup.dart';
import 'mobile_document_widgets.dart';
import 'mobile_product_scanner.dart';

typedef ProductLoader = Future<List<ProductRow>> Function(String query, ProductLookup lookup);

/// Both documents share the selector. Only the invoice supplies a callback
/// for adding items while the camera remains open.
class MobileProductPicker extends StatefulWidget {
  const MobileProductPicker(
      {super.key, required this.lookup, required this.load, this.addWhileScanning, this.startCamera = false});

  final ProductLookup lookup;
  final ProductLoader load;
  final Future<bool> Function(ProductRow)? addWhileScanning;
  final bool startCamera;

  Future<ProductRow?> open(BuildContext context) =>
      Navigator.of(context, rootNavigator: true).push<ProductRow>(MaterialPageRoute(
          builder: (_) => MobileDocumentTheme(enabled: true, child: this), fullscreenDialog: true));

  @override
  State<MobileProductPicker> createState() => _PickerState();
}

class _PickerState extends State<MobileProductPicker> {
  final _input = TextEditingController();
  Timer? _timer;
  int _generation = 0;
  List<ProductRow> _rows = [];
  String? _error;
  bool _busy = false;
  bool _ambiguous = false;
  late bool _camera = widget.startCamera && widget.lookup.barcodes;

  @override
  void initState() {
    super.initState();
    if (!_camera) _search('');
  }

  @override
  void dispose() {
    _timer?.cancel();
    _input.dispose();
    super.dispose();
  }

  void _search(String text, {bool submitted = false}) {
    _timer?.cancel();
    final token = ++_generation;
    final query = text.trim();
    setState(() {
      _rows = [];
      _ambiguous = false;
      _error = null;
      _busy = true;
    });
    void run() async {
      try {
        final exact = submitted && widget.lookup.barcodes && query.isNotEmpty;
        var rows = await widget.load(query, exact ? widget.lookup.scan : widget.lookup);
        if (!mounted || token != _generation) return;
        if (exact && rows.length == 1) {
          Navigator.pop(context, rows.single);
          return;
        }
        final ambiguous = exact && rows.length > 1;
        if (exact && rows.isEmpty) rows = await widget.load(query, widget.lookup);
        if (!mounted || token != _generation) return;
        setState(() {
          _rows = rows;
          _ambiguous = ambiguous;
          _busy = false;
        });
      } catch (_) {
        if (!mounted || token != _generation) return;
        setState(() {
          _error = 'Could not load products. Check your connection and try again.';
          _busy = false;
        });
      }
    }

    if (submitted || query.isEmpty) {
      run();
    } else {
      _timer = Timer(const Duration(milliseconds: 240), run);
    }
  }

  void _openCamera() {
    FocusManager.instance.primaryFocus?.unfocus();
    _timer?.cancel();
    ++_generation;
    setState(() => _camera = true);
  }

  void _typeInstead([String? code, List<ProductRow>? choices]) {
    if (code != null) _input.text = code;
    setState(() {
      _camera = false;
      _rows = choices ?? [];
      _ambiguous = choices != null;
      _busy = false;
      _error = null;
    });
    if (choices == null) _search(_input.text);
  }

  @override
  Widget build(BuildContext context) {
    if (_camera) {
      return MobileProductScanner(
        resolve: (code) => widget.load(code, widget.lookup.scan),
        add: widget.addWhileScanning,
        manual: _typeInstead,
        choose: _typeInstead,
      );
    }
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: pine,
        foregroundColor: Colors.white,
        leading: CloseButton(onPressed: () => Navigator.pop(context)),
        title: const Text('Select product'),
      ),
      body: SafeArea(
          child: Column(children: [
        Padding(
            padding: DocumentUi.inset.copyWith(top: DocumentUi.md, bottom: DocumentUi.md),
            child: TextField(
              key: const Key('mobile_product_search'),
              autofocus: true,
              controller: _input,
              textInputAction: TextInputAction.search,
              autocorrect: false,
              onChanged: _search,
              onSubmitted: (q) => _search(q, submitted: true),
              decoration: InputDecoration(
                hintText: widget.lookup.hint,
                hintMaxLines: 2,
                hintStyle: Theme.of(context).textTheme.bodyMedium?.copyWith(color: muted),
                prefixIcon: const Icon(Icons.search, color: green),
                filled: true,
                fillColor: DocumentUi.soft,
                border: DocumentUi.input,
                suffixIcon: widget.lookup.barcodes
                    ? IconButton.filled(
                        tooltip: 'Scan barcode',
                        onPressed: _openCamera,
                        style: IconButton.styleFrom(
                            backgroundColor: green,
                            foregroundColor: Colors.white,
                            shape: DocumentUi.fieldShape),
                        icon: const Icon(Icons.qr_code_scanner))
                    : null,
              ),
            )),
        if (_busy) const LinearProgressIndicator(color: green),
        if (_ambiguous)
          const Padding(
              padding: DocumentUi.inset,
              child: DocumentText('More than one match. Choose the correct product and unit.',
                  color: DocumentUi.amber)),
        Expanded(
            child: _Results(
                rows: _rows,
                lookup: widget.lookup,
                error: _error,
                retry: () => _search(_input.text),
                busy: _busy)),
      ])),
    );
  }
}

class _Results extends StatelessWidget {
  const _Results(
      {required this.rows,
      required this.lookup,
      required this.error,
      required this.retry,
      required this.busy});
  final List<ProductRow> rows;
  final ProductLookup lookup;
  final String? error;
  final VoidCallback retry;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    if (busy) return const SizedBox.shrink();
    if (rows.isEmpty) {
      return SingleChildScrollView(
          padding: DocumentUi.inset,
          child: Column(children: [
            space,
            DocumentText(error ?? 'No matches found', color: muted, align: TextAlign.center),
            if (error != null) TextButton(onPressed: retry, child: const Text('Try again')),
          ]));
    }
    return ListView.separated(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      itemCount: rows.length,
      separatorBuilder: (_, __) => const Divider(color: border, height: 1, indent: DocumentUi.edge),
      itemBuilder: (_, i) => _Result(product: rows[i], showPart: lookup.partNumbers),
    );
  }
}

class _Result extends StatelessWidget {
  const _Result({required this.product, required this.showPart});
  final ProductRow product;
  final bool showPart;

  @override
  Widget build(BuildContext context) {
    final part = product['part_number'] as String?;
    final unit = product['matched_uom_label'] ?? product['uom']?['description'];
    final detail = [
      product['product_code'],
      unit,
      if (showPart && part != null && part.isNotEmpty) 'Part $part',
      if (product['matched_barcode'] != null) product['matched_barcode'],
    ].whereType<String>().join(' · ');
    return ListTile(
      contentPadding: DocumentUi.inset,
      title: DocumentText(product['product_name'] as String? ?? '', bold: true, lines: 3),
      subtitle: DocumentText(detail, color: muted, lines: 3),
      trailing: const Icon(Icons.add_circle_outline, color: green),
      onTap: () => Navigator.pop(context, product),
    );
  }
}
