// 穿云 1.3.0 - 首页 = dashboard: 「穿云」 title, a hero card (status, time · mode, big switch, current
// node → node picker) and a grid of equal tiles (网速 / 本次流量 / 剩余流量 / 到期 / 出口 IP).
// Long-press a tile to reorder / hide. On a wide window the node list sits in a right column.
// Part of 穿云 (GPLv3).

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter, PlatformDispatcher, lerpDouble;

import 'package:hiddify/features/muse/widget/muse_floor_fit.dart';
import 'package:hiddify/features/muse/home/node_quality.dart' show museNodeHistoryProvider, museTtfbProvider, museNodeQualityOf;
import 'package:hiddify/features/muse/logic/node_history.dart' show MuseNodeQuality;
import 'package:hiddify/features/muse/data/port_override.dart';
import 'package:hiddify/features/muse/widget/muse_fit_text.dart';
import 'package:hiddify/features/muse/widget/muse_haptics.dart';
import 'package:hiddify/features/muse/widget/muse_motion_widgets.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:hiddify/core/localization/zh_text.dart';
import 'package:hiddify/features/muse/glass/muse_glass.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hiddify/features/muse/settings/diagnose_sheet.dart' show museDiagnoseLocation;
import 'package:hiddify/features/muse/settings/more_settings.dart' show museRouteModeByWifi;
import 'package:hiddify/core/model/constants.dart';
import 'package:hiddify/core/notification/in_app_notification_controller.dart';
import 'package:hiddify/core/preferences/general_preferences.dart';
import 'package:hiddify/core/router/bottom_sheets/bottom_sheets_notifier.dart';
import 'package:hiddify/features/connection/model/connection_status.dart';
import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/muse/activity/activity_page.dart';
import 'package:hiddify/features/muse/data/changelog.dart';
import 'package:hiddify/features/muse/data/muse_prefs.dart';
import 'package:hiddify/features/muse/home/background_guard.dart';
import 'package:hiddify/features/muse/home/changelog_dialog.dart';
import 'package:hiddify/features/muse/home/clipboard_import.dart';
import 'package:hiddify/features/muse/home/core_watchdog.dart';
import 'package:hiddify/features/muse/home/exit_card.dart';
import 'package:hiddify/features/muse/data/power_state.dart' show museLowPowerProvider;
import 'package:hiddify/features/muse/home/first_guide.dart';
import 'package:hiddify/features/muse/home/health_banner.dart';
import 'package:hiddify/features/muse/home/home_data.dart';
import 'package:hiddify/features/muse/nodes/subs_sheet.dart' show museOpenSubscriptions, museShowSubsSheet;
import 'package:hiddify/features/muse/home/keep_alive_guide.dart';
import 'package:hiddify/features/muse/home/node_failover.dart';
import 'package:hiddify/features/muse/home/node_label.dart';
import 'package:hiddify/features/muse/home/node_memory.dart';
import 'package:hiddify/features/muse/home/reachability.dart';
import 'package:hiddify/features/muse/home/route_map/globe_geo.dart';
import 'package:hiddify/features/muse/home/route_map/muse_globe.dart';
import 'package:hiddify/features/muse/home/route_map/muse_route_map.dart';
import 'package:hiddify/features/muse/home/route_map/route_geo.dart';
import 'package:hiddify/features/muse/home/route_map/route_share.dart';
import 'package:hiddify/features/muse/local_api/local_api_providers.dart';
import 'package:hiddify/features/muse/logic/connect_flow.dart';
import 'package:hiddify/features/muse/logic/exit_check.dart';
import 'package:hiddify/features/muse/logic/stats_tools.dart' show MuseTrafficLog, museDayKey;
import 'package:hiddify/features/muse/logic/home_tiles.dart';
import 'package:hiddify/features/muse/logic/node_order.dart';
import 'package:hiddify/features/muse/logic/profile_tools.dart' show museOrderIds;
import 'package:hiddify/features/muse/logic/service_probe.dart';
import 'package:hiddify/features/muse/logic/unlock_check.dart';
import 'package:hiddify/features/muse/model/route_mode.dart';
import 'package:hiddify/features/muse/nodes/node_list.dart';
import 'package:hiddify/features/muse/home/exit_detail_sheet.dart';
import 'package:hiddify/features/muse/settings/service_mode_switch.dart';
import 'package:hiddify/features/muse/shell/muse_shell.dart';
import 'package:hiddify/features/muse/widget/grouped_list.dart';
import 'package:hiddify/features/muse/widget/muse_card.dart';
import 'package:hiddify/features/muse/widget/muse_common.dart';
import 'package:hiddify/features/muse/widget/muse_e2e_flags.dart';
import 'package:hiddify/features/muse/widget/muse_segmented.dart';
import 'package:hiddify/features/muse/widget/muse_split_flap.dart';
import 'package:hiddify/features/muse/widget/signal_arrow.dart';
import 'package:hiddify/features/profile/overview/profiles_notifier.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_board.dart';
import 'package:hiddify/features/muse/widget/flight_parts.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_flight.dart';
import 'package:hiddify/features/muse/logic/latency_cache.dart' show MuseDelayView, MuseDelayKind, museDelayView;
import 'package:hiddify/features/muse/widget/muse_sheet.dart';
import 'package:hiddify/features/muse/widget/muse_skeleton.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_color.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_glass.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_shape.dart';
import 'package:hiddify/features/profile/add/add_profile_modal.dart' show MuseAddAction;
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/features/proxy/overview/proxies_overview_notifier.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hiddify/gen/assets.gen.dart';
import 'package:hiddify/hiddifycore/generated/v2/hcore/hcore.pb.dart' show OutboundGroup, OutboundInfo, SystemInfo;
import 'package:hiddify/singbox/model/singbox_config_enum.dart';
import 'package:hiddify/utils/number_formatters.dart';
import 'package:hiddify/utils/platform_utils.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

part 'dashboard_cards.dart';
part 'route_card.dart';
part 'departure_board.dart';
part 'hero_card.dart';
part 'tile_grid.dart';
part 'tile_extras.dart';
part 'flight_home.dart';
part 'globe_card.dart';

/// Content width from which the node list is shown as a right-hand column.
const museHomeSideListWidth = 1000.0;

class MuseHomePage extends HookConsumerWidget {
  const MuseHomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasProfile = ref.watch(museHasProfileProvider);

    // 1.2.8: 更新说明, once per new version. 1.5.0: only for a feature release (x.Y); a small
    // update leaves a dot on 设置 › 关于 › 更新内容 instead.
    final appVersion = ref.watch(museAppVersionProvider);
    useEffect(() {
      if (hasProfile == null || appVersion == null) return null;
      final shown = ref.read(Preferences.museChangelogShown);
      final seen = ref.read(MusePrefs.changelogSeen);
      if (shown == appVersion) {
        // shown by a version before 1.5.0, which didn't record it as seen
        if (seen.isEmpty) Future.microtask(() => ref.read(MusePrefs.changelogSeen.notifier).update(appVersion));
        return null;
      }
      final notes = museChangelogToShow(version: appVersion, shown: shown, introDone: hasProfile);
      Future.microtask(() async {
        await ref.read(Preferences.museChangelogShown.notifier).update(appVersion);
        // a new user has nothing to compare with: nothing unread
        if (!hasProfile) await ref.read(MusePrefs.changelogSeen.notifier).update(appVersion);
        if (notes == null || !context.mounted) return;
        await showMuseChangelogDialog(context, ref, version: appVersion, notes: notes);
      });
      return null;
    }, [hasProfile, appVersion]);

    // 1.16.0 B10: 新用户一步引导 — once, on a new install only (decided before the 更新说明 effect
    // above records this version)
    final guideChecked = useRef(false);
    useEffect(() {
      if (hasProfile == null || guideChecked.value) return null;
      guideChecked.value = true;
      // read now, before the 更新说明 microtask records this version
      final shownBefore = ref.read(Preferences.museChangelogShown);
      Future.microtask(() {
        if (context.mounted) {
          return museMaybeShowFirstGuide(context, ref, hasProfile: hasProfile, changelogShown: shownBefore, qr: museFirstRunQr());
        }
      });
      return null;
    }, [hasProfile]);
    // the subscription added from the guide → 「现在连接？」 once
    ref.listen<bool?>(museHasProfileProvider, (prev, next) {
      if (prev != true && next == true && ref.read(museGuideAwaitConnectProvider) && context.mounted) {
        museGuideAskConnect(context, ref);
      }
    });

    // 1.3.0: a subscription link on the clipboard puts a dot on 添加 (no banner)
    useMuseClipboardWatcher(ref);
    // 1.19.1 A4 / A6: a computer window gets the desk layout. 1.19.2: no big 「穿云」 title on any
    // window or phone (the side bar's brand row and the window's title bar already say it) — the top
    // is one 48 high tool row (subscription · nodes, and 编辑首页) in its place.
    // 1.39.0 主题风格「飞行仪表台」：手机与电脑都是仪表台首页（宽窗口居中一列）；没有订阅 / 读取中仍走原来的空状态
    if (MuseFlight.of(context) != null && hasProfile == true) {
      return const MuseScaffold(large: true, title: Constants.appName, showAppBar: false, body: MuseFlightHome());
    }
    final desk = museDeskWide(context) && hasProfile == true;
    // 1.24.0：手机 / 窄窗的首页 = 航图 + 底部连接条（电脑双栏不变）；1.25.0 经典首页已删
    // 1.35.0：底部「当前节点」浮条删去（与出发板「节点」行重复，且压住下方卡片）；连接键回到出发板
    const dock = false;
    final Widget body;
    if (desk) {
      body = const MuseDeskHome();
    } else {
      final list = LayoutBuilder(
        builder: (context, constraints) {
          final side = constraints.maxWidth >= museHomeSideListWidth && hasProfile == true;
          // 1.34.0：右边已有节点栏时不再显示「换乘」
          final dashboard = _Dashboard(hasProfile: hasProfile, dock: dock, transfer: !side);
          if (!side) return dashboard;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: dashboard),
              SizedBox(width: MuseSize.sideColumn, child: _sideNodes(context)),
              const SizedBox(width: MuseSpace.s8),
            ],
          );
        },
      );
      body = hasProfile == true
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 1.35.0：订阅名在出发板「订阅」行里，手机顶上只留「编辑首页」
                const MuseDeskToolRow(speedTest: false, subscription: false),
                Expanded(child: list),
              ],
            )
          : list;
    }
    return MuseScaffold(
      large: true,
      title: Constants.appName,
      showAppBar: false,
      // no app bar: the page itself keeps clear of the status bar
      body: SafeArea(
        bottom: false,
        left: false,
        right: false,
        child: body,
      ),
    );
  }
}

/// The node list as a right-hand column (title 「节点」 over the embedded list).
Widget _sideNodes(BuildContext context) => Column(
  key: const ValueKey('home_side_nodes'),
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    Padding(
      padding: const EdgeInsets.fromLTRB(MuseSpace.s16 + MuseSpace.s4, 0, MuseSpace.s16, MuseSpace.s4),
      child: Text('节点', style: MuseType.title(context)),
    ),
    const Expanded(child: MuseNodeList(embedded: true)),
  ],
);

/// 1.19.1 A4: 首页 on a computer window, laid out by the **window** width (1.19.0 compared the
/// content width with 1000, so a 1000–1219 window got the phone column stretched):
/// ≥ 900 two columns — 连接卡 + 路由图 on the left (58 %), the tiles on the right; ≥ 1280 the node
/// list as a third column. One scroll view (pull to refresh still works), no new timers.
class MuseDeskHome extends ConsumerWidget {
  const MuseDeskHome({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final width = MediaQuery.sizeOf(context).width;
    final three = width >= MuseDesk.threeColumn;
    final margin = MuseSpace.page(context);
    final scroll = RefreshIndicator(
      key: const ValueKey('home_pull_refresh'),
      onRefresh: () => museNodePull(ref),
      color: museBrandOf(context),
      notificationPredicate: (n) => n.depth == 0,
      child: ListView(
        key: const ValueKey('home_dashboard'),
        padding: EdgeInsets.fromLTRB(margin, MuseSpace.s4, three ? MuseSpace.s8 : margin, museScrollEndGap(context)),
        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        children: [
          const MuseHealthBanner(),
          Row(
            key: const ValueKey('home_desk_columns'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: (MuseDesk.leftShare * 100).round(),
                child: Column(
                  key: const ValueKey('home_desk_left'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 1.19.1: 「能不能用、连到哪」 first on a computer. 1.20.0: the map is inside the card
                    const MuseHeroCard(),
                    // 1.34.0：换乘时刻表（三栏时右边已有节点栏，不显示）
                    if (!three) ...[const SizedBox(height: MuseHomeA.gap), const MuseTransferRows()],
                    // 1.44.0：航线地球（可关）
                    const SizedBox(height: MuseHomeA.gap),
                    const MuseGlobeCard(),
                  ],
                ),
              ),
              const SizedBox(width: MuseHomeA.gap),
              Expanded(
                flex: 100 - (MuseDesk.leftShare * 100).round(),
                child: Column(
                  key: const ValueKey('home_desk_right'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 1.35.1：底部「编辑首页」入口去掉，编辑只走右上角铅笔（home_edit_button）
                    const MuseTileGrid(),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1.35.0 去重（规格 §5）：订阅名在出发板「订阅」行（⇅ 就地切换），工具行不再重复写订阅名
        const MuseDeskToolRow(subscription: false),
        Expanded(
          // 1.19.2: two columns only when the page itself (window minus the side bar) has room for
          // them; a narrower one gets the single column under the same tool row
          child: LayoutBuilder(
            builder: (context, c) {
              if (c.maxWidth < MuseDesk.twoColumnContent) return const _Dashboard(hasProfile: true);
              return three
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: scroll),
                        SizedBox(width: MuseDesk.nodeColumn, child: _sideNodes(context)),
                        const SizedBox(width: MuseSpace.s8),
                      ],
                    )
                  : scroll;
            },
          ),
        ),
      ],
    );
  }
}

/// 1.19.1 A6: the desk 首页's top row in place of the big 「穿云」 title: 「订阅名 · 38 个节点」 on the
/// left, 测速 and 编辑首页 on the right (48 high).
class MuseDeskToolRow extends ConsumerWidget {
  const MuseDeskToolRow({super.key, this.speedTest = true, this.subscription = true});

  /// 1.35.0：手机首页不显示订阅名（出发板有「订阅」行）
  final bool subscription;

  /// 1.19.2: the row also tops a phone's 首页 (in place of the 「穿云」 title), without 测速 there
  final bool speedTest;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mt = MuseTheme.of(context);
    final name = ref.watch(museActiveProfileNameProvider)?.trim();
    final running = ref.watch(museRunningProvider);
    final testing = ref.watch(museNodeTestStartedProvider) != null;
    // 1.20.2：只留订阅名，可点（▾ 打开与节点页标题同一个订阅弹层，就地、不切页）；节点数去掉
    final summary = subscription ? (name ?? '') : '';
    final margin = MuseSpace.page(context);
    return SizedBox(
      key: const ValueKey('home_desk_toolbar'),
      height: MuseDesk.toolRow,
      child: Padding(
        padding: EdgeInsetsDirectional.only(start: margin, end: margin - MuseSpace.s8),
        child: Row(
          children: [
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: summary.isEmpty
                    ? const SizedBox.shrink()
                    : Semantics(
                        button: true,
                        label: museZh('切换订阅，当前 $summary'),
                        excludeSemantics: true,
                        child: Material(
                          type: MaterialType.transparency,
                          child: InkWell(
                            key: const ValueKey('home_sub_switcher'),
                            borderRadius: MuseRadius.smallAll,
                            onTap: () => museShowSubsSheet(context),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: MuseSize.button),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: MuseSpace.s4),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Flexible(
                                      child: Text(
                                        summary,
                                        key: const ValueKey('home_desk_summary'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        // 1.20.0 方向 A: 15 / w400 secondary — the card titles' weight, not a heading
                                        style: MuseTextLevel.secondary.style(context, color: mt.text2),
                                      ),
                                    ),
                                    Icon(Icons.expand_more_outlined, size: MuseIconSize.small, color: mt.text2),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
              ),
            ),
            const SizedBox(width: MuseSpace.s8),
            // ≥ 1280 the node column beside has its own 测速
            if (speedTest && MediaQuery.sizeOf(context).width < MuseDesk.threeColumn)
              TextButton.icon(
                key: const ValueKey('home_desk_speedtest'),
                style: TextButton.styleFrom(foregroundColor: museBrandOf(context), shape: MuseShape.full),
                // 测速 needs a running core (the same rule as on 节点)
                onPressed: running && !testing ? () => museRunNodeTest(ref) : null,
                icon: const Icon(Icons.speed_outlined, size: MuseIconSize.small),
                label: Text(testing ? '测延迟中' : '测延迟'),
              ),
            IconButton(
              key: const ValueKey('home_edit_button'),
              tooltip: museZh('编辑首页'),
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => showMuseTileEditor(context),
            ),
          ],
        ),
      ),
    );
  }
}

class _Dashboard extends ConsumerWidget {
  const _Dashboard({required this.hasProfile, this.dock = false, this.transfer = true});

  /// 1.24.0：底部连接条显示时，连接卡不带连接钮 / 节点行，列表末尾多留连接条的高度
  final bool dock;

  /// 1.34.0：出发板下方的「换乘」时刻表（旁边已有节点栏时不显示）
  final bool transfer;

  final bool? hasProfile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final margin = MuseSpace.page(context);
    // 1.5.0: the dashboard's outline while the subscriptions are read
    if (hasProfile == null) {
      return ListView(padding: EdgeInsets.fromLTRB(margin, MuseSpace.s4, margin, museScrollEndGap(context)), children: [MuseSkeleton.dashboard()]);
    }
    if (hasProfile == false) return const _EmptyState();
    // 1.19.0: 新首页 = 路由弧线图 + 经典首页的全部内容；经典首页 = 1.18 的首页原样
    // 1.20.0: the map is the connect card's middle now (MuseHeroCard reads the style itself)
    // 1.23.0 P2：连接卡滚到工具行下面、内容滚到底栏时不再硬切：顶 16、底 24 渐隐
    return MuseScrollEdge(
      key: const ValueKey('home_scroll_edge'),
      child: RefreshIndicator(
        key: const ValueKey('home_pull_refresh'),
        onRefresh: () => museNodePull(ref),
        color: museBrandOf(context),
        notificationPredicate: (n) => n.depth == 0,
        child: ListView(
          key: const ValueKey('home_dashboard'),
          padding: EdgeInsets.fromLTRB(margin, MuseSpace.s4, margin, museScrollEndGap(context, dock ? MuseSpace.s16 + MuseDockSize.reserve : MuseSpace.s32)),
          physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
          children: [
            // 1.13.0: 安全模式 / 被其他 VPN 断开 / 上次异常 / 连接没有成功 (only when one applies)
            const MuseHealthBanner(),
            MuseHeroCard(dock: dock),
            const SizedBox(height: MuseHomeA.gap),
            if (transfer) ...[const MuseTransferRows(), const SizedBox(height: MuseHomeA.gap)],
            // 1.35.1：底部「编辑首页」入口去掉（用户要求），编辑只走右上角铅笔（home_edit_button）；
            // 长按磁贴打开编辑器照旧
            const MuseTileGrid(),
            // 1.44.0：航线地球（简洁版，可关；放在磁贴之后，不挤占连接卡与读数）
            const SizedBox(height: MuseHomeA.gap),
            const MuseGlobeCard(),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- hero card

/// 连接 / 取消 / 断开：首页连接卡与 1.24.0 底部连接条共用（没有订阅时先弹添加订阅）。
Future<void> _museToggleConnect(WidgetRef ref, MuseConnectAction action) async {
  final notifier = ref.read(connectionNotifierProvider.notifier);
  if (action == MuseConnectAction.ignore) return;
  if (action == MuseConnectAction.connect && ref.read(museActiveProfileIdProvider) == null) {
    await ref.read(bottomSheetsNotifierProvider.notifier).showAddProfile();
    return;
  }
  await notifier.toggleConnection();
}

/// 1.5.0: the core's status as the connect button sees it; [preparing] (config being built, the
/// core not asked yet) counts as connecting.
MuseLinkState museLinkStateOf(ConnectionStatus? status, {bool preparing = false}) => switch (status) {
  Connected() => MuseLinkState.connected,
  Connecting() => MuseLinkState.connecting,
  Disconnecting() => MuseLinkState.disconnecting,
  _ => preparing ? MuseLinkState.connecting : MuseLinkState.disconnected,
};

enum _HeroState { idle, connecting, connected }
