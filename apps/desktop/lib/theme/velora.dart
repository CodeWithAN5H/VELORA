import 'package:flutter/material.dart';

/// VELORA approved design tokens (design/design_system/tokens.json).
abstract final class VeloraColors {
  static const canvas = Color(0xFF090A0E);
  static const sidebar = Color(0xFF0D0F15);
  static const recessed = Color(0xFF0B0D12);
  static const panel = Color(0xFF12151D);
  static const elevated = Color(0xFF171B25);
  static const hover = Color(0xFF1E2330);
  static const active = Color(0xFF252B3B);

  static const borderSubtle = Color(0x11FFFFFF);
  static const borderDefault = Color(0x1CFFFFFF);
  static const borderStrong = Color(0x38FFFFFF);
  static const borderAccessible = Color(0xFF5A647A);
  static const borderAccent = Color(0x8C7B6CF6);

  static const accent = Color(0xFF7B6CF6);
  static const accentSolid = Color(0xFF6455E3);
  static const accentHover = Color(0xFF5D4EDB);
  static const accentActive = Color(0xFF5142CC);
  static const accentText = Color(0xFFA599FF);
  static const accentSoft = Color(0x247B6CF6);
  static const cyan = Color(0xFF38BDF8);
  static const cyanSoft = Color(0x1F38BDF8);
  static const cyanText = Color(0xFF56C8FA);

  static const textPrimary = Color(0xFFF1F3F9);
  static const textSecondary = Color(0xFFA6B0C3);
  static const textMuted = Color(0xFF8792A8);
  static const textDisabled = Color(0xFF566074);

  static const success = Color(0xFF34D399);
  static const successSoft = Color(0x1F34D399);
  static const warning = Color(0xFFF5B041);
  static const warningSoft = Color(0x1FF5B041);
  static const error = Color(0xFFF26D78);
  static const errorSoft = Color(0x1FF26D78);
  static const info = Color(0xFF60A5FA);
  static const infoSoft = Color(0x1F60A5FA);

  static const speakers = [
    Color(0xFF7B6CF6),
    Color(0xFF38BDF8),
    Color(0xFF34D399),
    Color(0xFFF5B041),
    Color(0xFFE879A6),
  ];

  static const brandGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF7B6CF6), Color(0xFF5B8DEF), Color(0xFF38BDF8)],
  );
}

abstract final class VeloraMotion {
  static const micro = Duration(milliseconds: 140);
  static const control = Duration(milliseconds: 180);
  static const screen = Duration(milliseconds: 240);
  static const drawer = Duration(milliseconds: 280);
  static const standard = Cubic(0.2, 0.0, 0.0, 1.0);
  static const decelerate = Cubic(0.16, 1.0, 0.3, 1.0);
}

abstract final class VeloraLayout {
  static const sidebarWidth = 228.0;
  static const sidebarCollapsedWidth = 64.0;
  static const headerHeight = 54.0;
  static const inspectorWidth = 312.0;
  static const minWindowWidth = 960.0;
  static const minWindowHeight = 640.0;
}

const kFontSans = 'Segoe UI Variable Text';
const kFontDisplay = 'Segoe UI Variable Display';
const kFontMono = 'Cascadia Code';

TextStyle veloraText({
  double size = 13,
  FontWeight weight = FontWeight.w400,
  Color color = VeloraColors.textPrimary,
  double height = 1.45,
  double? letterSpacing,
  bool mono = false,
  bool tabular = false,
  bool overline = false,
  TextDecoration? decoration,
}) {
  return TextStyle(
    fontSize: size,
    fontWeight: weight,
    color: color,
    height: height,
    letterSpacing: overline ? 0.08 * size * 0.125 + 0.8 : letterSpacing,
    fontFamily: mono ? kFontMono : kFontSans,
    fontFeatures: tabular || mono ? const [FontFeature.tabularFigures()] : null,
    decoration: decoration,
  );
}

ThemeData buildVeloraTheme() {
  final base = ThemeData.dark(useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: VeloraColors.canvas,
    canvasColor: VeloraColors.canvas,
    colorScheme: const ColorScheme.dark(
      primary: VeloraColors.accentSolid,
      onPrimary: Colors.white,
      secondary: VeloraColors.cyan,
      surface: VeloraColors.panel,
      onSurface: VeloraColors.textPrimary,
      error: VeloraColors.error,
    ),
    splashFactory: NoSplash.splashFactory,
    hoverColor: VeloraColors.hover,
    highlightColor: Colors.transparent,
    textSelectionTheme: const TextSelectionThemeData(
      cursorColor: VeloraColors.accent,
      selectionColor: Color(0x557B6CF6),
      selectionHandleColor: VeloraColors.accent,
    ),
    scrollbarTheme: ScrollbarThemeData(
      thumbColor: WidgetStateProperty.all(const Color(0xFF5C657D)),
      thickness: WidgetStateProperty.all(7),
      radius: const Radius.circular(99),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: VeloraColors.elevated,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: VeloraColors.borderDefault),
      ),
      textStyle: veloraText(size: 12, color: VeloraColors.textPrimary),
      waitDuration: const Duration(milliseconds: 450),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: VeloraColors.elevated,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: VeloraColors.borderDefault),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: VeloraColors.elevated,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: VeloraColors.borderDefault),
      ),
      textStyle: veloraText(size: 13),
    ),
    dividerTheme: const DividerThemeData(color: VeloraColors.borderSubtle, thickness: 1, space: 1),
    textTheme: base.textTheme.apply(
      fontFamily: kFontSans,
      bodyColor: VeloraColors.textPrimary,
      displayColor: VeloraColors.textPrimary,
    ),
  );
}
