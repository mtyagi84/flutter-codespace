import 'package:flutter/material.dart';
import '../utils/responsive.dart';
import 'mobile_ui.dart';

/// The navigator's dialogs, date pickers and menus inherit the document theme.
class MobileDocumentTheme extends StatelessWidget {
  const MobileDocumentTheme({super.key, required this.enabled, required this.child});
  final bool enabled;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context);
    final active = enabled && Responsive.isMobile(context);
    return Theme(data: active ? _document(base) : base, child: child);
  }

  static ThemeData _document(ThemeData base) {
    final type = base.textTheme.apply(bodyColor: MobileUi.ink, displayColor: MobileUi.pine);
    const button = RoundedRectangleBorder(borderRadius: MobileUi.fieldCorners);
    final scheme = base.colorScheme.copyWith(
      primary: MobileUi.green,
      onPrimary: Colors.white,
      secondary: MobileUi.green,
      primaryContainer: MobileUi.mint,
      onPrimaryContainer: MobileUi.pine,
      secondaryContainer: MobileUi.mint,
      onSecondaryContainer: MobileUi.pine,
      surface: Colors.white,
      onSurface: MobileUi.ink,
      onSurfaceVariant: MobileUi.muted,
      error: MobileUi.warning,
      surfaceTint: Colors.transparent,
    );
    return base.copyWith(
      colorScheme: scheme,
      textTheme: type,
      dialogTheme: DialogThemeData(
        backgroundColor: Colors.white,
        elevation: 2,
        shape: const RoundedRectangleBorder(borderRadius: MobileUi.sheetCorners),
        insetPadding: const EdgeInsets.all(MobileUi.edge),
        titleTextStyle: type.titleLarge?.copyWith(color: MobileUi.pine, fontWeight: FontWeight.bold),
        contentTextStyle: type.bodyMedium?.copyWith(height: 1.4, color: MobileUi.ink),
      ),
      textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: MobileUi.green)),
      filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
              backgroundColor: MobileUi.green,
              foregroundColor: Colors.white,
              shape: button,
              minimumSize: const Size(MobileUi.target, MobileUi.target))),
      inputDecorationTheme: base.inputDecorationTheme.copyWith(
          focusedBorder: const OutlineInputBorder(
              borderRadius: MobileUi.fieldCorners, borderSide: BorderSide(color: MobileUi.green))),
      textSelectionTheme: const TextSelectionThemeData(
          cursorColor: MobileUi.green, selectionColor: MobileUi.mint, selectionHandleColor: MobileUi.green),
    );
  }
}
