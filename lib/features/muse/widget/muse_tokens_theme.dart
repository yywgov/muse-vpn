// 穿云 1.19.0 P5 主题；1.25.0 只留 浅色 / 纯黑 / 暖纸（终端绿删去，旧值读作纯黑；「默认」只是内部的按深浅色）。
// 浅色、纯黑复用已有的配色（纯黑即 1.6.0 C7 / 1.16.0 B9 的纯黑背景）；暖纸是一套固定的令牌色板，
// 正文与次要文字对每一层表面都满足 WCAG 4.5:1（测试 v1190_theme_test 校验）。
// Part of 穿云 (GPLv3).

import 'package:flutter/material.dart';

enum MuseThemeStyle {
  /// 默认：按 外观 › 深浅色（跟随系统 / 浅色 / 深色，含纯黑开关），即 1.18 的行为
  auto('auto', '默认'),
  light('light', '浅色'),
  black('black', '纯黑'),
  paper('paper', '暖纸');

  const MuseThemeStyle(this.key, this.title);

  final String key;
  final String title;

  /// 1.25.0：删掉的终端绿读作纯黑（深色系 → 纯黑）。
  static MuseThemeStyle fromKey(String? key) => key == 'terminal' ? black : (values.where((e) => e.key == key).firstOrNull ?? auto);

  /// 这个主题固定的深浅；默认主题为 null（按深浅色设置）。
  ThemeMode? get forcedMode => switch (this) {
    auto => null,
    light || paper => ThemeMode.light,
    black => ThemeMode.dark,
  };

  /// 自带色板的主题（主题色不生效）。
  bool get ownPalette => this == paper;

  String get describe => switch (this) {
    auto => '按「深浅色」设置',
    light => '始终浅色',
    black => '纯黑背景，有机发光屏幕更省电',
    paper => '米色纸面、深棕文字，自带配色',
  };
}

/// 暖纸：米色纸面、深棕文字、赭石强调色。
const museWarmPaperScheme = ColorScheme(
  brightness: Brightness.light,
  primary: Color(0xFF8B4513),
  onPrimary: Color(0xFFFFFFFF),
  primaryContainer: Color(0xFFF2D9C2),
  onPrimaryContainer: Color(0xFF3E1C05),
  secondary: Color(0xFF6B5B2E),
  onSecondary: Color(0xFFFFFFFF),
  secondaryContainer: Color(0xFFEADFB8),
  onSecondaryContainer: Color(0xFF2E2608),
  tertiary: Color(0xFF2F6B5A),
  onTertiary: Color(0xFFFFFFFF),
  tertiaryContainer: Color(0xFFCFE8DE),
  onTertiaryContainer: Color(0xFF0E2E25),
  error: Color(0xFFA32A1F),
  onError: Color(0xFFFFFFFF),
  errorContainer: Color(0xFFF7D4CE),
  onErrorContainer: Color(0xFF410A05),
  surface: Color(0xFFF6EFDF),
  onSurface: Color(0xFF2E2418),
  onSurfaceVariant: Color(0xFF5A4A36),
  surfaceDim: Color(0xFFE3D7BE),
  surfaceBright: Color(0xFFFBF6EA),
  surfaceContainerLowest: Color(0xFFFFFBF2),
  surfaceContainerLow: Color(0xFFF3EBD9),
  surfaceContainer: Color(0xFFEFE6D2),
  surfaceContainerHigh: Color(0xFFE9DFC8),
  surfaceContainerHighest: Color(0xFFE3D7BE),
  outline: Color(0xFF8A7A62),
  outlineVariant: Color(0xFFD4C6AA),
  shadow: Color(0xFF000000),
  scrim: Color(0xFF000000),
  inverseSurface: Color(0xFF3A3024),
  onInverseSurface: Color(0xFFF6EFDF),
  inversePrimary: Color(0xFFF0B48A),
  surfaceTint: Color(0xFF8B4513),
);

/// 主题自带的色板（只有暖纸有）；其余返回 null，用主题色生成的配色。
ColorScheme? museThemeOwnScheme(MuseThemeStyle style) => switch (style) {
  MuseThemeStyle.paper => museWarmPaperScheme,
  _ => null,
};

/// 揭开过渡的时长（标准档）；精简档淡入用 [museThemeFadeMs]。
const museThemeRevealMs = 400;
const museThemeFadeMs = 200;
