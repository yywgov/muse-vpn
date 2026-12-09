// 穿云 1.23.0 第 3 段：N22 连接成功三拍（取景先动、120ms 后起笔、触感落在落地帧，总长约 1.2s）+ N23 弧线时长按距离算。
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/home/route_map/muse_route_map.dart';
import 'package:hiddify/features/muse/home/route_map/route_geo.dart';
import 'package:hiddify/features/muse/widget/muse_haptics.dart';
import 'package:hiddify/features/muse/widget/muse_motion.dart';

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

/// 连上后到振动（落地）的毫秒数
Future<(int, MuseRouteMapState)> _connect(WidgetTester t, MuseExitPlace exit) async {
  museHapticLog.clear();
  await t.pumpWidget(_map(MuseMotionLevel.standard, connected: false, exit: exit));
  await t.pump();
  await t.pumpWidget(_map(MuseMotionLevel.standard, connected: true, exit: exit));
  await t.pump();
  final st = t.state<MuseRouteMapState>(find.byType(MuseRouteMap));
  var ms = 0;
  while (museHapticLog.isEmpty && ms < 3000) {
    await t.pump(const Duration(milliseconds: 10));
    ms += 10;
  }
  return (ms, st);
}

void main() {
  test('N23 弧线时长按距离：近处 480ms 起，每千公里 +30ms，封顶 720ms；换节点 ×0.6', () {
    expect(museArcDrawDuration(0), const Duration(milliseconds: 480));
    expect(museArcDrawDuration(2000), const Duration(milliseconds: 540));
    expect(museArcDrawDuration(20000), MuseRouteMotion.draw);
    expect(museArcDrawDuration(2000, redraw: true), const Duration(milliseconds: 324));
    expect(museArcDrawDuration(20000, redraw: true), MuseRouteMotion.redraw);
    // 三拍总长（最远）≈ 1.2s
    expect((MuseRouteMotion.drawLead + MuseRouteMotion.draw + MuseRouteMotion.land).inMilliseconds, 1240);
  });

  testWidgets('N22 第二拍先动：已连接色 / 取景立刻开始，弧线 120ms 后才起笔', (t) async {
    await t.pumpWidget(_map(MuseMotionLevel.standard, connected: false, exit: _tokyo));
    await t.pump();
    await t.pumpWidget(_map(MuseMotionLevel.standard, connected: true, exit: _tokyo));
    await t.pump();
    final st = t.state<MuseRouteMapState>(find.byType(MuseRouteMap));
    await t.pump(const Duration(milliseconds: 80));
    // 已连接色（与取景、高亮同一拍）已经在变，弧线还没起笔
    expect(st.tint, greaterThan(0));
    expect(st.arcProgress, 0);
    await t.pump(const Duration(milliseconds: 80));
    expect(st.arcProgress, greaterThan(0));
    // 快起曲线：起笔后不久线头已经走出一大截
    await t.pumpAndSettle();
  });

  testWidgets('N22 触感落在落地帧，时刻随距离：东京早于洛杉矶；落地后约 400ms 停、之后无帧', (t) async {
    final (tokyo, st) = await _connect(t, _tokyo);
    expect(st.landing, isTrue);
    final home = st.widget.home.point;
    final expTokyo = (MuseRouteMotion.drawLead + museArcDrawDuration(museGeoDistanceKm(home, _tokyo.city!.point))).inMilliseconds;
    expect(tokyo, closeTo(expTokyo, 40));
    var ms = 0;
    while (st.animating && ms < 1000) {
      await t.pump(const Duration(milliseconds: 10));
      ms += 10;
    }
    expect(ms, closeTo(MuseRouteMotion.land.inMilliseconds, 40));
    await t.pump();
    expect(t.binding.hasScheduledFrame, isFalse);

    final (la, _) = await _connect(t, _la);
    final expLa = (MuseRouteMotion.drawLead + museArcDrawDuration(museGeoDistanceKm(home, _la.city!.point))).inMilliseconds;
    expect(la, closeTo(expLa, 40));
    expect(la, greaterThan(tokyo));
    expect(museHapticLog, [MuseHaptic.connected]);
    await t.pumpAndSettle();
  });
}
