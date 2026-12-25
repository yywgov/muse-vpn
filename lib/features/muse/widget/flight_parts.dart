// 穿云 1.39.0 飞行仪表台的小部件：字阶、状态胶囊、点线、在线亮点、圆形图标钮、阅读面、两行条目。
// 首页、节点列表、订阅弹层共用。颜色与尺寸全取 muse_tokens_flight.dart；没有常驻动画（亮点是静态的三层渐淡圆）。
// Part of 穿云 (GPLv3).

import 'package:flutter/material.dart' hide Text;
import 'package:hiddify/core/localization/zh_text.dart';
import 'package:hiddify/features/muse/widget/muse_floor_fit.dart';
import 'package:hiddify/features/muse/logic/latency.dart';
import 'package:hiddify/features/muse/logic/latency_cache.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_flight.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_shape.dart';

/// 飞行仪表台的字阶。中文不小于 14（全应用规则），数字一律等宽。
abstract final class MuseFlightType {
  static TextStyle _base(double size, double line, FontWeight w, Color c, {double tracking = 0}) => TextStyle(
    fontSize: size,
    height: line / size,
    fontWeight: w,
    color: c,
    letterSpacing: tracking,
    fontFeatures: MuseType.tabular,
    leadingDistribution: TextLeadingDistribution.even,
  );

  /// 眉标（一行小标签：地区 · 协议 · 稳定度）
  static TextStyle eyebrow(MuseFlight f) => _base(MuseFlightSize.eyebrow, MuseSpace.s16 + MuseSpace.s4, FontWeight.w400, f.tertiary, tracking: MuseFlightSize.eyebrowTracking);

  /// 屏幕标题（当前节点、订阅名）
  static TextStyle title(MuseFlight f) => _base(MuseFlightSize.title, MuseSpace.s24 + MuseSpace.s4, FontWeight.w600, f.ink, tracking: MuseFlightSize.titleTracking);

  /// 面板标题（当前节点 / 换乘 / 地区）
  static TextStyle sheetTitle(MuseFlight f) => _base(MuseFlightSize.sheetTitle, MuseSpace.s24, FontWeight.w600, f.ink, tracking: MuseFlightSize.sheetTitleTracking);

  /// 行值（节点名、数值）
  static TextStyle rowValue(MuseFlight f, {Color? color, FontWeight weight = FontWeight.w600}) => _base(MuseFlightSize.rowValue, MuseSpace.s16 + MuseSpace.s4, weight, color ?? f.ink);

  /// 次要信息
  static TextStyle meta(MuseFlight f, {Color? color}) => _base(MuseFlightSize.eyebrow, MuseSpace.s16 + MuseSpace.s4, FontWeight.w400, color ?? f.secondary);

  /// 纯数字 / 拉丁（Inter，等宽数字）
  static TextStyle digits(double size, FontWeight w, Color c, {double tracking = 0}) =>
      _base(size, size, w, c, tracking: tracking).copyWith(fontFamily: MuseFont.family, fontFamilyFallback: MuseFont.fallback);
}

/// 状态胶囊：实心（绿 / 黄 / 红）+ 白点 + 字；[fill] 为 null 时是安静样式（空心点 + 次要字，没有底）。
class MuseFlightPill extends StatelessWidget {
  const MuseFlightPill({super.key, required this.label, this.fill});

  final String label;
  final Color? fill;

  @override
  Widget build(BuildContext context) {
    final f = MuseFlight.of(context) ?? MuseFlight.light;
    final fill = this.fill;
    if (fill == null) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: MuseSize.dot,
            height: MuseSize.dot,
            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: f.tertiary, width: MuseFlightSize.quietRing)),
          ),
          const SizedBox(width: MuseFlightSize.dotGap),
          Text(label, maxLines: 1, style: MuseFlightType.meta(f)),
        ],
      );
    }
    final on = MuseFlight.onStateOf(fill);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: MuseFlightSize.pill),
      child: DecoratedBox(
        decoration: ShapeDecoration(color: fill, shape: MuseShape.full),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: MuseFlightSize.pillPadH),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(width: MuseFlightSize.pillDot, height: MuseFlightSize.pillDot, decoration: BoxDecoration(color: on, shape: BoxShape.circle)),
              const SizedBox(width: MuseFlightSize.dotGap),
              Text(label, maxLines: 1, style: MuseFlightType.digits(MuseFlightSize.pillText, FontWeight.w600, on).copyWith(fontFamilyFallback: MuseFont.fallback)),
            ],
          ),
        ),
      ),
    );
  }
}

/// 一个节点的延迟胶囊：实测 → 按分级上色的「68 ms」；超时 → 红「超时」；测试中 / 只有旧结果 / 没测过 → 安静样式。
Widget museFlightDelayPill(MuseDelayView view) => switch (view.kind) {
  MuseDelayKind.live => MuseFlightPill(label: '${view.delay} ms', fill: MuseFlight.stateOf(museLatencyLevel(view.delay).index)),
  MuseDelayKind.timeout => const MuseFlightPill(label: '超时', fill: MuseFlight.alert),
  MuseDelayKind.pending => const MuseFlightPill(label: '测试中'),
  MuseDelayKind.cached => MuseFlightPill(label: '${view.delay} ms'),
  _ => const MuseFlightPill(label: '未测'),
};

/// 名字后面的点线（点长 2、间距 2），一直铺到右侧的值。
class MuseFlightLeader extends StatelessWidget {
  const MuseFlightLeader({super.key});

  @override
  Widget build(BuildContext context) {
    final f = MuseFlight.of(context) ?? MuseFlight.light;
    return SizedBox(height: MuseFlightSize.leaderStroke, child: CustomPaint(painter: _LeaderPainter(f.leader)));
  }
}

class _LeaderPainter extends CustomPainter {
  _LeaderPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = MuseFlightSize.leaderStroke;
    final y = size.height / 2;
    for (var x = 0.0; x < size.width; x += MuseFlightSize.leaderDash + MuseFlightSize.leaderGap) {
      canvas.drawLine(Offset(x, y), Offset((x + MuseFlightSize.leaderDash).clamp(0, size.width), y), p);
    }
  }

  @override
  bool shouldRepaint(_LeaderPainter old) => old.color != color;
}

/// 名字 + 点线：名字最宽到「总宽 − 最短点线」，放不下时省略；剩下的宽度都给点线。
class MuseFlightNameLeader extends StatelessWidget {
  const MuseFlightNameLeader({super.key, required this.name, this.style, this.nameKey});

  final String name;
  final TextStyle? style;
  final Key? nameKey;

  @override
  Widget build(BuildContext context) {
    final f = MuseFlight.of(context) ?? MuseFlight.light;
    return LayoutBuilder(
      builder: (context, box) {
        final maxName = (box.maxWidth - MuseFlightSize.leaderMin - MuseSpace.s16).clamp(0.0, double.infinity);
        return Row(
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxName),
              // 1.40.0：窄屏大字号一行放不下时折两行（字不缩小、不省略），超长名字最后才省略
              child: Text(name, key: nameKey, maxLines: museLargeTextScale(context) ? 3 : 2, overflow: TextOverflow.ellipsis, style: style ?? MuseFlightType.rowValue(f)),
            ),
            const SizedBox(width: MuseSpace.s8),
            const Expanded(child: MuseFlightLeader()),
            const SizedBox(width: MuseSpace.s8),
          ],
        );
      },
    );
  }
}

/// 在线亮点：实心圆 + 白圈，外面两层渐淡的同心圆当光晕（不用径向渐变）。
class MuseFlightLiveDot extends StatelessWidget {
  const MuseFlightLiveDot({super.key, this.color = MuseFlight.ok});

  final Color color;

  static const extent = MuseFlightSize.dotGlow2 * 2;

  @override
  Widget build(BuildContext context) => SizedBox.square(dimension: extent, child: CustomPaint(painter: MuseFlightDotPainter(color)));
}

/// 画一个在线亮点（刻度盘上也用）。
class MuseFlightDotPainter extends CustomPainter {
  MuseFlightDotPainter(this.color, {this.at});

  final Color color;

  /// 圆心；null = 画布中心
  final Offset? at;

  static void draw(Canvas canvas, Offset c, Color color) {
    canvas.drawCircle(c, MuseFlightSize.dotGlow2, Paint()..color = color.withValues(alpha: MuseFlightSize.dotGlow2Alpha));
    canvas.drawCircle(c, MuseFlightSize.dotGlow1, Paint()..color = color.withValues(alpha: MuseFlightSize.dotGlow1Alpha));
    canvas.drawCircle(c, MuseFlightSize.dotCore + MuseFlightSize.dotRing / 2, Paint()..color = MuseFlight.ring);
    canvas.drawCircle(c, MuseFlightSize.dotCore - MuseFlightSize.dotRing / 2, Paint()..color = color);
  }

  @override
  void paint(Canvas canvas, Size size) => draw(canvas, at ?? size.center(Offset.zero), color);

  @override
  bool shouldRepaint(MuseFlightDotPainter old) => old.color != color || old.at != at;
}

/// 36 圆形图标钮（细线圈），点击区域 48。
class MuseFlightCircleButton extends StatelessWidget {
  const MuseFlightCircleButton({super.key, required this.icon, required this.tooltip, required this.onPressed, this.child});

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  /// 代替图标（例如带角标的图标）
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final f = MuseFlight.of(context) ?? MuseFlight.light;
    return Tooltip(
      message: museZh(tooltip),
      child: Semantics(
        button: true,
        label: museZh(tooltip),
        excludeSemantics: true,
        child: InkResponse(
          onTap: onPressed,
          radius: MuseSize.minTap / 2,
          child: SizedBox.square(
            dimension: MuseSize.minTap,
            child: Center(
              child: Container(
                width: MuseFlightSize.iconButton,
                height: MuseFlightSize.iconButton,
                decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: f.hair, width: MuseSize.hairline)),
                child: child ?? Icon(icon, size: MuseFlightSize.iconGlyph, color: onPressed == null ? f.tertiary : f.ink),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 阅读面：顶部 28 圆角、只在边缘有投影、上方一个抓手（装饰）。
class MuseFlightSheet extends StatelessWidget {
  const MuseFlightSheet({super.key, required this.child, this.grab = true, this.expand = false, this.padding = const EdgeInsets.symmetric(horizontal: MuseSpace.s16)});

  final Widget child;
  final bool grab;

  /// 占满父级给的高度（child 放进 Expanded，节点列表用）
  final bool expand;
  final EdgeInsetsGeometry padding;

  static const radius = BorderRadius.vertical(top: Radius.circular(MuseFlightSize.sheetRadius));

  @override
  Widget build(BuildContext context) {
    final f = MuseFlight.of(context) ?? MuseFlight.light;
    return DecoratedBox(
      decoration: BoxDecoration(color: f.sheet, borderRadius: radius, boxShadow: MuseFlightSize.sheetShadow(f.dark)),
      child: Padding(
        padding: padding,
        child: Column(
          mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (grab)
              Center(
                child: Container(
                  margin: const EdgeInsets.only(top: MuseSpace.s8),
                  width: MuseFlightSize.grabW,
                  height: MuseFlightSize.grabH,
                  decoration: ShapeDecoration(color: f.sheetHair, shape: MuseShape.full),
                ),
              ),
            if (expand) Expanded(child: child) else child,
          ],
        ),
      ),
    );
  }
}

/// 面板标题：左边大标题，右边同一基线一段次要信息（可点）。
class MuseFlightHeading extends StatelessWidget {
  const MuseFlightHeading({super.key, required this.title, this.meta, this.onMetaTap, this.metaKey, this.top = MuseSpace.s16});

  final String title;
  final String? meta;
  final VoidCallback? onMetaTap;
  final Key? metaKey;
  final double top;

  @override
  Widget build(BuildContext context) {
    final f = MuseFlight.of(context) ?? MuseFlight.light;
    final m = meta;
    return Padding(
      padding: EdgeInsets.only(top: top, bottom: MuseSpace.s4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(title, maxLines: 1, style: MuseFlightType.sheetTitle(f)),
          const SizedBox(width: MuseSpace.s12),
          if (m != null && m.isNotEmpty)
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: InkWell(
                  key: metaKey,
                  onTap: onMetaTap,
                  borderRadius: MuseRadius.smallAll,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: onMetaTap == null ? 0 : MuseSize.minTap),
                    child: Align(
                      widthFactor: 1,
                      alignment: AlignmentDirectional.centerEnd,
                      child: Text(m, maxLines: 1, overflow: TextOverflow.ellipsis, style: MuseFlightType.meta(f, color: f.tertiary)),
                    ),
                  ),
                ),
              ),
            )
          else
            const Spacer(),
        ],
      ),
    );
  }
}

/// 两行条目：上面一行眉标，下面「[leading] 名字 ······ [trailing]」；下沿 0.5 细线，最矮 52。
class MuseFlightRow extends StatelessWidget {
  const MuseFlightRow({
    super.key,
    required this.label,
    required this.name,
    this.labelColor,
    this.leading,
    this.trailing = const [],
    this.onTap,
    this.onLongPress,
    this.semantics,
    this.divider = true,
    this.nameKey,
    this.nameFlex = 1,
  });

  /// 名字 + 点线这一段占几份（右边有可伸缩的值时用来让名字多占些）
  final int nameFlex;
  final String label;
  final Color? labelColor;
  final String name;
  final Widget? leading;
  final List<Widget> trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final String? semantics;
  final bool divider;
  final Key? nameKey;

  @override
  Widget build(BuildContext context) {
    final f = MuseFlight.of(context) ?? MuseFlight.light;
    final body = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: MuseFlightSize.rowMin),
      child: DecoratedBox(
        decoration: BoxDecoration(border: divider ? Border(bottom: BorderSide(color: f.sheetHair, width: MuseSize.hairline)) : null),
        child: Padding(
          padding: const EdgeInsets.only(top: MuseFlightSize.rowPadTop, bottom: MuseFlightSize.rowPadBottom),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (label.isNotEmpty) Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, style: MuseFlightType.eyebrow(f).copyWith(color: labelColor)),
              const SizedBox(height: MuseSpace.s4),
              // 1.40.0：系统字号很大（≥ 1.6）时右侧的值（剩余流量、延迟、状态）换到名字下面一行靠右，名字与值都不被省略
              if (trailing.isNotEmpty && museLargeTextScale(context)) ...[
                Row(
                  children: [
                    if (leading != null) ...[leading!, const SizedBox(width: MuseFlightSize.dotGap)],
                    Expanded(child: MuseFlightNameLeader(name: name, nameKey: nameKey)),
                  ],
                ),
                Row(mainAxisAlignment: MainAxisAlignment.end, children: trailing),
              ] else
                Row(
                  children: [
                    if (leading != null) ...[leading!, const SizedBox(width: MuseFlightSize.dotGap)],
                    Expanded(flex: nameFlex, child: MuseFlightNameLeader(name: name, nameKey: nameKey)),
                    ...trailing,
                  ],
                ),
            ],
          ),
        ),
      ),
    );
    return Semantics(
      button: onTap != null,
      label: semantics == null ? null : museZh(semantics!),
      excludeSemantics: semantics != null,
      child: InkWell(onTap: onTap, onLongPress: onLongPress, child: body),
    );
  }
}
