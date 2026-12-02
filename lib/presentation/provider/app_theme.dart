// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (c) 2026 BooruNova contributors

import 'package:boorunova/foundation/util/desktop_file_actions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

enum AppThemeMode {
  system,
  light,
  sepia,
  dark,
  midnight,
  nord,
  rose,
  forest,
}

class AppTheme {
  /// 按 (模式, 强调色, amoled) 记忆化 ThemeData，避免改无关设置时反复重算。
  static final Map<String, ThemeData> _cache = <String, ThemeData>{};

  static ThemeData _memo(String key, ThemeData Function() build) {
    final fullKey = '${DesktopFileActions.isDesktop ? 'd' : 'm'}:$key';
    final cached = _cache[fullKey];
    if (cached != null) return cached;
    if (_cache.length >= 32) _cache.clear();
    return _cache[fullKey] = build();
  }

  /// MaterialApp 用的亮色主题（支持标准浅色与暖纸护眼）。
  static ThemeData lightFor(
    int accent, {
    AppThemeMode mode = AppThemeMode.light,
  }) {
    if (mode == AppThemeMode.sepia) {
      return _memo('sepia:$accent', () => sepia(accentColor: Color(accent)));
    }
    return _memo('light:$accent', () => light(accentColor: Color(accent)));
  }

  /// MaterialApp 用的暗色主题（支持标准深色、午夜/AMOLED 纯黑、北欧蓝灰、绯樱暗调、松林深绿）。
  ///
  /// 「跟随系统」的深色保持普通深色（不隐式变成午夜）；开启 AMOLED 纯黑时
  /// 统一压到 #000000 省电底色。
  static ThemeData darkFor(
    AppThemeMode mode,
    int accent, {
    bool amoled = false,
  }) {
    if (amoled || mode == AppThemeMode.midnight) {
      return _memo(
        'midnight:$accent:${amoled ? 'amoled' : 'std'}',
        () => AppTheme.midnight(accentColor: Color(accent), amoled: amoled),
      );
    }
    switch (mode) {
      case AppThemeMode.nord:
        return _memo('nord:$accent', () => nord(accentColor: Color(accent)));
      case AppThemeMode.rose:
        return _memo('rose:$accent', () => rose(accentColor: Color(accent)));
      case AppThemeMode.forest:
        return _memo(
            'forest:$accent', () => forest(accentColor: Color(accent)));
      default:
        return _memo('dark:$accent', () => dark(accentColor: Color(accent)));
    }
  }

  static ThemeData light({Color accentColor = const Color(0xFF1976D2)}) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: accentColor,
      brightness: Brightness.light,
    );
    return _buildTheme(colorScheme);
  }

  /// 暖纸护眼浅色主题：低眩光暖米白纸面，长时浏览插画不刺眼。
  static ThemeData sepia({Color accentColor = const Color(0xFF8D5B2D)}) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: accentColor,
      brightness: Brightness.light,
    ).copyWith(
      surface: const Color(0xFFF6F1E7),
      surfaceContainerLowest: const Color(0xFFFAF6EE),
      surfaceContainerLow: const Color(0xFFEFE7D8),
      surfaceContainer: const Color(0xFFE8DEC9),
      surfaceContainerHigh: const Color(0xFFE0D4BC),
      surfaceContainerHighest: const Color(0xFFD6C8AC),
      onSurface: const Color(0xFF2B231A),
      onSurfaceVariant: const Color(0xFF5D5040),
      outlineVariant: const Color(0xFFCBBCA0),
    );
    return _buildTheme(colorScheme);
  }

  static ThemeData dark({Color accentColor = const Color(0xFF1976D2)}) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: accentColor,
      brightness: Brightness.dark,
    );
    return _buildTheme(colorScheme);
  }

  static ThemeData midnight({
    Color accentColor = const Color(0xFF1976D2),
    bool amoled = false,
  }) {
    final canvas = amoled ? const Color(0xFF000000) : const Color(0xFF121212);
    final low = amoled ? const Color(0xFF0A0A0A) : const Color(0xFF1A1A1A);
    final med = amoled ? const Color(0xFF101010) : const Color(0xFF1E1E1E);
    final high = amoled ? const Color(0xFF161616) : const Color(0xFF252525);
    final highest = amoled ? const Color(0xFF1C1C1C) : const Color(0xFF2C2C2C);
    return _tonedDark(
      accentColor: accentColor,
      canvas: canvas,
      low: low,
      med: med,
      high: high,
      highest: highest,
      appBarBg: low,
    );
  }

  /// 北欧蓝灰暗色主题（Nord Frost）。
  static ThemeData nord({Color accentColor = const Color(0xFF5E81AC)}) {
    return _tonedDark(
      accentColor: accentColor,
      canvas: const Color(0xFF222731),
      low: const Color(0xFF282E3A),
      med: const Color(0xFF2E3440),
      high: const Color(0xFF373F4E),
      highest: const Color(0xFF434C5E),
    );
  }

  /// 绯樱暗调主题（Dusk Rose）：低饱和暗玫紫底面，贴合二次元插画观感。
  static ThemeData rose({Color accentColor = const Color(0xFFD86C93)}) {
    return _tonedDark(
      accentColor: accentColor,
      canvas: const Color(0xFF181216),
      low: const Color(0xFF21191E),
      med: const Color(0xFF281E25),
      high: const Color(0xFF32262E),
      highest: const Color(0xFF3D2F38),
    );
  }

  /// 松林深绿主题（Deep Forest）：沉静护眼墨绿暗底。
  static ThemeData forest({Color accentColor = const Color(0xFF4CAF82)}) {
    return _tonedDark(
      accentColor: accentColor,
      canvas: const Color(0xFF111815),
      low: const Color(0xFF17211C),
      med: const Color(0xFF1C2823),
      high: const Color(0xFF23322B),
      highest: const Color(0xFF2C3E36),
    );
  }

  static ThemeData _tonedDark({
    required Color accentColor,
    required Color canvas,
    required Color low,
    required Color med,
    required Color high,
    required Color highest,
    Color? appBarBg,
  }) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: accentColor,
      brightness: Brightness.dark,
    ).copyWith(
      surface: canvas,
      surfaceContainerLow: low,
      surfaceContainer: med,
      surfaceContainerHigh: high,
      surfaceContainerHighest: highest,
    );
    final base = _buildTheme(colorScheme);
    return base.copyWith(
      scaffoldBackgroundColor: canvas,
      appBarTheme: base.appBarTheme.copyWith(
        backgroundColor: appBarBg ?? canvas,
      ),
      cardTheme: base.cardTheme.copyWith(color: med),
    );
  }

  static ThemeData _buildTheme(ColorScheme colorScheme) {
    final dark = colorScheme.brightness == Brightness.dark;
    final desktop = DesktopFileActions.isDesktop;
    final buttonShape = desktop
        ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))
        : const StadiumBorder();
    final cardBorder = desktop
        ? BorderSide(
            color: colorScheme.outlineVariant.withOpacity(dark ? 0.24 : 0.45),
            width: 1,
          )
        : BorderSide.none;
    final overlay = SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness:
          dark ? Brightness.light : Brightness.dark,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      brightness: colorScheme.brightness,
      scaffoldBackgroundColor: colorScheme.surface,
      fontFamily: desktop ? 'Segoe UI Variable' : null,
      fontFamilyFallback: desktop
          ? const <String>[
              'Segoe UI',
              'Microsoft YaHei UI',
              'PingFang SC',
              'Noto Sans CJK SC',
              'sans-serif',
            ]
          : null,
      splashFactory: desktop ? NoSplash.splashFactory : null,
      hoverColor: desktop
          ? colorScheme.onSurface.withOpacity(dark ? 0.06 : 0.045)
          : null,
      highlightColor: desktop
          ? colorScheme.onSurface.withOpacity(dark ? 0.09 : 0.07)
          : null,
      focusColor: desktop ? colorScheme.primary.withOpacity(0.12) : null,
      pageTransitionsTheme: desktop
          ? const PageTransitionsTheme(
              builders: <TargetPlatform, PageTransitionsBuilder>{
                TargetPlatform.windows: _DesktopFluentPageTransitionsBuilder(),
                TargetPlatform.macOS: _DesktopFluentPageTransitionsBuilder(),
                TargetPlatform.linux: _DesktopFluentPageTransitionsBuilder(),
              },
            )
          : null,
      scrollbarTheme: desktop
          ? ScrollbarThemeData(
              thickness: WidgetStateProperty.resolveWith<double>(
                (states) => states.contains(WidgetState.hovered) ||
                        states.contains(WidgetState.dragged)
                    ? 8
                    : 5,
              ),
              radius: const Radius.circular(6),
              thumbVisibility: const WidgetStatePropertyAll<bool>(false),
              thumbColor: WidgetStateProperty.resolveWith<Color?>(
                (states) => colorScheme.onSurface.withOpacity(
                  states.contains(WidgetState.dragged)
                      ? 0.45
                      : states.contains(WidgetState.hovered)
                          ? 0.32
                          : 0.18,
                ),
              ),
              trackVisibility: const WidgetStatePropertyAll<bool>(false),
            )
          : null,
      appBarTheme: AppBarTheme(
        backgroundColor: colorScheme.surface,
        foregroundColor: colorScheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleSpacing: 16,
        toolbarHeight: desktop ? 52 : kToolbarHeight,
        // 收敛 Material 3 默认偏大的 22sp 标题，减少中文界面顶部压迫与突兀感
        titleTextStyle: TextStyle(
          fontSize: desktop ? 15.5 : 17,
          fontWeight: FontWeight.w600,
          color: colorScheme.onSurface,
          letterSpacing: 0.1,
        ),
        iconTheme: IconThemeData(
          size: desktop ? 20 : 22,
          color: colorScheme.onSurface,
        ),
        actionsIconTheme: IconThemeData(
          size: desktop ? 20 : 22,
          color: colorScheme.onSurfaceVariant,
        ),
        systemOverlayStyle: overlay,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: colorScheme.surfaceContainerLow,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(desktop ? 10 : 12),
          side: cardBorder,
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colorScheme.surfaceContainerHigh,
        titleTextStyle: TextStyle(
          fontSize: desktop ? 16 : 17,
          fontWeight: FontWeight.w600,
          color: colorScheme.onSurface,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(desktop ? 12 : 16),
          side: cardBorder,
        ),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(desktop ? 7 : 10),
        ),
        side: BorderSide(
          color: colorScheme.outlineVariant.withOpacity(0.45),
          width: 0.8,
        ),
        labelStyle: TextStyle(
          fontSize: 12.5,
          color: colorScheme.onSurface,
        ),
        padding: EdgeInsets.symmetric(
          horizontal: desktop ? 8 : 6,
          vertical: desktop ? 2 : 2,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(desktop ? 8 : 12),
        ),
        contentPadding: EdgeInsets.symmetric(
          horizontal: desktop ? 12 : 14,
          vertical: desktop ? 10 : 12,
        ),
        filled: true,
      ),
      listTileTheme: ListTileThemeData(
        iconColor: colorScheme.onSurfaceVariant,
        visualDensity: desktop
            ? const VisualDensity(vertical: -1.0)
            : const VisualDensity(vertical: -0.5),
        shape: desktop
            ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))
            : null,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: buttonShape,
          minimumSize: Size(desktop ? 60 : 64, desktop ? 36 : 42),
          padding: EdgeInsets.symmetric(
            horizontal: desktop ? 15 : 18,
            vertical: desktop ? 8 : 10,
          ),
          elevation: 0,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: buttonShape,
          minimumSize: Size(desktop ? 60 : 64, desktop ? 36 : 42),
          padding: EdgeInsets.symmetric(
            horizontal: desktop ? 14 : 16,
            vertical: desktop ? 8 : 10,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          shape: buttonShape,
          minimumSize: Size(44, desktop ? 34 : 38),
          padding: EdgeInsets.symmetric(
            horizontal: 12,
            vertical: desktop ? 6 : 8,
          ),
        ),
      ),
      tooltipTheme: desktop
          ? TooltipThemeData(
              waitDuration: const Duration(milliseconds: 420),
              decoration: BoxDecoration(
                color: colorScheme.inverseSurface,
                borderRadius: BorderRadius.circular(6),
              ),
              textStyle: TextStyle(
                fontSize: 12,
                color: colorScheme.onInverseSurface,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            )
          : null,
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        width: desktop ? 420 : null,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(desktop ? 10 : 12),
        ),
      ),
    );
  }
}

/// Windows / 桌面端丝滑 Fluent 页面过渡（快起慢停指数缓出 + 微距景深，消除 Android 缩放弹跳感）。
class _DesktopFluentPageTransitionsBuilder extends PageTransitionsBuilder {
  const _DesktopFluentPageTransitionsBuilder();

  static const Curve _curve = Cubic(0.16, 1.0, 0.3, 1.0);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final curved = CurvedAnimation(
      parent: animation,
      curve: _curve,
      reverseCurve: Curves.easeInCubic,
    );
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.016),
          end: Offset.zero,
        ).animate(curved),
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.99, end: 1.0).animate(curved),
          child: child,
        ),
      ),
    );
  }
}
