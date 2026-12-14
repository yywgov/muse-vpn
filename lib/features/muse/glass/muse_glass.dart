// 穿云 1.22.0 Liquid Glass 方向 B 第 1 段 - 玻璃引擎：GlassSurface（真折射玻璃 / 静态毛玻璃）与弹窗玻璃。
//
// 折射：BackdropFilter 的 ImageFilter.compose(外 = 自定义着色器 shaders/muse_glass.frag，内 = 高斯模糊)。
//   ImageFilter.shader 只在 Impeller 上可用（Flutter 3.47：Android API 29+ 与 Windows 默认开）；运行时以
//   ui.ImageFilter.isShaderFilterSupported 为准。
// 降级（静态毛玻璃）：BackdropFilter 模糊 + 半透明着色底 + 1px 高光边。以下一律降级：不支持着色器滤镜的
//   后端（Skia）、着色器没加载成、动效「精简 / 关闭」、系统省电、系统「移除动画」、所在页面 / 弹层正在转场。
// 省电：只在 paint 里算一次位置，静止时不重绘；高光只跟按下 / 拖动这类单次事件，没有循环动画、计时器或后台唤醒。
// Part of 穿云 (GPLv3).

// ignore_for_file: avoid_setters_without_getters

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:hiddify/features/muse/widget/muse_sheet_route.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_color.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_glass.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_shape.dart';

/// 1px 高光边画在哪里：整圈（浮动的块）、只画上边（贴底的栏）、只画下边（顶部栏）。
enum MuseGlassEdge { all, top, bottom }

/// 玻璃实际用哪种画法。
enum MuseGlassMode {
  /// 着色器折射 + 色散 + 高光（再叠模糊与着色底）
  refract,

  /// 静态毛玻璃：模糊 + 着色底 + 1px 高光边
  frost,
}

/// 选画法：只有后端支持、着色器已加载、动效为「标准」、没开省电、没在转场时才折射。
MuseGlassMode museResolveGlassMode({
  required bool shaderSupported,
  required bool shaderReady,
  required MuseMotionLevel level,
  required bool powerSave,
  bool transitioning = false,
}) {
  if (!shaderSupported || !shaderReady) return MuseGlassMode.frost;
  if (level != MuseMotionLevel.standard || powerSave || transitioning) return MuseGlassMode.frost;
  return MuseGlassMode.refract;
}

/// 着色器的加载与平台能力。加载只发生一次（第一个玻璃出现时），完成后通知一次。
abstract final class MuseGlassEngine {
  static const asset = 'shaders/muse_glass.frag';

  /// 测试可覆盖：是否支持 ImageFilter.shader（null = 读引擎）。
  @visibleForTesting
  static bool? debugShaderSupported;

  static bool get shaderSupported => debugShaderSupported ?? ui.ImageFilter.isShaderFilterSupported;

  /// 加载好的着色器程序（null = 没有 / 还没好）。
  static final program = ValueNotifier<ui.FragmentProgram?>(null);
  static Future<void>? _loading;

  /// 第一次调用时异步加载；不支持的平台不加载。失败就一直用静态毛玻璃。
  static void ensureLoaded() {
    if (_loading != null || !shaderSupported) return;
    _loading = ui.FragmentProgram.fromAsset(asset).then((p) => program.value = p, onError: (Object _) {});
  }

  static bool _prewarmScheduled = false;

  /// 1.23.0 N26：应用启动后，等第一帧画完、主线程空闲时预先加载着色器并建一次着色器对象（不画），
  /// 第一块玻璃出现时不再卡那一下。只做一次，不加任何常驻工作。
  static void prewarm() {
    if (_prewarmScheduled || !shaderSupported) return;
    _prewarmScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      SchedulerBinding.instance.scheduleTask<void>(() {
        ensureLoaded();
        _loading?.then((_) => program.value?.fragmentShader().dispose());
      }, Priority.idle);
    });
  }

  /// 测试用：预热是否已安排
  @visibleForTesting
  static bool get debugPrewarmScheduled => _prewarmScheduled;

  @visibleForTesting
  static void debugReset() {
    _loading = null;
    _prewarmScheduled = false;
    program.value = null;
    debugShaderSupported = null;
  }
}

/// 应用层告诉玻璃：系统省电是否开着（Android；见 app.dart）。
class MuseGlassScope extends InheritedWidget {
  const MuseGlassScope({super.key, required this.powerSave, required super.child});

  final bool powerSave;

  static bool powerSaveOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<MuseGlassScope>()?.powerSave ?? false;

  @override
  bool updateShouldNotify(MuseGlassScope old) => old.powerSave != powerSave;
}

/// 1.23.0 N26：正在移动的玻璃（跟手拖的弹层、弹回途中）先降成静态毛玻璃，停稳后再恢复折射。
/// 由移动的那一块的宿主（[MuseSheetPage]）放在玻璃上方；[notifier] 只在开始 / 停下时各变一次。
class MuseGlassQuiet extends InheritedNotifier<ValueListenable<bool>> {
  const MuseGlassQuiet({super.key, required ValueListenable<bool> moving, required super.child}) : super(notifier: moving);

  static bool of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<MuseGlassQuiet>()?.notifier?.value ?? false;
}

/// 读当前环境下的画法（含所在路由是否正在转场）。
MuseGlassMode museGlassModeOf(BuildContext context, {bool transitioning = false}) => museResolveGlassMode(
  shaderSupported: MuseGlassEngine.shaderSupported,
  shaderReady: MuseGlassEngine.program.value != null,
  level: museMotionLevel(context),
  powerSave: MuseGlassScope.powerSaveOf(context),
  transitioning: transitioning,
);

/// 一块玻璃：背后的内容被模糊（并在边缘折射），上面是着色底、1px 高光边和 [child]。
/// [radius] 是着色器用的圆角；[shape] 是裁剪形状（默认按 [radius] 的超椭圆）。
class GlassSurface extends StatefulWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.radius = 0,
    this.shape,
    this.interactive = false,
    this.tint = true,
    this.edge = MuseGlassEdge.all,
    this.region = MuseGlassRegion.float,
  });

  final Widget child;
  final double radius;
  final ShapeBorder? shape;

  /// 按下 / 拖动时边缘跟着手指亮一下（只在折射模式）
  final bool interactive;

  /// 画着色底；false 时由子组件自己（例如 Material 的半透明底色）负责
  final bool tint;

  /// 高光边画在哪里
  final MuseGlassEdge edge;

  /// 1.22.0 第 2 段：着色底按区域定（栏 = 低着色底 + 字和图标的墨底，见 [MuseGlassRegion]）
  final MuseGlassRegion region;

  @override
  State<GlassSurface> createState() => _GlassSurfaceState();
}

class _GlassSurfaceState extends State<GlassSurface> {
  Animation<double>? _route;
  bool _transitioning = false;
  final _light = ValueNotifier<Offset?>(null);

  @override
  void initState() {
    super.initState();
    MuseGlassEngine.ensureLoaded();
    MuseGlassEngine.program.addListener(_changed);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final anim = ModalRoute.of(context)?.animation;
    if (!identical(anim, _route)) {
      _route?.removeStatusListener(_status);
      _route = anim;
      _route?.addStatusListener(_status);
      _transitioning = _isMoving(anim?.status);
    }
  }

  static bool _isMoving(AnimationStatus? s) => s == AnimationStatus.forward || s == AnimationStatus.reverse;

  // 只在转场开始 / 结束时各重建一次（不随每帧变化）
  void _status(AnimationStatus s) {
    final moving = _isMoving(s);
    if (moving != _transitioning && mounted) setState(() => _transitioning = moving);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _route?.removeStatusListener(_status);
    MuseGlassEngine.program.removeListener(_changed);
    _light.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // 1.23.0 N26：转场中、或这块玻璃正被拖着走时，降成静态毛玻璃
    final mode = museGlassModeOf(context, transitioning: _transitioning || MuseGlassQuiet.of(context));
    final float = widget.region == MuseGlassRegion.float;
    // 1.23.0 P23：浮层（菜单、底部弹层）用更透的浮层参数，着色底按本主题真实背景算到 4.5:1
    final tokens = float ? MuseGlassTokens.floatOf(scheme.brightness, MuseGlassFloat.menu) : MuseGlassTokens.of(scheme.brightness);
    final alpha = float ? museGlassFloatAlpha(scheme, MuseGlassFloat.menu) : museGlassBarTintAlpha(scheme);
    final tintColor = float ? museGlassFloatTint(scheme) : museGlassTint(scheme);
    final shape = widget.shape ?? museGlassShape(widget.radius);
    Widget out = _MuseGlassPaint(
      mode: mode,
      program: mode == MuseGlassMode.refract ? MuseGlassEngine.program.value : null,
      tokens: tokens,
      dark: scheme.brightness == Brightness.dark,
      dpr: MediaQuery.devicePixelRatioOf(context),
      radius: widget.radius,
      shape: shape,
      tint: widget.tint ? tintColor.withValues(alpha: alpha) : null,
      edge: widget.edge,
      light: _light,
      // 内容另一层：墨水、选中块、文字变化只重画内容，不重画玻璃
      child: RepaintBoundary(
        child: MuseSurfaceScope(level: MuseSurface.card, child: widget.child),
      ),
    );
    if (widget.interactive && mode == MuseGlassMode.refract) {
      out = Listener(
        onPointerDown: (e) => _light.value = e.localPosition,
        onPointerMove: (e) => _light.value = e.localPosition,
        onPointerUp: (_) => _light.value = null,
        onPointerCancel: (_) => _light.value = null,
        child: out,
      );
    }
    // 1.23.0 P13：浮层从内容上浮起来——浅色两层柔和投影 + 0.5px 发丝边，深色不加投影、1px 白 10% 描边
    if (float) {
      final dark = scheme.brightness == Brightness.dark;
      out = CustomPaint(
        key: const ValueKey('muse_float_elevation'),
        painter: MuseFloatShadowPainter(shape: shape, dark: dark),
        foregroundPainter: MuseFloatEdgePainter(shape: shape, dark: dark),
        child: out,
      );
    }
    // 玻璃自己一层：背后滚动、旁边重绘都不会让它重画
    return RepaintBoundary(child: out);
  }
}

/// 1.23.0 P13：浮层的投影（只画在形状外面，玻璃里不会被投影压暗）。深色不画。
void musePaintFloatShadow(Canvas canvas, Path outline, bool dark) {
  final shadows = MuseElevation.float(dark);
  if (shadows.isEmpty) return;
  final b = outline.getBounds();
  var reach = 0.0;
  for (final sh in shadows) {
    reach = math.max(reach, sh.blurRadius * 2 + sh.offset.distance + sh.spreadRadius);
  }
  final outside = Path.combine(PathOperation.difference, Path()..addRect(b.inflate(reach)), outline);
  canvas.save();
  canvas.clipPath(outside);
  for (final sh in shadows) {
    canvas.drawPath(outline.shift(sh.offset), sh.toPaint());
  }
  canvas.restore();
}

/// 1.23.0 P13：浮层的边（浅色发丝边、深色白 10% 描边），画在内容上面。
void musePaintFloatEdge(Canvas canvas, Path outline, bool dark) {
  final side = MuseElevation.floatSide(dark);
  canvas.drawPath(
    outline,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = side.width
      ..color = side.color,
  );
}

class MuseFloatShadowPainter extends CustomPainter {
  const MuseFloatShadowPainter({required this.shape, required this.dark});

  final ShapeBorder shape;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) => musePaintFloatShadow(canvas, shape.getOuterPath(Offset.zero & size), dark);

  @override
  bool shouldRepaint(MuseFloatShadowPainter old) => old.shape != shape || old.dark != dark;
}

class MuseFloatEdgePainter extends CustomPainter {
  const MuseFloatEdgePainter({required this.shape, required this.dark});

  final ShapeBorder shape;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final r = (Offset.zero & size).deflate(MuseElevation.floatSide(dark).width / 2);
    musePaintFloatEdge(canvas, shape.getOuterPath(r), dark);
  }

  @override
  bool shouldRepaint(MuseFloatEdgePainter old) => old.shape != shape || old.dark != dark;
}

/// 圆角 [radius] 的超椭圆（0 = 直角）。
ShapeBorder museGlassShape(double radius) => RoundedSuperellipseBorder(borderRadius: BorderRadius.all(Radius.circular(radius)));

class _MuseGlassPaint extends SingleChildRenderObjectWidget {
  const _MuseGlassPaint({
    required this.mode,
    required this.program,
    required this.tokens,
    required this.dark,
    required this.dpr,
    required this.radius,
    required this.shape,
    required this.tint,
    required this.edge,
    required this.light,
    super.child,
  });

  final MuseGlassMode mode;
  final ui.FragmentProgram? program;
  final MuseGlassTokens tokens;
  final bool dark;
  final double dpr;
  final double radius;
  final ShapeBorder shape;
  final Color? tint;
  final MuseGlassEdge edge;
  final ValueListenable<Offset?> light;

  @override
  RenderMuseGlass createRenderObject(BuildContext context) =>
      RenderMuseGlass(mode: mode, program: program, tokens: tokens, dark: dark, dpr: dpr, radius: radius, shape: shape, tint: tint, edge: edge, light: light);

  @override
  void updateRenderObject(BuildContext context, RenderMuseGlass r) => r
    ..mode = mode
    ..program = program
    ..tokens = tokens
    ..dark = dark
    ..dpr = dpr
    ..radius = radius
    ..shape = shape
    ..tint = tint
    ..edge = edge
    ..light = light;
}

/// 两种玻璃共用的滤镜与高光边。
class MuseGlassPainter {
  MuseGlassPainter({required this.mode, required ui.FragmentProgram? program, required this.tokens, required this.dark, required this.dpr})
    : _program = program;

  MuseGlassMode mode;
  MuseGlassTokens tokens;
  bool dark;
  double dpr;

  ui.FragmentProgram? _program;
  ui.FragmentShader? _shader;
  ui.FragmentProgram? get program => _program;
  set program(ui.FragmentProgram? v) {
    if (identical(v, _program)) return;
    _program = v;
    _shader?.dispose();
    _shader = null;
  }

  /// 这次实际用的画法（折射需要着色器已就绪）。
  MuseGlassMode get effective => mode == MuseGlassMode.refract && _program != null ? MuseGlassMode.refract : MuseGlassMode.frost;

  /// [global] 是玻璃在屏幕上的位置（逻辑像素），[light] 是事件高光的位置（玻璃内，null = 没有）。
  /// [refractScale] 乘折射强度（透镜静止时小、移动时大）。令牌不模糊（blurSigma = 0）时只折射；
  /// 不模糊又不折射时返回 null（不需要背景滤镜）。
  ui.ImageFilter? filter(Rect global, double radius, {Offset? light, double refractScale = 1}) {
    final noBlur = tokens.blurSigma <= 0;
    final blur = noBlur ? null : ui.ImageFilter.blur(sigmaX: tokens.blurSigma, sigmaY: tokens.blurSigma, tileMode: TileMode.clamp);
    final program = _program;
    if (effective != MuseGlassMode.refract || program == null) return blur;
    final s = _shader ??= program.fragmentShader();
    final d = dpr;
    var i = 2; // 0、1 是引擎填的输入大小
    void f(double v) => s.setFloat(i++, v);
    f(global.left * d);
    f(global.top * d);
    f(global.width * d);
    f(global.height * d);
    f(radius * d);
    f(tokens.edgeWidth * d);
    f(tokens.refraction * refractScale * d);
    f(tokens.dispersion);
    f(tokens.highlight);
    f((light?.dx ?? 0) * d);
    f((light?.dy ?? 0) * d);
    f(light == null ? 0 : tokens.pressHighlight);
    f(tokens.pressRadius * d);
    // 着色在 Dart 这边画（两种画法一致），着色器里不着色
    for (var k = 0; k < 4; k++) {
      f(0);
    }
    f(dark ? 1 : 0);
    final shader = ui.ImageFilter.shader(s);
    return blur == null ? shader : ui.ImageFilter.compose(outer: shader, inner: blur);
  }

  // 1px 高光边：上亮下暗的竖向渐变
  void paintBorder(Canvas canvas, Path outline, Rect r) {
    final hi = MusePalette.white.withValues(alpha: tokens.borderAlpha);
    final lo = MusePalette.white.withValues(alpha: tokens.borderLowAlpha);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      // 路径已裁剪：线宽取 2 倍，露在里面的正好 1px
      ..strokeWidth = MuseGlassShape.border * 2
      ..shader = ui.Gradient.linear(r.topCenter, r.bottomCenter, [hi, lo]);
    canvas.drawPath(outline, paint);
  }

  /// 贴边的栏只画一条 1px 线（[high] = 用亮的那档不透明度）。
  void paintLine(Canvas canvas, Offset a, Offset b, {bool high = false}) {
    final c = MusePalette.white.withValues(alpha: high ? tokens.borderAlpha : tokens.borderLowAlpha);
    canvas.drawRect(Rect.fromPoints(a, b.translate(0, MuseGlassShape.border)), Paint()..color = c);
  }

  void dispose() {
    _shader?.dispose();
    _shader = null;
  }
}

/// 玻璃的绘制：裁剪到形状 → BackdropFilter（模糊，或模糊 + 折射着色器）→ 着色底 → 高光边 → 子组件。
class RenderMuseGlass extends RenderProxyBox {
  RenderMuseGlass({
    required MuseGlassMode mode,
    required ui.FragmentProgram? program,
    required MuseGlassTokens tokens,
    required bool dark,
    required double dpr,
    required double radius,
    required ShapeBorder shape,
    required Color? tint,
    required ValueListenable<Offset?> light,
    MuseGlassEdge edge = MuseGlassEdge.all,
  }) : _p = MuseGlassPainter(mode: mode, program: program, tokens: tokens, dark: dark, dpr: dpr),
       _edge = edge,
       _radius = radius,
       _shape = shape,
       _tint = tint,
       _light = light;

  /// 测试用：玻璃被重画的次数（静止时不应增加）。
  @visibleForTesting
  static int debugPaintCount = 0;

  /// 测试用：上一次绘制实际用的画法。
  @visibleForTesting
  static MuseGlassMode? debugLastMode;

  final MuseGlassPainter _p;

  MuseGlassMode get mode => _p.mode;
  set mode(MuseGlassMode v) => _set(_p.mode != v, () => _p.mode = v);
  set program(ui.FragmentProgram? v) => _set(!identical(_p.program, v), () => _p.program = v);
  set tokens(MuseGlassTokens v) => _set(_p.tokens != v, () => _p.tokens = v);
  set dark(bool v) => _set(_p.dark != v, () => _p.dark = v);
  set dpr(double v) => _set(_p.dpr != v, () => _p.dpr = v);

  double _radius;
  set radius(double v) => _set(_radius != v, () => _radius = v);

  ShapeBorder _shape;
  set shape(ShapeBorder v) => _set(_shape != v, () => _shape = v);

  Color? _tint;
  set tint(Color? v) => _set(_tint != v, () => _tint = v);

  MuseGlassEdge _edge;
  set edge(MuseGlassEdge v) => _set(_edge != v, () => _edge = v);

  ValueListenable<Offset?> _light;
  set light(ValueListenable<Offset?> v) {
    if (identical(v, _light)) return;
    if (attached) {
      _light.removeListener(markNeedsPaint);
      v.addListener(markNeedsPaint);
    }
    _light = v;
  }

  void _set(bool changed, VoidCallback apply) {
    if (!changed) return;
    apply();
    markNeedsPaint();
  }

  final _clip = LayerHandle<ClipPathLayer>();
  final _backdrop = LayerHandle<BackdropFilterLayer>();

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _light.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _light.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void dispose() {
    _clip.layer = null;
    _backdrop.layer = null;
    _p.dispose();
    super.dispose();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (size.isEmpty) return;
    debugPaintCount++;
    debugLastMode = _p.effective;
    final bounds = Offset.zero & size;
    final path = _shape.getOuterPath(bounds);
    // 玻璃在屏幕上的位置：只在 paint 时算，静止不再算
    final global = MatrixUtils.transformRect(getTransformTo(null), bounds);
    _clip.layer = context.pushClipPath(needsCompositing, offset, bounds, path, (ctx, off) {
      final layer = _backdrop.layer ?? BackdropFilterLayer();
      layer.filter = _p.filter(global, _radius, light: _light.value)!;
      _backdrop.layer = layer;
      ctx.pushLayer(layer, (c, o) {
        final r = o & size;
        final tint = _tint;
        if (tint != null) c.canvas.drawRect(r, Paint()..color = tint);
        switch (_edge) {
          case MuseGlassEdge.all:
            _p.paintBorder(c.canvas, path.shift(o), r);
          case MuseGlassEdge.top:
            _p.paintLine(c.canvas, r.topLeft, r.topRight, high: true);
          case MuseGlassEdge.bottom:
            _p.paintLine(c.canvas, r.bottomLeft.translate(0, -MuseGlassShape.border), r.bottomRight.translate(0, -MuseGlassShape.border));
        }
        super.paint(c, o);
      }, off);
    }, oldLayer: _clip.layer);
  }
}

/// 弹窗玻璃：包在 showDialog 的内容外面。它找到弹窗自己的 Material（第一个 RenderPhysicalShape），
/// 在它背后按同样的形状画一层玻璃；弹窗的 Material 换成半透明着色底（见 [museGlassDialogTheme]）。
class MuseGlassDialogHost extends StatefulWidget {
  const MuseGlassDialogHost({super.key, required this.child});

  final Widget child;

  @override
  State<MuseGlassDialogHost> createState() => _MuseGlassDialogHostState();
}

class _MuseGlassDialogHostState extends State<MuseGlassDialogHost> {
  @override
  void initState() {
    super.initState();
    MuseGlassEngine.ensureLoaded();
    MuseGlassEngine.program.addListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    MuseGlassEngine.program.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final mode = museGlassModeOf(context);
    return _MuseGlassBehind(
      mode: mode,
      program: mode == MuseGlassMode.refract ? MuseGlassEngine.program.value : null,
      tokens: MuseGlassTokens.floatOf(scheme.brightness, MuseGlassFloat.alert),
      dark: scheme.brightness == Brightness.dark,
      dpr: MediaQuery.devicePixelRatioOf(context),
      child: Theme(data: museGlassDialogTheme(theme), child: widget.child),
    );
  }
}

/// 弹窗在玻璃上的主题：底色换成按对比度算好的半透明着色底（1.23.0 P23：警告弹窗一档，≥ 0.86），
/// 去掉 Material 自带阴影（P13 的浮层投影由 [RenderMuseGlassBehind] 画在形状外面），加浮层的边。
ThemeData museGlassDialogTheme(ThemeData t) {
  final s = t.colorScheme;
  final tint = museGlassFloatTint(s).withValues(alpha: museGlassFloatAlpha(s, MuseGlassFloat.alert));
  return t.copyWith(
    dialogTheme: t.dialogTheme.copyWith(
      backgroundColor: tint,
      elevation: 0,
      shadowColor: MusePalette.transparent,
      shape: MuseShape.of(MuseRadiusScale.xxl, side: MuseElevation.floatSide(s.brightness == Brightness.dark)),
    ),
  );
}

class _MuseGlassBehind extends SingleChildRenderObjectWidget {
  const _MuseGlassBehind({required this.mode, required this.program, required this.tokens, required this.dark, required this.dpr, super.child});

  final MuseGlassMode mode;
  final ui.FragmentProgram? program;
  final MuseGlassTokens tokens;
  final bool dark;
  final double dpr;

  @override
  RenderMuseGlassBehind createRenderObject(BuildContext context) =>
      RenderMuseGlassBehind(MuseGlassPainter(mode: mode, program: program, tokens: tokens, dark: dark, dpr: dpr));

  @override
  void updateRenderObject(BuildContext context, RenderMuseGlassBehind r) => r.update(mode, program, tokens, dark, dpr);
}

/// 先在子树里第一个 Material（RenderPhysicalShape）的位置画玻璃，再画子树。
class RenderMuseGlassBehind extends RenderProxyBox {
  RenderMuseGlassBehind(this._p);

  final MuseGlassPainter _p;

  void update(MuseGlassMode mode, ui.FragmentProgram? program, MuseGlassTokens tokens, bool dark, double dpr) {
    if (_p.mode == mode && identical(_p.program, program) && _p.tokens == tokens && _p.dark == dark && _p.dpr == dpr) return;
    _p
      ..mode = mode
      ..program = program
      ..tokens = tokens
      ..dark = dark
      ..dpr = dpr;
    markNeedsPaint();
  }

  /// 测试用：上一次找到的弹窗面（相对本组件）。
  @visibleForTesting
  Rect? debugSurface;

  @override
  bool get alwaysNeedsCompositing => true;

  static RenderPhysicalShape? _find(RenderObject root) {
    RenderPhysicalShape? hit;
    void visit(RenderObject o) {
      if (hit != null) return;
      if (o is RenderPhysicalShape) {
        hit = o;
        return;
      }
      o.visitChildren(visit);
    }

    root.visitChildren(visit);
    return hit;
  }

  final _clip = LayerHandle<ClipPathLayer>();
  final _backdrop = LayerHandle<BackdropFilterLayer>();

  @override
  void dispose() {
    _clip.layer = null;
    _backdrop.layer = null;
    _p.dispose();
    super.dispose();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final target = child == null ? null : _find(this);
    if (target != null && target.hasSize && !target.size.isEmpty) {
      final m = target.getTransformTo(this);
      final local = MatrixUtils.transformRect(m, Offset.zero & target.size);
      debugSurface = local;
      RenderMuseGlass.debugPaintCount++;
      RenderMuseGlass.debugLastMode = _p.effective;
      final outline = (target.clipper?.getClip(target.size) ?? (Path()..addRect(Offset.zero & target.size))).transform(m.storage);
      final global = MatrixUtils.transformRect(getTransformTo(null), local);
      // 1.23.0 P13：浅色弹窗的浮层投影（画在形状外面，玻璃之下）
      musePaintFloatShadow(context.canvas, outline.shift(offset), _p.dark);
      _clip.layer = context.pushClipPath(needsCompositing, offset, Offset.zero & size, outline, (ctx, off) {
        final layer = _backdrop.layer ?? BackdropFilterLayer();
        layer.filter = _p.filter(global, _cornerOf(target))!;
        _backdrop.layer = layer;
        ctx.pushLayer(layer, (c, o) => _p.paintBorder(c.canvas, outline.shift(o), local.shift(o)), off);
      }, oldLayer: _clip.layer);
    } else {
      _clip.layer = null;
    }
    super.paint(context, offset);
  }

  static double _cornerOf(RenderPhysicalShape t) {
    final c = t.clipper;
    if (c is ShapeBorderClipper) {
      final s = c.shape;
      final BorderRadiusGeometry? r = s is RoundedSuperellipseBorder
          ? s.borderRadius
          : s is RoundedRectangleBorder
          ? s.borderRadius
          : s is ContinuousRectangleBorder
          ? s.borderRadius
          : null;
      if (r is BorderRadius) return r.topLeft.x;
    }
    return 0;
  }
}

/// 1.22.0：showDialog 的玻璃版（参数相同）。弹窗面换成玻璃；不支持着色器的平台、精简 / 关闭档、省电时是
/// 静态毛玻璃。
Future<T?> showMuseDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  Color? barrierColor,
  String? barrierLabel,
  bool useSafeArea = true,
  bool useRootNavigator = true,
  RouteSettings? routeSettings,
  Offset? anchorPoint,
  TraversalEdgeBehavior? traversalEdgeBehavior,
  bool fullscreenDialog = false,
  bool? requestFocus,
  AnimationStyle? animationStyle,
}) => showDialog<T>(
  context: context,
  builder: (ctx) => MuseGlassDialogHost(child: Builder(builder: builder)),
  barrierDismissible: barrierDismissible,
  barrierColor: barrierColor,
  barrierLabel: barrierLabel,
  useSafeArea: useSafeArea,
  useRootNavigator: useRootNavigator,
  routeSettings: routeSettings,
  anchorPoint: anchorPoint,
  traversalEdgeBehavior: traversalEdgeBehavior,
  fullscreenDialog: fullscreenDialog,
  requestFocus: requestFocus,
  animationStyle: animationStyle,
);

/// 1.22.0：showModalBottomSheet 的玻璃版（常用参数相同）。弹层面是玻璃（上方两个圆角），拖动条画在玻璃里；
/// [backgroundColor] 只为兼容旧调用保留，玻璃的着色底按配色算（见 museGlassTintAlpha）。
Future<T?> showMuseBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool showDragHandle = false,
  bool isScrollControlled = false,
  bool useSafeArea = false,
  bool useRootNavigator = false,
  bool isDismissible = true,
  bool enableDrag = true,
  Color? backgroundColor,
  Color? barrierColor,
  BoxConstraints? constraints,
  AnimationStyle? sheetAnimationStyle,
  RouteSettings? routeSettings,
}) => showMuseSheetRoute<T>(
  // 1.23.0 N11：自己的弹层路由——跟手拖、按速度关、往上拖递增阻尼、遮罩跟着拖动进度
  context: context,
  builder: (ctx) => MuseGlassSheet(
    handle: showDragHandle,
    child: Builder(builder: builder),
  ),
  scrollControlled: isScrollControlled,
  useSafeArea: useSafeArea,
  useRootNavigator: useRootNavigator,
  dismissible: isDismissible,
  enableDrag: enableDrag,
  scrimColor: barrierColor,
  constraints: constraints,
  settings: routeSettings,
);

/// 底部弹层的玻璃面：上方两个圆角，可带拖动条。
class MuseGlassSheet extends StatelessWidget {
  const MuseGlassSheet({super.key, required this.child, this.handle = false});

  final Widget child;
  final bool handle;

  @override
  Widget build(BuildContext context) => GlassSurface(
    key: const ValueKey('muse_glass_sheet'),
    radius: MuseRadiusScale.xxl,
    shape: MuseShape.sheet,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (handle) const MuseSheetHandle(tall: true),
        Flexible(child: child),
      ],
    ),
  );
}

/// 弹层顶上的拖动条。[tall] = 与系统拖动条同样占 48 高（原来用 showDragHandle 的弹层，内容位置不变）。
class MuseSheetHandle extends StatelessWidget {
  const MuseSheetHandle({super.key, this.tall = false});

  final bool tall;

  @override
  Widget build(BuildContext context) {
    final bar = Container(
      width: MuseSize.sheetHandle,
      height: MuseSize.sheetHandleThickness,
      decoration: ShapeDecoration(color: Theme.of(context).colorScheme.outlineVariant, shape: MuseShape.full),
    );
    if (tall)
      return SizedBox(
        height: kMinInteractiveDimension,
        child: Center(child: bar),
      );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: MuseSpace.s8),
      child: bar,
    );
  }
}

/// 1.22.0：玻璃菜单的 MenuStyle——菜单自己的底透明、无阴影、无内边距（由 [MuseGlassMenuPanel] 画玻璃）。
MenuStyle museGlassMenuStyle({double minWidth = 0}) => MenuStyle(
  backgroundColor: const WidgetStatePropertyAll(MusePalette.transparent),
  surfaceTintColor: const WidgetStatePropertyAll(MusePalette.transparent),
  shadowColor: const WidgetStatePropertyAll(MusePalette.transparent),
  elevation: const WidgetStatePropertyAll(0),
  padding: const WidgetStatePropertyAll(EdgeInsets.zero),
  shape: WidgetStatePropertyAll(MuseShape.md),
  minimumSize: WidgetStatePropertyAll(Size(minWidth, 0)),
);

/// 1.22.0：菜单项放在一块玻璃里（圆角同菜单）。
/// 1.22.0 第 2 段：打开时从触发它的按钮（[anchorKey]）那里长出来，[growKey] 可让菜单先收回再关。
/// 1.30.0（用户反馈「太透、看不清、文字贴边」）：菜单面改为几乎不透明的实底（[MuseMenuLook.fillAlpha]，
/// 后面的内容只剩轻微模糊、不可读），深浅色都投影；每项左右内边距 16、行高 ≥ 44、图标 / 文字 / 右侧淡色当前值。
class MuseGlassMenuPanel extends StatelessWidget {
  const MuseGlassMenuPanel({super.key, required this.children, this.anchorKey, this.growKey});

  final List<Widget> children;

  /// 触发菜单的按钮（菜单从它的位置长出来；null = 从菜单顶边中间）
  final GlobalKey? anchorKey;
  final GlobalKey<MuseMenuGrowState>? growKey;

  /// 菜单面的实底色（本主题「块」面，[MuseMenuLook.fillAlpha] 不透明度）。
  static Color fillOf(ColorScheme s) => MuseSurface.block.color(s).withValues(alpha: MuseMenuLook.fillAlpha);

  /// 菜单项按钮样式：左右 16、行高 ≥ 44、图标与文字间距 12。
  static ButtonStyle itemStyle(ColorScheme s) => ButtonStyle(
    padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: MuseMenuLook.padX)),
    minimumSize: const WidgetStatePropertyAll(Size(0, MuseMenuLook.rowHeight)),
    visualDensity: VisualDensity.standard,
    iconSize: const WidgetStatePropertyAll(MuseIconSize.small),
    iconColor: WidgetStateProperty.resolveWith((st) => st.contains(WidgetState.disabled) ? s.onSurface.withValues(alpha: 0.38) : s.onSurfaceVariant),
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final shape = MuseShape.md;
    return MuseMenuGrow(
      key: growKey,
      anchorKey: anchorKey,
      child: DecoratedBox(
        key: const ValueKey('muse_menu_shadow'),
        decoration: ShapeDecoration(shape: shape, shadows: MuseElevation.menu(dark)),
        child: GlassSurface(
          key: const ValueKey('muse_glass_menu'),
          radius: MuseRadiusScale.md,
          shape: shape,
          interactive: true,
          tint: false,
          child: DecoratedBox(
            key: const ValueKey('muse_menu_fill'),
            // 1.31.0 细边仪表：菜单面加 1 px 细边（浅 10% / 深 13% 正文色），和卡片、浮条同一套边
            decoration: ShapeDecoration(
              color: fillOf(scheme),
              shape: MuseShape.of(MuseRadiusScale.md, side: BorderSide(color: MuseDSBorder.hairline(scheme, fillOf(scheme)))),
            ),
            child: MenuButtonTheme(
              data: MenuButtonThemeData(style: itemStyle(scheme)),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: MuseSpace.s4),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: MuseMenuLook.minWidth),
                  child: IntrinsicWidth(
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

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
