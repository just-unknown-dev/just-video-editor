import 'package:flutter/material.dart';

/// Colours used across the editor (dark, content-first).
abstract final class Palette {
  static const background = Color(0xFF0E0F13);
  static const surface = Color(0xFF16181D);
  static const surfaceHigh = Color(0xFF1F2229);
  static const outline = Color(0xFF2C3038);
  static const accent = Color(0xFF7C5CFF);
  static const accentSoft = Color(0xFF3A2F7A);
  static const playhead = Color(0xFFFFFFFF);
  static const snap = Color(0xFFFFC53D);
  static const textMuted = Color(0xFF9AA0AC);

  static const videoClip = Color(0xFF2B3A55);
  static const overlayClip = Color(0xFF4A3473);
  static const audioClip = Color(0xFF0F6B5F);
  static const audioWave = Color(0xFF3DDBC4);
  static const textClip = Color(0xFF8A4B12);
  static const stickerClip = Color(0xFF7A2E5C);
  static const adjustmentClip = Color(0xFF2F5A3C);
  static const selection = Color(0xFFFFFFFF);
  static const danger = Color(0xFFFF5A6A);
}

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: Palette.accent,
    brightness: Brightness.dark,
    surface: Palette.surface,
  ).copyWith(primary: Palette.accent, surface: Palette.surface);
  final base = ThemeData(useMaterial3: true, colorScheme: scheme, brightness: Brightness.dark);
  return base.copyWith(
    scaffoldBackgroundColor: Palette.background,
    appBarTheme: const AppBarTheme(
      backgroundColor: Palette.background,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Palette.surface,
      showDragHandle: true,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    ),
    dividerTheme: const DividerThemeData(color: Palette.outline, thickness: 1, space: 1),
    sliderTheme: base.sliderTheme.copyWith(
      trackHeight: 3,
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    tooltipTheme: const TooltipThemeData(waitDuration: Duration(milliseconds: 600)),
  );
}
