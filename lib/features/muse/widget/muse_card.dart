// 穿云 1.6.0 C1 - flat cards, selection badges, switches and section groups on the surface
// levels (structure by fill, colour only for state). 1.35.1: a card on the page is raised (MuseRelief).
// Design rules adapted from GPL-3.0 code, Copyright (C) chen08209 (see THIRD_PARTY_NOTICES.md).
// Part of 穿云 (GPLv3).

import 'package:flutter/material.dart' hide Text;
import 'package:hiddify/core/localization/zh_text.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_color.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_ds.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_shape.dart';

/// A flat card one surface level above the one it sits on. Selected cards keep their fill and
/// show a [MuseSelectionBadge] instead of a coloured background.
class MuseCard extends StatefulWidget {
  const MuseCard({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.padding = const EdgeInsets.all(MuseSpace.s16),
    this.radius = MuseRadius.card,
    this.level,
    this.selected = false,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final EdgeInsetsGeometry padding;
  final double radius;

  /// the level this card is drawn at (default: the one above its parent's)
  final MuseSurface? level;
  final bool selected;

  /// 1.19.1 A10: a tappable card under the mouse lifts its fill a step.
  static Color hoverFill(ColorScheme s, Color base) => Color.alphaBlend(s.onSurface.withValues(alpha: MuseDesk.cardHoverAlpha), base);

  @override
  State<MuseCard> createState() => _MuseCardState();
}

class _MuseCardState extends State<MuseCard> {
  bool _hover = false;
  bool _focus = false;

  /// 1.23.0 N19：按下（手指 / 鼠标还在上面）
  bool _pressed = false;

  void _press(bool v) {
    if (_pressed != v) setState(() => _pressed = v);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final lvl = widget.level ?? MuseSurfaceScope.of(context).above;
    final tappable = widget.onTap != null || widget.onLongPress != null;
    // 1.19.1 A10: keyboard focus = a 2 px accent ring (selected cards keep their own outline)
    final side = widget.selected
        ? BorderSide(color: scheme.primary, width: MuseSize.spinnerStroke)
        : (tappable && _focus ? BorderSide(color: scheme.primary, width: MuseDesk.focusRing) : BorderSide.none);
    final shape = MuseShape.of(widget.radius, side: side);
    Widget body = Padding(padding: widget.padding, child: widget.child);
    if (tappable) {
      body = InkWell(
        customBorder: shape,
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        onHover: (v) => setState(() => _hover = v),
        onFocusChange: (v) => setState(() => _focus = v),
        // the fill itself changes on hover (below); no second tint on top of it
        hoverColor: MusePalette.transparent,
        child: body,
      );
    }
    final base = lvl.color(scheme);
    Widget card = MuseSurfaceScope(
      level: lvl,
      child: Material(
        color: tappable && _hover ? MuseCard.hoverFill(scheme, base) : base,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: body,
      ),
    );
    // 1.35.1：页面上的卡片（卡片层）凸起（MuseRelief.raised）；卡里套的内嵌块不投影
    if (lvl == MuseSurface.card) {
      card = DecoratedBox(
        decoration: ShapeDecoration(shape: MuseShape.of(widget.radius), shadows: MuseRelief.raised(scheme.brightness == Brightness.dark)),
        child: card,
      );
    }
    // 1.23.0 N19：可点的卡片按下即缩到 0.98（按下约 100ms、松开 snap 弹簧，可打断）；关闭档不缩
    if (tappable && museMotionLevel(context) != MuseMotionLevel.off) {
      card = Listener(
        onPointerDown: (_) => _press(true),
        onPointerUp: (_) => _press(false),
        onPointerCancel: (_) => _press(false),
        child: MuseSpringBuilder(
          key: const ValueKey('muse_card_press'),
          value: _pressed ? 1 : 0,
          spring: _pressed ? MusePress.down : MuseSpring.snap,
          // 始终是同一个 Transform（静止时缩放 1），按下前后子树不重建、水波不断
          builder: (context, p, child) => Transform.scale(scale: 1 - (1 - MusePress.cardScale) * p, child: child),
          child: card,
        ),
      );
    }
    return card;
  }
}

/// The selected mark: a primary check (selected) or a pin (preferred, used from 1.7.0).
enum MuseBadgeKind { check, preferred }

class MuseSelectionBadge extends StatelessWidget {
  const MuseSelectionBadge({super.key, this.kind = MuseBadgeKind.check, this.size = MuseSize.badge});

  final MuseBadgeKind kind;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      key: ValueKey('muse_badge_${kind.name}'),
      width: size,
      height: size,
      decoration: ShapeDecoration(color: scheme.primary, shape: const CircleBorder()),
      alignment: Alignment.center,
      child: Icon(
        kind == MuseBadgeKind.check ? Icons.check_outlined : Icons.push_pin_outlined,
        size: size * 0.7,
        color: scheme.onPrimary,
      ),
    );
  }
}

/// A list section: optional header, then rows on one card with hairline dividers.
class MuseSectionGroup extends StatelessWidget {
  const MuseSectionGroup({super.key, this.title, this.summary, required this.children});

  final String? title;

  /// one-line state summary under the title
  final String? summary;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (title != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(MuseSpace.s16, MuseSpace.s24, MuseSpace.s16, MuseSpace.s8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title!, style: MuseTextLevel.footnote.style(context, color: scheme.onSurfaceVariant, weight: FontWeight.w600)),
                if (summary != null) Text(summary!, style: MuseTextLevel.footnote.style(context, color: scheme.onSurfaceVariant)),
              ],
            ),
          ),
        MuseCard(
          padding: EdgeInsets.zero,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0) Divider(height: MuseSize.hairline, thickness: MuseSize.hairline, indent: MuseSpace.s16, color: scheme.outlineVariant),
                children[i],
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// A row with a switch; the whole row toggles.
class MuseSwitchRow extends StatelessWidget {
  const MuseSwitchRow({super.key, required this.title, this.subtitle, required this.value, required this.onChanged, this.leading});

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final Widget? leading;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: MuseSize.rowMin),
    child: SwitchListTile(
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle!),
      secondary: leading,
      value: value,
      onChanged: onChanged,
    ),
  );
}
