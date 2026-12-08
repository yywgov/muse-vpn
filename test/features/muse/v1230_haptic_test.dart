// 穿云 1.23.0 第 1 段：触感落点（N6）与 MuseRoll 可打断（N20）。
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/home/route_map/muse_route_map.dart';
import 'package:hiddify/features/muse/home/route_map/route_geo.dart';
import 'package:hiddify/features/muse/widget/muse_haptics.dart';
import 'package:hiddify/features/muse/widget/muse_motion.dart';
import 'package:hiddify/features/muse/widget/muse_motion_widgets.dart';
import 'package:hiddify/features/muse/widget/muse_skeleton.dart';

final _dots = MuseWorldDots.parse(File('assets/map/world_dots.bin').readAsBytesSync())!;
final _tokyo = museResolveExitPlace(nodeName: '日本 东京 01');
final _la = museResolveExitPlace(nodeName: '🇺🇸 Los Angeles');

Widget _map(MuseMotionLevel level, {required bool connected, required MuseExitPlace exit}) => MaterialApp(
  home: MuseMotionScope(
    level: level,
    child: Scaffold(
      body: SizedBox(width: 400, child: MuseRouteMap(connected: connected, exit: exit, dots: _dots)),
    ),
  ),
);

void main() {
  setUp(museHapticLog.clear);

  group('N6 连接成功的触感', () {
    testWidgets('标准档：落在弧线画完、落地涟漪开始的那一帧，只振一次；换节点重画不振', (t) async {
      await t.pumpWidget(_map(MuseMotionLevel.standard, connected: false, exit: _tokyo));
      await t.pump();
      await t.pumpWidget(_map(MuseMotionLevel.standard, connected: true, exit: _tokyo));
      await t.pump();
      final st = t.state<MuseRouteMapState>(find.byType(MuseRouteMap));
      var ms = 0;
      while (!st.landing && ms < 2000) {
        expect(museHapticLog, isEmpty, reason: '按下 / 画弧途中不振');
        await t.pump(const Duration(milliseconds: 16));
        ms += 16;
      }
      expect(st.landing, isTrue);
      expect(museHapticLog, [MuseHaptic.connected]);
      await t.pumpAndSettle();
      expect(museHapticLog, [MuseHaptic.connected]);
      // 换节点：重画、落地，但不再振
      await t.pumpWidget(_map(MuseMotionLevel.standard, connected: true, exit: _la));
      await t.pumpAndSettle();
      expect(museHapticLog, [MuseHaptic.connected]);
    });

    testWidgets('打开首页时已经连着：不振', (t) async {
      await t.pumpWidget(_map(MuseMotionLevel.standard, connected: true, exit: _tokyo));
      await t.pumpAndSettle();
      expect(museHapticLog, isEmpty);
    });

    for (final level in [MuseMotionLevel.reduced, MuseMotionLevel.off]) {
      testWidgets('$level：没有涟漪，连上的那一帧振（触感不是动效，保留）', (t) async {
        await t.pumpWidget(_map(level, connected: false, exit: _tokyo));
        await t.pump();
        await t.pumpWidget(_map(level, connected: true, exit: _tokyo));
        expect(museHapticLog, [MuseHaptic.connected]);
        await t.pumpAndSettle();
        expect(museHapticLog, [MuseHaptic.connected]);
      });
    }
  });

  group('N20 MuseRoll', () {
    testWidgets('第一次变化还在滑入时来了第二次：旧字从当前位置直接退出，不先跳回原位', (t) async {
      Widget roll(String v) => MaterialApp(
        home: MuseMotionScope(
          level: MuseMotionLevel.standard,
          child: Center(child: MuseRoll(value: v, child: Text(v))),
        ),
      );
      await t.pumpWidget(roll('10'));
      await t.pumpWidget(roll('20'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 120));
      final y20 = t.getTopLeft(find.text('20')).dy;
      final y10 = t.getTopLeft(find.text('10')).dy;
      // 「20」还在下方滑入途中
      expect(y20, greaterThan(y10));
      await t.pumpWidget(roll('30'));
      await t.pump();
      // 「20」从它此刻的位置开始退出（误差 < 1）
      expect(t.getTopLeft(find.text('20')).dy, closeTo(y20, 1));
      await t.pumpAndSettle();
      expect(find.text('20'), findsNothing);
      expect(find.text('30'), findsOneWidget);
      expect(MuseRoll.debugRolling, 0);
      expect(t.binding.hasScheduledFrame, isFalse);
    });
  });

  group('N17 骨架', () {
    Widget app(MuseMotionLevel level, Widget child) =>
        MaterialApp(home: MuseMotionScope(level: level, child: Scaffold(body: SizedBox(width: 300, child: child))));

    FadeTransition fade(WidgetTester t) =>
        t.widget<FadeTransition>(find.descendant(of: find.byType(MuseSkeleton), matching: find.byType(FadeTransition)));

    test('令牌：300ms 出现延迟、120ms 淡入', () {
      expect(MuseMotion.skeletonDelay, const Duration(milliseconds: 300));
      expect(MuseMotion.skeletonFadeIn, const Duration(milliseconds: 120));
    });

    for (final level in MuseMotionLevel.values) {
      testWidgets('$level：300ms 内不出现，之后淡入一次、静态、无帧；读屏始终说「加载中」', (t) async {
        final handle = t.ensureSemantics();
        await t.pumpWidget(app(level, MuseSkeleton.rows(rows: 2)));
        expect(find.bySemanticsLabel('加载中'), findsOneWidget);
        await t.pump(const Duration(milliseconds: 250));
        expect(fade(t).opacity.value, 0, reason: '数据很快就到时不闪骨架');
        expect(t.binding.hasScheduledFrame, isFalse, reason: '等待期间不要帧（只有一个计时器）');
        await t.pump(const Duration(milliseconds: 60));
        await t.pump(const Duration(milliseconds: 200));
        expect(fade(t).opacity.value, 1);
        expect(t.binding.hasScheduledFrame, isFalse, reason: '不循环');
        handle.dispose();
      });
    }

    testWidgets('300ms 内数据就到（骨架被移走）：计时器取消，不报错', (t) async {
      await t.pumpWidget(app(MuseMotionLevel.standard, MuseSkeleton.rows(rows: 2)));
      await t.pump(const Duration(milliseconds: 100));
      await t.pumpWidget(app(MuseMotionLevel.standard, const Text('数据')));
      await t.pump(const Duration(milliseconds: 400));
      expect(t.takeException(), isNull);
      expect(t.binding.hasScheduledFrame, isFalse);
    });
  });
}
