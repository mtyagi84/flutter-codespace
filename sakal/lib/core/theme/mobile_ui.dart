import 'package:flutter/material.dart';

/// Shared by the mobile surfaces only. Desktop still uses the selected preset.
abstract final class MobileUi {
  static const pine = Color(0xff063e36),
      ink = Color(0xff103930),
      muted = Color(0xff506e66),
      green = Color(0xff056453),
      mint = Color(0xffddf4e9),
      lime = Color(0xffc1f889),
      border = Color(0xffdce9e3),
      canvas = Color(0xfff5f8f7),
      soft = Color(0xffe6f1ed),
      warning = Color(0xff972e36),
      warningBg = Color(0xffffeeee);
  static const double xs = 4,
      sm = 8,
      md = 12,
      lg = 16,
      edge = 20,
      xl = 24,
      xxl = 32,
      target = 48,
      fieldRadius = 12,
      cardRadius = 16,
      sheetRadius = 24,
      icon = 20,
      smallIcon = 16;
  static const transition = Duration(milliseconds: 180);
  static const fieldCorners = BorderRadius.all(Radius.circular(fieldRadius));
  static const cardCorners = BorderRadius.all(Radius.circular(cardRadius));
  static const sheetCorners = BorderRadius.all(Radius.circular(sheetRadius));
}
