// 穿云 1.44.0「环球航线地球」：本机 → 出口城市的大圆航线画在一个正交投影的立体地球上，带晨昏线。
// 立体感不用径向 / 扫描渐变（e2e 模拟器会卡死，见 v1340_lens_rim_test）：海面一道斜向线性渐变（左上亮、右下暗）、
// 球缘几圈逐渐变淡的描边（边缘变暗）、左上一片线性高光、经纬网、夜半球半透明压暗（以太阳对点为中心的 90° 球冠，
// 晨昏线外侧 12° 分四层渐暗）。
// 动画只在连接成功 / 换出口城市时播一次（标准 1200 ms：地球转到航线中点 → 航线点亮 → 里程滚动 → 终点出现），
// 播完静止、不再出帧；精简档不转、只淡入（720 ms）；关闭档、页面不在前台时直接到终态。无循环、无定时器；
// 晨昏线随这次重建算一次，不定时刷新。
// Part of 穿云 (GPLv3).

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart' hide Text;
import 'package:hiddify/core/localization/zh_text.dart';
import 'package:hiddify/features/muse/home/route_map/globe_geo.dart';
import 'package:hiddify/features/muse/home/route_map/route_geo.dart';
import 'package:hiddify/features/muse/home/route_map/world_map.dart';
import 'package:hiddify/features/muse/widget/muse_motion.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_globe.dart';

export 'package:hiddify/features/muse/widget/muse_tokens_globe.dart';


/// 一次动画的各段进度（都已缓动，0–1）。
@immutable
class MuseGlobePhase {
  const MuseGlobePhase({required this.turn, required this.arc, required this.roll, required this.arrive});

  static const done = MuseGlobePhase(turn: 1, arc: 1, roll: 1, arrive: 1);

  /// 地球转动、航线画出、里程滚动、终点出现
  final double turn, arc, roll, arrive;

  /// 标准档：0–65% 转动，25–85% 画线，25–90% 里程滚动，75–100% 终点出现。
  factory MuseGlobePhase.at(double t, {bool turn = true}) {
    double seg(double a, double b) => ((t - a) / (b - a)).clamp(0.0, 1.0);
    return MuseGlobePhase(
      turn: turn ? Curves.easeInOutCubic.transform(seg(0, 0.65)) : 1,
      arc: Curves.easeOutCubic.transform(seg(0.25, 0.85)),
      roll: Curves.easeOutCubic.transform(seg(0.25, 0.9)),
      arrive: seg(0.75, 1),
    );
  }
}

/// 测试用：地球动画一共开始了几次。
int museGlobeDebugPlays = 0;

/// 标准档时长（精简档 ×0.6，关闭档 0）。
const museGlobeDuration = Duration(milliseconds: 1200);

/// 地球 + 一次性动画。[builder] 拿到地球本身与动画阶段（里程滚动用 [MuseGlobePhase.roll]）。
class MuseGlobeScene extends StatefulWidget {
  const MuseGlobeScene({
    super.key,
    required this.home,
    required this.exit,
    required this.connected,
    required this.now,
    required this.palette,
    required this.diameter,
    required this.labelStyle,
    required this.builder,
    this.showLabels = true,
  });

  final MuseCity home;

  /// 出口城市；null = 未知（只画本机）
  final MuseCity? exit;

  /// 已连接：航线用强调色；未连接：航线虚、淡
  final bool connected;

  /// 晨昏线、当地时间按这一刻算（随重建更新，不定时刷新）
  final DateTime now;
  final MuseGlobePalette palette;
  final double diameter;
  final TextStyle labelStyle;
  final bool showLabels;
  final Widget Function(BuildContext context, Widget globe, MuseGlobePhase phase) builder;

  @override
  State<MuseGlobeScene> createState() => _MuseGlobeSceneState();
}

class _MuseGlobeSceneState extends State<MuseGlobeScene> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: museGlobeDuration, value: 1);
  late MuseGeoPoint _from, _to;
  var _turn = true;
  MuseWorldShapes? _shapes = museWorldShapesLoaded;

  @override
  void initState() {
    super.initState();
    _to = _from = museGlobeAim(widget.home.point, widget.exit?.point);
    if (_shapes == null) {
      museLoadWorldShapes().then((s) {
        if (mounted && s != null) setState(() => _shapes = s);
      });
    }
  }

  @override
  void didUpdateWidget(MuseGlobeScene old) {
    super.didUpdateWidget(old);
    final moved = old.exit?.name != widget.exit?.name || old.home.name != widget.home.name;
    final connectedNow = widget.connected && !old.connected;
    if (!moved && !connectedNow) return;
    final aim = museGlobeAim(widget.home.point, widget.exit?.point);
    final shown = museGlobeTurn(_from, _to, MuseGlobePhase.at(_c.value, turn: _turn).turn);
    final level = museMotionLevel(context);
    final ticking = TickerMode.valuesOf(context).enabled;
    if (level == MuseMotionLevel.off || !ticking || widget.exit == null) {
      _from = _to = aim;
      _c.value = 1;
      return;
    }
    // 刚连上、城市没变：从偏东 35° 转回来，让「转到航线」看得见
    _from = moved ? shown : MuseGeoPoint(aim.lat, aim.lon - 35);
    _to = aim;
    _turn = level == MuseMotionLevel.standard;
    if (!_turn) _from = aim;
    _c.duration = museScaleDuration(level, museGlobeDuration);
    museGlobeDebugPlays++;
    _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.diameter;
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final phase = _c.isCompleted ? MuseGlobePhase.done : MuseGlobePhase.at(_c.value, turn: _turn);
        final globe = RepaintBoundary(
          child: CustomPaint(
            key: const ValueKey('globe_canvas'),
            size: Size.square(d),
            painter: MuseGlobePainter(
              shapes: _shapes,
              center: museGlobeTurn(_from, _to, phase.turn),
              home: widget.home,
              exit: widget.exit,
              connected: widget.connected,
              utc: widget.now.toUtc(),
              palette: widget.palette,
              phase: phase,
              labelStyle: widget.labelStyle,
              showLabels: widget.showLabels,
              hant: MuseZh.hant,
            ),
          ),
        );
        return widget.builder(context, globe, phase);
      },
    );
  }
}

/// 画地球（静止时整幅只画一次：外面包着 RepaintBoundary，参数不变不重画）。
class MuseGlobePainter extends CustomPainter {
  MuseGlobePainter({
    required this.shapes,
    required this.center,
    required this.home,
    required this.exit,
    required this.connected,
    required this.utc,
    required this.palette,
    required this.phase,
    required this.labelStyle,
    this.showLabels = true,
    this.hant = false,
  });

  final MuseWorldShapes? shapes;
  final MuseGeoPoint center;
  final MuseCity home;
  final MuseCity? exit;
  final bool connected;
  final DateTime utc;
  final MuseGlobePalette palette;
  final MuseGlobePhase phase;
  final TextStyle labelStyle;
  final bool showLabels;
  final bool hant;

  /// 测试用：一共画了几次。
  static int debugPaints = 0;

  /// 地球占画布的比例（四周留给城市名与抬升的航线）
  static const fill = 0.84;

  @override
  void paint(Canvas canvas, Size size) {
    debugPaints++;
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2 * fill;
    final view = MuseGlobeView(center);
    final disk = Rect.fromCircle(center: c, radius: r);
    final diskPath = Path()..addOval(disk);
    final aa = Paint()..isAntiAlias = true;

    // 1. 海面：斜向线性渐变（左上亮、右下暗）
    canvas.drawOval(
      disk,
      Paint()
        ..isAntiAlias = true
        ..shader = ui.Gradient.linear(c + Offset(-r, -r), c + Offset(r, r), [palette.oceanLight, palette.oceanDark]),
    );
    canvas.save();
    canvas.clipPath(diskPath);

    // 2. 经纬网（每 30°）
    final grid = Paint()
      ..isAntiAlias = true
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.6
      ..color = palette.grid;
    for (var lon = -180.0; lon < 180; lon += 30) {
      _polyline(canvas, [for (var lat = -84.0; lat <= 84; lat += 4) view.localOf(lat, lon)], c, r, grid);
    }
    for (var lat = -60.0; lat <= 60; lat += 30) {
      _polyline(canvas, [for (var lon = -180.0; lon <= 180; lon += 4) view.localOf(lat, lon)], c, r, grid);
    }

    // 3. 陆地 + 国界（细缝用海面色）；出口国家整块着色
    final s = shapes;
    if (s != null) {
      final land = Path()..fillType = PathFillType.nonZero;
      Path? lit;
      for (final country in s.countries) {
        final isExit = exit != null && country.code == exit!.region;
        for (final ring in country.rings) {
          final pts = museGlobeRing(ring, view);
          museGlobeAddRing(land, pts, c, r);
          if (isExit) museGlobeAddRing(lit ??= Path(), pts, c, r);
        }
      }
      canvas.drawPath(land, aa..color = palette.land);
      if (lit != null && connected) canvas.drawPath(lit, Paint()..isAntiAlias = true..color = palette.lit);
      canvas.drawPath(
        land,
        Paint()
          ..isAntiAlias = true
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.5
          ..strokeJoin = StrokeJoin.round
          ..color = palette.border,
      );
    }

    // 4. 夜半球（以太阳对点为中心的球冠）
    final anti = museAntisolar(museSubsolarPoint(utc));
    // 晨昏过渡：从 102° 到 90° 四层叠加，越往夜里越暗（叠到 90° 时正好是夜面的深度）
    final step = 1 - math.pow(1 - palette.night.a, 1 / 4).toDouble();
    for (final deg in const [102.0, 98.0, 94.0, 90.0]) {
      canvas.drawPath(museGlobeCap(anti, deg, view, c, r), Paint()..isAntiAlias = true..color = palette.night.withValues(alpha: step));
    }

    // 5. 立体感：左上线性高光 + 球缘几圈渐淡描边（边缘变暗）
    canvas.drawOval(
      disk,
      Paint()
        ..isAntiAlias = true
        ..shader = ui.Gradient.linear(c + Offset(-r * 0.75, -r * 0.75), c + Offset(r * 0.1, r * 0.1), [palette.highlight, palette.highlight.withValues(alpha: 0)]),
    );
    const rings = 6;
    final w = r * 0.035;
    for (var i = 0; i < rings; i++) {
      final k = 1 - i / rings;
      canvas.drawCircle(
        c,
        r - w * (i + 0.5),
        Paint()
          ..isAntiAlias = true
          ..style = PaintingStyle.stroke
          ..strokeWidth = w
          ..color = palette.shade.withValues(alpha: palette.shade.a * k * k),
      );
    }
    canvas.restore();
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..isAntiAlias = true
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = palette.rim,
    );

    // 6. 航线（抬升的大圆弧；背面一段虚、淡）
    final homeL = view.localOf(home.lat, home.lon);
    final e = exit;
    MuseVec3? exitL;
    if (e != null) {
      exitL = view.localOf(e.lat, e.lon);
      final arc = museGlobeArc(home.point, e.point, view);
      final m = (phase.arc * (arc.length - 1)).round();
      if (m > 0) _drawArc(canvas, arc.sublist(0, m + 1), c, r, tip: phase.arc < 1);
    }

    // 7. 本机点（空心圈）、出口点（实心 + 白圈）与城市名
    if (homeL.z >= 0) {
      final o = MuseGlobeView.screen(homeL, c, r);
      canvas.drawCircle(o, 5, Paint()..isAntiAlias = true..color = palette.halo);
      canvas.drawCircle(
        o,
        4,
        Paint()
          ..isAntiAlias = true
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = palette.home,
      );
    }
    if (e != null && exitL != null && exitL.z >= 0 && phase.arrive > 0) {
      final o = MuseGlobeView.screen(exitL, c, r);
      final rr = 3 + 2.5 * Curves.easeOutBack.transform(phase.arrive);
      canvas.drawCircle(o, rr + 2, Paint()..isAntiAlias = true..color = palette.halo.withValues(alpha: phase.arrive));
      canvas.drawCircle(o, rr, Paint()..isAntiAlias = true..color = (connected ? palette.arc : palette.home).withValues(alpha: phase.arrive));
    }
    if (showLabels) {
      final placed = <Rect>[];
      if (homeL.z >= 0) placed.add(_label(canvas, size, home.name, MuseGlobeView.screen(homeL, c, r), c, placed, 1));
      if (e != null && exitL != null && exitL.z >= 0 && phase.arrive > 0) _label(canvas, size, e.name, MuseGlobeView.screen(exitL, c, r), c, placed, phase.arrive);
    }
  }

  void _polyline(Canvas canvas, List<MuseVec3> pts, Offset c, double r, Paint paint) {
    final path = Path();
    var open = false;
    for (final p in pts) {
      if (p.z < 0) {
        open = false;
        continue;
      }
      final o = MuseGlobeView.screen(p, c, r);
      if (open) {
        path.lineTo(o.dx, o.dy);
      } else {
        path.moveTo(o.dx, o.dy);
        open = true;
      }
    }
    canvas.drawPath(path, paint);
  }

  void _drawArc(Canvas canvas, List<MuseVec3> pts, Offset c, double r, {required bool tip}) {
    final color = connected ? palette.arc : palette.home.withValues(alpha: 0.55);
    final front = Path(), back = Path();
    var frontOpen = false;
    for (var i = 0; i < pts.length; i++) {
      final p = pts[i];
      final o = MuseGlobeView.screen(p, c, r);
      if (museGlobeVisible(p)) {
        frontOpen ? front.lineTo(o.dx, o.dy) : front.moveTo(o.dx, o.dy);
        frontOpen = true;
      } else {
        frontOpen = false;
        // 背面：每隔一段画一小截（虚线）
        if (i > 0 && i.isEven) {
          final q = MuseGlobeView.screen(pts[i - 1], c, r);
          back
            ..moveTo(q.dx, q.dy)
            ..lineTo(o.dx, o.dy);
        }
      }
    }
    final stroke = Paint()
      ..isAntiAlias = true
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(back, stroke..strokeWidth = 1.2..color = color.withValues(alpha: color.a * 0.45));
    if (connected) canvas.drawPath(front, stroke..strokeWidth = 7..color = palette.arc.withValues(alpha: 0.18));
    canvas.drawPath(front, stroke..strokeWidth = connected ? 2.5 : 1.6..color = color);
    if (tip && museGlobeVisible(pts.last)) {
      canvas.drawCircle(MuseGlobeView.screen(pts.last, c, r), 3.5, Paint()..isAntiAlias = true..color = color);
    }
  }

  /// 城市名：放在点的右上，出画布就翻到左 / 下，避开已放的字；返回占的位置。
  Rect _label(Canvas canvas, Size size, String text, Offset dot, Offset c, List<Rect> placed, double alpha) {
    final style = labelStyle.copyWith(color: palette.label.withValues(alpha: palette.label.a * alpha));
    final tp = TextPainter(text: TextSpan(text: hant ? museZh(text) : text, style: style), textDirection: TextDirection.ltr, maxLines: 1)..layout();
    const gap = 7.0;
    final candidates = [
      if (dot.dx >= c.dx) Offset(dot.dx + gap, dot.dy - tp.height - 2) else Offset(dot.dx - gap - tp.width, dot.dy - tp.height - 2),
      if (dot.dx >= c.dx) Offset(dot.dx - gap - tp.width, dot.dy - tp.height - 2) else Offset(dot.dx + gap, dot.dy - tp.height - 2),
      Offset(dot.dx - tp.width / 2, dot.dy + gap),
      Offset(dot.dx - tp.width / 2, dot.dy - gap - tp.height),
    ];
    Rect fit(Offset o) {
      final x = o.dx.clamp(0.0, math.max(0.0, size.width - tp.width)).toDouble();
      final y = o.dy.clamp(0.0, math.max(0.0, size.height - tp.height)).toDouble();
      return Offset(x, y) & tp.size;
    }

    var box = fit(candidates.first);
    for (final o in candidates) {
      final b = fit(o);
      if (!placed.any((p) => p.overlaps(b)) && !b.inflate(-1).contains(dot)) {
        box = b;
        break;
      }
    }
    // 描边底（让字压在陆地、夜面上都看得清）
    final halo = TextPainter(
      text: TextSpan(
        text: hant ? museZh(text) : text,
        style: style.copyWith(
          color: null,
          foreground: Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3
            ..strokeJoin = StrokeJoin.round
            ..color = palette.halo.withValues(alpha: palette.halo.a * alpha),
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    halo.paint(canvas, box.topLeft);
    tp.paint(canvas, box.topLeft);
    halo.dispose();
    tp.dispose();
    return box;
  }

  @override
  bool shouldRepaint(MuseGlobePainter old) =>
      old.shapes != shapes ||
      old.center != center ||
      old.home.name != home.name ||
      old.exit?.name != exit?.name ||
      old.connected != connected ||
      old.utc.difference(utc).inMinutes.abs() >= 1 ||
      old.palette != palette ||
      old.phase.arc != phase.arc ||
      old.phase.arrive != phase.arrive ||
      old.labelStyle != labelStyle ||
      old.showLabels != showLabels ||
      old.hant != hant;
}
