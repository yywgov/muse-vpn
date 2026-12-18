// 穿云 1.34.0 UI 重构（A 玻璃液态 × D 车站翻牌）的令牌：出发板（伪玻璃 + 翻牌字）、Inlet 液态选中块、
// Glass Tabs 透镜滑块。颜色都从当前配色推出（浅色 / 纯黑 / 暖纸），不新增主题色。
// Part of 穿云 (GPLv3).

import 'package:flutter/material.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_color.dart';

/// 出发板的尺寸、动效与颜色。
abstract final class MuseBoard {
  // ---- 翻牌片尺寸（逻辑像素，跟系统字号最多到 [maxScale]）
  /// 出口城市：一个字一片
  static const cityW = 40.0;
  static const cityH = 48.0;
  static const cityFont = 28.0;
  static const cityGap = 4.0;

  /// 城市至少几片（两个字的城市后面留一片空白，像车站翻牌）
  static const cityMin = 3;

  /// 城市最多几个字（再长的只显示前几个，读屏仍读全名）
  static const cityMax = 4;

  /// 延迟数字：一位一片
  static const delayW = 26.0;
  static const delayH = 36.0;
  static const delayFont = 22.0;
  static const delayGap = 3.0;

  /// 延迟至少几位（不足的位是空片，数字靠右）
  static const delayDigits = 3;

  /// 节点名 / 协议 / 时长这一档的小片
  static const smallH = 28.0;
  static const smallW = 17.0;
  static const smallFont = 15.0;
  static const smallGap = 2.0;

  /// 状态行里的时长：一位一片
  static const timeW = 15.0;
  static const timeH = 24.0;
  static const timeFont = 14.0;
  static const timeGap = 2.0;

  /// 时长里冒号那一片的宽度比例
  static const narrowShare = 0.5;

  /// 翻牌片圆角
  static const tileRadius = 6.0;

  /// 中缝粗细（小片更细）
  static const splitLine = 1.2;
  static const splitLineSmall = 0.8;

  /// 片高至少多少才画两侧铰链（时长那排小片不画，免得像一串短横）
  static const hingeMinH = 30.0;

  /// 两侧铰链的宽高
  static const hingeW = 1.6;
  static const hingeH = 5.0;

  /// 字比中线略低一点（翻牌字的视觉中心）
  static const inkDrop = 0.01;

  /// 整条翻牌（节点名）左右内边距
  static const stripPad = 8.0;

  /// 翻牌行左侧小标题宽度（节点 / 协议）
  static const labelW = 48.0;

  /// 1.35.0 出发板 ⇅ 值框的高度
  static const pickH = 44.0;

  /// 1.35.0：⇅ 值框里名字的光学配平——headline 档（MuseSans + 思源黑体回退）汉字墨迹在行框里偏上约 0.6，
  /// 顶上补 1.0 让墨迹中心落在框的中线（v1310_center_test 真字体 412×915、2.2 倍实测，≤ 0.5）。
  static const pickNameBalance = 1.0;

  /// 系统字号最多跟到多少倍（再大就整组缩放，不溢出）
  static const maxScale = 1.3;

  /// 1.35.0 节点卡右下角的延迟翻牌（一位一格）
  static const cardDelayW = 15.0;
  static const cardDelayH = 24.0;
  static const cardDelayFont = 15.0;

  /// 出发板翻牌区的内边距
  static const padTop = 4.0;
  static const padBottom = 16.0;
  static const rowGap = 10.0;
  static const sectionGap = 14.0;

  // ---- 动效（只在值变了时播一次）
  /// 一片翻完（上半片落下 + 下半片展开）
  static const flap = Duration(milliseconds: 300);

  /// 相邻两片的错峰
  static const stagger = Duration(milliseconds: 45);

  /// 一组翻牌最长（超过就压缩错峰）
  static const flapMax = Duration(milliseconds: 600);

  /// 落下中的那半片压暗多少（受光变化）
  static const fallShade = 0.28;
  static const riseShade = 0.22;

  /// 上半片略亮、下半片略暗
  static const topLight = 0.035;
  static const bottomDark = 0.10;

  // ---- 颜色
  /// 翻牌片底：浅色 / 暖纸 = 正文色淡底；深色 = 白色淡底（都叠在板面上）
  /// 1.35.0：翻页钟格是实体卡片——浅色 = 近白卡（比板面略灰一点）；深色 = 深灰卡（比板面亮一档）
  static Color tile(ColorScheme s, Color board) =>
      Color.alphaBlend((s.brightness == Brightness.dark ? MusePalette.white : s.onSurface).withValues(alpha: s.brightness == Brightness.dark ? 0.11 : 0.05), board);

  /// 翻牌字
  static Color ink(ColorScheme s) => s.onSurface;

  /// 中缝：1.35.0 翻页钟的暗缝（板面色再压暗一点，深浅色都看得出两片）
  static Color split(ColorScheme s, Color board) =>
      Color.alphaBlend(MusePalette.black.withValues(alpha: s.brightness == Brightness.dark ? 0.55 : 0.16), board);

  /// 中缝下方的细高光
  static Color shine(ColorScheme s) => MusePalette.white.withValues(alpha: s.brightness == Brightness.dark ? 0.06 : 0.7);

  /// 格子底下的实体按键投影（硬影色；柔影按 [keySoftShare] 取它的一部分）
  static Color keyShadow(ColorScheme s) => MusePalette.black.withValues(alpha: s.brightness == Brightness.dark ? 0.55 : 0.12);

  /// 硬影下移、柔影下移与模糊、柔影浓度占硬影的比例
  static const keyDrop = 1.0;
  static const keySoftDrop = 2.0;
  static const keyBlur = 2.0;
  static const keySoftShare = 0.6;

  /// 中缝下高光线粗细
  static const shineLine = 0.6;

  /// 翻落时的透视强度（按格高归一：setEntry(3, 2, perspective / 高)）
  static const perspective = 0.9;

  /// 反色面上翻牌格底的叠色浓度
  static const inverseTile = 0.12;

  /// 铰链：正文色淡
  static Color hinge(ColorScheme s) => s.onSurface.withValues(alpha: s.brightness == Brightness.dark ? 0.30 : 0.22);

  // ---- 伪玻璃板面（不用 BackdropFilter：安卓上大面积模糊太费电）
  /// 板面上沿 / 下沿颜色：浅色 = 卡片色上沿提亮；深色 = 卡片色 + 一点白 / 主题色
  static Color glassTop(ColorScheme s, Color card) => s.brightness == Brightness.dark
      ? Color.alphaBlend(MusePalette.white.withValues(alpha: 0.05), Color.alphaBlend(s.primary.withValues(alpha: 0.05), card))
      : Color.alphaBlend(MusePalette.white.withValues(alpha: 0.7), card);

  static Color glassBottom(ColorScheme s, Color card) =>
      s.brightness == Brightness.dark ? Color.alphaBlend(s.primary.withValues(alpha: 0.03), card) : Color.alphaBlend(s.primary.withValues(alpha: 0.025), card);

  /// 板面的渐变（上亮下暗）
  static LinearGradient glass(ColorScheme s, Color card) => LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [glassTop(s, card), glassBottom(s, card)]);

  /// 顶边高光带（画在前景，最上面 [highlightH] 由亮到无）
  static const highlightH = 28.0;
  static LinearGradient highlight(ColorScheme s) => LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [
      MusePalette.white.withValues(alpha: s.brightness == Brightness.dark ? 0.07 : 0.55),
      MusePalette.white.withValues(alpha: 0),
    ],
  );

  /// 玻璃板的浮起投影：浅色两层柔影；深色一圈压暗
  static List<BoxShadow> shadow(bool dark) => dark
      ? const [BoxShadow(color: Color(0x80000000), offset: Offset(0, 8), blurRadius: 22)]
      : const [BoxShadow(color: Color(0x0D101828), offset: Offset(0, 1), blurRadius: 3), BoxShadow(color: Color(0x12101828), offset: Offset(0, 10), blurRadius: 24, spreadRadius: -6)];

  /// 换乘行
  static const transferRow = 52.0;
  static const transferDelayW = 52.0;
  static const transferMax = 3;

  /// 换乘行放得下协议小标签的最小宽度（按系统字号放大）
  static const transferTagRoom = 300.0;
}

/// 1.35.0 拟物导航栏（手机浮条底栏、电脑侧栏同一套，设计规格 §3.4）：栏是凸起的卡片面（纯色，不再是主题色深玻璃
/// 与两段渐变），选中格是栏里压下去的一块凹槽（内阴影 + 很淡的主题色），选中字用主题字色。
/// 选中块是一整块圆角凹槽、不再从栏边用凹角接进来，1.34 Inlet 凹角断裂 / 色差的问题随之消失。
abstract final class MuseNavBar {
  /// 栏面：卡片色（实色）
  static Color bar(ColorScheme s) => MuseSurface.card.color(s);

  /// 栏上未选中的字 / 图标
  static Color onBar(ColorScheme s) => s.onSurfaceVariant;

  /// 凹槽底：浅色比栏低两级（凹槽阶），深色比栏暗（近页面色）；叠很淡的主题色
  static const cellTint = 0.06;
  static Color cell(ColorScheme s) {
    final base = s.brightness == Brightness.dark ? s.surfaceContainerLow : MuseSurface.inset.color(s);
    return Color.alphaBlend(s.primary.withValues(alpha: cellTint), base);
  }

  /// 选中字 / 图标：主题字色；在凹槽底上对比度不足 [minContrast] 时朝正文色加深到够为止（浅色主题）
  static Color onCell(ColorScheme s) {
    final bg = cell(s);
    final a = s.accentText;
    if (museContrast(a, bg) >= minContrast) return a;
    for (var t = 0.1; t < 1; t += 0.1) {
      final c = Color.lerp(a, s.onSurface, t)!;
      if (museContrast(c, bg) >= minContrast) return c;
    }
    return s.onSurface;
  }

  /// 栏字的最低对比度
  static const minContrast = 4.5;
}

/// Inlet 液态选中块（1.34 手机浮条底栏、电脑侧栏；1.35.0 起导航栏改用 [MuseNavBar]，这里只留路径与颜色函数）。
abstract final class MuseInlet {
  /// 选中块与栏边相接处的凹角半径
  static const fillet = 9.0;

  /// 侧栏的凹角半径
  static const sideFillet = 12.0;

  /// 换栏时前缘按速度往前多伸出去（一格宽的比例，速度满档时）
  static const lead = 0.38;

  /// 格子被选中块盖住多少的换算：离选中块位置 [coverIn] 格以内全盖、[coverOut] 格以外不盖（字色在这一段里过渡）
  static const coverIn = 0.35;
  static const coverOut = 0.65;

  /// 栏上未选中的字 / 图标：白色不透明度
  static const onBarAlpha = 0.86;

  /// 栏的顶边高光带
  static const sheen = 0.16;

  /// 栏的亮细边
  static const edgeAlphaDark = 0.14;
  static const edgeAlphaLight = 0.22;

  /// 选中块底：页面色上叠很淡的主题色（浅色页面上也读得出是一块）
  static const tabTint = 0.06;

  /// 栏字的最低对比度（13 号字，按正文要求）
  static const minContrast = 4.6;

  /// 主题色压暗的起点：浅色 18%、深色 62%（效果图 A 的取值），不够对比度再往黑里压
  static const darkenLight = 0.18;
  static const darkenDark = 0.62;

  /// 栏底色：主题色往黑里压，直到 [onBar] 对它 ≥ [minContrast]
  static Color bar(ColorScheme s) {
    final dark = s.brightness == Brightness.dark;
    var t = dark ? darkenDark : darkenLight;
    var c = Color.lerp(s.primary, MusePalette.black, t)!;
    while (t < 0.95 && museContrast(Color.alphaBlend(MusePalette.white.withValues(alpha: onBarAlpha), c), c) < minContrast) {
      t += 0.02;
      c = Color.lerp(s.primary, MusePalette.black, t)!;
    }
    return c;
  }

  /// 栏上未选中的字 / 图标颜色（白，按 [onBarAlpha] 叠在栏底上，实色）
  static Color onBar(ColorScheme s) => Color.alphaBlend(MusePalette.white.withValues(alpha: onBarAlpha), bar(s));

  /// 选中块的底色（页面色 + 很淡的主题色，实色）
  static Color tab(ColorScheme s, Color page) => Color.alphaBlend(s.primary.withValues(alpha: tabTint), page);

  /// 栏的亮细边
  static Color edge(ColorScheme s) => MusePalette.white.withValues(alpha: s.brightness == Brightness.dark ? edgeAlphaDark : edgeAlphaLight);

  /// 栏的浮起投影
  static const shadowBlur = 10.0;
  static const shadowDy = 6.0;
  static double shadowAlpha(bool dark) => dark ? 0.55 : 0.16;
}

/// Glass Tabs 透镜滑块（MuseSegmented）。
abstract final class MuseGlassTabs {
  /// 速度满档时横向拉长 / 纵向挤扁
  static const stretch = 0.22;
  static const squash = 0.12;

  /// 多快算满档（段 / 秒）
  static const fullSpeed = 9.0;

  /// 停下时的一次轻弹
  static const land = Duration(milliseconds: 160);
  static const landX = 0.04;
  static const landY = 0.03;

  /// 经过的字放大
  static const magnify = 0.06;

  /// 透镜内圈主题色细环（向内描边，不用径向渐变）
  static const rimLight = 0.14;
  static const rimDark = 0.24;
  static const rimWidth = 1.5;

  /// 顶边高光
  static const sheenLight = 0.55;
  static const sheenDark = 0.08;
}

/// 1.35.1 选中节点卡（「反色面」）的颜色跟随配色（用户 12-18：浅色模式下翻牌仍是黑色）：
/// 浅色 = 浅底深字（卡片色叠一层很淡的主题色，翻牌格也是浅格深字）；深色 = 保持 1.35.0 的反色面（浅卡深字）。
/// 正文、次要字、翻牌字对各自的底都 ≥ [minContrast]（v1351_test 守住）。
abstract final class MuseSelectedFace {
  /// 浅色下选中卡叠的主题色浓度
  static const tint = 0.12;

  /// 深色反色面上次要文字的透明度（同 1.35.0）
  static const inverseSecondary = 0.72;

  /// 文字最低对比度
  static const minContrast = 4.5;

  static bool _dark(ColorScheme s) => s.brightness == Brightness.dark;

  /// 卡底
  static Color bg(ColorScheme s, Color card) => _dark(s) ? s.inverseSurface : Color.alphaBlend(s.primary.withValues(alpha: tint), card);

  /// 主文字
  static Color ink(ColorScheme s) => _dark(s) ? s.onInverseSurface : s.onSurface;

  /// 次要文字（国家、ⓘ）
  static Color ink2(ColorScheme s) => _dark(s) ? s.onInverseSurface.withValues(alpha: inverseSecondary) : s.onSurfaceVariant;
}
