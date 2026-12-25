// 穿云 1.39.0 主题风格「飞行仪表台」的设计令牌（只有这里写数值和颜色）。
// 依据：Flight Deck（stringers 风格库）DESIGN.md + 1.39 效果图；化解：在线亮点用三层渐淡同心圆（不用径向渐变），
// 时长直接换字（不做翻滚数字），深色阅读面用 #2A2A2E 面板，字体沿用内置 OFL 的 Inter（MuseSans）+ 思源黑体（MuseHei / MuseHeiTC）。
// 主题风格（经典 / 飞行仪表台）与配色（浅 / 深）是两个独立选项：每个主题都有浅 / 深两版。
// Part of 穿云 (GPLv3).

import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

/// 外观 › 主题风格。经典 = 现有界面（默认，升级后不变）；飞行仪表台 = 1.39.0 新增。
enum MuseUiTheme {
  classic('classic', '经典'),
  flight('flight', '飞行仪表台');

  const MuseUiTheme(this.key, this.title);

  final String key;
  final String title;

  /// 没存过 / 不认识的值都读作经典。
  static MuseUiTheme fromKey(String? key) => values.where((e) => e.key == key).firstOrNull ?? classic;
}

/// 存「主题风格」的键（MusePrefs.uiTheme）与默认值。
const museUiThemeKey = 'muse_ui_theme';
const museUiThemeDefault = 'classic';

/// 飞行仪表台的颜色（浅 / 深各一套）。挂在 ThemeData.extensions 上：页面用 [MuseFlight.of] 取，取不到就是经典主题。
@immutable
class MuseFlight extends ThemeExtension<MuseFlight> {
  const MuseFlight({
    required this.dark,
    required this.stageTop,
    required this.stageBottom,
    required this.sheet,
    required this.sheetHair,
    required this.ink,
    required this.secondary,
    required this.tertiary,
    required this.hair,
    required this.leader,
    required this.well,
    required this.inset,
    required this.blockOff,
    required this.blockOn,
    required this.press,
  });

  final bool dark;

  /// 舞台：顶部微紫提亮 → 底色（线性，到 45% 高度）
  final Color stageTop;
  final Color stageBottom;

  /// 阅读面（浅色白、深色 #2A2A2E）与它的细线
  final Color sheet;
  final Color sheetHair;

  /// 字：主 / 次 / 三级
  final Color ink;
  final Color secondary;
  final Color tertiary;

  /// 舞台上的细线（刻度环、分隔）
  final Color hair;

  /// 行里名字到状态之间的点线
  final Color leader;

  /// 选中底（底栏选中格、未选中的筛选片）
  final Color well;

  /// 阅读面里再嵌一层的底（订阅大卡）
  final Color inset;

  /// 流量块：未用 / 已用
  final Color blockOff;
  final Color blockOn;

  /// 按下的底
  final Color press;

  // ---- 状态色（只表示状态）与唯一的强调色（只给选中的标签）
  static const ok = Color(0xFF1DB954);
  static const caution = Color(0xFFF5A623);
  static const alert = Color(0xFFE5383B);
  static const info = Color(0xFF2F7BF6);
  static const selected = Color(0xFF8E7CF8);

  /// 胶囊上的字：黄底用墨色，其余白字
  static const onCaution = Color(0xFF111114);
  static const onState = Color(0xFFFFFFFF);

  /// 在线亮点外的白圈
  static const ring = Color(0xFFFFFFFF);

  static const light = MuseFlight(
    dark: false,
    stageTop: Color(0xFFECEBF3),
    stageBottom: Color(0xFFF5F5F7),
    sheet: Color(0xFFFFFFFF),
    sheetHair: Color(0xFFE6E6EA),
    ink: Color(0xFF111114),
    secondary: Color(0xFF6B6B73),
    tertiary: Color(0xFF7E7E86),
    hair: Color(0xFFD9D9DF),
    leader: Color(0xFFC4C4CC),
    well: Color(0xFFECECF0),
    inset: Color(0xFFF5F5F7),
    blockOff: Color(0xFFE6E6EA),
    blockOn: Color(0xFF111114),
    press: Color(0xFFF5F5F7),
  );

  static const darkTokens = MuseFlight(
    dark: true,
    stageTop: Color(0xFF262436),
    stageBottom: Color(0xFF1C1C1E),
    sheet: Color(0xFF2A2A2E),
    sheetHair: Color(0xFF3A3A3F),
    ink: Color(0xFFFFFFFF),
    secondary: Color(0xFFB5B4C2),
    tertiary: Color(0xFF8F8EA2),
    hair: Color(0xFF3A3A3F),
    leader: Color(0xFF5A596A),
    well: Color(0xFF3A3A3F),
    inset: Color(0xFF1C1C1E),
    blockOff: Color(0xFF3A3A3F),
    blockOn: Color(0xFFFFFFFF),
    press: Color(0xFF3A3A3F),
  );

  static MuseFlight forBrightness(Brightness b) => b == Brightness.dark ? darkTokens : light;

  /// 当前主题是飞行仪表台时返回它的令牌，经典主题返回 null。
  static MuseFlight? of(BuildContext context) => Theme.of(context).extension<MuseFlight>();

  /// 舞台底：线性渐变（禁用径向 / 扫描渐变）
  LinearGradient get stage => LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [stageTop, stageBottom], stops: const [0, 0.45]);

  /// 延迟分级的状态色：可用绿 / 偏慢黄 / 超时红；没测过 = null（安静样式）
  static Color? stateOf(int level) => switch (level) {
    0 => ok,
    1 => caution,
    2 => alert,
    _ => null,
  };

  static Color onStateOf(Color fill) => fill == caution ? onCaution : onState;

  @override
  MuseFlight copyWith() => this;

  @override
  MuseFlight lerp(MuseFlight? other, double t) {
    if (other == null) return this;
    Color c(Color a, Color b) => Color.lerp(a, b, t)!;
    return MuseFlight(
      dark: t < 0.5 ? dark : other.dark,
      stageTop: c(stageTop, other.stageTop),
      stageBottom: c(stageBottom, other.stageBottom),
      sheet: c(sheet, other.sheet),
      sheetHair: c(sheetHair, other.sheetHair),
      ink: c(ink, other.ink),
      secondary: c(secondary, other.secondary),
      tertiary: c(tertiary, other.tertiary),
      hair: c(hair, other.hair),
      leader: c(leader, other.leader),
      well: c(well, other.well),
      inset: c(inset, other.inset),
      blockOff: c(blockOff, other.blockOff),
      blockOn: c(blockOn, other.blockOn),
      press: c(press, other.press),
    );
  }
}

/// 飞行仪表台给整个应用的 Material 配色：页面 = 舞台底，卡片 = 阅读面，强调 = 墨色（颜色只表示状态），
/// 错误 = 告警红。其余页面套用它即与三张主屏同一套配色、分隔与状态色。
ColorScheme museFlightScheme(Brightness brightness) {
  final f = MuseFlight.forBrightness(brightness);
  final dark = brightness == Brightness.dark;
  return ColorScheme(
    brightness: brightness,
    primary: f.ink,
    onPrimary: f.dark ? const Color(0xFF111114) : const Color(0xFFFFFFFF),
    primaryContainer: f.well,
    onPrimaryContainer: f.ink,
    secondary: f.secondary,
    onSecondary: f.sheet,
    secondaryContainer: f.well,
    onSecondaryContainer: f.ink,
    tertiary: MuseFlight.selected,
    onTertiary: const Color(0xFFFFFFFF),
    error: MuseFlight.alert,
    onError: const Color(0xFFFFFFFF),
    errorContainer: dark ? const Color(0xFF4A2224) : const Color(0xFFFBE3E3),
    onErrorContainer: dark ? const Color(0xFFFFDAD9) : const Color(0xFF5C1214),
    surface: f.stageBottom,
    onSurface: f.ink,
    onSurfaceVariant: f.secondary,
    surfaceContainerLowest: f.sheet,
    surfaceContainerLow: dark ? const Color(0xFF242428) : const Color(0xFFF2F2F5),
    surfaceContainer: dark ? f.sheet : const Color(0xFFECECF0),
    surfaceContainerHigh: dark ? const Color(0xFF333338) : const Color(0xFFE8E8EC),
    surfaceContainerHighest: dark ? f.well : const Color(0xFFE2E2E7),
    surfaceBright: dark ? const Color(0xFF333338) : f.sheet,
    surfaceDim: dark ? const Color(0xFF161618) : const Color(0xFFE6E6EA),
    outline: f.tertiary,
    outlineVariant: f.sheetHair,
    shadow: const Color(0xFF000000),
    scrim: const Color(0xFF000000),
    inverseSurface: dark ? const Color(0xFFF5F5F7) : const Color(0xFF2A2A2E),
    onInverseSurface: dark ? const Color(0xFF111114) : const Color(0xFFFFFFFF),
    inversePrimary: dark ? const Color(0xFF111114) : const Color(0xFFFFFFFF),
    surfaceTint: f.ink,
  );
}

/// 飞行仪表台的尺寸与字阶（iOS pt = Flutter dp）。
abstract final class MuseFlightSize {
  /// 阅读面顶部圆角、面板、统计面板、订阅大卡
  static const sheetRadius = 28.0;
  static const panelRadius = 16.0;
  static const statRadius = 18.0;

  /// 抓手
  static const grabW = 36.0;
  static const grabH = 4.0;

  /// 圆形图标按钮、状态胶囊、筛选片
  static const iconButton = 36.0;
  static const iconGlyph = 18.0;
  /// 胶囊里有中文（可用 / 超时），按全应用「中文不小于 14」放大到 26 高
  static const pill = 26.0;
  static const pillDot = 7.0;
  static const chip = 32.0;

  /// 胶囊左右内边距、点与字的间距、安静样式空心点的圈粗
  static const pillPadH = 10.0;
  static const dotGap = 6.0;
  static const quietRing = 1.5;

  /// 两行条目上 / 下内边距
  static const rowPadTop = 8.0;
  static const rowPadBottom = 10.0;

  /// 标题字距（中文不加，拉丁收紧）
  static const titleTracking = -0.4;
  static const sheetTitleTracking = -0.2;

  /// 两行条目最矮
  static const rowMin = 52.0;

  /// 行内点线：点长 / 间距 / 粗细
  static const leaderDash = 2.0;
  static const leaderGap = 2.0;
  static const leaderStroke = 1.0;
  static const leaderMin = 12.0;

  /// 首页刻度盘：0–300 ms 半圆，每 10 ms 一格；半径随宽度，最大
  static const dialMaxMs = 300;
  static const dialStepMs = 10;
  static const dialMaxWidth = 358.0;
  static const dialTickMajor = 9.0;
  static const dialTickMinor = 5.0;
  static const dialArc = 2.5;
  static const dialLabelGap = 14.0;
  /// 刻度数字、亮点旁的延迟；1.40.0 全局去小字：12 / 13 → 14
  static const dialLabelSize = 14.0;
  static const dialValueSize = 14.0;

  /// 在线亮点：实心 6 + 白圈 2，外面两层渐淡（9 / 12，透明度 22% / 12%）
  static const dotCore = 6.0;
  static const dotRing = 2.0;
  static const dotGlow1 = 9.0;
  static const dotGlow2 = 12.0;
  static const dotGlow1Alpha = 0.22;
  static const dotGlow2Alpha = 0.12;

  /// 连接钮：外圈 / 内圈
  static const powerOuter = 110.0;
  static const powerInner = 96.0;
  static const powerGlyph = 26.0;

  /// 时长大字、单位
  static const countdown = 44.0;
  static const countdownUnit = 18.0;
  static const countdownTracking = -1.2;

  /// 大数（订阅剩余）与单位
  static const figure = 44.0;
  static const figureUnit = 18.0;

  /// 标题 / 面板标题 / 行值 / 眉标 / 胶囊字
  static const title = 24.0;
  static const sheetTitle = 18.0;
  static const rowValue = 15.0;
  /// 眉标里有中文，按全应用「中文不小于 14」（原稿 11 / 10）；中文不加字距
  static const eyebrow = 14.0;
  static const pillText = 14.0;
  static const eyebrowTracking = 0.0;

  /// 流量块：每格宽 / 高 / 圆角 / 间距、格数
  static const blockW = 10.0;
  static const blockH = 6.0;
  static const blockRadius = 2.0;
  static const blockGap = 3.0;
  static const blocks = 24;

  /// 阅读面投影（只在阅读面边缘）
  static const sheetShadowLight = [BoxShadow(color: Color(0x14000000), blurRadius: 24, offset: Offset(0, -6))];
  static const sheetShadowDark = [BoxShadow(color: Color(0x3D000000), blurRadius: 24, offset: Offset(0, -6))];
  static List<BoxShadow> sheetShadow(bool dark) => dark ? sheetShadowDark : sheetShadowLight;

  /// 统计面板列数最少的宽度（窄屏大字号时改成两行两列）
  static const statTwoRows = 1.4;

  /// 已隐藏节点的条目（与经典列表同一个淡化程度）
  static const dimmed = 0.55;

  /// 电脑宽窗口：内容列最宽
  static const maxWidth = 640.0;

  /// 线性插值小工具（刻度盘按宽度缩放）
  static double lerp(double a, double b, double t) => lerpDouble(a, b, t)!;
}
