// 穿云 1.31.0 实体按键触感（Tactile UI 的方法，Flutter 自绘）：按下缩 0.97、下移 1 dp、顶边内阴影加深；
// 松开按弹簧回弹，按下 / 松开中途改主意从当前值接续（Motion 的可打断弹簧）。
// 动效关闭（系统移除动画 / 省电）时不缩不移，只换内阴影（按下的状态仍看得见）。无循环、无常驻。
// Part of 穿云 (GPLv3).

import 'package:flutter/material.dart';
import 'package:hiddify/features/muse/widget/muse_motion.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_ds.dart';

class MuseTactile extends StatefulWidget {
  const MuseTactile({super.key, required this.child, required this.shape, this.enabled = true, this.inset = false, this.dark = false});

  final Widget child;

  /// 内阴影的形状（和按键外形一致）
  final ShapeBorder shape;
  final bool enabled;

  /// 常按下（开关「开」的状态：键一直陷在里面）
  final bool inset;
  final bool dark;

  @override
  State<MuseTactile> createState() => MuseTactileState();
}

class MuseTactileState extends State<MuseTactile> {
  bool _pressed = false;

  /// 测试用
  bool get pressed => _pressed;

  void _set(bool v) {
    if (_pressed != v) setState(() => _pressed = v);
  }

  @override
  void didUpdateWidget(MuseTactile old) {
    super.didUpdateWidget(old);
    if (!widget.enabled) _pressed = false;
  }

  @override
  Widget build(BuildContext context) {
    final off = museMotionLevel(context) == MuseMotionLevel.off;
    final target = (_pressed ? 1.0 : 0.0);
    Widget face(double p) {
      final depth = widget.inset ? 1.0 : p;
      return Transform.translate(
        offset: Offset(0, off ? 0 : MuseDSPress.sink * p),
        child: Transform.scale(
          scale: off ? 1 : 1 - (1 - MuseDSPress.scale) * p,
          child: DecoratedBox(
            key: const ValueKey('muse_tactile_inset'),
            position: DecorationPosition.foreground,
            decoration: ShapeDecoration(shape: widget.shape, gradient: MuseDSShadow.inset(widget.dark, depth)),
            child: widget.child,
          ),
        ),
      );
    }

    final body = off
        ? face(target)
        : MuseSpringBuilder(
            key: const ValueKey('muse_tactile_spring'),
            value: target,
            spring: _pressed ? MuseDSPress.down : MuseDSPress.up,
            builder: (context, p, _) => face(p),
          );
    if (!widget.enabled) return body;
    return Listener(
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: body,
    );
  }
}
