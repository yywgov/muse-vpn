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

part 'glass_dialogs.dart';
part 'glass_menu.dart';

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
