// 穿云 1.20.3 外观 › 配色；1.25.0 只留 浅色 / 纯黑 / 暖纸 三选一；1.35.0 只留「浅色」「深色」两种（用户 2026-12-17 要求）：
// 暖纸删去（旧值读作浅色），纯黑并入深色（近黑底 + 深灰拟物卡，存储键仍是 black，旧版本读到同样结果）。
// 存储沿用原来的键（theme_mode、muse_theme_style），这里只做双向映射（纯逻辑，测试 v1350_theme_test）。
// 旧值读进来：深色系（深色、纯黑、终端绿、跟随系统且系统为深色）→ 深色；浅色系（浅色、暖纸、跟随系统且系统为浅色）→ 浅色。
// Part of 穿云 (GPLv3).

import 'package:hiddify/core/theme/app_theme_mode.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_theme.dart';

enum MuseColorChoice {
  light('light', '浅色'),
  dark('black', '深色');

  const MuseColorChoice(this.key, this.title);

  final String key;
  final String title;

  /// 旧设置读进来（见文件头）。[platformDark]：系统当前是否深色，只给「跟随系统」的旧值用。
  static MuseColorChoice read({required AppThemeMode mode, required MuseThemeStyle style, bool platformDark = false}) => switch (style) {
    MuseThemeStyle.black => dark,
    MuseThemeStyle.light => light,
    MuseThemeStyle.auto => switch (mode) {
      AppThemeMode.system => platformDark ? dark : light,
      AppThemeMode.light => light,
      AppThemeMode.dark || AppThemeMode.black => dark,
    },
  };

  /// 选中后要写的值：主题键与深浅色（深浅色只是让旧版本读到同样的结果，主题自己就定了深浅）。
  (MuseThemeStyle style, AppThemeMode mode) get target => switch (this) {
    light => (MuseThemeStyle.light, AppThemeMode.light),
    dark => (MuseThemeStyle.black, AppThemeMode.black),
  };
}
