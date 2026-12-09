// 穿云 1.18.0 P3 - 数字 / 名称遮罩滚动（MuseRoll）与等待态扫光（MuseSweep）。
// 都只用 paint 阶段属性；MuseRoll 一次性（510ms），MuseSweep 只在标准档、等待态可见时运行并有超时。
// Part of 穿云 (GPLv3).

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:hiddify/features/muse/widget/muse_motion.dart';

/// Rolls [child] when [value] changes: the old content slides up out of a mask in 260 ms, the new
/// one slides in after 90 ms over 420 ms. 精简 / 关闭 replace at once. For low-frequency values only
/// (延迟, 节点名) — never for per-second numbers such as 实时速率.
class MuseRoll extends StatefulWidget {
  const MuseRoll({super.key, required this.value, required this.child, this.alignment = AlignmentDirectional.centerStart});

  final Object? value;
  final Widget child;
  final AlignmentGeometry alignment;

  /// tests: rolls currently animating
  @visibleForTesting
  static int debugRolling = 0;

  static final _total = MuseMotion.maskInDelay + MuseMotion.maskIn;

  @override
  State<MuseRoll> createState() => _MuseRollState();
}

class _MuseRollState extends State<MuseRoll> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: MuseRoll._total)
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed && mounted) {
        _setRolling(false);
        setState(() => _old = null);
      }
    });
  Widget? _old;
  int _gen = 0;
  bool _rolling = false;

  void _setRolling(bool v) {
    if (_rolling == v) return;
    _rolling = v;
    MuseRoll.debugRolling += v ? 1 : -1;
  }

  /// 1.23.0 N20：旧字从它被打断时所在的位置退出（第一次变化还没滑到位就来了第二次时，不先跳回原位）
  Offset _outFrom = Offset.zero;

  /// 1.23.0 N10 / N20：退出改快起（原 exitCurve 先慢后快）
  late final Animation<double> _outT = CurvedAnimation(
    parent: _c,
    curve: Interval(0, MuseMotion.maskOut.inMicroseconds / MuseRoll._total.inMicroseconds, curve: MuseMotion.curve),
  );
  late final Animation<Offset> _out = _outT.drive(_OutFrom(this));
  late final Animation<Offset> _in = Tween(begin: const Offset(0, 1), end: Offset.zero).animate(
    CurvedAnimation(
      parent: _c,
      curve: Interval(MuseMotion.maskInDelay.inMicroseconds / MuseRoll._total.inMicroseconds, 1, curve: MuseMotion.curve),
    ),
  );

  @override
  void didUpdateWidget(MuseRoll old) {
    super.didUpdateWidget(old);
    if (old.value == widget.value) return;
    if (museMotionLevel(context) != MuseMotionLevel.standard || old.value == null) {
      _c.stop();
      _setRolling(false);
      _old = null;
      return;
    }
    // 1.23.0 N20：上一次的新字还在滑入时，它从当前位置直接退出
    _outFrom = _old != null && _c.isAnimating ? _in.value : Offset.zero;
    _old = old.child;
    _gen++;
    _setRolling(true);
    _c.forward(from: 0);
  }

  @override
  void dispose() {
    _setRolling(false);
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final old = _old;
    final rolling = old != null;
    return ClipRect(
      clipBehavior: rolling ? Clip.hardEdge : Clip.none,
      child: Stack(
        alignment: widget.alignment,
        children: [
          if (old != null)
            KeyedSubtree(
              key: ValueKey('roll_old_$_gen'),
              child: ExcludeSemantics(child: SlideTransition(position: _out, child: old)),
            ),
          KeyedSubtree(
            key: const ValueKey('roll_current'),
            child: rolling ? SlideTransition(position: _in, child: widget.child) : widget.child,
          ),
        ],
      ),
    );
  }
}

/// 退出位移：从 [_MuseRollState._outFrom] 到上方一整行。
class _OutFrom extends Animatable<Offset> {
  _OutFrom(this.state);
  final _MuseRollState state;

  @override
  Offset transform(double t) => Offset.lerp(state._outFrom, const Offset(0, -1), t)!;
}

/// A light band sweeping across [child] while [active] (等待态：切节点、测速、更新订阅、连接中).
/// Runs only on 标准, only while the page is on screen (tickers are muted otherwise), and stops
/// for good after [timeout]; otherwise it is just [child].
class MuseSweep extends StatefulWidget {
  const MuseSweep({super.key, required this.child, this.active = true, this.timeout = MuseMotion.sweepTimeout});

  final Widget child;
  final bool active;
  final Duration timeout;

  /// tests: sweeps currently running
  @visibleForTesting
  static int debugRunning = 0;

  @override
  State<MuseSweep> createState() => _MuseSweepState();
}

class _MuseSweepState extends State<MuseSweep> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: MuseMotion.sweep);
  Timer? _timeout;
  bool _timedOut = false;
  bool _running = false;

  bool _shouldRun(BuildContext context) => widget.active && !_timedOut && museMotionRich(context);

  void _sync(bool run) {
    if (run == _running) return;
    _running = run;
    if (run) {
      MuseSweep.debugRunning++;
      _c.repeat();
      _timeout = Timer(widget.timeout, () {
        if (!mounted) return;
        setState(() => _timedOut = true);
      });
    } else {
      MuseSweep.debugRunning--;
      _c.stop();
      _timeout?.cancel();
      _timeout = null;
    }
  }

  @override
  void didUpdateWidget(MuseSweep old) {
    super.didUpdateWidget(old);
    // a new waiting period starts afresh
    if (widget.active && !old.active) _timedOut = false;
  }

  @override
  void dispose() {
    _sync(false);
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final run = _shouldRun(context);
    _sync(run);
    if (!run) return widget.child;
    final band = Theme.of(context).colorScheme.surface.withValues(alpha: 0.75);
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _c,
        child: widget.child,
        builder: (context, child) => ShaderMask(
          key: const ValueKey('muse_sweep_mask'),
          blendMode: BlendMode.srcATop,
          shaderCallback: (rect) => LinearGradient(
            colors: [band.withValues(alpha: 0), band, band.withValues(alpha: 0)],
            stops: const [0.35, 0.5, 0.65],
            transform: _SweepTransform(_c.value),
          ).createShader(rect),
          child: child,
        ),
      ),
    );
  }
}

/// moves the gradient from fully left of the box to fully right of it
class _SweepTransform extends GradientTransform {
  const _SweepTransform(this.t);

  final double t;

  @override
  Matrix4 transform(Rect bounds, {TextDirection? textDirection}) =>
      Matrix4.translationValues(bounds.width * (t * 2 - 1), 0, 0);
}

// ───────────────────────── 1.23.0 N15：逐位里程表 ─────────────────────────

/// 1.23.0 N15：一个整数的逐位里程表——只有变了的那几位滚动：数字变小（变快）往下滚（新字从上面落下），
/// 变大（变慢）往上滚；个位先动、高位依次晚 [MuseMotion.digitStagger]。位数变多时新的高位淡入；
/// 每位 [MuseMotion.digit]，一次性。精简档只交叉淡化（×0.6），关闭档直接换。
/// 数字用 [style]（要带等宽数字），读屏只读整个数。只给低频值（首页延迟），不给每秒变化的数。
class MuseOdometer extends StatefulWidget {
  const MuseOdometer({super.key, required this.value, required this.style});

  final int value;
  final TextStyle style;

  /// tests: odometers currently animating
  @visibleForTesting
  static int debugRolling = 0;

  /// 第 [place] 位（0 = 个位）开始动的时刻
  static Duration delayOf(int place) => MuseMotion.digitStagger * math.min(place, MuseMotion.digitMaxStagger);

  /// 改了 [changed] 位里最高那位是 [top] 时的总长
  static Duration totalFor(int top) => delayOf(top) + MuseMotion.digit;

  @override
  State<MuseOdometer> createState() => _MuseOdometerState();
}

class _MuseOdometerState extends State<MuseOdometer> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this)
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed && mounted) {
        _setRolling(false);
        setState(() => _from = null);
      }
    });

  /// 动画中：旧值的数字串（null = 静止）
  String? _from;

  /// 往下滚（变快）
  bool _down = false;
  bool _fadeOnly = false;
  bool _rolling = false;

  void _setRolling(bool v) {
    if (_rolling == v) return;
    _rolling = v;
    MuseOdometer.debugRolling += v ? 1 : -1;
  }

  @override
  void didUpdateWidget(MuseOdometer old) {
    super.didUpdateWidget(old);
    if (old.value == widget.value) return;
    final level = museMotionLevel(context);
    if (level == MuseMotionLevel.off) {
      _c.stop();
      _setRolling(false);
      _from = null;
      return;
    }
    // 上一次还没滚完又来新值：从上一次的目标值接着滚（低频值，最多差一拍）
    final from = '${old.value}';
    final to = '${widget.value}';
    var top = -1;
    for (var place = 0; place < math.max(from.length, to.length); place++) {
      if (_digitAt(from, place) != _digitAt(to, place)) top = place;
    }
    if (top < 0) return;
    _from = from;
    _down = widget.value < old.value;
    _fadeOnly = level == MuseMotionLevel.reduced;
    _c.duration = museScaleDuration(level, MuseOdometer.totalFor(top));
    _setRolling(true);
    _c.forward(from: 0);
  }

  static String? _digitAt(String s, int place) => place < s.length ? s[s.length - 1 - place] : null;

  @override
  void dispose() {
    _setRolling(false);
    _c.dispose();
    super.dispose();
  }

  Widget _glyph(String ch) => Text(ch, style: widget.style, maxLines: 1, softWrap: false);

  @override
  Widget build(BuildContext context) {
    final to = '${widget.value}';
    final from = _from;
    if (from == null) return Text(to, style: widget.style, maxLines: 1, softWrap: false);
    final total = _c.duration!.inMicroseconds;
    final level = _fadeOnly ? MuseMotionLevel.reduced : MuseMotionLevel.standard;
    final children = <Widget>[];
    for (var i = 0; i < to.length; i++) {
      final place = to.length - 1 - i;
      final ch = to[i];
      final was = _digitAt(from, place);
      if (was == ch) {
        children.add(_glyph(ch));
        continue;
      }
      final start = museScaleDuration(level, MuseOdometer.delayOf(place)).inMicroseconds / total;
      final end = math.min(1.0, start + museScaleDuration(level, MuseMotion.digit).inMicroseconds / total);
      final t = CurvedAnimation(parent: _c, curve: Interval(start, end, curve: _fadeOnly ? MuseMotion.plainCurve : MuseMotion.curve));
      children.add(
        KeyedSubtree(
          key: ValueKey('odometer_digit_$place'),
          child: _MuseOdometerDigit(t: t, from: was, to: ch, down: _down, fadeOnly: _fadeOnly || was == null, style: widget.style),
        ),
      );
    }
    return Semantics(
      label: to,
      child: ExcludeSemantics(child: Row(mainAxisSize: MainAxisSize.min, children: children)),
    );
  }
}

/// 一位：旧字 [from] 移出、新字 [to] 移入（[fadeOnly] 时原地交叉淡化；[from] 为 null 时新字淡入）。
class _MuseOdometerDigit extends AnimatedWidget {
  const _MuseOdometerDigit({required this.t, required this.from, required this.to, required this.down, required this.fadeOnly, required this.style})
    : super(listenable: t);

  final Animation<double> t;
  final String? from;
  final String to;
  final bool down;
  final bool fadeOnly;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final v = t.value;
    final dir = down ? 1.0 : -1.0;
    Widget glyph(String ch) => Text(ch, style: style, maxLines: 1, softWrap: false);
    final f = from;
    return ClipRect(
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (f != null && v < 1)
            fadeOnly
                ? Opacity(opacity: 1 - v, child: glyph(f))
                : FractionalTranslation(translation: Offset(0, dir * v), child: glyph(f)),
          // 新字决定这一位的宽高（等宽数字，宽度不跳）
          fadeOnly
              ? Opacity(opacity: v, child: glyph(to))
              : FractionalTranslation(translation: Offset(0, -dir * (1 - v)), child: glyph(to)),
        ],
      ),
    );
  }
}
