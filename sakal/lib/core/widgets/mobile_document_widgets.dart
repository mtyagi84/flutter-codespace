import 'dart:async';
import 'package:flutter/material.dart';
import '../theme/mobile_ui.dart';

// Scoped Material tokens for the phone sales flow.
const pine = MobileUi.pine,
    ink = MobileUi.ink,
    muted = MobileUi.muted,
    green = MobileUi.green,
    mint = MobileUi.mint,
    lime = MobileUi.lime,
    border = MobileUi.border;

abstract final class DocumentUi {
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
  static const fieldShape =
      RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(fieldRadius)));
  static const cardShape =
      RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(cardRadius)));
  static const input = OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(fieldRadius)), borderSide: BorderSide.none);
}

const gap = SizedBox(width: DocumentUi.sm), space = SizedBox(height: DocumentUi.md);

class DocumentWorkspace extends StatelessWidget {
  const DocumentWorkspace({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => ColoredBox(
        color: DocumentUi.canvas,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: DocumentUi.workspaceWidth),
            child: child,
          ),
        ),
      );
}

class DocumentText extends StatelessWidget {
  const DocumentText(this.value,
      {super.key, this.size = DocumentUi.body, this.color = ink, this.bold = false, this.lines, this.align});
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

  TextStyle? styleOf(BuildContext context) => Theme.of(context).textTheme.bodyMedium?.copyWith(
      fontSize: size, color: color, fontWeight: bold ? FontWeight.w700 : FontWeight.w400, height: 1.4);
}

String clean(String value) => value.replaceFirst(RegExp(r'^\[[^\]]+\]\s*'), '');

class DocumentPanel extends StatelessWidget {
  const DocumentPanel(this.child,
      {super.key,
      this.color = Colors.white,
      this.padding = const EdgeInsets.all(DocumentUi.md),
      this.radius = DocumentUi.cardRadius,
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
      child: InkWell(onTap: tap, child: Padding(padding: padding, child: child)));
}

class DocumentMark extends StatelessWidget {
  const DocumentMark(this.icon, {super.key, this.blue = false, this.side = 36});
  final IconData icon;
  final bool blue;
  final double side;
  @override
  Widget build(BuildContext context) => Container(
      width: side,
      height: side,
      decoration: ShapeDecoration(color: blue ? DocumentUi.blueBg : mint, shape: DocumentUi.fieldShape),
      child: Icon(icon, size: DocumentUi.icon, color: blue ? DocumentUi.blue : green));
}

class DocumentBadge extends StatelessWidget {
  const DocumentBadge(this.title, {super.key, this.bg = mint, this.fg = green});
  final String title;
  final Color bg, fg;
  @override
  Widget build(BuildContext context) => Container(
      padding: const EdgeInsets.symmetric(horizontal: DocumentUi.sm, vertical: DocumentUi.xs),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(DocumentUi.sm)),
      child: DocumentText(title, size: DocumentUi.label, bold: true, color: fg));
}

class DocumentBottom extends StatelessWidget {
  const DocumentBottom(this.child, {super.key});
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
              decoration:
                  const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: border))),
              child: SafeArea(
                  top: false,
                  child: Padding(
                      padding:
                          const EdgeInsets.symmetric(horizontal: DocumentUi.edge, vertical: DocumentUi.md),
                      child: child)));
        }),
      );
}

class DocumentAction extends StatelessWidget {
  const DocumentAction(this.label, this.tap, {super.key, this.icon, this.bright = false});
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
          shape: DocumentUi.fieldShape,
          padding: const EdgeInsets.symmetric(horizontal: DocumentUi.lg, vertical: DocumentUi.md),
          minimumSize: const Size(80, DocumentUi.target)),
      child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
        if (icon != null) ...[Icon(icon, size: DocumentUi.icon), gap],
        Flexible(
            child:
                Text(label, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: DocumentUi.body)))
      ]));
}

/// Keep the currency and digits together. Use another line before shrinking.
class DocumentAmountRow extends StatelessWidget {
  const DocumentAmountRow(this.label, this.amount,
      {super.key, this.size = DocumentUi.body, this.color = ink});
  final Widget label;
  final String amount;
  final double size;
  final Color color;
  @override
  Widget build(BuildContext context) => OverflowBar(
          alignment: MainAxisAlignment.spaceBetween,
          overflowAlignment: OverflowBarAlignment.end,
          spacing: DocumentUi.sm,
          overflowSpacing: DocumentUi.xs,
          children: [
            label,
            FittedBox(
                fit: BoxFit.scaleDown, child: DocumentText(amount, color: color, bold: true, size: size)),
          ]);
}

/// Give the description the remaining width. If the amount itself is wide,
/// keep it on the same right edge below the description.
class _ReviewAmount extends StatelessWidget {
  const _ReviewAmount(this.label, this.value);
  final String label, value;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final amount = DocumentText(value, bold: true, align: TextAlign.end);
        final measure = TextPainter(
          text: TextSpan(text: value, style: amount.styleOf(context)),
          textScaler: MediaQuery.textScalerOf(context),
          textDirection: Directionality.of(context),
          maxLines: 1,
        )..layout();
        final wide = measure.width > box.maxWidth / 2;
        measure.dispose();
        final description = DocumentText(label, color: muted);
        final price = FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerRight, child: amount);
        if (wide) {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            description,
            const SizedBox(height: DocumentUi.xs),
            price,
          ]);
        }
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: description),
          gap,
          ConstrainedBox(constraints: BoxConstraints(maxWidth: box.maxWidth / 2), child: price),
        ]);
      });
}

class DocumentPair extends StatelessWidget {
  const DocumentPair(this.label, this.value, {super.key}) : monetary = false;
  const DocumentPair.amount(this.label, this.value, {super.key}) : monetary = true;
  final bool monetary;
  final String label, value;
  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.symmetric(vertical: DocumentUi.sm),
      child: monetary
          ? _ReviewAmount(label, value)
          : Row(children: [
              Expanded(child: DocumentText(label, color: muted)),
              gap,
              ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .50),
                  child: DocumentText(value, align: TextAlign.end, bold: true))
            ]));
}

class DocumentNote extends StatelessWidget {
  const DocumentNote(this.note, {super.key});
  final String note;
  @override
  Widget build(BuildContext context) => DocumentPanel(DocumentText(note, color: green),
      color: mint, outline: false, radius: DocumentUi.fieldRadius);
}

class DocumentChoice extends StatelessWidget {
  const DocumentChoice(this.icon, this.label, this.tap, {super.key});
  final IconData icon;
  final String label;
  final VoidCallback? tap;
  @override
  Widget build(BuildContext context) => ListTile(
      onTap: tap,
      contentPadding: EdgeInsets.zero,
      leading: DocumentMark(icon),
      title: DocumentText(label, bold: true),
      trailing: const Icon(Icons.chevron_right, color: muted));
}

/// Reveal the opened section after it reaches its full layout height.
/// Never scroll on collapse or when an already-open form changes height.
class DocumentExpansionTile extends StatefulWidget {
  const DocumentExpansionTile({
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
  State<DocumentExpansionTile> createState() => _DocumentExpansionTileState();
}

class _DocumentExpansionTileState extends State<DocumentExpansionTile> {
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
        duration: DocumentUi.transition,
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
          tilePadding: const EdgeInsets.symmetric(horizontal: DocumentUi.md),
          iconColor: green,
          collapsedIconColor: green,
          leading: widget.leading,
          trailing: widget.trailing,
          title: widget.trailing == null
              ? widget.title
              : Row(children: [
                  Flexible(child: widget.title),
                  const SizedBox(width: DocumentUi.xs),
                  AnimatedRotation(
                    turns: _expanded ? .5 : 0,
                    duration: DocumentUi.transition,
                    child: const Icon(Icons.expand_more, size: DocumentUi.icon, color: green),
                  ),
                ]),
          subtitle: widget.subtitle,
          children: widget.children,
        ),
      );
}

Future<T?> drawer<T>(BuildContext context, String title, Widget Function(BuildContext) content) {
  FocusManager.instance.primaryFocus?.unfocus();
  return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      showDragHandle: false,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(DocumentUi.sheetRadius))),
      builder: (ctx) {
        final mq = MediaQuery.of(ctx);
        return SafeArea(
            top: false,
            child: Padding(
                padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
                child: ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: (mq.size.height - mq.viewInsets.bottom) * .94),
                    child: Padding(
                        padding: const EdgeInsets.fromLTRB(
                            DocumentUi.edge, DocumentUi.sm, DocumentUi.edge, DocumentUi.lg),
                        child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Center(child: Container(height: 4, width: 36, color: border)),
                              Row(children: [
                                Expanded(
                                    child:
                                        DocumentText(title, size: DocumentUi.heading, bold: true, lines: 2)),
                                IconButton(
                                    onPressed: () => Navigator.pop(ctx),
                                    tooltip: 'Close',
                                    icon: const Icon(Icons.close))
                              ]),
                              Flexible(child: SingleChildScrollView(child: content(ctx))),
                            ])))));
      });
}

/// Uses the same company-scoped lookup as the original product autocomplete.
class DocumentSection extends StatelessWidget {
  const DocumentSection(this.icon, this.title, this.content, {super.key, this.note});
  final IconData icon;
  final String title;
  final Widget content;
  final String? note;
  @override
  Widget build(BuildContext context) => DocumentPanel(
      Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: DocumentExpansionTile(
              maintainState: true,
              leading: Icon(icon, color: green, size: DocumentUi.icon),
              title: DocumentText(title, bold: true),
              subtitle: note == null || note!.isEmpty
                  ? null
                  : DocumentText(note!, color: muted, size: DocumentUi.label, lines: 2),
              children: [content, space])),
      padding: EdgeInsets.zero);
}

class DocumentProblemDialog extends StatefulWidget {
  const DocumentProblemDialog({super.key, required this.title, required this.message, this.hasItem = false});
  final String title, message;
  final bool hasItem;
  @override
  State<DocumentProblemDialog> createState() => _DocumentProblemDialogState();
}

class _DocumentProblemDialogState extends State<DocumentProblemDialog> {
  Timer? timer;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    timer?.cancel();
    if (!MediaQuery.accessibleNavigationOf(context)) {
      timer = Timer(DocumentUi.popupTime, () {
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
          shape: DocumentUi.cardShape,
          scrollable: true,
          insetPadding: const EdgeInsets.all(DocumentUi.edge),
          icon: const Icon(Icons.error_outline, color: DocumentUi.warning),
          title: DocumentText(widget.title, bold: true, size: DocumentUi.price, align: TextAlign.center),
          content: Semantics(liveRegion: true, child: DocumentText(widget.message)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Close')),
            if (widget.hasItem) DocumentAction('Go to item', () => Navigator.pop(context, true))
          ]);
}

class DocumentLoading extends StatelessWidget {
  const DocumentLoading({super.key});
  @override
  Widget build(BuildContext context) => const Center(child: CircularProgressIndicator(color: green));
}

class DocumentLoadProblem extends StatelessWidget {
  const DocumentLoadProblem(this.message, this.retry, {super.key});
  final String message;
  final VoidCallback retry;
  @override
  Widget build(BuildContext context) => SafeArea(
      child: Center(
          child: SingleChildScrollView(
              padding: const EdgeInsets.all(DocumentUi.edge),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.cloud_off_outlined, color: muted),
                space,
                DocumentText(message, align: TextAlign.center),
                space,
                DocumentAction('Retry', retry, icon: Icons.refresh)
              ]))));
}
