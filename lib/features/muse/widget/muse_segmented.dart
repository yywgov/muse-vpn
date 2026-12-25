// 穿云 1.5.1 - the one pill segmented control (首页 去广告 关 / 温和 / 强力, 统计 日 / 周 / 月).
// Equal-width segments, label centred both ways (even leading, height 1 — no CJK baseline offset),
// the selected pill fills its segment with the same inset on every side, height scales with text.
// 1.23.0 N13：选中块是一块会滑的滑块（snap 弹簧，不回弹），可以按住拖到别的段（按住放大 1.04，拖过段边界咔哒一下，
// 松手吸附最近一段）；选中字色跟着滑块走。P14：深浅两种主题同一种「抬起」式选中——浅色白滑块 + 细投影，
// 深色 surfaceContainerHighest 滑块，字都是正文色 600；底轨都用 inner 色。节点页模式栏也用它。
// 精简档：滑块换短弹簧、不放大；关闭档：直接到位；拖动始终 1:1 跟手（操控不是动画）。
// 1.34.0 Glass Tabs 透镜滑块（方法参考 Scrolltide 组件页公开描述）：滑块外观照旧（键帽 + 细边 + 键帽影），叠一层玻璃
// （顶边高光 + 内圈主题色细环）；滑动途中按速度横向拉长、纵向挤扁，停下时轻弹一次（160 ms），经过的字略放大。
// 拖动仍 1:1 跟手；精简 / 关闭档不拉伸、不轻弹。静止时不要帧。
// Part of 穿云 (GPLv3).

import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:hiddify/features/muse/widget/muse_floor_fit.dart';
import 'package:hiddify/core/localization/zh_text.dart';
import 'package:hiddify/features/muse/widget/muse_haptics.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_board.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_shape.dart';

/// Key of segment [index] inside a [MuseSegmented] (for tests / smoke).
ValueKey<String> museSegmentKey(int index) => ValueKey('muse_seg_$index');

/// 1.23.0：滑块的 key（测试用）。
const museSegmentThumbKey = ValueKey('muse_seg_thumb');

/// Line metrics for a segment label: the em box is centred in the line box.
const museSegmentTextHeight = TextHeightBehavior(leadingDistribution: TextLeadingDistribution.even);

/// 1.23.0 N13：按住滑块时放大到多少。
const museSegmentPressScale = 1.04;

/// 1.23.0 N13：滑块位置 [pos]（以段为单位）落在哪一段。
int museSegmentIndexAt(double pos, int count) => pos.round().clamp(0, count - 1);

/// 1.23.0 N13：第 [i] 段的标签有多「选中」（0..1，滑块正中 = 1）。
double museSegmentEmphasis(double pos, int i) => (1 - (pos - i).abs()).clamp(0.0, 1.0);

/// 1.34.0 Glass Tabs：滑块移动速度（段 / 秒）折成 0..1。
double museSegmentSpeed(double velocity) => (velocity.abs() / MuseGlassTabs.fullSpeed).clamp(0.0, 1.0);

/// 1.34.0 Glass Tabs：滑块的横 / 纵缩放——速度 [speed]（0..1）拉长挤扁，[land]（0..1..0）停下时的轻弹。
(double, double) museSegmentLensScale(double speed, double land) => (1 + MuseGlassTabs.stretch * speed + MuseGlassTabs.landX * land, 1 - MuseGlassTabs.squash * speed - MuseGlassTabs.landY * land);

/// A small pill segmented control.
/// 1.31.0：分段控件槽的顶边内阴影强度（按键凹陷的一半）
const museSegmentTrayInset = 0.5;

class MuseSegmented<T> extends StatefulWidget {
  const MuseSegmented({super.key, required this.values, required this.selected, required this.label, required this.onChanged, this.height = MuseSize.segmented, this.large = false});

  final List<T> values;
  final T selected;
  final String Function(T) label;
  final ValueChanged<T> onChanged;

  /// 1.23.0：最小高度（节点页模式栏用 [MuseSize.nodeModeBar]）
  final double height;

  /// 1.23.0：标签用正文字号（节点页模式栏）
  final bool large;

  /// Height at [scaler]: never under [MuseSize.segmented], grows with the text.
  static double heightFor(TextScaler scaler, [double height = MuseSize.segmented]) => scaler.scale(height);

  @override
  State<MuseSegmented<T>> createState() => MuseSegmentedState<T>();
}

class MuseSegmentedState<T> extends State<MuseSegmented<T>> with TickerProviderStateMixin {
  /// 滑块位置（段）：不限范围，弹簧可以从当前值与速度接着走
  late final AnimationController _pos = AnimationController.unbounded(vsync: this, value: _selectedIndex.toDouble());

  /// 按住放大（0..1）
  late final AnimationController _press = AnimationController.unbounded(vsync: this);

  /// 1.34.0：停下时的一次轻弹（0..1，按 sin 取 0→1→0）
  late final AnimationController _land = AnimationController(vsync: this, duration: MuseGlassTabs.land);

  int get _selectedIndex => widget.values.indexOf(widget.selected).clamp(0, widget.values.length - 1);

  /// 一段的宽度（从已布局的尺寸读；不用 LayoutBuilder，弹窗按固有宽度量尺寸时也能用）
  double get _segWidth {
    final box = context.findRenderObject();
    final w = box is RenderBox && box.hasSize ? box.size.width : 0.0;
    return ((w - 2 * MuseSpace.s4) / widget.values.length).clamp(1.0, double.infinity);
  }

  bool _dragging = false;
  double _dragStart = 0;
  double _dragDx = 0;
  int _lastHapticIndex = 0;

  /// 测试用：滑块当前位置（段）。
  double get position => _pos.value;

  /// 测试用：是否正在拖。
  bool get dragging => _dragging;

  @override
  void didUpdateWidget(MuseSegmented<T> old) {
    super.didUpdateWidget(old);
    if (_dragging) return;
    final to = _selectedIndex.toDouble();
    if (_pos.value != to || _pos.isAnimating) _glide(to);
  }

  /// 滑到 [to]：snap 弹簧（不回弹）；走过至少半段、标准档时，停下后轻弹一次
  void _glide(double to, {double? velocity}) {
    final travel = (to - _pos.value).abs();
    final level = museMotionLevel(context);
    museSpringTo(_pos, to, museSpring(context, MuseSpring.snap), velocity: velocity).then((_) {
      if (mounted && travel >= 0.5 && level == MuseMotionLevel.standard && !_dragging) _land.forward(from: 0);
    });
  }

  @override
  void dispose() {
    _pos.dispose();
    _press.dispose();
    _land.dispose();
    super.dispose();
  }

  void _select(int i) {
    if (i == _selectedIndex) {
      museSpringTo(_pos, i.toDouble(), museSpring(context, MuseSpring.snap));
      return;
    }
    museHaptic(MuseHaptic.selection);
    // 先让滑块动起来（父级重建前也不卡一帧），再通知
    _glide(i.toDouble());
    widget.onChanged(widget.values[i]);
  }

  bool _onThumb(Offset local) {
    final x = local.dx - MuseSpace.s4;
    final left = _pos.value * _segWidth;
    return x >= left && x <= left + _segWidth;
  }

  void _setPressed(bool v) {
    final level = museMotionLevel(context);
    if (level != MuseMotionLevel.standard) {
      _press.value = 0;
      return;
    }
    museSpringTo(_press, v ? 1 : 0, MuseSpring.snap);
  }

  void _dragStartAt(DragStartDetails d) {
    _dragging = true;
    _pos.stop();
    _dragStart = _pos.value;
    _dragDx = 0;
    _lastHapticIndex = museSegmentIndexAt(_dragStart, widget.values.length);
    _setPressed(true);
  }

  void _dragUpdate(DragUpdateDetails d) {
    _dragDx += d.delta.dx;
    final n = widget.values.length;
    final p = (_dragStart + _dragDx / _segWidth).clamp(0.0, (n - 1).toDouble());
    _pos.value = p;
    final i = museSegmentIndexAt(p, n);
    if (i != _lastHapticIndex) {
      _lastHapticIndex = i;
      museHaptic(MuseHaptic.selection);
    }
  }

  void _dragEnd(DragEndDetails d) {
    if (!_dragging) return;
    _dragging = false;
    _setPressed(false);
    final i = museSegmentIndexAt(_pos.value, widget.values.length);
    final v = (d.primaryVelocity ?? 0) / _segWidth;
    _glide(i.toDouble(), velocity: museMotionLevel(context) == MuseMotionLevel.standard ? v : 0);
    if (i != _selectedIndex) widget.onChanged(widget.values[i]);
  }

  void _dragCancel() {
    if (!_dragging) return;
    _dragging = false;
    _setPressed(false);
    museSpringTo(_pos, _selectedIndex.toDouble(), museSpring(context, MuseSpring.snap));
  }

  @override
  Widget build(BuildContext context) {
    final mt = MuseTheme.of(context);
    final scheme = Theme.of(context).colorScheme;
    final n = widget.values.length;
    final thumbColor = mt.dark ? scheme.surfaceContainerHighest : MusePalette.white;
    final base = widget.large ? MuseType.body(context) : MuseType.caption(context);
    return SizedBox(
      height: MuseSegmented.heightFor(MediaQuery.textScalerOf(context), widget.height),
      // 1.31.0 细边仪表 · 实体槽（Tactile）：槽 = 凹槽底 + 1 px 细边 + 顶边浅内阴影；滑块 = 抬起的键帽（卡片色 + 细边 + 底边硬影）
      child: Container(
        key: const ValueKey('muse_segment_tray'),
        // 细边画在前景层：Container 不会因边框给滑块多让 1 px（滑块离槽四边仍是 4）
        foregroundDecoration: ShapeDecoration(
          shape: MuseShape.of(MuseRadius.full, side: BorderSide(color: mt.hairline)),
          gradient: MuseDSShadow.inset(mt.dark, museSegmentTrayInset),
        ),
        decoration: ShapeDecoration(color: mt.inner, shape: MuseShape.full),
        child: Builder(
          builder: (context) {
            return RawGestureDetector(
              gestures: {
                _ThumbDragRecognizer: GestureRecognizerFactoryWithHandlers<_ThumbDragRecognizer>(
                  () => _ThumbDragRecognizer(_onThumb),
                  (r) => r
                    ..onStart = _dragStartAt
                    ..onUpdate = _dragUpdate
                    ..onEnd = _dragEnd
                    ..onCancel = _dragCancel,
                ),
              },
              child: Padding(
                padding: const EdgeInsets.all(MuseSpace.s4),
                child: Stack(
                  children: [
                    // 滑块：一块，平移 + 按住放大，只动合成属性
                    Positioned.fill(
                      child: FractionallySizedBox(
                        alignment: Alignment.centerLeft,
                        widthFactor: 1 / n,
                        child: AnimatedBuilder(
                          animation: Listenable.merge([_pos, _press, _land]),
                          // 平移按滑块自身宽度的倍数（= 段宽 × 位置）；1.34.0 按速度拉长挤扁、停下轻弹（一个 Transform）
                          builder: (context, child) {
                            final press = 1 + (museSegmentPressScale - 1) * _press.value.clamp(0.0, 1.0);
                            final rich = museMotionLevel(context) == MuseMotionLevel.standard;
                            final speed = rich && _pos.isAnimating ? museSegmentSpeed(_pos.velocity) : 0.0;
                            final land = rich && _land.isAnimating ? math.sin(math.pi * _land.value) : 0.0;
                            final (sx, sy) = museSegmentLensScale(speed, land);
                            return FractionalTranslation(
                              translation: Offset(_pos.value, 0),
                              child: Transform(alignment: Alignment.center, transform: Matrix4.diagonal3Values(sx * press, sy * press, 1), child: child),
                            );
                          },
                          child: DecoratedBox(
                            key: museSegmentThumbKey,
                            decoration: ShapeDecoration(
                              color: thumbColor,
                              shape: MuseShape.of(MuseRadius.full, side: BorderSide(color: mt.hairline)),
                              shadows: MuseDSShadow.key(mt.dark),
                            ),
                            // 1.34.0 玻璃：顶边高光 + 内圈主题色细环
                            child: DecoratedBox(
                              key: const ValueKey('muse_seg_lens'),
                              decoration: ShapeDecoration(
                                shape: MuseShape.full,
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.center,
                                  colors: [
                                    MusePalette.white.withValues(alpha: mt.dark ? MuseGlassTabs.sheenDark : MuseGlassTabs.sheenLight),
                                    MusePalette.white.withValues(alpha: 0),
                                  ],
                                ),
                              ),
                              // 内圈主题色细环：用描边画（向内），不用径向渐变——Impeller 在 SwiftShader（e2e 模拟器）上跑多段
                              // 径向渐变着色器会让整台模拟器卡死退出（e2e #58–#73）；真机上观感接近（细环代替边缘渐深）
                              child: DecoratedBox(
                                key: const ValueKey('muse_seg_rim'),
                                decoration: ShapeDecoration(
                                  shape: MuseShape.of(
                                    MuseRadius.full,
                                    side: BorderSide(color: scheme.primary.withValues(alpha: mt.dark ? MuseGlassTabs.rimDark : MuseGlassTabs.rimLight), width: MuseGlassTabs.rimWidth),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < n; i++)
                          Expanded(
                            child: _Segment(key: museSegmentKey(i), index: i, position: _pos, text: widget.label(widget.values[i]), selected: i == _selectedIndex, base: base, onTap: () => _select(i)),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// 只接受从滑块上开始的横向拖动：别处的拖动留给外面（页面横滑、列表），点按照常。
class _ThumbDragRecognizer extends HorizontalDragGestureRecognizer {
  _ThumbDragRecognizer(this.allow);

  final bool Function(Offset local) allow;

  @override
  bool isPointerAllowed(PointerEvent event) => allow(event.localPosition) && super.isPointerAllowed(event);
}

class _Segment extends StatelessWidget {
  const _Segment({super.key, required this.index, required this.position, required this.text, required this.selected, required this.base, required this.onTap});

  final int index;
  final Animation<double> position;
  final String text;
  final bool selected;
  final TextStyle base;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final mt = MuseTheme.of(context);
    return Semantics(
      button: true,
      selected: selected,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: MuseSpace.s4),
              // a too-narrow segment shrinks the label instead of overflowing / clipping it
              // 1.40.0：最多缩到实际 14（全局去小字）
              child: MuseFloorFit(
                smallest: base.fontSize ?? MuseTextLevel.secondary.size,
                reflow: false,
                alignment: Alignment.center,
                // 选中字色跟着滑块走（不另起动画）
                child: AnimatedBuilder(
                  animation: position,
                  builder: (context, _) {
                    final e = museSegmentEmphasis(position.value, index);
                    // 1.34.0：透镜经过时字略放大（只在滑动途中；停住时是 1）
                    final p = position;
                    final speed = p is AnimationController && p.isAnimating && museMotionLevel(context) == MuseMotionLevel.standard ? museSegmentSpeed(p.velocity) : 0.0;
                    return Transform.scale(
                      scale: 1 + MuseGlassTabs.magnify * e * speed,
                      child: Text(
                        text,
                        maxLines: 1,
                        softWrap: false,
                        textAlign: TextAlign.center,
                        textHeightBehavior: museSegmentTextHeight,
                        style: base.copyWith(
                          height: 1,
                          leadingDistribution: TextLeadingDistribution.even,
                          // 中文只有 400 / 600 两个字重（P5）
                          fontWeight: e >= 0.5 ? FontWeight.w600 : FontWeight.w400,
                          color: Color.lerp(mt.text2, mt.text1, e),
                          fontFeatures: MuseType.tabular,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
