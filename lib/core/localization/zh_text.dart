// 穿云 1.35.2 第二批 #7：lib 里的 Text 都是这个类（各文件 `import 'package:flutter/material.dart' hide Text;`
// 再引入本文件），它就是 Flutter 的 Text（子类，is Text / find.text 照旧），只在繁体时 build 前把
// 文字、Text.rich 的每段 TextSpan、semanticsLabel 转成繁体；简体时与 Flutter 的 Text 完全一样。
// v1352_zh_hant_test 守住：lib 里用到 Text 的文件都隐藏了 Flutter 的 Text。

import 'package:flutter/widgets.dart' as w;
import 'package:flutter/widgets.dart' show BuildContext, InlineSpan, TextSpan, Widget;
import 'package:hiddify/core/localization/zh_hant.dart';

export 'package:hiddify/core/localization/zh_hant.dart' show MuseZh, museZh, museZhOrNull;

class Text extends w.Text {
  const Text(
    super.data, {
    super.key,
    super.style,
    super.strutStyle,
    super.textAlign,
    super.textDirection,
    super.locale,
    super.softWrap,
    super.overflow,
    super.textScaler,
    super.maxLines,
    super.semanticsLabel,
    super.semanticsIdentifier,
    super.textWidthBasis,
    super.textHeightBehavior,
    super.selectionColor,
  });

  const Text.rich(
    super.textSpan, {
    super.key,
    super.style,
    super.strutStyle,
    super.textAlign,
    super.textDirection,
    super.locale,
    super.softWrap,
    super.overflow,
    super.textScaler,
    super.maxLines,
    super.semanticsLabel,
    super.semanticsIdentifier,
    super.textWidthBasis,
    super.textHeightBehavior,
    super.selectionColor,
  }) : super.rich();

  @override
  Widget build(BuildContext context) {
    // 1.37.0：排版——「美国 · DediRock」这类分隔点两边的整宽空格换成半宽，点前不断行（museTypesetSpan）
    final d = data == null ? null : (MuseZh.hant ? MuseZh.toHant(data!) : data!);
    if (d != null && (d.contains(museSepDot) || d.contains(museSepDotGlued))) {
      final base = w.DefaultTextStyle.of(context).style.merge(style).fontSize ?? 14;
      return w.Text.rich(
        museTypesetSpan(d, base),
        style: style,
        strutStyle: strutStyle,
        textAlign: textAlign,
        textDirection: textDirection,
        locale: locale,
        softWrap: softWrap,
        overflow: overflow,
        textScaler: textScaler,
        maxLines: maxLines,
        semanticsLabel: MuseZh.hant ? (museZhOrNull(semanticsLabel) ?? d) : (semanticsLabel ?? d),
        semanticsIdentifier: semanticsIdentifier,
        textWidthBasis: textWidthBasis,
        textHeightBehavior: textHeightBehavior,
        selectionColor: selectionColor,
      ).build(context);
    }
    if (!MuseZh.hant) return super.build(context);
    final w.Text hant = data != null
        ? w.Text(
            MuseZh.toHant(data!),
            style: style,
            strutStyle: strutStyle,
            textAlign: textAlign,
            textDirection: textDirection,
            locale: locale,
            softWrap: softWrap,
            overflow: overflow,
            textScaler: textScaler,
            maxLines: maxLines,
            semanticsLabel: museZhOrNull(semanticsLabel),
            semanticsIdentifier: semanticsIdentifier,
            textWidthBasis: textWidthBasis,
            textHeightBehavior: textHeightBehavior,
            selectionColor: selectionColor,
          )
        : w.Text.rich(
            museZhSpan(textSpan!),
            style: style,
            strutStyle: strutStyle,
            textAlign: textAlign,
            textDirection: textDirection,
            locale: locale,
            softWrap: softWrap,
            overflow: overflow,
            textScaler: textScaler,
            maxLines: maxLines,
            semanticsLabel: museZhOrNull(semanticsLabel),
            semanticsIdentifier: semanticsIdentifier,
            textWidthBasis: textWidthBasis,
            textHeightBehavior: textHeightBehavior,
            selectionColor: selectionColor,
          );
    // 同一个 context 里直接用 Flutter Text 的 build（只读 DefaultTextStyle / MediaQuery / 选择区），不多一层元素。
    return hant.build(context);
  }
}

/// 把一棵 InlineSpan 里的文字转成繁体（WidgetSpan 原样，其子控件自己转）。
InlineSpan museZhSpan(InlineSpan span) {
  if (!MuseZh.hant || span is! TextSpan) return span;
  return TextSpan(
    text: span.text == null ? null : MuseZh.toHant(span.text!),
    children: span.children?.map(museZhSpan).toList(),
    style: span.style,
    recognizer: span.recognizer,
    mouseCursor: span.mouseCursor,
    onEnter: span.onEnter,
    onExit: span.onExit,
    semanticsLabel: museZhOrNull(span.semanticsLabel),
    semanticsIdentifier: span.semanticsIdentifier,
    locale: span.locale,
    spellOut: span.spellOut,
  );
}

/// 1.37.0 排版：分隔点「 · 」（两边各一个整宽空格）。
const museSepDot = ' · ';

/// 1.37.0 排版：点后也不断行的分隔点（[MuseFitText] 换行时用：「美国 · DediRock-」整体留在第一行，
/// 不在点后先断掉一行）。显示与 [museSepDot] 相同。
const museSepDotGlued = ' ·\u00A0';

/// 点本身用拉丁字体（MuseSans = Inter，0.29 字宽）：思源黑体简繁两套里「·」都是整字宽，再加两边空格显得很空。
const _dotStyle = w.TextStyle(fontFamily: 'MuseSans');

final _sepRe = RegExp(' \u00B7([ \u00A0])');

/// 中英文、数字混排时「美国 · DediRock」的分隔点两边太空：两边的空格改成半个字宽（打包字体里没有窄空格字形，
/// 用缩小字号的空格代替），点前用不断行空格（U+00A0），点不会出现在行首；点后的空格可以换行（[museSepDotGlued] 时不换）。
TextSpan museTypesetSpan(String s, double fontSize) {
  final half = w.TextStyle(fontSize: fontSize * 0.5);
  final children = <InlineSpan>[];
  var at = 0;
  for (final m in _sepRe.allMatches(s)) {
    if (m.start > at) children.add(TextSpan(text: s.substring(at, m.start)));
    children.addAll([TextSpan(text: '\u00A0', style: half), const TextSpan(text: '·', style: _dotStyle), TextSpan(text: m[1], style: half)]);
    at = m.end;
  }
  if (at < s.length) children.add(TextSpan(text: s.substring(at)));
  return TextSpan(children: children);
}
