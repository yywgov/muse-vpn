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
