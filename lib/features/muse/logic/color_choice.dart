// 穿云 1.20.3 外观 › 配色；1.25.0 只留 浅色 / 纯黑 / 暖纸 三选一（用户 2026-12-11 要求删去其余主题）。
// 存储沿用原来的键（theme_mode、muse_theme_style），这里只做双向映射（纯逻辑，测试 v1250_theme_test）。
// 旧值读进来：深色系（深色、纯黑、终端绿、跟随系统且系统为深色）→ 纯黑；浅色系（浅色、跟随系统且系统为浅色）→ 浅色；
// 暖纸不变。旧的「系统深色时纯黑」开关不再读。
// Part of 穿云 (GPLv3).

import 'package:hiddify/core/theme/app_theme_mode.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_theme.dart';

enum MuseColorChoice {
  light('light', '浅色'),
  black('black', '纯黑'),
  paper('paper', '暖纸');

  const MuseColorChoice(this.key, this.title);

  final String key;
  final String title;

  /// 自带色板（主题色不生效，外观页隐藏主题色）
  bool get ownPalette => this == paper;

  /// 旧设置读进来（见文件头）。[platformDark]：系统当前是否深色，只给「跟随系统」的旧值用。
  static MuseColorChoice read({required AppThemeMode mode, required MuseThemeStyle style, bool platformDark = false}) => switch (style) {
    MuseThemeStyle.paper => paper,
    MuseThemeStyle.black => black,
    MuseThemeStyle.light => light,
    MuseThemeStyle.auto => switch (mode) {
      AppThemeMode.system => platformDark ? black : light,
      AppThemeMode.light => light,
      AppThemeMode.dark || AppThemeMode.black => black,
    },
  };

  /// 选中后要写的值：主题键与深浅色（深浅色只是让旧版本读到同样的结果，主题自己就定了深浅）。
  (MuseThemeStyle style, AppThemeMode mode) get target => switch (this) {
    light => (MuseThemeStyle.light, AppThemeMode.light),
    black => (MuseThemeStyle.black, AppThemeMode.black),
    paper => (MuseThemeStyle.paper, AppThemeMode.light),
  };
}
