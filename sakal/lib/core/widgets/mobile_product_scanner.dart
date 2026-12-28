import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../utils/product_lookup.dart';
import 'mobile_document_widgets.dart';

class MobileProductScanner extends StatefulWidget {
  const MobileProductScanner(
      {super.key, required this.resolve, required this.manual, required this.choose, this.add, this.preview});
  final Future<List<ProductRow>> Function(String code) resolve;
  final VoidCallback manual;
  final void Function(String code, List<ProductRow> matches) choose;
  final Future<bool> Function(ProductRow)? add;
  @visibleForTesting
  final Widget Function(ValueChanged<String> read)? preview;

  @override
  State<MobileProductScanner> createState() => _ScannerState();
}

class _ScannerState extends State<MobileProductScanner> {
  bool _continuous = false, _busy = false;
  int _added = 0;
  String? _lastCode, _feedback;
  bool _problem = false;

  Future<void> _read(String raw) async {
    final code = raw.trim();
    if (!mounted || _busy || code.isEmpty || _lastCode == code || ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    setState(() {
      _busy = true;
      _lastCode = code;
      _problem = false;
      _feedback = 'Looking up $code…';
    });
    try {
      final results = await widget.resolve(code);
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      if (results.isEmpty) {
        _problem = true;
        _feedback = 'No match for $code. Try another barcode or search manually.';
      } else if (results.length > 1) {
        widget.choose(code, results);
      } else if (!_continuous) {
        Navigator.of(context).pop(results.single);
      } else {
        final row = results.single;
        final added = await widget.add!(row);
        if (!mounted) return;
        if (added) {
          _added++;
          final unit = row['matched_uom_label'] ?? row['uom']?['description'] ?? '';
          final name = row['product_name'];
          _feedback = 'Added $name $unit'.trim();
        } else {
          _problem = true;
          _feedback = 'Check this item on the invoice before scanning more.';
        }
      }
    } catch (_) {
      _problem = true;
      _feedback = 'Could not check this barcode. Try again or search manually.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _capture(BarcodeCapture capture) {
    final codes = capture.barcodes
        .map((b) => b.rawValue?.trim())
        .whereType<String>()
        .where((v) => v.isNotEmpty)
        .toSet();
    if (codes.length == 1) _read(codes.single);
  }

  @override
  Widget build(BuildContext context) {
    final preview = widget.preview?.call(_read) ??
        MobileScanner(
          onDetect: _capture,
          errorBuilder: (_, __) => const _CameraUnavailable(),
        );
    return PopScope(
      canPop: !_busy || !_continuous,
      child: Scaffold(
        backgroundColor: pine,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          backgroundColor: pine,
          foregroundColor: Colors.white,
          title: Text(_added == 0 ? 'Scan barcode' : 'Scanned · $_added'),
          actions: [
            TextButton(
                onPressed: _busy ? null : () => Navigator.pop(context),
                child: DocumentText(_added == 0 ? 'Close' : 'Done', color: Colors.white, bold: true))
          ],
        ),
        body: SafeArea(child: LayoutBuilder(builder: (context, size) {
          final controls = _Controls(
            busy: _busy,
            problem: _problem,
            feedback: _feedback,
            continuous: _continuous,
            toggle: widget.add == null || _busy ? null : (v) => setState(() => _continuous = v),
            hasContinuous: widget.add != null,
            manual: widget.manual,
            retry: _lastCode == null
                ? null
                : () => setState(() {
                      _lastCode = null;
                      _feedback = null;
                      _problem = false;
                    }),
          );
          return Flex(direction: size.maxWidth > size.maxHeight ? Axis.horizontal : Axis.vertical, children: [
            Expanded(child: SizedBox.expand(child: preview)),
            Flexible(child: controls),
          ]);
        })),
      ),
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls(
      {required this.busy,
      required this.problem,
      required this.feedback,
      required this.continuous,
      required this.toggle,
      required this.hasContinuous,
      required this.manual,
      required this.retry});
  final bool busy, problem, continuous, hasContinuous;
  final String? feedback;
  final ValueChanged<bool>? toggle;
  final VoidCallback manual;
  final VoidCallback? retry;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        padding: DocumentUi.inset.copyWith(top: DocumentUi.md, bottom: DocumentUi.md),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Semantics(
              liveRegion: true,
              child: DocumentText(feedback ?? 'Point the camera at one barcode.',
                  color: problem ? DocumentUi.warningBg : Colors.white, lines: 3, bold: true)),
          if (busy) const LinearProgressIndicator(color: lime),
          if (hasContinuous)
            SwitchListTile(
                contentPadding: EdgeInsets.zero,
                activeThumbColor: lime,
                activeTrackColor: green,
                title: const DocumentText('Continuous scanning', color: Colors.white),
                value: continuous,
                onChanged: toggle),
          if (retry != null && !busy)
            TextButton(
                onPressed: retry,
                child: DocumentText(problem ? 'Try again' : 'Scan same code again', color: lime, bold: true)),
          space,
          FilledButton.icon(
              style: FilledButton.styleFrom(
                  backgroundColor: mint,
                  foregroundColor: pine,
                  minimumSize: const Size(0, DocumentUi.target),
                  shape: DocumentUi.fieldShape),
              onPressed: busy && continuous ? null : manual,
              icon: const Icon(Icons.search),
              label: const Text('Search manually')),
        ]),
      );
}

class _CameraUnavailable extends StatelessWidget {
  const _CameraUnavailable();
  @override
  Widget build(BuildContext context) => const ColoredBox(
        color: DocumentUi.soft,
        child: Center(
            child: SingleChildScrollView(
                padding: DocumentUi.inset,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.no_photography_outlined, color: green),
                  space,
                  DocumentText('Camera unavailable. Allow camera access or search manually.',
                      align: TextAlign.center, bold: true),
                ]))),
      );
}
