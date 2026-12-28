import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../models/menu_models.dart';
import '../providers/session_provider.dart';
import '../router/route_names.dart';
import '../theme/mobile_ui.dart';
import '../utils/module_icons.dart';
import 'menu_feature_card.dart';

part 'mobile_navigation.dart';

/// Visual cues only. Access, labels, ordering and destinations come from the menu.
abstract final class DirectoryStyle {
  static const maxWidth = 880.0, sheetWidth = 600.0, drawerWidth = 384.0;
  static const compactHeight = 480.0, tileWidth = 108.0;
  static const sun = Color(0xff995305), sand = Color(0xffffefd7);
  static const blue = Color(0xff285f91), sky = Color(0xffe2f0ff);
  static const violet = Color(0xff64439b), iris = Color(0xffefe8ff);
  static const coral = Color(0xffaa4535), peach = Color(0xffffe6df);
  static const gold = Color(0xffad6900);
  static const colors = <String, (Color, Color)>{
    'SL': (MobileUi.green, MobileUi.mint),
    'PR': (sun, sand),
    'IN': (blue, sky),
    'FN': (violet, iris),
    'AD': (MobileUi.muted, MobileUi.soft),
    'POS': (coral, peach),
  };
  static (Color, Color) tint(String code) => colors[code] ?? (MobileUi.green, MobileUi.mint);

  static IconData icon(String code) => switch (code) {
        'SL' => Icons.receipt_long_outlined,
        'AD' => Icons.settings_outlined,
        'POS' => Icons.point_of_sale_rounded,
        _ => moduleIconFor(code),
      };
  static IconData taskIcon(MenuFeature feature) {
    final route = feature.screenName;
    if (route == RouteNames.goodsReceipt) return Icons.move_to_inbox_outlined;
    if (route == RouteNames.purchaseOrders) return Icons.shopping_cart_outlined;
    if (route == RouteNames.purchaseInvoices) return Icons.request_quote_outlined;
    if (route == RouteNames.purchaseReturns) return Icons.assignment_return_outlined;
    if (route == RouteNames.salesOrders) return Icons.shopping_bag_outlined;
    if (route == RouteNames.salesQuotations) return Icons.request_quote_outlined;
    if (route == RouteNames.salesDeliveries) return Icons.local_shipping_outlined;
    if (route == RouteNames.salesPendingApprovals) return Icons.fact_check_outlined;
    if (route == RouteNames.creditSalesInvoices) return Icons.credit_card_rounded;
    if (route == RouteNames.salesInvoices) return Icons.receipt_long_outlined;
    if (route == RouteNames.salesReturns) return Icons.assignment_return_outlined;
    if (route == RouteNames.salesReceipts) return Icons.payments_outlined;
    if (route.contains('report') || route.contains('register')) return Icons.bar_chart_rounded;
    return menuFeatureIcons[feature.featureCode] ?? Icons.article_outlined;
  }
}

class DirectoryCard extends StatelessWidget {
  const DirectoryCard({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        clipBehavior: Clip.antiAlias,
        shape: const RoundedRectangleBorder(
            side: BorderSide(color: MobileUi.border), borderRadius: MobileUi.cardCorners),
        child: child,
      );
}

class DirectoryHeading extends StatelessWidget {
  const DirectoryHeading(this.label, {super.key, this.count, this.action});
  final String label;
  final int? count;
  final Widget? action;
  @override
  Widget build(BuildContext context) {
    final type = Theme.of(context).textTheme;
    return Row(children: [
      Expanded(
          child: Text(label,
              style: type.titleMedium?.copyWith(color: MobileUi.ink, fontWeight: FontWeight.bold))),
      if (count != null) Text('$count', style: type.labelLarge?.copyWith(color: MobileUi.muted)),
      if (action != null) action!,
    ]);
  }
}

class _TaskSearch extends StatelessWidget {
  const _TaskSearch({required this.controller, required this.hint, this.autofocus = false});
  final TextEditingController controller;
  final String hint;
  final bool autofocus;
  @override
  Widget build(BuildContext context) {
    const border = OutlineInputBorder(
        borderRadius: MobileUi.fieldCorners, borderSide: BorderSide(color: MobileUi.border));
    return TextField(
      key: const Key('directory-search'),
      controller: controller,
      autofocus: autofocus,
      textInputAction: TextInputAction.search,
      style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: MobileUi.ink),
      cursorColor: MobileUi.green,
      onTapOutside: (_) => FocusScope.of(context).unfocus(),
      decoration: InputDecoration(
        isDense: true,
        filled: true,
        fillColor: Colors.white,
        hintText: hint,
        hintMaxLines: 1,
        contentPadding: const EdgeInsets.all(MobileUi.lg),
        enabledBorder: border,
        focusedBorder: border.copyWith(borderSide: const BorderSide(color: MobileUi.green)),
        hintStyle: Theme.of(context).textTheme.bodyMedium?.copyWith(color: MobileUi.muted),
        prefixIcon: const Icon(Icons.search_rounded, color: MobileUi.muted),
        suffixIcon: controller.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear search',
                onPressed: controller.clear,
                icon: const Icon(Icons.close_rounded, color: MobileUi.green)),
      ),
    );
  }
}

class DirectoryTask extends ConsumerStatefulWidget {
  const DirectoryTask({super.key, required this.feature, this.module, this.overlay = false});
  final MenuFeature feature;
  final String? module;
  final bool overlay;
  @override
  ConsumerState<DirectoryTask> createState() => _DirectoryTaskState();
}

class _DirectoryTaskState extends ConsumerState<DirectoryTask> {
  bool saving = false;

  Future<void> _star() async {
    final session = ref.read(sessionProvider);
    if (saving || session == null) return;
    setState(() => saving = true);
    try {
      final task = widget.feature;
      await toggleMenuFavorite(ref, session, task.featureCode, !task.isFavorite);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Couldn’t update favorites. Please try again.'),
            backgroundColor: MobileUi.warning));
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.feature;
    final type = Theme.of(context).textTheme;
    return InkWell(
      onTap: () => _open(context, f.screenName, overlay: widget.overlay),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(MobileUi.lg, MobileUi.xs, MobileUi.xs, MobileUi.xs),
        child: Row(children: [
          Icon(DirectoryStyle.taskIcon(f), color: MobileUi.green, size: MobileUi.xl),
          const SizedBox(width: MobileUi.md),
          Expanded(
              child: Padding(
            padding: const EdgeInsets.symmetric(vertical: MobileUi.sm),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(f.featureName,
                  style: type.bodyLarge
                      ?.copyWith(height: 1.3, color: MobileUi.ink, fontWeight: FontWeight.w600)),
              if (widget.module != null)
                Text(widget.module!, style: type.bodySmall?.copyWith(color: MobileUi.muted)),
            ]),
          )),
          SizedBox.square(
              dimension: MobileUi.target,
              child: saving
                  ? const Center(
                      child: SizedBox.square(
                          dimension: MobileUi.icon,
                          child: CircularProgressIndicator(strokeWidth: 2, color: MobileUi.green)))
                  : IconButton(
                      tooltip: f.isFavorite ? 'Remove from favorites' : 'Add to favorites',
                      onPressed: _star,
                      icon: Icon(f.isFavorite ? Icons.star_rounded : Icons.star_border_rounded,
                          color: f.isFavorite ? DirectoryStyle.gold : MobileUi.muted))),
        ]),
      ),
    );
  }
}

void _open(BuildContext context, String route, {bool overlay = false}) {
  final router = GoRouter.of(context);
  FocusManager.instance.primaryFocus?.unfocus();
  if (overlay) Navigator.of(context).pop();
  // Keep the originating module and its search/filter state under the list.
  final source = router.state.topRoute?.path;
  final directory = source == RouteNames.module || source == RouteNames.group ||
      source == RouteNames.dashboard;
  if (directory && (route == RouteNames.salesInvoices || route == RouteNames.goodsReceipt)) {
    router.push<void>(route);
  } else {
    router.go(route);
  }
}

class _TaskSection extends StatelessWidget {
  const _TaskSection({super.key, required this.name, required this.features, this.overlay = false});
  final String name;
  final List<MenuFeature> features;
  final bool overlay;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: MobileUi.edge),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          DirectoryHeading(name, count: features.length),
          const SizedBox(height: MobileUi.sm),
          DirectoryCard(
              child: Column(children: [
            for (final f in features) ...[
              if (f != features.first)
                const Divider(height: 1, indent: MobileUi.lg, endIndent: MobileUi.lg, color: MobileUi.border),
              DirectoryTask(key: ValueKey(f.featureCode), feature: f, overlay: overlay),
            ],
          ])),
        ]),
      );
}

class DirectoryNotice extends StatelessWidget {
  const DirectoryNotice(this.message, {super.key, this.onReset});
  final String message;
  final VoidCallback? onReset;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: MobileUi.xl),
        child: Column(children: [
          Text(message,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: MobileUi.muted, height: 1.4)),
          if (onReset != null)
            TextButton(
                onPressed: onReset,
                child: const Text('Clear filters', style: TextStyle(color: MobileUi.green))),
        ]),
      );
}

class MobileDirectory extends StatefulWidget {
  const MobileDirectory({super.key, required this.module, this.group});
  final MenuModule? module;
  final MenuGroup? group;
  @override
  State<MobileDirectory> createState() => _MobileDirectoryState();
}

class _MobileDirectoryState extends State<MobileDirectory> {
  final _search = TextEditingController();
  String? _filter;
  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final module = widget.module;
    if (module == null) return const DirectoryNotice('This menu is unavailable.');
    final groups = module.groups
        .where(
            (g) => g.features.isNotEmpty && (widget.group == null || g.groupCode == widget.group!.groupCode))
        .toList();
    final active = groups.any((g) => g.groupCode == _filter) ? _filter : null;
    return SafeArea(
        top: false,
        child: Center(
            child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: DirectoryStyle.maxWidth),
          child: ValueListenableBuilder(
            valueListenable: _search,
            builder: (context, value, _) {
              final query = value.text.trim().toLowerCase();
              final matches = <MenuGroup, List<MenuFeature>>{};
              for (final g in groups) {
                if (active != null && active != g.groupCode) continue;
                final tasks = g.features.where((f) => f.featureName.toLowerCase().contains(query)).toList();
                if (tasks.isNotEmpty) matches[g] = tasks;
              }
              return ListView(
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.all(MobileUi.edge),
                children: [
                  _TaskSearch(
                      controller: _search, hint: 'Search ${widget.group?.groupName ?? module.moduleName}'),
                  if (groups.length > 1)
                    _GroupFilters(
                        groups: groups, active: active, onPick: (group) => setState(() => _filter = group)),
                  if (matches.isEmpty)
                    DirectoryNotice(groups.isEmpty ? 'No screens available.' : 'No matching screens.',
                        onReset: groups.isEmpty
                            ? null
                            : () {
                                _search.clear();
                                setState(() => _filter = null);
                              }),
                  for (final item in matches.entries)
                    _TaskSection(
                        key: ValueKey(item.key.groupCode), name: item.key.groupName, features: item.value),
                ],
              );
            },
          ),
        )));
  }
}

class _GroupFilters extends StatelessWidget {
  const _GroupFilters({required this.groups, required this.active, required this.onPick});
  final List<MenuGroup> groups;
  final String? active;
  final ValueChanged<String?> onPick;
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        padding: const EdgeInsets.only(top: MobileUi.sm),
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (final group in <MenuGroup?>[null, ...groups])
            Padding(
                padding: const EdgeInsets.only(right: MobileUi.sm),
                child: ChoiceChip(
                  label: Text(group?.groupName ?? 'All'),
                  selected: active == group?.groupCode,
                  labelStyle: Theme.of(context)
                      .textTheme
                      .labelLarge
                      ?.copyWith(color: active == group?.groupCode ? Colors.white : MobileUi.ink),
                  selectedColor: MobileUi.green,
                  backgroundColor: Colors.white,
                  shape: const StadiumBorder(),
                  side: const BorderSide(color: MobileUi.border),
                  showCheckmark: false,
                  onSelected: (select) => onPick(select ? group?.groupCode : null),
                )),
        ]),
      );
}
