// 穿云 1.25.0（用户 2026-12-11 一次性清单）：主题只留浅色 / 纯黑 / 暖纸并迁移旧值、首页风格只留细线 + 新增航图、
// 动效固定标准（仍跟随系统）、删备份与恢复、设置首页直接四组、测速（多连接 + 稳定段 + 提前停）纯函数。
// Part of 穿云 (GPLv3).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/theme/app_theme_mode.dart';
import 'package:hiddify/features/muse/data/motion_level.dart';
import 'package:hiddify/features/muse/data/speed_test.dart';
import 'package:hiddify/features/muse/logic/color_choice.dart';
import 'package:hiddify/features/muse/logic/settings_index.dart';
import 'package:hiddify/features/muse/widget/muse_motion.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_home.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_theme.dart';
import 'package:hiddify/features/settings/overview/settings_page.dart' show museSettingsHomeGroups, museSettingsHomeRows, museSettingsAdvancedRows;
import 'package:hooks_riverpod/hooks_riverpod.dart';

String _src(String p) => File(p).readAsStringSync();

void main() {
  group('第 1 条 主题只留浅色 / 纯黑 / 暖纸（1.35.0 起只留浅色 / 深色）', () {
    test('二选一，顺序固定', () {
      expect(MuseColorChoice.values.map((e) => e.title), ['浅色', '深色']);
      expect(MuseThemeStyle.values.map((e) => e.key), ['auto', 'light', 'black']);
    });

    test('旧值迁移：深色系 → 深色，浅色系 / 暖纸 → 浅色，跟随系统按当时系统深浅', () {
      MuseColorChoice r(String style, AppThemeMode mode, {bool dark = false}) =>
          MuseColorChoice.read(mode: mode, style: MuseThemeStyle.fromKey(style), platformDark: dark);
      expect(r('terminal', AppThemeMode.system), MuseColorChoice.dark, reason: '终端绿 → 深色');
      expect(r('paper', AppThemeMode.dark), MuseColorChoice.light, reason: '暖纸 → 浅色');
      expect(r('auto', AppThemeMode.dark), MuseColorChoice.dark);
      expect(r('auto', AppThemeMode.black), MuseColorChoice.dark);
      expect(r('auto', AppThemeMode.light), MuseColorChoice.light);
      expect(r('auto', AppThemeMode.system), MuseColorChoice.light);
      expect(r('auto', AppThemeMode.system, dark: true), MuseColorChoice.dark);
      expect(r('奇怪的值', AppThemeMode.light), MuseColorChoice.light);
    });

    test('写回后再读是同一个（主题自己定深浅）', () {
      for (final c in MuseColorChoice.values) {
        final (style, mode) = c.target;
        expect(MuseColorChoice.read(mode: mode, style: style, platformDark: true), c, reason: c.title);
        expect(MuseColorChoice.read(mode: mode, style: style), c, reason: c.title);
      }
    });
  });

  group('第 2 条 首页风格：细线 + 航图', () {
    test('只有两种，默认细线；删掉的留白 / 数字 / 经典读作细线', () {
      expect(MuseHomeLookKind.values.map((e) => e.key), ['line', 'deck']);
      for (final k in [null, 'airy', 'number', 'classic', 'line', '']) {
        expect(MuseHomeLook.fromKey(k).kind, MuseHomeLookKind.line, reason: '$k');
      }
      expect(MuseHomeLook.fromKey('deck').kind, MuseHomeLookKind.deck);
      expect(_src('lib/features/muse/data/muse_prefs.dart'), contains('"muse_home_look", "line"'));
    });

    test('航图与细线在边界、按钮、下方卡片三处正好相反', () {
      const d = MuseHomeLook.deck;
      const l = MuseHomeLook.line;
      expect(d.edge, MuseHomeEdge.fill);
      expect(l.edge, MuseHomeEdge.line);
      expect(d.button, MuseHomeButton.circle);
      expect(d.buttonSize, 56);
      expect(d.mergedGrid, isFalse);
      expect(l.mergedGrid, isFalse);
      expect(MuseHomeA.deckScrimAlpha, greaterThanOrEqualTo(0.9), reason: '状态字落在近实色上，对比度等同卡片底色');
      expect(MuseHomeA.deckMapMin, lessThan(MuseHomeA.deckMapMax));
    });

    test('设置搜索：搜「航图」打开外观', () {
      expect(museSearchSettings('航图', android: true, windows: false).first.page, MuseSettingPage.appearance);
    });
  });

  group('第 3 条 动效固定标准', () {
    test('档位固定「跟随系统」（= 标准，系统移除动画 → 关、省电 → 精简），不再读存下的档位', () {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      expect(c.read(museMotionChoiceProvider), MuseMotionChoice.auto);
      final src = _src('lib/features/muse/data/motion_level.dart');
      expect(src, isNot(contains('MusePrefs.motionLevel')));
      expect(_src('lib/features/muse/settings/appearance_page.dart'), isNot(contains('MuseMotionTile')));
    });
  });

  group('第 4 条 删备份与恢复', () {
    test('文件与入口都没了；搜不到', () {
      for (final f in [
        'lib/features/muse/data/sync_service.dart',
        'lib/features/muse/logic/sync_core.dart',
        'lib/features/muse/logic/restore_plan.dart',
        'lib/features/muse/settings/sync_pages.dart',
        'lib/features/muse/settings/restore_preview.dart',
      ]) {
        expect(File(f).existsSync(), isFalse, reason: f);
      }
      for (final f in [
        'lib/features/settings/overview/settings_page.dart',
        'lib/features/muse/nodes/subs_sheet.dart',
        'lib/features/muse/nodes/node_list.dart',
        'lib/features/about/widget/about_page.dart',
      ]) {
        final s = _src(f);
        expect(s, isNot(contains('museImportConfig(')), reason: f);
        expect(s, isNot(contains('museExportConfig(')), reason: f);
        expect(s, isNot(contains("'从备份恢复'")), reason: f);
      }
      expect(museSearchSettings('备份', android: true, windows: false).map((e) => e.title), isNot(contains('备份与恢复')));
    });
  });

  group('第 5 条 设置首页直接四组', () {
    test('连接 / 订阅与节点 / 外观与隐私 / 帮助与关于，没有中转页', () {
      final g = museSettingsHomeGroups(developer: false);
      expect(g.map((e) => e.$1), ['连接', '订阅与节点', '外观与隐私', '帮助与关于']);
      expect(g.last.$2, ['诊断', '关于穿云', '高级']); // 1.35.2 第二批 #4：+「高级」
      expect(museSettingsAdvancedRows(developer: true).last, '开发者选项'); // 1.35.2 第二批 #4：在「高级」末尾
      final rows = museSettingsHomeRows(android: true, developer: false);
      expect(rows.toSet().length, rows.length, reason: '没有重复行');
      final page = _src('lib/features/settings/overview/settings_page.dart');
      for (final gone in ['MuseNetGroupPage', 'MuseAboutGroupPage', 'MuseSubsGroupPage']) {
        expect(page, isNot(contains('class $gone')), reason: gone);
      }
      // 每个设置路径都不再经过删掉的中转页
      for (final p in MuseSettingPage.values) {
        expect(p.path, isNot(contains('连接与网络 ›')), reason: p.name);
        expect(p.path, isNot(startsWith('设置 › 订阅与节点 ›')), reason: p.name);
        expect(p.path, isNot(startsWith('设置 › 关于 ›')), reason: p.name);
      }
    });

    test('第 7 条打磨：每行说明都写成「名称：值」或一句说明，开发者选项也有说明', () {
      final page = _src('lib/features/settings/overview/settings_page.dart');
      // 1.39.0 等价改：外观一行按主题风格二选一，经典照旧「配色：… · 首页：…」，飞行仪表台也是「名称：值」
      expect(page, contains("'配色：\${colors.title} · 首页：\${museHomeChoiceTitle(ref)}'"));
      expect(page, contains("'主题：\${MuseUiTheme.flight.title} · 配色：\${colors.title}'"));
      expect(page, contains("subtitle: '调试日志、测速参数',"));
    });

    test('界面里的提示路径跟着改（不再提到删掉的中转页）', () {
      for (final f in [
        'lib/features/muse/activity/dns_view.dart',
        'lib/features/muse/logic/connect_flow.dart',
        'lib/features/muse/logic/dns_leak.dart',
        'lib/features/about/widget/about_page.dart',
      ]) {
        final code = _src(f).split('\n').where((l) => !l.trimLeft().startsWith('//')).join('\n');
        expect(code, isNot(contains('连接与网络 ›')), reason: f);
        expect(code, isNot(contains('设置 › 关于 ›')), reason: f);
      }
    });
  });

  group('第 6 条 测速：真实且快', () {
    test('4 条连接、去 0.8 秒爬坡、最多 8 秒稳定段、40 MB 上限', () {
      expect(museSpeedStreams, 4);
      expect(museSpeedRamp, const Duration(milliseconds: 800));
      expect(museSpeedWindow, const Duration(seconds: 8));
      expect(museSpeedMaxBytes, 40000000);
      expect(museSpeedMinSteady, const Duration(seconds: 3));
    });

    test('稳定判断：最近 4 个读数彼此相差 ≤10 % 才算稳', () {
      expect(museSpeedSteady([]), isFalse);
      expect(museSpeedSteady([100, 100, 100]), isFalse, reason: '不够 4 个');
      expect(museSpeedSteady([10, 100, 102, 98, 101]), isTrue, reason: '只看最近 4 个');
      expect(museSpeedSteady([100, 100, 100, 130]), isFalse);
      expect(museSpeedSteady([0, 0, 0, 0]), isFalse, reason: '全 0 不算稳');
    });

    test('平均值只算爬坡之后；下载在爬坡内就结束时按全程算', () {
      // 1 秒爬坡收到 1 MB，之后 2 秒又收到 4 MB → 2 MB/s（不是 5 MB / 3 秒）
      expect(
        museSpeedAverage(totalBytes: 5000000, bytesAtRampEnd: 1000000, sinceFirstByte: const Duration(seconds: 3), ramp: const Duration(seconds: 1)),
        closeTo(2000000, 1),
      );
      // 0.5 秒就下完：全程
      expect(museSpeedAverage(totalBytes: 1000000, bytesAtRampEnd: 1000000, sinceFirstByte: const Duration(milliseconds: 500)), closeTo(2000000, 1));
      expect(museSpeedAverage(totalBytes: 0, bytesAtRampEnd: 0, sinceFirstByte: Duration.zero), 0);
    });

    test('爬坡标记按实际取样时刻算（不按 0.8 秒整点），稳定段从那一刻起计', () {
      final s = _src('lib/features/muse/data/speed_test.dart');
      expect(s, contains('rampAt = since;'));
      expect(s, contains('ramp: rampAt'));
      expect(s, contains('final steadyFor = since - rampAt;'));
    });

    test('延迟默认 HTTPS 204，并发保持 8', () {
      final s = _src('lib/features/settings/data/config_option_repository.dart');
      expect(s, contains('"https://www.gstatic.com/generate_204",\n    possibleValues'));
    });

    test('按延迟排序时测完回到顶部：只在「测中 → 测完」那一刻一次，嵌入列表不动、不轮询', () {
      final a = _src('lib/features/muse/nodes/node_actions.dart');
      expect(a, contains('final ended = wasTesting.value && !testing;'));
      expect(a, contains('scroll.position.minScrollExtent'));
      expect(_src('lib/features/muse/nodes/node_list.dart'), contains('_useScrollTopAfterTest(context, scroll, testing: testing, active: !embedded && sortMode == MuseNodeSort.delay)'));
    });

    test('界面：测网速说明时长与流量上限，结果带首包时间', () {
      final s = _src('lib/features/muse/nodes/node_dialogs.dart');
      expect(s, contains('测网速（约 10 秒，最多用 40 MB 流量）'));
      expect(s, contains('首包'));
    });
  });

  test('新代码不出现其他客户端名', () {
    for (final f in [
      'lib/features/muse/data/speed_test.dart',
      'lib/features/muse/nodes/node_list.dart',
      'lib/features/muse/widget/muse_tokens_home.dart',
      'lib/features/muse/settings/home_look_picker.dart',
      'lib/features/muse/logic/color_choice.dart',
    ]) {
      final s = _src(f).toLowerCase();
      for (final w in ['v2ray', 'flclash', 'karing', 'nekobox', 'surge', 'shadowrocket', 'quantumult', 'flighty', 'nordvpn', 'mullvad']) {
        expect(s.contains(w), isFalse, reason: '$f: $w');
      }
    }
  });
}
