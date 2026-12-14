// 穿云 1.31.0 设计系统「细边仪表」：中性表面阶 + 1 px 细边 + 克制投影 + 实体按键触感。
// 方法来源（只借方法，不引任何 Web 依赖）：中性令牌与统一细边（shadcn/ui 默认基线、Cal.com 的 coss ui），
// 按下下沉与内阴影（Tactile UI 的实体硬件按键），焦点环与键盘可达（Radix Primitives），
// 微交互（bencho.dev），数字滚动 / 状态文字逐字出现（React Bits、Magic UI 的动态文字）。
// 配色名额不变（浅色 / 纯黑 / 暖纸，各自的主题色照旧），只重做每套里的表面层级、边框与投影。
// Part of 穿云 (GPLv3).

import 'package:flutter/material.dart';
import 'package:hiddify/features/muse/widget/muse_motion.dart';

/// 圆角阶（4 的倍数，越外层越大；同一层级同一个圆角）。
abstract final class MuseDSRadius {
  /// 标签、小芯片
  static const xs = 6.0;

  /// 输入框、分段控件里的滑块、小按钮
  static const sm = 8.0;

  /// 分段控件的槽、列表里的小卡
  static const md = 12.0;

  /// 卡片（首页信息卡、节点卡、设置分组）
  static const lg = 16.0;

  /// 底栏、连接条、弹层顶角
  static const xl = 20.0;
}

/// 表面与边框：每套配色自己的中性阶（深色不是浅色的反色）。
/// 页面 < 卡片（凸起）；凹槽（分段控件、输入框、内嵌数值）比卡片低一级；边框是正文色的低透明叠加，
/// 三套配色（含暖纸的棕）都自动跟着色相走。
abstract final class MuseDSBorder {
  /// 细边宽度
  static const width = 1.0;

  /// 浅色：正文色 10% 叠在卡片上（约 #E4E4E7 的明度）
  static const lightAlpha = 0.10;

  /// 深色 / 纯黑：正文色 13%
  static const darkAlpha = 0.13;

  /// 强调一级的边（悬停、凹槽外沿）
  static const strongLight = 0.18;
  static const strongDark = 0.22;

  /// 选中项的主题色描边
  static const selectedAlpha = 0.55;

  /// 选中项的主题色淡底
  static const selectedFill = 0.10;

  /// 焦点环（Radix 式：2 px 实线环 + 2 px 外偏移，主题色 60%）
  static const ringWidth = 2.0;
  static const ringOffset = 2.0;
  static const ringAlpha = 0.60;

  static Color hairline(ColorScheme s, Color over) => Color.alphaBlend(s.onSurface.withValues(alpha: s.brightness == Brightness.dark ? darkAlpha : lightAlpha), over);

  static Color strong(ColorScheme s, Color over) => Color.alphaBlend(s.onSurface.withValues(alpha: s.brightness == Brightness.dark ? strongDark : strongLight), over);

  static Color ring(ColorScheme s) => s.primary.withValues(alpha: ringAlpha);
}

/// 投影阶。内容卡片只有细边、不投影；浮在内容上的东西（底栏、连接条、菜单、弹层）才投影。
/// 深色主题投影几乎看不见，层级靠更亮的表面 + 细边（refero：深色独立中性阶）。
abstract final class MuseDSShadow {
  /// 浮条（底栏、连接条）：0 1 2 黑 5% + 0 4 12 黑 6%（贴近的两条浮条叠在一起时影子不连成一道灰带）
  static const floatLight = [
    BoxShadow(color: Color(0x0D000000), blurRadius: 2, offset: Offset(0, 1)),
    BoxShadow(color: Color(0x0F000000), blurRadius: 12, offset: Offset(0, 4)),
  ];

  /// 深色浮条：只要一圈压暗的晕（把条和后面滚过的内容分开），不发光
  static const floatDark = [BoxShadow(color: Color(0x99000000), blurRadius: 16, offset: Offset(0, 6))];

  static List<BoxShadow> float(bool dark) => dark ? floatDark : floatLight;

  /// 实体按键「抬起」：底边一道 1 px 的硬影 + 柔影（Tactile：键帽有厚度）
  static List<BoxShadow> key(bool dark) => dark
      ? const [BoxShadow(color: Color(0x80000000), blurRadius: 0, offset: Offset(0, 1)), BoxShadow(color: Color(0x66000000), blurRadius: 6, offset: Offset(0, 2))]
      : const [BoxShadow(color: Color(0x24000000), blurRadius: 0, offset: Offset(0, 1)), BoxShadow(color: Color(0x1A000000), blurRadius: 6, offset: Offset(0, 2))];

  /// 按下 / 凹槽的内阴影：顶边往下渐隐的一层暗（Flutter 没有 inset 阴影，用前景渐变画）
  static LinearGradient inset(bool dark, [double strength = 1]) => LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    stops: const [0, 0.45],
    colors: [Color.fromRGBO(0, 0, 0, (dark ? 0.45 : 0.14) * strength), const Color(0x00000000)],
  );

  /// 键帽顶边的高光（浅色才有；深色键帽顶边一道 6% 白）
  static Color keyHighlight(bool dark) => dark ? const Color(0x0FFFFFFF) : const Color(0x59FFFFFF);
}

/// 触感：按下下沉（缩 0.97 + 下移 1 dp + 内阴影），松开弹回；弹簧从当前值接续，可打断。
abstract final class MuseDSPress {
  static const scale = 0.97;
  static const sink = 1.0;
  static const down = MusePress.down;
  static const up = MuseSpring.snap;
}

/// 数字：Inter 600 等宽数字，大数字字距略收（中文不收字距）。
abstract final class MuseDSNumber {
  static const letterSpacing = -0.2;
}
