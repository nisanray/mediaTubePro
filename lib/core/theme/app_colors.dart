import 'package:flutter/material.dart';
import 'package:get/get.dart';

class AppColors {
  static bool get isDark => Get.isDarkMode;

  // Brand & Primary
  static Color get primary => isDark ? const Color(0xFF3b99fc) : const Color(0xFF0058bc);
  static Color get onPrimary => const Color(0xFFffffff);
  static Color get primaryContainer => isDark ? const Color(0xFF1c75dd) : const Color(0xFF0070eb);
  static Color get onPrimaryContainer => const Color(0xFFfefcff);
  static Color get surfaceTint => isDark ? const Color(0xFF3b99fc) : const Color(0xFF005bc1);

  // Surface & Background Layers (Crucial for the macOS depth)
  static Color get background => isDark ? const Color(0xFF161617) : const Color(0xFFf9f9fb);
  static Color get onBackground => isDark ? const Color(0xFFf5f5f7) : const Color(0xFF1a1c1d);

  static Color get surface => isDark ? const Color(0xFF1e1e1f) : const Color(0xFFf9f9fb);
  static Color get surfaceDim => isDark ? const Color(0xFF121212) : const Color(0xFFd9dadc);
  static Color get surfaceBright => isDark ? const Color(0xFF2c2c2d) : const Color(0xFFf9f9fb);

  static Color get surfaceContainerLowest => isDark ? const Color(0xFF161617) : const Color(0xFFffffff);
  static Color get surfaceContainerLow => isDark ? const Color(0xFF232324) : const Color(0xFFf3f3f5);
  static Color get surfaceContainer => isDark ? const Color(0xFF2c2c2e) : const Color(0xFFeeeef0);
  static Color get surfaceContainerHigh => isDark ? const Color(0xFF3a3a3c) : const Color(0xFFe8e8ea);
  static Color get surfaceContainerHighest => isDark ? const Color(0xFF48484a) : const Color(0xFFe2e2e4);

  // Text & Outline
  static Color get onSurface => isDark ? const Color(0xFFf5f5f7) : const Color(0xFF1a1c1d);
  static Color get onSurfaceVariant => isDark ? const Color(0xFFa1a1a6) : const Color(0xFF414755);
  static Color get outline => isDark ? const Color(0xFF515156) : const Color(0xFF717786);
  static Color get outlineVariant => isDark ? const Color(0xFF3e3e42) : const Color(0xFFc1c6d7);

  // Semantic Status Colors
  static Color get success => isDark ? const Color(0xFF30D158) : const Color(0xFF34C759);
  static Color get error => isDark ? const Color(0xFFff453a) : const Color(0xFFba1a1a);
  static Color get onError => const Color(0xFFffffff);
  static Color get errorContainer => isDark ? const Color(0xFF4a0e0e) : const Color(0xFFffdad6);
  static Color get onErrorContainer => isDark ? const Color(0xFFffdad6) : const Color(0xFF93000a);

  // Secondary & Tertiary
  static Color get secondary => isDark ? const Color(0xFF8e8e93) : const Color(0xFF5d5e63);
  static Color get secondaryContainer => isDark ? const Color(0xFF3a3a3c) : const Color(0xFFe0dfe4);
  static Color get tertiary => isDark ? const Color(0xFFff9f0a) : const Color(0xFF9e3d00);
  static Color get tertiaryContainer => isDark ? const Color(0xFFac4c00) : const Color(0xFFc64f00);
  static Color get onTertiaryContainer => const Color(0xFFffffff);
}
