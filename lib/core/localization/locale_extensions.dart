import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart' show MuseFont;
import 'package:hiddify/gen/fonts.gen.dart';
import 'package:hiddify/gen/translations.g.dart';
import 'package:hiddify/core/localization/zh_hant.dart' show MuseZh;

extension AppLocaleX on AppLocale {
  /// 1.19.2: the bundled Chinese face (思源黑体 subset, MuseHei) on every platform — Android and
  /// Windows read the same; Windows keeps the bundled Emoji face as the fallback for flags (it was
  /// the primary family before, Chinese falling back to the system font).
  /// 1.35.2：繁体时为空（系统字体）——MuseHei 只有简体字形，繁体字会一半 MuseHei 一半系统字体。
  String get preferredFontFamily => MuseZh.hant ? '' : MuseFont.cjk;

  List<String>? get preferredFontFallback => kIsWeb || !Platform.isWindows ? null : const [FontFamily.emoji];

  String get localeName => "简体中文";
}
