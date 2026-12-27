import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';

import 'touch_viewport.dart'
    if (dart.library.js_interop) 'touch_viewport_web.dart' as viewport;

/// A desktop site request can mask a tablet's mobile OS. Allow the operator
/// to choose a layout within this shell without changing other ERP routes.
class TouchLayoutScope extends StatefulWidget {
  const TouchLayoutScope({super.key, required this.enabled, required this.child});
  final bool enabled;
  final Widget child;

  static _LayoutChoice? _of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_LayoutChoice>();

  static bool active(BuildContext context) => _of(context)?.touch ?? false;

  static VoidCallback? switchAction(BuildContext context) =>
      _of(context)?.toggle;

  @override
  State<TouchLayoutScope> createState() => _TouchLayoutScopeState();
}

class _TouchLayoutScopeState extends State<TouchLayoutScope> {
  bool? _manual;
  VoidCallback? _stopSync;
  bool get _mobileOS => defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.android;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncViewport();
  }

  @override
  void didUpdateWidget(TouchLayoutScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.enabled != oldWidget.enabled) _syncViewport();
  }

  void _syncViewport() {
    if (widget.enabled && defaultTargetPlatform == TargetPlatform.iOS) {
      _stopSync ??= viewport.watchRotation(View.of(context));
    } else {
      _stopSync?.call();
      _stopSync = null;
    }
  }

  @override
  void dispose() {
    _stopSync?.call();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final touch = widget.enabled && (_mobileOS || (_manual ?? viewport.touchTablet));
    final canSwitch = widget.enabled && !_mobileOS &&
        MediaQuery.sizeOf(context).width >= Responsive._mobileBreak;
    return _LayoutChoice(
      touch: touch,
      toggle: canSwitch ? () => setState(() => _manual = !touch) : null,
      child: widget.child,
    );
  }
}

class _LayoutChoice extends InheritedWidget {
  const _LayoutChoice({required this.touch, required this.toggle, required super.child});
  final bool touch;
  final VoidCallback? toggle;

  @override
  bool updateShouldNotify(_LayoutChoice oldWidget) =>
      touch != oldWidget.touch || (toggle == null) != (oldWidget.toggle == null);
}

class Responsive {
  static const double _mobileBreak = 600;
  static const double _tabletBreak = 1024;

  static bool isMobile(BuildContext context) =>
      MediaQuery.sizeOf(context).width < _mobileBreak || TouchLayoutScope.active(context);

  static bool isTablet(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    return w >= _mobileBreak && w < _tabletBreak && !TouchLayoutScope.active(context);
  }

  static bool isDesktop(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= _tabletBreak && !TouchLayoutScope.active(context);

  static bool isTabletOrDesktop(BuildContext context) => !isMobile(context);
}
