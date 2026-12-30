// 穿云 1.44.0「环球航线地球」放进首页：飞行仪表台「航线」一节、经典可关卡片（设置 › 外观 再打开）、读数、
// 简繁 / 浅深 / 手机桌面 / 大字号不溢出不截断、动画一次性（播完不再出帧，关闭动效时不播）、自己的重绘层、
// 不用径向 / 扫描渐变、没有定时器。
// Part of 穿云 (GPLv3).

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/localization/zh_hant.dart';
import 'package:hiddify/features/muse/data/muse_prefs.dart';
import 'package:hiddify/features/muse/home/muse_home_page.dart';
import 'package:hiddify/features/muse/home/route_map/globe_geo.dart';
import 'package:hiddify/features/muse/home/route_map/muse_globe.dart';
import 'package:hiddify/features/muse/home/route_map/route_geo.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_flight.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'type_harness.dart';

const _la = MuseCity('洛杉矶', 'US', 34.05, -118.24);
const _tokyo = MuseCity('东京', 'JP', 35.68, 139.69);

ProviderContainer _container(WidgetTester t) => ProviderScope.containerOf(t.element(find.byKey(const ValueKey('type_shot'))));

/// 首页列表是懒加载的：往下滚到 [f] 出现。
Future<void> _scrollTo(WidgetTester t, Finder f) async {
  final scrollable = find.descendant(of: find.byKey(const ValueKey('home_dashboard')), matching: find.byType(Scrollable)).first;
  await t.scrollUntilVisible(f, 200, scrollable: scrollable);
  await t.pump(const Duration(milliseconds: 300));
}

bool _boundaryBetween(WidgetTester t, Finder inner, Finder outer) {
  final outerRo = t.renderObject(outer);
  RenderObject? ro = t.renderObject(inner).parent;
  while (ro != null && ro != outerRo) {
    if (ro is RenderRepaintBoundary) return true;
    ro = ro.parent;
  }
  return false;
}

Widget _scene({required MuseCity? exit, bool connected = true, bool disableAnimations = false}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: disableAnimations),
    child: Scaffold(
      body: Center(
        child: MuseGlobeScene(
          home: museHomeCity,
          exit: exit,
          connected: connected,
          now: DateTime.utc(2026, 12, 30, 17, 46),
          palette: MuseGlobePalette.light(accent: Colors.green, ink: Colors.black),
          diameter: 240,
          labelStyle: const TextStyle(fontSize: 14),
          builder: (context, globe, phase) => Column(mainAxisSize: MainAxisSize.min, children: [globe, Text('roll ${phase.roll.toStringAsFixed(2)}')]),
        ),
      ),
    ),
  ),
);

void main() {
  final km = museThousands(museGreatCircleKm(museHomeCity.point, _la.point));

  group('飞行仪表台：阅读面「航线」一节', () {
    testWidgets('手机：地球 + 距离 / 出口当地时间 / 时差；路线写来源', (t) async {
      await museTypePump(t, const MuseTypeEnv(hant: false, dark: false, scale: 1, desktop: false), 0, const MuseHomePage(), ui: MuseUiTheme.flight, size: const Size(390, 844));
      final handle = t.ensureSemantics();
      final globe = find.byKey(const ValueKey('flight_globe'));
      await _scrollTo(t, globe);
      expect(globe, findsOneWidget);
      expect(find.text('航线'), findsOneWidget);
      expect(find.text('上海 → 洛杉矶 · 实测'), findsOneWidget);
      expect(find.text('$km km'), findsOneWidget);
      expect(find.text('09:46 周三'), findsOneWidget);
      expect(find.text('白天'), findsOneWidget);
      expect(find.text('晚 16 小时'), findsOneWidget);
      // 地球在自己的重绘层里，读数刷新不连带重画
      expect(_boundaryBetween(t, find.byKey(const ValueKey('globe_canvas')), globe), isTrue);
      // 读屏一句话
      expect(find.bySemanticsLabel(RegExp('上海到洛杉矶.*出口当地时间 09:46 周三')), findsOneWidget);
      handle.dispose();
      await museTypeDone(t);
    });
    testWidgets('宽窗口：地球在左、读数在右', (t) async {
      await museTypePump(t, const MuseTypeEnv(hant: false, dark: true, scale: 1, desktop: true), 0, const MuseHomePage(), ui: MuseUiTheme.flight);
      await _scrollTo(t, find.byKey(const ValueKey('flight_globe')));
      final g = t.getRect(find.byKey(const ValueKey('globe_canvas')));
      final d = t.getRect(find.byKey(const ValueKey('globe_distance')));
      expect(d.left, greaterThan(g.right));
      expect(g.width, MuseFlightGlobe.maxDiameter);
      await museTypeDone(t);
    });
  });

  group('经典：可关的「航线」卡片', () {
    testWidgets('有卡片；点 × 关掉（存偏好），设置 › 外观 › 首页卡片 再打开', (t) async {
      await museTypePump(t, const MuseTypeEnv(hant: false, dark: false, scale: 1, desktop: false), 0, const MuseHomePage(), size: const Size(390, 844));
      final card = find.byKey(const ValueKey('home_globe'));
      await _scrollTo(t, card);
      expect(card, findsOneWidget);
      expect(find.text('上海 → 洛杉矶 · 实测'), findsOneWidget);
      expect(find.text('$km km'), findsOneWidget);
      expect(_boundaryBetween(t, find.byKey(const ValueKey('globe_canvas')), card), isTrue);
      await t.tap(find.byKey(const ValueKey('home_globe_close')));
      await t.pump(const Duration(milliseconds: 300));
      expect(card, findsNothing);
      final c = _container(t);
      expect(c.read(MusePrefs.globeCard), isFalse);
      await c.read(MusePrefs.globeCard.notifier).update(true);
      await t.pump(const Duration(milliseconds: 300));
      expect(card, findsOneWidget);
      await museTypeDone(t);
    });
    test('外观页有开关，设置搜索能搜到', () {
      final page = File('lib/features/muse/settings/appearance_page.dart').readAsStringSync();
      expect(page, contains("ValueKey('appearance_globe_card')"));
      expect(page, contains('MusePrefs.globeCard'));
      expect(File('lib/features/muse/logic/settings_index.dart').readAsStringSync(), contains("MuseSettingEntry('航线地球'"));
    });
  });

  group('排版：两主题 × 简繁 × 浅深 × 手机 / 桌面 × 字号，地球一节不溢出、不截断', () {
    for (final ui in MuseUiTheme.values) {
      for (final env in [
        const MuseTypeEnv(hant: false, dark: false, scale: 1, desktop: false),
        const MuseTypeEnv(hant: true, dark: true, scale: 1, desktop: false),
        const MuseTypeEnv(hant: false, dark: false, scale: 1.5, desktop: false),
        const MuseTypeEnv(hant: true, dark: false, scale: 1, desktop: true),
        const MuseTypeEnv(hant: false, dark: true, scale: 1.5, desktop: true),
      ]) {
        testWidgets('${ui.name} ${env.name}', (t) async {
          await museTypePump(t, env, 0, const MuseHomePage(), ui: ui, size: env.desktop ? null : const Size(320, 700));
          final key = ValueKey(ui == MuseUiTheme.flight ? 'flight_globe' : 'home_globe');
          final handle = t.ensureSemantics();
          await _scrollTo(t, find.byKey(key));
          expect(t.takeException(), isNull);
          final problems = museTypeScan(t, allowTruncate: {'一个名字非常长的机场订阅'});
          expect(problems, isEmpty, reason: problems.join('\n'));
          if (env.hant) {
            // 繁体：读屏一句话也转了
            expect(find.bySemanticsLabel(RegExp(museZh('出口当地时间'))), findsOneWidget);
          }
          handle.dispose();
          await museTypeDone(t);
        });
      }
    }
  });

  group('动画：只在连上 / 换出口时播一次，播完静止', () {
    testWidgets('换出口城市：播一次（约 1.2 秒），里程从 0 滚到终值，之后不再要帧', (t) async {
      final exit = ValueNotifier<MuseCity?>(_la);
      await t.pumpWidget(ValueListenableBuilder<MuseCity?>(valueListenable: exit, builder: (_, e, _) => _scene(exit: e)));
      await t.pump();
      expect(find.text('roll 1.00'), findsOneWidget, reason: '第一次出现直接是终态（不播）');
      expect(t.binding.hasScheduledFrame, isFalse);
      final plays = museGlobeDebugPlays;
      exit.value = _tokyo;
      await t.pump();
      expect(museGlobeDebugPlays, plays + 1);
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('roll 0.00'), findsOneWidget, reason: '里程滚动从 25% 处开始');
      await t.pump(const Duration(milliseconds: 500));
      expect(find.text('roll 1.00'), findsNothing);
      await t.pump(const Duration(milliseconds: 500));
      expect(find.text('roll 1.00'), findsOneWidget);
      await t.pump(const Duration(milliseconds: 100));
      expect(t.binding.hasScheduledFrame, isFalse, reason: '无循环、无常驻动画');
      // 同一个城市重建：不播
      exit.value = _tokyo;
      await t.pump();
      expect(museGlobeDebugPlays, plays + 1);
    });
    testWidgets('系统关闭动画：直接到终态，不播', (t) async {
      final exit = ValueNotifier<MuseCity?>(_la);
      await t.pumpWidget(ValueListenableBuilder<MuseCity?>(valueListenable: exit, builder: (_, e, _) => _scene(exit: e, disableAnimations: true)));
      final plays = museGlobeDebugPlays;
      exit.value = _tokyo;
      await t.pump();
      expect(museGlobeDebugPlays, plays);
      expect(find.text('roll 1.00'), findsOneWidget);
      expect(t.binding.hasScheduledFrame, isFalse);
    });
    testWidgets('刚连上（城市没变）：也播一次', (t) async {
      final on = ValueNotifier(false);
      await t.pumpWidget(ValueListenableBuilder<bool>(valueListenable: on, builder: (_, v, _) => _scene(exit: _la, connected: v)));
      final plays = museGlobeDebugPlays;
      on.value = true;
      await t.pump();
      expect(museGlobeDebugPlays, plays + 1);
      await t.pump(const Duration(milliseconds: 1300));
      expect(t.binding.hasScheduledFrame, isFalse);
    });
    test('画法：参数不变不重画', () {
      MuseGlobePainter p() => MuseGlobePainter(
        shapes: null,
        center: const MuseGeoPoint(10, 170),
        home: museHomeCity,
        exit: _la,
        connected: true,
        utc: DateTime.utc(2026, 12, 30, 17, 46),
        palette: MuseGlobePalette.dark(accent: Colors.green, ink: Colors.white),
        phase: MuseGlobePhase.done,
        labelStyle: const TextStyle(fontSize: 14),
      );
      expect(p().shouldRepaint(p()), isFalse);
    });
  });

  test('源码守卫：不用径向 / 扫描渐变，没有定时器 / 循环，不请求定位，不加依赖', () {
    for (final f in [
      'lib/features/muse/home/route_map/globe_geo.dart',
      'lib/features/muse/home/route_map/muse_globe.dart',
      'lib/features/muse/home/globe_card.dart',
    ]) {
      final s = File(f).readAsStringSync();
      for (final bad in ['RadialGradient(', 'SweepGradient(', 'Gradient.radial', 'Gradient.sweep', 'Timer', '.repeat(', 'Stream.periodic', 'geolocator', 'Geolocator']) {
        expect(s, isNot(contains(bad)), reason: '$f: $bad');
      }
    }
    final pub = File('pubspec.yaml').readAsStringSync();
    expect(pub, isNot(contains('geolocator')));
    expect(pub, isNot(contains('world-atlas')));
    expect(File('THIRD_PARTY_NOTICES.md').readAsStringSync(), contains('航线地球'));
    expect(File('lib/features/about/widget/open_source_page.dart').readAsStringSync(), contains("ValueKey('open_source_map')"));
  });
}
