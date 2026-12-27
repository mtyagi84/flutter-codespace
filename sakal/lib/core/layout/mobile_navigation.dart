part of 'mobile_directory.dart';

/// Resolve the heading from the active user's menu on every build.
class DirectoryLocation {
  const DirectoryLocation(this.title, this.parent);
  final String title;
  final String? parent;

  static DirectoryLocation of(BuildContext context, List<MenuModule> menu, String company) {
    final segments = GoRouterState.of(context).uri.pathSegments;
    if (segments.length == 2 && segments.first == 'module') {
      final module = menu.where((m) => m.moduleCode == segments.last).firstOrNull;
      return DirectoryLocation(module?.moduleName ?? 'Module', RouteNames.dashboard);
    }
    if (segments.length == 2 && segments.first == 'group') {
      for (final m in menu) {
        for (final g in m.groups) {
          if (g.groupCode == segments.last) {
            return DirectoryLocation(g.groupName, RouteNames.modulePath(m.moduleCode));
          }
        }
      }
      return const DirectoryLocation('Group', RouteNames.dashboard);
    }
    return DirectoryLocation(company, null);
  }
}

abstract final class DirectoryAccount {
  static List<PopupMenuEntry<String>> items(BuildContext context, UserSession session, bool canSwitch,
      String theme, bool compact, bool direct, bool native) {
    final type = Theme.of(context).textTheme;
    final actions = [
      if (canSwitch) ('sales_layout', Icons.desktop_windows_outlined, 'Use desktop layout'),
      ('density', Icons.table_rows_outlined, compact ? 'Comfortable Rows' : 'Dense Rows'),
      ('print_mode', Icons.print_outlined, direct ? 'Direct Print' : 'On Screen (PDF)'),
      ('open_theme', Icons.palette_outlined, 'Theme · $theme'),
      ('switch_company', Icons.swap_horiz_rounded, 'Switch Company'),
      ('change_password', Icons.lock_reset_rounded, 'Change Password'),
      if (native) ('offline_settings', Icons.cloud_off_outlined, 'Offline Data'),
      ('app_logs', Icons.article_outlined, 'View Logs'),
      ('logout', Icons.logout_rounded, 'Sign Out'),
    ];
    return [
      PopupMenuItem(
          enabled: false,
          child: Padding(
              padding: const EdgeInsets.symmetric(vertical: MobileUi.sm),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(session.fullName,
                    style: type.titleSmall?.copyWith(color: MobileUi.ink, fontWeight: FontWeight.bold)),
                Text('@${session.username}', style: type.bodySmall?.copyWith(color: MobileUi.muted)),
                Text(session.companyName, style: type.bodyMedium?.copyWith(color: MobileUi.green)),
              ]))),
      for (final item in actions) ...[
        if (item == actions.first || item.$1 == 'switch_company' || item.$1 == 'logout')
          const PopupMenuDivider(),
        PopupMenuItem(
            value: item.$1,
            child: Row(children: [
              Icon(item.$2,
                  size: MobileUi.icon, color: item.$1 == 'logout' ? MobileUi.warning : MobileUi.green),
              const SizedBox(width: MobileUi.md),
              Expanded(
                  child: Text(item.$3,
                      style: type.bodyMedium
                          ?.copyWith(color: item.$1 == 'logout' ? MobileUi.warning : MobileUi.ink))),
            ])),
      ],
    ];
  }
}

class MobileDirectoryBar extends StatelessWidget {
  const MobileDirectoryBar({super.key, required this.onMenu});
  final VoidCallback onMenu;
  @override
  Widget build(BuildContext context) {
    final home = GoRouterState.of(context).uri.path == RouteNames.dashboard;
    return Material(
      color: Colors.white,
      shape: const Border(top: BorderSide(color: MobileUi.border)),
      child: SafeArea(
          top: false,
          child: Row(children: [
            _Destination(
                label: 'Home',
                icon: home ? Icons.home_rounded : Icons.home_outlined,
                selected: home,
                onTap: () {
                  if (!home) {
                    context.go(RouteNames.dashboard);
                  } else {
                    final controller = PrimaryScrollController.maybeOf(context);
                    if (controller != null && controller.hasClients) {
                      controller.animateTo(0, duration: MobileUi.transition, curve: Curves.easeOut);
                    }
                  }
                }),
            _Destination(
                label: 'Favorites',
                icon: Icons.star_outline_rounded,
                onTap: () => openTaskFinder(context, favorites: true)),
            _Destination(label: 'Search', icon: Icons.search_rounded, onTap: () => openTaskFinder(context)),
            _Destination(label: 'Menu', icon: Icons.grid_view_rounded, onTap: onMenu),
          ])),
    );
  }
}

class _Destination extends StatelessWidget {
  const _Destination({required this.label, required this.icon, required this.onTap, this.selected = false});
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool selected;
  @override
  Widget build(BuildContext context) {
    final color = selected ? MobileUi.green : MobileUi.muted;
    final compact = MediaQuery.sizeOf(context).height < DirectoryStyle.compactHeight &&
        MediaQuery.sizeOf(context).width >= DirectoryStyle.sheetWidth;
    final items = <Widget>[
      DecoratedBox(
        decoration: BoxDecoration(
            color: selected ? MobileUi.mint : Colors.transparent, borderRadius: MobileUi.sheetCorners),
        child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: MobileUi.md, vertical: MobileUi.xs),
            child: Icon(icon, color: color, size: MobileUi.xl)),
      ),
      Text(label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context)
              .textTheme
              .labelMedium
              ?.copyWith(color: color, fontWeight: selected ? FontWeight.bold : FontWeight.w500)),
    ];
    return Expanded(
        child: Semantics(
            selected: selected,
            button: true,
            child: InkWell(
              onTap: onTap,
              child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: MobileUi.sm),
                  child: compact
                      ? Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [items.first, Flexible(child: items.last)])
                      : Column(mainAxisSize: MainAxisSize.min, children: items)),
            )));
  }
}

Future<void> openTaskFinder(BuildContext context, {bool favorites = false}) => showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: MobileUi.canvas,
      constraints: const BoxConstraints(maxWidth: DirectoryStyle.sheetWidth),
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(MobileUi.sheetRadius))),
      builder: (_) => _TaskFinder(favorites: favorites),
    );

class _TaskFinder extends ConsumerStatefulWidget {
  const _TaskFinder({required this.favorites});
  final bool favorites;
  @override
  ConsumerState<_TaskFinder> createState() => _TaskFinderState();
}

class _TaskFinderState extends ConsumerState<_TaskFinder> {
  final _search = TextEditingController();
  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final menu = ref.watch(menuProvider);
    final favorites = widget.favorites;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
          top: false,
          child: FractionallySizedBox(
              heightFactor: 0.94,
              child: ValueListenableBuilder(
                valueListenable: _search,
                builder: (context, value, _) {
                  final query = value.text.trim().toLowerCase();
                  final sections = <Widget>[];
                  for (final m in menu) {
                    final matches = [
                      for (final g in m.groups)
                        for (final f in g.features)
                          if ((!favorites || f.isFavorite) && f.featureName.toLowerCase().contains(query)) f,
                    ];
                    if (matches.isNotEmpty) {
                      sections.add(_TaskSection(
                          key: ValueKey(m.moduleCode), name: m.moduleName, features: matches, overlay: true));
                    }
                  }
                  return _FinderBody(
                    favorites: favorites,
                    controller: _search,
                    sections: sections,
                    empty: query.isNotEmpty
                        ? 'No matching screens.'
                        : favorites
                            ? 'Tap the star beside a screen to add it to Favorites.'
                            : 'No screens available.',
                  );
                },
              ))),
    );
  }
}

class _FinderBody extends StatelessWidget {
  const _FinderBody(
      {required this.favorites, required this.controller, required this.sections, required this.empty});
  final bool favorites;
  final TextEditingController controller;
  final List<Widget> sections;
  final String empty;
  @override
  Widget build(BuildContext context) {
    final short = MediaQuery.sizeOf(context).height - MediaQuery.viewInsetsOf(context).bottom <
        DirectoryStyle.compactHeight;
    final search = _TaskSearch(
        controller: controller,
        autofocus: !favorites,
        hint: favorites ? 'Search favorites' : 'Search screens and reports');
    final close = IconButton(
        tooltip: 'Close', onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded));
    return Padding(
      padding: const EdgeInsets.fromLTRB(MobileUi.edge, MobileUi.md, MobileUi.edge, 0),
      child: Column(children: [
        if (short)
          Row(children: [Expanded(child: search), close])
        else ...[DirectoryHeading(favorites ? 'Favorites' : 'Search', action: close), search],
        Expanded(
            child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.only(bottom: MobileUi.edge),
          children: sections.isEmpty
              ? [DirectoryNotice(empty, onReset: controller.text.isEmpty ? null : controller.clear)]
              : sections,
        )),
      ]),
    );
  }
}

class MobileMenuDrawer extends ConsumerWidget {
  const MobileMenuDrawer({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final menu = ref.watch(menuProvider);
    final session = ref.watch(sessionProvider);
    final type = Theme.of(context).textTheme;
    return Drawer(
      width: (MediaQuery.sizeOf(context).width - MobileUi.xxl).clamp(0.0, DirectoryStyle.drawerWidth),
      backgroundColor: MobileUi.canvas,
      surfaceTintColor: Colors.transparent,
      elevation: 2,
      child: SafeArea(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
            padding: const EdgeInsets.fromLTRB(MobileUi.edge, MobileUi.md, MobileUi.sm, MobileUi.sm),
            child: Row(children: [
              Expanded(
                  child: Text(session?.companyName ?? 'Menu',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: type.titleMedium?.copyWith(fontWeight: FontWeight.bold, color: MobileUi.ink))),
              IconButton(
                  tooltip: 'Close menu',
                  icon: const Icon(Icons.close_rounded, color: MobileUi.ink),
                  onPressed: () => Scaffold.of(context).closeDrawer()),
            ])),
        const Divider(height: 1, color: MobileUi.border),
        Expanded(
            child: ListView(padding: const EdgeInsets.all(MobileUi.md), children: [
          ListTile(
              leading: const Icon(Icons.home_outlined, color: MobileUi.green),
              title: Text('Home', style: type.titleSmall?.copyWith(color: MobileUi.ink)),
              onTap: () => _open(context, RouteNames.dashboard, overlay: true)),
          if (menu.isEmpty) const DirectoryNotice('No modules available.'),
          for (final m in menu) _DrawerModule(key: ValueKey(m.moduleCode), module: m),
        ])),
      ])),
    );
  }
}

class _DrawerModule extends StatelessWidget {
  const _DrawerModule({super.key, required this.module});
  final MenuModule module;
  @override
  Widget build(BuildContext context) {
    final groups = module.groups.where((g) => g.features.isNotEmpty);
    final type = Theme.of(context).textTheme;
    final (ink, tint) = DirectoryStyle.tint(module.moduleCode);
    return Padding(
      padding: const EdgeInsets.only(bottom: MobileUi.sm),
      child: DirectoryCard(
          child: ExpansionTile(
        enabled: groups.isNotEmpty,
        key: PageStorageKey(module.moduleCode),
        tilePadding: const EdgeInsets.symmetric(horizontal: MobileUi.md),
        shape: const Border(),
        collapsedShape: const Border(),
        iconColor: MobileUi.green,
        collapsedIconColor: MobileUi.muted,
        leading: CircleAvatar(
            backgroundColor: tint, foregroundColor: ink, child: Icon(DirectoryStyle.icon(module.moduleCode))),
        title: Text(module.moduleName,
            style: type.titleSmall?.copyWith(color: MobileUi.ink, fontWeight: FontWeight.bold)),
        children: [
          ListTile(
              title:
                  Text('Open ${module.moduleName}', style: type.titleSmall?.copyWith(color: MobileUi.green)),
              trailing: const Icon(Icons.arrow_forward_rounded, color: MobileUi.green),
              onTap: () => _open(context, RouteNames.modulePath(module.moduleCode), overlay: true)),
          for (final g in groups) ...[
            ListTile(
                tileColor: MobileUi.soft,
                title: Text(g.groupName,
                    style: type.labelLarge?.copyWith(color: MobileUi.green, fontWeight: FontWeight.bold)),
                trailing: const Icon(Icons.chevron_right_rounded, color: MobileUi.green),
                onTap: () => _open(context, RouteNames.groupPath(g.groupCode), overlay: true)),
            for (final f in g.features)
              DirectoryTask(key: ValueKey((g.groupCode, f.featureCode)), feature: f, overlay: true),
          ],
        ],
      )),
    );
  }
}
