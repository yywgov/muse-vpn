// 穿云 1.35.0 信号箭头 SignalArrow（设计规格 §2；用户 2026-12-17 21:19–21:20 需求）：
// 全 App 的箭头（⇅ 切换、⇄ 模式、↑↓ 上下行）都用它——上 / 上行 = 绿，下 / 下行 = 红。
// 只在「前台 + 已连接 + 有流量 + 标准动效档（非系统移除动画、非省电）」时，两半每 [SignalArrow.period] 轮流点亮一次
// （Timer 切状态 + 短淡入淡出，不用逐帧 Ticker）；其余情况立即停在静态双色、不留定时器。这是「无常驻动画」规则里
// 用户唯一授权的例外。包在 RepaintBoundary 里，只重画箭头本身。
// Part of 穿云 (GPLv3).

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:hiddify/features/connection/model/connection_status.dart';
import 'package:hiddify/features/muse/home/home_data.dart';
import 'package:hiddify/features/muse/widget/muse_motion.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:hiddify/core/localization/zh_hant.dart' show museZh;

/// 箭头的形状。
enum SignalArrowKind {
  /// ⇅ 上下切换（出发板订阅 / 节点行）
  swapVertical,

  /// ⇄ 左右切换（模式）
  swapHorizontal,

  /// ↑ 单个上行
  up,

  /// ↓ 单个下行
  down,
}

/// 「有信号」：已连接且这一秒有上行或下行流量。没连接时不读统计（不为它多开数据流）。
final museSignalLiveProvider = Provider<bool>((ref) {
  if (ref.watch(museConnectionProvider).valueOrNull is! Connected) return false;
  return ref.watch(museStatsProvider.select((s) => s.uplink > 0 || s.downlink > 0));
});

/// 1.35.2 第二批 #6：信号箭头的读屏文字。
String museSignalArrowLabel({required bool live}) => live ? '信号箭头：正在传输数据' : '信号箭头：暂无流量';

/// 箭头交替的条件（纯逻辑，测试直接调）。
bool museSignalShouldBlink({required bool live, required bool foreground, required MuseMotionLevel level, required bool enabled}) =>
    enabled && live && foreground && level == MuseMotionLevel.standard;

class SignalArrow extends ConsumerStatefulWidget {
  const SignalArrow({super.key, this.kind = SignalArrowKind.swapVertical, this.size = MuseIconSize.small, this.live});

  final SignalArrowKind kind;
  final double size;

  /// 覆盖「有信号」（测试 / 预览）；null = 读 [museSignalLiveProvider]
  final bool? live;

  /// 交替周期（约 0.9 s 一次）与淡入淡出时长
  static const period = Duration(milliseconds: 900);
  static const fade = Duration(milliseconds: 150);

  /// 熄灭那一半的透明度
  static const dimAlpha = 0.3;

  /// `flutter test` 里默认不交替（保证 pumpAndSettle 能停、测试结束没有挂着的定时器）；测试要验证交替时打开。
  static bool enabled = !_inFlutterTest;
  static bool get _inFlutterTest {
    try {
      return Platform.environment['FLUTTER_TEST'] == 'true';
    } catch (_) {
      return false;
    }
  }

  /// 测试用：现在挂着的定时器个数 / 交替次数 / 箭头重画次数。
  @visibleForTesting
  static int debugActiveTimers = 0;
  @visibleForTesting
  static int debugTicks = 0;
  @visibleForTesting
  static int debugPaints = 0;

  /// 上 / 上行的颜色（绿）与下 / 下行的颜色（红）
  static Color upColor(ColorScheme s) => MusePalette.green;
  static Color downColor(ColorScheme s) => MusePalette.red;

  @override
  ConsumerState<SignalArrow> createState() => SignalArrowState();
}

class SignalArrowState extends ConsumerState<SignalArrow> with WidgetsBindingObserver {
  Timer? _timer;
  bool _upLit = true;
  bool _foreground = true;

  /// 测试用：是否在交替。
  bool get blinking => _timer != null;

  /// 测试用：现在亮的是哪一半（交替时）。
  bool get upLit => _upLit;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final s = WidgetsBinding.instance.lifecycleState;
    _foreground = s == null || s == AppLifecycleState.resumed;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final fg = state == AppLifecycleState.resumed;
    if (fg == _foreground) return;
    setState(() => _foreground = fg);
  }

  void _sync(bool blink) {
    if (blink && _timer == null) {
      SignalArrow.debugActiveTimers++;
      _timer = Timer.periodic(SignalArrow.period, (_) {
        if (!mounted) return;
        SignalArrow.debugTicks++;
        setState(() => _upLit = !_upLit);
      });
    } else if (!blink && _timer != null) {
      _stop();
      _upLit = true;
    }
  }

  void _stop() {
    _timer?.cancel();
    if (_timer != null) SignalArrow.debugActiveTimers--;
    _timer = null;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool live = widget.live ?? (ref.watch(museSignalLiveProvider) as bool? ?? false);
    final blink = museSignalShouldBlink(live: live, foreground: _foreground && TickerMode.of(context) != false, level: museMotionLevel(context), enabled: SignalArrow.enabled);
    _sync(blink);
    final scheme = Theme.of(context).colorScheme;
    final up = SignalArrow.upColor(scheme);
    final down = SignalArrow.downColor(scheme);
    // 交替时亮的那一半满色、另一半淡；静止时两半都是满色（静态双色）
    final upAlpha = blink && !_upLit ? SignalArrow.dimAlpha : 1.0;
    final downAlpha = blink && _upLit ? SignalArrow.dimAlpha : 1.0;
    Widget half(IconData icon, Color c, double alpha, String key) => AnimatedOpacity(
      key: ValueKey(key),
      opacity: alpha,
      duration: blink ? SignalArrow.fade : Duration.zero,
      child: Icon(icon, size: widget.size, color: c),
    );
    final w = widget.size;
    final Widget body = switch (widget.kind) {
      SignalArrowKind.up => half(Icons.arrow_upward_outlined, up, 1, 'signal_up'),
      SignalArrowKind.down => half(Icons.arrow_downward_outlined, down, 1, 'signal_down'),
      // 两支细箭头并排：左上（绿）右下（红）
      SignalArrowKind.swapVertical => SizedBox(
        width: w,
        height: w,
        child: Stack(
          children: [
            Positioned(left: -w * 0.18, top: 0, bottom: 0, child: half(Icons.north_outlined, up, upAlpha, 'signal_up')),
            Positioned(right: -w * 0.18, top: 0, bottom: 0, child: half(Icons.south_outlined, down, downAlpha, 'signal_down')),
          ],
        ),
      ),
      // 上一支向右（绿）、下一支向左（红）
      SignalArrowKind.swapHorizontal => SizedBox(
        width: w,
        height: w,
        child: Stack(
          children: [
            Positioned(left: 0, right: 0, top: -w * 0.18, child: half(Icons.east_outlined, up, upAlpha, 'signal_up')),
            Positioned(left: 0, right: 0, bottom: -w * 0.18, child: half(Icons.west_outlined, down, downAlpha, 'signal_down')),
          ],
        ),
      ),
    };
    // 1.35.2 第二批 #6：读屏读中文状态（在已有中文总述的按钮里会被父级合并掉，不重复念）
    return Semantics(
      label: museZh(museSignalArrowLabel(live: live)),
      excludeSemantics: true,
      child: RepaintBoundary(
        child: CustomPaint(painter: _PaintCounter(), child: body),
      ),
    );
  }
}

/// 只数重画（测试：静止时箭头不重画）。
class _PaintCounter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) => SignalArrow.debugPaints++;

  @override
  bool shouldRepaint(_PaintCounter oldDelegate) => false;
}
