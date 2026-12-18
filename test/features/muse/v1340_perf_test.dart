// 穿云 1.34.0 减负守卫（e2e #58/#59 模拟器中途掉线后加）：出发板投影走圆角矩形快路径、航图 / 翻牌区 / 换乘各自一个
// 重绘层；翻牌字静止时不裁剪、不重排字；Inlet 路径按位置缓存。
// Part of 穿云 (GPLv3).

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/glass/muse_liquid.dart';
import 'package:hiddify/features/muse/home/muse_home_page.dart';
import 'package:hiddify/features/muse/shell/muse_shell.dart';
import 'package:hiddify/features/muse/widget/muse_motion_widgets.dart';
import 'package:hiddify/features/muse/widget/muse_split_flap.dart';
import 'package:hiddify/features/muse/widget/signal_arrow.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'shot_harness.dart';

const _colors = MuseFlapColors(tile: Color(0xFFEEEEEE), ink: Color(0xFF111111), split: Color(0xFFFFFFFF), hinge: Color(0xFF999999));

Widget _flapApp(String text, {bool cells = true}) => MaterialApp(
  home: Scaffold(
    body: Center(
      child: SizedBox(
        width: 300,
        child: MuseSplitFlap(key: const ValueKey('flap'), text: text, colors: _colors, cells: cells),
      ),
    ),
  ),
);

void _repaintFlaps(WidgetTester t) {
  for (final e in find.descendant(of: find.byKey(const ValueKey('flap')), matching: find.byType(CustomPaint)).evaluate()) {
    e.renderObject!.markNeedsPaint();
  }
}

Future<void> _home(WidgetTester t, {bool connected = true}) async {
  final c = await museShotContainer(t, connected: connected, since: DateTime.now().subtract(const Duration(minutes: 3)));
  t.view.physicalSize = museShotSize * 2;
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: MaterialApp(home: MuseShellFrame(isMobile: true, currentIndex: 0, onTap: (_) {}, child: const MuseHomePage())),
    ),
  );
  await t.pump(const Duration(milliseconds: 100));
  await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  await t.pump(const Duration(seconds: 1));
}

Future<void> _done(WidgetTester t) async {
  await t.pumpWidget(const SizedBox.shrink());
  await t.pump(const Duration(seconds: 1));
}

bool _hasBoundaryBetween(WidgetTester t, Finder inner, Finder outer) {
  final outerRo = t.renderObject(outer);
  RenderObject? ro = t.renderObject(inner).parent;
  while (ro != null && ro != outerRo) {
    if (ro is RenderRepaintBoundary) return true;
    ro = ro.parent;
  }
  return false;
}

void main() {
  group('翻牌字静止时缓存', () {
    for (final cells in [true, false]) {
      testWidgets('${cells ? '逐字' : '整条'}：静止重画、父级重建不裁剪、不重排字；翻动时才按半片裁剪', (t) async {
        await t.pumpWidget(_flapApp('洛杉矶 173', cells: cells));
        await t.pumpAndSettle();
        final layouts = MuseSplitFlap.debugTextLayouts;
        final clips = MuseSplitFlap.debugHalfClips;
        for (var i = 0; i < 3; i++) {
          _repaintFlaps(t);
          await t.pump();
        }
        await t.pumpWidget(_flapApp('洛杉矶 173', cells: cells));
        _repaintFlaps(t);
        await t.pump();
        expect(MuseSplitFlap.debugTextLayouts, layouts, reason: '静止重画不重排字');
        expect(MuseSplitFlap.debugHalfClips, clips, reason: '静止不按半片裁剪');

        await t.pumpWidget(_flapApp('东京 86', cells: cells));
        await t.pump(const Duration(milliseconds: 60));
        await t.pump(const Duration(milliseconds: 60));
        expect(MuseSplitFlap.debugHalfClips, greaterThan(clips), reason: '翻动时按半片画');
        await t.pumpAndSettle();
        final afterFlip = MuseSplitFlap.debugTextLayouts;
        // 每个出现过的字最多排一次（不是每帧排一次）
        expect(afterFlip - layouts, lessThanOrEqualTo(cells ? 8 : 2));
        final clips2 = MuseSplitFlap.debugHalfClips;
        _repaintFlaps(t);
        await t.pump();
        expect(MuseSplitFlap.debugTextLayouts, afterFlip);
        expect(MuseSplitFlap.debugHalfClips, clips2);
        expect(t.binding.hasScheduledFrame, isFalse);
      });
    }
  });

  group('Inlet 路径按位置缓存', () {
    test('同一栏、同一位置、同一样式只算一次；位置变了再算', () {
      debugClearInletCache();
      const spec = MuseInletSpec(edge: MuseInletEdge.top, tab: Color(0xFFFFFFFF), fillet: 10, barRadius: 28, sheen: Color(0x33FFFFFF), line: Color(0x55FFFFFF), tabRadius: 18);
      const bar = Rect.fromLTWH(0, 0, 380, 64);
      void paint(Rect tab) {
        final r = ui.PictureRecorder();
        museInletPaint(Canvas(r), bar, tab, spec);
        r.endRecording().dispose();
      }

      final before = debugInletPathBuilds;
      paint(const Rect.fromLTWH(10, 0, 80, 56));
      paint(const Rect.fromLTWH(10, 0, 80, 56));
      paint(const Rect.fromLTWH(10, 0, 80, 56));
      expect(debugInletPathBuilds, before + 1);
      paint(const Rect.fromLTWH(30, 0, 80, 56));
      expect(debugInletPathBuilds, before + 2);
      paint(const Rect.fromLTWH(10, 0, 80, 56));
      expect(debugInletPathBuilds, before + 2, reason: '最近用过的位置还在缓存里');
      const side = MuseInletSpec(edge: MuseInletEdge.right, tab: Color(0xFFFFFFFF), fillet: 10, tabRadius: 12);
      final r = ui.PictureRecorder();
      final canvas = Canvas(r);
      museInletPaint(canvas, const Rect.fromLTWH(0, 0, 220, 800), const Rect.fromLTWH(8, 100, 212, 48), side);
      museInletPaint(canvas, const Rect.fromLTWH(0, 0, 220, 800), const Rect.fromLTWH(8, 100, 212, 48), side);
      r.endRecording().dispose();
      expect(debugInletPathBuilds, before + 3);
    });

    testWidgets('首页浮条静止后重画：不再做路径运算', (t) async {
      await _home(t);
      await t.pump(const Duration(seconds: 2));
      final builds = debugInletPathBuilds;
      t.renderObject(find.byKey(const ValueKey('muse_dock_lens'))).markNeedsPaint();
      await t.pump();
      expect(debugInletPathBuilds, builds);
      await _done(t);
    });
  });

  group('出发板减负', () {
    testWidgets('投影单独一层（圆角矩形 BoxShadow 快路径），板面不带投影；航图、翻牌区、换乘各自一个重绘层', (t) async {
      await _home(t);
      final shadow = t.widget<DecoratedBox>(find.byKey(const ValueKey('home_hero_shadow')));
      final sd = shadow.decoration as BoxDecoration;
      expect(sd.boxShadow, isNotEmpty);
      expect(sd.borderRadius, isNotNull);
      expect(sd.shape, BoxShape.rectangle);
      final board = t.widget<DecoratedBox>(find.byKey(const ValueKey('home_hero_card'))).decoration;
      if (board is BoxDecoration) {
        expect(board.boxShadow, anyOf(isNull, isEmpty));
      } else {
        expect((board as ShapeDecoration).shadows, anyOf(isNull, isEmpty), reason: '超椭圆不再按路径做模糊投影');
      }
      expect(_hasBoundaryBetween(t, find.byKey(const ValueKey('home_hero_map')), find.byKey(const ValueKey('home_hero_card'))), isTrue, reason: '航图有自己的重绘层');
      expect(_hasBoundaryBetween(t, find.byKey(const ValueKey('home_board')), find.byKey(const ValueKey('home_hero_card'))), isTrue, reason: '翻牌区有自己的重绘层');
      expect(_hasBoundaryBetween(t, find.byKey(const ValueKey('home_hero_card')), find.byKey(const ValueKey('home_hero_shadow'))), isTrue, reason: '板面与投影分层');
      await _done(t);
    });
  });
  // 1.35.0：「无常驻动画」的白名单只放行信号箭头 SignalArrow（用户 2026-12-17 授权的唯一例外）。
  group('常驻动画白名单（1.35.0）', () {
    test('界面代码里无终点的循环：只有 SignalArrow 交替；其余定时 / 重复都有终点或不是动画', () {
      // 界面文件（State / 组件）里的 Timer.periodic 与 .repeat(
      const allowed = {
        // 唯一的常驻动画例外：前台 + 有流量 + 标准动效时两半交替
        'lib/features/muse/widget/signal_arrow.dart': 'Timer.periodic',
        // 连接时长的文字每秒走一次（只换字、不是动画；离开首页 / 切后台即停）
        'lib/features/muse/home/hero_card.dart': 'Timer.periodic', // 1.35.2 #8：随连接卡从 muse_home_page.dart 拆出
        // 等待态扫光：有超时（museSwitchSweepTimeout），到点即停
        'lib/features/muse/widget/muse_motion_widgets.dart': '.repeat(',
        // 骨架屏闪光：repeat(count: maxPasses)，有次数上限
        'lib/core/widget/shimmer_skeleton.dart': '.repeat(',
      };
      final found = <String>{};
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
        final src = f.readAsStringSync();
        if (!RegExp(r'extends (Consumer)?State<|StatefulWidget|HookWidget|HookConsumerWidget').hasMatch(src)) continue;
        if (src.contains('Timer.periodic') || src.contains('.repeat(')) found.add(f.path);
      }
      expect(found, unorderedEquals(allowed.keys), reason: '新的循环动画 / 周期定时器不进白名单');
      expect(File('lib/core/widget/shimmer_skeleton.dart').readAsStringSync(), contains('repeat(count:'));
      expect(File('lib/features/muse/widget/muse_motion_widgets.dart').readAsStringSync(), contains('widget.timeout'));
      final arrow = File('lib/features/muse/widget/signal_arrow.dart').readAsStringSync();
      expect(arrow, isNot(contains('AnimationController')), reason: '箭头不用逐帧 Ticker');
      expect(arrow, contains('museSignalShouldBlink('));
    });

    testWidgets('首页已连接有流量：只有信号箭头在交替（扫光不跑）；切后台全部停下', (t) async {
      SignalArrow.enabled = true;
      addTearDown(() => SignalArrow.enabled = false);
      final base = SignalArrow.debugActiveTimers;
      await _home(t);
      final arrows = t.stateList<SignalArrowState>(find.byType(SignalArrow)).toList();
      expect(arrows, isNotEmpty);
      expect(arrows.where((a) => a.blinking), isNotEmpty);
      expect(SignalArrow.debugActiveTimers, greaterThan(base));
      expect(MuseSweep.debugRunning, 0);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await t.pump();
      expect(SignalArrow.debugActiveTimers, base, reason: '后台不交替、不留定时器');
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump();
      await _done(t);
      expect(SignalArrow.debugActiveTimers, base);
    });
  });
}
