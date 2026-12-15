import 'package:flutter/material.dart';

/// 主色：黛青，与占察计数助手同一色相，但这是独立应用的独立主题实现。
const Color kLingkeSeedColor = Color(0xFF33636B);

const double kLingkePopupRadius = 28;
const double kLingkeFieldRadius = 16;
const double kLingkeControlRadius = 12;
const double kLingkeMenuRadius = 20;

/// 表面的几级深度：页面 → 卡片 → 卡里的块 → 槽。
abstract final class LingkeSurface {
  static Color page(ColorScheme scheme) => scheme.surface;

  static Color card(ColorScheme scheme) => scheme.brightness == Brightness.dark
      ? scheme.surfaceContainer
      : const Color(0xFFFFFFFF);

  static Color block(ColorScheme scheme) => scheme.brightness == Brightness.dark
      ? scheme.surfaceContainerHigh
      : scheme.surfaceContainerLow;

  static Color sheet(ColorScheme scheme) => scheme.brightness == Brightness.dark
      ? scheme.surfaceContainer
      : scheme.surface;

  static Color track(ColorScheme scheme) => scheme.surfaceContainerHigh;

  static Color trackSelected(ColorScheme scheme) => Color.alphaBlend(
        scheme.primary.withValues(alpha: 0.14),
        track(scheme),
      );

  static Color accent(ColorScheme scheme) => scheme.brightness == Brightness.dark
      ? Color.lerp(scheme.primary, scheme.primaryContainer, 0.65)!
      : scheme.primary;

  static Color onAccent(ColorScheme scheme) => scheme.brightness == Brightness.dark
      ? const Color(0xFFFFFFFF)
      : scheme.onPrimary;

  static Color inset(ColorScheme scheme) => scheme.surfaceContainerHighest;
}

/// 卡片的三层阴影：贴近处深、散得远，读起来是一片纸，不是一个框。
List<BoxShadow> lingkeCardShadows(ColorScheme scheme) {
  return scheme.brightness == Brightness.dark
      ? const <BoxShadow>[
          BoxShadow(
            color: Color(0x80000000),
            offset: Offset(0, 1),
            blurRadius: 0.87,
          ),
          BoxShadow(
            color: Color(0x8C000000),
            offset: Offset(0, 10),
            blurRadius: 23.37,
            spreadRadius: -6,
          ),
        ]
      : const <BoxShadow>[
          BoxShadow(
            color: Color(0x0D000000),
            offset: Offset(0, 0.5),
            blurRadius: 0,
          ),
          BoxShadow(
            color: Color(0x0A000000),
            offset: Offset(0, 2),
            blurRadius: 4.33,
          ),
          BoxShadow(
            color: Color(0x17000000),
            offset: Offset(0, 12),
            blurRadius: 26.87,
            spreadRadius: -6,
          ),
        ];
}

ThemeData buildLingkeTheme(Brightness brightness) {
  final ColorScheme scheme = ColorScheme.fromSeed(
    seedColor: kLingkeSeedColor,
    brightness: brightness,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    highlightColor: scheme.primary.withValues(alpha: 0.10),
    scaffoldBackgroundColor: scheme.surface,
    appBarTheme: AppBarThemeData(
      backgroundColor: scheme.surface,
      foregroundColor: scheme.onSurface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
    ),
    dialogTheme: const DialogThemeData(
      shape: RoundedSuperellipseBorder(
        borderRadius: BorderRadius.all(
          Radius.circular(kLingkePopupRadius),
        ),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: LingkeSurface.sheet(scheme),
      shape: const RoundedSuperellipseBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(kLingkePopupRadius),
        ),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: LingkeSurface.card(scheme),
      elevation: 12,
      shape: RoundedSuperellipseBorder(
        borderRadius: BorderRadius.circular(kLingkeMenuRadius),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: LingkeSurface.accent(scheme),
      foregroundColor: LingkeSurface.onAccent(scheme),
      elevation: 2,
      highlightElevation: 2,
      shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(18)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: LingkeSurface.sheet(scheme),
      surfaceTintColor: Colors.transparent,
      indicatorColor: scheme.primary.withValues(alpha: 0.14),
      elevation: 0,
      height: 68,
      labelTextStyle: WidgetStateProperty.resolveWith<TextStyle?>(
        (Set<WidgetState> states) => TextStyle(
          fontSize: 12,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w600
              : FontWeight.normal,
          color: states.contains(WidgetState.selected)
              ? scheme.primary
              : scheme.onSurfaceVariant,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith<IconThemeData?>(
        (Set<WidgetState> states) => IconThemeData(
          color: states.contains(WidgetState.selected)
              ? scheme.primary
              : scheme.onSurfaceVariant,
        ),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedSuperellipseBorder(
        borderRadius: BorderRadius.circular(kLingkeControlRadius),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: LingkeSurface.block(scheme),
      selectedColor: scheme.primary.withValues(alpha: 0.14),
      disabledColor: scheme.onSurface.withValues(alpha: 0.05),
      side: BorderSide.none,
      shape: const StadiumBorder(),
      showCheckmark: false,
      labelStyle: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
      secondaryLabelStyle: TextStyle(color: scheme.primary, fontSize: 13),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
    ),
  );
}

/// 页面底色（状态栏用）。
Color lingkeSurfaceColor(Brightness brightness) {
  return ColorScheme.fromSeed(
    seedColor: kLingkeSeedColor,
    brightness: brightness,
  ).surface;
}
