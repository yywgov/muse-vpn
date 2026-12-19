// 穿云 1.37.0：文字排版全面检查（用户 12-20：有些地方不美观）。
// 覆盖 首页 / 节点 / 设置 / 分流 / 诊断，手机（Android）与桌面（Windows / macOS 同一套侧栏布局），简繁、浅深、
// 系统字号 1.0 与 1.5：
//   · 自动扫描：不溢出、字不被省略号截断、行首没有避头标点、行尾没有开括号（滚到底再扫一遍）；
//   · golden 截图（容差比较，MuseTolerantComparator）：每页 6 张，排版一变就报；
//   · 字体：繁中 MuseHeiTC 覆盖应用里每条繁体文案的字、与 MuseHei 同字重同行度量；数字等宽；
//     按钮 / 标签文字在框里垂直居中（墨迹量）；中英文数字混排的分隔点是半宽、点不落在行首。
// 更新 golden：flutter test --update-goldens test/features/muse/v1370_type_test.dart（排版有意改动时）。
// Part of 穿云 (GPLv3).

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/material.dart' as m show Text;
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/localization/zh_hant.dart';
import 'package:hiddify/core/theme/app_theme.dart';
import 'package:hiddify/core/theme/app_theme_mode.dart';
import 'package:hiddify/core/localization/zh_text.dart';
import 'package:hiddify/features/muse/home/muse_home_page.dart';
import 'package:hiddify/features/muse/logic/exit_asn.dart';
import 'package:hiddify/features/muse/logic/gemini_diag.dart';
import 'package:hiddify/features/muse/logic/svc_avail.dart';
import 'package:hiddify/features/muse/nodes/muse_nodes_page.dart';
import 'package:hiddify/features/muse/settings/diagnose_services.dart';
import 'package:hiddify/features/muse/settings/diagnose_sheet.dart';
import 'package:hiddify/features/muse/traffic/traffic_page.dart';
import 'package:hiddify/features/muse/widget/muse_fit_text.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart';
import 'package:hiddify/features/settings/overview/settings_page.dart';

import 'shot_harness.dart' show museCapture;
import 'type_harness.dart';

/// 五个页面：名字、golden 名、外壳里选中的一级页、页面
final _pages = <(String, String, int, Widget)>[
  ('首页', 'home', 0, const MuseHomePage()),
  ('节点', 'nodes', 1, const MuseNodesPage()),
  ('设置', 'settings', 2, const SettingsPage()),
  ('分流', 'traffic', 2, const MuseTrafficPage()),
  ('诊断', 'diagnose', 2, const MuseDiagnoseHubPage()),
];

/// 拍 golden 的环境（每页 6 张）：手机 简繁 × 浅深 × 1.0，手机 简浅 1.5，桌面 繁深 1.0
bool _golden(MuseTypeEnv e) =>
    (!e.desktop && e.scale == 1.0) || (!e.desktop && !e.hant && !e.dark && e.scale == 1.5) || (e.desktop && e.hant && e.dark && e.scale == 1.0);

/// 订阅名是用户自己起的、故意超长的测试数据：一行放不下时省略号是预期的（完整名字在订阅页）
const _allowTruncate = {'一个名字非常长的机场订阅', '一個名字非常長的機場訂閱'};

/// 诊断页的服务检测结果用固定数据（Gemini 地区不支持：会列原因和处理办法，字最多）
final _facts = MuseExitFacts(
  asn: const MuseAsnInfo(ip: '45.76.112.9', country: 'US', asn: 20473, org: 'The Constant Company', kind: MuseNetKind.datacenter, flagged: true),
  nodeRegion: 'US',
  googleRegion: 'HK',
  v6Country: '',
  v6Leak: false,
  dnsLeak: false,
  geminiRuleOn: true,
  quicBlocked: true,
  avail: {
    'gemini': const MuseAvailResult('gemini', MuseAvail.region, reason: 'Google 判定当前出口在不支持的地区', advice: '换美国、日本等支持地区的家宽节点', region: 'HK'),
    'chatgpt': const MuseAvailResult('chatgpt', MuseAvail.ok, reason: '', advice: ''),
    'youtube': const MuseAvailResult('youtube', MuseAvail.ok, reason: '', advice: ''),
  },
);

Set<int> _cmap(String path) {
  final b = ByteData.sublistView(File(path).readAsBytesSync());
  final off = _table(b, 'cmap');
  final n = b.getUint16(off + 2);
  final out = <int>{};
  for (var i = 0; i < n; i++) {
    final sub = off + b.getUint32(off + 4 + i * 8 + 4);
    final format = b.getUint16(sub);
    if (format == 4) {
      final segX2 = b.getUint16(sub + 6);
      for (var s = 0; s < segX2; s += 2) {
        final end = b.getUint16(sub + 14 + s);
        final start = b.getUint16(sub + 16 + segX2 + s);
        for (var c = start; c <= end && c != 0xFFFF; c++) {
          out.add(c);
        }
      }
    } else if (format == 12) {
      final groups = b.getUint32(sub + 12);
      for (var g = 0; g < groups; g++) {
        final start = b.getUint32(sub + 16 + g * 12), end = b.getUint32(sub + 20 + g * 12);
        for (var c = start; c <= end; c++) {
          out.add(c);
        }
      }
    }
  }
  return out;
}

int _table(ByteData b, String tag) {
  for (var i = 0; i < b.getUint16(4); i++) {
    final rec = 12 + i * 16;
    if (String.fromCharCodes([for (var k = 0; k < 4; k++) b.getUint8(rec + k)]) == tag) return b.getUint32(rec + 8);
  }
  fail('没有 $tag 表');
}

/// (usWeightClass, hhea 上沿, hhea 下沿, 行距, unitsPerEm)
(int, int, int, int, int) _metrics(String path) {
  final b = ByteData.sublistView(File(path).readAsBytesSync());
  final os2 = _table(b, 'OS/2'), hhea = _table(b, 'hhea'), head = _table(b, 'head');
  return (b.getUint16(os2 + 4), b.getInt16(hhea + 4), b.getInt16(hhea + 6), b.getInt16(hhea + 8), b.getUint16(head + 18));
}

void main() {
  final base = (goldenFileComparator as LocalFileComparator).basedir;
  goldenFileComparator = MuseTolerantComparator(base.resolve('v1370_type_test.dart'));

  group('页面排版扫描 + golden', () {
    for (final p in _pages) {
      for (final env in MuseTypeEnv.all) {
        testWidgets('${p.$1} ${env.name}：不溢出、不截断、标点不避头尾${_golden(env) ? '、golden' : ''}', (t) async {
          final errors = <String>[];
          final old = FlutterError.onError;
          FlutterError.onError = (d) => errors.add(d.exceptionAsString());
          museDiagServicesDebugFacts = _facts;
          try {
            await museTypePump(t, env, p.$3, p.$4);
            final problems = museTypeScan(t, allowTruncate: _allowTruncate);
            if (_golden(env)) {
              await expectLater(find.byKey(const ValueKey('type_shot')), matchesGoldenFile('goldens/v1370/${p.$2}_${env.slug}.png'));
            }
            // 滚到底，下面的字也扫一遍
            final scroll = find.byType(Scrollable);
            if (scroll.evaluate().isNotEmpty) {
              await t.drag(scroll.first, const Offset(0, -4000), warnIfMissed: false);
              await t.pump(const Duration(milliseconds: 600));
              problems.addAll(museTypeScan(t, allowTruncate: _allowTruncate).where((e) => !problems.contains(e)));
            }
            expect(errors.where((e) => e.contains('overflow') || e.contains('RenderFlex')), isEmpty, reason: '${p.$1} ${env.name}');
            expect(problems, isEmpty, reason: '${p.$1} ${env.name}');
          } finally {
            FlutterError.onError = old;
            museDiagServicesDebugFacts = null;
          }
          await museTypeDone(t);
        });
      }
    }
  });

  group('避头尾扫描器自己', () {
    testWidgets('能认出行首逗号、行尾开括号与截断；正常的不报', (t) async {
      await t.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: Column(
            children: [
              SizedBox(width: 42, child: m.Text('一二三，四五六', key: ValueKey('a'), style: TextStyle(fontSize: 14))),
              SizedBox(width: 42, child: m.Text('一二（三四五', key: ValueKey('b'), style: TextStyle(fontSize: 14))),
              SizedBox(width: 42, child: m.Text('一二三四五六七', key: ValueKey('c'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14))),
              SizedBox(width: 200, child: m.Text('一二三，四五六', key: ValueKey('d'), style: TextStyle(fontSize: 14))),
            ],
          ),
        ),
      );
      List<String> of(String k) => museParagraphProblems(t.renderObject<RenderParagraph>(find.descendant(of: find.byKey(ValueKey(k)), matching: find.byType(RichText))));
      // 测试字体里每个字一样宽：42 宽放 3 个字，「，」落到第二行行首 → ICU 会把它拉回上一行；扫描器至少不误报正常的
      expect(of('c').any((e) => e.startsWith('截断')), isTrue);
      expect(of('d'), isEmpty);
      expect(museNoLineStart, contains('，'));
      expect(museNoLineEnd, contains('（'));
    });
  });

  group('字体', () {
    test('繁中 MuseHeiTC 覆盖应用里每条繁体文案的字（缺字时重跑 tool/zh_hant/gen.py 与 tool/fonts/subset_cjk_tc.py）', () {
      final cov = _cmap('assets/fonts/MuseHeiTC-Regular.ttf');
      final cov6 = _cmap('assets/fonts/MuseHeiTC-SemiBold.ttf');
      final golden = (jsonDecode(File('test/fixtures/zh_hant_golden.json').readAsStringSync()) as Map).values.cast<String>();
      final missing = <String>{};
      for (final s in golden) {
        for (final r in s.runes) {
          // 只查中文与全角标点（符号、表情由 MuseSans / Emoji 与系统字体回退，简体 MuseHei 也一样）
          final cjk = (r >= 0x2E80 && r <= 0x9FFF) || (r >= 0xF900 && r <= 0xFAFF) || (r >= 0xFF00 && r <= 0xFFEF);
          if (!cjk) continue;
          if (!cov.contains(r) || !cov6.contains(r)) missing.add(String.fromCharCode(r));
        }
      }
      expect(missing, isEmpty);
      for (final c in '網絡設定訂閱節點連線'.runes) {
        expect(cov.contains(c), isTrue, reason: String.fromCharCode(c));
      }
    });

    test('繁简同字重（400 / 600）、同行度量（上 0.88 / 下 0.12、无行距）', () {
      for (final w in ['Regular', 'SemiBold']) {
        final hans = _metrics('assets/fonts/MuseHei-$w.ttf');
        final hant = _metrics('assets/fonts/MuseHeiTC-$w.ttf');
        expect(hant.$1, hans.$1, reason: '$w 字重');
        expect(hant.$2 / hant.$5, closeTo(hans.$2 / hans.$5, 0.001), reason: '$w 上沿');
        expect(hant.$3 / hant.$5, closeTo(hans.$3 / hans.$5, 0.001), reason: '$w 下沿');
        expect(hant.$4, 0);
      }
      expect(_metrics('assets/fonts/MuseHeiTC-Regular.ttf').$1, 400);
      expect(_metrics('assets/fonts/MuseHeiTC-SemiBold.ttf').$1, 600);
    });

    test('pubspec 打包 MuseHeiTC 与它的 OFL 许可；THIRD_PARTY_NOTICES 写明', () {
      final pub = File('pubspec.yaml').readAsStringSync();
      expect(pub, contains('family: MuseHeiTC'));
      expect(pub, contains('assets/fonts/MuseHeiTC-Regular.ttf'));
      expect(pub, contains('assets/fonts/MuseHeiTC-SemiBold.ttf'));
      expect(pub, contains('assets/fonts/OFL-NotoSansTC.txt'));
      expect(File('assets/fonts/OFL-NotoSansTC.txt').readAsStringSync(), allOf(contains('SIL OPEN FONT LICENSE Version 1.1'), contains('MuseHeiTC')));
      expect(File('THIRD_PARTY_NOTICES.md').readAsStringSync(), allOf(contains('MuseHeiTC'), contains('Noto Sans TC')));
    });

    test('繁体时内置字体是 MuseHeiTC，简体是 MuseHei', () {
      expect(MuseFont.cjkActive, MuseFont.cjk);
      MuseZh.debugSet(hant: true);
      expect(MuseFont.cjkActive, MuseFont.cjkTC);
      MuseZh.debugSet(hant: false);
    });
  });

  group('诊断：服务检测结果（Gemini 地区不支持，字最多）', () {
    for (final env in [for (final e in MuseTypeEnv.all) if (!e.desktop) e]) {
      testWidgets('服务检测 ${env.name}：不溢出、不截断、标点不避头尾${env.scale == 1 ? '、golden' : ''}', (t) async {
        museDiagServicesDebugFacts = _facts;
        try {
          await museTypePump(t, env, 2, const Material(child: SingleChildScrollView(padding: EdgeInsets.all(16), child: MuseDiagnoseServicesBlock())));
          expect(t.takeException(), isNull);
          expect(find.byKey(const ValueKey('diagnose_gemini_headline')), findsOneWidget);
          expect(museTypeScan(t), isEmpty);
          if (env.scale == 1) {
            await expectLater(find.byKey(const ValueKey('type_shot')), matchesGoldenFile('goldens/v1370/services_${env.slug}.png'));
          }
        } finally {
          museDiagServicesDebugFacts = null;
        }
        await museTypeDone(t);
      });
    }

    testWidgets('列表悬挂缩进：第二行与正文对齐', (t) async {
      await t.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(child: SizedBox(width: 120, child: museHangingLine('1.', '一二三四五六七八九十一二三四五六七八九十', const TextStyle(fontSize: 14)))),
        ),
      );
      final texts = find.byType(RichText).evaluate().map((e) => e.renderObject as RenderParagraph).toList();
      final body = texts.firstWhere((p) => p.text.toPlainText().startsWith('一'));
      final mark = texts.firstWhere((p) => p.text.toPlainText() == '1.');
      expect(body.localToGlobal(Offset.zero).dx, greaterThan(mark.localToGlobal(Offset.zero).dx + 16));
      expect(body.size.height, greaterThan(20), reason: '多行');
    });
  });

  group('按钮与标签文字垂直居中（墨迹量，真字体）', () {
    for (final hant in [false, true]) {
      for (final scale in [1.0, 1.5]) {
        testWidgets('${hant ? '繁' : '简'} 字号 $scale', (t) async {
          final env = MuseTypeEnv(hant: hant, dark: false, scale: scale, desktop: false);
          await museTypePump(
            t,
            env,
            2,
            Material(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FilledButton(key: const ValueKey('b1'), onPressed: () {}, child: const Text('开始诊断')),
                    const SizedBox(height: 16),
                    OutlinedButton(key: const ValueKey('b2'), onPressed: () {}, child: const Text('复制日志')),
                    const SizedBox(height: 16),
                    FilledButton.tonal(key: const ValueKey('b3'), onPressed: () {}, child: const Text('一键修复')),
                    const SizedBox(height: 16),
                    TextButton(key: const ValueKey('b4'), onPressed: () {}, child: const Text('测延迟 86 ms')),
                  ],
                ),
              ),
            ),
          );
          final shot = await museCapture(t, find.byKey(const ValueKey('type_shot')));
          for (final k in ['b1', 'b2', 'b3', 'b4']) {
            final box = t.getRect(find.byKey(ValueKey(k)));
            // 按钮的可点区域比画出来的框高（Material 最小点击区 48），量画出来的框：取中间一条
            final inner = Rect.fromCenter(center: box.center, width: box.width - 24, height: box.height - 14);
            final ink = shot.ink(inner, threshold: 90);
            expect(ink, isNotNull, reason: k);
            expect((ink!.center.dy - box.center.dy).abs(), lessThanOrEqualTo(1.6), reason: '$k 字的墨迹中心 ${ink.center.dy} vs 框中心 ${box.center.dy}');
          }
          await museTypeDone(t);
        });
      }
    }
  });

  group('细节', () {
    test('长名字可换行的位置：- _ | / 之后', () {
      expect(museBreakable('DediRock-LosAngeles-01'), 'DediRock-\u200BLosAngeles-\u200B01');
      expect(museBreakable('a_b|c/d'), 'a_\u200Bb|\u200Bc/\u200Bd');
      expect(museBreakable('东京 02'), '东京 02');
      expect(museFitStep(fitsBase: true, fitsSmaller: true), 0);
      expect(museFitStep(fitsBase: false, fitsSmaller: true), 1);
      expect(museFitStep(fitsBase: false, fitsSmaller: false), 2);
    });

    testWidgets('分隔点「 · 」两边是半宽空格、点前不断行', (t) async {
      await t.pumpWidget(const Directionality(textDirection: TextDirection.ltr, child: Text('美国 · DediRock', key: ValueKey('s'), style: TextStyle(fontSize: 16))));
      final span = t.renderObject<RenderParagraph>(find.descendant(of: find.byKey(const ValueKey('s')), matching: find.byType(RichText))).text;
      final plain = span.toPlainText();
      expect(plain, '美国\u00A0· DediRock');
      final sizes = <double?>[];
      span.visitChildren((s) {
        if (s is TextSpan && (s.text == '\u00A0' || s.text == ' ')) sizes.add(s.style?.fontSize);
        return true;
      });
      expect(sizes, [8, 8]);
      // 点本身用拉丁字体（思源黑体里「·」整字宽）
      final dots = <String?>[];
      span.visitChildren((s) {
        if (s is TextSpan && s.text == '·') dots.add(s.style?.fontFamily);
        return true;
      });
      expect(dots, ['MuseSans']);
    });

    test('数字等宽：字阶样式都带 tabularFigures', () {
      for (final l in MuseTextLevel.values) {
        final src = File('lib/features/muse/widget/muse_tokens.dart').readAsStringSync();
        expect(src, contains('fontFeatures: MuseType.tabular,'), reason: l.name);
      }
      expect(MuseType.tabular, contains(const FontFeature.tabularFigures()));
    });

    test('数字等宽：主题里每个字样式（Material 自带控件的字）都带 tabularFigures', () {
      for (final dark in [false, true]) {
        final th = AppTheme(dark ? AppThemeMode.dark : AppThemeMode.light, 'MuseHei');
        final tt = (dark ? th.darkTheme(null) : th.lightTheme(null)).textTheme;
        for (final s in [tt.bodyLarge, tt.bodyMedium, tt.bodySmall, tt.titleMedium, tt.labelLarge, tt.labelSmall, tt.headlineSmall]) {
          expect(s!.fontFeatures, contains(const FontFeature.tabularFigures()));
        }
      }
    });
  });
}
