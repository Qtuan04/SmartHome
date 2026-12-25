import 'package:flutter/material.dart';

/// Shared colors for the controller and its read-only admin view.
abstract final class HomePalette {
  static const background = Color(0xFF0B0F14);
  static const lightBackground = Color(0xFFF1F5F9);
  static const surface = Color(0xFF131A22);
  static const sidebar = Color(0xFF10171E);
  static const border = Color(0xFF24303D);
  static const accent = Color(0xFF2DD4BF);
  static const muted = Color(0xFFA3AFBD);

  static Color device(String key, {required bool light}) => switch (key) {
    'light' => light ? const Color(0xFFD97706) : const Color(0xFFFBBF24),
    'fan' => light ? const Color(0xFF0284C7) : const Color(0xFF38BDF8),
    'porch_light' => light ? const Color(0xFFEA580C) : const Color(0xFFFB923C),
    _ => light ? const Color(0xFF7C3AED) : const Color(0xFFA78BFA),
  };
}
