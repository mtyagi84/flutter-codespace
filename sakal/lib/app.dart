import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/config/app_config.dart';
import 'core/providers/session_provider.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/theme_presets.dart';

class SakalApp extends ConsumerWidget {
  const SakalApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Keep sessionNotifier in sync with sessionProvider so GoRouter's
    // refreshListenable fires on every login and logout.
    ref.listen(sessionProvider, (_, next) {
      sessionNotifier.value = next;
    });
    final activePreset = ref.watch(themePresetProvider);
    return MaterialApp.router(
      // Browser tab / OS window title. The product was renamed SAKAL ->
      // LiteLink ERP (2026-12-11) -- every in-app brand string now flows
      // from AppConfig.appName/shortName (see that file's own header
      // comment), so this is just the normal consumer, not a special-case
      // override anymore. The handful of native shell files (Android/iOS/
      // Windows app name, web manifest) that can't read a Dart constant at
      // build time are listed in CLAUDE.md's "Rebranding" section.
      title: AppConfig.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.forPreset(ThemePresetConfig.all[activePreset]!),
      routerConfig: appRouter,
    );
  }
}
