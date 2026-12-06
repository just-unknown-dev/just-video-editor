import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// The colours of one theme, taken from the logo: coral on neutral greys.
/// Coral marks what is active (playhead, selection, the current tab, the
/// main action); everything else stays grey so the picture stands out.
@immutable
class AppPalette {
  const AppPalette({
    required this.brightness,
    required this.background,
    required this.surface,
    required this.surfaceHigh,
    required this.surfaceHigher,
    required this.outline,
    required this.outlineStrong,
    required this.text,
    required this.textMuted,
    required this.textFaint,
    required this.accent,
    required this.accentHover,
    required this.accentText,
    required this.onAccent,
    required this.accentSoft,
    required this.snap,
    required this.danger,
    required this.success,
    required this.warning,
    required this.monitor,
    required this.timeline,
    required this.lane,
    required this.laneAlt,
    required this.clipText,
    required this.videoClip,
    required this.overlayClip,
    required this.audioClip,
    required this.audioWave,
    required this.textClip,
    required this.stickerClip,
    required this.adjustmentClip,
  });

  final Brightness brightness;

  /// Behind the panels (the gaps between them).
  final Color background;

  /// Panel bodies.
  final Color surface;

  /// Panel headers, fields, hover.
  final Color surfaceHigh;

  /// Pressed and selected rows, tooltips.
  final Color surfaceHigher;
  final Color outline;
  final Color outlineStrong;
  final Color text;
  final Color textMuted;
  final Color textFaint;

  /// Coral fills (buttons, playhead, selection).
  final Color accent;
  final Color accentHover;

  /// Coral for text and icons on [surface] (readable in both themes).
  final Color accentText;

  /// Text and icons on [accent].
  final Color onAccent;

  /// A quiet coral tint (selected chips and rows).
  final Color accentSoft;
  final Color snap;
  final Color danger;
  final Color success;
  final Color warning;

  /// Behind the picture in the monitors (dark in both themes).
  final Color monitor;
  final Color timeline;
  final Color lane;
  final Color laneAlt;

  /// Labels on clips.
  final Color clipText;
  final Color videoClip;
  final Color overlayClip;
  final Color audioClip;
  final Color audioWave;
  final Color textClip;
  final Color stickerClip;
  final Color adjustmentClip;

  bool get isDark => brightness == Brightness.dark;

  static const coral = Color(0xFFF5746F);

  static const dark = AppPalette(
    brightness: Brightness.dark,
    background: Color(0xFF0F0F11),
    surface: Color(0xFF19191C),
    surfaceHigh: Color(0xFF222226),
    surfaceHigher: Color(0xFF2D2D32),
    outline: Color(0xFF29292E),
    outlineStrong: Color(0xFF3B3B42),
    text: Color(0xFFE9E9EC),
    textMuted: Color(0xFF9A9AA3),
    textFaint: Color(0xFF66666E),
    accent: coral,
    accentHover: Color(0xFFF78A86),
    accentText: Color(0xFFF78A86),
    onAccent: Color(0xFF2B0A09),
    accentSoft: Color(0xFF3B2321),
    snap: Color(0xFFFFC857),
    danger: Color(0xFFE5484D),
    success: Color(0xFF3DD68C),
    warning: Color(0xFFFFB224),
    monitor: Color(0xFF0A0A0B),
    timeline: Color(0xFF141416),
    lane: Color(0xFF17171A),
    laneAlt: Color(0xFF1B1B1E),
    clipText: Color(0xFFF2F2F4),
    videoClip: Color(0xFF3B4D7A),
    overlayClip: Color(0xFF5B4682),
    audioClip: Color(0xFF2D5F52),
    audioWave: Color(0xFF7ED9BF),
    textClip: Color(0xFF8C5A2E),
    stickerClip: Color(0xFF7C3F66),
    adjustmentClip: Color(0xFF3F5F47),
  );

  static const light = AppPalette(
    brightness: Brightness.light,
    background: Color(0xFFE2E2E6),
    surface: Color(0xFFF7F7F8),
    surfaceHigh: Color(0xFFEFEFF2),
    surfaceHigher: Color(0xFFE3E3E8),
    outline: Color(0xFFDADADF),
    outlineStrong: Color(0xFFC4C4CB),
    text: Color(0xFF1C1C20),
    textMuted: Color(0xFF62626B),
    textFaint: Color(0xFF9A9AA2),
    accent: coral,
    accentHover: Color(0xFFF2605A),
    accentText: Color(0xFFCF433C),
    onAccent: Color(0xFF2B0A09),
    accentSoft: Color(0xFFFDE4E2),
    snap: Color(0xFFD99100),
    danger: Color(0xFFD92D34),
    success: Color(0xFF1F9D5C),
    warning: Color(0xFFC77700),
    monitor: Color(0xFF1C1C20),
    timeline: Color(0xFFEDEDF0),
    lane: Color(0xFFF7F7F8),
    laneAlt: Color(0xFFF1F1F3),
    clipText: Color(0xFFFFFFFF),
    videoClip: Color(0xFF9DAEE0),
    overlayClip: Color(0xFFBCA9DE),
    audioClip: Color(0xFF8ACBB6),
    audioWave: Color(0xFF1C6652),
    textClip: Color(0xFFE6B583),
    stickerClip: Color(0xFFDDA0C3),
    adjustmentClip: Color(0xFFA7C8AE),
  );
}

/// The palette of the theme in use, for code without a `BuildContext`
/// (painters) and for brevity everywhere else. The app swaps it and
/// rebuilds everything when the theme changes ([PaletteScope]).
abstract final class Palette {
  static AppPalette current = AppPalette.dark;

  static Color get background => current.background;
  static Color get surface => current.surface;
  static Color get surfaceHigh => current.surfaceHigh;
  static Color get surfaceHigher => current.surfaceHigher;
  static Color get outline => current.outline;
  static Color get outlineStrong => current.outlineStrong;
  static Color get text => current.text;
  static Color get textMuted => current.textMuted;
  static Color get textFaint => current.textFaint;
  static Color get accent => current.accent;
  static Color get accentText => current.accentText;
  static Color get onAccent => current.onAccent;
  static Color get accentSoft => current.accentSoft;
  static Color get playhead => current.accent;
  static Color get selection => current.accent;
  static Color get snap => current.snap;
  static Color get danger => current.danger;
  static Color get success => current.success;
  static Color get warning => current.warning;
  static Color get monitor => current.monitor;
  static Color get timeline => current.timeline;
  static Color get lane => current.lane;
  static Color get laneAlt => current.laneAlt;
  static Color get clipText => current.clipText;
  static Color get videoClip => current.videoClip;
  static Color get overlayClip => current.overlayClip;
  static Color get audioClip => current.audioClip;
  static Color get audioWave => current.audioWave;
  static Color get textClip => current.textClip;
  static Color get stickerClip => current.stickerClip;
  static Color get adjustmentClip => current.adjustmentClip;
}

/// Keeps [Palette.current] in step with the theme and rebuilds and repaints
/// everything below when it flips (widgets and painters read it directly).
class PaletteScope extends StatefulWidget {
  const PaletteScope({super.key, required this.palette, required this.child});

  final AppPalette palette;
  final Widget child;

  @override
  State<PaletteScope> createState() => _PaletteScopeState();
}

class _PaletteScopeState extends State<PaletteScope> {
  @override
  void initState() {
    super.initState();
    Palette.current = widget.palette;
  }

  @override
  void didUpdateWidget(PaletteScope old) {
    super.didUpdateWidget(old);
    if (identical(old.palette, widget.palette)) return;
    Palette.current = widget.palette;
    void refresh(Element e) {
      e.markNeedsBuild();
      e.renderObject?.markNeedsPaint();
      e.visitChildren(refresh);
    }

    (context as Element).visitChildren(refresh);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Whether the UI is laid out for a mouse and keyboard (denser) rather than
/// touch.
bool get isDesktopLike =>
    kIsWeb ||
    switch (defaultTargetPlatform) {
      TargetPlatform.windows || TargetPlatform.macOS || TargetPlatform.linux => true,
      _ => false,
    };

/// Tabular digits for timecodes and numeric read-outs.
const tabularFigures = [FontFeature.tabularFigures()];

ThemeData buildTheme(AppPalette p) {
  final dense = isDesktopLike;
  final scheme = ColorScheme(
    brightness: p.brightness,
    primary: p.accent,
    onPrimary: p.onAccent,
    primaryContainer: p.accentSoft,
    onPrimaryContainer: p.accentText,
    secondary: p.accent,
    onSecondary: p.onAccent,
    secondaryContainer: p.accentSoft,
    onSecondaryContainer: p.accentText,
    tertiary: p.snap,
    onTertiary: p.onAccent,
    error: p.danger,
    onError: Colors.white,
    surface: p.surface,
    onSurface: p.text,
    onSurfaceVariant: p.textMuted,
    surfaceContainerLowest: p.background,
    surfaceContainerLow: p.surface,
    surfaceContainer: p.surfaceHigh,
    surfaceContainerHigh: p.surfaceHigh,
    surfaceContainerHighest: p.surfaceHigher,
    outline: p.outlineStrong,
    outlineVariant: p.outline,
    inverseSurface: p.isDark ? AppPalette.light.surface : AppPalette.dark.surfaceHigh,
    onInverseSurface: p.isDark ? AppPalette.light.text : AppPalette.dark.text,
    inversePrimary: p.accentText,
    shadow: Colors.black,
    scrim: Colors.black,
    surfaceTint: Colors.transparent,
  );

  final s = dense ? 0 : 1.0;
  TextStyle t(double size, FontWeight weight, {Color? color, double? spacing}) =>
      TextStyle(fontSize: size + s, fontWeight: weight, color: color ?? p.text, letterSpacing: spacing, height: 1.3);
  final text = TextTheme(
    displaySmall: t(30, FontWeight.w700, spacing: -0.6),
    headlineMedium: t(24, FontWeight.w700, spacing: -0.4),
    headlineSmall: t(20, FontWeight.w700, spacing: -0.3),
    titleLarge: t(17, FontWeight.w600, spacing: -0.2),
    titleMedium: t(14, FontWeight.w600),
    titleSmall: t(13, FontWeight.w600),
    bodyLarge: t(14, FontWeight.w400),
    bodyMedium: t(13, FontWeight.w400),
    bodySmall: t(12, FontWeight.w400, color: p.textMuted),
    labelLarge: t(13, FontWeight.w500),
    labelMedium: t(12, FontWeight.w500),
    labelSmall: t(11, FontWeight.w500, color: p.textMuted, spacing: 0.2),
  );

  final radius = BorderRadius.circular(6);
  final buttonSize = Size(0, dense ? 32 : 40);
  final buttonPadding = EdgeInsets.symmetric(horizontal: dense ? 14 : 18);

  return ThemeData(
    useMaterial3: true,
    brightness: p.brightness,
    colorScheme: scheme,
    fontFamily: 'Inter',
    textTheme: text,
    visualDensity: dense ? VisualDensity.compact : VisualDensity.standard,
    materialTapTargetSize: dense ? MaterialTapTargetSize.shrinkWrap : MaterialTapTargetSize.padded,
    scaffoldBackgroundColor: p.background,
    canvasColor: p.surface,
    splashFactory: dense ? NoSplash.splashFactory : InkSparkle.splashFactory,
    hoverColor: p.text.withValues(alpha: 0.06),
    highlightColor: p.text.withValues(alpha: 0.08),
    focusColor: p.accent.withValues(alpha: 0.18),
    dividerColor: p.outline,
    iconTheme: IconThemeData(color: p.textMuted, size: dense ? 18 : 22),
    appBarTheme: AppBarTheme(
      backgroundColor: p.surface,
      foregroundColor: p.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      toolbarHeight: dense ? 48 : 56,
      titleTextStyle: text.titleMedium,
      iconTheme: IconThemeData(color: p.textMuted, size: dense ? 20 : 22),
      shape: Border(bottom: BorderSide(color: p.outline)),
    ),
    cardTheme: CardThemeData(
      color: p.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: p.outline),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: p.surface,
      elevation: 12,
      shadowColor: Colors.black.withValues(alpha: 0.5),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: p.outline),
      ),
      titleTextStyle: text.titleLarge,
      contentTextStyle: text.bodyMedium,
      barrierColor: Colors.black.withValues(alpha: p.isDark ? 0.55 : 0.32),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: p.surface,
      modalBackgroundColor: p.surface,
      showDragHandle: true,
      dragHandleColor: p.outlineStrong,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
    ),
    dividerTheme: DividerThemeData(color: p.outline, thickness: 1, space: 1),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.surfaceHigh,
      isDense: dense,
      contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: dense ? 10 : 14),
      border: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: p.outline),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: p.outline),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: p.accent, width: 1.5),
      ),
      hintStyle: TextStyle(color: p.textFaint),
      labelStyle: TextStyle(color: p.textMuted),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: p.accent,
        foregroundColor: p.onAccent,
        disabledBackgroundColor: p.surfaceHigher,
        minimumSize: buttonSize,
        padding: buttonPadding,
        shape: RoundedRectangleBorder(borderRadius: radius),
        textStyle: text.labelLarge?.copyWith(fontWeight: FontWeight.w600),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: p.surfaceHigh,
        foregroundColor: p.text,
        elevation: 0,
        minimumSize: buttonSize,
        padding: buttonPadding,
        shape: RoundedRectangleBorder(borderRadius: radius),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: p.text,
        side: BorderSide(color: p.outlineStrong),
        minimumSize: buttonSize,
        padding: buttonPadding,
        shape: RoundedRectangleBorder(borderRadius: radius),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: p.accentText,
        minimumSize: buttonSize,
        padding: EdgeInsets.symmetric(horizontal: dense ? 10 : 14),
        shape: RoundedRectangleBorder(borderRadius: radius),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        highlightColor: p.text.withValues(alpha: 0.08),
        shape: RoundedRectangleBorder(borderRadius: radius),
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        backgroundColor: p.surfaceHigh,
        foregroundColor: p.textMuted,
        selectedBackgroundColor: p.accentSoft,
        selectedForegroundColor: p.accentText,
        side: BorderSide(color: p.outline),
        visualDensity: VisualDensity.compact,
        textStyle: text.labelMedium,
        shape: RoundedRectangleBorder(borderRadius: radius),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: p.surfaceHigh,
      selectedColor: p.accentSoft,
      side: BorderSide(color: p.outline),
      labelStyle: text.labelMedium,
      secondaryLabelStyle: text.labelMedium?.copyWith(color: p.accentText),
      checkmarkColor: p.accentText,
      shape: RoundedRectangleBorder(borderRadius: radius),
      padding: const EdgeInsets.symmetric(horizontal: 6),
    ),
    sliderTheme: SliderThemeData(
      trackHeight: 2,
      activeTrackColor: p.accent,
      inactiveTrackColor: p.outlineStrong,
      thumbColor: p.accent,
      overlayColor: p.accent.withValues(alpha: 0.14),
      thumbShape: RoundSliderThumbShape(enabledThumbRadius: dense ? 6 : 8),
      overlayShape: RoundSliderOverlayShape(overlayRadius: dense ? 12 : 18),
      valueIndicatorColor: p.surfaceHigher,
      valueIndicatorTextStyle: TextStyle(color: p.text, fontSize: 12),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.onAccent : p.textMuted),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.accent : p.surfaceHigher),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? p.accent : p.outlineStrong,
      ),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.accent : null),
      checkColor: WidgetStatePropertyAll(p.onAccent),
      side: BorderSide(color: p.outlineStrong, width: 1.5),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(3)),
    ),
    radioTheme: RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.accent : p.outlineStrong),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: p.accent,
      linearTrackColor: p.surfaceHigher,
      circularTrackColor: p.surfaceHigher,
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: p.text,
      unselectedLabelColor: p.textMuted,
      labelStyle: text.labelMedium?.copyWith(fontWeight: FontWeight.w600),
      unselectedLabelStyle: text.labelMedium,
      indicatorColor: p.accent,
      indicatorSize: TabBarIndicatorSize.label,
      dividerColor: Colors.transparent,
      overlayColor: WidgetStatePropertyAll(p.text.withValues(alpha: 0.05)),
      tabAlignment: TabAlignment.start,
    ),
    listTileTheme: ListTileThemeData(
      dense: dense,
      iconColor: p.textMuted,
      textColor: p.text,
      selectedColor: p.accentText,
      selectedTileColor: p.accentSoft,
      shape: RoundedRectangleBorder(borderRadius: radius),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: p.surfaceHigh,
      elevation: 8,
      shadowColor: Colors.black.withValues(alpha: 0.4),
      textStyle: text.bodyMedium,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: p.outline),
      ),
    ),
    menuTheme: MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(p.surfaceHigh),
        elevation: const WidgetStatePropertyAll(8),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: BorderSide(color: p.outline),
          ),
        ),
      ),
    ),
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 500),
      textStyle: TextStyle(color: p.text, fontSize: 12),
      decoration: BoxDecoration(
        color: p.surfaceHigher,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: p.outlineStrong),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: p.surfaceHigher,
      contentTextStyle: text.bodyMedium,
      actionTextColor: p.accentText,
      width: dense ? 420 : null,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: p.outlineStrong),
      ),
    ),
    scrollbarTheme: ScrollbarThemeData(
      thickness: const WidgetStatePropertyAll(6),
      radius: const Radius.circular(3),
      thumbColor: WidgetStatePropertyAll(p.outlineStrong),
    ),
    badgeTheme: BadgeThemeData(backgroundColor: p.accent, textColor: p.onAccent),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: p.accent,
      foregroundColor: p.onAccent,
      elevation: 2,
    ),
    drawerTheme: DrawerThemeData(backgroundColor: p.surface),
  );
}
