// 穿云 1.40.0 全局去小字：FittedBox(scaleDown) 的「有底」版本。放不下时照样整体缩小，但缩到最小的字
// 实际渲染为 [museMinTextPx]（14）就不再缩；仍放不下时按缩后的宽度重新排子控件（文字换行，最后才省略），
// 不会把字缩成小字。测试 v1400_min_text_test / v1400_floor_fit_test。
// Part of 穿云 (GPLv3).

import 'dart:math' as math;

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/rendering.dart';
import 'package:hiddify/core/localization/zh_text.dart';

/// 全应用文字最小实际字号（逻辑像素）。
const museMinTextPx = 14.0;

/// 缩小下限：最小的字 [smallest]（逻辑字号，未乘系统字号）按 [scaler] 放大后缩到 14 为止。
/// [maxTextScale]：子控件自己把系统字号夹到的上限（如翻牌 MuseBoard.maxScale）。
double museFloorScale(TextScaler scaler, double smallest, {double? maxTextScale}) {
  final px = (maxTextScale == null ? scaler : scaler.clamp(maxScaleFactor: maxTextScale)).scale(smallest);
  if (px <= museMinTextPx) return 1;
  return museMinTextPx / px;
}

/// 系统字号很大（≥ 1.6，如 2.0）：一行里挤着名字和值的地方改成上下两行，不靠省略。
bool museLargeTextScale(BuildContext context) => MediaQuery.textScalerOf(context).scale(1) >= 1.6;

/// 像 `FittedBox(fit: BoxFit.scaleDown)`，但最多缩到 [smallest] 号字实际为 14。
class MuseFloorFit extends SingleChildRenderObjectWidget {
  const MuseFloorFit({super.key, required this.smallest, this.alignment = AlignmentDirectional.centerStart, this.maxTextScale, this.reflow = true, super.child});

  /// 子控件里最小的字号（逻辑字号）
  final double smallest;
  final AlignmentGeometry alignment;

  /// 子控件自己把系统字号夹到的上限（翻牌等）；null = 跟系统字号
  final double? maxTextScale;

  /// 缩到底仍放不下时：true = 按缩后的宽度重排（文字换行）；false = 固定宽度的子控件（翻牌格），裁掉放不下的部分
  final bool reflow;

  @override
  RenderObject createRenderObject(BuildContext context) => RenderMuseFloorFit(
    minScale: museFloorScale(MediaQuery.textScalerOf(context), smallest, maxTextScale: maxTextScale),
    alignment: alignment.resolve(Directionality.maybeOf(context) ?? TextDirection.ltr),
    reflow: reflow,
  );

  @override
  void updateRenderObject(BuildContext context, RenderMuseFloorFit renderObject) => renderObject
    ..minScale = museFloorScale(MediaQuery.textScalerOf(context), smallest, maxTextScale: maxTextScale)
    ..reflow = reflow
    ..alignment = alignment.resolve(Directionality.maybeOf(context) ?? TextDirection.ltr);
}

class RenderMuseFloorFit extends RenderProxyBox {
  RenderMuseFloorFit({required double minScale, required Alignment alignment, bool reflow = true}) : _minScale = minScale, _alignment = alignment, _reflow = reflow;

  bool _reflow;
  set reflow(bool v) {
    if (v == _reflow) return;
    _reflow = v;
    markNeedsLayout();
  }

  bool _clip = false;

  double _minScale;
  double get minScale => _minScale;
  set minScale(double v) {
    if (v == _minScale) return;
    _minScale = v;
    markNeedsLayout();
  }

  Alignment _alignment;
  set alignment(Alignment v) {
    if (v == _alignment) return;
    _alignment = v;
    markNeedsPaint();
  }

  double _scale = 1;

  /// 当前的缩放（测试用）
  double get scale => _scale;

  /// 缩到底仍放不下、裁掉了一部分（测试用：算截断）
  bool get clipped => _clip;

  Offset _offset = Offset.zero;

  @override
  void performLayout() {
    final c = child;
    if (c == null) {
      size = constraints.smallest;
      return;
    }
    final maxW = constraints.maxWidth;
    // 先按自然宽度排（高度不限，与 FittedBox 相同）
    c.layout(BoxConstraints(maxHeight: constraints.maxHeight.isFinite ? constraints.maxHeight / _minScale : double.infinity), parentUsesSize: true);
    var s = 1.0;
    if (maxW.isFinite && c.size.width > maxW) {
      s = math.max(maxW / c.size.width, _minScale);
      if (c.size.width * s > maxW + 0.01 && _reflow) {
        // 缩到底还放不下：按缩后的宽度重新排，让字换行
        c.layout(BoxConstraints(maxWidth: maxW / s, maxHeight: constraints.maxHeight.isFinite ? constraints.maxHeight / s : double.infinity), parentUsesSize: true);
      }
    }
    if (constraints.maxHeight.isFinite && c.size.height * s > constraints.maxHeight + 0.01) {
      s = math.max(math.min(s, constraints.maxHeight / c.size.height), _minScale);
    }
    _scale = s;
    size = constraints.constrain(c.size * s);
    final free = Offset(size.width - c.size.width * s, size.height - c.size.height * s);
    _clip = free.dx < -0.01 || free.dy < -0.01;
    _offset = _clip ? Offset(free.dx < 0 ? 0 : _alignment.alongOffset(free).dx, free.dy < 0 ? 0 : _alignment.alongOffset(free).dy) : _alignment.alongOffset(free);
  }

  @override
  double computeMinIntrinsicWidth(double height) => 0;

  @override
  double computeMaxIntrinsicWidth(double height) => child?.getMaxIntrinsicWidth(height) ?? 0;

  @override
  double computeMinIntrinsicHeight(double width) => child?.getMinIntrinsicHeight(width) ?? 0;

  @override
  double computeMaxIntrinsicHeight(double width) => child?.getMaxIntrinsicHeight(width) ?? 0;

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final c = child;
    if (c == null) return constraints.smallest;
    final natural = c.getDryLayout(const BoxConstraints());
    final s = constraints.maxWidth.isFinite && natural.width > constraints.maxWidth ? math.max(constraints.maxWidth / natural.width, _minScale) : 1.0;
    return constraints.constrain(natural * s);
  }

  Matrix4 get _transform => Matrix4.translationValues(_offset.dx, _offset.dy, 0)..scaleByDouble(_scale, _scale, 1, 1);

  @override
  void paint(PaintingContext context, Offset offset) {
    final c = child;
    if (c == null) return;
    void inner(PaintingContext ctx, Offset o) {
      if (_scale == 1 && _offset == Offset.zero) {
        ctx.paintChild(c, o);
        return;
      }
      ctx.pushTransform(needsCompositing, o, _transform, (ctx2, o2) => ctx2.paintChild(c, o2));
    }

    if (_clip) {
      context.pushClipRect(needsCompositing, offset, Offset.zero & size, inner);
    } else {
      inner(context, offset);
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final c = child;
    if (c == null) return false;
    return result.addWithPaintTransform(transform: _transform, position: position, hitTest: (r, p) => c.hitTest(r, position: p));
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) => transform.multiply(_transform);
}

/// 1.40.0：标题 + 后缀小字（如「订阅 4 个」）：一行放得下时同一行、按基线对齐（与原来相同）；放不下时后缀换到
/// 下一行，不再省略成「4…」。
class MuseTitleWithTail extends StatelessWidget {
  const MuseTitleWithTail({super.key, required this.title, required this.titleStyle, required this.tail, required this.tailStyle, this.tailKey, this.gap = 8});

  final String title;
  final TextStyle titleStyle;
  final String tail;
  final TextStyle tailStyle;
  final Key? tailKey;
  final double gap;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final scaler = MediaQuery.textScalerOf(context);
      final base = DefaultTextStyle.of(context).style;
      double w(String t, TextStyle s) {
        final tp = TextPainter(text: TextSpan(text: museZh(t), style: base.merge(s)), textDirection: TextDirection.ltr, textScaler: scaler, maxLines: 1)..layout();
        final r = tp.width;
        tp.dispose();
        return r;
      }

      final titleText = Text(title, maxLines: 1, softWrap: false, style: titleStyle);
      final tailText = Text(tail, key: tailKey, maxLines: 2, style: tailStyle);
      if (!c.maxWidth.isFinite || w(title, titleStyle) + gap + w(tail, tailStyle) <= c.maxWidth) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [titleText, SizedBox(width: gap), Flexible(child: tailText)],
        );
      }
      return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [titleText, tailText]);
    },
  );
}
