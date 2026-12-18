// 穿云 1.35.2 #8 - 玻璃菜单与展开动效（自 muse_glass.dart 拆出，行为不变）。
// Part of 穿云 (GPLv3).

part of 'muse_glass.dart';

/// 1.30.0：弹出菜单的外观令牌。
abstract final class MuseMenuLook {
  /// 菜单面不透明度（后面内容不可读）
  static const fillAlpha = 0.96;

  /// 每项左右内边距
  static const padX = 16.0;

  /// 每项最小行高
  static const rowHeight = 44.0;

  /// 菜单最小宽度
  static const minWidth = 200.0;
}

/// 菜单 / 弹层「从按钮里长出来、收回去」。
/// 1.23.0 N10：打开时从 [MuseGlassLens.menuFrom]（0.92）放大到 1 并淡入，用 [MuseSpring.snap]（约 200ms、不回弹）；
/// 缩放原点 = 菜单贴着触发按钮的那个角（向左下展开就从右上角长）。收回改快起：只淡出 100ms、略缩到
/// [MuseMenuGrow.closeScale]，从被打断时的样子接着收，不先跳回全开。精简档只淡入淡出（×0.6），关闭档直接显示。
/// 一次性动画，结束后不再要帧。
class MuseMenuGrow extends StatefulWidget {
  const MuseMenuGrow({super.key, required this.child, this.anchorKey});

  final Widget child;
  final GlobalKey? anchorKey;

  /// 精简档打开的淡入时长（×0.6 前）
  static const open = Duration(milliseconds: 200);

  /// 收回：只淡出，120ms 淡回（1.29.0 统一令牌，与 [MuseMotion.glassFade] 相同）
  static const close = MuseMotion.glassFade;

  /// 收回时缩到的比例
  static const closeScale = 0.97;

  @override
  State<MuseMenuGrow> createState() => MuseMenuGrowState();
}

class MuseMenuGrowState extends State<MuseMenuGrow> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: MuseMenuGrow.open, reverseDuration: MuseMenuGrow.close);
  MuseMotionLevel _level = MuseMotionLevel.standard;
  bool _started = false;

  /// 收回开始时的进度与缩放（null = 没在收回）
  double? _closeFromT;
  double _closeFromScale = 1;

  /// 测试用：当前进度（0 = 收起，1 = 完全打开）。
  double get progress => _c.value;

  /// 测试用：是否在收回。
  bool get closing => _closeFromT != null;

  double get _from => _level == MuseMotionLevel.standard ? MuseGlassLens.menuFrom : 1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _level = museMotionLevel(context);
    if (_started) return;
    _started = true;
    if (_level == MuseMotionLevel.off) {
      _c.value = 1;
    } else if (_level == MuseMotionLevel.standard) {
      _c.animateWith(SpringSimulation(MuseSpring.snap.description, 0, 1, 0, tolerance: MuseSpring.tolerance, snapToEnd: true));
    } else {
      _c.duration = museScaleDuration(_level, MuseMenuGrow.open);
      _c.forward();
    }
  }

  /// 收回去（关闭档立即完成）：从当前样子只淡出并略缩，快起。
  Future<void> retract() {
    if (!mounted || _level == MuseMotionLevel.off || _c.value == 0) return Future.value();
    final t = _c.value;
    _closeFromT = t;
    _closeFromScale = _from + (1 - _from) * t.clamp(0.0, 1.0);
    _c.stop();
    // 控制器按剩余距离折算：从 t 收回用时 = close × t
    _c.reverseDuration = museScaleDuration(_level, MuseMenuGrow.close);
    return _c.reverse(from: t).orCancel.catchError((Object _) {});
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  /// 本帧的缩放与透明度。
  (double, double) _frame() {
    final t = _c.value.clamp(0.0, 1.0);
    final from = _closeFromT;
    if (from == null || from <= 0) return (_from + (1 - _from) * t, t);
    // 收回：透明度按快起曲线从 from 降到 0；缩放从收回时的样子线性走到 closeScale
    final p = 1 - t / from;
    final fade = from * (1 - MuseMotion.curve.transform(p));
    final end = _level == MuseMotionLevel.standard ? MuseMenuGrow.closeScale : 1.0;
    return (_closeFromScale + (end - _closeFromScale) * p, fade);
  }

  @override
  Widget build(BuildContext context) => _MuseGrowPaint(
    animation: _c,
    frame: _frame,
    anchorKey: widget.anchorKey,
    child: widget.child,
  );
}

/// 1.23.0 N10：菜单 [bounds] 从哪个角长出来——触发点 [anchor] 在菜单中线的哪一侧，就取那一侧的边。
Offset museMenuGrowOrigin(Rect bounds, Offset anchor) => Offset(
  anchor.dx < bounds.center.dx ? bounds.left : bounds.right,
  anchor.dy < bounds.center.dy ? bounds.top : bounds.bottom,
);

class _MuseGrowPaint extends SingleChildRenderObjectWidget {
  const _MuseGrowPaint({required this.animation, required this.frame, required this.anchorKey, super.child});

  final Animation<double> animation;
  final (double, double) Function() frame;
  final GlobalKey? anchorKey;

  @override
  RenderMuseGrow createRenderObject(BuildContext context) => RenderMuseGrow(animation, frame, anchorKey);

  @override
  void updateRenderObject(BuildContext context, RenderMuseGrow r) => r.update(animation, frame, anchorKey);
}

class RenderMuseGrow extends RenderProxyBox {
  RenderMuseGrow(this._animation, this._frame, this._anchor);

  Animation<double> _animation;
  (double, double) Function() _frame;
  GlobalKey? _anchor;

  /// 测试用：上一帧缩放的原点（本组件坐标）与缩放、透明度。
  Offset? debugOrigin;
  double debugScale = 1;
  double debugOpacity = 1;

  void update(Animation<double> a, (double, double) Function() frame, GlobalKey? anchor) {
    if (!identical(a, _animation)) {
      if (attached) _animation.removeListener(markNeedsPaint);
      _animation = a;
      if (attached) _animation.addListener(markNeedsPaint);
    }
    _frame = frame;
    _anchor = anchor;
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _animation.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _animation.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  bool get alwaysNeedsCompositing => child != null;

  /// 1.23.0 N10：原点是菜单贴着按钮的那个角（按钮中心在菜单哪一侧，就取那一侧的边）。
  Offset _origin() {
    final bounds = Offset.zero & size;
    final box = _anchor?.currentContext?.findRenderObject();
    if (box is RenderBox && box.attached && box.hasSize) {
      final c = MatrixUtils.transformPoint(box.getTransformTo(this), box.size.center(Offset.zero));
      return museMenuGrowOrigin(bounds, c);
    }
    return bounds.topCenter;
  }

  final _opacity = LayerHandle<OpacityLayer>();
  final _transform = LayerHandle<TransformLayer>();

  @override
  void dispose() {
    _opacity.layer = null;
    _transform.layer = null;
    super.dispose();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final (s, t) = _frame();
    debugScale = s;
    debugOpacity = t;
    if (t <= 0) {
      _opacity.layer = null;
      _transform.layer = null;
      return;
    }
    final o = _origin();
    debugOrigin = o;
    final m = Matrix4.identity()
      ..translateByDouble(o.dx, o.dy, 0, 1)
      ..scaleByDouble(s, s, 1, 1)
      ..translateByDouble(-o.dx, -o.dy, 0, 1);
    _opacity.layer = context.pushOpacity(offset, (t * 255).round(), (ctx, off) {
      _transform.layer = ctx.pushTransform(needsCompositing, off, m, super.paint, oldLayer: _transform.layer);
    }, oldLayer: _opacity.layer);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) => _animation.value > 0 && super.hitTestChildren(result, position: position);
}
