// 穿云 1.18.0 P0 / P6 - 统一动效令牌与三档动效（标准 / 精简 / 关闭）。
// 主曲线 cubic(.32,.86,.22,1)；进场 350–400ms、退场约 200ms、反馈约 150ms；无回弹弹簧与「到达」
// 轻回弹弹簧。所有动画一次性；唯一允许的持续动画是有期限的等待态（扫光），只在标准档、页面可见时运行。
// 只借思路与参数（公开设计规范），不含任何第三方代码或素材。
// Part of 穿云 (GPLv3).

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

/// 动效档位（实际生效的）。
enum MuseMotionLevel {
  /// 标准：完整动效
  standard,

  /// 精简：时长 ×0.6、无回弹、去掉扫光与循环光带，只保留淡入淡出与颜色变化
  reduced,

  /// 关闭：直接显示终态，等待态用静态文字
  off,
}

/// 外观 › 动效 里的选择。
enum MuseMotionChoice {
  auto('auto', '跟随系统'),
  standard('standard', '标准'),
  reduced('reduced', '精简'),
  off('off', '关');

  const MuseMotionChoice(this.key, this.title);

  final String key;
  final String title;

  static MuseMotionChoice fromKey(String k) => values.firstWhere((c) => c.key == k, orElse: () => auto);
}

/// 档位规则：系统「移除动画」永远优先（无障碍）；跟随系统时省电模式降为精简；手动选择不看省电模式。
MuseMotionLevel museResolveMotionLevel({
  required MuseMotionChoice choice,
  required bool systemDisable,
  required bool powerSave,
}) {
  if (systemDisable) return MuseMotionLevel.off;
  return switch (choice) {
    MuseMotionChoice.auto => powerSave ? MuseMotionLevel.reduced : MuseMotionLevel.standard,
    MuseMotionChoice.standard => MuseMotionLevel.standard,
    MuseMotionChoice.reduced => MuseMotionLevel.reduced,
    MuseMotionChoice.off => MuseMotionLevel.off,
  };
}

/// A spring as a [Curve] for implicit animations (AnimatedContainer…): the curve runs the spring
/// from 0 to 1 over its settle time; [settleDuration] is how long the animation should be.
class MuseSpringCurve extends Curve {
  MuseSpringCurve(this.spring) : _sim = SpringSimulation(spring, 0, 1, 0), _settle = _settleSeconds(spring);

  final SpringDescription spring;
  final SpringSimulation _sim;
  final double _settle;

  static double _settleSeconds(SpringDescription s) {
    final sim = SpringSimulation(s, 0, 1, 0, tolerance: const Tolerance(distance: 0.002, velocity: 0.02));
    var t = 0.0;
    while (t < 3 && !sim.isDone(t)) {
      t += 1 / 240;
    }
    return t <= 0 ? 0.001 : t;
  }

  Duration get settleDuration => Duration(microseconds: (_settle * 1e6).round());

  /// the largest value the curve reaches (1 = no overshoot)
  double get peak {
    var m = 0.0;
    for (var i = 0; i <= 200; i++) {
      final v = _sim.x(_settle * i / 200);
      if (v > m) m = v;
    }
    return m;
  }

  @override
  double transformInternal(double t) => _sim.x(t * _settle);
}

/// 动效令牌。原有名称保留（fast/mid/common/tab/pressFeedback/skeletonPulse/sheetDetents）。
abstract final class MuseMotion {
  /// 主曲线：快速起步、长而柔和的收尾（1.18.0 起所有缓动默认用它）
  static const curve = Cubic(0.32, 0.86, 0.22, 1.0);

  /// 退场：先慢后快（Material 3 emphasized accelerate）
  static const exitCurve = Cubic(0.3, 0.0, 0.8, 0.15);

  /// 精简档用的平稳缓动（无过冲）
  static const plainCurve = Cubic(0.2, 0.0, 0.0, 1.0);

  /// 进场（页面、弹层）
  static const enter = Duration(milliseconds: 380);

  /// 退场（返回）
  static const exit = Duration(milliseconds: 200);

  /// 1.19.1：页面进场（设置等子页每天进出几十次，工具型 UI 控制在 300ms；[enter] 的其他用途不变）
  static const page = Duration(milliseconds: 300);

  /// 1.19.1：返回页面的反向曲线——快起（返回是高频动作，不用先慢后快的 [exitCurve]）。
  /// 动画从 1 跑到 0，所以翻转主曲线。
  static final pageBackCurve = curve.flipped;

  /// 1.29.0 动效统一：展开收起、内容切换、列表条目进出（工具型 UI，300ms 主曲线）
  static const expand = Duration(milliseconds: 300);

  /// 1.29.0：玻璃浮层收回的淡出
  static const glassFade = Duration(milliseconds: 120);

  /// 1.29.0：列表程序化滚动（滚到某处）
  static const scroll = Duration(milliseconds: 360);

  /// 操作反馈（按压、颜色）
  static const feedback = Duration(milliseconds: 150);

  /// 「到达」时刻（连接成功）
  static const arrive = Duration(milliseconds: 450);

  static const fast = Duration(milliseconds: 200);

  /// 1.6.0 C1
  static const mid = Duration(milliseconds: 200);
  static const common = Duration(milliseconds: 300);
  /// 1.19.1：底部 Tab 切换 220 → 160ms（全应用最高频的动作之一，大幅减弱）
  static const tab = Duration(milliseconds: 160);

  /// 1.19.1：Tab 切换的横移幅度（宽度的 3%，原 6%）
  static const tabShift = 0.03;
  static const pressFeedback = feedback;

  /// 1.19.1：按压反馈——按下缩到 0.96、100ms；松开 160ms 回 1.0（主曲线，快起）
  static const pressScale = 0.96;
  static const pressIn = Duration(milliseconds: 100);
  static const pressOut = Duration(milliseconds: 160);
  static const tabCurve = curve;
  static const sheetDetents = [9 / 16, 0.9];

  /// 1.5.0: one half of a skeleton's pulse（1.23.0 起骨架不再脉冲，只留给旧的光带骨架参考）
  static const skeletonPulse = Duration(milliseconds: 900);

  /// 1.23.0 N17：骨架等多久仍没数据才出现、出现时的淡入时长
  static const skeletonDelay = Duration(milliseconds: 300);
  static const skeletonFadeIn = Duration(milliseconds: 120);

  /// 无回弹弹簧（形状、位置）
  static final springSmooth = SpringDescription.withDurationAndBounce(duration: const Duration(milliseconds: 350));

  /// 「到达」轻回弹（只用于到达时刻的形状变化）
  static final springArrive = SpringDescription.withDurationAndBounce(duration: const Duration(milliseconds: 400), bounce: 0.15);

  static final smoothCurve = MuseSpringCurve(springSmooth);
  static final arriveCurve = MuseSpringCurve(springArrive);

  /// P3 数字遮罩滚动（1.19.1 缩短，总长 300ms）：旧字上滑出 180ms；新字延迟 40ms、260ms 滑入
  static const maskOut = Duration(milliseconds: 180);
  static const maskIn = Duration(milliseconds: 260);
  static const maskInDelay = Duration(milliseconds: 40);

  /// 1.23.0 N15：延迟数字逐位滚动——每位 200ms 主曲线，个位先动、高位依次晚 20ms（最多晚 2 步，总长 ≤ 240ms）
  static const digit = Duration(milliseconds: 200);
  static const digitStagger = Duration(milliseconds: 20);
  static const digitMaxStagger = 2;

  /// 1.31.0：首页信息卡大数字的里程表滚动（明显档，用户 2026-12-14 要求动效「多且明显」）
  static const tick = Duration(milliseconds: 360);

  /// 等待态文字扫光：一趟 1100ms；最长持续时间（超时后停在静态文字）
  static const sweep = Duration(milliseconds: 1100);
  static const sweepTimeout = Duration(seconds: 30);

  /// 精简档的时长倍数
  static const reducedFactor = 0.6;
}

/// The app-wide 动效 level (外观 › 动效 + Android 省电模式), put above the pages by the app.
class MuseMotionScope extends InheritedWidget {
  const MuseMotionScope({super.key, required this.level, required super.child});

  final MuseMotionLevel level;

  static MuseMotionLevel? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<MuseMotionScope>()?.level;

  @override
  bool updateShouldNotify(MuseMotionScope oldWidget) => level != oldWidget.level;
}

/// 实际生效的档位：系统「移除动画」（或外观里选「关闭」，见 app.dart）→ 关闭；否则看 [MuseMotionScope]。
MuseMotionLevel museMotionLevel(BuildContext context) {
  if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return MuseMotionLevel.off;
  return MuseMotionScope.maybeOf(context) ?? MuseMotionLevel.standard;
}

/// 1.5.0: whether animations are off (Android 「移除动画」, Windows 「动画效果」 off; 1.18.0: or 动效「关闭」).
bool museReduceMotion(BuildContext context) => museMotionLevel(context) == MuseMotionLevel.off;

/// 1.18.0: whether waiting effects (扫光, 光带) may run — 标准档 only.
bool museMotionRich(BuildContext context) => museMotionLevel(context) == MuseMotionLevel.standard;

/// [d] for the current level: 0 when off, ×0.6 when reduced.
Duration museDuration(BuildContext context, Duration d) => museScaleDuration(museMotionLevel(context), d);

Duration museScaleDuration(MuseMotionLevel level, Duration d) => switch (level) {
  MuseMotionLevel.off => Duration.zero,
  MuseMotionLevel.reduced => d * MuseMotion.reducedFactor,
  MuseMotionLevel.standard => d,
};

/// [c] for the current level: springs and the main curve become [MuseMotion.plainCurve] when reduced.
Curve museCurve(BuildContext context, [Curve c = MuseMotion.curve]) =>
    museMotionLevel(context) == MuseMotionLevel.standard ? c : MuseMotion.plainCurve;

/// 1.5.0: [MuseMotion.fast] for the current level.
Duration museMotion(BuildContext context) => museDuration(context, MuseMotion.fast);

/// 1.18.0 P6: puts [level] above [child]; 「关闭」 also sets MediaQuery.disableAnimations so
/// Flutter's own widgets (switches, sheets, ink) stop animating too.
Widget museWrapMotion(BuildContext context, MuseMotionLevel level, Widget child) {
  Widget c = MuseMotionScope(level: level, child: child);
  if (level == MuseMotionLevel.off) {
    final mq = MediaQuery.maybeOf(context);
    if (mq != null && !mq.disableAnimations) c = MediaQuery(data: mq.copyWith(disableAnimations: true), child: c);
  }
  return c;
}

// ───────────────────────── 1.23.0 N1 / N20：弹簧令牌与可打断的弹簧值 ─────────────────────────

/// 1.23.0 N1：弹簧令牌——「响应时间 + 阻尼比」。质量 1，刚度 k = (2π / response)²，阻尼 c = 4π·ζ / response。
/// ζ = 1 是临界阻尼（不回弹）；ζ < 1 欠阻尼（过冲 e^(−πζ/√(1−ζ²))）。
/// 规则（N20）：位置 / 尺寸 / 缩放这类状态变化一律用弹簧，从当前值 + 当前速度接着走，不从头重播。
@immutable
class MuseSpring {
  const MuseSpring(this.response, this.damping);

  /// 响应时间（秒）：无阻尼时一个周期的长度，越小越快
  final double response;

  /// 阻尼比 ζ
  final double damping;

  /// 按压回位、开关、分段滑块：0.22s / ζ 1.0
  static const snap = MuseSpring(0.22, 1.0);

  /// 透镜、取景、位置：0.32s / ζ 1.0
  static const move = MuseSpring(0.32, 1.0);

  /// 弹层、抽屉：0.30s / ζ 0.85
  static const sheet = MuseSpring(0.30, 0.85);

  /// 只给连接成功：0.40s / ζ 0.85
  static const arrive = MuseSpring(0.40, 0.85);

  /// 精简档：所有弹簧换成这一档——更快、临界阻尼、不回弹
  static const reduced = MuseSpring(0.18, 1.0);

  /// 收敛判定：离终点 1/500 以内且几乎停下
  static const tolerance = Tolerance(distance: 0.002, velocity: 0.02);

  double get stiffness => math.pow(2 * math.pi / response, 2).toDouble();
  double get dampingCoefficient => 4 * math.pi * damping / response;

  SpringDescription get description => SpringDescription(mass: 1, stiffness: stiffness, damping: dampingCoefficient);

  /// 理论过冲比例（0 = 不过冲）
  double get overshoot => damping >= 1 ? 0 : math.exp(-math.pi * damping / math.sqrt(1 - damping * damping));

  /// 从 0 到 1、初速 0 时的收敛时间
  Duration get settle {
    final sim = SpringSimulation(description, 0, 1, 0, tolerance: tolerance);
    var t = 0.0;
    while (t < 3 && !sim.isDone(t)) {
      t += 1 / 240;
    }
    return Duration(microseconds: (t * 1e6).round());
  }

  @override
  bool operator ==(Object other) => other is MuseSpring && other.response == response && other.damping == damping;

  @override
  int get hashCode => Object.hash(response, damping);

  @override
  String toString() => 'MuseSpring(${response}s, ζ $damping)';
}

/// 1.23.0 N19：按压反馈的令牌。
abstract final class MusePress {
  /// 列表行 / 卡片按下时前景高亮的不透明度
  static const highlightAlpha = 0.08;

  /// 卡片（首页信息卡、订阅卡等可点卡片）按下缩到多少
  static const cardScale = 0.98;

  /// 按下的弹簧：很快到位（约 100ms），不回弹；松开用 [MuseSpring.snap]
  static const down = MuseSpring(0.12, 1.0);
}

/// 1.23.0 N1 / N28：[s] 在档位 [level] 下的样子——标准原样；精简换成 [MuseSpring.reduced]（不回弹）；
/// 关闭返回 null（调用方直接把值设成终点）。
MuseSpring? museSpringFor(MuseMotionLevel level, MuseSpring s) => switch (level) {
  MuseMotionLevel.standard => s,
  MuseMotionLevel.reduced => MuseSpring.reduced,
  MuseMotionLevel.off => null,
};

/// [museSpringFor] 按当前档位。
MuseSpring? museSpring(BuildContext context, MuseSpring s) => museSpringFor(museMotionLevel(context), s);

/// 1.23.0 N20：把（不限范围的）控制器 [c] 用弹簧带到 [target]——从当前值与当前速度接着走，中途改目标不跳、不重播。
/// [spring] 为 null（关闭档）时直接设到终点。[velocity] 可覆盖初速（例如松手时的手指速度，单位与值相同 / 秒）。
TickerFuture museSpringTo(AnimationController c, double target, MuseSpring? spring, {double? velocity}) {
  if (spring == null) {
    c.stop();
    c.value = target;
    return TickerFuture.complete();
  }
  final v = velocity ?? (c.isAnimating ? c.velocity : 0.0);
  if (c.value == target && v == 0) {
    c.stop();
    return TickerFuture.complete();
  }
  return c.animateWith(SpringSimulation(spring.description, c.value, target, v, tolerance: MuseSpring.tolerance, snapToEnd: true));
}

/// 1.23.0 N20：隐式弹簧——[value] 一变，就从当前值与速度用 [spring] 弹到新值（按档位：精简换成不回弹的短弹簧，
/// 关闭直接到位）。静止时不要帧；[builder] 每帧拿到当前值。
class MuseSpringBuilder extends StatefulWidget {
  const MuseSpringBuilder({super.key, required this.value, required this.builder, this.spring = MuseSpring.snap, this.child});

  final double value;
  final MuseSpring spring;
  final ValueWidgetBuilder<double> builder;
  final Widget? child;

  @override
  State<MuseSpringBuilder> createState() => _MuseSpringBuilderState();
}

class _MuseSpringBuilderState extends State<MuseSpringBuilder> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController.unbounded(vsync: this, value: widget.value);

  @override
  void didUpdateWidget(MuseSpringBuilder old) {
    super.didUpdateWidget(old);
    if (widget.value != old.value) museSpringTo(_c, widget.value, museSpring(context, widget.spring));
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      AnimatedBuilder(animation: _c, child: widget.child, builder: (context, child) => widget.builder(context, _c.value, child));
}
