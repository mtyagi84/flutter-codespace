part of 'dashboard_screen.dart';

class _MobileHome extends StatelessWidget {
  const _MobileHome(
      {required this.session,
      required this.greeting,
      required this.menu,
      required this.favorites,
      required this.notifications,
      required this.pending,
      required this.loading,
      required this.failed,
      required this.refresh});
  final UserSession session;
  final String greeting;
  final List<MenuModule> menu;
  final List<MenuFeature> favorites;
  final List<AppNotification> notifications;
  final List<_PendingAction> pending;
  final bool loading, failed;
  final Future<void> Function() refresh;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= DirectoryStyle.sheetWidth;
    final shortcuts = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const DirectoryHeading('Quick access'),
      const SizedBox(height: MobileUi.md),
      _ModuleGrid(menu: menu),
      if (favorites.isNotEmpty) _HomeFavorites(favorites: favorites),
    ]);
    final work = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _PendingPanel(pending: pending, loading: loading, failed: failed, refresh: refresh),
      const SizedBox(height: MobileUi.xl),
      _RecentPanel(notifications: notifications),
      const SizedBox(height: MobileUi.xl),
      const _UsefulLinks(),
    ]);
    return SafeArea(
        top: false,
        bottom: false,
        child: RefreshIndicator(
          color: MobileUi.green,
          onRefresh: refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.zero,
            children: [
              _HomeBanner(greeting: greeting, session: session),
              Center(
                  child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: DirectoryStyle.maxWidth),
                child: Padding(
                    padding: const EdgeInsets.all(MobileUi.edge),
                    child: wide
                        ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Expanded(child: shortcuts),
                            const SizedBox(width: MobileUi.xl),
                            Expanded(child: work),
                          ])
                        : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            shortcuts,
                            const SizedBox(height: MobileUi.xl),
                            work,
                          ])),
              )),
            ],
          ),
        ));
  }
}

class _HomeBanner extends StatelessWidget {
  const _HomeBanner({required this.greeting, required this.session});
  final String greeting;
  final UserSession session;
  static const artWidth = 136.0;
  static const artHeight = 116.0;
  @override
  Widget build(BuildContext context) {
    final type = Theme.of(context).textTheme;
    final compact = MediaQuery.sizeOf(context).height < DirectoryStyle.compactHeight;
    final name = session.fullName.trim().split(RegExp(r'\s+')).first;
    final offline = session.offlineMode;
    return Container(
      decoration: const BoxDecoration(
          color: MobileUi.pine,
          borderRadius: BorderRadius.vertical(bottom: Radius.circular(MobileUi.sheetRadius))),
      child: Center(
          child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: DirectoryStyle.maxWidth),
        child: LayoutBuilder(builder: (context, box) {
          final art = box.maxWidth >= 360 && !compact && MediaQuery.textScalerOf(context).scale(16) <= 20;
          return Padding(
            padding: EdgeInsets.fromLTRB(
                MobileUi.edge, compact ? 0 : MobileUi.md, MobileUi.lg, compact ? MobileUi.md : MobileUi.edge),
            child: Row(children: [
              Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(MaterialLocalizations.of(context).formatMediumDate(DateTime.now()),
                    style: type.bodyMedium?.copyWith(color: MobileUi.mint)),
                const SizedBox(height: MobileUi.xs),
                Text(name.isEmpty ? greeting : '$greeting, $name',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: type.headlineSmall
                        ?.copyWith(color: Colors.white, fontWeight: FontWeight.bold, height: 1.16)),
                if (!compact) ...[
                  const SizedBox(height: MobileUi.md),
                  _ConnectionStatus(offline: offline),
                ],
              ])),
              if (art) const CustomPaint(size: Size(artWidth, artHeight), painter: _Storefront()),
              if (compact) Flexible(child: _ConnectionStatus(offline: offline)),
            ]),
          );
        }),
      )),
    );
  }
}

class _ConnectionStatus extends ConsumerWidget {
  const _ConnectionStatus({required this.offline});
  final bool offline;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = kIsWeb ? null : ref.watch(pendingSyncCountProvider).asData?.value;
    final state = offline ? 'Offline' : 'Online';
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(offline ? Icons.cloud_off_rounded : Icons.cloud_done_outlined,
          color: offline ? DirectoryStyle.sand : MobileUi.lime, size: MobileUi.icon),
      const SizedBox(width: MobileUi.sm),
      Flexible(
          child: Text(count == null ? state : count > 0 ? '$state · $count pending sync' : '$state · All synced',
              style: Theme.of(context).textTheme.labelLarge?.copyWith(color: Colors.white))),
    ]);
  }
}

/// Decorative storefront. All geometry is in the illustration's 136 × 116 view box.
class _Storefront extends CustomPainter {
  const _Storefront();
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..strokeCap = StrokeCap.round;
    void shape(double l, double t, double w, double h, double r, Color c) {
      canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(l, t, w, h), Radius.circular(r)), paint..color = c);
    }

    const light = MobileUi.mint, dark = MobileUi.pine, accent = MobileUi.lime;
    final leaf = Color.lerp(dark, accent, .45)!;
    canvas.drawCircle(const Offset(70, 58), 54, paint..color = Colors.white.withValues(alpha: .065));
    shape(8, 100, 120, 2, 1, leaf);
    shape(30, 42, 80, 58, 3, light);
    shape(35, 57, 37, 32, 3, MobileUi.green);
    shape(40, 62, 27, 19, 2, dark);
    shape(80, 57, 24, 43, 2, MobileUi.green);
    shape(84, 61, 16, 22, 2, dark);
    shape(84, 86, 4, 2, 1, accent);
    shape(37, 17, 66, 13, 4, light);
    shape(48, 22, 43, 3, 1, MobileUi.green);
    for (int i = 0; i < 7; i++) {
      final x = 35 + i * 10.0, bottom = 21 + i * 14.0;
      canvas.drawPath(
          Path()
            ..moveTo(x, 29)
            ..lineTo(x + 10, 29)
            ..lineTo(bottom + 14, 43)
            ..quadraticBezierTo(bottom + 7, 57, bottom, 43)
            ..close(),
          paint..color = i.isEven ? accent : leaf);
    }
    for (final p in [const Offset(13, 30), const Offset(118, 17), const Offset(127, 63)]) {
      canvas.drawPath(
          Path()
            ..moveTo(p.dx, p.dy - 5)
            ..lineTo(p.dx + 1.5, p.dy - 1.5)
            ..lineTo(p.dx + 5, p.dy)
            ..lineTo(p.dx + 1.5, p.dy + 1.5)
            ..lineTo(p.dx, p.dy + 5)
            ..lineTo(p.dx - 1.5, p.dy + 1.5)
            ..lineTo(p.dx - 5, p.dy)
            ..lineTo(p.dx - 1.5, p.dy - 1.5)
            ..close(),
          paint..color = accent);
    }
    shape(111, 88, 14, 12, 3, leaf);
    canvas.drawOval(const Rect.fromLTWH(116, 68, 9, 20), paint..color = accent);
    canvas.drawOval(const Rect.fromLTWH(110, 77, 8, 11), paint..color = light);
    shape(17, 85, 19, 15, 2, leaf);
    shape(24, 85, 4, 6, 1, accent);
    shape(42, 74, 6, 7, 1, accent);
    shape(51, 70, 5, 11, 1, leaf);
    shape(59, 67, 5, 14, 1, light);
  }

  @override
  bool shouldRepaint(_Storefront oldDelegate) => false;
}

class _ModuleGrid extends StatelessWidget {
  const _ModuleGrid({required this.menu});
  final List<MenuModule> menu;
  @override
  Widget build(BuildContext context) {
    if (menu.isEmpty) return const DirectoryCard(child: DirectoryNotice('No modules available.'));
    return LayoutBuilder(builder: (context, box) {
      final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
      final columns = ((box.maxWidth + MobileUi.sm) / (DirectoryStyle.tileWidth * scale.clamp(1, 2)))
          .floor()
          .clamp(1, menu.length.clamp(1, 3));
      return Column(children: [
        for (int i = 0; i < menu.length; i += columns) ...[
          if (i > 0) const SizedBox(height: MobileUi.md),
          IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (int j = 0; j < columns; j++) ...[
              if (j > 0) const SizedBox(width: MobileUi.md),
              Expanded(
                  child: i + j < menu.length ? _ModuleTile(module: menu[i + j]) : const SizedBox.shrink()),
            ],
          ])),
        ],
      ]);
    });
  }
}

class _ModuleTile extends StatelessWidget {
  const _ModuleTile({required this.module});
  final MenuModule module;
  @override
  Widget build(BuildContext context) {
    final (ink, background) = DirectoryStyle.tint(module.moduleCode);
    final enabled = module.groups.any((g) => g.features.isNotEmpty);
    return DirectoryCard(
        child: InkWell(
      key: ValueKey('module-${module.moduleCode}'),
      onTap: enabled ? () => context.go(RouteNames.modulePath(module.moduleCode)) : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: MobileUi.xs, vertical: MobileUi.md),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Container(
            width: MobileUi.target,
            height: MobileUi.target,
            decoration: BoxDecoration(
                color: enabled ? background : MobileUi.canvas, borderRadius: MobileUi.cardCorners),
            child: Icon(DirectoryStyle.icon(module.moduleCode),
                size: MobileUi.xl, color: enabled ? ink : MobileUi.muted),
          ),
          const SizedBox(height: MobileUi.sm),
          Text(module.moduleName,
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context)
                  .textTheme
                  .titleSmall
                  ?.copyWith(fontWeight: FontWeight.w600, color: enabled ? MobileUi.ink : MobileUi.muted)),
        ]),
      ),
    ));
  }
}

class _HomeFavorites extends StatelessWidget {
  const _HomeFavorites({required this.favorites});
  final List<MenuFeature> favorites;
  @override
  Widget build(BuildContext context) => Column(children: [
        const SizedBox(height: MobileUi.md),
        DirectoryHeading('Favorites',
            action: TextButton(
                onPressed: () => openTaskFinder(context, favorites: true),
                child: const Text('View all', style: TextStyle(color: MobileUi.green)))),
        DirectoryCard(
            child: Column(children: [
          for (final f in favorites.take(3)) DirectoryTask(key: ValueKey(f.featureCode), feature: f),
        ])),
      ]);
}

class _PendingPanel extends StatelessWidget {
  const _PendingPanel(
      {required this.pending, required this.failed, required this.loading, required this.refresh});
  final List<_PendingAction> pending;
  final bool failed, loading;
  final Future<void> Function() refresh;
  @override
  Widget build(BuildContext context) {
    final type = Theme.of(context).textTheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const DirectoryHeading('Pending actions'),
      const SizedBox(height: MobileUi.md),
      DirectoryCard(
          child: AnimatedSwitcher(
        duration: MobileUi.transition,
        child: loading
            ? const Padding(
                padding: EdgeInsets.all(MobileUi.edge),
                child: LinearProgressIndicator(
                    color: MobileUi.green,
                    backgroundColor: MobileUi.soft,
                    semanticsLabel: 'Loading pending actions'))
            : failed
                ? ListTile(
                    leading: const Icon(Icons.cloud_off_outlined, color: MobileUi.muted),
                    title:
                        Text('Couldn’t load actions', style: type.bodyMedium?.copyWith(color: MobileUi.ink)),
                    trailing: IconButton(
                        tooltip: 'Retry',
                        onPressed: refresh,
                        icon: const Icon(Icons.refresh, color: MobileUi.green)))
                : pending.isEmpty
                    ? const _QuietRow(icon: Icons.check_circle_outline_rounded, label: 'You’re all caught up')
                    : Column(children: [
                        for (final a in pending)
                          ListTile(
                            leading: const Icon(Icons.fact_check_outlined, color: MobileUi.green),
                            title:
                                Text(a.documentType, style: type.titleSmall?.copyWith(color: MobileUi.ink)),
                            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                              DecoratedBox(
                                  decoration: const BoxDecoration(
                                      color: DirectoryStyle.sand, borderRadius: MobileUi.fieldCorners),
                                  child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: MobileUi.md, vertical: MobileUi.xs),
                                      child: Text('${a.pendingCount}',
                                          style: type.labelLarge?.copyWith(color: DirectoryStyle.sun)))),
                              const Icon(Icons.chevron_right, color: MobileUi.muted),
                            ]),
                            onTap: () => context.go(a.route),
                          ),
                      ]),
      )),
    ]);
  }
}

class _QuietRow extends StatelessWidget {
  const _QuietRow({required this.icon, required this.label});
  final IconData icon;
  final String label;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(MobileUi.lg),
        child: Row(children: [
          Icon(icon, color: MobileUi.green),
          const SizedBox(width: MobileUi.md),
          Expanded(
              child: Text(label,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: MobileUi.muted))),
        ]),
      );
}

class _RecentPanel extends ConsumerWidget {
  const _RecentPanel({required this.notifications});
  final List<AppNotification> notifications;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final type = Theme.of(context).textTheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const DirectoryHeading('Recent activity'),
      const SizedBox(height: MobileUi.md),
      DirectoryCard(
          child: notifications.isEmpty
              ? const _QuietRow(icon: Icons.history_rounded, label: 'No recent activity')
              : Column(children: [
                  for (final n in notifications.take(8))
                    ListTile(
                      leading: Icon(
                          n.isRead ? Icons.notifications_none_rounded : Icons.notifications_active_outlined,
                          color: n.isRead ? MobileUi.muted : MobileUi.green),
                      title: Text(n.title, style: type.titleSmall?.copyWith(color: MobileUi.ink)),
                      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        if (n.message != null)
                          Text(n.message!, style: type.bodyMedium?.copyWith(color: MobileUi.muted)),
                        Text(relativeTime(n.createdAt),
                            style: type.bodySmall?.copyWith(color: MobileUi.muted)),
                      ]),
                      onTap: () {
                        if (!n.isRead) ref.read(notificationProvider.notifier).markRead(n.id);
                        if (n.linkRoute != null) context.go(n.linkRoute!);
                      },
                    ),
                ])),
    ]);
  }
}

class _UsefulLinks extends StatelessWidget {
  const _UsefulLinks();
  @override
  Widget build(BuildContext context) {
    const links = [
      (Icons.cloud_sync_outlined, 'Manage offline data', RouteNames.offlineSettings),
      (Icons.article_outlined, 'View logs', RouteNames.appLogs),
      (Icons.lock_reset_rounded, 'Change password', RouteNames.changePassword),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const DirectoryHeading('Helpful links'),
      const SizedBox(height: MobileUi.md),
      DirectoryCard(
          child: Column(children: [
        for (final link in links)
          ListTile(
            leading: Icon(link.$1, color: MobileUi.green),
            title:
                Text(link.$2, style: Theme.of(context).textTheme.titleSmall?.copyWith(color: MobileUi.ink)),
            trailing: const Icon(Icons.chevron_right_rounded, color: MobileUi.muted),
            onTap: () => context.go(link.$3),
          ),
      ])),
    ]);
  }
}
