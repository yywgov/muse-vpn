// 穿云 1.40.0：全局去小字（用户 12-26「全局去小字」）的扫描工具（v1400_min_text_test 用）。
// 实际渲染字号 = 段落的字号 × 段落自己的 textScaler（系统字号 1.0 时）× 祖先变换的缩放（FittedBox / Transform）。
// 图标字体（MaterialIcons / CupertinoIcons）和只有表情的字不算文字。
// Part of 穿云 (GPLv3).

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/widget/muse_floor_fit.dart';

/// 全应用文字最小字号（逻辑像素，系统字号 1.0 时）。
const museMinText = 14.0;

final _visible = RegExp(r'[\u3400-\u9fff\uff00-\uffefA-Za-z0-9%°]');

bool _iconFont(String? f) => f != null && (f.contains('MaterialIcons') || f.contains('CupertinoIcons'));

/// 变换矩阵在 x / y 方向的缩放（取较小的一个）。
double _scaleOf(Matrix4 m) {
  final sx = math.sqrt(m.entry(0, 0) * m.entry(0, 0) + m.entry(1, 0) * m.entry(1, 0));
  final sy = math.sqrt(m.entry(0, 1) * m.entry(0, 1) + m.entry(1, 1) * m.entry(1, 1));
  return math.min(sx, sy);
}

/// 屏幕上（可选：包括屏外已建出的）实际字号小于 [min] 的字：「字号 「文字」 ‹所在控件›」。
/// [textScale] = 测试设的系统字号，用来把实际字号折回到 1.0 时的值。
List<String> museSmallText(WidgetTester t, {double min = museMinText, double textScale = 1.0, bool onScreenOnly = true}) {
  final bad = <String>{};
  final dpr = t.view.devicePixelRatio;
  final screen = Offset.zero & t.view.physicalSize / dpr;
  for (final e in find.byType(RichText, skipOffstage: false).evaluate()) {
    final ro = e.renderObject;
    if (ro is! RenderParagraph || !ro.attached || !ro.hasSize) continue;
    final m = ro.getTransformTo(null);
    final r = MatrixUtils.transformRect(m, Offset.zero & ro.size);
    if (onScreenOnly && !r.overlaps(screen)) continue;
    if (r.width < 0.5 || r.height < 0.5) continue; // 收起 / 缩成 0 的（动画起点、隐藏）不算
    final scale = _scaleOf(m) / (dpr == 0 ? 1 : 1); // getTransformTo(null) 已是逻辑像素
    String owner() {
      var name = '?';
      e.visitAncestorElements((a) {
        final n = a.widget.runtimeType.toString();
        if (n.startsWith('Muse') || n.startsWith('_') || n.endsWith('Page') || n.endsWith('Dialog') || n.endsWith('Sheet')) {
          name = n;
          return false;
        }
        return true;
      });
      return name;
    }

    void walk(InlineSpan span, double? size, String? family) {
      final s = span.style?.fontSize ?? size;
      final f = span.style?.fontFamily ?? family;
      if (span is TextSpan) {
        final text = span.text ?? '';
        if (text.trim().isNotEmpty && !_iconFont(f) && _visible.hasMatch(text)) {
          final px = (s ?? 14) ;
          final actual = ro.textScaler.scale(px) / textScale * scale;
          if (actual < min - 0.01) bad.add('${actual.toStringAsFixed(1)} 「$text」 ‹${owner()}›');
        }
        for (final c in span.children ?? const <InlineSpan>[]) {
          walk(c, s, f);
        }
      }
    }

    walk(ro.text, null, null);
  }
  return bad.toList();
}

/// 「有底缩小」缩到底仍放不下、被裁掉的地方（算截断）。
List<String> museFloorClipped(WidgetTester t) {
  final out = <String>[];
  for (final e in find.byType(MuseFloorFit, skipOffstage: false).evaluate()) {
    final ro = e.renderObject;
    if (ro is RenderMuseFloorFit && ro.attached && ro.clipped) {
      final texts = <String>[];
      void visit(Element x) {
        if (x.widget is RichText) texts.add((x.widget as RichText).text.toPlainText());
        x.visitChildren(visit);
      }
      e.visitChildren(visit);
      final text = texts.join(' ');
      out.add('缩到 14 仍放不下被裁：「$text」（宽 ${ro.size.width.toStringAsFixed(0)}，需 ${(ro.child!.size.width * ro.scale).toStringAsFixed(0)}）');
    }
  }
  return out;
}
