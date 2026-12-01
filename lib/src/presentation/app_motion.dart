import 'package:flutter/material.dart';

/// Motion values shared by bounded UI surfaces.
///
/// Keep keyboard and scroll layout changes outside these animations. Those
/// paths are intentionally immediate so IME transitions stay responsive on
/// lower-end Android devices and mobile Safari.
abstract final class AppMotion {
  static const fast = Duration(milliseconds: 160);
  static const standard = Duration(milliseconds: 220);
  static const expand = Duration(milliseconds: 260);
  static const enter = Duration(milliseconds: 280);

  static const curve = Curves.easeOutCubic;
  static const curveInOut = Curves.easeInOutCubic;
  static const enterOffset = Offset(0, .02);
}
