// 穿云 - shared presentation widgets (1.3.0: built on muse_tokens.dart).
// Part of 穿云, a fork of Hiddify (https://github.com/hiddify/hiddify-app), GPLv3.

import 'package:hiddify/features/muse/widget/muse_tokens_flight.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:hiddify/core/localization/zh_text.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hiddify/core/theme/app_theme.dart';
import 'package:hiddify/features/muse/glass/muse_glass.dart';
import 'package:hiddify/features/muse/logic/latency.dart';
import 'package:hiddify/features/muse/shell/muse_shell.dart';
import 'package:hiddify/features/muse/widget/muse_common.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_color.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_glass.dart';

export 'package:hiddify/features/muse/widget/muse_tokens.dart';

/// Brand colours, adapted for light and dark (1.3.0: thin names over [MuseTheme] / [MusePalette]).
abstract final class MuseColors {
  static Color get brand => MusePalette.brand;
  static Color get brandLight => MusePalette.brandLight;
  static Color get brandDeep => MusePalette.brandDeep;

  /// Flat page colour (the top of the gradient), for app bars and system bars.
  static Color background(BuildContext context) => MuseTheme.of(context).bgTop;

  static LinearGradient pageGradient(BuildContext context) => MuseTheme.of(context).pageGradient;

  static Color card(BuildContext context) => MuseTheme.of(context).card;

  static Color selectedCard(BuildContext context) => MuseTheme.of(context).selected;

  /// Subtle filled surface inside a card (chips, inner tiles).
  static Color innerSurface(BuildContext context) => MuseTheme.of(context).inner;

  static Color secondaryText(BuildContext context) => MuseTheme.of(context).text2;

  static Color tertiaryText(BuildContext context) => MuseTheme.of(context).text3;

  static Color separator(BuildContext context) => MuseTheme.of(context).hairline;

  /// Latency colour (see museLatencyLevel): green < 300 ms, orange 300–600 ms,
  /// red > 600 ms or timeout, 墨灰 while not tested yet.
  /// 1.39.0：飞行仪表台用它自己的状态色（可用绿 / 偏慢黄 / 超时红）
  static Color delay(BuildContext context, int delay) => switch (museLatencyLevel(delay)) {
    final l when l != MuseLatencyLevel.unknown && MuseFlight.of(context) != null => MuseFlight.stateOf(l.index)!,
    MuseLatencyLevel.good => MusePalette.green,
    MuseLatencyLevel.fair => MusePalette.orange,
    MuseLatencyLevel.bad => MusePalette.red,
    MuseLatencyLevel.unknown => Theme.of(context).colorScheme.idle,
  };

  /// 1.21.0 V3：延迟「数字」的字色（同一分级，深浅色各一套，≥ 4.5:1）；点 / 条仍用 [delay] 的灯色。
  static Color delayText(BuildContext context, int delay) {
    final s = Theme.of(context).colorScheme;
    return switch (museLatencyLevel(delay)) {
      MuseLatencyLevel.good => s.successText,
      MuseLatencyLevel.fair => s.warningText,
      MuseLatencyLevel.bad => s.errorText,
      MuseLatencyLevel.unknown => s.idleText,
    };
  }
}

/// A page on the cloud background behind a transparent app bar. [large] = a tab's root page:
/// left-aligned large title.
class MuseScaffold extends StatelessWidget {
  const MuseScaffold({super.key, this.title, this.titleWidget, this.actions, required this.body, this.leading, this.large = false, this.showAppBar = true, this.floatingActionButton});

  final String? title;
  final Widget? titleWidget;
  final List<Widget>? actions;
  final Widget? leading;
  final Widget body;
  final bool large;

  /// 1.19.1 A6: the wide 首页 draws its own tool row instead of a top bar
  final bool showAppBar;

  /// 1.35.1：旧规则编辑页的「添加」按钮（二级页统一用 MuseScaffold）
  final Widget? floatingActionButton;

  /// 1.19.1 A9: a page title on a wide window — 24 / w600 on every page (was 28 bold on the large
  /// pages, 22 regular on the rest).
  static TextStyle deskTitle(BuildContext context) => MuseTextLevel.pageTitle.style(context, weight: FontWeight.w600);

  @override
  Widget build(BuildContext context) {
    // 1.19.1 A9: on a wide window every page title is the same, and a top-level page's title starts
    // at the page margin — the left edge of its cards. Narrower windows keep the 1.19.0 look.
    final desk = museDeskWide(context);
    final topLevel = leading == null && !(ModalRoute.of(context)?.impliesAppBarDismissal ?? false);
    final style = desk ? deskTitle(context) : (large ? MuseType.largeTitle(context) : null);
    // 1.22.0 玻璃：标准列表页（MuseGroupedBody）延伸到顶部栏下面，滚动时内容从玻璃后面过去；
    // 顶部栏只在内容滚到它下面时才显出玻璃（停在顶上时与原来一样透明）。其他页面的 body 不延伸。
    final extend = showAppBar && body is MuseGroupedBody;
    // 1.22.0 第 2 段：顶部栏的玻璃着色底很淡（看得见折射），标题和图标自带一圈墨底保住对比度
    final scheme = Theme.of(context).colorScheme;
    final halo = extend ? museGlassHaloShadows(scheme) : null;
    final Widget page = Scaffold(
      backgroundColor: Colors.transparent,
      extendBodyBehindAppBar: extend,
      appBar: !showAppBar
          ? null
          : AppBar(
              backgroundColor: Colors.transparent,
              surfaceTintColor: Colors.transparent,
              scrolledUnderElevation: 0,
              centerTitle: large || desk ? false : null,
              // 1.19.2: 56 on a computer window (Vercel-like compact density; the phone keeps 64)
              toolbarHeight: desk ? MuseDesk.titleBarHeight : (large ? 64 : null),
              titleSpacing: large || (desk && topLevel) ? MuseSpace.page(context) : null,
              // 1.2.1: never guess the status bar icons from the transparent background
              systemOverlayStyle: museSystemOverlayStyle(Theme.of(context).brightness),
              leading: leading,
              title: titleWidget ?? (title == null ? null : Text(title!, key: const ValueKey('muse_page_title'), style: style)),
              actions: actions,
              // 1.19.1 A9: a top-level page's actions end where its cards end
              actionsPadding: desk && topLevel ? EdgeInsetsDirectional.only(end: MuseSpace.page(context) - MuseSpace.s8) : null,
              flexibleSpace: extend ? const MuseGlassBarBackground() : null,
              titleTextStyle: halo == null
                  ? null
                  : (Theme.of(context).appBarTheme.titleTextStyle ?? Theme.of(context).textTheme.titleLarge)?.copyWith(color: scheme.onSurface, shadows: halo),
              iconTheme: halo == null ? null : IconThemeData(color: scheme.onSurface, size: MuseIconSize.regular, shadows: halo),
              actionsIconTheme: halo == null ? null : IconThemeData(color: scheme.onSurfaceVariant, size: MuseIconSize.regular, shadows: halo),
            ),
      floatingActionButton: floatingActionButton,
      body: body,
    );
    return MuseBackground(child: extend ? MuseGlassBarTracker(child: page) : page);
  }
}

/// The scrolling body of a grouped page.
class MuseGroupedBody extends StatelessWidget {
  const MuseGroupedBody({super.key, required this.children, this.padding});

  final List<Widget> children;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        // 1.19.1 A9: as wide as the shell's page column (was 720 inside a 760 column, so the
        // cards sat 20 in from the title)
        constraints: const BoxConstraints(maxWidth: MuseDesk.contentMax),
        // 1.23.0 P2：底部 24 渐隐；顶部交给玻璃顶部栏（一屏只用一种边缘效果）
        child: MuseScrollEdge(
          key: const ValueKey('grouped_scroll_edge'),
          top: 0,
          child: ListView(
            // 1.22.0：页面延伸到玻璃顶部栏下面时，顶部留出栏高（Scaffold 放进 MediaQuery.padding.top）
            padding: museScrollPadding(context, museScrollTopPadding(context, padding ?? const EdgeInsets.only(top: MuseSpace.s4, bottom: MuseSpace.s32))),
            physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
            children: children,
          ),
        ),
      ),
    );
  }
}

/// One rounded card with an optional small header above and footer below (iOS-like group).
/// 1.5.0: the footer (an explanation) is folded behind an ⓘ on the header row.
/// Rows are separated by hairline dividers inset to the label column.
class MuseSection extends HookWidget {
  const MuseSection({super.key, this.header, this.headerTrailing, this.footer, required this.children, this.dividerIndent = MuseSpace.s16});

  final String? header;
  final Widget? headerTrailing;
  final String? footer;
  final List<Widget> children;

  /// Where the hairline starts (label column of a row with a leading icon).
  final double dividerIndent;

  /// 1.6.1: a group is one filled block with the large (xl) corner.
  static const radius = BorderRadius.all(Radius.circular(MuseRadiusScale.xl));

  @override
  Widget build(BuildContext context) {
    final theme = MuseTheme.of(context);
    final margin = MuseSpace.page(context);
    final open = useState(false);
    final items = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      items.add(children[i]);
      if (i != children.length - 1) {
        items.add(Divider(height: MuseSize.hairline, thickness: MuseSize.hairline, indent: dividerIndent, color: theme.hairline));
      }
    }
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: margin, vertical: MuseSpace.s8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (header != null || headerTrailing != null || footer != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(MuseSpace.s16, MuseSpace.s4, 0, MuseSpace.s8),
              child: Row(
                children: [
                  // 1.6.1: section headers in the accent, the way Material 3 lists label groups
                  // (1.21.0 V5: the accent's text tone, ≥ 4.5:1)
                  Expanded(
                    child: Text(
                      header ?? '',
                      style: MuseTextLevel.footnote.style(context, color: Theme.of(context).colorScheme.accentText, weight: FontWeight.w600),
                    ),
                  ),
                  ?headerTrailing,
                  // 1.5.0: the explanation stays folded behind ⓘ
                  if (footer != null) MuseInfoButton(key: const ValueKey('section_info'), open: open.value, onTap: () => open.value = !open.value),
                ],
              ),
            ),
          DecoratedBox(
            // 1.35.1：分组卡由平卡细边框改为凸起阴影令牌（MuseRelief.raised）
            decoration: theme.raisedDecoration(radius: MuseSection.radius),
            child: ClipRSuperellipse(
              borderRadius: MuseSection.radius,
              child: Material(
                type: MaterialType.transparency,
                child: Column(mainAxisSize: MainAxisSize.min, children: items),
              ),
            ),
          ),
          if (footer != null)
            AnimatedSize(
              duration: museMotion(context),
              alignment: Alignment.topCenter,
              child: open.value
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(MuseSpace.s16, MuseSpace.s8, MuseSpace.s16, 0),
                      child: Text(footer!, key: const ValueKey('section_info_text'), style: MuseType.caption(context)),
                    )
                  : const SizedBox(width: double.infinity),
            ),
        ],
      ),
    );
  }
}

/// Leading icon of a settings row: one size, one colour.
class MuseRowIcon extends StatelessWidget {
  const MuseRowIcon(this.icon, {super.key, this.color});

  final IconData icon;
  final Color? color;

  @override
  Widget build(BuildContext context) => Icon(icon, size: MuseIconSize.regular, color: color ?? MuseTheme.of(context).text2);
}

/// 1.35.0 清爽列表（设计规格 §3.3）：装饰性的前置图标（Icon、MuseIconBadge）不再显示；旗帜、应用图标等
/// 带信息的前置部件照旧。
Widget? _leadingOf(Widget? leading) => leading == null || museDecorativeLeading(leading) ? null : leading;

/// 前置部件是不是只是装饰（一个图标 / 图标块）。
bool museDecorativeLeading(Widget leading) => leading is Icon || leading is MuseIconBadge || leading is MuseRowIcon;

/// A row with a title, an optional grey line and an optional trailing widget.
class MuseTile extends StatelessWidget {
  const MuseTile({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
    this.chevron = false,
    this.subtitleMaxLines = 3,
    this.info,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool chevron;
  final int subtitleMaxLines;

  /// 1.5.0: an explanation, folded behind ⓘ next to the title
  final String? info;

  @override
  Widget build(BuildContext context) {
    final theme = MuseTheme.of(context);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: MuseSpace.s16),
      minLeadingWidth: MuseIconSize.regular,
      horizontalTitleGap: MuseSpace.s16,
      minVerticalPadding: MuseSpace.s12,
      leading: _leadingOf(leading),
      title: info == null ? Text(title, style: MuseTextLevel.body.style(context)) : MuseInfoTitle(title: title, info: info!),
      // 1.35.0：导航行（›）只留标题，副标题不显示（下一页自己会说）
      subtitle: subtitle == null || chevron
          ? null
          : Text(
              subtitle!,
              maxLines: subtitleMaxLines,
              overflow: TextOverflow.ellipsis,
              style: MuseTextLevel.footnote.style(context, color: theme.text2),
            ),
      trailing: trailing == null && !chevron
          ? null
          : DefaultTextStyle.merge(
              style: MuseTextLevel.secondary.style(context, color: theme.text2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ?trailing,
                  if (chevron) Icon(Icons.chevron_right_outlined, size: MuseIconSize.small, color: theme.text3),
                ],
              ),
            ),
      onTap: onTap,
    );
  }
}

/// A switch row.
class MuseSwitchTile extends StatelessWidget {
  const MuseSwitchTile({super.key, required this.title, this.subtitle, this.leading, required this.value, required this.onChanged, this.info});

  final String title;
  final String? subtitle;
  final Widget? leading;
  final bool value;
  final ValueChanged<bool>? onChanged;

  /// 1.5.0: an explanation, folded behind ⓘ next to the title
  final String? info;

  @override
  Widget build(BuildContext context) {
    // 1.5.0: the same ListTile geometry as MuseTile, so switch rows line up with the others
    // (SwitchListTile put the title 8 px further right)
    // 1.16.0 B11: title and switch read as one item by the screen reader (「标题，开关，已开启」)
    return MergeSemantics(
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: MuseSpace.s16),
        minLeadingWidth: MuseIconSize.regular,
        horizontalTitleGap: MuseSpace.s16,
        minVerticalPadding: MuseSpace.s12,
        leading: _leadingOf(leading),
        // 1.35.0：说明小字收进标题旁的 ⓘ（点开才显示），行里只留标题和开关
        title: (info ?? subtitle) == null ? Text(title, style: MuseTextLevel.body.style(context)) : MuseInfoTitle(title: title, info: info ?? subtitle!),
        // 1.6.1: the Material 3 switch from the theme (accent track, tonal off state)
        trailing: Switch(value: value, onChanged: onChanged),
        enabled: onChanged != null,
        onTap: onChanged == null ? null : () => onChanged!(!value),
      ),
    );
  }
}

/// A radio-like row: title + optional grey line, check mark when selected.
class MuseChoiceTile extends StatelessWidget {
  const MuseChoiceTile({super.key, required this.title, this.subtitle, required this.selected, required this.onTap, this.info});

  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;
  final String? info;

  @override
  Widget build(BuildContext context) {
    return MuseTile(
      title: title,
      subtitle: subtitle,
      info: info,
      onTap: onTap,
      trailing: selected ? Icon(Icons.check_outlined, size: MuseIconSize.small, color: museBrandOf(context)) : const SizedBox(width: MuseIconSize.small),
    );
  }
}

/// 1.5.0: the ⓘ that unfolds an explanation (long hint texts are no longer always on screen).
class MuseInfoButton extends StatelessWidget {
  const MuseInfoButton({super.key, required this.open, required this.onTap});

  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: museZh(open ? '收起说明' : '说明'),
    child: InkResponse(
      onTap: onTap,
      radius: MuseIconSize.small,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: MuseSpace.s8),
        child: Icon(
          open ? Icons.info_outlined : Icons.info_outlined,
          size: MuseIconSize.tiny,
          color: open ? museBrandOf(context) : MuseTheme.of(context).text2,
        ),
      ),
    ),
  );
}

/// A row title with an ⓘ; tapping it unfolds [info] under the title.
class MuseInfoTitle extends HookWidget {
  const MuseInfoTitle({super.key, required this.title, required this.info});

  final String title;
  final String info;

  @override
  Widget build(BuildContext context) {
    final open = useState(false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Flexible(child: Text(title, style: MuseTextLevel.body.style(context))),
            MuseInfoButton(key: const ValueKey('row_info'), open: open.value, onTap: () => open.value = !open.value),
          ],
        ),
        if (open.value)
          Padding(
            padding: const EdgeInsets.only(top: MuseSpace.s4),
            child: Text(info, key: const ValueKey('row_info_text'), style: MuseType.caption(context)),
          ),
      ],
    );
  }
}

/// 1.11.0: a group whose rows stay folded behind one 「高级」 (or [title]) row until it is tapped.
/// Folded by default; [initiallyOpen] for a search result that points inside it.
class MuseFoldSection extends HookWidget {
  const MuseFoldSection({
    super.key,
    required this.foldKey,
    required this.children,
    this.title = '高级',
    this.summary,
    this.header,
    this.footer,
    this.initiallyOpen = false,
  });

  final Key foldKey;
  final String title;

  /// shown under [title] while folded (what is inside)
  final String? summary;
  final String? header;
  final String? footer;
  final bool initiallyOpen;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final open = useState(initiallyOpen);
    return MuseSection(
      header: header,
      footer: open.value ? footer : null,
      children: [
        MuseTile(
          key: foldKey,
          leading: const Icon(Icons.tune_outlined),
          title: title,
          subtitle: open.value ? null : summary,
          trailing: Icon(open.value ? Icons.expand_less_outlined : Icons.expand_more_outlined),
          onTap: () => open.value = !open.value,
        ),
        if (open.value) ...children,
      ],
    );
  }
}

/// 1.22.0：[padding] 的顶部加上本页上方仍被遮住的高度（玻璃顶部栏 + 状态栏；没有延伸时为 0）。
EdgeInsets museScrollTopPadding(BuildContext context, EdgeInsets padding) => padding.copyWith(top: padding.top + MediaQuery.paddingOf(context).top);

/// 1.22.0：告诉玻璃顶部栏「内容是否滚到它下面了」（只在越过顶边的那一刻变一次）。包在 Scaffold 外面，
/// body 的滚动通知冒泡到这里，顶部栏也在它下面。
class MuseGlassBarTracker extends StatefulWidget {
  const MuseGlassBarTracker({super.key, required this.child});

  final Widget child;

  @override
  State<MuseGlassBarTracker> createState() => _MuseGlassBarTrackerState();
}

class _MuseGlassBarTrackerState extends State<MuseGlassBarTracker> {
  final _under = ValueNotifier(false);

  @override
  void dispose() {
    _under.dispose();
    super.dispose();
  }

  bool _onScroll(ScrollNotification n) {
    if (n.depth == 0 && n.metrics.axis == Axis.vertical) _under.value = n.metrics.extentBefore > MuseGlassShape.border;
    return false;
  }

  @override
  Widget build(BuildContext context) => _MuseGlassBarState(
    under: _under,
    child: NotificationListener<ScrollNotification>(onNotification: _onScroll, child: widget.child),
  );
}

class _MuseGlassBarState extends InheritedNotifier<ValueNotifier<bool>> {
  const _MuseGlassBarState({required ValueNotifier<bool> under, required super.child}) : super(notifier: under);
}

/// 1.22.0：顶部栏背后的玻璃。内容在它下面时淡入，回到顶上时淡出（一次性，跟着滚动越过顶边的事件）。
/// 透明时不画（AnimatedOpacity 为 0 不绘制子树），静止时零开销。
class MuseGlassBarBackground extends StatelessWidget {
  const MuseGlassBarBackground({super.key});

  @override
  Widget build(BuildContext context) {
    final under = context.dependOnInheritedWidgetOfExactType<_MuseGlassBarState>()?.notifier?.value ?? false;
    return IgnorePointer(
      child: AnimatedOpacity(
        key: const ValueKey('muse_glass_bar'),
        opacity: under ? 1 : 0,
        duration: museMotion(context),
        child: const GlassSurface(edge: MuseGlassEdge.bottom, region: MuseGlassRegion.bar, child: SizedBox.expand()),
      ),
    );
  }
}

/// 1.35.0：从设置页搬来；清爽列表下它是装饰，MuseTile 不再显示（[museDecorativeLeading]）。
/// 1.33.0：设置首页每一行前的图标底——主题色 12% 淡底 + 圆角方块 + 主题色图标（原来是灰色裸图标，一排灰，看不出层次）。
class MuseIconBadge extends StatelessWidget {
  const MuseIconBadge(this.icon, {super.key});

  static const box = 32.0;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme.primary;
    return Container(
      width: box,
      height: box,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(MuseSpace.s8 + 2),
      ),
      child: Icon(icon, size: MuseIconSize.small, color: c),
    );
  }
}
