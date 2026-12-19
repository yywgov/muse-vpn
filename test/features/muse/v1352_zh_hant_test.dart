// 穿云 1.35.2 第二批 #7：繁体中文——系统语言 zh-Hant / zh-TW / zh-HK / zh-MO 自动显示繁体，其余中文简体。
// 守住：判定规则、转换与 OpenCC 结果逐条一致、每条简体文案都有繁体（完整性）、lib 的 Text 都是会转换的
// 子类、自带控件吃 String 的地方都包了 museZh、MuseHei 没有繁体字形所以繁体走系统字体、
// 页面在繁体下渲染出的文字与读屏标签里没有简体专用字、不出现其他 APP 名。
// Part of 穿云 (GPLv3).

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart' as m;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/localization/locale_extensions.dart';
import 'package:hiddify/core/localization/zh_hant.dart';
import 'package:hiddify/core/localization/zh_hant_data.dart';
import 'package:hiddify/core/localization/zh_text.dart';
import 'package:hiddify/features/muse/data/changelog.dart';
import 'package:hiddify/features/muse/home/muse_home_page.dart';
import 'package:hiddify/features/muse/logic/error_text.dart';
import 'package:hiddify/features/muse/nodes/muse_nodes_page.dart';
import 'package:hiddify/features/muse/shell/muse_shell.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_theme.dart';
import 'package:hiddify/features/settings/overview/settings_page.dart';
import 'package:hiddify/gen/translations.g.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'shot_harness.dart';

/// 与 tool/zh_hant/gen.py 的 LIT 一致：单 / 双 / 三引号字面量（可带 r 前缀）
final _lit = RegExp(r"""r?(?:'''[\s\S]*?'''|\"\"\"[\s\S]*?\"\"\"|'(?:[^'\\\n]|\\.)*'|"(?:[^"\\\n]|\\.)*")""");
final _cjk = RegExp(r'[\u3400-\u9fff]');

String _stripLineComments(String src) => src.split('\n').map((l) => l.trimLeft().startsWith('//') ? '' : l).join('\n');

Iterable<File> _libDart() => Directory('lib').listSync(recursive: true).whereType<File>().where((f) {
  final p = f.path.replaceAll('\\', '/');
  return p.endsWith('.dart') && !p.startsWith('lib/gen/') && !p.endsWith('zh_hant_data.dart');
});

/// lib 字面量 + 翻译 json 里所有含汉字的文案（与生成器同一规则）
Set<String> _appTexts() {
  final out = <String>{};
  for (final f in _libDart()) {
    for (final mm in _lit.allMatches(_stripLineComments(f.readAsStringSync()))) {
      if (_cjk.hasMatch(mm.group(0)!)) out.add(mm.group(0)!);
    }
  }
  void walk(Object? v) {
    if (v is Map) v.values.forEach(walk);
    if (v is String && _cjk.hasMatch(v)) out.add(v);
  }

  for (final f in Directory('assets/translations').listSync().whereType<File>().where((f) => f.path.endsWith('.json'))) {
    walk(jsonDecode(f.readAsStringSync()));
  }
  return out;
}

Map<String, String> _golden() => (jsonDecode(File('test/fixtures/zh_hant_golden.json').readAsStringSync()) as Map).cast<String, String>();

/// 简体专用字：单字表里有、且不会作为繁体结果出现的字
final Set<int> _simplifiedOnly = () {
  final values = museZhHantCharValues.runes.toSet();
  return museZhHantCharKeys.runes.where((c) => !values.contains(c)).toSet();
}();

/// OpenCC 结果里本来就保留的字（如「皇后」的后）不算
final Set<int> _keptByOpenCc = _golden().values.expand((v) => v.runes).where(_simplifiedOnly.contains).toSet();

List<String> _leftovers(String s) => [
  for (final c in s.runes)
    if (_simplifiedOnly.contains(c) && !_keptByOpenCc.contains(c)) String.fromCharCode(c),
];

/// 读 TTF 的 cmap（format 4），返回覆盖的码位
Set<int> _cmap(String path) {
  final b = ByteData.sublistView(File(path).readAsBytesSync());
  final numTables = b.getUint16(4);
  var cmapOff = -1;
  for (var i = 0; i < numTables; i++) {
    final rec = 12 + i * 16;
    final tag = String.fromCharCodes([for (var k = 0; k < 4; k++) b.getUint8(rec + k)]);
    if (tag == 'cmap') cmapOff = b.getUint32(rec + 8);
  }
  expect(cmapOff, greaterThan(0));
  final n = b.getUint16(cmapOff + 2);
  final out = <int>{};
  for (var i = 0; i < n; i++) {
    final sub = cmapOff + b.getUint32(cmapOff + 4 + i * 8 + 4);
    if (b.getUint16(sub) != 4) continue;
    final segX2 = b.getUint16(sub + 6);
    final ends = sub + 14, starts = ends + segX2 + 2, deltas = starts + segX2, ranges = deltas + segX2;
    for (var s = 0; s < segX2 ~/ 2; s++) {
      final end = b.getUint16(ends + s * 2), start = b.getUint16(starts + s * 2);
      final delta = b.getInt16(deltas + s * 2), ro = b.getUint16(ranges + s * 2);
      for (var c = start; c <= end && c != 0xFFFF; c++) {
        int g;
        if (ro == 0) {
          g = (c + delta) & 0xFFFF;
        } else {
          final at = ranges + s * 2 + ro + (c - start) * 2;
          g = b.getUint16(at);
          if (g != 0) g = (g + delta) & 0xFFFF;
        }
        if (g != 0) out.add(c);
      }
    }
  }
  return out;
}

const _otherApps = ['Clash', 'FlClash', 'Hiddify', 'mihomo', 'v2ray', 'V2Ray', 'Shadowrocket', 'Quantumult', 'Surge', 'Stash', 'Loon', '小火箭', '小火劍', '圈X'];

void main() {
  tearDown(() => MuseZh.debugSet(hant: false));

  group('判定：哪些系统语言用繁体', () {
    test('zh-Hant（任意地区）、zh-TW、zh-HK、zh-MO 是繁体；zh、zh-CN、zh-SG、zh-Hans-* 与非中文是简体', () {
      bool h(String tag) {
        final p = tag.split('-');
        return MuseZh.isHantLocale(
          Locale.fromSubtags(
            languageCode: p[0],
            scriptCode: p.length > 1 && p[1].length == 4 ? p[1] : null,
            countryCode: p.length > 1 && p.last.length == 2 ? p.last : null,
          ),
        );
      }

      for (final t in ['zh-Hant', 'zh-Hant-TW', 'zh-Hant-HK', 'zh-Hant-MO', 'zh-Hant-CN', 'zh-TW', 'zh-HK', 'zh-MO']) {
        expect(h(t), isTrue, reason: t);
      }
      for (final t in ['zh', 'zh-CN', 'zh-SG', 'zh-Hans', 'zh-Hans-CN', 'zh-Hans-TW', 'zh-Hans-HK', 'en-US', 'ja-JP', 'en-TW']) {
        expect(h(t), isFalse, reason: t);
      }
    });

    test('按系统语言列表里第一个中文定；没有中文用简体；地区 MO 归 HK', () {
      expect(MuseZh.syncWith(const [Locale('en', 'US'), Locale('zh', 'TW')]), isTrue);
      expect(MuseZh.hant, isTrue);
      expect(MuseZh.appLocale, const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant', countryCode: 'TW'));
      MuseZh.syncWith(const [Locale('zh', 'CN'), Locale('zh', 'TW')]);
      expect(MuseZh.hant, isFalse);
      expect(MuseZh.appLocale, const Locale('zh', 'CN'));
      MuseZh.syncWith(const [Locale('en', 'US')]);
      expect(MuseZh.hant, isFalse);
      MuseZh.syncWith(const [Locale('zh', 'MO')]);
      expect(MuseZh.hant, isTrue);
      expect(MuseZh.region, 'HK');
      expect(MuseZh.supportedLocales, contains(MuseZh.appLocale));
    });
  });

  group('转换', () {
    test('简体时 museZh 原样；繁体时转换，null 原样', () {
      expect(museZh('网络连接失败'), '网络连接失败');
      expect(museZh<String?>(null), isNull);
      MuseZh.debugSet(hant: true);
      expect(museZh('网络连接失败，请检查设置'), '網絡連接失敗，請檢查設置');
      expect(museZh('后台运行'), '後臺運行');
      expect(museZh('干净'), '乾淨');
      expect(museZh('VLESS · TLS 123 ms'), 'VLESS · TLS 123 ms');
      expect(museZh<String?>(null), isNull);
      expect(museZh('🇭🇰 香港 01'), '🇭🇰 香港 01');
    });

    test('每条文案（lib 字面量 + 翻译 json）都在对照表里，且转换结果与 OpenCC 一致（完整性）', () {
      final golden = _golden();
      final texts = _appTexts();
      final missing = texts.where((t) => !golden.containsKey(t)).toList();
      expect(missing, isEmpty, reason: '新增 / 改过的中文文案要重跑 python3 tool/zh_hant/gen.py：\n${missing.take(20).join('\n')}');
      final wrong = <String>[];
      for (final t in texts) {
        if (MuseZh.toHant(t) != golden[t]) wrong.add('$t\n  → ${MuseZh.toHant(t)}\n  ≠ ${golden[t]}');
      }
      expect(wrong, isEmpty, reason: wrong.take(10).join('\n'));
      expect(texts.length, greaterThan(2000));
    });

    test('每条文案转换后不再有简体专用字（每个简体文案都有繁体）', () {
      final bad = <String>[];
      for (final t in _appTexts()) {
        final left = _leftovers(MuseZh.toHant(t));
        if (left.isNotEmpty) bad.add('$t → ${left.join()}');
      }
      expect(bad, isEmpty, reason: bad.take(20).join('\n'));
    });

    test('错误映射（英文错误 → 中文说明）的结果也能转成繁体', () {
      MuseZh.debugSet(hant: true);
      for (final raw in ['connection refused', 'i/o timeout', 'no such host', 'certificate has expired', 'context deadline exceeded']) {
        final zh = museUserText(raw);
        expect(_cjk.hasMatch(zh), isTrue, reason: raw);
        expect(_leftovers(museZh(zh)), isEmpty, reason: '$raw → $zh');
      }
    });

    test('繁体转换不带进其他 APP 名；1.35.2 更新说明（繁体）里没有其他 APP 名', () {
      for (final t in [..._appTexts(), for (final v in museChangelog.values) ...v]) {
        final h = MuseZh.toHant(t);
        for (final w in _otherApps) {
          if (h.contains(w)) expect(t.contains(w), isTrue, reason: '转换带进了 $w：$t');
        }
      }
      final latest = (museChangelog['1.35.2'] ?? const <String>[]).map(MuseZh.toHant).join('\n');
      for (final w in _otherApps) {
        expect(latest.contains(w), isFalse, reason: w);
      }
    });
  });

  group('字体', () {
    test('内置 MuseHei 是简体子集：有简体字形，没有繁体字形', () {
      final cov = _cmap('assets/fonts/MuseHei-Regular.ttf');
      for (final c in '网络设置订阅节点连接'.runes) {
        expect(cov.contains(c), isTrue, reason: String.fromCharCode(c));
      }
      final hantOnly = '網絡設訂閱節點連'.runes.where((c) => !cov.contains(c)).length;
      expect(hantOnly, greaterThanOrEqualTo(7), reason: 'MuseHei 若补上了繁体字形，可改回繁体也用 MuseHei');
    });

    // 1.37.0：按本测试原注「MuseHei 若补上了繁体字形，可改回繁体也用 MuseHei」的思路等价改：繁体改用内置的繁中子集
    // MuseHeiTC（有繁体字形，见 v1370_type_test 的 cmap 检查），仍然不用简体子集 MuseHei；子集外的字照旧由系统按繁体 locale 回退。
    test('简体用 MuseHei；繁体不用 MuseHei（主字体 = 内置繁中 MuseHeiTC，回退里也去掉 MuseHei），系统按繁体 locale 回退', () {
      expect(AppLocale.zhCn.preferredFontFamily, MuseFont.cjk);
      expect(MuseFont.fallback, contains(MuseFont.cjk));
      expect(MuseFont.fallback, isNot(contains(MuseFont.cjkTC)));
      expect(MuseFont.cjkFace, MuseFont.cjk);
      MuseZh.debugSet(hant: true);
      expect(AppLocale.zhCn.preferredFontFamily, MuseFont.cjkTC);
      expect(AppLocale.zhCn.preferredFontFamily, isNot(MuseFont.cjk));
      expect(MuseFont.fallback, isNot(contains(MuseFont.cjk)));
      expect(MuseFont.fallback.first, MuseFont.cjkTC);
      expect(MuseFont.cjkFace, MuseFont.cjkTC);
      expect(MuseZh.appLocale.scriptCode, 'Hant');
    });

    test('源码：主题对空字体名用系统字体；应用 locale 与 supportedLocales 跟简繁走；切换时页面整体重建', () {
      final theme = File('lib/core/theme/app_theme.dart').readAsStringSync();
      expect(theme, contains('fontFamily: _family,'));
      final app = File('lib/features/app/widget/app.dart').readAsStringSync();
      expect(app, contains('locale: zhLocale,'));
      expect(app, contains('supportedLocales: MuseZh.supportedLocales,'));
      expect(app, contains('child = KeyedSubtree(key: ValueKey(zhLocale), child: child);'));
      expect(app, contains('MuseZhLocaleObserver('));
      expect(File('lib/bootstrap.dart').readAsStringSync(), contains('MuseZh.syncWithSystem();'));
      final flap = File('lib/features/muse/widget/muse_split_flap.dart').readAsStringSync();
      expect(flap, isNot(contains('fontFamily: MuseFont.cjk,')));
    });
  });

  group('Text 子类与自带控件', () {
    testWidgets('lib 的 Text：简体原样；繁体转文字、Text.rich 每段、semanticsLabel；仍是 Flutter 的 Text', (t) async {
      Widget app() => const Directionality(
        textDirection: TextDirection.ltr,
        child: Column(
          children: [
            Text('网络设置', key: ValueKey('a')),
            Text.rich(TextSpan(text: '订阅', children: [TextSpan(text: '节点')]), key: ValueKey('b')),
            Text('延迟', semanticsLabel: '延迟较高', key: ValueKey('c')),
          ],
        ),
      );
      final h = t.ensureSemantics();
      await t.pumpWidget(app());
      expect(find.text('网络设置'), findsOneWidget);
      expect(t.widget(find.byKey(const ValueKey('a'))), isA<m.Text>());
      MuseZh.debugSet(hant: true);
      await t.pumpWidget(const SizedBox());
      await t.pumpWidget(app());
      // Text 的 data 仍是简体（find.text 照旧能找），排出来的字是繁体
      expect(t.renderObject<RenderParagraph>(find.descendant(of: find.byKey(const ValueKey('a')), matching: find.byType(RichText))).text.toPlainText(), '網絡設置');
      final rich = t.renderObject<RenderParagraph>(find.descendant(of: find.byKey(const ValueKey('b')), matching: find.byType(RichText)));
      expect(rich.text.toPlainText(), '訂閱節點');
      expect(find.bySemanticsLabel('延遲較高'), findsOneWidget);
      h.dispose();
    });

    test('源码：lib 里用到 Text 的库都隐藏了 Flutter 的 Text、改用 zh_text.dart', () {
      final use = RegExp(r'(?<![\w.$])Text(\.rich)?\(');
      final imp = RegExp(r"^import 'package:flutter/(material|widgets|cupertino)\.dart'([^;]*);", multiLine: true);
      final bad = <String>[];
      for (final f in _libDart()) {
        final p = f.path.replaceAll('\\', '/');
        final src = f.readAsStringSync();
        if (RegExp(r'^part of ', multiLine: true).hasMatch(src) || p.endsWith('zh_text.dart')) continue;
        final code = _stripLineComments(src).replaceAll(_lit, "''");
        var body = code;
        for (final part in RegExp(r"^part '([^']+)';", multiLine: true).allMatches(src)) {
          final pf = File('${f.parent.path}/${part.group(1)}');
          if (pf.existsSync()) body += _stripLineComments(pf.readAsStringSync()).replaceAll(_lit, "''");
        }
        if (!use.hasMatch(body)) continue;
        final imports = imp.allMatches(src).toList();
        if (imports.isEmpty) continue;
        if (imports.any((i) => !i.group(2)!.contains('Text') && !i.group(2)!.contains(' show '))) bad.add(p);
        if (!src.contains("import 'package:hiddify/core/localization/zh_text.dart';")) bad.add('$p（缺 zh_text 导入）');
      }
      expect(bad, isEmpty, reason: bad.join('\n'));
    });

    test('源码：输入框提示 / Tooltip / Semantics 标签的中文字面量都包了 museZh（自带控件不走 lib 的 Text）', () {
      final direct = RegExp(r'''(?:hintText|labelText|helperText|errorText|counterText|semanticLabel)\s*:\s*(?:const\s+)?['"][^'"\n]*[\u3400-\u9fff]''');
      final tooltip = RegExp(r'''(?:Tooltip\(\s*message|IconButton\([^)]*?tooltip)\s*:\s*['"][^'"\n]*[\u3400-\u9fff]''');
      final sem = RegExp(r'''Semantics\(\s*(?:[a-zA-Z]+:\s*[^,()]+,\s*)*?label\s*:\s*['"][^'"\n]*[\u3400-\u9fff]''');
      final bad = <String>[];
      for (final f in _libDart()) {
        final src = _stripLineComments(f.readAsStringSync());
        for (final re in [direct, tooltip, sem]) {
          for (final mm in re.allMatches(src)) {
            bad.add('${f.path}:${src.substring(0, mm.start).split('\n').length}  ${mm.group(0)}');
          }
        }
      }
      expect(bad, isEmpty, reason: bad.join('\n'));
      // 直接画字的 TextPainter、通知、托盘、可选择文字
      String read(String p) => File(p).readAsStringSync();
      expect(read('lib/features/muse/widget/muse_split_flap.dart'), contains('final c = museZh(raw);'));
      expect(read('lib/features/muse/home/route_map/muse_route_map.dart'), contains('TextSpan(text: museZh(text)'));
      expect(read('lib/features/muse/data/notify.dart'), contains('shownTitle = museZh(shownTitle);'));
      expect(read('lib/features/system_tray/notifier/system_tray_notifier.dart'), contains('label: museZh(e.label)'));
      expect(read('lib/features/app/widget/app.dart'), contains('title: museZh(Constants.appName)'));
      // Android 原生：常驻通知与提醒走 ChuanyunZh；资源有繁体（台湾 / 香港 / 澳门 / zh-Hant）
      expect(read('android/app/src/main/kotlin/com/hiddify/hiddify/bg/ChuanyunAlerts.kt'), contains('ChuanyunZh.t(rawTitle)'));
      expect(read('android/app/src/main/kotlin/com/hiddify/hiddify/bg/ServiceNotification.kt'), contains('ChuanyunZh.t(ChuanyunLabels.notificationText'));
      final base = RegExp(r'<string name="([^"]+)">').allMatches(read('android/app/src/main/res/values/strings.xml')).map((e) => e.group(1)).toSet();
      for (final q in ['values-zh-rTW', 'values-zh-rHK', 'values-zh-rMO', 'values-b+zh+Hant']) {
        final x = read('android/app/src/main/res/$q/strings.xml');
        expect(RegExp(r'<string name="([^"]+)">').allMatches(x).map((e) => e.group(1)).toSet(), base, reason: q);
        expect(x, contains('<string name="app_name">穿雲</string>'));
        expect(_leftovers(RegExp(r'>([^<]*)</string>').allMatches(x).map((e) => e.group(1)).join()), isEmpty, reason: q);
      }
    });
  });

  group('页面在繁体下没有简体专用字', () {
    Future<List<String>> shown(WidgetTester t, Widget page, int tab) async {
      MuseZh.debugSet(hant: true);
      final c = await museShotContainer(t);
      museShotView(t, size: const Size(390, 844), dpr: 2);
      final h = t.ensureSemantics();
      await t.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp(
            theme: museShotTheme(MuseThemeStyle.light, family: ''),
            locale: MuseZh.appLocale,
            supportedLocales: MuseZh.supportedLocales,
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: MuseShellFrame(isMobile: true, currentIndex: tab, onTap: (_) {}, child: page),
          ),
        ),
      );
      await t.pump(const Duration(milliseconds: 300));
      await t.pump(const Duration(seconds: 1));
      final out = <String>[];
      void visit(RenderObject r) {
        if (r is RenderParagraph) out.add(r.text.toPlainText());
        r.visitChildren(visit);
      }

      visit(t.binding.renderViews.first);
      void sem(SemanticsNode n) {
        if (n.label.isNotEmpty) out.add(n.label);
        if (n.tooltip.isNotEmpty) out.add(n.tooltip);
        n.visitChildren((c) {
          sem(c);
          return true;
        });
      }

      final root = t.binding.renderViews.first.owner?.semanticsOwner?.rootSemanticsNode;
      if (root != null) sem(root);
      h.dispose();
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump(const Duration(seconds: 1));
      return out;
    }

    for (final e in <String, (Widget, int)>{
      '首页': (const MuseHomePage(), 0),
      '节点页': (const MuseNodesPage(), 1),
      '设置': (const SettingsPage(), 2),
    }.entries) {
      testWidgets(e.key, (t) async {
        final texts = await shown(t, e.value.$1, e.value.$2);
        expect(texts.where((s) => _cjk.hasMatch(s)), isNotEmpty, reason: '${e.key} 应有中文');
        final bad = [
          for (final s in texts)
            if (_leftovers(s).isNotEmpty) '$s（${_leftovers(s).join()}）',
        ];
        expect(bad, isEmpty, reason: bad.join('\n'));
        for (final w in ['小火箭', '圈X']) {
          expect(texts.any((s) => s.contains(w)), isFalse);
        }
      });
    }
  });
}
