// 穿云 1.19.0 P5 主题；1.25.0 只留 浅色 / 纯黑 / 暖纸；1.35.0 只留 浅色 / 深色（用户 2026-12-17）：
// 暖纸删去，旧值 paper 读作浅色；纯黑并入深色（键仍是 black，配色改为近黑底 + 深灰拟物卡，见 muse_tokens_color.dart）。
// 终端绿（1.25.0 已删）仍读作深色。「默认」只是内部的按深浅色。
// Part of 穿云 (GPLv3).

import 'package:flutter/material.dart';

enum MuseThemeStyle {
  /// 默认：按 外观 › 深浅色（跟随系统 / 浅色 / 深色），即 1.18 的行为
  auto('auto', '默认'),
  light('light', '浅色'),
  black('black', '深色');

  const MuseThemeStyle(this.key, this.title);

  final String key;
  final String title;

  /// 1.25.0：删掉的终端绿读作深色；1.35.0：删掉的暖纸读作浅色。
  static MuseThemeStyle fromKey(String? key) => switch (key) {
    'terminal' => black,
    'paper' => light,
    _ => values.where((e) => e.key == key).firstOrNull ?? auto,
  };

  /// 这个主题固定的深浅；默认主题为 null（按深浅色设置）。
  ThemeMode? get forcedMode => switch (this) {
    auto => null,
    light => ThemeMode.light,
    black => ThemeMode.dark,
  };

  String get describe => switch (this) {
    auto => '按「深浅色」设置',
    light => '始终浅色',
    black => '始终深色',
  };
}

/// 揭开过渡的时长（标准档）；精简档淡入用 [museThemeFadeMs]。
const museThemeRevealMs = 400;
const museThemeFadeMs = 200;
