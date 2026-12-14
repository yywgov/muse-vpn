// 穿云 1.23.0 第 1 段：动效（N1 弹簧令牌、N2 透镜阻尼、N20 可打断）。
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/connection/model/connection_failure.dart';
import 'package:hiddify/features/connection/model/connection_status.dart';
import 'package:hiddify/features/muse/glass/muse_glass.dart';
import 'package:hiddify/features/muse/widget/muse_haptics.dart';
import 'package:hiddify/features/muse/widget/muse_motion.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_glass.dart';

Widget _wrap(MuseMotionLevel level, Widget child) =>
    MaterialApp(home: MuseMotionScope(level: level, child: Center(child: child)));

void main() {
  hapticsAndMenuTests();
  group('N1 弹簧令牌', () {
    test('四档参数：响应 + 阻尼比换算成 k、c', () {
      for (final s in [MuseSpring.snap, MuseSpring.move, MuseSpring.sheet, MuseSpring.arrive]) {
        final d = s.description;
        expect(d.mass, 1);
        expect(d.stiffness, closeTo(math.pow(2 * math.pi / s.response, 2), 1e-9));
        expect(d.damping, closeTo(4 * math.pi * s.damping / s.response, 1e-9));
        // 阻尼比反算回来一致
        expect(d.damping / (2 * math.sqrt(d.stiffness)), closeTo(s.damping, 1e-9));
      }
      expect(MuseSpring.snap, const MuseSpring(0.22, 1.0));
      expect(MuseSpring.move, const MuseSpring(0.32, 1.0));
      expect(MuseSpring.sheet, const MuseSpring(0.30, 0.85));
      expect(MuseSpring.arrive, const MuseSpring(0.40, 0.85));
    });

    test('snap / move 不过冲，sheet / arrive 只微过冲（< 1%），都在 0.6 秒内收住', () {
      for (final s in [MuseSpring.snap, MuseSpring.move, MuseSpring.sheet, MuseSpring.arrive, MuseSpring.reduced]) {
        final sim = SpringSimulation(s.description, 0, 1, 0);
        var peak = 0.0;
        for (var i = 0; i < 600; i++) {
          peak = math.max(peak, sim.x(i / 600));
        }
        expect(peak, lessThan(1 + s.overshoot + 0.002), reason: '$s');
        expect(s.settle, lessThan(const Duration(milliseconds: 600)), reason: '$s');
      }
      expect(MuseSpring.snap.overshoot, 0);
      expect(MuseSpring.sheet.overshoot, lessThan(0.01));
      expect(MuseSpring.reduced.settle, lessThan(MuseSpring.snap.settle));
    });

    test('档位：精简换成不回弹的短弹簧，关闭为 null', () {
      expect(museSpringFor(MuseMotionLevel.standard, MuseSpring.sheet), MuseSpring.sheet);
      expect(museSpringFor(MuseMotionLevel.reduced, MuseSpring.sheet), MuseSpring.reduced);
      expect(MuseSpring.reduced.damping, 1.0);
      expect(museSpringFor(MuseMotionLevel.off, MuseSpring.sheet), isNull);
    });
  });

  group('N2 透镜', () {
    test('点击 ζ 0.80、甩出 ζ 0.72，拉伸减半', () {
      double zeta(SpringDescription d) => d.damping / (2 * math.sqrt(d.stiffness * d.mass));
      expect(zeta(MuseGlassLens.spring), closeTo(0.80, 1e-9));
      expect(zeta(MuseGlassLens.flingSpring), closeTo(0.72, 1e-9));
      expect(MuseGlassLens.stretch, 0.09);
      expect(MuseGlassLens.squeeze, 0.04);
    });
  });

  group('N20 可打断', () {
    testWidgets('museSpringTo：中途改目标从当前值与速度接着走，不跳；收住后不再要帧', (t) async {
      late AnimationController c;
      await t.pumpWidget(_wrap(MuseMotionLevel.standard, _Host(onReady: (x) => c = x)));
      museSpringTo(c, 100, MuseSpring.move);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 16));
      }
      final before = c.value;
      final v = c.velocity;
      expect(before, greaterThan(5));
      expect(before, lessThan(95));
      expect(v, greaterThan(0));
      museSpringTo(c, 0, MuseSpring.move);
      await t.pump(const Duration(milliseconds: 16));
      // 下一帧与上一帧差 < 5%（仍带着向前的速度，先继续往前一点）
      expect((c.value - before).abs(), lessThan(5));
      await t.pumpAndSettle();
      expect(c.value, closeTo(0, 0.5));
      expect(t.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('museSpringTo：关闭档（spring 为 null）直接到终点、不出帧', (t) async {
      late AnimationController c;
      await t.pumpWidget(_wrap(MuseMotionLevel.standard, _Host(onReady: (x) => c = x)));
      museSpringTo(c, 42, null);
      expect(c.value, 42);
      expect(c.isAnimating, isFalse);
      await t.pump();
      expect(t.binding.hasScheduledFrame, isFalse);
    });

    for (final level in MuseMotionLevel.values) {
      testWidgets('MuseSpringBuilder（$level）：改值时从当前值弹过去，关闭档直接到位，结束后无帧', (t) async {
        final values = <double>[];
        Widget host(double v) => _wrap(
          level,
          MuseSpringBuilder(
            value: v,
            builder: (context, x, _) {
              values.add(x);
              return const SizedBox();
            },
          ),
        );
        await t.pumpWidget(host(0));
        await t.pumpWidget(host(1));
        if (level == MuseMotionLevel.off) {
          expect(values.last, 1);
          expect(t.binding.hasScheduledFrame, isFalse);
          return;
        }
        await t.pump(const Duration(milliseconds: 40));
        final mid = values.last;
        expect(mid, greaterThan(0));
        expect(mid, lessThan(1));
        // 中途反向：不跳回 1 或 0
        await t.pumpWidget(host(0));
        await t.pump(const Duration(milliseconds: 16));
        expect((values.last - mid).abs(), lessThan(0.25));
        await t.pumpAndSettle();
        expect(values.last, closeTo(0, 0.01));
        expect(t.binding.hasScheduledFrame, isFalse);
      });
    }
  });
}

void hapticsAndMenuTests() {
  group('N6 触感', () {
    setUp(museHapticLog.clear);

    test('只在手机上振；种类对应系统触感', () async {
      final calls = <String?>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (c) async {
        if (c.method == 'HapticFeedback.vibrate') calls.add(c.arguments as String?);
        return null;
      });
      addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      for (final p in [TargetPlatform.android, TargetPlatform.iOS]) {
        expect(museHapticsSupported(p), isTrue);
      }
      for (final p in [TargetPlatform.windows, TargetPlatform.macOS, TargetPlatform.linux]) {
        expect(museHapticsSupported(p), isFalse);
      }
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      for (final k in MuseHaptic.values) {
        museHaptic(k);
      }
      await Future<void>.delayed(Duration.zero);
      expect(museHapticLog, MuseHaptic.values);
      expect(calls, [
        'HapticFeedbackType.lightImpact',
        'HapticFeedbackType.errorNotification',
        'HapticFeedbackType.selectionClick',
        'HapticFeedbackType.mediumImpact',
        'HapticFeedbackType.selectionClick',
      ]);
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      museHaptic(MuseHaptic.connected);
      debugDefaultTargetPlatformOverride = null;
      expect(museHapticLog, hasLength(MuseHaptic.values.length), reason: '电脑上不振');
    });

    test('连接失败：连接中 / 已连接 → 带原因的断开才振', () {
      const fail = ConnectionStatus.disconnected(ConnectionFailure.unexpected());
      expect(museIsConnectFailure(const ConnectionStatus.connecting(), fail), isTrue);
      expect(museIsConnectFailure(const ConnectionStatus.connected(), fail), isTrue);
      expect(museIsConnectFailure(const ConnectionStatus.disconnected(), fail), isFalse);
      expect(museIsConnectFailure(null, fail), isFalse);
      expect(museIsConnectFailure(const ConnectionStatus.connecting(), const ConnectionStatus.disconnected()), isFalse);
      expect(museIsConnectFailure(const ConnectionStatus.connecting(), const ConnectionStatus.connected()), isFalse);
    });
  });

  group('N10 菜单', () {
    test('从贴着按钮的那个角长出来', () {
      const b = Rect.fromLTWH(0, 0, 200, 300);
      expect(museMenuGrowOrigin(b, const Offset(190, -10)), b.topRight);
      expect(museMenuGrowOrigin(b, const Offset(10, -10)), b.topLeft);
      expect(museMenuGrowOrigin(b, const Offset(180, 320)), b.bottomRight);
      expect(museMenuGrowOrigin(b, const Offset(20, 310)), b.bottomLeft);
      expect(MuseGlassLens.menuFrom, 0.92);
      expect(MuseMenuGrow.close, const Duration(milliseconds: 120));
    });

    for (final level in MuseMotionLevel.values) {
      testWidgets('打开不回弹、收住后无帧；半途收回从当前样子快起淡出、不跳（$level）', (t) async {
        final key = GlobalKey<MuseMenuGrowState>();
        await t.pumpWidget(_wrap(level, MuseMenuGrow(key: key, child: const SizedBox(width: 100, height: 100))));
        final r = t.renderObject<RenderMuseGrow>(find.byType(MuseMenuGrow));
        if (level == MuseMotionLevel.off) {
          expect(key.currentState!.progress, 1);
          await key.currentState!.retract();
          await t.pump();
          expect(t.binding.hasScheduledFrame, isFalse);
          return;
        }
        var maxScale = 0.0;
        for (var i = 0; i < 4; i++) {
          await t.pump(const Duration(milliseconds: 16));
          maxScale = math.max(maxScale, r.debugScale);
        }
        final s0 = r.debugScale;
        final o0 = r.debugOpacity;
        expect(o0, inExclusiveRange(0, 1));
        // 半途收回
        final done = key.currentState!.retract();
        await t.pump();
        await t.pump(const Duration(milliseconds: 16));
        expect(key.currentState!.closing, isTrue);
        expect((r.debugScale - s0).abs(), lessThan(0.03), reason: '缩放不跳');
        expect(r.debugOpacity, lessThan(o0), reason: '一开始就在变淡（快起）');
        await t.pumpAndSettle();
        await done;
        expect(key.currentState!.progress, 0);
        expect(t.binding.hasScheduledFrame, isFalse);
        expect(maxScale, lessThanOrEqualTo(1.0));
      });
    }

    testWidgets('完全打开后收回：120ms 内收完，先淡得快', (t) async {
      final key = GlobalKey<MuseMenuGrowState>();
      await t.pumpWidget(_wrap(MuseMotionLevel.standard, MuseMenuGrow(key: key, child: const SizedBox(width: 100, height: 100))));
      await t.pumpAndSettle();
      final r = t.renderObject<RenderMuseGrow>(find.byType(MuseMenuGrow));
      expect(r.debugScale, 1);
      expect(t.binding.hasScheduledFrame, isFalse);
      key.currentState!.retract();
      await t.pump();
      await t.pump(const Duration(milliseconds: 30));
      expect(r.debugOpacity, lessThan(0.6), reason: '30% 的时间已淡掉一半以上');
      expect(r.debugScale, inInclusiveRange(MuseMenuGrow.closeScale, 1));
      await t.pump(const Duration(milliseconds: 100));
      expect(key.currentState!.progress, 0);
    });
  });
}

class _Host extends StatefulWidget {
  const _Host({required this.onReady});
  final void Function(AnimationController) onReady;
  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> with SingleTickerProviderStateMixin {
  late final AnimationController c = AnimationController.unbounded(vsync: this);
  @override
  void initState() {
    super.initState();
    widget.onReady(c);
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}
