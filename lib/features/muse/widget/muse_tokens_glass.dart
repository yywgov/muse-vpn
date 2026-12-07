// 穿云 1.22.0 Liquid Glass 方向 B 第 1 段 - 玻璃令牌：模糊、折射、边缘、色散、高光、着色，深浅色各一套。
// 着色底的不透明度按配色算：玻璃上的字和图标在最坏的背景（纯黑 / 纯白）下也 ≥ 4.5:1。
// 参数参考公开的液态玻璃做法（rim 折射、背景模糊、边缘高光），数值为穿云自定。
// Part of 穿云 (GPLv3).

import 'package:flutter/material.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_color.dart';

/// 玻璃的一套参数（逻辑像素；绘制时乘设备像素比）。
@immutable
class MuseGlassTokens {
  const MuseGlassTokens({
    required this.blurSigma,
    required this.refraction,
    required this.edgeWidth,
    required this.dispersion,
    required this.highlight,
    required this.tintAlpha,
    required this.borderAlpha,
    required this.borderLowAlpha,
    required this.pressHighlight,
    required this.pressRadius,
  });

  /// 背景模糊（高斯 sigma）
  final double blurSigma;

  /// 折射强度：最外一圈向内取样的距离
  final double refraction;

  /// 折射边缘宽度：从边往里多宽的一圈会弯
  final double edgeWidth;

  /// 色散（红蓝分离）0..1
  final double dispersion;

  /// 静态边缘高光 0..1（只在折射模式里由着色器画）
  final double highlight;

  /// 着色底的最小不透明度（实际值按配色再抬高，见 [museGlassTintAlpha]）
  final double tintAlpha;

  /// 1px 高光边：顶部 / 底部的白色不透明度
  final double borderAlpha;
  final double borderLowAlpha;

  /// 按下 / 拖动时的事件高光强度与半径
  final double pressHighlight;
  final double pressRadius;

  static const light = MuseGlassTokens(
    blurSigma: 14,
    refraction: 12,
    edgeWidth: 16,
    dispersion: 0.5,
    highlight: 0.6,
    tintAlpha: 0.62,
    borderAlpha: 0.7,
    borderLowAlpha: 0.22,
    pressHighlight: 0.8,
    pressRadius: 36,
  );

  static const dark = MuseGlassTokens(
    blurSigma: 16,
    refraction: 12,
    edgeWidth: 16,
    dispersion: 0.4,
    highlight: 0.45,
    tintAlpha: 0.66,
    borderAlpha: 0.2,
    borderLowAlpha: 0.06,
    pressHighlight: 0.6,
    pressRadius: 36,
  );

  static MuseGlassTokens of(Brightness b) => b == Brightness.dark ? dark : light;
}

/// 玻璃面的圆角与形状令牌。
abstract final class MuseGlassShape {
  /// 底栏、菜单、侧栏里的选中块沿用现有圆角；顶部栏是直角
  static const bar = 0.0;

  /// 着色底向下取整的步长（不透明度每次加 2%）
  static const tintStep = 0.02;

  /// 字和图标在玻璃上的最低对比度
  static const minContrast = 4.5;

  /// 最坏情况的背景：纯黑与纯白
  static const worstBacks = [Color(0xFF000000), Color(0xFFFFFFFF)];

  /// 静态毛玻璃的 1px 高光边宽度
  static const border = 1.0;
}

/// 玻璃的着色底颜色（不含不透明度）：与卡片同一层。
Color museGlassTint(ColorScheme s) => MuseSurface.card.color(s);

/// 玻璃上会出现的字 / 图标颜色。
List<Color> museGlassInk(ColorScheme s) => [s.onSurface, s.onSurfaceVariant, s.accentText];

/// 着色底的不透明度：从令牌值起，按 2% 往上加，直到 [ink] 里每种颜色在纯黑和纯白背景上
/// 叠这层着色后都 ≥ [MuseGlassShape.minContrast]；最多到 1（不透明）。结果按配色缓存。
double museGlassTintAlpha(ColorScheme s, {MuseGlassTokens? tokens, List<Color>? ink}) {
  final t = tokens ?? MuseGlassTokens.of(s.brightness);
  final tint = museGlassTint(s);
  final colors = ink ?? museGlassInk(s);
  final key = Object.hash(tint, t.tintAlpha, Object.hashAll(colors));
  final hit = _alphaCache[key];
  if (hit != null) return hit;
  var a = t.tintAlpha;
  while (a < 1 && !museGlassReadable(tint, a, colors)) {
    a = (a + MuseGlassShape.tintStep).clamp(0.0, 1.0);
  }
  if (_alphaCache.length > 64) _alphaCache.clear();
  return _alphaCache[key] = a;
}

final _alphaCache = <int, double>{};

/// [tint] 以 [alpha] 盖在最坏背景上时，[ink] 是否都够对比度。
bool museGlassReadable(Color tint, double alpha, List<Color> ink) {
  for (final back in MuseGlassShape.worstBacks) {
    final composite = Color.alphaBlend(tint.withValues(alpha: alpha), back);
    for (final c in ink) {
      if (museContrast(Color.alphaBlend(c, composite), composite) < MuseGlassShape.minContrast) return false;
    }
  }
  return true;
}
