// 穿云 1.35.2 第二批 #6：读屏与大字号——翻牌、地图、信号箭头、节点卡有中文语义标签；
// 系统字号 1.5 倍下首页、节点页、设置一二级页不溢出。
// Part of 穿云 (GPLv3).

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/about/widget/about_page.dart';
import 'package:hiddify/features/muse/home/muse_home_page.dart';
import 'package:hiddify/features/muse/nodes/muse_nodes_page.dart';
import 'package:hiddify/features/muse/settings/auto_connect_page.dart';
import 'package:hiddify/features/muse/settings/more_settings.dart';
import 'package:hiddify/features/muse/settings/resources_page.dart';
import 'package:hiddify/features/muse/settings/wifi_mode_page.dart';
import 'package:hiddify/features/muse/shell/muse_shell.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_theme.dart';
import 'package:hiddify/features/muse/widget/signal_arrow.dart';
import 'package:hiddify/features/settings/overview/settings_page.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'shot_harness.dart';

const _size = Size(360, 780);

Future<void> _pump(WidgetTester t, Widget page, {int? tab, double scale = 1.5, bool connected = true}) async {
  final c = await museShotContainer(t, connected: connected, prefs: const {'muse_dev_mode': true});
  museShotView(t, size: _size, dpr: 2);
  final theme = museShotTheme(MuseThemeStyle.light);
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        theme: theme,
        home: MediaQuery(
          data: MediaQueryData(size: _size, textScaler: TextScaler.linear(scale)),
          child: tab == null ? page : MuseShellFrame(isMobile: true, currentIndex: tab, onTap: (_) {}, child: page),
        ),
      ),
    ),
  );
  await t.pump(const Duration(milliseconds: 300));
  await t.pump(const Duration(seconds: 1));
}

Future<void> _done(WidgetTester t) async {
  await t.pumpWidget(const SizedBox.shrink());
  await t.pump(const Duration(seconds: 1));
}

/// 页面里所有溢出 / 布局错误（RenderFlex overflowed 等）都会作为异常抛到测试里。
Future<void> _noOverflow(WidgetTester t, String name, Widget page, {int? tab}) async {
  final errors = <String>[];
  final old = FlutterError.onError;
  FlutterError.onError = (d) => errors.add(d.exceptionAsString());
  try {
    await _pump(t, page, tab: tab);
    // 滚到底，下面的行也要排得下
    final scrollables = find.byType(Scrollable);
    if (scrollables.evaluate().isNotEmpty) {
      await t.drag(scrollables.first, const Offset(0, -3000), warnIfMissed: false);
      await t.pump(const Duration(milliseconds: 500));
    }
  } finally {
    FlutterError.onError = old;
  }
  expect(errors.where((e) => e.contains('overflow') || e.contains('RenderFlex')), isEmpty, reason: '$name：${errors.join('\n')}');
  expect(t.takeException(), isNull, reason: name);
  await _done(t);
}

void main() {
  group('1.5 倍字号不溢出', () {
    testWidgets('首页', (t) => _noOverflow(t, '首页', const MuseHomePage(), tab: 0));
    testWidgets('节点页', (t) => _noOverflow(t, '节点页', const MuseNodesPage(), tab: 1));
    testWidgets('设置一级', (t) => _noOverflow(t, '设置', const SettingsPage(), tab: 2));
    final second = <String, Widget Function()>{
      '网络': () => const MuseNetworkPage(),
      '自动化': () => const MuseAutoConnectPage(),
      'Wi‑Fi 规则': () => const MuseWifiRulesPage(),
      '分流规则': () => const MuseRoutingPage(),
      '订阅设置': () => const MuseSubSettingsPage(),
      '外观': () => const MuseAppearancePage(),
      '隐私与通知': () => const MusePrivacyPage(),
      '高级': () => const MuseAdvancedSettingsPage(),
      '内核与资源': () => MuseResourcesPage(baseDir: Directory.systemTemp.path),
      '节点设置': () => const MuseNodeSettingsPage(),
      '开发者选项': () => const MuseDeveloperPage(),
      '关于穿云': () => const AboutPage(),
    };
    for (final e in second.entries) {
      testWidgets('设置二级：${e.key}', (t) => _noOverflow(t, e.key, e.value()));
    }
  });

  group('中文语义标签', () {
    testWidgets('首页：翻牌（出发板）、地图、信号箭头都有中文标签', (t) async {
      final handle = t.ensureSemantics();
      await _pump(t, const MuseHomePage(), tab: 0, scale: 1);
      final labels = <String>[];
      void walk(SemanticsNode n) {
        final l = n.label;
        if (l.isNotEmpty) labels.add(l);
        n.visitChildren((c) {
          walk(c);
          return true;
        });
      }

      walk(t.binding.pipelineOwner.semanticsOwner!.rootSemanticsNode!);
      final all = labels.join('\n');
      expect(all, contains('出口'), reason: '出发板翻牌');
      expect(all, contains('延迟'));
      expect(all, contains('线路地图'), reason: '地图');
      expect(all, contains('信号箭头'), reason: '信号箭头');
      handle.dispose();
      await _done(t);
    });

    testWidgets('节点页：节点卡读「节点 名称，延迟 N 毫秒」', (t) async {
      final handle = t.ensureSemantics();
      await _pump(t, const MuseNodesPage(), tab: 1, scale: 1);
      expect(find.bySemanticsLabel(RegExp(r'^(当前节点，)?节点 .+')), findsWidgets);
      expect(find.bySemanticsLabel(RegExp(r' ms\b')), findsNothing, reason: '读屏念中文「毫秒」，不念 ms');
      handle.dispose();
      await _done(t);
    });

    testWidgets('信号箭头单独出现时也有中文标签（有流量 / 暂无流量）', (t) async {
      final handle = t.ensureSemantics();
      await t.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Row(children: [SignalArrow(kind: SignalArrowKind.swapVertical, live: true), SignalArrow(kind: SignalArrowKind.up, live: false)]),
          ),
        ),
      );
      expect(find.bySemanticsLabel('信号箭头：正在传输数据'), findsOneWidget);
      expect(find.bySemanticsLabel('信号箭头：暂无流量'), findsOneWidget);
      handle.dispose();
    });

    test('源码：翻牌格都给了中文语义（或在有中文总述的容器里）', () {
      final board = File('lib/features/muse/home/departure_board.dart').readAsStringSync();
      expect(board, contains("semanticsLabel: '协议 \$protocol'"));
      expect(board, contains("semanticsLabel: '出口 \$city'"));
      final flap = File('lib/features/muse/widget/muse_split_flap.dart').readAsStringSync();
      // 未给标签时读屏念文字本身（v1340 守住），给了标签的格子（出发板）念中文总述。
      expect(flap, contains('widget.semanticsLabel ?? widget.text'));
    });
  });
}
