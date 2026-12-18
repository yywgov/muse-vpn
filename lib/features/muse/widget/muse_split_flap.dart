// 穿云 1.34.0 翻牌字（Split-Flap，Flutter 自绘、无依赖）；1.35.0 改成经典翻页钟格 MuseFlipCell（设计规格 §2）：
// 每个字符一块独立圆角卡片（等宽、字符居中），中缝一道暗缝 + 下方一道高光，上片略亮、下片略暗，底下一道实体按键投影。
// 值变了才翻：上半片绕中缝 rotateX（带透视）向下翻落、压暗，过了 90° 后新字的下半片接着落到位，
// 相邻两片错峰 45 ms，整组只播一次、有终点；首次出现、[animate] = false（时长每秒换字）、系统「移除动画」/
// 关闭档都不翻，直接换字。静止时不要帧。
// Part of 穿云 (GPLv3).

import 'dart:math' as math;

import 'package:flutter/material.dart' hide Text;
import 'package:hiddify/core/localization/zh_text.dart';
import 'package:hiddify/features/muse/widget/muse_e2e_flags.dart';
import 'package:hiddify/features/muse/widget/muse_motion.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_board.dart';

/// 翻牌片的颜色。
@immutable
class MuseFlapColors {
  const MuseFlapColors({required this.tile, required this.ink, required this.split, required this.hinge, this.shine = MusePalette.transparent, this.shadow = MusePalette.transparent});

  factory MuseFlapColors.of(ColorScheme s, Color board) => MuseFlapColors(
    tile: MuseBoard.tile(s, board),
    ink: MuseBoard.ink(s),
    split: MuseBoard.split(s, board),
    hinge: MuseBoard.hinge(s),
    shine: MuseBoard.shine(s),
    shadow: MuseBoard.keyShadow(s),
  );

  /// 1.35.0：反色面（选中的节点卡）上的翻牌格——深卡上用浅色格，反之亦然。
  factory MuseFlapColors.inverse(ColorScheme s, Color board) {
    final dark = s.brightness == Brightness.dark;
    final ink = dark ? s.surface : s.inverseSurface;
    final tile = Color.alphaBlend((dark ? MusePalette.black : MusePalette.white).withValues(alpha: MuseBoard.inverseTile), board);
    return MuseFlapColors(tile: tile, ink: dark ? ink : s.onInverseSurface, split: board, hinge: MusePalette.transparent, shine: MusePalette.transparent, shadow: MusePalette.transparent);
  }

  /// 1.35.1：选中节点卡上的翻牌格跟随配色——浅色 = 浅格深字（同普通格），深色 = 反色格（同 1.35.0）。
  factory MuseFlapColors.selected(ColorScheme s, Color board) => s.brightness == Brightness.dark ? MuseFlapColors.inverse(s, board) : MuseFlapColors.of(s, board);

  final Color tile;
  final Color ink;
  final Color split;
  final Color hinge;

  /// 中缝下方的细高光
  final Color shine;

  /// 格子底下的实体按键投影
  final Color shadow;

  @override
  bool operator ==(Object other) =>
      other is MuseFlapColors && other.tile == tile && other.ink == ink && other.split == split && other.hinge == hinge && other.shine == shine && other.shadow == shadow;

  @override
  int get hashCode => Object.hash(tile, ink, split, hinge, shine, shadow);
}

/// 第 [i] 片（共 [n] 片）在整组进度 [t]（0..1）时自己的进度：每片晚 [MuseBoard.stagger]，一片 [MuseBoard.flap]。
double museFlapProgress(double t, int i, int n) {
  final total = museFlapTotal(n).inMicroseconds;
  final stagger = _stagger(n).inMicroseconds;
  final flap = MuseBoard.flap.inMicroseconds;
  return ((t * total - i * stagger) / flap).clamp(0.0, 1.0);
}

Duration _stagger(int n) {
  if (n <= 1) return Duration.zero;
  final room = MuseBoard.flapMax - MuseBoard.flap;
  final want = MuseBoard.stagger * (n - 1);
  return want <= room ? MuseBoard.stagger : room ~/ (n - 1);
}

/// 一组 [n] 片翻完要多久（≤ [MuseBoard.flapMax]）。
Duration museFlapTotal(int n) => MuseBoard.flap + _stagger(n) * math.max(0, n - 1);

/// 1.35.0：全局统一的翻页钟格组件名（首页计时 / 延迟 / 城市 / 协议、节点卡延迟都用它）。
typedef MuseFlipCell = MuseSplitFlap;

/// 1.35.0：字在格里的位置（左上角）。逐字格水平居中、垂直居中后按 [MuseBoard.inkDrop] 微调；整条从左内边距起。
Offset museFlipInkAt({required Size cell, required Size ink, required bool strip}) =>
    Offset(strip ? MuseBoard.stripPad : (cell.width - ink.width) / 2, (cell.height - ink.height) / 2 + cell.height * MuseBoard.inkDrop);

/// 冒号 / 小数点：不是一格，是夹在两格之间的窄字（翻页钟的分隔点）。
bool museFlipSeparator(String c) => c == ':' || c == '.';

/// 翻牌字。[cells] = true：每个字一片（城市、延迟、时长）；false：整条一片（节点名、协议），字太长省略。
class MuseSplitFlap extends StatefulWidget {
  const MuseSplitFlap({
    super.key,
    required this.text,
    required this.colors,
    this.cells = true,
    this.cellWidth = MuseBoard.smallW,
    this.height = MuseBoard.smallH,
    this.fontSize = MuseBoard.smallFont,
    this.gap = MuseBoard.smallGap,
    this.minCells = 0,
    this.alignEnd = false,
    this.animate = true,
    this.semanticsLabel,
  });

  final String text;
  final MuseFlapColors colors;
  final bool cells;
  final double cellWidth;
  final double height;
  final double fontSize;
  final double gap;

  /// 至少几片（不足时补空片；[alignEnd] 时空片在前，数字靠右）
  final int minCells;
  final bool alignEnd;

  /// false：换字不翻（每秒变化的时长）
  final bool animate;

  /// 读屏念的文字（默认 [text]）；翻牌片本身不进读屏树
  final String? semanticsLabel;

  /// 测试用：翻牌动画启动的次数。
  @visibleForTesting
  static int debugFlips = 0;

  /// 测试用：排字（TextPainter.layout）的次数。静止重画不应增加。
  @visibleForTesting
  static int debugTextLayouts = 0;

  /// 测试用：按半片裁剪绘制的次数。只在翻动的那一帧里发生，静止时为 0。
  @visibleForTesting
  static int debugHalfClips = 0;

  @override
  State<MuseSplitFlap> createState() => MuseSplitFlapState();
}

class MuseSplitFlapState extends State<MuseSplitFlap> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, value: 1);
  late List<String> _to = _split(widget);
  late List<String> _from = _to;

  /// 测试用：是否正在翻。
  bool get flipping => _c.isAnimating;

  /// 测试用：现在显示（或正翻向）的字。
  List<String> get shown => _to;

  static List<String> _split(MuseSplitFlap w) {
    if (!w.cells) return [w.text];
    final chars = w.text.characters.toList();
    final pad = math.max(0, w.minCells - chars.length);
    final blanks = List.filled(pad, '');
    return w.alignEnd ? [...blanks, ...chars] : [...chars, ...blanks];
  }

  @override
  void didUpdateWidget(MuseSplitFlap old) {
    super.didUpdateWidget(old);
    var next = _split(widget);
    // 逐字翻牌变短了（洛杉矶 → 东京）：多出来的片翻成空白、留在原位，板面宽度不跳
    if (widget.cells && widget.animate && next.length < _to.length) {
      final blanks = List.filled(_to.length - next.length, '');
      next = widget.alignEnd ? [...blanks, ...next] : [...next, ...blanks];
    }
    if (_same(next, _to)) return;
    final level = museMotionLevel(context);
    // e2e 对照构建（[MuseE2eFlags.lite]）也不翻
    if (!widget.animate || level == MuseMotionLevel.off || MuseE2eFlags.lite) {
      // 不翻：直接换字
      _c.value = 1;
      _from = next;
      _to = next;
      return;
    }
    // 正在翻时又变了：从现在看到的样子接着翻
    final seen = _c.isAnimating ? [for (var i = 0; i < _to.length; i++) museFlapProgress(_c.value, i, _to.length) >= 0.5 ? _to[i] : _from[i]] : _to;
    // 片数变了（香港 → 洛杉矶）：多出来的片从空白翻起，少了的片直接收掉
    _from = [for (var i = 0; i < next.length; i++) i < seen.length ? seen[i] : ''];
    _to = next;
    MuseSplitFlap.debugFlips++;
    _c.duration = museScaleDuration(level, museFlapTotal(_to.length));
    _c.forward(from: 0);
  }

  static bool _same(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  bool _latin(String c) => c.isEmpty || RegExp(r'^[\x00-\x7F]+$').hasMatch(c);

  TextStyle _style(String sample, double scale) {
    final size = widget.fontSize * scale;
    return _latin(sample)
        ? TextStyle(
            fontFamily: MuseFont.family,
            fontFamilyFallback: MuseFont.fallback,
            fontSize: size,
            height: 1,
            fontWeight: FontWeight.w700,
            color: widget.colors.ink,
            fontFeatures: MuseType.tabular,
          )
        : TextStyle(fontFamily: MuseFont.cjkFace, fontSize: size, height: 1, fontWeight: FontWeight.w600, color: widget.colors.ink);
  }

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: MuseBoard.maxScale).scale(1);
    final h = widget.height * scale;
    final n = _to.length;
    // e2e 对照构建（[MuseE2eFlags.lite]）：同字同色的普通文字，不画翻牌片
    if (MuseE2eFlags.lite) {
      final shownText = _to.join();
      return Semantics(
        label: museZh(widget.semanticsLabel ?? widget.text),
        excludeSemantics: true,
        child: SizedBox(
          key: const ValueKey('muse_flap_lite'),
          height: h,
          width: widget.cells ? null : double.infinity,
          child: Align(
            alignment: widget.alignEnd ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
            widthFactor: widget.cells ? 1 : null,
            child: Text(shownText, maxLines: 1, overflow: TextOverflow.ellipsis, softWrap: false, style: _style(shownText, scale)),
          ),
        ),
      );
    }
    Widget cell(int i) {
      final ch = _to[i];
      // 1.35.0：冒号 / 小数点是两格之间的窄字（不画卡片），其余每格等宽
      final sep = widget.cells && museFlipSeparator(ch);
      final w = (sep ? widget.cellWidth * MuseBoard.narrowShare : widget.cellWidth) * scale;
      return CustomPaint(
        size: Size(w, h),
        painter: _FlapPainter(
          controller: _c,
          index: i,
          count: n,
          from: _from.length == n ? _from[i] : ch,
          to: ch,
          style: _style(ch.isEmpty ? (_from.length == n ? _from[i] : '') : ch, scale),
          colors: widget.colors,
          strip: false,
          bare: sep,
        ),
      );
    }

    final Widget body = widget.cells
        ? Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < n; i++) ...[if (i > 0) SizedBox(width: widget.gap * scale), cell(i)],
            ],
          )
        : SizedBox(
            height: h,
            width: double.infinity,
            child: CustomPaint(
              painter: _FlapPainter(controller: _c, index: 0, count: 1, from: _from.first, to: _to.first, style: _style(_to.first, scale), colors: widget.colors, strip: true, bare: false),
            ),
          );
    return Semantics(
      label: museZh(widget.semanticsLabel ?? widget.text),
      excludeSemantics: true,
      child: RepaintBoundary(child: body),
    );
  }
}

class _FlapPainter extends CustomPainter {
  _FlapPainter({
    required this.controller,
    required this.index,
    required this.count,
    required this.from,
    required this.to,
    required this.style,
    required this.colors,
    required this.strip,
    required this.bare,
  }) : super(repaint: controller);

  final Animation<double> controller;
  final int index;
  final int count;
  final String from;
  final String to;
  final TextStyle style;
  final MuseFlapColors colors;
  final bool strip;

  /// 分隔点（冒号 / 小数点）：只画字、不画卡片、不翻
  final bool bare;

  /// 1.34.0 减负：排好的字按「字 + 样式 + 宽度 + 整条/逐字」缓存（全局、只留最近 [_tpMax] 项）——翻牌动画每帧、
  /// 静止重画、父级重建出的新 painter 都不再重排字。
  static final Map<(String, TextStyle, double, bool), TextPainter> _tps = {};
  static const _tpMax = 96;

  TextPainter _tp(String raw, double width) {
    // 1.35.2：直接画字处也转繁体（缓存按转换后的字）
    final c = museZh(raw);
    final key = (c, style, width, strip);
    final hit = _tps.remove(key);
    if (hit != null) return _tps[key] = hit;
    MuseSplitFlap.debugTextLayouts++;
    final tp = TextPainter(
      text: TextSpan(text: c, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: strip ? '…' : null,
    );
    tp.layout(maxWidth: strip ? math.max(0, width - 2 * MuseBoard.stripPad) : double.infinity);
    if (_tps.length >= _tpMax) _tps.remove(_tps.keys.first)?.dispose();
    return _tps[key] = tp;
  }

  Offset _inkAt(TextPainter tp, Size size) => museFlipInkAt(cell: size, ink: tp.size, strip: strip);

  RRect _card(Size size) => RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(math.min(MuseBoard.tileRadius, size.width * 0.2)));

  /// 卡片底下的实体按键投影：一道 1 dp 硬影 + 一层柔影（只在静止 / 整片时画一次）。
  void _shadow(Canvas canvas, Size size) {
    final rr = _card(size);
    canvas.drawRRect(rr.shift(const Offset(0, MuseBoard.keyDrop)), Paint()..color = colors.shadow);
    canvas.drawRRect(
      rr.shift(const Offset(0, MuseBoard.keySoftDrop)),
      Paint()
        ..color = colors.shadow.withValues(alpha: colors.shadow.a * MuseBoard.keySoftShare)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, MuseBoard.keyBlur),
    );
  }

  /// 一半的卡片面（上片略亮、下片略暗）与字。调用前已裁到这一半。
  void _face(Canvas canvas, Size size, String c, {required bool top}) {
    final mid = size.height / 2;
    canvas.drawRRect(_card(size), Paint()..color = colors.tile);
    final half = top ? Rect.fromLTWH(0, 0, size.width, mid) : Rect.fromLTWH(0, mid, size.width, size.height - mid);
    canvas.drawRect(half, Paint()..color = top ? MusePalette.white.withValues(alpha: MuseBoard.topLight) : MusePalette.black.withValues(alpha: MuseBoard.bottomDark * 0.5));
    if (c.isNotEmpty) {
      final tp = _tp(c, size.width);
      tp.paint(canvas, _inkAt(tp, size));
    }
  }

  /// 静止的一片：与上下两半各自裁剪后拼起来的样子相同，但不裁剪、字只画一次。
  void _rest(Canvas canvas, Size size, String c) {
    final mid = size.height / 2;
    canvas.drawRRect(_card(size), Paint()..color = colors.tile);
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, mid), Paint()..color = MusePalette.white.withValues(alpha: MuseBoard.topLight));
    canvas.drawRect(Rect.fromLTWH(0, mid, size.width, size.height - mid), Paint()..color = MusePalette.black.withValues(alpha: MuseBoard.bottomDark * 0.5));
    if (c.isNotEmpty) {
      final tp = _tp(c, size.width);
      tp.paint(canvas, _inkAt(tp, size));
    }
  }

  /// 裁到一半后画 [c] 的这一半；[angle] ≠ 0 时绕中缝 rotateX（带透视），[shade] 是受光压暗。
  void _half(Canvas canvas, Size size, String c, {required bool top, double angle = 0, double shade = 0}) {
    final mid = size.height / 2;
    final half = top ? Rect.fromLTWH(0, 0, size.width, mid) : Rect.fromLTWH(0, mid, size.width, size.height - mid);
    MuseSplitFlap.debugHalfClips++;
    canvas.save();
    if (angle != 0) {
      final m = Matrix4.identity()
        ..translateByDouble(size.width / 2, mid, 0, 1)
        ..setEntry(3, 2, MuseBoard.perspective / math.max(1, size.height))
        ..rotateX(angle)
        ..translateByDouble(-size.width / 2, -mid, 0, 1);
      canvas.transform(m.storage);
    }
    canvas.clipRect(half);
    _face(canvas, size, c, top: top);
    if (shade > 0) canvas.drawRect(half, Paint()..color = MusePalette.black.withValues(alpha: shade));
    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final mid = size.height / 2;
    if (bare) {
      // 分隔点：只画字（静止，不翻）
      if (to.isNotEmpty) {
        final tp = _tp(to, size.width);
        tp.paint(canvas, _inkAt(tp, size));
      }
      return;
    }
    if (!strip) _shadow(canvas, size);
    final q = controller.value >= 1 ? 1.0 : museFlapProgress(controller.value, index, count);
    if (q >= 1 || from == to) {
      _rest(canvas, size, to);
    } else if (q <= 0) {
      _rest(canvas, size, from);
    } else {
      // 经典翻页钟：后面是新字的上半、旧字的下半；前半程旧字上半片绕中缝向下翻落（0 → 90°），
      // 后半程新字的下半片从 90° 落到 0°，盖住旧字下半
      _half(canvas, size, to, top: true);
      _half(canvas, size, from, top: false);
      if (q < 0.5) {
        final k = q * 2;
        _half(canvas, size, from, top: true, angle: -k * math.pi / 2, shade: MuseBoard.fallShade * k);
      } else {
        final k = (q - 0.5) * 2;
        _half(canvas, size, to, top: false, angle: (1 - k) * math.pi / 2, shade: MuseBoard.riseShade * (1 - k));
      }
    }
    // 中缝：一道暗缝 + 下方一道细高光（像两片之间的缝隙）。整条（节点名）不画贯穿的中缝（像删除线），只留两端短缝
    final line = size.height < MuseBoard.hingeMinH ? MuseBoard.splitLineSmall : MuseBoard.splitLine;
    final split = Paint()..color = colors.split;
    final shine = Paint()..color = colors.shine;
    if (strip) {
      canvas.drawRect(Rect.fromLTWH(0, mid - line / 2, MuseBoard.stripPad * 0.6, line), split);
      canvas.drawRect(Rect.fromLTWH(size.width - MuseBoard.stripPad * 0.6, mid - line / 2, MuseBoard.stripPad * 0.6, line), split);
      return;
    }
    canvas.drawRect(Rect.fromLTWH(0, mid - line / 2, size.width, line), split);
    canvas.drawRect(Rect.fromLTWH(0, mid + line / 2, size.width, MuseBoard.shineLine), shine);
  }

  @override
  bool shouldRepaint(_FlapPainter old) =>
      old.from != from || old.to != to || old.style != style || old.colors != colors || old.index != index || old.count != count || old.strip != strip || old.bare != bare;
}
