import 'dart:async';
import 'package:flutter/material.dart';
import '../../../../core/theme/mobile_ui.dart';

// Scoped Material tokens for the phone sales flow.
const pine = MobileUi.pine,
    ink = MobileUi.ink,
    muted = MobileUi.muted,
    green = MobileUi.green,
    mint = MobileUi.mint,
    lime = MobileUi.lime,
    border = MobileUi.border;

abstract final class SalesUi {
  static const canvas = MobileUi.canvas,
      soft = MobileUi.soft,
      filter = Color(0xff205b52),
      faint = Color(0xffedf2f0),
      warning = MobileUi.warning,
      warningBg = MobileUi.warningBg,
      amber = Color(0xff80520b),
      amberBg = Color(0xfffff2d6),
      blue = Color(0xff265489),
      blueBg = Color(0xffe3eeff);
  static const double xs = MobileUi.xs,
      sm = MobileUi.sm,
      md = MobileUi.md,
      lg = MobileUi.lg,
      edge = MobileUi.edge,
      xl = MobileUi.xl,
      target = MobileUi.target,
      reviewHeight = 88,
      reviewPanelWidth = 208,
      compactHeight = 520,
      minInvoiceWidth = 320,
      fieldRadius = MobileUi.fieldRadius,
      cardRadius = MobileUi.cardRadius,
      sheetRadius = MobileUi.sheetRadius,
      icon = MobileUi.icon,
      smallIcon = MobileUi.smallIcon,
      label = 12,
      body = 14,
      title = 16,
      heading = 20,
      price = 18,
      minField = 120,
      workspaceWidth = 840;
  static const inset = EdgeInsets.symmetric(horizontal: edge);
  static const quickTints = [soft, blueBg, amberBg];
  static const transition = MobileUi.transition;
  static const popupTime = Duration(seconds: 15);
  static const fieldShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(fieldRadius)));
  static const cardShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(cardRadius)));
  static const input = OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(fieldRadius)),
      borderSide: BorderSide.none);
}

const gap = SizedBox(width: SalesUi.sm), space = SizedBox(height: SalesUi.md);

class SalesWorkspace extends StatelessWidget {
  const SalesWorkspace({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => ColoredBox(
        color: SalesUi.canvas,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: SalesUi.workspaceWidth),
            child: child,
          ),
        ),
      );
}

class SalesText extends StatelessWidget {
  const SalesText(this.value,
      {super.key,
      this.size = SalesUi.body,
      this.color = ink,
      this.bold = false,
      this.lines,
      this.align});
  final String value;
  final double size;
  final Color color;
  final bool bold;
  final int? lines;
  final TextAlign? align;
  @override
  Widget build(BuildContext context) => Text(value,
      maxLines: lines,
      overflow: lines == null ? null : TextOverflow.ellipsis,
      textAlign: align,
      style: styleOf(context));

  TextStyle? styleOf(BuildContext context) =>
      Theme.of(context).textTheme.bodyMedium?.copyWith(
          fontSize: size,
          color: color,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
          height: 1.4);
}

String clean(String value) => value.replaceFirst(RegExp(r'^\[[^\]]+\]\s*'), '');

class SalesPanel extends StatelessWidget {
  const SalesPanel(this.child,
      {super.key,
      this.color = Colors.white,
      this.padding = const EdgeInsets.all(SalesUi.md),
      this.radius = SalesUi.cardRadius,
      this.tap,
      this.outline = true});
  final Widget child;
  final Color color;
  final EdgeInsetsGeometry padding;
  final double radius;
  final VoidCallback? tap;
  final bool outline;
  @override
  Widget build(BuildContext context) => Material(
      color: color,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: outline ? const BorderSide(color: border) : BorderSide.none),
      child:
          InkWell(onTap: tap, child: Padding(padding: padding, child: child)));
}

class SalesMark extends StatelessWidget {
  const SalesMark(this.icon, {super.key, this.blue = false, this.side = 36});
  final IconData icon;
  final bool blue;
  final double side;
  @override
  Widget build(BuildContext context) => Container(
      width: side,
      height: side,
      decoration: ShapeDecoration(
          color: blue ? SalesUi.blueBg : mint, shape: SalesUi.fieldShape),
      child:
          Icon(icon, size: SalesUi.icon, color: blue ? SalesUi.blue : green));
}

class SalesBadge extends StatelessWidget {
  const SalesBadge(this.title, {super.key, this.bg = mint, this.fg = green});
  final String title;
  final Color bg, fg;
  @override
  Widget build(BuildContext context) => Container(
      padding: const EdgeInsets.symmetric(
          horizontal: SalesUi.sm, vertical: SalesUi.xs),
      decoration: BoxDecoration(
          color: bg, borderRadius: BorderRadius.circular(SalesUi.sm)),
      child: SalesText(title, size: SalesUi.label, bold: true, color: fg));
}

class SalesBottom extends StatelessWidget {
  const SalesBottom(this.child, {super.key});
  final Widget child;
  @override
  Widget build(BuildContext context) => MediaQuery.fromView(
        // The surrounding Scaffold can consume the IME inset while resizing its
        // body. Read it from the Flutter view so the footer yields to the keyboard.
        view: View.of(context),
        child: Builder(builder: (context) {
          if (MediaQuery.viewInsetsOf(context).bottom > 0) {
            return const SizedBox.shrink();
          }
          return DecoratedBox(
              decoration: const BoxDecoration(
                  color: Colors.white,
                  border: Border(top: BorderSide(color: border))),
              child: SafeArea(
                  top: false,
                  child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: SalesUi.edge, vertical: SalesUi.md),
                      child: child)));
        }),
      );
}

class SalesAction extends StatelessWidget {
  const SalesAction(this.label, this.tap,
      {super.key, this.icon, this.bright = false});
  final String label;
  final VoidCallback? tap;
  final IconData? icon;
  final bool bright;
  @override
  Widget build(BuildContext context) => FilledButton(
      onPressed: tap,
      style: FilledButton.styleFrom(
          backgroundColor: bright ? lime : green,
          foregroundColor: bright ? pine : Colors.white,
          shape: SalesUi.fieldShape,
          padding: const EdgeInsets.symmetric(
              horizontal: SalesUi.lg, vertical: SalesUi.md),
          minimumSize: const Size(80, SalesUi.target)),
      child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[Icon(icon, size: SalesUi.icon), gap],
            Flexible(
                child: Text(label,
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: SalesUi.body)))
          ]));
}

/// Keep the currency and digits together. Use another line before shrinking.
class SalesAmountRow extends StatelessWidget {
  const SalesAmountRow(this.label, this.amount,
      {super.key, this.size = SalesUi.body, this.color = ink});
  final Widget label;
  final String amount;
  final double size;
  final Color color;
  @override
  Widget build(BuildContext context) => OverflowBar(
          alignment: MainAxisAlignment.spaceBetween,
          overflowAlignment: OverflowBarAlignment.start,
          spacing: SalesUi.sm,
          overflowSpacing: SalesUi.xs,
          children: [
            label,
            FittedBox(
                fit: BoxFit.scaleDown,
                child: SalesText(amount, color: color, bold: true, size: size)),
          ]);
}

/// Give the description the remaining width. If the amount itself is wide,
/// keep it on the same right edge below the description.
class _ReviewAmount extends StatelessWidget {
  const _ReviewAmount(this.label, this.value);
  final String label, value;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final amount = SalesText(value, bold: true, align: TextAlign.end);
        final measure = TextPainter(
          text: TextSpan(text: value, style: amount.styleOf(context)),
          textScaler: MediaQuery.textScalerOf(context),
          textDirection: Directionality.of(context),
          maxLines: 1,
        )..layout();
        final wide = measure.width > box.maxWidth / 2;
        measure.dispose();
        final description = SalesText(label, color: muted);
        final price = FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: amount);
        if (wide) {
          return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                description,
                const SizedBox(height: SalesUi.xs),
                price,
              ]);
        }
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: description),
          gap,
          ConstrainedBox(
              constraints: BoxConstraints(maxWidth: box.maxWidth / 2),
              child: price),
        ]);
      });
}

class SalesPair extends StatelessWidget {
  const SalesPair(this.label, this.value, {super.key}) : monetary = false;
  const SalesPair.amount(this.label, this.value, {super.key}) : monetary = true;
  final bool monetary;
  final String label, value;
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.symmetric(vertical: SalesUi.sm),
      child: monetary
          ? _ReviewAmount(label, value)
          : Row(children: [
              Expanded(child: SalesText(label, color: muted)),
              gap,
              ConstrainedBox(
                  constraints: BoxConstraints(
                      maxWidth: MediaQuery.sizeOf(context).width * .50),
                  child: SalesText(value, align: TextAlign.end, bold: true))
            ]));
}

class SalesNote extends StatelessWidget {
  const SalesNote(this.note, {super.key});
  final String note;
  @override
  Widget build(BuildContext context) =>
      SalesPanel(SalesText(note, color: green),
          color: mint, outline: false, radius: SalesUi.fieldRadius);
}

class SalesChoice extends StatelessWidget {
  const SalesChoice(this.icon, this.label, this.tap, {super.key});
  final IconData icon;
  final String label;
  final VoidCallback? tap;
  @override
  Widget build(BuildContext context) => ListTile(
      onTap: tap,
      contentPadding: EdgeInsets.zero,
      leading: SalesMark(icon),
      title: SalesText(label, bold: true),
      trailing: const Icon(Icons.chevron_right, color: muted));
}

/// Reveal the opened section after it reaches its full layout height.
/// Never scroll on collapse or when an already-open form changes height.
class SalesExpansionTile extends StatefulWidget {
  const SalesExpansionTile({
    super.key,
    required this.title,
    required this.children,
    this.leading,
    this.trailing,
    this.subtitle,
    this.dense = false,
    this.maintainState = false,
  });

  final Widget title;
  final Widget? leading;
  final Widget? trailing;
  final Widget? subtitle;
  final List<Widget> children;
  final bool dense;
  final bool maintainState;

  @override
  State<SalesExpansionTile> createState() => _SalesExpansionTileState();
}

class _SalesExpansionTileState extends State<SalesExpansionTile> {
  bool _reveal = false;
  bool _expanded = false;

  void _onResizeEnd() {
    if (!_reveal) return;
    _reveal = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final viewport = Scrollable.of(context).position;
      final section = context.findRenderObject() as RenderBox;
      if (!section.hasSize || !viewport.hasContentDimensions) return;
      // Short sections should move just enough to clear the pinned footer.
      // For long forms, keep the heading and first fields in view.
      viewport.ensureVisible(
        section,
        alignmentPolicy: section.size.height > viewport.viewportDimension
            ? ScrollPositionAlignmentPolicy.explicit
            : ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  Widget build(BuildContext context) => AnimatedSize(
        duration: SalesUi.transition,
        curve: Curves.easeOut,
        alignment: Alignment.topCenter,
        onEnd: _onResizeEnd,
        child: ExpansionTile(
          expansionAnimationStyle: AnimationStyle.noAnimation,
          onExpansionChanged: (expanded) {
            _reveal = expanded;
            if (widget.trailing != null) setState(() => _expanded = expanded);
          },
          maintainState: widget.maintainState,
          dense: widget.dense,
          tilePadding: const EdgeInsets.symmetric(horizontal: SalesUi.md),
          iconColor: green,
          collapsedIconColor: green,
          leading: widget.leading,
          trailing: widget.trailing,
          title: widget.trailing == null
              ? widget.title
              : Row(children: [
                  Flexible(child: widget.title),
                  const SizedBox(width: SalesUi.xs),
                  AnimatedRotation(
                    turns: _expanded ? .5 : 0,
                    duration: SalesUi.transition,
                    child: const Icon(Icons.expand_more,
                        size: SalesUi.icon, color: green),
                  ),
                ]),
          subtitle: widget.subtitle,
          children: widget.children,
        ),
      );
}

Future<T?> drawer<T>(
    BuildContext context, String title, Widget Function(BuildContext) content) {
  FocusManager.instance.primaryFocus?.unfocus();
  return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      showDragHandle: false,
      shape: const RoundedRectangleBorder(
          borderRadius:
              BorderRadius.vertical(top: Radius.circular(SalesUi.sheetRadius))),
      builder: (ctx) {
        final mq = MediaQuery.of(ctx);
        return SafeArea(
            top: false,
            child: Padding(
                padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
                child: ConstrainedBox(
                    constraints: BoxConstraints(
                        maxHeight:
                            (mq.size.height - mq.viewInsets.bottom) * .94),
                    child: Padding(
                        padding: const EdgeInsets.fromLTRB(
                            SalesUi.edge, SalesUi.sm, SalesUi.edge, SalesUi.lg),
                        child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Center(
                                  child: Container(
                                      height: 4, width: 36, color: border)),
                              Row(children: [
                                Expanded(
                                    child: SalesText(title,
                                        size: SalesUi.heading,
                                        bold: true,
                                        lines: 2)),
                                IconButton(
                                    onPressed: () => Navigator.pop(ctx),
                                    tooltip: 'Close',
                                    icon: const Icon(Icons.close))
                              ]),
                              Flexible(
                                  child: SingleChildScrollView(
                                      child: content(ctx))),
                            ])))));
      });
}

/// Uses the same company-scoped lookup as the original product autocomplete.
class PhoneProductSearch extends StatefulWidget {
  const PhoneProductSearch(
      {required this.barcode, required this.load, super.key});
  final bool barcode;
  final Future<List<Map<String, dynamic>>> Function(String query) load;
  @override
  State<PhoneProductSearch> createState() => _PhoneProductSearchState();
}

class _PhoneProductSearchState extends State<PhoneProductSearch> {
  final input = TextEditingController();
  Timer? timer;
  late Future<List<Map<String, dynamic>>> results;
  @override
  void initState() {
    super.initState();
    if (!widget.barcode) results = widget.load('');
  }

  @override
  void dispose() {
    timer?.cancel();
    input.dispose();
    super.dispose();
  }

  void _search(String q) {
    timer?.cancel();
    setState(() {
      results = Future.value([]);
    });
    timer = Timer(const Duration(milliseconds: 240), () {
      if (mounted) {
        setState(() {
          results = widget.load(q.trim());
        });
      }
    });
  }

  void _submit() {
    final code = input.text.trim();
    if (code.isNotEmpty) Navigator.pop(context, code);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
              key: const Key('mobile_product_search'),
              controller: input,
              autofocus: true,
              textInputAction: widget.barcode
                  ? TextInputAction.done
                  : TextInputAction.search,
              onChanged: widget.barcode ? null : _search,
              onSubmitted: widget.barcode ? (_) => _submit() : null,
              decoration: InputDecoration(
                  prefixIcon: Icon(
                      widget.barcode ? Icons.qr_code_scanner : Icons.search),
                  hintText: widget.barcode
                      ? 'Enter or scan a barcode'
                      : 'Product name or code')),
          space,
          if (widget.barcode)
            SalesAction('Add product', _submit)
          else
            _ProductResults(
                results: results,
                searching: timer?.isActive == true,
                retry: () => _search(input.text)),
        ]);
  }
}

class _ProductResults extends StatelessWidget {
  const _ProductResults(
      {required this.results, required this.searching, required this.retry});
  final Future<List<Map<String, dynamic>>> results;
  final bool searching;
  final VoidCallback retry;
  @override
  Widget build(BuildContext context) =>
      FutureBuilder<List<Map<String, dynamic>>>(
          future: results,
          builder: (c, snapshot) {
            if (snapshot.connectionState != ConnectionState.done || searching) {
              return const LinearProgressIndicator();
            }
            if (snapshot.hasError) {
              return TextButton(
                  onPressed: retry, child: const Text('Search failed · Retry'));
            }
            final rows = snapshot.data ?? [];
            if (rows.isEmpty) {
              return const SalesText('No matching products', color: muted);
            }
            final view = MediaQuery.of(context);
            return SizedBox(
                height: ((view.size.height - view.viewInsets.bottom) * .48)
                    .clamp(110.0, 440.0),
                child: ListView.builder(
                    primary: false,
                    itemCount: rows.length,
                    itemBuilder: (_, i) {
                      final p = rows[i];
                      return ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: SalesText(p['product_name'] as String? ?? '',
                              bold: true, lines: 2),
                          subtitle: SalesText(
                              [p['product_code'], p['uom']?['description']]
                                  .whereType<String>()
                                  .join(' · '),
                              color: muted,
                              size: SalesUi.label),
                          trailing: const Icon(Icons.add, color: green),
                          onTap: () => Navigator.pop(context, p));
                    }));
          });
}

class SalesSection extends StatelessWidget {
  const SalesSection(this.icon, this.title, this.content,
      {super.key, this.note});
  final IconData icon;
  final String title;
  final Widget content;
  final String? note;
  @override
  Widget build(BuildContext context) => SalesPanel(
      Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: SalesExpansionTile(
              maintainState: true,
              leading: Icon(icon, color: green, size: SalesUi.icon),
              title: SalesText(title, bold: true),
              subtitle: note == null || note!.isEmpty
                  ? null
                  : SalesText(note!,
                      color: muted, size: SalesUi.label, lines: 2),
              children: [content, space])),
      padding: EdgeInsets.zero);
}

class SalesProblemDialog extends StatefulWidget {
  const SalesProblemDialog(
      {super.key,
      required this.title,
      required this.message,
      this.hasItem = false});
  final String title, message;
  final bool hasItem;
  @override
  State<SalesProblemDialog> createState() => _SalesProblemDialogState();
}

class _SalesProblemDialogState extends State<SalesProblemDialog> {
  Timer? timer;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    timer?.cancel();
    if (!MediaQuery.accessibleNavigationOf(context)) {
      timer = Timer(SalesUi.popupTime, () {
        if (mounted && ModalRoute.of(context)?.isCurrent == true) {
          Navigator.pop(context, false);
        }
      });
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
          key: const Key('sales_problem'),
          elevation: 2,
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          shape: SalesUi.cardShape,
          scrollable: true,
          insetPadding: const EdgeInsets.all(SalesUi.edge),
          icon: const Icon(Icons.error_outline, color: SalesUi.warning),
          title: SalesText(widget.title,
              bold: true, size: SalesUi.price, align: TextAlign.center),
          content:
              Semantics(liveRegion: true, child: SalesText(widget.message)),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Close')),
            if (widget.hasItem)
              SalesAction('Go to item', () => Navigator.pop(context, true))
          ]);
}

class SalesLoading extends StatelessWidget {
  const SalesLoading({super.key});
  @override
  Widget build(BuildContext context) =>
      const Center(child: CircularProgressIndicator(color: green));
}

class SalesLoadProblem extends StatelessWidget {
  const SalesLoadProblem(this.message, this.retry, {super.key});
  final String message;
  final VoidCallback retry;
  @override
  Widget build(BuildContext context) => SafeArea(
      child: Center(
          child: SingleChildScrollView(
              padding: const EdgeInsets.all(SalesUi.edge),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.cloud_off_outlined, color: muted),
                space,
                SalesText(message, align: TextAlign.center),
                space,
                SalesAction('Retry', retry, icon: Icons.refresh)
              ]))));
}
