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

/// 1.35.0 锤子式拟物阴影令牌（设计规格 §1.3）：实体凸起 / 实体按键 / 凹陷 / 浮起。
/// 投影一律用圆角矩形 BoxShadow（解析式快路径，软件渲染也轻）垫在形状下面；不用径向 / 扫描渐变。
abstract final class MuseRelief {
  /// 凸起卡（卡片、出发板、节点卡、分组、底栏）：贴边 1 px 硬影 + 0 6 16 柔影
  static const raisedLight = [
    BoxShadow(color: Color(0x0F000000), offset: Offset(0, 1)),
    BoxShadow(color: Color(0x14000000), offset: Offset(0, 6), blurRadius: 16, spreadRadius: -2),
  ];
  static const raisedDark = [
    BoxShadow(color: Color(0x99000000), offset: Offset(0, 1)),
    BoxShadow(color: Color(0x80000000), offset: Offset(0, 6), blurRadius: 16, spreadRadius: -2),
  ];

  static List<BoxShadow> raised(bool dark) => dark ? raisedDark : raisedLight;

  /// 实体按键（翻牌格、连接键、⇅ 切换钮）：凸起收紧
  static List<BoxShadow> key(bool dark) => MuseDSShadow.key(dark);

  /// 浮起（菜单、弹层）
  static List<BoxShadow> float(bool dark) => MuseDSShadow.float(dark);

  /// 弹窗 / 底部表单 / 弹出菜单（Material 面）的浮起：高度与投影色（与 [float] 同一层级，深色压暗更多）
  static const floatElevation = 6.0;
  static Color floatShadowColor(bool dark) => dark ? const Color(0xCC000000) : const Color(0x33000000);

  /// 凸起面顶边 1 px 高光线：浅色白 70%、深色白 6%
  static Color topHighlight(bool dark) => dark ? const Color(0x0FFFFFFF) : const Color(0xB3FFFFFF);

  /// 凹陷（按下、凹槽、选中底栏格）：内阴影颜色（顶边最浓）
  static Color pressedShade(bool dark) => dark ? const Color(0x8C000000) : const Color(0x26000000);

  /// 凹陷底边的反光线（浅色白 80%、深色白 5%）
  static Color pressedLip(bool dark) => dark ? const Color(0x0DFFFFFF) : const Color(0xCCFFFFFF);

  /// 内阴影的模糊与下移
  static const pressedBlur = 2.5;
  static const pressedDrop = 1.5;

  /// 凹陷的前景渐变（给 BoxDecoration 用；与 [MuseDSShadow.inset] 同一套）
  static LinearGradient pressed(bool dark, [double strength = 1]) => MuseDSShadow.inset(dark, strength);

  /// 在 [path] 里画内阴影（凹陷）：路径内裁剪，沿轮廓下移描一圈模糊暗边，底边一道反光。
  static void paintPressed(Canvas canvas, Path path, Rect bounds, bool dark) {
    canvas.save();
    canvas.clipPath(path);
    canvas.drawPath(
      path.shift(const Offset(0, pressedDrop)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = pressedBlur * 2
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, pressedBlur)
        ..color = pressedShade(dark),
    );
    canvas.restore();
  }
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
