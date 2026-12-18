// 穿云 1.22.0 Liquid Glass 方向 B 第 2 段 - 液态交互：底栏 / 侧栏的选中透镜。
//
// 选中块是一块会移动的玻璃透镜：换栏时按弹簧（1.23.0 起阻尼比 ζ 0.80，几乎不过冲）滑过去，移动越快拉得越长；
// 经过的图标被轻微放大，透镜边缘折射它下面的图标（折射只在 Impeller 着色器可用时有，见 muse_glass.dart）。
// 精简档、关闭档（含系统「移除动画」）直接跳到位。
// 省电：只在换栏这一次事件里跑弹簧；静止时没有计时器、不要帧、不重画。
// Part of 穿云 (GPLv3).

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:hiddify/core/localization/zh_text.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_ds.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:hiddify/features/muse/glass/muse_glass.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_board.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_color.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_glass.dart';

/// 1.34.0 Inlet：选中块从栏的哪条边接进来（凹角相连）。
enum MuseInletEdge { top, right }

/// 1.34.0 Inlet 液态选中块（方法参考 Scrolltide 组件页公开描述 + 车站翻牌的凹角标签）：栏是一条主题色深玻璃，
/// 选中块是一块页面色，从栏的上沿（底栏）或右沿（侧栏）用两道凹角接进来，像页面流进了栏里。
@immutable
class MuseInletSpec {
  const MuseInletSpec({required this.edge, required this.tab, required this.fillet, this.barRadius = 0, this.sheen, this.line, this.tabRadius = 0});

  final MuseInletEdge edge;

  /// 选中块（页面色）
  final Color tab;

  /// 凹角半径
  final double fillet;

  /// 选中块远离接口一侧的圆角
  final double tabRadius;

  /// 底栏：栏本身的圆角（凹角裁在栏里）、顶边高光带、亮细边（沿着栏和缺口的轮廓）
  final double barRadius;
  final Color? sheen;
  final Color? line;

  @override
  bool operator ==(Object other) =>
      other is MuseInletSpec &&
      other.edge == edge &&
      other.tab == tab &&
      other.fillet == fillet &&
      other.tabRadius == tabRadius &&
      other.barRadius == barRadius &&
      other.sheen == sheen &&
      other.line == line;

  @override
  int get hashCode => Object.hash(edge, tab, fillet, tabRadius, barRadius, sheen, line);
}

/// 透镜的样子：形状、底色、（侧栏）左侧的强调竖条。
@immutable
class MuseLensStyle {
  const MuseLensStyle({required this.shape, required this.fill, this.marker, this.markerSize = Size.zero, this.inlet, this.sunken});

  /// 1.35.0 拟物导航栏：选中块是凹槽，画内阴影（值 = 是否深色主题；null = 不画）
  final bool? sunken;

  /// 1.34.0：按 Inlet 画（null = 原来的圆角块）
  final MuseInletSpec? inlet;

  final ShapeBorder shape;
  final Color fill;

  /// 侧栏选中项左边的竖条颜色（null = 没有）
  final Color? marker;
  final Size markerSize;

  @override
  bool operator ==(Object other) =>
      other is MuseLensStyle && other.shape == shape && other.fill == fill && other.marker == marker && other.markerSize == markerSize && other.inlet == inlet && other.sunken == sunken;

  @override
  int get hashCode => Object.hash(shape, fill, marker, markerSize, inlet, sunken);
}

/// 透镜现在的位置（以格为单位，可以是小数和越界的过冲值）与速度（格 / 秒）。
class MuseLensMotion extends ChangeNotifier {
  double _position = 0;
  double _velocity = 0;

  double get position => _position;
  double get velocity => _velocity;

  /// 0..1：移动有多快（放大与折射的强度）
  double get speed => (_velocity.abs() / MuseGlassLens.fullSpeed).clamp(0.0, 1.0);

  /// 栏里的列表滚动了：透镜要按新位置重画
  void _poke() => notifyListeners();

  void _set(double p, double v) {
    if (p == _position && v == _velocity) return;
    _position = p;
    _velocity = v;
    notifyListeners();
  }
}

/// 透镜收敛时间：弹簧从一格外跑到离终点 1/500 格以内且几乎停下。
Duration museLensSettle([SpringDescription? spring]) {
  final sim = SpringSimulation(spring ?? MuseGlassLens.spring, 0, 1, 0, tolerance: const Tolerance(distance: 0.002, velocity: 0.02));
  var t = 0.0;
  while (t < 3 && !sim.isDone(t)) {
    t += 1 / 240;
  }
  return Duration(microseconds: (t * 1e6).round());
}

/// 一组可选的格子（底栏 / 侧栏）+ 一块在格子间移动的玻璃透镜。格子用 [MuseLensSlot] 标出，
/// 透镜底层用 [MuseLensBackdrop] 放在格子下面；本组件包在整块栏玻璃外面，透镜的玻璃层画在最上面。
class MuseGlassLensGroup extends StatefulWidget {
  const MuseGlassLensGroup({super.key, required this.index, required this.style, required this.child, this.glassLayer = true});

  /// 1.30.0：在格子上面再盖一层透镜玻璃（折射 + 高光边）。侧栏关掉：Windows 上这层玻璃把选中项的图标和竖条
  /// 盖成一块空的深色方块（用户 2026-12-14 截图），侧栏只留滑动的底色 + 竖条，图标画在它上面。
  final bool glassLayer;

  /// 选中的格子（-1 = 没有选中，透镜不画）
  final int index;
  final MuseLensStyle style;

  /// 含栏玻璃与 [MuseLensBackdrop]、[MuseLensSlot] 的子树
  final Widget child;

  @override
  State<MuseGlassLensGroup> createState() => MuseGlassLensGroupState();
}

class MuseGlassLensGroupState extends State<MuseGlassLensGroup> with SingleTickerProviderStateMixin {
  final motion = MuseLensMotion();
  final _slots = <int, RenderBox>{};
  late final AnimationController _c = AnimationController.unbounded(vsync: this)..addListener(_tick);

  /// 测试用：这一组透镜的弹簧跑过的帧数（静止时不增加）。
  @visibleForTesting
  static int debugTicks = 0;

  @override
  void initState() {
    super.initState();
    motion._set(widget.index.toDouble(), 0);
    _c.value = widget.index.toDouble();
    MuseGlassEngine.ensureLoaded();
    MuseGlassEngine.program.addListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _tick() {
    if (_c.isAnimating) debugTicks++;
    motion._set(_c.value, _c.isAnimating ? _c.velocity : 0);
  }

  @override
  void didUpdateWidget(MuseGlassLensGroup old) {
    super.didUpdateWidget(old);
    final to = widget.index;
    if (to == old.index) return;
    if (to < 0 || old.index < 0 || museMotionLevel(context) != MuseMotionLevel.standard) {
      // 精简 / 关闭：直接跳到位
      _c.stop();
      _c.value = to.toDouble();
      motion._set(to.toDouble(), 0);
      return;
    }
    final sim = SpringSimulation(
      MuseGlassLens.spring,
      _c.value,
      to.toDouble(),
      _c.isAnimating ? _c.velocity : 0,
      tolerance: const Tolerance(distance: 0.002, velocity: 0.02),
    );
    _c.animateWith(sim).whenCompleteOrCancel(() {
      if (mounted && !_c.isAnimating) motion._set(_c.value, 0);
    });
  }

  void _register(int i, RenderBox box) => _slots[i] = box;
  void _unregister(int i, RenderBox box) {
    if (identical(_slots[i], box)) _slots.remove(i);
  }

  @override
  void dispose() {
    MuseGlassEngine.program.removeListener(_changed);
    _c.dispose();
    motion.dispose();
    super.dispose();
  }

  void _scrolled() => motion._poke();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final mode = museGlassModeOf(context);
    final selected = widget.index >= 0;
    // 透镜的玻璃层放在整块栏玻璃的外面（与栏玻璃同一层取背景，坐标一致），底层由 [MuseLensBackdrop] 画在栏里面
    return _MuseLensScope(
      state: this,
      child: NotificationListener<ScrollNotification>(
        onNotification: (n) {
          _scrolled();
          return false;
        },
        child: Stack(
          children: [
            widget.child,
            if (selected && widget.glassLayer)
              Positioned.fill(
                child: IgnorePointer(
                  child: ExcludeSemantics(
                    child: _LensLayer(
                      group: this,
                      style: widget.style,
                      glass: true,
                      painter: MuseGlassPainter(
                        mode: mode,
                        program: mode == MuseGlassMode.refract ? MuseGlassEngine.program.value : null,
                        tokens: MuseGlassTokens.lensOf(scheme.brightness),
                        dark: scheme.brightness == Brightness.dark,
                        dpr: MediaQuery.devicePixelRatioOf(context),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// 第 [i] 格相对 [to] 的矩形（还没布局好时 null）。
  Rect? _slotRect(int i, RenderBox to) {
    final b = _slots[i];
    if (b == null || !b.attached || !b.hasSize) return null;
    return MatrixUtils.transformRect(b.getTransformTo(to), Offset.zero & b.size);
  }

  /// 透镜在 [to] 里的矩形：按位置在相邻两格间插值（过冲时线性外推），移动越快沿移动方向拉得越长。
  Rect? lensRect(RenderBox to) {
    if (_slots.isEmpty) return null;
    final n = _slots.keys.reduce(math.max) + 1;
    final p = motion.position;
    Rect? r;
    if (n == 1) {
      r = _slotRect(0, to);
    } else {
      final i0 = p.floor().clamp(0, n - 2);
      final a = _slotRect(i0, to);
      final b = _slotRect(i0 + 1, to);
      if (a == null || b == null) return null;
      r = Rect.lerp(a, b, p - i0);
    }
    if (r == null) return null;
    final s = motion.speed;
    if (s <= 0) return r;
    final horizontal = _horizontal(to) ?? true;
    // 1.34.0 Inlet：前缘先到、后缘跟上——只把前缘按速度往移动方向伸出去，后缘留在弹簧的位置
    if (widget.style.inlet != null) {
      final ahead = MuseInlet.lead * s * (horizontal ? r.width : r.height);
      final dir = motion.velocity.sign;
      if (horizontal) return dir >= 0 ? Rect.fromLTRB(r.left, r.top, r.right + ahead, r.bottom) : Rect.fromLTRB(r.left - ahead, r.top, r.right, r.bottom);
      return dir >= 0 ? Rect.fromLTRB(r.left, r.top, r.right, r.bottom + ahead) : Rect.fromLTRB(r.left, r.top - ahead, r.right, r.bottom);
    }
    // 沿移动方向拉长、另一向略收：像一滴被拖动的水
    final grow = 1 + MuseGlassLens.stretch * s;
    final shrink = 1 - MuseGlassLens.squeeze * s;
    return Rect.fromCenter(center: r.center, width: r.width * (horizontal ? grow : shrink), height: r.height * (horizontal ? shrink : grow));
  }

  bool? _horizontal(RenderBox to) {
    final a = _slotRect(0, to);
    final b = _slotRect(1, to);
    if (a == null || b == null) return null;
    return (b.center.dx - a.center.dx).abs() >= (b.center.dy - a.center.dy).abs();
  }
}

/// 透镜的底层（底色 + 侧栏竖条）：放在栏玻璃里面、格子下面。
class MuseLensBackdrop extends StatelessWidget {
  const MuseLensBackdrop({super.key, required this.child, this.lensKey});

  final Widget child;

  /// 透镜底层的 key（测试用）
  final Key? lensKey;

  @override
  Widget build(BuildContext context) {
    final g = context.dependOnInheritedWidgetOfExactType<_MuseLensScope>()?.state;
    if (g == null || g.widget.index < 0) return child;
    return Stack(
      children: [
        Positioned.fill(
          child: _LensLayer(key: lensKey, group: g, style: g.widget.style, glass: false, painter: null),
        ),
        child,
      ],
    );
  }
}

class _MuseLensScope extends InheritedWidget {
  const _MuseLensScope({required this.state, required super.child});

  final MuseGlassLensGroupState state;

  @override
  bool updateShouldNotify(_MuseLensScope old) => !identical(old.state, state);
}

/// 一格：透镜落在它上面；它的内容（图标）在透镜经过时被放大。
class MuseLensSlot extends SingleChildRenderObjectWidget {
  const MuseLensSlot({super.key, required this.index, this.magnify = true, this.locate = true, super.child});

  final int index;

  /// 透镜经过时放大内容（false = 只用来定位）
  final bool magnify;

  /// 透镜按这块的位置和大小落位（false = 只放大，例如侧栏一行里的图标）
  final bool locate;

  @override
  RenderMuseLensSlot createRenderObject(BuildContext context) {
    final g = context.dependOnInheritedWidgetOfExactType<_MuseLensScope>()?.state;
    return RenderMuseLensSlot(index, g, magnify, locate);
  }

  @override
  void updateRenderObject(BuildContext context, RenderMuseLensSlot r) {
    r.update(index, context.dependOnInheritedWidgetOfExactType<_MuseLensScope>()?.state, magnify, locate);
  }
}

class RenderMuseLensSlot extends RenderProxyBox {
  RenderMuseLensSlot(this._index, this._group, this._magnify, this._locate);

  int _index;
  MuseGlassLensGroupState? _group;
  bool _magnify;
  bool _locate;

  /// 测试用：上一帧画出的放大倍数。
  double debugScale = 1;

  void update(int index, MuseGlassLensGroupState? group, bool magnify, bool locate) {
    if (index == _index && identical(group, _group) && magnify == _magnify && locate == _locate) return;
    if (attached) _detachGroup();
    _index = index;
    _group = group;
    _magnify = magnify;
    _locate = locate;
    if (attached) _attachGroup();
    markNeedsPaint();
  }

  void _attachGroup() {
    if (_locate) _group?._register(_index, this);
    if (_magnify) _group?.motion.addListener(_moved);
  }

  void _detachGroup() {
    _group?._unregister(_index, this);
    _group?.motion.removeListener(_moved);
  }

  void _moved() => markNeedsPaint();

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _attachGroup();
  }

  @override
  void detach() {
    _detachGroup();
    super.detach();
  }

  /// 透镜离这一格多近（1 = 正中）× 移动有多快。
  double get _scale {
    final g = _group;
    if (g == null || !_magnify) return 1;
    final m = g.motion;
    final near = (1 - (m.position - _index).abs()).clamp(0.0, 1.0);
    return 1 + MuseGlassLens.magnify * near * m.speed;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final s = _scale;
    debugScale = s;
    if (s == 1 || child == null) {
      super.paint(context, offset);
      return;
    }
    final c = size.center(Offset.zero);
    final m = Matrix4.identity()
      ..translateByDouble(c.dx, c.dy, 0, 1)
      ..scaleByDouble(s, s, 1, 1)
      ..translateByDouble(-c.dx, -c.dy, 0, 1);
    context.pushTransform(needsCompositing, offset, m, super.paint);
  }
}

/// 透镜的一层：[glass] = false 画底（底色 + 侧栏竖条，在图标下面）；true 画玻璃（折射 + 高光边，在图标上面）。
class _LensLayer extends LeafRenderObjectWidget {
  const _LensLayer({super.key, required this.group, required this.style, required this.glass, required this.painter});

  final MuseGlassLensGroupState group;
  final MuseLensStyle style;
  final bool glass;
  final MuseGlassPainter? painter;

  @override
  RenderMuseLens createRenderObject(BuildContext context) => RenderMuseLens(group, style, glass, painter);

  @override
  void updateRenderObject(BuildContext context, RenderMuseLens r) => r.update(group, style, painter);
}

class RenderMuseLens extends RenderBox {
  RenderMuseLens(this._group, this._style, this.glass, this._painter);

  MuseGlassLensGroupState _group;
  MuseLensStyle _style;
  final bool glass;
  MuseGlassPainter? _painter;

  /// 测试用：透镜（玻璃层与底层）被画的次数（静止时不应增加）。1.31.0 起底层也计数（浮条底栏只有底层）
  @visibleForTesting
  static int debugPaintCount = 0;

  /// 测试用：上一次画出的透镜矩形（本层坐标）。
  Rect? lensRect;

  /// 测试用：透镜底色。
  Color get fill => _style.fill;

  void update(MuseGlassLensGroupState group, MuseLensStyle style, MuseGlassPainter? painter) {
    if (!identical(group, _group)) {
      if (attached) _group.motion.removeListener(markNeedsPaint);
      _group = group;
      if (attached) _group.motion.addListener(markNeedsPaint);
    }
    if (style != _style) {
      _style = style;
      markNeedsPaint();
    }
    final p = painter;
    final old = _painter;
    if (p != null && old != null) {
      if (old.mode != p.mode || !identical(old.program, p.program) || old.tokens != p.tokens || old.dark != p.dark || old.dpr != p.dpr) {
        old
          ..mode = p.mode
          ..program = p.program
          ..tokens = p.tokens
          ..dark = p.dark
          ..dpr = p.dpr;
        markNeedsPaint();
      }
      p.dispose();
    } else {
      _painter = p;
    }
  }

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  bool get alwaysNeedsCompositing => glass;

  @override
  bool hitTestSelf(Offset position) => false;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _group.motion.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _group.motion.removeListener(markNeedsPaint);
    super.detach();
  }

  final _clip = LayerHandle<ClipPathLayer>();
  final _backdrop = LayerHandle<BackdropFilterLayer>();

  @override
  void dispose() {
    _clip.layer = null;
    _backdrop.layer = null;
    _painter?.dispose();
    super.dispose();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!glass) debugPaintCount++;
    final r = _group.lensRect(this);
    lensRect = r;
    if (r == null || r.isEmpty) {
      _clip.layer = null;
      return;
    }
    final inlet = _style.inlet;
    if (!glass && inlet != null) {
      museInletPaint(context.canvas, offset & size, r.shift(offset), inlet);
      return;
    }
    final path = _style.shape.getOuterPath(r.shift(offset));
    if (!glass) {
      final canvas = context.canvas;
      canvas.drawPath(path, Paint()..color = _style.fill);
      final sunken = _style.sunken;
      if (sunken != null) MuseRelief.paintPressed(canvas, path, r.shift(offset), sunken);
      // 1.31.0：透镜形状带描边时画上（底栏选中块的 1 px 主题色细边）
      _style.shape.paint(canvas, r.shift(offset));
      final m = _style.marker;
      if (m != null && !_style.markerSize.isEmpty) {
        final ms = _style.markerSize;
        final bar = Rect.fromLTWH(r.left + offset.dx, r.center.dy + offset.dy - ms.height / 2, ms.width, ms.height);
        canvas.drawRRect(RRect.fromRectAndRadius(bar, Radius.circular(ms.width)), Paint()..color = m);
      }
      return;
    }
    debugPaintCount++;
    final p = _painter!;
    final speed = _group.motion.speed;
    final scale = MuseGlassLens.restRefraction + (1 - MuseGlassLens.restRefraction) * speed;
    final global = MatrixUtils.transformRect(getTransformTo(null), r);
    final radius = _radiusOf(_style.shape, r);
    final filter = p.filter(global, radius, refractScale: scale);
    if (filter == null) {
      // 静态毛玻璃（不支持着色器 / 精简 / 关闭 / 省电）：透镜只有一圈高光边
      _clip.layer = null;
      _backdrop.layer = null;
      p.paintBorder(context.canvas, path, r.shift(offset));
      return;
    }
    _clip.layer = context.pushClipPath(needsCompositing, Offset.zero, r.shift(offset), path, (ctx, off) {
      final layer = _backdrop.layer ?? BackdropFilterLayer();
      layer.filter = filter;
      _backdrop.layer = layer;
      ctx.pushLayer(layer, (c, o) => p.paintBorder(c.canvas, path.shift(o), r.shift(offset + o)), off);
    }, oldLayer: _clip.layer);
  }

  static double _radiusOf(ShapeBorder s, Rect r) {
    final BorderRadiusGeometry? br = s is RoundedSuperellipseBorder
        ? s.borderRadius
        : s is RoundedRectangleBorder
        ? s.borderRadius
        : s is StadiumBorder
        ? BorderRadius.circular(r.shortestSide / 2)
        : null;
    if (br is BorderRadius) return math.min(br.topLeft.x, r.shortestSide / 2);
    return 0;
  }
}

/// 栏上的字 / 图标墨底（见 [museGlassHaloShadows]）：给 [Icon] 加一圈同色影子。
Widget museHaloIcon(BuildContext context, IconData icon, Color color, {double? size}) =>
    Icon(icon, color: color, size: size, shadows: museGlassHaloShadows(Theme.of(context).colorScheme));

/// 1.22.0 第 2 段：开关按住时的拇指——透明玻璃（白色半透明，透出轨道）。
Color museGlassThumb(bool dark) => MusePalette.white.withValues(alpha: dark ? 0.34 : 0.62);

/// 1.22.0 第 2 段：滑块拇指。平时是实心圆；按住（Slider 的按下动画，一次性）时鼓到
/// [MuseGlassLens.thumbSwell] 倍、变成透明玻璃，加一圈上亮下暗的高光边；松开按同一动画收回。
class MuseGlassSliderThumb extends SliderComponentShape {
  const MuseGlassSliderThumb({required this.dark, this.radius = 10});

  final bool dark;
  final double radius;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => Size.fromRadius(radius * MuseGlassLens.thumbSwell);

  /// 按下进度 [t]（0..1）时的半径。
  double radiusAt(double t) => radius * (1 + (MuseGlassLens.thumbSwell - 1) * t);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final t = activationAnimation.value.clamp(0.0, 1.0);
    final enabled = enableAnimation.value > 0.5;
    final solid = (enabled ? sliderTheme.thumbColor : sliderTheme.disabledThumbColor) ?? MusePalette.white;
    final canvas = context.canvas;
    final r = radiusAt(enabled ? t : 0);
    final fill = Color.lerp(solid, museGlassThumb(dark), enabled ? t : 0)!;
    canvas.drawCircle(center, r, Paint()..color = fill);
    if (!enabled || t <= 0) return;
    final rect = Rect.fromCircle(center: center, radius: r);
    final hi = MusePalette.white.withValues(alpha: (dark ? 0.5 : 0.9) * t);
    final lo = MusePalette.white.withValues(alpha: (dark ? 0.12 : 0.3) * t);
    canvas.drawCircle(
      center,
      r - MuseGlassShape.border / 2,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = MuseGlassShape.border
        ..shader = ui.Gradient.linear(rect.topCenter, rect.bottomCenter, [hi, lo]),
    );
  }
}

/// 1.22.0 第 2 段：项目自己的锚定玻璃菜单（取代 PopupMenuButton / showMenu）。
/// - 菜单面是玻璃（[MuseGlassMenuPanel]），从触发它的按钮那里长出来、选完或再点按钮时收回去；
/// - 键盘：方向键移动、回车选中、Esc 关闭（MenuAnchor 自带）；读屏：每项是按钮，带文字；
/// - 返回键（Android）：菜单开着时先关菜单，不退出页面（PopScope）。
class MuseGlassMenuAnchor extends StatefulWidget {
  const MuseGlassMenuAnchor({super.key, required this.builder, required this.menuBuilder, this.minWidth = MuseSize.menuWidth});

  /// 触发按钮：[toggle] 打开 / 收回菜单
  final Widget Function(BuildContext context, VoidCallback toggle, bool open) builder;

  /// 菜单项；[close] 先收回再关（选中某项后调用）
  final List<Widget> Function(BuildContext context, Future<void> Function() close) menuBuilder;
  final double minWidth;

  @override
  State<MuseGlassMenuAnchor> createState() => MuseGlassMenuAnchorState();
}

class MuseGlassMenuAnchorState extends State<MuseGlassMenuAnchor> {
  final controller = MenuController();
  final _anchor = GlobalKey();
  final _grow = GlobalKey<MuseMenuGrowState>();
  bool _open = false;

  bool get isOpen => _open;

  /// 先收回（动画）再关。
  Future<void> close() async {
    if (!controller.isOpen) return;
    await _grow.currentState?.retract();
    if (mounted && controller.isOpen) controller.close();
  }

  void toggle() => controller.isOpen ? close() : controller.open();

  /// 在 [local]（本组件坐标）处打开（右键菜单）。
  void openAt(Offset local) => controller.open(position: local);

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_open,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && _open) close();
    },
    child: MenuAnchor(
      controller: controller,
      style: museGlassMenuStyle(minWidth: widget.minWidth),
      onOpen: () => setState(() => _open = true),
      onClose: () {
        if (mounted) setState(() => _open = false);
      },
      menuChildren: [
        Builder(
          builder: (ctx) => MuseGlassMenuPanel(anchorKey: _anchor, growKey: _grow, children: widget.menuBuilder(ctx, close)),
        ),
      ],
      builder: (ctx, c, _) => KeyedSubtree(key: _anchor, child: widget.builder(ctx, toggle, _open)),
    ),
  );
}

/// PopupMenuButton 的玻璃版：同样的 itemBuilder（PopupMenuItem / CheckedPopupMenuItem / PopupMenuDivider）、
/// onSelected、initialValue（打勾）、tooltip、icon、style。值为 null 的项只跑自己的 onTap。
class MusePopupMenuButton<T> extends StatelessWidget {
  const MusePopupMenuButton({
    super.key,
    required this.itemBuilder,
    this.onSelected,
    this.tooltip,
    this.icon,
    this.style,
    this.initialValue,
    this.enabled = true,
  });

  final PopupMenuItemBuilder<T> itemBuilder;
  final PopupMenuItemSelected<T>? onSelected;
  final String? tooltip;
  final Widget? icon;
  final ButtonStyle? style;
  final T? initialValue;
  final bool enabled;

  @override
  Widget build(BuildContext context) => MuseGlassMenuAnchor(
    builder: (ctx, toggle, open) => IconButton(
      tooltip: museZh(tooltip ?? MaterialLocalizations.of(ctx).showMenuTooltip),
      icon: icon ?? const Icon(Icons.more_vert_outlined),
      style: style,
      onPressed: enabled ? toggle : null,
    ),
    menuBuilder: (ctx, close) => museGlassMenuItems<T>(ctx, itemBuilder(ctx), close: close, onSelected: onSelected, initialValue: initialValue),
  );
}

/// 把 PopupMenuEntry 换成玻璃菜单里的项。
List<Widget> museGlassMenuItems<T>(
  BuildContext context,
  List<PopupMenuEntry<T>> entries, {
  required Future<void> Function() close,
  PopupMenuItemSelected<T>? onSelected,
  T? initialValue,
}) {
  final scheme = Theme.of(context).colorScheme;
  // 打开时焦点落在第一个可用项上：方向键、回车、Esc 立刻可用（触屏不显示焦点框）
  final first = entries.whereType<PopupMenuItem<T>>().where((e) => e.enabled).firstOrNull;
  return [
    for (final e in entries)
      if (e is PopupMenuItem<T>)
        MenuItemButton(
          key: e.key,
          autofocus: identical(e, first),
          closeOnActivate: false,
          onPressed: !e.enabled
              ? null
              : () async {
                  await close();
                  e.onTap?.call();
                  final v = e.value;
                  if (v != null) onSelected?.call(v);
                },
          // 1.30.0：项前线性图标；右侧当前值（筛选 / 排序）用淡色小字
          leadingIcon: e is MuseIconMenuItem<T> && e.icon != null ? Icon(e.icon) : null,
          trailingIcon: (e is CheckedPopupMenuItem<T> ? e.checked : (initialValue != null && e.value == initialValue))
              ? Icon(Icons.check_outlined, size: MuseIconSize.small, color: scheme.accentText)
              : (e is MuseIconMenuItem<T> && e.trailing != null
                    ? Padding(
                        padding: const EdgeInsetsDirectional.only(start: MuseSpace.s16),
                        child: Text(e.trailing!, key: ValueKey('muse_menu_value_${e.value}'), style: MuseTextLevel.footnote.style(context, color: museMenuValueColor(scheme))),
                      )
                    : null),
          child: e.child ?? const SizedBox.shrink(),
        )
      else if (e is PopupMenuDivider)
        // 1.30.0：分组细线，左右与菜单项文字对齐
        Padding(
          key: const ValueKey('muse_menu_divider'),
          padding: const EdgeInsets.symmetric(horizontal: MuseMenuLook.padX, vertical: MuseSpace.s4),
          child: Divider(height: MuseSize.hairline, thickness: MuseSize.hairline, color: scheme.outlineVariant),
        )
      else
        e,
  ];
}

/// 1.30.0：带图标、右侧淡色当前值的玻璃菜单项（筛选：全部 → 「筛选」+ 右侧「全部」）。
class MuseIconMenuItem<T> extends PopupMenuItem<T> {
  const MuseIconMenuItem({super.key, super.value, super.onTap, super.enabled, this.icon, this.trailing, required super.child});

  final IconData? icon;

  /// 右侧淡色显示的当前值
  final String? trailing;
}

/// 菜单项右侧当前值的颜色（次要文字色）。
Color museMenuValueColor(ColorScheme s) => s.onSurfaceVariant;

/// showMenu 的玻璃版：右键（电脑）在点击处打开玻璃菜单。包在要右键的内容外面。
class MuseContextMenu<T> extends StatefulWidget {
  const MuseContextMenu({super.key, required this.child, required this.itemBuilder, this.enabled = true});

  final Widget child;
  final PopupMenuItemBuilder<T> itemBuilder;
  final bool enabled;

  @override
  State<MuseContextMenu<T>> createState() => _MuseContextMenuState<T>();
}

class _MuseContextMenuState<T> extends State<MuseContextMenu<T>> {
  final _menu = GlobalKey<MuseGlassMenuAnchorState>();

  @override
  Widget build(BuildContext context) => MuseGlassMenuAnchor(
    key: _menu,
    builder: (ctx, toggle, open) => GestureDetector(
      onSecondaryTapUp: widget.enabled ? (d) => _menu.currentState?.openAt(d.localPosition) : null,
      child: widget.child,
    ),
    menuBuilder: (ctx, close) => museGlassMenuItems<T>(ctx, widget.itemBuilder(ctx), close: close),
  );
}

/// 1.34.0 Inlet 的选中块路径：[tab]（选中块在栏里的位置）从 [bar] 的 [MuseInletSpec.edge] 接进来，两道凹角。
Path museInletTabPath(Rect bar, Rect tab, MuseInletSpec spec) {
  final f = spec.fillet;
  final p = Path();
  if (spec.edge == MuseInletEdge.top) {
    final body = Rect.fromLTRB(tab.left, bar.top - 1, tab.right, tab.bottom);
    p.addRRect(RRect.fromRectAndCorners(body, bottomLeft: Radius.circular(spec.tabRadius), bottomRight: Radius.circular(spec.tabRadius)));
    for (final side in const [-1, 1]) {
      final x = side < 0 ? tab.left : tab.right;
      final box = Path()..addRect(Rect.fromLTWH(side < 0 ? x - f : x, bar.top - 1, f, f + 1));
      final hole = Path()..addOval(Rect.fromCircle(center: Offset(x + side * f, bar.top + f), radius: f));
      p.addPath(Path.combine(PathOperation.difference, box, hole), Offset.zero);
    }
  } else {
    final body = Rect.fromLTRB(tab.left, tab.top, bar.right + 1, tab.bottom);
    p.addRRect(RRect.fromRectAndCorners(body, topLeft: Radius.circular(spec.tabRadius), bottomLeft: Radius.circular(spec.tabRadius)));
    for (final up in const [true, false]) {
      final y = up ? tab.top : tab.bottom;
      final box = Path()..addRect(Rect.fromLTWH(bar.right - f, up ? y - f : y, f + 1, f));
      final hole = Path()..addOval(Rect.fromCircle(center: Offset(bar.right - f, up ? y - f : y + f), radius: f));
      p.addPath(Path.combine(PathOperation.difference, box, hole), Offset.zero);
    }
  }
  return p;
}

/// 1.34.0 减负：Inlet 的路径（布尔运算）按「栏 + 选中块位置 + 样式」缓存——静止重画、换主题外的重画不再做路径运算；
/// 弹簧移动中每个新位置算一次。只留最近几项。
class _InletPaths {
  _InletPaths(this.shape, this.tab);

  /// 底栏：缺口外的栏（高光带、细边）；侧栏为 null
  final Path? shape;

  /// 缺口里的选中块（底栏 = 与栏求交后的）
  final Path tab;
}

final _inletCache = <(Rect, Rect, MuseInletSpec), _InletPaths>{};
const _inletCacheMax = 8;

/// 测试用：Inlet 路径实际计算的次数（命中缓存不增加）。
@visibleForTesting
int debugInletPathBuilds = 0;

/// 测试用：清空 Inlet 路径缓存。
@visibleForTesting
void debugClearInletCache() => _inletCache.clear();

_InletPaths _inletPaths(Rect bar, Rect tab, MuseInletSpec spec) {
  final key = (bar, tab, spec);
  final hit = _inletCache.remove(key);
  if (hit != null) return _inletCache[key] = hit;
  debugInletPathBuilds++;
  final tabPath = museInletTabPath(bar, tab, spec);
  final _InletPaths v;
  if (spec.edge == MuseInletEdge.top) {
    final outer = Path()..addRRect(RRect.fromRectAndRadius(bar, Radius.circular(spec.barRadius)));
    v = _InletPaths(Path.combine(PathOperation.difference, outer, tabPath), Path.combine(PathOperation.intersect, outer, tabPath));
  } else {
    v = _InletPaths(null, tabPath);
  }
  if (_inletCache.length >= _inletCacheMax) _inletCache.remove(_inletCache.keys.first);
  return _inletCache[key] = v;
}

/// 1.34.0 画 Inlet：底栏画缺口外的高光带与亮细边、缺口里的页面色；侧栏只画选中块（栏底色在外面）。
void museInletPaint(Canvas canvas, Rect bar, Rect tab, MuseInletSpec spec) {
  final paths = _inletPaths(bar, tab, spec);
  final shape = paths.shape;
  if (shape != null) {
    final sheen = spec.sheen;
    if (sheen != null) {
      canvas.drawPath(
        shape,
        Paint()
          ..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.center, colors: [sheen, sheen.withValues(alpha: 0)]).createShader(bar),
      );
    }
    canvas.drawPath(paths.tab, Paint()..color = spec.tab);
    final line = spec.line;
    if (line != null) {
      canvas.drawPath(
        shape,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = line,
      );
    }
    return;
  }
  canvas.drawPath(paths.tab, Paint()..color = spec.tab);
}

/// 1.34.0 Inlet：第 [index] 格被选中块盖住了多少（0..1，弹簧经过时连续变化）。不在透镜组里时按 [selected]。
/// 用来让格子的字和图标跟着选中块变色（在深玻璃上是白、在页面色的缺口里是主题字色），而不是一点就跳。
class MuseLensTint extends StatelessWidget {
  const MuseLensTint({super.key, required this.index, required this.selected, required this.builder});

  final int index;
  final bool selected;
  final Widget Function(BuildContext context, double cover) builder;

  /// 位置 [position] 离第 [index] 格多近 → 盖住多少：差 0.35 格以内全盖、0.65 格以外不盖。
  static double coverAt(double position, int index) => ((MuseInlet.coverOut - (position - index).abs()) / (MuseInlet.coverOut - MuseInlet.coverIn)).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    final g = context.dependOnInheritedWidgetOfExactType<_MuseLensScope>()?.state;
    if (g == null || g.widget.index < 0) return builder(context, selected ? 1 : 0);
    return RepaintBoundary(
      child: AnimatedBuilder(animation: g.motion, builder: (context, _) => builder(context, coverAt(g.motion.position, index))),
    );
  }
}
