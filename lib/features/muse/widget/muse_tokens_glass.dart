// 穿云 1.22.0 Liquid Glass 方向 B 第 1 段 - 玻璃令牌：模糊、折射、边缘、色散、高光、着色，深浅色各一套。
// 着色底的不透明度按配色算：玻璃上的字和图标在最坏的背景（纯黑 / 纯白）下也 ≥ 4.5:1。
// 参数参考公开的液态玻璃做法（rim 折射、背景模糊、边缘高光），数值为穿云自定。
// Part of 穿云 (GPLv3).

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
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
    refraction: 16,
    edgeWidth: 20,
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
    refraction: 16,
    edgeWidth: 20,
    dispersion: 0.4,
    highlight: 0.45,
    tintAlpha: 0.66,
    borderAlpha: 0.2,
    borderLowAlpha: 0.06,
    pressHighlight: 0.6,
    pressRadius: 36,
  );

  static MuseGlassTokens of(Brightness b) => b == Brightness.dark ? dark : light;

  /// 1.22.0 第 2 段：底栏 / 侧栏里的选中透镜——不模糊（中间清楚），只在边缘折射经过的图标。
  /// 静止时折射降到 [MuseGlassLens.restRefraction] 倍，移动中才到满值。
  static const lensLight = MuseGlassTokens(
    blurSigma: 0,
    refraction: 7,
    edgeWidth: 9,
    dispersion: 0.7,
    highlight: 0.8,
    tintAlpha: 0,
    borderAlpha: 0.75,
    borderLowAlpha: 0.25,
    pressHighlight: 0,
    pressRadius: 1,
  );

  static const lensDark = MuseGlassTokens(
    blurSigma: 0,
    refraction: 7,
    edgeWidth: 9,
    dispersion: 0.6,
    highlight: 0.6,
    tintAlpha: 0,
    borderAlpha: 0.32,
    borderLowAlpha: 0.08,
    pressHighlight: 0,
    pressRadius: 1,
  );

  static MuseGlassTokens lensOf(Brightness b) => b == Brightness.dark ? lensDark : lensLight;

  /// 1.23.0 P23：浮层的两套参数。菜单 / 底部弹层更透（着色底从 0.72 起、模糊 24，背后变成色块而不是可读的字）；
  /// 警告弹窗保持更不透明（从 0.86 起）。实际不透明度再按本主题真实会出现的背景抬到 4.5:1（[museGlassFloatAlpha]）。
  static const menuLight = MuseGlassTokens(
    blurSigma: 24,
    refraction: 16,
    edgeWidth: 20,
    dispersion: 0.5,
    highlight: 0.6,
    tintAlpha: 0.72,
    borderAlpha: 0.7,
    borderLowAlpha: 0.22,
    pressHighlight: 0.8,
    pressRadius: 36,
  );

  static const alertLight = MuseGlassTokens(
    blurSigma: 24,
    refraction: 16,
    edgeWidth: 20,
    dispersion: 0.5,
    highlight: 0.6,
    tintAlpha: 0.86,
    borderAlpha: 0.7,
    borderLowAlpha: 0.22,
    pressHighlight: 0.8,
    pressRadius: 36,
  );

  static const menuDark = MuseGlassTokens(
    blurSigma: 24,
    refraction: 16,
    edgeWidth: 20,
    dispersion: 0.4,
    highlight: 0.45,
    tintAlpha: 0.72,
    borderAlpha: 0.2,
    borderLowAlpha: 0.06,
    pressHighlight: 0.6,
    pressRadius: 36,
  );

  static const alertDark = MuseGlassTokens(
    blurSigma: 24,
    refraction: 16,
    edgeWidth: 20,
    dispersion: 0.4,
    highlight: 0.45,
    tintAlpha: 0.86,
    borderAlpha: 0.2,
    borderLowAlpha: 0.06,
    pressHighlight: 0.6,
    pressRadius: 36,
  );

  static MuseGlassTokens floatOf(Brightness b, MuseGlassFloat kind) => switch ((b, kind)) {
    (Brightness.dark, MuseGlassFloat.menu) => menuDark,
    (Brightness.dark, MuseGlassFloat.alert) => alertDark,
    (Brightness.light, MuseGlassFloat.menu) => menuLight,
    (Brightness.light, MuseGlassFloat.alert) => alertLight,
  };
}

/// 1.23.0 P23：浮层的种类——菜单与底部弹层（[menu]，更透）、警告弹窗（[alert]，更不透明）。
enum MuseGlassFloat { menu, alert }

/// 1.23.0 P23：浮层的着色底颜色——浅色用 surfaceBright 再提亮（不再与卡片同色，菜单不再像一块白板贴在卡片上）；
/// 深色用 surfaceContainerHigh（比卡片高一阶）。个别深色配色的强调字在 surfaceContainerHigh 上
/// 即使不透明也不到 4.5:1，这时退回卡片色（[museGlassTint]），对比度优先。
Color museGlassFloatTint(ColorScheme s) {
  if (s.brightness != Brightness.dark) return Color.lerp(s.surfaceBright, const Color(0xFFFFFFFF), MuseGlassShape.floatLift)!;
  final high = s.surfaceContainerHigh;
  final ink = museGlassInk(s);
  for (final c in ink) {
    if (museContrast(Color.alphaBlend(c, high), high) < MuseGlassShape.minContrast) return museGlassTint(s);
  }
  return high;
}

/// 1.23.0 P23：浮层背后在本主题里实际会出现的背景：页面底、卡片、inner、选中卡、主题色实底（不再用纯黑 / 纯白）。
List<Color> museGlassFloatBacks(ColorScheme s) => [
  MuseSurface.page.color(s),
  MuseSurface.card.color(s),
  MuseSurface.block.color(s),
  s.secondaryContainer,
  s.primary,
];

/// 1.23.0 P23：浮层着色底的不透明度：从 [kind] 的令牌值起按 2% 往上加，直到字和图标在 [museGlassFloatBacks]
/// 的每种背景上都 ≥ 4.5:1。结果按配色缓存。
double museGlassFloatAlpha(ColorScheme s, MuseGlassFloat kind) {
  final t = MuseGlassTokens.floatOf(s.brightness, kind);
  final tint = museGlassFloatTint(s);
  final ink = museGlassInk(s);
  final backs = museGlassFloatBacks(s);
  final key = Object.hash(tint, t.tintAlpha, Object.hashAll(ink), Object.hashAll(backs), #float);
  final hit = _alphaCache[key];
  if (hit != null) return hit;
  var a = t.tintAlpha;
  while (a < 1 && !museGlassReadableOn(tint, a, ink, backs)) {
    a = (a + MuseGlassShape.tintStep).clamp(0.0, 1.0);
  }
  if (_alphaCache.length > 64) _alphaCache.clear();
  return _alphaCache[key] = a;
}

/// 1.22.0 第 2 段：玻璃按区域定着色底。
/// - [float]：对话框、弹层、菜单——整段正文直接读，着色底按最坏的纯黑 / 纯白算到 4.5:1（[museGlassTintAlpha]）。
/// - [bar]：底栏、侧栏、顶部栏——着色底降到 [MuseGlassShape.barTintLight] / [MuseGlassShape.barTintDark]，
///   让折射看得见；字和图标各自带一圈同色的「墨底」（[museGlassHaloShadows]），墨底叠在着色底上后
///   仍按纯黑 / 纯白算到 4.5:1（[museGlassHaloAlpha]）。
enum MuseGlassRegion { float, bar }

/// 透镜与液态交互的参数。
abstract final class MuseGlassLens {
  /// 透镜移动的弹簧：固有频率 ω = √k（响应约 0.32s）。1.23.0 N2：点击换栏 ζ 0.42 → 0.80（过冲约 23% → 约 1.5%）。
  static const damping = 0.80;
  static const stiffness = 380.0;
  static SpringDescription get spring => SpringDescription(mass: 1, stiffness: stiffness, damping: 2 * damping * math.sqrt(stiffness));

  /// 1.23.0 N2：拖动后甩出（以后的拖动透镜用）才允许的阻尼比，过冲约 4%
  static const flingDamping = 0.72;
  static SpringDescription get flingSpring =>
      SpringDescription(mass: 1, stiffness: stiffness, damping: 2 * flingDamping * math.sqrt(stiffness));

  /// 移动最快时沿移动方向拉长 / 另一向收窄的比例（1.23.0 N2 减半：0.18 → 0.09、0.08 → 0.04）
  static const stretch = 0.09;
  static const squeeze = 0.04;

  /// 经过的图标放大到多少（透镜正中、移动最快时）
  static const magnify = 0.14;

  /// 移动速度到这个值（格 / 秒）时放大与折射到满值
  static const fullSpeed = 6.0;

  /// 静止时透镜边缘的折射比例（0..1，乘 [MuseGlassTokens.refraction]）
  static const restRefraction = 0.25;

  /// 开关 / 滑块按住时拇指鼓起的倍数
  static const thumbSwell = 1.45;

  /// 连接按钮按下的水滴：横向拉宽、纵向压扁的比例
  static const dropStretch = 0.06;

  /// 菜单从触发点长出来：起始缩放（1.23.0 N10：0.86 → 0.92）
  static const menuFrom = 0.92;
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

  /// 1.23.0 P23：浅色浮层着色底在 surfaceBright 基础上向白色提亮多少
  static const floatLift = 0.5;

  /// 1.22.0 第 2 段：栏（[MuseGlassRegion.bar]）的着色底，浅色 / 深色
  static const barTintLight = 0.3;
  static const barTintDark = 0.36;

  /// 字和图标的墨底：一圈 [haloSteps] 个方向、离笔画 [haloRadius] 的同色影子（不模糊，等于一圈描边）
  static const haloRadius = 1.5;
  static const haloSteps = 12;
}

/// 栏的着色底不透明度。
double museGlassBarTintAlpha(ColorScheme s) => s.brightness == Brightness.dark ? MuseGlassShape.barTintDark : MuseGlassShape.barTintLight;

/// 栏上会出现的字 / 图标颜色（含选中透镜上的字色）。
List<Color> museGlassBarInk(ColorScheme s) => [...museGlassInk(s), s.onSecondaryContainer, s.onSurface];

/// [tint] 先以 [under] 再以 [over] 叠两层后的等效不透明度。
double museGlassStack(double under, double over) => 1 - (1 - under) * (1 - over);

/// 侧栏选中透镜的底色不透明度（= MuseDesk.selectedAlpha，主题色 16%，1.30.0 起）；墨底也要在它上面够对比度。
const museGlassLensTint = 0.16;

/// 墨底的不透明度：叠在栏的着色底上（侧栏选中项再隔一层主题色 10% 的透镜底）之后，栏上每种字色在
/// 纯黑 / 纯白背景上都 ≥ 4.5:1。
double museGlassHaloAlpha(ColorScheme s) {
  final tint = museGlassTint(s);
  final bar = museGlassBarTintAlpha(s);
  final ink = museGlassBarInk(s);
  final key = Object.hash(tint, bar, s.primary, Object.hashAll(ink), #halo);
  final hit = _alphaCache[key];
  if (hit != null) return hit;
  var h = 0.0;
  while (h < 1 && !museGlassHaloReadable(s, h)) {
    h = (h + MuseGlassShape.tintStep).clamp(0.0, 1.0);
  }
  if (_alphaCache.length > 64) _alphaCache.clear();
  return _alphaCache[key] = h;
}

/// 墨底 [halo] 时栏上的字是否都够对比度：背景（纯黑 / 纯白）→ 栏着色底 →（可有）侧栏透镜底 → 墨底。
bool museGlassHaloReadable(ColorScheme s, double halo) {
  final tint = museGlassTint(s);
  final bar = museGlassBarTintAlpha(s);
  for (final back in MuseGlassShape.worstBacks) {
    final under = Color.alphaBlend(tint.withValues(alpha: bar), back);
    for (final base in [under, Color.alphaBlend(s.primary.withValues(alpha: museGlassLensTint), under)]) {
      final composite = Color.alphaBlend(tint.withValues(alpha: halo), base);
      for (final c in museGlassBarInk(s)) {
        if (museContrast(Color.alphaBlend(c, composite), composite) < MuseGlassShape.minContrast) return false;
      }
    }
  }
  return true;
}

/// 墨底颜色（着色底同色、[museGlassHaloAlpha] 不透明度）。
Color museGlassHalo(ColorScheme s) => museGlassTint(s).withValues(alpha: museGlassHaloAlpha(s));

/// 墨底：一圈不模糊的同色影子，Icon.shadows / TextStyle.shadows 都能用。
List<Shadow> museGlassHaloShadows(ColorScheme s) {
  final c = museGlassHalo(s);
  if (c.a == 0) return const [];
  return [
    for (var i = 0; i < MuseGlassShape.haloSteps; i++)
      Shadow(color: c, offset: Offset.fromDirection(2 * math.pi * i / MuseGlassShape.haloSteps, MuseGlassShape.haloRadius)),
  ];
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
bool museGlassReadable(Color tint, double alpha, List<Color> ink) => museGlassReadableOn(tint, alpha, ink, MuseGlassShape.worstBacks);

/// [tint] 以 [alpha] 盖在 [backs] 里每种背景上时，[ink] 是否都够对比度。
bool museGlassReadableOn(Color tint, double alpha, List<Color> ink, List<Color> backs) {
  for (final back in backs) {
    final composite = Color.alphaBlend(tint.withValues(alpha: alpha), back);
    for (final c in ink) {
      if (museContrast(Color.alphaBlend(c, composite), composite) < MuseGlassShape.minContrast) return false;
    }
  }
  return true;
}
