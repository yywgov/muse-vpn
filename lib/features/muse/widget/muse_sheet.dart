// 穿云 1.6.0 C1 - snapping bottom sheet (two detents, 9/16 and 0.9, springy settle) and an
// anchored pop-up menu.
// Design rules adapted from GPL-3.0 code, Copyright (C) chen08209 (see THIRD_PARTY_NOTICES.md).
// Part of 穿云 (GPLv3).

import 'package:flutter/material.dart' hide Text;
import 'package:hiddify/core/localization/zh_text.dart';
import 'package:hiddify/features/muse/glass/muse_glass.dart';
import 'package:hiddify/features/muse/glass/muse_liquid.dart';
import 'package:hiddify/features/muse/widget/muse_sheet_route.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_color.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_shape.dart';

/// Shows a sheet that snaps to [MuseMotion.sheetDetents]; dragging below the lower detent, back,
/// Esc or tapping the scrim closes it. The [builder] gets the scroll controller to put on its list
/// so a drag on the list moves the sheet first.
Future<T?> showMuseSnapSheet<T>(
  BuildContext context, {
  required Widget Function(BuildContext context, ScrollController controller) builder,
  String? title,
  bool startExpanded = false,
}) {
  final scheme = Theme.of(context).colorScheme;
  final detents = MuseMotion.sheetDetents;
  // 1.23.0 N11：弹层整体跟手（拖动条 / 标题处），列表里的拖动仍由 DraggableScrollableSheet 在两档间吸附
  return showMuseSheetRoute<T>(
    context: context,
    scrollControlled: true,
    useSafeArea: true,
    scrimColor: scheme.modalScrim,
    builder: (ctx) => Padding(
      // keyboard avoidance
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
      child: MuseSnapSheet(title: title, startExpanded: startExpanded, detents: detents, builder: builder),
    ),
  );
}

class MuseSnapSheet extends StatelessWidget {
  const MuseSnapSheet({super.key, required this.builder, this.title, this.startExpanded = false, this.detents = MuseMotion.sheetDetents});

  final Widget Function(BuildContext context, ScrollController controller) builder;
  final String? title;
  final bool startExpanded;
  final List<double> detents;

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      expand: false,
      snap: true,
      snapAnimationDuration: museDuration(context, MuseMotion.common),
      initialChildSize: startExpanded ? detents.last : detents.first,
      minChildSize: 0,
      maxChildSize: detents.last,
      snapSizes: detents,
      shouldCloseOnMinExtent: true,
      // 1.22.0 玻璃：弹层面是玻璃（Material 透明，墨水效果照旧）
      // 1.31.0 细边仪表：弹层顶边一道 1 px 细边（和卡片、浮条、菜单同一套边），从内容上分出来
      builder: (ctx, controller) => DecoratedBox(
        key: const ValueKey('muse_sheet_edge'),
        position: DecorationPosition.foreground,
        decoration: ShapeDecoration(shape: MuseShape.sheet.copyWith(side: BorderSide(color: MuseTheme.of(ctx).hairline))),
        child: GlassSurface(
        radius: MuseRadiusScale.xxl,
        shape: MuseShape.sheet,
        child: Material(
          key: const ValueKey('muse_snap_sheet'),
          type: MaterialType.transparency,
          child: Column(
            children: [
              const MuseSheetHandle(),
              if (title != null)
                SizedBox(
                  height: MuseSize.sheetToolbar,
                  child: Center(child: Text(title!, style: MuseTextLevel.headline.style(context))),
                ),
              Expanded(child: builder(ctx, controller)),
            ],
          ),
        ),
      ),
      ),
    );
  }
}

/// One entry of a [MuseAnchorMenu].
class MuseMenuItem {
  const MuseMenuItem({required this.label, this.icon, this.onTap, this.destructive = false, this.checked});

  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool destructive;

  /// non-null: shows a check when true
  final bool? checked;
}

/// A pop-up menu anchored to its button (opens below it, flips above near the bottom edge).
class MuseAnchorMenu extends StatelessWidget {
  const MuseAnchorMenu({super.key, required this.items, required this.builder});

  final List<MuseMenuItem> items;
  final Widget Function(BuildContext context, VoidCallback toggle) builder;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // 1.22.0 玻璃：菜单面是玻璃——菜单自己的底透明、不投影，所有项放在一块玻璃里
    // 1.22.0 第 2 段：从按钮那里长出来、选完收回去；返回键先关菜单（MuseGlassMenuAnchor）
    return MuseGlassMenuAnchor(
      menuBuilder: (ctx, close) => [
        for (final i in items)
          MenuItemButton(
            autofocus: identical(i, items.where((x) => x.onTap != null).firstOrNull),
            closeOnActivate: false,
            onPressed: i.onTap == null
                ? null
                : () async {
                    await close();
                    i.onTap!();
                  },
            leadingIcon: i.icon == null ? null : Icon(i.icon, size: MuseIconSize.small, color: i.destructive ? scheme.destructive : null),
            trailingIcon: i.checked == true ? Icon(Icons.check_outlined, size: MuseIconSize.small, color: scheme.accentText) : null,
            child: Text(i.label, style: i.destructive ? TextStyle(color: scheme.destructive) : null),
          ),
      ],
      builder: (ctx, toggle, _) => builder(ctx, toggle),
    );
  }
}
