// 穿云 1.44.0「环球航线地球」的配色（浅 / 深各一套）。颜色只写在 muse_tokens*.dart 里（tokens_lint_test），
// 所以地球的调色板放在这里，画法在 home/route_map/muse_globe.dart。
// Part of 穿云 (GPLv3).

import 'package:flutter/material.dart';

/// 地球的颜色（浅 / 深各一套，由两个主题各自给出）。
@immutable
class MuseGlobePalette {
  const MuseGlobePalette({
    required this.oceanLight,
    required this.oceanDark,
    required this.land,
    required this.border,
    required this.grid,
    required this.lit,
    required this.night,
    required this.shade,
    required this.highlight,
    required this.rim,
    required this.arc,
    required this.home,
    required this.label,
    required this.halo,
  });

  /// 海面渐变的亮端（左上）与暗端（右下）
  final Color oceanLight, oceanDark;
  final Color land, border, grid;

  /// 出口国家整块着色
  final Color lit;

  /// 夜半球压暗（含透明度）
  final Color night;

  /// 球缘变暗用的颜色（含最外圈透明度）
  final Color shade;

  /// 左上高光（含透明度）
  final Color highlight;

  /// 球缘细描边
  final Color rim;

  /// 航线与出口点
  final Color arc;

  /// 本机点
  final Color home;

  /// 城市名与它的描边底
  final Color label, halo;

  /// 浅色：淡蓝灰海面、灰白陆地。
  static MuseGlobePalette light({required Color accent, required Color ink}) => MuseGlobePalette(
    oceanLight: const Color(0xFFD3E3F4),
    oceanDark: const Color(0xFF93AECB),
    land: const Color(0xFFFDFDFE),
    border: const Color(0xFFA9BBD0),
    grid: const Color(0x335A7090),
    lit: accent.withValues(alpha: 0.45),
    night: const Color(0x30142540),
    shade: const Color(0x3A21324D),
    highlight: const Color(0x73FFFFFF),
    rim: const Color(0x663A4A63),
    arc: accent,
    home: ink,
    label: ink,
    halo: const Color(0xE6FFFFFF),
  );

  /// 深色：深蓝黑海面、石墨陆地。
  static MuseGlobePalette dark({required Color accent, required Color ink}) => MuseGlobePalette(
    oceanLight: const Color(0xFF22395C),
    oceanDark: const Color(0xFF0A1221),
    land: const Color(0xFF66768E),
    border: const Color(0xFF1A2740),
    grid: const Color(0x2E8FA3BF),
    lit: accent.withValues(alpha: 0.55),
    night: const Color(0x70000000),
    shade: const Color(0x8C000000),
    highlight: const Color(0x24FFFFFF),
    rim: const Color(0x668FA3BF),
    arc: accent,
    home: ink,
    label: ink,
    halo: const Color(0xE6151A22),
  );

  @override
  bool operator ==(Object other) =>
      other is MuseGlobePalette &&
      other.oceanLight == oceanLight &&
      other.oceanDark == oceanDark &&
      other.land == land &&
      other.border == border &&
      other.grid == grid &&
      other.lit == lit &&
      other.night == night &&
      other.shade == shade &&
      other.highlight == highlight &&
      other.rim == rim &&
      other.arc == arc &&
      other.home == home &&
      other.label == label &&
      other.halo == halo;

  @override
  int get hashCode => Object.hash(oceanLight, oceanDark, land, border, grid, lit, night, shade, highlight, rim, arc, home, label, halo);
}

/// 经典「航线」卡片里读数行的上下留白（每行 2，三行合计比一个 s12 略松）。
const museGlobeLineGap = 2.0;
