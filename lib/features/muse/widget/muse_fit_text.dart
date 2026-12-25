// 穿云 1.37.0 排版：长名字（如「DediRock-LosAngeles-01」）不再硬截断成「DediRock-…」：先看一行放不放得下；放不下时缩小
// 一级字号再试一行；还放不下就在合适的位置（- _ | / 空格之后）换行，最多 [maxLines] 行；最后才用省略号。
// 只量文字，不做动画。测试 v1370_type_test。
// Part of 穿云 (GPLv3).

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/rendering.dart';
import 'package:hiddify/core/localization/zh_text.dart';

/// 在 - _ | / 后面加零宽空格，给长英文名字可以换行的位置（ICU 不在「-」与数字之间断行）。
String museBreakable(String s) => s.replaceAllMapped(RegExp(r'([\-_|/])(?=\S)'), (m) => '${m[1]}\u200B');

/// 1.40.0：[text]（可在 - _ | / 后断行）以 [style] 在 [width] 里 [lines] 行内放得下。
bool museFitsLines(BuildContext context, String text, TextStyle style, double width, {int lines = 2}) {
  final tp = TextPainter(
    text: TextSpan(text: museZh(museBreakable(text)), style: DefaultTextStyle.of(context).style.merge(style)),
    textDirection: Directionality.maybeOf(context) ?? TextDirection.ltr,
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: lines,
  )..layout(maxWidth: width < 1 ? 1 : width);
  final ok = !tp.didExceedMaxLines;
  tp.dispose();
  return ok;
}

/// 放下 [text] 用哪一档：0 = 原字号一行；1 = 小一级一行；2 = 小一级多行。
int museFitStep({required bool fitsBase, required bool fitsSmaller}) => fitsBase ? 0 : (fitsSmaller ? 1 : 2);

class MuseFitText extends StatelessWidget {
  const MuseFitText(this.text, {super.key, required this.style, required this.smaller, this.maxLines = 2, this.textKey, this.extraLineWhenLarge = false});

  final String text;
  final TextStyle style;

  /// 小一级的样式（字号、行高）
  final TextStyle smaller;

  /// 小一级时最多几行（1 = 只缩字号，不换行）
  final int maxLines;
  final Key? textKey;

  /// 系统字号 ≥ 1.3 倍时多给两行（行高随内容的地方用；固定高度的卡片不用）
  final bool extraLineWhenLarge;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final base = DefaultTextStyle.of(context).style;
    final dir = Directionality.maybeOf(context) ?? TextDirection.ltr;
    final shown = museZh(text);
    final lines = extraLineWhenLarge && maxLines > 1 && scaler.scale(10) >= 13 ? maxLines + 2 : maxLines;
    final broken = museBreakable(text);
    final glued = museBreakable(text.replaceAll(museSepDot, museSepDotGlued));
    TextPainter painter(double width, TextStyle s, {String? t, int n = 1}) =>
        TextPainter(text: TextSpan(text: t ?? shown, style: base.merge(s)), textDirection: dir, maxLines: n, textScaler: scaler)..layout(maxWidth: width);
    bool fits(double width, TextStyle s, {String? t, int n = 1}) {
      if (!width.isFinite) return true;
      final tp = painter(width, s, t: t, n: n);
      final over = tp.didExceedMaxLines;
      tp.dispose();
      return !over;
    }

    // 0 = 原字号一行；1 = 小一级一行；2 = 小一级换行；3 = 小一级换行、点后不断行（「美国 · DediRock-」留在第一行）
    int pick(double w) {
      final step = museFitStep(fitsBase: fits(w, style), fitsSmaller: fits(w, smaller));
      if (step < 2) return step;
      return glued != broken && fits(w, smaller, t: museZh(glued), n: lines) ? 3 : 2;
    }

    Widget of(int step) => switch (step) {
      0 => Text(text, key: textKey, maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
      1 => Text(text, key: textKey, maxLines: 1, overflow: TextOverflow.ellipsis, style: smaller),
      2 => Text(broken, key: textKey, maxLines: lines, overflow: TextOverflow.ellipsis, style: smaller),
      _ => Text(glued, key: textKey, maxLines: lines, overflow: TextOverflow.ellipsis, style: smaller),
    };

    return _MuseIntrinsicText(
      // 放在 IntrinsicHeight 里（节点网格里翻开详情的那一行）时，按宽度量出高度，不去跑 LayoutBuilder
      heightFor: (w) {
        final step = pick(w);
        final tp = step == 0 ? painter(w, style) : painter(w, smaller, t: museZh(step == 3 ? glued : step == 2 ? broken : text), n: step < 2 ? 1 : lines);
        final h = tp.height;
        tp.dispose();
        return h;
      },
      widthFor: () {
        final tp = painter(double.infinity, style);
        final w = tp.width;
        tp.dispose();
        return w;
      },
      child: LayoutBuilder(builder: (context, box) => of(pick(box.maxWidth))),
    );
  }
}

/// 给 LayoutBuilder 补上固有尺寸（由文字直接量出），可以放进 IntrinsicHeight / IntrinsicWidth。
class _MuseIntrinsicText extends SingleChildRenderObjectWidget {
  const _MuseIntrinsicText({required this.heightFor, required this.widthFor, super.child});

  final double Function(double width) heightFor;
  final double Function() widthFor;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderIntrinsicText(heightFor, widthFor);

  @override
  void updateRenderObject(BuildContext context, _RenderIntrinsicText renderObject) => renderObject
    ..heightFor = heightFor
    ..widthFor = widthFor;
}

class _RenderIntrinsicText extends RenderProxyBox {
  _RenderIntrinsicText(this.heightFor, this.widthFor);

  double Function(double width) heightFor;
  double Function() widthFor;

  @override
  double computeMinIntrinsicHeight(double width) => heightFor(width);

  @override
  double computeMaxIntrinsicHeight(double width) => heightFor(width);

  @override
  double computeMinIntrinsicWidth(double height) => 0;

  @override
  double computeMaxIntrinsicWidth(double height) => widthFor();
}
