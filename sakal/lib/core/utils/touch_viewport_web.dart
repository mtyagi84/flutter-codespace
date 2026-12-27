import 'dart:async';
import 'dart:js_interop';
import 'dart:ui' show FlutterView, VoidCallback;

import 'package:web/web.dart' as web;

// Chrome's desktop view can report a Linux desktop on a tablet.
// A keyboard or touch support alone is insufficient to change laptop layout.
bool get touchTablet {
  final browser = web.window.navigator;
  if (browser.maxTouchPoints < 2) return false;
  final agent = browser.userAgent;
  if (RegExp(r'Android|HarmonyOS|HUAWEI|MatePad', caseSensitive: false).hasMatch(agent)) {
    return true;
  }
  return agent.contains('Linux') && web.window.matchMedia('(pointer: coarse)').matches;
}

/// Recheck the size used by Flutter Web after Safari's controls settle.
/// Leave the inner Flutter scroll positions, focused inputs and zoom alone.
VoidCallback watchRotation(FlutterView view) {
  final window = web.window;
  final viewport = window.visualViewport;
  if (viewport == null) return () {};
  Timer? timer;
  bool notifying = false;
  void settle() {
    final root = web.document.documentElement;
    var focused = web.document.activeElement;
    while (focused?.shadowRoot?.activeElement != null) {
      focused = focused!.shadowRoot!.activeElement;
    }
    if (root == null || viewport.scale != 1 ||
        focused?.matches('input, textarea, [contenteditable="true"]') == true) {
      return;
    }
    if (window.scrollX != 0 || window.scrollY != 0) {
      window.scrollTo(0.toJS, 0);
    }
    final logical = view.physicalSize / view.devicePixelRatio;
    if ((logical.width - root.clientWidth).abs() <= 1 &&
        (logical.height - root.clientHeight).abs() <= 1) {
      return;
    }
    notifying = true;
    try {
      viewport.dispatchEvent(web.Event('resize'));
    } finally {
      notifying = false;
    }
  }

  void schedule(web.Event event) {
    if (notifying) return;
    timer?.cancel();
    timer = Timer(const Duration(milliseconds: 250), settle);
  }
  final listener = schedule.toJS;
  window.addEventListener('orientationchange', listener);
  window.addEventListener('resize', listener);
  viewport.addEventListener('resize', listener);
  web.document.addEventListener('focusout', listener);
  return () {
    timer?.cancel();
    window.removeEventListener('orientationchange', listener);
    window.removeEventListener('resize', listener);
    viewport.removeEventListener('resize', listener);
    web.document.removeEventListener('focusout', listener);
  };
}
