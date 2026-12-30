// 穿云 1.6.0 C2 - the adaptive shell: a floating / docked bottom bar up to 600 dp, a collapsed
// icon rail up to 840 dp, an expandable sidebar (remembered) above that; tab switches fade or
// slide (none with reduced motion). Wide windows also get 连接 (and 日志 while 日志记录 is on).
// Layout rules adapted from GPL-3.0 code, Copyright (C) chen08209 (see THIRD_PARTY_NOTICES.md).
// Part of 穿云 (GPLv3).

import 'package:hiddify/features/muse/widget/muse_floor_fit.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_flight.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:hiddify/core/localization/zh_text.dart';
import 'package:hiddify/core/model/constants.dart';
import 'package:hiddify/core/router/adaptive_layout/shell_route_action.dart';
import 'package:hiddify/features/muse/data/muse_prefs.dart';
import 'package:hiddify/features/muse/desktop/page_keys.dart';
import 'package:hiddify/utils/platform_utils.dart';
import 'package:hiddify/features/muse/glass/muse_glass.dart';
import 'package:hiddify/features/muse/glass/muse_liquid.dart';
import 'package:hiddify/features/muse/home/home_data.dart';
import 'package:hiddify/features/muse/widget/muse_haptics.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_board.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_color.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_ds.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_glass.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_shape.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_home.dart';
import 'package:hiddify/gen/assets.gen.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// 穿云 desktop: widest the page column gets on a wide or maximized window.
/// 1.19.1 A9: 760 → 840（[MuseDesk.contentMax]；标题与卡片同一列）
const desktopContentMaxWidth = MuseDesk.contentMax;

/// 穿云 1.3.0: 首页 gets more room.
const desktopHomeMaxWidth = 1280.0;

/// 首页 / 节点 / 流量 / 设置 (icon + label). 1.20.2：「订阅」并入节点页（标题「订阅名 ▾」与订阅弹层），底栏 4→3。
/// 1.22.0 F1-A：加「流量」；1.35.0 删掉流量栏（用户要求），活动与分流规则回到设置。手机底栏与电脑侧栏同样三项。
final museShellActions = [
  ShellRouteAction(Icons.home_outlined, '首页'),
  ShellRouteAction(Icons.language_outlined, '节点'),
  ShellRouteAction(Icons.settings_outlined, '设置'),
];

/// 剪贴板里有订阅链接时带小圆点的栏位：1.20.2 起是「节点」（添加订阅的地方）。
const museOfferTabIndex = 1;

/// Extra sidebar entries on a wide window (pages under 设置, opened by route name).
class MuseShellExtra {
  const MuseShellExtra(this.route, this.icon, this.title, this.path);

  final String route;
  final IconData icon;
  final String title;

  /// the location prefix that marks it selected
  final String path;
}

/// 1.8.0: one entry, 活动 (连接 / 日志 / DNS); the old 连接 / 日志 locations redirect into it.
/// 1.22.0：活动成了侧栏一级「流量」，不再作为附加项显示（常量留给旧调用方）。
const museShellActivity = MuseShellExtra('activity', Icons.swap_vert_outlined, '活动', '/settings/activity');

/// Which navigation a window of [width] gets.
enum MuseNavForm { dock, rail, sidebar }

MuseNavForm museNavForm(double width) {
  if (width <= MuseBreak.mobile) return MuseNavForm.dock;
  if (width <= MuseBreak.laptop) return MuseNavForm.rail;
  return MuseNavForm.sidebar;
}

/// The sidebar extras. 1.8.0: always 活动 (日志 is its tab, so 日志记录 no longer adds an entry);
/// the parameters stay for callers. 1.22.0 F1-A：活动是一级「流量」了，附加项为空（侧栏和底栏同样四项）。
List<MuseShellExtra> museShellExtras({required bool logCapture, bool logsAvailable = false}) => const [];

class MuseShellFrame extends ConsumerWidget {
  const MuseShellFrame({super.key, required this.isMobile, required this.currentIndex, required this.onTap, required this.child, this.navScopeNode, this.location = '', this.onExtra});

  /// a phone-sized window (the dock); otherwise the width decides rail / sidebar
  final bool isMobile;
  final int currentIndex;
  final ValueChanged<int> onTap;
  final Widget child;
  final FocusScopeNode? navScopeNode;

  /// the current location (marks 连接 / 日志 selected)
  final String location;
  final ValueChanged<String>? onExtra;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final offer = ref.watch(museClipboardOfferProvider) != null;
    final scheme = Theme.of(context).colorScheme;
    final selectedIndex = currentIndex < museShellActions.length ? currentIndex : 0;
    final docked = isMobile || museNavForm(MediaQuery.sizeOf(context).width == 0 ? MuseBreak.laptop + 1 : MediaQuery.sizeOf(context).width) == MuseNavForm.dock;
    Widget icon(int i, Color color) {
      // 1.22.0 第 2 段：栏的着色底很淡，图标自带一圈墨底保住对比度；底栏选中的那格在不透明的透镜底上，不用墨底
      // 1.31.0：浮条底近乎实色，浮条上的图标都不加墨底（贴边底栏与侧栏照旧）
      // 1.34.0：侧栏也是深玻璃（Inlet），图标不加墨底；只有贴边底栏的未选中格保留墨底
      final plain = !docked || i == selectedIndex || ref.watch(MusePrefs.dockStyle) != 'docked';
      final ic = plain ? Icon(museShellActions[i].icon, color: color) : museHaloIcon(context, museShellActions[i].icon, color);
      // 1.10.0: no unread dot on 设置 (关于 has no 更新内容 row any more; a feature release still
      // shows its notes once by itself)
      return i == museOfferTabIndex && offer ? Badge(smallSize: MuseSize.dot, backgroundColor: scheme.primary, child: ic) : ic;
    }

    final index = currentIndex < museShellActions.length ? currentIndex : 0;
    final anim = ref.watch(MusePrefs.tabAnimation);
    final body = MuseTabTransition(index: index, slide: anim == 'slide', child: child);
    final width = MediaQuery.sizeOf(context).width;
    final form = isMobile ? MuseNavForm.dock : museNavForm(width == 0 ? MuseBreak.laptop + 1 : width);
    if (form == MuseNavForm.dock) {
      final floating = ref.watch(MusePrefs.dockStyle) != 'docked';
      return Material(
        color: MuseSurface.page.color(scheme),
        child: Scaffold(
          backgroundColor: MuseSurface.page.color(scheme),
          // 1.22.0 玻璃：页面延伸到底栏下面，内容从玻璃后面滚过去。1.6.1 修过的「滑不到底」不会回来：
          // extendBody 时 Scaffold 把底栏高度加进页面的 MediaQuery.padding.bottom，列表末尾的留白
          // （[museScrollEndGap]、默认 padding 的 ListView、SafeArea）都读它，最后一项能滚到底栏上方完整露出。
          extendBody: true,
          body: body,
          bottomNavigationBar: FocusScope(
            node: navScopeNode,
            child: MuseDock(floating: floating, index: index, onTap: onTap, icon: icon),
          ),
        ),
      );
    }
    final extras = museShellExtras(logCapture: ref.watch(MusePrefs.logCapture), logsAvailable: true);
    final expanded = form == MuseNavForm.sidebar && ref.watch(MusePrefs.sidebarExpanded);
    final selectedExtra = extras.where((e) => location.startsWith(e.path)).firstOrNull;
    final maxWidth = index == 0 && selectedExtra == null ? desktopHomeMaxWidth : desktopContentMaxWidth;
    // 1.42.0：电脑版 Ctrl/Command + 1–3 切页、Ctrl/Command + K 打开设置搜索（窗口内，不注册全局热键）
    final keys = museDesktopPageKeys(
      tabCount: museShellActions.length,
      mac: PlatformUtils.isMacOS,
      onTab: onTap,
      onSearch: () {
        onTap(museShellActions.length - 1);
        // 等设置页挂上再请求（从别的页按时，设置页下一帧才建好）
        WidgetsBinding.instance.addPostFrameCallback((_) => ref.read(museSettingsSearchRequest.notifier).state++);
      },
    );
    return CallbackShortcuts(bindings: keys, child: Material(
      color: MuseSurface.page.color(scheme),
      child: Scaffold(
        backgroundColor: MuseSurface.page.color(scheme),
        body: Row(
          children: [
            FocusScope(
              node: navScopeNode,
              child: MuseSidebar(
                expanded: expanded,
                canExpand: form == MuseNavForm.sidebar,
                index: selectedExtra == null ? index : -1,
                extras: extras,
                selectedExtra: selectedExtra,
                onTap: onTap,
                onExtra: (e) => onExtra?.call(e.route),
                onToggle: () => ref.read(MusePrefs.sidebarExpanded.notifier).update(!expanded),
                icon: icon,
              ),
            ),
            Expanded(
              // 1.6.1: no bar here, so the page stops above the system gesture / button area.
              child: MuseEdgeScrollbar(
                child: SafeArea(
                  left: false,
                  top: false,
                  right: false,
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: AnimatedContainer(
                      duration: museMotion(context),
                      constraints: BoxConstraints(maxWidth: maxWidth),
                      child: body,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ));
  }
}

/// 1.6.1: the bottom padding a scroll view's last item needs: [base] plus whatever the screen still
/// covers below this context — the system gesture / button area on a page outside the shell or in
/// a sheet. 1.22.0：手机底栏是玻璃、页面延伸到它下面，这里也包括底栏的高度（Scaffold extendBody 放进
/// MediaQuery.padding.bottom），所以最后一项总能滚到底栏上方。
double museScrollEndGap(BuildContext context, [double base = MuseSpace.s32]) => base + MediaQuery.paddingOf(context).bottom;

/// [museScrollEndGap] as the bottom of [padding].
EdgeInsets museScrollPadding(BuildContext context, EdgeInsets padding) => padding.copyWith(bottom: museScrollEndGap(context, padding.bottom));

/// Fades (or slides) the new tab in when [index] changes; nothing with reduced motion.
class MuseTabTransition extends StatefulWidget {
  const MuseTabTransition({super.key, required this.index, required this.child, this.slide = false});

  final int index;
  final bool slide;
  final Widget child;

  @override
  State<MuseTabTransition> createState() => _MuseTabTransitionState();
}

class _MuseTabTransitionState extends State<MuseTabTransition> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: MuseMotion.tab, value: 1);
  late final _curve = CurvedAnimation(parent: _c, curve: MuseMotion.tabCurve);
  var _dir = 1.0;

  @override
  void didUpdateWidget(MuseTabTransition old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index) {
      _dir = widget.index > old.index ? 1 : -1;
      if (museReduceMotion(context)) {
        _c.value = 1;
      } else {
        // 1.18.0 P6: 精简 shortens the switch
        _c.duration = museDuration(context, MuseMotion.tab);
        // 1.23.0 N20：淡入还在播时再切，从当前透明度接着淡，不先跳回 0 重播
        _c.forward(from: _c.isAnimating ? _c.value : 0);
      }
    }
  }

  @override
  void dispose() {
    _curve.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget out = FadeTransition(key: const ValueKey('muse_tab_fade'), opacity: _curve, child: widget.child);
    if (widget.slide) {
      out = SlideTransition(
        position: _curve.drive(Tween(begin: Offset(MuseMotion.tabShift * _dir, 0), end: Offset.zero)),
        child: out,
      );
    }
    return out;
  }
}

/// The phone bottom bar: floating (default) or docked full-width bar. 1.6.1: Material 3 look —
/// a tonal indicator marks the selected tab (docked: a pill behind the icon; floating: a
/// rounded block behind icon and label), no shadow, the bar on the card surface.
/// 1.39.0：选中格的字 / 图标——飞行仪表台用它唯一的强调色（紫，只给选中的标签），经典照旧
Color museDockOnCell(BuildContext context, ColorScheme scheme) => MuseFlight.of(context) != null ? MuseFlight.selected : MuseNavBar.onCell(scheme);

class MuseDock extends StatelessWidget {
  const MuseDock({super.key, required this.floating, required this.index, required this.onTap, required this.icon});

  /// 1.31.0：选中块描边的不透明度（主题色）
  static const lensBorderAlpha = 0.45;

  /// 1.31.0：浮条底色的不透明度；1.35.0 拟物凸起栏是实色
  static const barOpacity = 1.0;

  final bool floating;
  final int index;
  final ValueChanged<int> onTap;
  final Widget Function(int i, Color color) icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final mt = MuseTheme.of(context);
    // 1.35.0 拟物导航栏：浮条是凸起的卡片面，未选中的图标与字用次要字色；选中格是压下去的凹槽，用主题字色
    Color iconColor(int i) => i == index ? museDockOnCell(context, scheme) : MuseNavBar.onBar(scheme);
    // 1.22.0 第 2 段：选中块是一块会移动的玻璃透镜（见 muse_liquid.dart）
    // 1.31.0 细边仪表：选中块 = 主题色 10% 淡底（不透明，叠在卡片色上）+ 1 px 主题色细边，图标与字用主题字色
    final lensSide = BorderSide(color: mt.selectedBorder.withValues(alpha: MuseDock.lensBorderAlpha));
    final lensStyle = MuseLensStyle(
      // 1.31.0：选中块与浮条同心（圆角 = 浮条圆角 − 四边间距），只画这一层细边（不再叠玻璃透镜的高光边）
      // 1.35.0：浮条选中格 = 凹槽（实色底 + 内阴影），不再画主题色细边，也不再从栏边接凹角（Inlet 断缝随之消失）
      shape: floating ? MuseShape.of(MuseDSRadius.xl - MuseSpace.s4 - MuseDockSize.lensInset) : MuseShape.full.copyWith(side: lensSide),
      fill: floating ? (MuseFlight.of(context)?.well ?? MuseNavBar.cell(scheme)) : mt.selectedFill,
      sunken: floating && MuseFlight.of(context) == null ? mt.dark : null,
    );
    final row = Row(
        children: [
          for (var i = 0; i < museShellActions.length; i++)
            Expanded(
              child: _DockItem(
                index: i,
                selected: i == index,
                block: floating,
                label: museShellActions[i].title,
                onTap: () {
                  // 1.23.0 N6：底栏切到另一栏时咔哒一下（点当前栏不振）
                  if (i != index) museHaptic(MuseHaptic.selection);
                  onTap(i);
                },
                icon: icon(i, iconColor(i)),
                iconFor: floating ? (c) => icon(i, c) : null,
                onBar: floating,
              ),
            ),
        ],
    );
    final items = MuseLensBackdrop(lensKey: const ValueKey('muse_dock_lens'), child: row);
    // 1.22.0 玻璃：底栏是一块玻璃（Material 透明，墨水效果照旧）；按下 / 拖动时边缘跟着手指亮一下
    if (!floating) {
      return MuseGlassLensGroup(
        index: index,
        style: lensStyle,
        child: GlassSurface(
          key: const ValueKey('muse_dock_glass'),
          interactive: true,
          edge: MuseGlassEdge.top,
          region: MuseGlassRegion.bar,
          child: Material(
            key: const ValueKey('muse_dock_docked'),
            type: MaterialType.transparency,
            child: Padding(
              padding: EdgeInsets.only(bottom: bottom),
              child: SizedBox(height: MuseSize.navBarHeight, child: items),
            ),
          ),
        ),
      );
    }
    // 1.20.0 方向 A: the bar lines up with the cards above (the page margin, the cards' 20 corners)
    // 1.31.0：浮条 = 玻璃 + 1 px 细边 + 浮起投影（浅色两层柔影，深色一圈压暗）
    return Padding(
      padding: EdgeInsets.fromLTRB(MuseSpace.s16, 0, MuseSpace.s16, bottom + MuseSpace.s8),
      child: DecoratedBox(
        key: const ValueKey('muse_dock_frame'),
        position: DecorationPosition.foreground,
        // 1.35.0：凸起栏的 1 px 细边（顶边高光由栏面自己画）
        decoration: ShapeDecoration(shape: MuseShape.of(MuseDSRadius.xl, side: BorderSide(color: mt.hairline))),
        child: DecoratedBox(
          // 1.35.0 凸起栏：圆角矩形投影（解析式快路径）垫在下面
          decoration: BoxDecoration(borderRadius: MuseShape.all(MuseDSRadius.xl), boxShadow: MuseRelief.raised(mt.dark)),
          child: MuseGlassLensGroup(
            index: index,
            style: lensStyle,
            glassLayer: false,
            child: GlassSurface(
              key: const ValueKey('muse_dock_glass'),
              radius: MuseDSRadius.xl,
              shape: MuseShape.of(MuseDSRadius.xl),
              interactive: true,
              region: MuseGlassRegion.bar,
              // 1.31.0：浮条底 94% 不透明（玻璃只剩一点透出的模糊），字和图标不再需要墨底
              // 1.35.0：底色是凸起的卡片面（[MuseNavBar.bar]，实色）
              child: Material(
                key: const ValueKey('muse_dock_floating'),
                color: MuseNavBar.bar(scheme).withValues(alpha: MuseDock.barOpacity),
                shape: MuseShape.of(MuseDSRadius.xl),
                child: MuseLensBackdrop(
                  lensKey: const ValueKey('muse_dock_lens'),
                  child: Padding(
                    padding: const EdgeInsets.all(MuseSpace.s4),
                    child: SizedBox(height: MuseSize.dockHeight, child: row),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DockItem extends StatelessWidget {
  /// 浮条格子的上下内缩：默认 [MuseDockSize.lensInset]；大字号时内容（配平 + 图标 + 间距 + 一行字）放不下就收小，最小 0
  static double _vInset(BuildContext context, TextStyle label) {
    final size = label.fontSize ?? MuseTextLevel.footnote.size;
    final line = MediaQuery.textScalerOf(context).scale(size) * (label.height ?? 1);
    final need = MuseDockSize.labelBalance + MuseDockSize.icon + MuseSpace.s4 + line;
    return ((MuseSize.dockHeight - need) / 2).clamp(0.0, MuseDockSize.lensInset);
  }

  const _DockItem({required this.index, required this.selected, required this.block, required this.label, required this.onTap, required this.icon, this.onBar = false, this.iconFor});

  /// 1.34.0：在深玻璃浮条上（未选中的字用栏上的白）；字和图标跟着选中块变色（[MuseLensTint]）
  final bool onBar;

  /// 1.34.0：按颜色画图标（跟着选中块变色时用）
  final Widget Function(Color color)? iconFor;

  final int index;
  final bool selected;

  /// the indicator covers icon and label (floating bar) instead of a pill behind the icon
  final bool block;
  final String label;
  final VoidCallback onTap;
  final Widget icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final iconFor = this.iconFor;
    // 1.34.0 Inlet：字和图标的颜色按选中块盖住这一格多少过渡（白 ↔ 主题字色），静止时与选中状态一致
    final Widget content = onBar && iconFor != null
        ? MuseLensTint(
            index: index,
            selected: selected,
            builder: (context, cover) {
              final c = Color.lerp(MuseNavBar.onBar(scheme), museDockOnCell(context, scheme), cover)!;
              return _content(context, scheme, c, iconFor(c));
            },
          )
        : _content(context, scheme, selected ? museDockOnCell(context, scheme) : MuseNavBar.onBar(scheme), icon);
    return Semantics(
      selected: selected,
      button: true,
      label: museZh(label),
      // 1.34.0：深玻璃浮条上不画水波（选中块按下即动，就是按压反馈；白色水波在深色栏上很突兀）
      child: InkResponse(
        onTap: onTap,
        highlightShape: BoxShape.rectangle,
        splashFactory: onBar ? NoSplash.splashFactory : null,
        highlightColor: onBar ? MusePalette.transparent : null,
        child: content,
      ),
    );
  }

  Widget _content(BuildContext context, ColorScheme scheme, Color fg, Widget icon) {
    final base = MuseTextLevel.footnote.style(
      context,
      color: fg,
      // 1.20.0: the two weights the Chinese face has (600 / 400)
      weight: selected ? FontWeight.w600 : FontWeight.w400,
    );
    final text = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.fade,
      // 1.22.0 第 2 段：字的墨底（栏的着色底很淡）；选中格在不透明的透镜底上，不用墨底
      // 1.31.0：浮条底近乎实色（卡片色 94%），浮条上的字不再加墨底；贴边底栏仍是淡玻璃，保留
      style: selected || block ? base : base.copyWith(shadows: museGlassHaloShadows(scheme)),
    );
    // 选中底色由透镜画（MuseGlassLensGroup），这里只占位、给透镜定位；图标在透镜经过时放大
    return block
        ? Padding(
            // 1.31.0：选中块在格子里四边等距内缩；大字号放不下时先收上下内缩（不溢出），左右照旧
            padding: EdgeInsets.symmetric(horizontal: MuseDockSize.lensInset, vertical: _vInset(context, base)),
            child: MuseLensSlot(
              key: const ValueKey('muse_dock_indicator'),
              index: index,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  // 1.31.0：光学配平——图标 24 框里绘制区上方留 2，文字行框里墨迹下方留约 2.6，整组墨迹偏上 0.3；
                  // 顶上补 0.6 让「图标绘制区 + 文字墨迹」正好落在格子中线（412×915、2.2 倍真字体实测）
                  const SizedBox(height: MuseDockSize.labelBalance),
                  icon,
                  const SizedBox(height: MuseSpace.s4),
                  // 1.40.0：大字号放不下时缩小，最多缩到实际 14
                  Flexible(child: MuseFloorFit(smallest: base.fontSize ?? MuseTextLevel.footnote.size, reflow: false, alignment: Alignment.center, child: text)),
                ],
              ),
            ),
          )
        : Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const SizedBox(height: MuseDockSize.labelBalance),
              MuseLensSlot(
                key: const ValueKey('muse_dock_indicator'),
                index: index,
                child: Container(width: MuseSize.navIndicatorWidth, height: MuseSize.navIndicatorHeight, alignment: Alignment.center, child: icon),
              ),
              const SizedBox(height: MuseSpace.s4),
              text,
            ],
          );
  }
}

/// Collapsed rail (icons) or expanded sidebar (icons + labels) with the extras under a divider.
class MuseSidebar extends StatelessWidget {
  const MuseSidebar({
    super.key,
    required this.expanded,
    required this.canExpand,
    required this.index,
    required this.extras,
    required this.selectedExtra,
    required this.onTap,
    required this.onExtra,
    required this.onToggle,
    required this.icon,
  });

  final bool expanded;
  final bool canExpand;

  /// selected tab (-1 while an extra is showing)
  final int index;
  final List<MuseShellExtra> extras;
  final MuseShellExtra? selectedExtra;
  final ValueChanged<int> onTap;
  final ValueChanged<MuseShellExtra> onExtra;
  final VoidCallback onToggle;
  final Widget Function(int i, Color color) icon;

  /// sidebar row geometry (tool/smoke/app_smoke.ps1 clicks by these)
  /// 1.19.1 A7: the header is the 48 high brand row (was a 56 high toggle row)
  static const headerHeight = MuseDesk.sidebarBrand;
  static const itemHeight = MuseSize.button + MuseSpace.s4;

  /// 1.19.1 A7: the sidebar's own fill (a level apart from the page, with a hairline at its edge).
  static Color fill(ColorScheme s) => s.surfaceContainerLow;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget row({required bool selected, required Widget leading, required String label, required VoidCallback onTap, Key? key}) =>
        MuseNavItem(key: key, selected: selected, expanded: expanded, leading: leading, label: label, onTap: onTap);

    // 1.35.0 拟物导航栏：侧栏是纯色凸起面（与手机浮条同一套），未选中用次要字色
    final onBar = MuseNavBar.onBar(scheme);
    final toggle = IconButton(
      key: const ValueKey('muse_sidebar_toggle'),
      tooltip: museZh(expanded ? '收起侧栏' : '展开侧栏'),
      color: onBar,
      icon: Icon(expanded ? Icons.menu_open_outlined : Icons.menu_outlined, color: onBar),
      onPressed: onToggle,
    );
    final logo = Assets.images.logo.svg(width: MuseDesk.brandIcon, height: MuseDesk.brandIcon);
    return AnimatedContainer(
      key: ValueKey(expanded ? 'muse_sidebar_expanded' : 'muse_sidebar_collapsed'),
      duration: museMotion(context),
      curve: MuseMotion.curve,
      width: expanded ? MuseSize.navSidebarExpanded : MuseSize.navRailCollapsed,
      // 1.35.0：侧栏纯色（原两段渐变去掉），右沿 1 px 细边与内容区分开
      decoration: BoxDecoration(
        color: MuseNavBar.bar(scheme),
        border: Border(right: BorderSide(color: MuseTheme.of(context).hairline)),
      ),
      child: MuseGlassLensGroup(
        index: index,
        // 1.30.0：侧栏不盖透镜玻璃（选中项图标与竖条曾被盖住），选中底 + 竖条按弹簧在项间滑动
        glassLayer: false,
        style: MuseLensStyle(
          // 1.35.0：选中项 = 凹槽（实色底 + 内阴影）+ 左侧主题色竖条，与手机浮条同一套
          shape: MuseShape.of(MuseDesk.navRadius),
          fill: MuseFlight.of(context)?.well ?? MuseNavBar.cell(scheme),
          marker: MuseFlight.of(context) != null ? MuseFlight.selected : scheme.primary,
          markerSize: const Size(MuseDesk.navIndicatorWidth, MuseDesk.navIndicatorHeight),
          sunken: scheme.brightness == Brightness.dark,
        ),
        child: GlassSurface(
          key: const ValueKey('muse_sidebar_glass'),
          interactive: true,
          tint: false,
          region: MuseGlassRegion.bar,
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              // 1.19.1 A7: brand row — the app icon + 穿云, the collapse toggle at its end
              SizedBox(
                key: const ValueKey('muse_sidebar_brand'),
                height: headerHeight,
                child: expanded
                    ? Padding(
                        padding: const EdgeInsetsDirectional.only(start: MuseSpace.s24, end: MuseSpace.s4),
                        child: Row(
                          children: [
                            ClipRSuperellipse(borderRadius: MuseRadius.smallAll, child: logo),
                            const SizedBox(width: MuseSpace.s8),
                            Expanded(
                              child: Text(
                                Constants.appName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: MuseTextLevel.secondary.style(context, color: onBar, weight: FontWeight.w600),
                              ),
                            ),
                            if (canExpand) toggle,
                          ],
                        ),
                      )
                    : Center(
                        child: canExpand ? toggle : ClipRSuperellipse(borderRadius: MuseRadius.smallAll, child: logo),
                      ),
              ),
              // 1.22.0 第 2 段：选中块是一块会上下移动的玻璃透镜（主题色 10% 底 + 左侧竖条，见 muse_liquid.dart）
              MuseLensBackdrop(
                lensKey: const ValueKey('muse_nav_lens'),
                child: Column(
                  children: [
                    for (var i = 0; i < museShellActions.length; i++)
                      // 1.34.0 Inlet：字和图标跟着选中块变色（深玻璃上白、页面色缺口里主题字色）
                      MuseLensTint(
                        index: i,
                        selected: i == index,
                        builder: (context, cover) => MuseNavItem(
                          key: ValueKey('muse_nav_$i'),
                          lensIndex: i,
                          selected: i == index,
                          expanded: expanded,
                          leading: icon(i, Color.lerp(onBar, museDockOnCell(context, scheme), cover)!),
                          label: museShellActions[i].title,
                          onBar: true,
                          cover: cover,
                          onTap: () => onTap(i),
                        ),
                      ),
                  ],
                ),
              ),
              if (extras.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: MuseSpace.s24, vertical: MuseSpace.s8),
                  child: Divider(height: MuseSize.hairline, thickness: MuseSize.hairline, color: scheme.outlineVariant),
                ),
              for (final e in extras)
                row(
                  key: ValueKey('muse_nav_${e.route}'),
                  selected: e == selectedExtra,
                  leading: Icon(e.icon, color: e == selectedExtra ? scheme.accentText : scheme.onSurfaceVariant),
                  label: e.title,
                  onTap: () => onExtra(e),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 1.19.1 A7: one sidebar entry in the Windows 11 manner — a 6 rounded block; selected = the
/// accent at 10 % with a 3×16 accent bar on its left; hover 6 % / pressed 9 % of onSurface;
/// keyboard focus = a 2 px accent ring. Hover / press come from pointer events only (no timer).
class MuseNavItem extends StatefulWidget {
  const MuseNavItem({super.key, required this.selected, required this.expanded, required this.leading, required this.label, required this.onTap, this.lensIndex, this.onBar = false, this.cover});

  /// 1.34.0：选中块盖住这一项多少（0..1，null = 按 [selected]）；字色按它在栏上的白与正文色之间过渡
  final double? cover;

  /// 1.34.0：在深玻璃侧栏上——未选中的字用栏上的白，悬停 / 按下用白色淡底，焦点环用白
  final bool onBar;

  final bool selected;
  final bool expanded;
  final Widget leading;
  final String label;
  final VoidCallback onTap;

  /// 1.22.0 第 2 段：在一组透镜里的位置（null = 不在透镜组里，选中底色和竖条自己画）
  final int? lensIndex;

  /// the fill for a state (tests compare against it)
  static Color fillFor(ColorScheme s, {required bool selected, bool hover = false, bool pressed = false}) {
    if (selected) return s.primary.withValues(alpha: MuseDesk.selectedAlpha);
    if (pressed) return s.onSurface.withValues(alpha: MuseDesk.pressAlpha);
    if (hover) return s.onSurface.withValues(alpha: MuseDesk.hoverAlpha);
    return MusePalette.transparent;
  }

  @override
  State<MuseNavItem> createState() => _MuseNavItemState();
}

class _MuseNavItemState extends State<MuseNavItem> {
  bool _hover = false;
  bool _pressed = false;
  bool _focus = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final selected = widget.selected;
    final expanded = widget.expanded;
    final onBar = widget.onBar && !selected;
    final color = widget.onBar
        ? Color.lerp(MuseNavBar.onBar(scheme), museDockOnCell(context, scheme), widget.cover ?? (selected ? 1 : 0))!
        : (selected ? scheme.onSurface : scheme.onSurfaceVariant);
    final lens = widget.lensIndex;
    // 在透镜组里时选中底色和竖条由透镜画，这里只留悬停 / 按下
    final fill = onBar
        ? MuseNavItem.fillFor(scheme, selected: false, hover: _hover, pressed: _pressed)
        : MuseNavItem.fillFor(scheme, selected: selected && lens == null, hover: _hover, pressed: _pressed);
    final shape = MuseShape.of(
      MuseDesk.navRadius,
      side: _focus ? BorderSide(color: scheme.primary, width: MuseDesk.focusRing) : BorderSide.none,
    );
    // 1.22.0 第 2 段：每一项自成一个读屏节点（透镜组把各项放进了同一列，不让它们并到一起）
    return Semantics(
      container: true,
      child: SizedBox(
        height: MuseSidebar.itemHeight,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: MuseSpace.s12, vertical: MuseSpace.s4),
          child: _slot(
            lens,
            Semantics(
              selected: selected,
              button: true,
              label: museZh(widget.label),
              child: Material(
                key: const ValueKey('muse_nav_fill'),
                color: fill,
                shape: shape,
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: widget.onTap,
                  onHover: (v) => setState(() => _hover = v),
                  onHighlightChanged: (v) => setState(() => _pressed = v),
                  onFocusChange: (v) => setState(() => _focus = v),
                  overlayColor: const WidgetStatePropertyAll(MusePalette.transparent),
                  splashFactory: NoSplash.splashFactory,
                  child: Tooltip(
                    message: museZh(expanded ? '' : widget.label),
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: Row(
                            mainAxisAlignment: expanded ? MainAxisAlignment.start : MainAxisAlignment.center,
                            children: [
                              if (expanded) const SizedBox(width: MuseSpace.s12),
                              if (lens != null) MuseLensSlot(index: lens, locate: false, child: widget.leading) else widget.leading,
                              if (expanded) ...[
                                const SizedBox(width: MuseSpace.s12),
                                Expanded(
                                  child: Text(
                                    widget.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: MuseTextLevel.body
                                        .style(context, color: color, weight: selected ? FontWeight.w600 : FontWeight.w400)
                                        .copyWith(shadows: widget.onBar ? null : museGlassHaloShadows(scheme)),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (selected && lens == null)
                          PositionedDirectional(
                            start: 0,
                            top: 0,
                            bottom: 0,
                            child: Center(
                              child: Container(
                                key: const ValueKey('muse_nav_indicator'),
                                width: MuseDesk.navIndicatorWidth,
                                height: MuseDesk.navIndicatorHeight,
                                decoration: BoxDecoration(color: scheme.primary, borderRadius: MuseRadius.fullAll),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static Widget _slot(int? lens, Widget child) => lens == null ? child : MuseLensSlot(index: lens, magnify: false, child: child);
}

/// 穿云 desktop: the scrollbar of whatever page is showing, drawn at the window's right edge.
class MuseEdgeScrollbar extends StatelessWidget {
  const MuseEdgeScrollbar({super.key, required this.child});

  final Widget child;

  static const thickness = MuseSpace.s4;

  static bool _isPageScroll(ScrollNotification n) => n.depth == 0 && n.metrics.axis == Axis.vertical;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.35);
    return RawScrollbar(
      thumbVisibility: false,
      trackVisibility: false,
      interactive: false,
      thickness: thickness,
      radius: const Radius.circular(thickness),
      thumbColor: color,
      crossAxisMargin: MuseSize.barGap,
      mainAxisMargin: MuseSpace.s4,
      fadeDuration: MuseMotion.common,
      timeToFade: MuseMotion.skeletonPulse,
      notificationPredicate: _isPageScroll,
      child: ScrollConfiguration(behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false), child: child),
    );
  }
}
