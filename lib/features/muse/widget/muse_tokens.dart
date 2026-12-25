// 穿云 1.3.0 - design tokens: the one place for spacing, radii, type, colours, motion and the
// page background. Screens use these names instead of hand-written numbers / hex literals.
// Part of 穿云 (GPLv3).

import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:hiddify/core/localization/zh_hant.dart' show MuseZh;
import 'package:hiddify/features/muse/widget/muse_tokens_color.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_ds.dart';

export 'package:hiddify/features/muse/widget/muse_motion.dart';
export 'package:hiddify/features/muse/widget/muse_tokens_ds.dart';
export 'package:hiddify/features/muse/widget/muse_tokens_home.dart';

/// Spacing scale (dp). Nothing else is used for gaps and paddings.
abstract final class MuseSpace {
  static const s4 = 4.0;
  static const s8 = 8.0;
  static const s12 = 12.0;
  static const s16 = 16.0;
  static const s24 = 24.0;
  static const s32 = 32.0;

  /// Page side margin: 16 on a phone, 24 on the desktop.
  static double page(BuildContext context) => MediaQuery.sizeOf(context).width >= 720 ? s24 : s16;
}

/// Corner radii: small (tags), card (cards / tiles), full (pills / buttons).
abstract final class MuseRadius {
  static const small = 8.0;
  static const card = 16.0;
  static const full = 999.0;

  static const smallAll = BorderRadius.all(Radius.circular(small));
  static const cardAll = BorderRadius.all(Radius.circular(card));
  static const fullAll = BorderRadius.all(Radius.circular(full));
}

/// 1.6.0 C1: layout breakpoints (dp) of the adaptive shell and the dashboard.
abstract final class MuseBreak {
  static const mobile = 600.0;
  /// 1.19.2: 840 → 1080 — a window up to 1080 gets the 64 icon rail (no 200 sidebar at 880)
  static const laptop = 1080.0;
  static const dashDesktop = 640.0;
  static const dashFour = 860.0;
  static const dashStandard = 1040.0;
  static const dashTall = 824.0;
  static const dashMobileMax = 560.0;
  static const dashColumnMax = 440.0;
  static const profileMin = 300.0;
  static const proxyColumn = 250.0;
}

/// 1.6.0 C1: the wider radius scale (xs..full); [card]/[small]/[full] above stay as they are.
abstract final class MuseRadiusScale {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 16.0;
  static const lg = 20.0;
  static const xl = 24.0;
  static const xxl = 28.0;
  static const alert = 34.0;

  /// A radius that never exceeds half of the shortest side.
  static double fit(double shortestSide, double radius) =>
      radius > shortestSide / 2 ? shortestSide / 2 : radius;
}

/// 1.6.0 C1: text-scale aware spacing: [v] scaled by min(1 + (textScale − 1) × 0.5, 1).
double museAdaptiveSpace(BuildContext context, double v) {
  final scale = MediaQuery.textScalerOf(context).scale(1.0);
  final k = 1 + (scale - 1) * 0.5;
  return v * (k > 1 ? 1.0 : k);
}

// 1.18.0: MuseMotion, museReduceMotion, museMotion live in muse_motion.dart (exported here).

/// Icon sizes (one rounded line-icon set).
abstract final class MuseIconSize {
  static const tiny = 16.0;
  static const small = 20.0;
  static const regular = 24.0;

  /// 1.6.1: the glyph on the 首页 start button
  static const large = 32.0;

  /// a flag emoji in its box
  static const flag = 18.0;
}

/// Fixed sizes of recurring layout parts (so screens never hand-write them).
abstract final class MuseSize {
  /// 1.20.1: Android 触控目标下限（细线风格 40 方钮的点击区域）
  static const minTap = 48.0;

  /// width of a key column in a details sheet («延迟», «测速时间»)
  static const labelColumn = 72.0;
  static const labelColumnWide = 96.0;

  /// 1.8.0 活动 › DNS: the right-hand column (which DNS answered, time)
  static const dnsServerColumn = 168.0;

  /// the bottom element of a 首页 tile (sparkline, bar, caption)
  static const tileBottom = 20.0;

  /// room left under a list for a floating button
  static const fabClearance = 88.0;

  /// width of a message dialog's text
  static const dialogText = 468.0;

  /// the selected-row bar of a list
  static const selectedBar = 4.0;

  /// 1.6.1: height of the selected-row mark
  static const selectedMark = 24.0;

  /// a status dot
  static const dot = 8.0;

  /// room around a full-screen loading indicator
  static const loadingInset = 64.0;

  static const hairline = 0.5;
  static const progressBar = 6.0;
  static const spinnerStroke = 2.0;

  /// node column on a wide 首页
  static const sideColumn = 380.0;

  /// right-aligned latency column of a node row
  /// 1.40.0：64 → 72，四位数延迟（如「1052 ms」）缩到实际 14 也放得下（全局去小字）
  static const latencyColumn = 72.0;

  /// flag / icon box in front of a row
  static const flagBox = 32.0;

  /// 1.6.0 C5: 节点 list layout keeps a readable column
  static const nodeListMax = 720.0;

  /// 1.11.0 节点 A 双列卡片: narrowest card (two columns on a phone, more on a wide window)
  static const nodeCardMinWidth = 156.0;

  /// 1.11.0: the selected card's accent outline
  static const nodeCardBorder = 1.5;

  /// 1.26.0: 卡片底边延迟刻度条的高度
  static const nodeMeter = 3.0;

  /// 1.11.0: the round tick on the selected card
  static const nodeCardCheck = 18.0;

  /// 1.11.0: 手动选择 / 自动最快 / 负载均衡 bar on the 节点 page
  static const nodeModeBar = 40.0;

  /// 1.5.3: a node row shows its protocol tag only while it takes at most this share of the name column
  static const protocolTagShare = 0.4;

  /// divider indent under a row with a flag box (16 + 32 + 12)
  static const rowIndent = 60.0;

  /// the hero card's big switch and its knob
  static const switchWidth = 64.0;
  static const switchHeight = 36.0;
  static const switchKnob = 28.0;

  /// 1.6.1: the 首页 start button (a squircle; round while disconnected)
  static const startButton = 64.0;

  /// the hero card's node row, a list row, a button
  static const heroRow = 56.0;
  static const button = 48.0;

  /// app icons in lists
  static const appIcon = 24.0;
  static const appIconLarge = 48.0;

  /// empty-state illustration
  static const emptyArt = 72.0;
  static const emptyIcon = 40.0;
  static const segmented = 32.0;

  /// 1.5.1: width of a three-segment control in a section header (统计 日 / 周 / 月)
  /// 1.40.0 全局去小字：132 → 144（「30 天」实际 14 号放得下）；随系统字号放大，最多占屏宽一半（见 museSegmentedRangeWidth）
  static const segmentedRange = 144.0;

  /// 1.4.0: 统计 chart height, gap between its bars, minimum bar, QR code
  static const chartHeight = 160.0;

  /// 1.6.0 #29: the delay mini line in a node's detail
  static const sparkHeight = 36.0;
  static const sparkStroke = 2.0;
  static const sparkDot = 2.5;
  static const barGap = 2.0;
  static const barMin = 4.0;
  static const qrCode = 240.0;

  /// 1.6.0 #40 / #34: the list inside 清除不可用 / 收藏排序 dialogs
  static const dialogList = 280.0;
  static const dialogWidth = 360.0;

  /// 隐私模式 blur strength
  static const privacyBlur = 6.0;

  /// 1.5.0: height of the bottom tab bar (toasts sit above it)
  static const tabBar = 64.0;

  /// 1.6.0 C1: toolbars, rows, sheets, title bar
  static const toolbar = 72.0;
  static const rowMin = 56.0;
  static const rowPadV = 10.0;
  static const sheetToolbar = 48.0;
  static const sheetAppBar = 68.0;
  static const titleBar = 32.0;
  static const captionButton = 46.0;
  static const pinIcon = 16.0;
  /// 1.19.2: 80 → 64 (a 48 target + 8 each side)
  static const navRailCollapsed = 64.0;
  /// 1.19.1 A7: 220 → 200 (1000 宽窗口时少占一点)
  /// 1.19.2: 200 → 184
  static const navSidebarExpanded = 184.0;
  static const dockHeight = 64.0;

  /// 1.6.1: the Material 3 bottom navigation bar
  static const navBarHeight = 80.0;
  static const navIndicatorWidth = 64.0;
  static const navIndicatorHeight = 32.0;
  static const sheetHandle = 36.0;
  static const sheetHandleThickness = 4.0;
  static const menuWidth = 240.0;
  static const badge = 20.0;
}

/// 1.4.0: accent colours to pick from (one at a time). 1.6.0 C7: plus any custom colour stored
/// as "#RRGGBB" in the same preference. 1.6.2: ten Chinese traditional colours, 景泰蓝 by default.
/// [color] is the colour itself (the swatch, the seed of the colour scheme and, in 忠实 / 鲜明 /
/// 着色, the primary exactly); [brand] / [light] / [deep] are derived from it and keep white text
/// readable (see [museAccentColors]).
///
/// 1.7.1 sources (web-checked 2026-10-30):
/// - 景泰蓝 #2775B6: 中国色 zhongguose.com (colors.json, 据《色谱》中科院科技情报编委会名词室).
/// - 宝蓝 #4B5CC4 / 竹青 #789262 / 松花(色) #BCE672 / 胭脂 #9D2933 / 枣红 #C32136 /
///   藤黄 #FFB61E / 青碧 #48C0A3 / 丁香(色) #CCA4E3 / 赭石 #845A33: 通行「中国传统色彩」色表
///   (qijishow.com/Colors/color.html、fanzixin.com/colors、h43.cn/tools/peise 三处一致).
/// - 1.7.1 replaced the greyish 苤蓝 #6B798E (色表名实为菘蓝) → 宝蓝, 月白 #D6ECF0 → 松花,
///   苍蝇灰 #36282B → 胭脂; 朱瑾 #C41E3A is not in any Chinese colour source (it is the Western
///   "cardinal") → the nearest listed red, 枣红 #C32136. Old keys map via [legacy].
enum MuseAccent {
  jingtailan('jingtailan', '景泰蓝', Color(0xFF2775B6)),
  baolan('baolan', '宝蓝', Color(0xFF4B5CC4)),
  zhuqing('zhuqing', '竹青', Color(0xFF789262)),
  songhua('songhua', '松花', Color(0xFFBCE672)),
  yanzhi('yanzhi', '胭脂', Color(0xFF9D2933)),
  zaohong('zaohong', '枣红', Color(0xFFC32136)),
  tenghuang('tenghuang', '藤黄', Color(0xFFFFB61E)),
  qingbi('qingbi', '青碧', Color(0xFF48C0A3)),
  dingxiang('dingxiang', '丁香', Color(0xFFCCA4E3)),
  zheshi('zheshi', '赭石', Color(0xFF845A33));

  const MuseAccent(this.key, this.title, this.color);

  final String key;
  final String title;
  final Color color;

  Color get brand => museAccentColors(key).brand;
  Color get light => museAccentColors(key).light;
  Color get deep => museAccentColors(key).deep;

  /// The default (景泰蓝).
  static const fallback = jingtailan;

  /// 1.6.2: keys saved by 1.4.0–1.6.1 (and still synced from an older device) → the new preset.
  /// 1.7.1: plus the four 1.6.2 colours that were replaced (the stored value is rewritten once by
  /// the 2→3 preference migration; this map keeps synced old values working).
  static const legacy = <String, MuseAccent>{
    'blue': jingtailan,
    'green': zhuqing,
    'teal': qingbi,
    'purple': dingxiang,
    'indigo': baolan,
    'pink': zaohong,
    'orange': tenghuang,
    'pielan': baolan,
    'yuebai': songhua,
    'cangyinghui': yanzhi,
    'zhujin': zaohong,
  };

  static MuseAccent fromKey(String key) => presetOrNull(key) ?? fallback;

  /// The preset for [key] (a current or a 1.6.1-and-earlier key), or null when it is a custom
  /// colour / unknown.
  static MuseAccent? presetOrNull(String key) => values.where((e) => e.key == key).firstOrNull ?? legacy[key];
}

/// 1.6.0 C7: how many custom colours are kept.
const museMaxCustomAccents = 8;

/// White text on the accent needs at least this contrast (WCAG large text / UI parts).
const museAccentMinContrast = 3.0;

/// "#RRGGBB" / "RRGGBB" / "#RGB" (case-insensitive, spaces ignored) as an opaque colour; null if
/// it is not a colour.
Color? museParseHexColor(String input) {
  var s = input.trim().replaceAll(' ', '');
  if (s.startsWith('#')) s = s.substring(1);
  if (RegExp(r'^[0-9a-fA-F]{3}$').hasMatch(s)) s = s.split('').map((c) => '$c$c').join();
  if (!RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(s)) return null;
  return Color(0xFF000000 | int.parse(s, radix: 16));
}

/// "#RRGGBB" (upper case) for [c].
String museHexOf(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

double _contrastWithWhite(Color c) => 1.05 / (c.computeLuminance() + 0.05);

/// 1.6.2: text / icons drawn straight on [c] (a swatch, a filled chip): white while it stays
/// readable (≥ [museAccentMinContrast]), otherwise near-black ink.
Color museOnColor(Color c) => _contrastWithWhite(c) >= museAccentMinContrast ? MusePalette.white : MusePalette.ink;

typedef MuseAccentColors = ({Color seed, Color brand, Color light, Color deep});

final _accentCache = <String, MuseAccentColors>{};

/// seed / brand / light / deep for a preference value: a preset key (old 1.6.1 keys map to the
/// new presets) or a custom "#RRGGBB"; anything else is 景泰蓝. [seed] is the colour itself (the
/// colour scheme is derived from it); [brand] is darkened just enough for white text, so light
/// colours such as 月白 / 藤黄 / 丁香 stay readable. Computed once per value and cached.
MuseAccentColors museAccentColors(String key) {
  final hit = _accentCache[key];
  if (hit != null) return hit;
  final seed = MuseAccent.presetOrNull(key)?.color ?? museParseHexColor(key) ?? MuseAccent.fallback.color;
  var hsl = HSLColor.fromColor(seed);
  var guard = 0;
  while (_contrastWithWhite(hsl.toColor()) < museAccentMinContrast && hsl.lightness > 0.05 && guard++ < 50) {
    hsl = hsl.withLightness((hsl.lightness - 0.02).clamp(0.0, 1.0));
  }
  final brand = hsl.lightness == HSLColor.fromColor(seed).lightness ? seed : hsl.toColor();
  final out = (
    seed: seed,
    brand: brand,
    light: hsl.withLightness((hsl.lightness + 0.1).clamp(0.0, 0.9)).toColor(),
    deep: hsl.withLightness((hsl.lightness - 0.12).clamp(0.05, 1.0)).toColor(),
  );
  if (_accentCache.length > 32) _accentCache.clear();
  return _accentCache[key] = out;
}

/// Saved custom colours ("#RRGGBB,#RRGGBB"), valid ones only, no duplicates, newest first.
List<String> museParseCustomAccents(String raw) {
  final out = <String>[];
  for (final part in raw.split(',')) {
    final c = museParseHexColor(part);
    if (c == null) continue;
    final hex = museHexOf(c);
    if (!out.contains(hex)) out.add(hex);
    if (out.length >= museMaxCustomAccents) break;
  }
  return out;
}

/// [raw] with [hex] added at the front (kept to [museMaxCustomAccents]).
String museAddCustomAccent(String raw, String hex) {
  final c = museParseHexColor(hex);
  if (c == null) return museParseCustomAccents(raw).join(',');
  final h = museHexOf(c);
  return [h, ...museParseCustomAccents(raw).where((e) => e != h)].take(museMaxCustomAccents).join(',');
}

/// [raw] without [hex].
String museRemoveCustomAccent(String raw, String hex) =>
    museParseCustomAccents(raw).where((e) => e != hex.toUpperCase()).join(',');

/// Makes the accent stored as [key] (preset key or "#RRGGBB") the brand colour everywhere (call
/// before building the app).
void museApplyAccent(String key) {
  final c = museAccentColors(key);
  MusePalette.seed = c.seed;
  MusePalette.brand = c.brand;
  MusePalette.brandLight = c.light;
  MusePalette.brandDeep = c.deep;
}

/// 1.6.0 C7: 纯黑 (深色下的开关) — the dark page, cards and insets go to true black.
void museApplyPureBlack(bool on) => MusePalette.pureBlack = on;

/// 1.6.1: 配色风格 (a MuseColorStyle key) used to derive the app's Material 3 colour scheme.
void museApplyColorStyle(String key) => MusePalette.colorStyle = key;

/// 1.6.1: the accent (primary) of the current colour scheme — what screens paint selected
/// state and primary actions with. [MusePalette.brand] is only the seed it is derived from.
Color museBrandOf(BuildContext context) => Theme.of(context).colorScheme.primary;

/// Fixed palette. Brand blue only for primary actions and selected state; one value per status.
abstract final class MusePalette {
  // 1.4.0: the accent picked in 设置 › 外观 (1.6.2: 景泰蓝 by default); set by museApplyAccent
  // before the app builds, and the app is rebuilt when it changes.
  /// 1.6.2: the accent colour itself — the seed of the Material 3 colour scheme.
  static Color seed = MuseAccent.fallback.color;
  static Color brand = MuseAccent.fallback.brand;
  static Color brandLight = MuseAccent.fallback.light;
  static Color brandDeep = MuseAccent.fallback.deep;

  /// 1.6.0 C7: dark theme on true black (set by museApplyPureBlack before the app builds).
  static bool pureBlack = false;

  /// 1.6.1: 配色风格 key (set by museApplyColorStyle before the app builds).
  static String colorStyle = museDefaultColorStyle;

  // 1.6.2: status lights in Chinese traditional colours (never follow 主题色):
  // 葱青 ok / 杏黄 warning / 朱砂 error / 墨灰 idle (未测试、未连接)
  static const green = museStatusGreen;
  static const orange = museStatusYellow;
  static const red = museStatusRed;
  static const grey = museStatusGrey;
  static const star = Color(0xFFFFB300);

  // light
  static const lightBgTop = Color(0xFFE2EAFC);
  static const lightBgBottom = Color(0xFFF6F8FC);
  static const lightCard = Color(0xFFFFFFFF);
  static const lightText1 = Color(0xFF111827);
  static const lightText2 = Color(0xFF5B6472);
  static const lightText3 = Color(0xFF7C8494);
  static const lightHairline = Color(0xFFE5E7EB);
  static const lightSelected = Color(0xFFEAF1FF);
  static const lightInner = Color(0xFFF1F4F9);
  static const lightHeroIdle = Color(0xFFFFFFFF);
  static const lightShadow = Color(0x0F111827);
  static const knobShadow = Color(0x26000000);
  static const qrInk = Color(0xFF000000);

  // dark (night blue, never pure black)
  static const darkBgTop = Color(0xFF17223F);
  static const darkBgBottom = Color(0xFF0B1222);
  static const darkCard = Color(0xFF17213B);
  static const darkText1 = Color(0xFFE8ECF5);
  static const darkText2 = Color(0xFF94A0BC);
  static const darkText3 = Color(0xFF7A85A0);
  static const darkHairline = Color(0x14FFFFFF);
  static const darkSelected = Color(0xFF1D3166);
  static const darkInner = Color(0xFF1F2B4A);
  static const darkBorder = Color(0x1AFFFFFF);
  static const darkHeroTop = Color(0xFF2B57D9);
  static const darkHeroBottom = Color(0xFF17368F);
  static const darkHeroIdle = Color(0xFF1C2847);

  // 1.6.0 C7: 纯黑 (dark only)
  static const blackBg = Color(0xFF000000);
  static const blackCard = Color(0xFF111318);
  static const blackInner = Color(0xFF1A1D24);
  static const blackSelected = Color(0xFF162447);
  static const blackHeroIdle = Color(0xFF14171D);

  static const white = Color(0xFFFFFFFF);
  static const black = Color(0xFF000000);

  /// 1.6.2: text on a light accent swatch (月白 / 藤黄 / 丁香)
  static const ink = Color(0xFF1B1B1F);
  static const transparent = Color(0x00000000);
}

/// 1.5.0: every toast — one place (bottom centre, above the tab bar) and one colour per kind.
abstract final class MuseToast {
  static const margin = EdgeInsets.only(bottom: MuseSize.tabBar + MuseSpace.s16, right: MuseSpace.s16, left: MuseSpace.s16);
  static const alignment = AlignmentDirectional.bottomCenter;
  static const error = MusePalette.red;
  static const success = MusePalette.green;
  static Color get info => MusePalette.brand;

}

/// 1.23.0 P13 / P14：浮起的东西（浮层、分段滑块）的投影与描边。内容层的卡片仍然不加阴影。
/// 1.23.0 P24：弹窗标题 20/26、600
abstract final class MuseDialogType {
  static const titleSize = 20.0;
  static const titleHeight = 26.0;
}

abstract final class MuseElevation {
  /// 浅色浮层（菜单、弹窗、底部弹层）：两层柔和投影 0 8 24 黑 10% + 0 1 3 黑 6%
  static const floatLight = [
    BoxShadow(color: Color(0x1A000000), blurRadius: 24, offset: Offset(0, 8)),
    BoxShadow(color: Color(0x0F000000), blurRadius: 3, offset: Offset(0, 1)),
  ];

  /// 浅色浮层的发丝边：0.5px 黑 6%
  static const floatHairlineLight = Color(0x0F000000);
  static const floatHairlineWidth = 0.5;

  /// 深色浮层不加投影，改用 1px 白 10% 描边
  static const floatBorderDark = Color(0x1AFFFFFF);
  static const floatBorderWidth = 1.0;

  /// 分段控件「抬起」的滑块（浅色）：0 1 2 黑 8%
  static const thumbLight = [BoxShadow(color: Color(0x14000000), blurRadius: 2, offset: Offset(0, 1))];

  /// 1.30.0：弹出菜单在深色下也投影（菜单面几乎不透明，从内容上浮起来）：0 8 24 黑 50% + 0 2 6 黑 30%
  static const menuDark = [
    BoxShadow(color: Color(0x80000000), blurRadius: 24, offset: Offset(0, 8)),
    BoxShadow(color: Color(0x4D000000), blurRadius: 6, offset: Offset(0, 2)),
  ];

  /// [dark] 主题下弹出菜单的投影（浅色同浮层，深色 [menuDark]）。
  static List<BoxShadow> menu(bool dark) => dark ? menuDark : floatLight;

  /// [dark] 主题下浮层的投影（深色为空）。
  static List<BoxShadow> float(bool dark) => dark ? const [] : floatLight;

  /// [dark] 主题下浮层的描边。
  static BorderSide floatSide(bool dark) => dark
      ? const BorderSide(color: floatBorderDark, width: floatBorderWidth)
      : const BorderSide(color: floatHairlineLight, width: floatHairlineWidth);
}

/// The palette resolved for the current theme. 1.6.1: every colour comes from the app's
/// Material 3 colour scheme (seeded by 主题色, see museSeededScheme) — flat filled surfaces,
/// no card shadows, no borders and no gradients.
@immutable
class MuseTheme {
  const MuseTheme._(this.scheme);

  factory MuseTheme.of(BuildContext context) => MuseTheme._(Theme.of(context).colorScheme);

  final ColorScheme scheme;

  bool get dark => scheme.brightness == Brightness.dark;

  Color get card => MuseSurface.card.color(scheme);
  Color get text1 => scheme.onSurface;
  Color get text2 => scheme.onSurfaceVariant;
  Color get text3 => scheme.outline;
  /// 1.31.0：细边 = 正文色低透明叠在卡片上（浅 10%、深 13%），三套配色都跟着自己的色相走
  Color get hairline => MuseDSBorder.hairline(scheme, card);

  /// 1.31.0：强一级的边（凹槽外沿、悬停）
  Color get borderStrong => MuseDSBorder.strong(scheme, card);

  /// 1.31.0：选中项的主题色描边 / 淡底
  Color get selectedBorder => scheme.primary.withValues(alpha: MuseDSBorder.selectedAlpha);
  Color get selectedFill => Color.alphaBlend(scheme.primary.withValues(alpha: MuseDSBorder.selectedFill), card);
  Color get selected => scheme.secondaryContainer;
  Color get inner => MuseSurface.block.color(scheme);
  Color get bgTop => MuseSurface.page.color(scheme);
  Color get bgBottom => MuseSurface.page.color(scheme);
  Color get heroIdle => card;

  /// The connected hero card: a flat primary-container fill (kept as a one-colour gradient so
  /// callers that animate between states keep working).
  LinearGradient get heroGradient => LinearGradient(colors: [scheme.primaryContainer, scheme.primaryContainer]);

  /// Text / icons on the connected hero card.
  Color get onHero => scheme.onPrimaryContainer;

  LinearGradient get pageGradient => LinearGradient(colors: [bgBottom, bgBottom]);

  /// A filled card: no shadow and no border in either brightness.
  /// 1.31.0 细边仪表：分组卡（设置、订阅等）= 卡片色 + 1 px 细边
  BoxDecoration cardDecoration({Color? color, BorderRadius radius = MuseRadius.cardAll}) =>
      BoxDecoration(color: color ?? card, borderRadius: radius, border: Border.all(color: hairline, width: MuseDSBorder.width));

  /// 1.35.1：二、三级页面的分组卡 / 卡片 = 卡片色 + 凸起阴影（MuseRelief.raised），不再用平卡细边框
  BoxDecoration raisedDecoration({Color? color, BorderRadius radius = MuseRadius.cardAll}) =>
      BoxDecoration(color: color ?? card, borderRadius: radius, boxShadow: MuseRelief.raised(dark));

  /// ShapeBorder for Material cards (no border).
  ShapeBorder cardShape({BorderRadius radius = MuseRadius.cardAll}) => RoundedSuperellipseBorder(borderRadius: radius);

  double get cardElevation => 0;
  Color get shadowColor => MusePalette.transparent;
}

/// 1.19.1 电脑版界面（A1–A10）的尺寸与比例。
abstract final class MuseDesk {
  /// A4：首页按**窗口**宽度分栏——≥ [twoColumn] 双栏（左连接卡 + 路由图、右卡片），
  /// ≥ [threeColumn] 再加右侧节点栏；更窄保持 1.19.0 的单栏（手机布局）。
  /// 1.19.2: 900 → 800 (an 800–900 window gets the computer layout too)
  static const twoColumn = 800.0;

  /// 1.19.2: two columns on 首页 only when the page itself (window minus the side bar) is this wide
  static const twoColumnContent = 700.0;
  static const threeColumn = 1280.0;

  /// 1.19.2: 0.58 → 0.56 and the gap 16 → 12 (a narrow two-column 首页 keeps its tiles readable)
  static const leftShare = 0.56;
  static const nodeColumn = 340.0;
  static const columnGap = 12.0;

  /// A1：路由图限高（≤ [mapMaxHeight] 且 ≤ 窗口高 × [mapWindowShare]，不低于 [mapMinHeight]）
  /// 1.19.2: 260 → 240 (the map now spans the card's full width)
  static const mapMaxHeight = 240.0;
  static const mapWindowShare = 0.32;
  static const mapMinHeight = 160.0;

  /// A2：点阵透明度（浅 / 深）与按逻辑像素算的点半径
  static const dotAlphaLight = 0.32;
  static const dotAlphaDark = 0.24;
  static const dotRadiusShare = 0.32;
  static const dotMinRadius = 1.1;
  static const dotMaxRadius = 6.0;

  /// A3：地图上城市名的描边宽度、与点的间距
  static const mapLabelHalo = 3.0;
  static const mapLabelGap = 6.0;

  /// A6：桌面首页顶部工具行
  static const toolRow = 48.0;

  /// A5：桌面连接卡的状态字（28）与连接按钮（56）
  static const heroStatus = 28.0;
  static const startButton = 56.0;

  /// A7：侧栏品牌行、选中项圆角、左侧指示条、各状态的底色透明度、焦点描边
  static const sidebarBrand = 48.0;
  static const brandIcon = 20.0;
  static const navRadius = 6.0;
  static const navIndicatorWidth = 3.0;
  static const navIndicatorHeight = 16.0;
  static const selectedAlpha = 0.16; // 1.30.0：10% → 16%，纯黑配色下选中底看得见
  static const hoverAlpha = 0.06;
  static const pressAlpha = 0.09;
  static const focusRing = 2.0;

  /// A8：标题栏应用图标、系统字形字号、失焦时文字透明度
  static const titleIcon = 16.0;
  static const captionGlyph = 10.0;
  static const inactiveAlpha = 0.45;

  /// 1.19.2：电脑窗口页面标题行高 64 → 56（更紧凑）
  static const titleBarHeight = 56.0;

  /// A9：单栏页面最大宽度（标题与卡片同一列）
  static const contentMax = 840.0;

  /// A10：主题悬停色 / 可点卡片悬停时叠加的透明度
  static const themeHoverAlpha = 0.05;
  static const themeFocusAlpha = 0.12;
  static const cardHoverAlpha = 0.04;
}

/// 1.19.1：窗口宽到桌面首页布局（双栏 / 三栏）了吗；更窄时一切保持 1.19.0。
bool museDeskWide(BuildContext context) => MediaQuery.sizeOf(context).width >= MuseDesk.twoColumn;

/// Four text levels. Numbers use tabular figures.
/// 1.18.0 P7: the bundled Latin / digits face (Inter, SIL OFL 1.1, subset to Latin + digits +
/// common symbols; assets/fonts/MuseSans-*.ttf, licence assets/fonts/OFL-Inter.txt). Chinese and
/// anything else outside the subset falls back to the system font glyph by glyph.
/// 1.28.0：全应用统一的文字高度行为——行距均分在字的上下（even），不裁首行上沿 / 末行下沿。
/// 与 MuseHei 行度量（上 0.88 / 下 0.12）配合，文字中心 = 行框中心 = 容器中心。
const museTextHeightBehavior = TextHeightBehavior(leadingDistribution: TextLeadingDistribution.even);

abstract final class MuseFont {
  static const family = 'MuseSans';

  /// 1.19.2: the bundled Chinese face — 思源黑体 / Noto Sans SC (SIL OFL 1.1), subset to GB2312 + every
  /// character the app's own text uses (tool/fonts/subset_cjk.py), renamed MuseHei as the OFL asks
  /// of a modified version; 400 and 600 (assets/fonts/MuseHei-*.ttf, licence OFL-NotoSansSC.txt).
  /// The app's default family on every platform, so Android and Windows read the same.
  static const cjk = 'MuseHei';

  /// 1.37.0：繁体用的中文字体——思源黑体繁中 / Noto Sans TC（SIL OFL 1.1）子集，改名 MuseHeiTC
  /// （tool/fonts/subset_cjk_tc.py；assets/fonts/MuseHeiTC-*.ttf，许可 OFL-NotoSansTC.txt）。
  /// 字重 400 / 600、行度量与 MuseHei 相同，繁简同字号同字重同行高。
  static const cjkTC = 'MuseHeiTC';

  /// 1.37.0：当前简繁对应的内置中文字体（简体 MuseHei，繁体 MuseHeiTC）。
  static String get cjkActive => MuseZh.hant ? cjkTC : cjk;

  /// 1.19.2: what a [family] (Latin / digits only) text falls back to glyph by glyph — the bundled
  /// Chinese face first (a node name like 「东京 02」 was drawn half in Inter, half in the system
  /// font), then on Windows the bundled Emoji face for flags.
  /// 1.35.2：繁体时不回退 MuseHei（它是简体子集，没有繁体字形）。
  /// 1.37.0：繁体回退内置的 MuseHeiTC；子集外的字（如订阅里的节点名）再交给系统字体按繁体 locale 回退。
  static List<String> get fallback => !kIsWeb && Platform.isWindows ? [cjkActive, 'Emoji'] : [cjkActive];

  /// 1.35.2：直接指定中文字体处用它。1.37.0：简体 MuseHei；繁体 MuseHeiTC。
  static String get cjkFace => cjkActive;
}

/// 1.23.0 P4：旧的 4 档样式，转调到 [MuseTextLevel] 的 7 档后弃用（新代码直接用 MuseTextLevel）。
/// [tabular]、[numberSize]、[number]（首页磁贴的大数字，Inter 700）不弃用。
abstract final class MuseType {
  static const tabular = [FontFeature.tabularFigures()];

  /// size of the big tile number ([number])
  static const numberSize = 24.0;

  /// 1.39.0：Inter 数字的字重（只给数字 / 拉丁字用；中文只用 400 / 600）。飞行仪表台的大数字、刻度读数用它
  static const numberWeight = FontWeight.w700;
  static const numberWeightMedium = FontWeight.w500;

  /// → [MuseTextLevel.pageTitle]（28/34·600；1.23.0 起去掉 0.5 正字距与 700）
  @Deprecated('1.23.0 P4：用 MuseTextLevel.pageTitle')
  static TextStyle largeTitle(BuildContext context) => MuseTextLevel.pageTitle.style(context, color: MuseTheme.of(context).text1);

  /// → [MuseTextLevel.title]（20/26·600）
  @Deprecated('1.23.0 P4：用 MuseTextLevel.title')
  static TextStyle title(BuildContext context) => MuseTextLevel.title.style(context, color: MuseTheme.of(context).text1);

  /// 1.4.0: the big number on a 首页 tile (one weight for every value, digits tabular).
  /// 1.18.0 P7: in the bundled Latin / digits face (Chinese falls back to the system font).
  static TextStyle number(BuildContext context) => TextStyle(
    fontFamily: MuseFont.family,
    fontFamilyFallback: MuseFont.fallback,
    fontSize: numberSize,
    height: 1.2,
    fontWeight: FontWeight.w700,
    color: MuseTheme.of(context).text1,
    fontFeatures: tabular,
  );

  /// → [MuseTextLevel.body]（15 → 16/24·400）
  @Deprecated('1.23.0 P4：用 MuseTextLevel.body')
  static TextStyle body(BuildContext context) => MuseTextLevel.body.style(context, color: MuseTheme.of(context).text1);

  /// → [MuseTextLevel.footnote]（12 → 13/18·400，中文最小 13）
  @Deprecated('1.23.0 P4 / P6：用 MuseTextLevel.footnote')
  static TextStyle caption(BuildContext context) => MuseTextLevel.footnote.style(context, color: MuseTheme.of(context).text2);
}

/// 1.23.0 P4 / P6：全应用唯一一套字阶，7 档（字号 / 行高 dp）。中文只用 400 / 600（MuseHei 只打包这两个字重），
/// 中文最小 13（[footnote]）；[tag] 11/14·500 只给纯拉丁字母或数字的标签（协议名、ms、GB），用 Inter。数字一律等宽。
/// 1.40.0 全局去小字：每一档都 ≥ 14（[min]），拉丁 / 数字也不例外。
enum MuseTextLevel {
  /// 页标题
  pageTitle(28, 34, FontWeight.w600),

  /// 弹窗标题、区块标题
  title(20, 26, FontWeight.w600),

  /// 卡片标题、节点名、订阅切换
  headline(17, 22, FontWeight.w600),

  /// 列表主文字、说明
  body(16, 24, FontWeight.w400),

  /// 副标题、元信息
  secondary(14, 20, FontWeight.w400),

  /// 说明小字（中文最小）；1.35.0 13/18 → 14/20（设计规格 §1.1：全 APP 减少小字、最小字号上调）
  footnote(14, 20, FontWeight.w400),

  /// 仅限纯拉丁字母 / 数字的标签（Inter）；1.35.0 11/14 → 12/16；1.40.0 全局去小字 12/16 → 14/18
  tag(14, 18, FontWeight.w500);

  const MuseTextLevel(this.size, this.lineHeight, this.weight);

  final double size;
  final double lineHeight;
  final FontWeight weight;

  /// 中文最小字号
  static const cjkMin = 14.0;

  /// 1.40.0：全应用文字最小字号（中文、拉丁、数字、单位都算；逻辑像素，系统字号 1.0 时）
  static const min = 14.0;

  /// The style in [color] (defaults to the theme's onSurface); digits are always tabular.
  TextStyle style(BuildContext context, {Color? color, FontWeight? weight}) => TextStyle(
    fontSize: size,
    height: lineHeight / size,
    fontWeight: weight ?? this.weight,
    color: color ?? Theme.of(context).colorScheme.onSurface,
    fontFeatures: MuseType.tabular,
    leadingDistribution: TextLeadingDistribution.even,
    fontFamily: this == tag ? MuseFont.family : null,
    fontFamilyFallback: this == tag ? MuseFont.fallback : null,
  );
}

/// The page background. 1.6.0: one flat page surface (structure by fill; the gradient and the
/// clouds are gone). Nested backgrounds paint nothing.
class MuseBackground extends StatelessWidget {
  const MuseBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (context.dependOnInheritedWidgetOfExactType<_MuseBackgroundScope>() != null) return child;
    return ColoredBox(
      key: const ValueKey('muse_background'),
      color: MuseTheme.of(context).bgBottom,
      child: _MuseBackgroundScope(child: child),
    );
  }
}

class _MuseBackgroundScope extends InheritedWidget {
  const _MuseBackgroundScope({required super.child});

  @override
  bool updateShouldNotify(_MuseBackgroundScope oldWidget) => false;
}
