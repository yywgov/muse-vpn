// 穿云 1.23.0 N11 - 底部弹层：跟手拖、按速度关、往上拖递增阻尼、遮罩深浅跟着拖动进度走。
// 进场 sheet 弹簧（精简档只淡入、不回弹；关闭档直接出现），退场 200ms 快起曲线；拖动 1:1，松手速度
// 超过 400 dp/s 或拖过一半就关，否则带着手指速度弹回。遮罩不单独动画，透明度 = 进场进度 × (1 − 下拉进度)。
// 一次性动画，没有循环、常驻动画或后台唤醒。
// Part of 穿云 (GPLv3).

import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:hiddify/features/muse/glass/muse_glass.dart';
import 'package:hiddify/features/muse/widget/muse_motion.dart';
import 'package:hiddify/core/localization/zh_hant.dart' show museZh;

/// 1.23.0 N11：弹层手势的令牌。
abstract final class MuseSheetDrag {
  /// 松手时往下的速度超过它（dp/s）就关
  static const closeVelocity = 400.0;

  /// 往下拖过弹层高度的这一比例，慢慢松手也关
  static const closeFraction = 0.5;

  /// 往上拖的阻尼系数（越小越难拉）：显示位移 = (1 − 1 / (x·c / h + 1)) · h
  static const rubber = 0.55;

  /// 遮罩完全出现时的不透明度（和 modalScrim 一致）
  static const scrimAlpha = 0.32;

  /// 退场时长（精简 ×0.6）
  static const exit = Duration(milliseconds: 200);

  /// 往上拖 [x] 像素、弹层高 [h] 时实际上移多少（递增阻尼，永远小于 [h]）。
  static double rubberBand(double x, double h) {
    if (x <= 0 || h <= 0) return 0;
    return (1 - 1 / (x * rubber / h + 1)) * h;
  }

  /// 松手时是否关：速度够快，或者（不是往上甩）已经拖过一半。
  static bool shouldClose({required double offset, required double height, required double velocity}) {
    if (velocity > closeVelocity) return true;
    if (velocity < -closeVelocity) return false;
    return height > 0 && offset > height * closeFraction;
  }
}

/// 弹层路由。[scrollControlled] = false 时最高为屏高 9/16（与系统弹层相同）。
class MuseSheetRoute<T> extends PopupRoute<T> {
  MuseSheetRoute({
    required this.builder,
    required this.level,
    this.capturedThemes,
    this.scrollControlled = false,
    this.useSafeArea = false,
    this.dismissible = true,
    this.enableDrag = true,
    this.scrimColor,
    this.constraints,
    super.settings,
  });

  final WidgetBuilder builder;
  final MuseMotionLevel level;
  final CapturedThemes? capturedThemes;
  final bool scrollControlled;
  final bool useSafeArea;
  final bool dismissible;
  final bool enableDrag;

  /// 遮罩颜色（不透明度会按进度乘上去）；null = 主题的 scrim × 0.32
  final Color? scrimColor;
  final BoxConstraints? constraints;

  /// 进场弹簧（标准档 sheet；精简档不回弹；关闭档无动画）
  MuseSpring? get spring => museSpringFor(level, MuseSpring.sheet);

  late final Curve _enterCurve = spring == null ? Curves.linear : MuseSpringCurve(spring!.description);

  @override
  Duration get transitionDuration => switch (level) {
    MuseMotionLevel.off => Duration.zero,
    _ => (_enterCurve as MuseSpringCurve).settleDuration,
  };

  @override
  Duration get reverseTransitionDuration => museScaleDuration(level, MuseSheetDrag.exit);

  // 遮罩由页面自己按进度画；这里只留一个透明、可点关的屏障
  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => dismissible;

  @override
  String? get barrierLabel => '关闭';

  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) {
    final page = MuseSheetPage(route: this);
    return capturedThemes?.wrap(page) ?? page;
  }

  @override
  Widget buildTransitions(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation, Widget child) => child;
}

/// 打开一个 [MuseSheetRoute]（和 showModalBottomSheet 的常用参数相同）。
Future<T?> showMuseSheetRoute<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool scrollControlled = false,
  bool useSafeArea = false,
  bool useRootNavigator = false,
  bool dismissible = true,
  bool enableDrag = true,
  Color? scrimColor,
  BoxConstraints? constraints,
  RouteSettings? settings,
}) {
  final nav = Navigator.of(context, rootNavigator: useRootNavigator);
  return nav.push(
    MuseSheetRoute<T>(
      builder: builder,
      level: museMotionLevel(context),
      capturedThemes: InheritedTheme.capture(from: context, to: nav.context),
      scrollControlled: scrollControlled,
      useSafeArea: useSafeArea,
      dismissible: dismissible,
      enableDrag: enableDrag,
      scrimColor: scrimColor,
      constraints: constraints,
      settings: settings,
    ),
  );
}

/// 弹层页：遮罩 + 底部对齐的弹层，弹层整体跟手。
class MuseSheetPage extends StatefulWidget {
  const MuseSheetPage({super.key, required this.route});

  final MuseSheetRoute<dynamic> route;

  /// tests：正在拖或正在弹回的弹层数
  @visibleForTesting
  static int debugMoving = 0;

  @override
  State<MuseSheetPage> createState() => MuseSheetPageState();
}

class MuseSheetPageState extends State<MuseSheetPage> with SingleTickerProviderStateMixin {
  /// 拖动位移（像素，向下为正；向上为负，已过阻尼）
  late final AnimationController _drag = AnimationController.unbounded(vsync: this)..addStatusListener(_dragStatus);
  late final CurvedAnimation _enter = CurvedAnimation(
    parent: widget.route.animation!,
    curve: widget.route._enterCurve,
    reverseCurve: MuseMotion.curve.flipped,
  );
  final _sheetKey = GlobalKey();

  /// 手指累计的原始位移（向上为负，阻尼前）
  double _raw = 0;
  bool _dragging = false;
  bool _moving = false;

  /// 里面的 DraggableScrollableSheet 拉到最低吸附点以下时，遮罩跟着变淡（1 = 不影响）
  final _extent = ValueNotifier<double>(1);

  /// 1.23.0 N26：弹层正在跟手或弹回（给玻璃降级用）
  final moving = ValueNotifier<bool>(false);

  /// 快照里的弹层高度
  double get _height => (_sheetKey.currentContext?.findRenderObject() as RenderBox?)?.size.height ?? 0;

  /// 当前拖动位移（测试读）
  @visibleForTesting
  double get dragOffset => _drag.value;

  void _setMoving(bool v) {
    if (_moving == v) return;
    _moving = v;
    MuseSheetPage.debugMoving += v ? 1 : -1;
    moving.value = v;
  }

  void _dragStatus(AnimationStatus s) {
    if (!_dragging && !_drag.isAnimating) _setMoving(false);
  }

  bool get _canDrag => widget.route.enableDrag && widget.route.isCurrent && !widget.route.animation!.isAnimating;

  void _start(DragStartDetails d) {
    if (!_canDrag) return;
    _dragging = true;
    _drag.stop();
    final h = _height;
    // 从当前样子接着拖（弹回途中抓住也不跳）
    _raw = _drag.value >= 0 ? _drag.value : -_inverseRubber(-_drag.value, h);
    _setMoving(true);
  }

  static double _inverseRubber(double y, double h) {
    if (y <= 0 || h <= 0) return 0;
    final f = (y / h).clamp(0.0, 0.999);
    return (1 / (1 - f) - 1) * h / MuseSheetDrag.rubber;
  }

  void _update(DragUpdateDetails d) {
    if (!_dragging) return;
    _raw += d.primaryDelta ?? d.delta.dy;
    // 往下 1:1；往上递增阻尼
    _drag.value = _raw >= 0 ? _raw : -MuseSheetDrag.rubberBand(-_raw, _height);
  }

  void _end(DragEndDetails d) {
    if (!_dragging) return;
    _dragging = false;
    final v = d.primaryVelocity ?? d.velocity.pixelsPerSecond.dy;
    if (MuseSheetDrag.shouldClose(offset: _drag.value, height: _height, velocity: v)) {
      _setMoving(false);
      Navigator.of(context).maybePop().then((popped) {
        // 内容拦下了返回（例如有未保存的输入）：弹回原位
        if (!popped && mounted && widget.route.isCurrent) museSpringTo(_drag, 0, museSpringFor(museMotionLevel(context), MuseSpring.sheet));
      });
      return;
    }
    final spring = museSpringFor(museMotionLevel(context), MuseSpring.sheet);
    museSpringTo(_drag, 0, spring, velocity: _drag.value > 0 ? v : 0);
    if (!_drag.isAnimating) _setMoving(false);
  }

  void _cancel() {
    if (!_dragging) return;
    _dragging = false;
    museSpringTo(_drag, 0, museSpringFor(museMotionLevel(context), MuseSpring.sheet));
    if (!_drag.isAnimating) _setMoving(false);
  }

  @override
  void dispose() {
    _setMoving(false);
    _drag.dispose();
    _enter.dispose();
    moving.dispose();
    _extent.dispose();
    super.dispose();
  }

  /// 遮罩进度：进场进度 × (1 − 下拉进度)
  double get scrimProgress {
    final e = widget.route.animation!.value.clamp(0.0, 1.0);
    final h = _height;
    final pulled = h > 0 ? (_drag.value / h).clamp(0.0, 1.0) : 0.0;
    return e * (1 - pulled) * _extent.value;
  }

  @override
  Widget build(BuildContext context) {
    final route = widget.route;
    final theme = Theme.of(context);
    final scrim = route.scrimColor ?? theme.colorScheme.scrim.withValues(alpha: MuseSheetDrag.scrimAlpha);
    final fadeOnly = route.level == MuseMotionLevel.reduced;
    final constraints = route.constraints ?? theme.bottomSheetTheme.constraints ?? (theme.useMaterial3 ? const BoxConstraints(maxWidth: 640) : null);

    Widget sheet = Material(type: MaterialType.transparency, child: Builder(builder: route.builder));
    // 1.23.0 N26：拖动 / 弹回途中弹层的玻璃降成静态，停稳后恢复
    sheet = MuseGlassQuiet(moving: moving, child: sheet);
    sheet = KeyedSubtree(key: _sheetKey, child: sheet);
    sheet = Semantics(scopesRoute: true, namesRoute: true, explicitChildNodes: true, label: museZh('弹层'), child: sheet);
    if (route.enableDrag) {
      sheet = RawGestureDetector(
        gestures: {
          VerticalDragGestureRecognizer: GestureRecognizerFactoryWithHandlers<VerticalDragGestureRecognizer>(
            () => VerticalDragGestureRecognizer(debugOwner: this),
            (r) => r
              // 拖动中只跟第一根手指
              ..multitouchDragStrategy = MultitouchDragStrategy.latestPointer
              ..onStart = _start
              ..onUpdate = _update
              ..onEnd = _end
              ..onCancel = _cancel,
          ),
        },
        child: sheet,
      );
    }
    sheet = AnimatedBuilder(
      animation: Listenable.merge([_enter, _drag]),
      child: sheet,
      builder: (context, child) {
        final e = _enter.value;
        Widget out = Transform.translate(offset: Offset(0, _drag.value), child: child);
        if (fadeOnly) {
          out = Opacity(opacity: e.clamp(0.0, 1.0), child: out);
        } else {
          out = FractionalTranslation(translation: Offset(0, 1 - e), child: out);
        }
        return out;
      },
    );

    return LayoutBuilder(
      builder: (context, box) {
        final maxH = route.scrollControlled ? box.maxHeight : box.maxHeight * 9 / 16;
        Widget body = Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: constraints?.maxWidth ?? double.infinity, maxHeight: maxH),
            child: sheet,
          ),
        );
        body = route.useSafeArea ? SafeArea(bottom: false, child: body) : MediaQuery.removePadding(context: context, removeTop: true, child: body);
        return Stack(
          fit: StackFit.expand,
          children: [
            IgnorePointer(
              child: AnimatedBuilder(
                animation: Listenable.merge([route.animation, _drag, _extent]),
                builder: (context, _) => ColoredBox(
                  key: const ValueKey('muse_sheet_scrim'),
                  color: scrim.withValues(alpha: scrim.a * scrimProgress),
                ),
              ),
            ),
            NotificationListener<DraggableScrollableNotification>(
              onNotification: (n) {
                final floor = math.min(n.initialExtent, MuseMotion.sheetDetents.first);
                _extent.value = floor <= 0 ? 1 : (n.extent / floor).clamp(0.0, 1.0);
                return false;
              },
              child: body,
            ),
          ],
        );
      },
    );
  }
}
