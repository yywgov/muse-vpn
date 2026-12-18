// 穿云 1.5.0 - skeleton placeholders: the shape of what is loading (cards, rows), instead of a
// spinner in an empty page.
// 1.23.0 N17：不再循环脉冲（原来标准档 900ms 往返）；数据 300ms 内就到时根本不出现（免得闪一下），
// 300ms 后仍在等才 120ms 淡入，之后静态不动、不要帧。关闭档到点直接出现，精简档淡入 ×0.6。
// Part of 穿云 (GPLv3).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart';
import 'package:hiddify/core/localization/zh_hant.dart' show museZh;

/// Shows its [child] (a group of [MuseSkeletonBox]es) after [MuseMotion.skeletonDelay], fading in once.
class MuseSkeleton extends StatefulWidget {
  const MuseSkeleton({super.key, required this.child});

  final Widget child;

  /// [rows] list rows (a flag box + two lines), as in a node / subscription list.
  factory MuseSkeleton.rows({Key? key, int rows = 6}) => MuseSkeleton(
    key: key ?? const ValueKey('muse_skeleton'),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < rows; i++)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: MuseSpace.s16, vertical: MuseSpace.s12),
            child: Row(
              children: [
                const MuseSkeletonBox(width: MuseSize.flagBox, height: MuseSize.flagBox),
                const SizedBox(width: MuseSpace.s12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FractionallySizedBox(widthFactor: i.isEven ? 0.7 : 0.55, child: const MuseSkeletonBox(height: MuseSpace.s12)),
                      const SizedBox(height: MuseSpace.s8),
                      const FractionallySizedBox(widthFactor: 0.35, child: MuseSkeletonBox(height: MuseSpace.s8)),
                    ],
                  ),
                ),
                const SizedBox(width: MuseSpace.s12),
                const MuseSkeletonBox(width: MuseSize.latencyColumn * 0.6, height: MuseSpace.s12),
              ],
            ),
          ),
      ],
    ),
  );

  /// 首页 while the subscriptions are read: the hero card and four tiles.
  factory MuseSkeleton.dashboard({Key? key}) => MuseSkeleton(
    key: key ?? const ValueKey('home_skeleton'),
    child: const Column(
      children: [
        MuseSkeletonBox(height: MuseSize.heroRow * 2.4, radius: MuseRadius.cardAll, card: true),
        SizedBox(height: MuseSpace.s12),
        Row(
          children: [
            Expanded(child: MuseSkeletonBox(height: MuseSize.heroRow * 2, radius: MuseRadius.cardAll, card: true)),
            SizedBox(width: MuseSpace.s12),
            Expanded(child: MuseSkeletonBox(height: MuseSize.heroRow * 2, radius: MuseRadius.cardAll, card: true)),
          ],
        ),
        SizedBox(height: MuseSpace.s12),
        Row(
          children: [
            Expanded(child: MuseSkeletonBox(height: MuseSize.heroRow * 2, radius: MuseRadius.cardAll, card: true)),
            SizedBox(width: MuseSpace.s12),
            Expanded(child: MuseSkeletonBox(height: MuseSize.heroRow * 2, radius: MuseRadius.cardAll, card: true)),
          ],
        ),
      ],
    ),
  );

  @override
  State<MuseSkeleton> createState() => MuseSkeletonState();
}

class MuseSkeletonState extends State<MuseSkeleton> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: MuseMotion.skeletonFadeIn);
  Timer? _delay;

  /// 测试用：是否已经出现（开始淡入或已显示）。
  bool get shown => _c.value > 0 || _c.isAnimating;

  @override
  void initState() {
    super.initState();
    _delay = Timer(MuseMotion.skeletonDelay, _appear);
  }

  void _appear() {
    _delay = null;
    if (!mounted) return;
    final d = museDuration(context, MuseMotion.skeletonFadeIn);
    if (d == Duration.zero || !TickerMode.valuesOf(context).enabled) {
      _c.value = 1;
    } else {
      _c.duration = d;
      _c.forward();
    }
  }

  @override
  void dispose() {
    _delay?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: museZh('加载中'),
    child: ExcludeSemantics(
      child: FadeTransition(opacity: CurvedAnimation(parent: _c, curve: MuseMotion.curve), child: widget.child),
    ),
  );
}

/// One grey rounded block of a skeleton.
class MuseSkeletonBox extends StatelessWidget {
  const MuseSkeletonBox({super.key, this.width, required this.height, this.radius = MuseRadius.smallAll, this.card = false});

  final double? width;
  final double height;
  final BorderRadius radius;

  /// a whole card's outline (card colour + the card's shadow / border) instead of a grey bar
  final bool card;

  @override
  Widget build(BuildContext context) {
    final mt = MuseTheme.of(context);
    return Container(
      width: width ?? double.infinity,
      height: height,
      decoration: card ? mt.cardDecoration(radius: radius) : BoxDecoration(color: mt.inner, borderRadius: radius),
    );
  }
}
