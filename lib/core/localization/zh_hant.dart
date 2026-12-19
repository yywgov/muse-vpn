// 穿云 1.35.2 第二批 #7：繁体中文。
//
// 系统语言是繁体中文（zh-Hant / zh-TW / zh-HK / zh-MO）时，应用里所有文案自动显示繁体；
// 其余中文（及非中文系统）显示简体。文案仍只写一份简体，显示时用 OpenCC 数据（s2tw：
// 简体 → 台湾正体字形 + 常用词组，不换用词）逐字 / 逐词转换，见 [MuseZh.toHant]：
//   · Text / Text.rich：lib 内的 Text 是本库的 [Text]（zh_text.dart），build 时转换；
//   · Flutter 自带控件吃 String 的地方（输入框提示、Tooltip、Semantics 标签、窗口标题、
//     托盘菜单、系统通知、直接画字的 TextPainter）在交给控件前调 [museZh]。
// 内置 MuseHei 是思源黑体简体子集，不含繁体字形（v1352_zh_hant_test 读字体 cmap 守住），
// 所以繁体时不用 MuseHei；1.37.0 起改用内置的繁中子集 MuseHeiTC（与 MuseHei 同字重、同行高），
// 子集外的字交给系统字体，并把应用 locale 设成 zh-Hant-TW / zh-Hant-HK，让系统按繁体字形回退。
// 数据由 tool/zh_hant/gen.py 生成（lib/core/localization/zh_hant_data.dart）。

import 'dart:ui' as ui;

import 'package:flutter/widgets.dart' show WidgetsBindingObserver;
import 'package:hiddify/core/localization/zh_hant_data.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

abstract final class MuseZh {
  static bool _hant = false;
  static String _region = 'TW';

  /// 当前是否显示繁体。
  static bool get hant => _hant;

  /// 繁体时的地区（TW / HK；MO 归 HK，只用于 Flutter 自带控件的本地化与字形回退）。
  static String get region => _region;

  /// 按系统语言列表决定简繁：取列表里第一个中文；没有中文时用简体。
  static bool syncWith(List<ui.Locale> locales) {
    final zh = locales.where((l) => l.languageCode == 'zh').firstOrNull;
    final next = zh != null && isHantLocale(zh);
    final region = zh == null ? 'TW' : _regionOf(zh);
    final changed = next != _hant || region != _region;
    _hant = next;
    _region = region;
    if (changed) _cache.clear();
    return changed;
  }

  /// 读系统当前的语言列表。
  static bool syncWithSystem() => syncWith(ui.PlatformDispatcher.instance.locales);

  /// 测试用：直接设简繁。
  static void debugSet({required bool hant, String region = 'TW'}) {
    _hant = hant;
    _region = region;
    _cache.clear();
  }

  /// zh-Hant（任意地区）、zh-TW、zh-HK、zh-MO 是繁体；其余中文（zh、zh-CN、zh-SG、zh-Hans-*）是简体。
  static bool isHantLocale(ui.Locale l) {
    if (l.languageCode != 'zh') return false;
    final script = l.scriptCode?.toLowerCase();
    if (script == 'hant') return true;
    if (script == 'hans') return false;
    return const {'TW', 'HK', 'MO'}.contains(l.countryCode?.toUpperCase());
  }

  static String _regionOf(ui.Locale l) => switch (l.countryCode?.toUpperCase()) {
    'HK' || 'MO' => 'HK',
    _ => 'TW',
  };

  /// 应用（MaterialApp）用的 locale：简体 zh-CN；繁体 zh-Hant-TW / zh-Hant-HK。
  static ui.Locale get appLocale =>
      _hant ? ui.Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant', countryCode: _region) : const ui.Locale('zh', 'CN');

  /// MaterialApp.supportedLocales：简体 + 两个繁体地区。
  static const supportedLocales = [
    ui.Locale('zh', 'CN'),
    ui.Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant', countryCode: 'TW'),
    ui.Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant', countryCode: 'HK'),
  ];

  static final Map<String, String> _cache = {};
  static Map<int, int>? _chars;
  static Map<String, String>? _phrases;

  static Map<int, int> get _charMap {
    final m = _chars;
    if (m != null) return m;
    final keys = museZhHantCharKeys.runes.toList();
    final values = museZhHantCharValues.runes.toList();
    return _chars = {for (var i = 0; i < keys.length; i++) keys[i]: values[i]};
  }

  static Map<String, String> get _phraseMap {
    final m = _phrases;
    if (m != null) return m;
    final out = <String, String>{};
    for (final kv in museZhHantPhrases.split('|')) {
      final i = kv.indexOf('=');
      if (i > 0) out[kv.substring(0, i)] = kv.substring(i + 1);
    }
    return _phrases = out;
  }

  static bool _isCjk(int c) => (c >= 0x4E00 && c <= 0x9FFF) || (c >= 0x3400 && c <= 0x4DBF);

  /// 简体 → 繁体（不看当前设置，总是转换）。从左到右：最长词组优先，否则查单字表，都没有原样保留。
  /// 与 tool/zh_hant/gen.py 的 py_convert 逐字一致。
  static String toHant(String s) {
    if (s.isEmpty) return s;
    final cached = _cache[s];
    if (cached != null) return cached;
    final units = s.codeUnits;
    var any = false;
    for (final u in units) {
      if (_isCjk(u)) {
        any = true;
        break;
      }
    }
    if (!any) return s;
    final chars = _charMap;
    final phrases = _phraseMap;
    final out = StringBuffer();
    final n = s.length;
    var i = 0;
    while (i < n) {
      final c = s.codeUnitAt(i);
      if (_isCjk(c)) {
        String? hit;
        for (var len = museZhHantMaxPhrase < n - i ? museZhHantMaxPhrase : n - i; len > 1; len--) {
          final w = s.substring(i, i + len);
          final p = phrases[w];
          if (p != null) {
            hit = p;
            i += len;
            break;
          }
        }
        if (hit != null) {
          out.write(hit);
          continue;
        }
        out.writeCharCode(chars[c] ?? c);
        i++;
      } else {
        out.writeCharCode(c);
        i++;
      }
    }
    final r = out.toString();
    if (_cache.length > 4096) _cache.clear();
    _cache[s] = r;
    return r;
  }
}

/// 显示用：繁体时转繁体，简体时原样（null 原样）。交给 Flutter 自带控件的 String 都过一遍。
T museZh<T extends String?>(T s) => (s == null || !MuseZh.hant) ? s : MuseZh.toHant(s) as T;

/// 可空版本。
String? museZhOrNull(String? s) => s == null ? null : museZh(s);

/// 当前应用 locale（简体 zh-CN / 繁体 zh-Hant-TW、zh-Hant-HK）。应用根部 watch；
/// 系统语言变了由 App 的 didChangeLocales 调 [MuseZhLocaleNotifier.syncWithSystem]。
final museZhLocaleProvider = NotifierProvider<MuseZhLocaleNotifier, ui.Locale>(MuseZhLocaleNotifier.new);

class MuseZhLocaleNotifier extends Notifier<ui.Locale> {
  @override
  ui.Locale build() => MuseZh.appLocale;

  void syncWithSystem() {
    MuseZh.syncWithSystem();
    state = MuseZh.appLocale;
  }
}

/// 系统语言变化的监听（App 根部注册）。
class MuseZhLocaleObserver with WidgetsBindingObserver {
  MuseZhLocaleObserver(this.onChange);
  final void Function() onChange;

  @override
  void didChangeLocales(List<ui.Locale>? locales) => onChange();
}
