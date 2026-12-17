// 穿云 1.3.0 - 首页 = dashboard: 「穿云」 title, a hero card (status, time · mode, big switch, current
// node → node picker) and a grid of equal tiles (网速 / 本次流量 / 剩余流量 / 到期 / 出口 IP / 去广告).
// Long-press a tile to reorder / hide. On a wide window the node list sits in a right column.
// Part of 穿云 (GPLv3).

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter, lerpDouble;

import 'package:hiddify/features/muse/data/port_override.dart';
import 'package:hiddify/features/muse/home/node_memory.dart' show museNodeSwitchingProvider;
import 'package:hiddify/features/muse/widget/muse_haptics.dart';
import 'package:hiddify/features/muse/widget/muse_motion_widgets.dart';
import 'package:flutter/material.dart';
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
import 'package:hiddify/features/muse/home/first_guide.dart';
import 'package:hiddify/features/muse/home/health_banner.dart';
import 'package:hiddify/features/muse/home/home_data.dart';
import 'package:hiddify/features/muse/nodes/subs_sheet.dart' show museOpenSubscriptions, museShowSubsSheet;
import 'package:hiddify/features/muse/home/keep_alive_guide.dart';
import 'package:hiddify/features/muse/home/node_failover.dart';
import 'package:hiddify/features/muse/home/node_label.dart';
import 'package:hiddify/features/muse/home/reachability.dart';
import 'package:hiddify/features/muse/home/route_map/muse_route_map.dart';
import 'package:hiddify/features/muse/home/route_map/route_geo.dart';
import 'package:hiddify/features/muse/home/route_map/route_share.dart';
import 'package:hiddify/features/muse/local_api/local_api_providers.dart';
import 'package:hiddify/features/muse/logic/connect_flow.dart';
import 'package:hiddify/features/muse/logic/exit_check.dart';
import 'package:hiddify/features/muse/logic/stats_tools.dart' show MuseTrafficLog, museDayKey;
import 'package:hiddify/features/muse/logic/home_tiles.dart';
import 'package:hiddify/features/muse/logic/node_order.dart';
import 'package:hiddify/features/muse/logic/node_prefs.dart';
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
import 'package:hiddify/features/muse/widget/muse_tokens_board.dart';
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
    final desk = museDeskWide(context) && hasProfile == true;
    // 1.24.0：手机 / 窄窗的首页 = 航图 + 底部连接条（电脑双栏不变）；1.25.0 经典首页已删
    final dock = !desk && hasProfile == true && MediaQuery.sizeOf(context).width < museHomeSideListWidth;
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
                const MuseDeskToolRow(speedTest: false),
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
        child: dock
            ? Stack(
                children: [
                  Positioned.fill(child: body),
                  const MuseConnectDock(),
                ],
              )
            : body,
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
                    const MuseTileGrid(),
                    const SizedBox(height: MuseSpace.s8),
                    Center(
                      child: TextButton.icon(
                        key: const ValueKey('home_edit_tiles'),
                        style: TextButton.styleFrom(foregroundColor: museBrandOf(context), shape: MuseShape.full),
                        onPressed: () => showMuseTileEditor(context),
                        icon: const Icon(Icons.dashboard_customize_outlined, size: MuseIconSize.small),
                        label: const Text('编辑首页'),
                      ),
                    ),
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
        const MuseDeskToolRow(),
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
  const MuseDeskToolRow({super.key, this.speedTest = true});

  /// 1.19.2: the row also tops a phone's 首页 (in place of the 「穿云」 title), without 测速 there
  final bool speedTest;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mt = MuseTheme.of(context);
    final name = ref.watch(museActiveProfileNameProvider)?.trim();
    final running = ref.watch(museRunningProvider);
    final testing = ref.watch(museNodeTestStartedProvider) != null;
    // 1.20.2：只留订阅名，可点（▾ 打开与节点页标题同一个订阅弹层，就地、不切页）；节点数去掉
    final summary = name ?? '';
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
                        label: '切换订阅，当前 $summary',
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
              tooltip: '编辑首页',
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
            const MuseTileGrid(),
            const SizedBox(height: MuseSpace.s8),
            // 1.6.3: the editor at the end of the tiles too
            Center(
              child: TextButton.icon(
                key: const ValueKey('home_edit_tiles'),
                style: TextButton.styleFrom(foregroundColor: museBrandOf(context), shape: MuseShape.full),
                onPressed: () => showMuseTileEditor(context),
                icon: const Icon(Icons.dashboard_customize_outlined, size: MuseIconSize.small),
                label: const Text('编辑首页'),
              ),
            ),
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

class MuseHeroCard extends HookConsumerWidget {
  const MuseHeroCard({super.key, this.dock = false});

  /// 1.24.0：手机首页的连接钮和当前节点搬到底部连接条（[MuseConnectDock]），卡里只留状态与更大的航图
  final bool dock;

  /// 1.6.0 C11: how many times the card was built (the perf test reads it).
  @visibleForTesting
  static int debugBuilds = 0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    debugBuilds++;
    final mt = MuseTheme.of(context);
    final connection = ref.watch(museConnectionProvider);
    // first time connected: one-time 「允许后台运行」 hint (1.10.0: the only background prompt left)
    ref.listen(museConnectionProvider, (prev, next) {
      if (prev?.valueOrNull is! Connected && next.valueOrNull is Connected) museMaybeShowKeepAliveGuide(context, ref);
    });
    // 1.4.1 Android: killed by the system in the background since the last start → recorded only
    // (1.10.0: no dialog)
    useEffect(() {
      if (!PlatformUtils.isAndroid) return null;
      unawaited(museCheckBackgroundKill(ref));
      return null;
    }, const []);
    final since = ref.watch(museConnectedSinceProvider).valueOrNull;
    final recovering = ref.watch(museWatchdogRecoveringProvider);
    final failoverFrom = ref.watch(museFailoverFromProvider);
    final mode = ref.watch(ConfigOptions.museRouteMode);

    // 1.6.0 C11: the timer ticks in its own small widget (the card no longer rebuilds every second)

    final status = connection.valueOrNull;
    final connected = status is Connected;
    // 1.5.0: 准备配置 (the core not asked yet) already counts as connecting
    final preparing = ref.watch(museConnectPreparingProvider) && !(status?.isConnected ?? false) && !(status?.isSwitching ?? false);
    final link = museLinkStateOf(status, preparing: preparing);
    final busy = link == MuseLinkState.connecting || link == MuseLinkState.disconnecting;
    final recoveringNow = PlatformUtils.isWindows && recovering && status is Connecting;
    final failed = connection.hasError && !connected && !busy;
    final state = connected ? _HeroState.connected : (busy ? _HeroState.connecting : _HeroState.idle);
    final reach = ref.watch(museReachProvider);
    final stage = museConnectStageFor(link, preparing: preparing, reachChecking: reach == MuseReach.checking || reach == MuseReach.unknown);
    final label = switch (link) {
      MuseLinkState.connected => '已连接',
      MuseLinkState.connecting when recoveringNow => '正在恢复',
      MuseLinkState.connecting => '连接中',
      MuseLinkState.disconnecting => '断开中',
      _ when failed => '连接失败',
      _ => '未连接',
    };
    // 1.5.0: the button as a state machine — 连接中 cancels, 断开中 ignores taps
    final action = museConnectActionFor(link);

    Future<void> toggle() => _museToggleConnect(ref, action);

    // 1.20.0 方向 A: the card stays neutral in every state — colour lives on the map only (the
    // node's country), the ▶ glyph and the status lights
    final fg = mt.text1;
    final fg2 = mt.text2;
    final switchEnabled = action != MuseConnectAction.ignore;
    final desk = museDeskWide(context);
    // 1.20.1 首页风格（1.25.0：细线 / 航图）：同一张卡、同样的内容，按 [MuseHomeLook] 换表面、圆角、字阶与连接钮
    final look = ref.watch(museHomeLookProvider);
    final kind = look.kind;
    final pad = desk ? look.padDesk : look.pad;
    final linked = museLinkedColor(Theme.of(context).colorScheme, mt.card);
    // 1.34.0 出发板：卡片是伪玻璃，板面色（翻牌片中缝、航图描边、渐隐）取玻璃上下沿的中间
    final scheme = Theme.of(context).colorScheme;
    final board = museBoardSurface(scheme, mt.card);
    final flaps = MuseFlapColors.of(scheme, board);

    Widget labelText(TextStyle style) => AnimatedSwitcher(
      duration: museMotion(context),
      switchInCurve: museCurve(context),
      child: MuseSweep(
        key: ValueKey(label),
        active: link == MuseLinkState.connecting,
        // 1.31.0：「已连接」出现时逐字淡入上浮（一次性，≤ 320ms）；其余状态字照旧
        child: link == MuseLinkState.connected
            ? MuseTextReveal(label, textKey: ValueKey(label), style: style)
            : Text(
                label,
                key: ValueKey(label),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style.copyWith(color: failed ? MusePalette.red : style.color),
              ),
      ),
    );
    final statusIcons = <Widget>[
      if (connected && recovering)
        Padding(
          padding: const EdgeInsets.only(left: MuseSpace.s8),
          child: Icon(Icons.autorenew_outlined, key: const ValueKey('watchdog_icon'), size: MuseIconSize.small, color: fg2),
        ),
      if (connected && failoverFrom != null)
        Padding(
          padding: const EdgeInsets.only(left: MuseSpace.s8),
          child: Icon(Icons.swap_horiz_outlined, key: const ValueKey('failover_icon'), size: MuseIconSize.small, color: fg2),
        ),
    ];
    // 细线 / 数字：状态前一个小圆点（已连接 = 已连接色，其余 = 弱色；失败 = 红）
    final statusDot = look.statusDot <= 0
        ? null
        : Container(
            key: const ValueKey('home_status_dot'),
            width: look.statusDot,
            height: look.statusDot,
            decoration: BoxDecoration(color: failed ? MusePalette.red : (connected ? linked : mt.text3), shape: BoxShape.circle),
          );
    final deck = kind == MuseHomeLookKind.deck;
    final statusStyle = deck
        ? MuseTextLevel.pageTitle.style(context, color: fg, weight: look.statusWeight)
        : TextStyle(fontSize: look.status, height: MuseHomeA.statusLine, fontWeight: look.statusWeight, color: fg);
    final statusRow = Row(
      mainAxisSize: deck ? MainAxisSize.max : MainAxisSize.min,
      children: [
        if (statusDot != null) ...[statusDot, const SizedBox(width: MuseSpace.s8)],
        Flexible(child: labelText(statusStyle)),
        ...statusIcons,
      ],
    );
    final second = MuseTextLevel.secondary.style(context, color: fg2);
    final numberFace = TextStyle(fontFamily: MuseFont.family, fontFamilyFallback: MuseFont.fallback);
    final stageText = stage != null && !connected
        ? AnimatedSwitcher(
            duration: museMotion(context),
            child: Text('${stage.title}…', key: ValueKey('home_stage_${stage.name}'), maxLines: 1, overflow: TextOverflow.ellipsis, style: second),
          )
        : null;
    final uptimeStyle = second
        .merge(numberFace)
        .copyWith(
          fontSize: look.uptime,
          height: second.height,
          fontWeight: look.uptimeWeight,
          letterSpacing: look.uptimeTrack,
          color: deck ? fg : fg2,
        );
    // 1.34.0：时长是一排翻牌字（每秒只换字、不翻动）
    final uptime = since == null ? null : MuseUptimeText(since: since, style: uptimeStyle, flaps: flaps);
    final testingNote = stage == MuseConnectStage.testing && connected
        ? Text(
            '${stage!.title}…',
            key: const ValueKey('home_stage_testing'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: MuseTextLevel.footnote.style(context, color: fg2),
          )
        : null;
    final modePill = stage == null || connected ? _ModePill(mode: mode, look: look) : null;
    final Widget startButton = dock
        ? const SizedBox.shrink()
        : MuseStartButton(
            key: const ValueKey('home_connect_switch'),
            on: connected || busy,
            look: look,
            semanticLabel: switch (action) {
              MuseConnectAction.cancel => '取消连接',
              MuseConnectAction.disconnect => '断开',
              _ => '连接',
            },
            onTap: switchEnabled ? toggle : null,
          );

    final Widget headBody;
    switch (kind) {
      case MuseHomeLookKind.deck:
        // 1.25.0 航图：状态（28 号）+ 时长 / 模式在左，56 圆钮在右，整块压在航图下沿的渐隐上
        headBody = Row(
          children: [
            Expanded(
              child: Column(
                key: const ValueKey('home_status_block'),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  statusRow,
                  const SizedBox(height: MuseSpace.s8),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: MuseSpace.s12,
                    runSpacing: MuseSpace.s4,
                    children: [?stageText ?? uptime, ?modePill, ?testingNote],
                  ),
                ],
              ),
            ),
            const SizedBox(width: MuseSpace.s12),
            startButton,
          ],
        );
      case MuseHomeLookKind.line:
        // 一行：● 已连接 00:00:29 [规则模式 ⇄] …… [❚❚]；窄屏 / 大字号时左边自动换行，不溢出
        headBody = Row(
          children: [
            Expanded(
              child: Wrap(
                key: const ValueKey('home_status_block'),
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: MuseSpace.s8,
                runSpacing: MuseSpace.s4,
                children: [statusRow, ?stageText ?? uptime, ?modePill, ?testingNote],
              ),
            ),
            const SizedBox(width: MuseSpace.s8),
            startButton,
          ],
        );
    }

    final header = Material(
      type: MaterialType.transparency,
      child: InkWell(
        // the whole top connects while disconnected
        onTap: state == _HeroState.idle && action == MuseConnectAction.connect ? toggle : null,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            pad,
            deck ? MuseSpace.s8 : look.headTop,
            pad - MuseHomeA.padEndTrim,
            deck ? MuseSpace.s12 : MuseSpace.s4,
          ),
          child: headBody,
        ),
      ),
    );

    // 1.34.0 减负（e2e #58/#59）：投影单独一层（圆角矩形快路径）垫在下面；板面、航图、翻牌区各自一个重绘层——
    // 航图连上 / 换节点的动画与翻牌只重画自己，不再连带重录投影、渐变和整张卡
    final card = DecoratedBox(
      key: const ValueKey('home_hero_shadow'),
      decoration: look.boardShadow(mt.dark),
      child: RepaintBoundary(
      child: DecoratedBox(
      key: const ValueKey('home_hero_card'),
      // e2e 对照构建（[MuseE2eFlags.lite]）：不画伪玻璃底，回到 1.33 的卡片底
      decoration: MuseE2eFlags.lite ? look.card(color: mt.card, line: mt.hairline, dark: mt.dark) : look.board(scheme: scheme, card: mt.card, line: mt.hairline, dark: mt.dark),
      child: ClipRSuperellipse(
        borderRadius: look.cardAll,
        child: Stack(
          children: [
            Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1.25.0 航图：航图打头，状态区压在它下沿——背后一段卡片底色的渐隐（0 → 0.94），字永远落在近乎实色上
            if (deck)
              Stack(
                key: const ValueKey('home_deck_hero'),
                children: [
                  RepaintBoundary(child: MuseHeroMap(surface: board, dock: dock, deck: true)),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: DecoratedBox(
                      key: const ValueKey('home_deck_scrim'),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [board.withValues(alpha: 0), board.withValues(alpha: MuseHomeA.deckScrimAlpha), board.withValues(alpha: MuseHomeA.deckScrimAlpha)],
                          stops: const [0, 0.42, 1],
                        ),
                      ),
                      child: Padding(padding: const EdgeInsets.only(top: MuseHomeA.deckScrimLead), child: header),
                    ),
                  ),
                ],
              )
            else ...[header, RepaintBoundary(child: MuseHeroMap(surface: board, dock: dock))],
            MuseHeroRouteNotes(padding: pad),
            // 1.34.0：航图下面的翻牌区（出口城市、延迟、节点、协议）
            RepaintBoundary(child: MuseDepartureBoard(pad: pad, board: board)),
            if (!dock) _HeroNodeRow(large: desk, pad: pad, look: look),
          ],
        ),
            // 1.34.0 玻璃：顶边一道高光带（画在最上面，不挡点按）；e2e 对照构建不画
            if (!MuseE2eFlags.lite)
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: MuseBoard.highlightH,
              child: IgnorePointer(
                child: DecoratedBox(key: const ValueKey('home_board_sheen'), decoration: BoxDecoration(gradient: MuseBoard.highlight(scheme))),
              ),
            ),
          ],
        ),
      ),
    ),
      ),
    );
    return Semantics(
      container: true,
      label: '连接',
      child: KeyedSubtree(key: const ValueKey('home_connect_section'), child: card),
    );
  }
}

/// 1.24.0 方向 B 底部连接条：浮在底栏上方的一条——左边当前节点（点开选节点，名字 / 延迟里程表沿用），右边连接钮。
/// 连接中的阶段、状态与时长仍在连接卡里；这条只负责「去哪、连不连」，拇指够得着。
class MuseConnectDock extends ConsumerWidget {
  const MuseConnectDock({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mt = MuseTheme.of(context);
    final status = ref.watch(museConnectionProvider).valueOrNull;
    final connected = status is Connected;
    final preparing = ref.watch(museConnectPreparingProvider) && !(status?.isConnected ?? false) && !(status?.isSwitching ?? false);
    final link = museLinkStateOf(status, preparing: preparing);
    final busy = link == MuseLinkState.connecting || link == MuseLinkState.disconnecting;
    final action = museConnectActionFor(link);
    final look = ref.watch(museHomeLookProvider);
    final dockLook = look;
    final margin = MuseSpace.page(context);
    return Positioned(
      left: margin,
      right: margin,
      bottom: MediaQuery.paddingOf(context).bottom + MuseDockSize.gap,
      child: DecoratedBox(
        key: const ValueKey('home_connect_dock'),
        // 1.31.0 细边仪表：和底栏同一块浮条——1 px 细边 + 浮起投影，圆角 20
        // 1.34.0：底色是出发板同一种伪玻璃（上亮下暗），和下面的深玻璃底栏分出层次
        decoration: ShapeDecoration(
          color: MuseE2eFlags.lite ? mt.card : null,
          gradient: MuseE2eFlags.lite ? null : MuseBoard.glass(Theme.of(context).colorScheme, mt.card),
          shadows: MuseDSShadow.float(mt.dark),
          shape: RoundedSuperellipseBorder(
            borderRadius: BorderRadius.circular(MuseDockSize.radius),
            side: BorderSide(color: mt.hairline),
          ),
        ),
        // 条是固定高度的操作区：系统字号最多放大到 1.3 倍，再大时节点名省略、连接钮不被挤出
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.3,
          child: ClipRSuperellipse(
            borderRadius: BorderRadius.circular(MuseDockSize.radius),
            child: Row(
              children: [
                Expanded(child: _HeroNodeRow(pad: MuseSpace.s12, bar: true)),
                MuseStartButton(
                  key: const ValueKey('home_connect_switch'),
                  on: connected || busy,
                  look: dockLook,
                  // 1.31.0：键帽 44（48 点击区），上下右离条边各 10
                  size: dockLook.button == MuseHomeButton.square ? MuseDockSize.key : null,
                  semanticLabel: switch (action) {
                    MuseConnectAction.cancel => '取消连接',
                    MuseConnectAction.disconnect => '断开',
                    _ => '连接',
                  },
                  onTap: action == MuseConnectAction.ignore ? null : () => _museToggleConnect(ref, action),
                ),
                const SizedBox(width: MuseSpace.s8),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 「规则模式」 / 「全局模式」: tap to switch.
/// 1.6.0 C11: 已连接 time, ticking once a second on its own (only this text rebuilds).
class MuseUptimeText extends HookWidget {
  const MuseUptimeText({super.key, required this.since, this.style, this.flaps});

  final DateTime since;
  final TextStyle? style;

  /// 1.34.0：给了颜色就画成一排翻牌字（每秒只换字、不翻动），否则是普通文字
  final MuseFlapColors? flaps;

  @visibleForTesting
  static int debugBuilds = 0;

  /// 1.6.1: timers currently running (tests: none while hidden or in the background).
  @visibleForTesting
  static int debugActiveTimers = 0;

  @override
  Widget build(BuildContext context) {
    debugBuilds++;
    final tick = useState(0);
    // 1.6.1 省电: tick only while the page is on screen (another tab mutes its tickers) and the
    // app is in the foreground; coming back shows the right time at once.
    final visible = TickerMode.of(context);
    final life = useAppLifecycleState();
    final active = visible && (life == null || life == AppLifecycleState.resumed);
    useEffect(() {
      if (!active) return null;
      debugActiveTimers++;
      final timer = Timer.periodic(const Duration(seconds: 1), (_) => tick.value++);
      return () {
        timer.cancel();
        debugActiveTimers--;
      };
    }, [since, active]);
    // 1.20.1: its own repaint layer — a tick repaints this text only, not the card around it
    final text = museFormatDuration(DateTime.now().difference(since));
    final f = flaps;
    return RepaintBoundary(
      child: f == null
          ? Text(text, key: const ValueKey('home_timer'), maxLines: 1, style: style)
          : MuseSplitFlap(
              key: const ValueKey('home_timer'),
              text: text,
              colors: f,
              cellWidth: MuseBoard.timeW,
              height: MuseBoard.timeH,
              fontSize: MuseBoard.timeFont,
              gap: MuseBoard.timeGap,
              animate: false,
              semanticsLabel: '已连接 $text',
            ),
    );
  }
}

class _ModePill extends ConsumerWidget {
  const _ModePill({required this.mode, this.look = MuseHomeLook.deck});

  final MuseRouteMode mode;

  /// 1.20.1：细线 = 透明底 + 1 px 细线框、圆角 [MuseHomeLook.radiusControl]、常规字重；其余 = 中性底胶囊
  final MuseHomeLook look;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mt = MuseTheme.of(context);
    final outlined = look.kind == MuseHomeLookKind.line;
    final shape = outlined ? MuseShape.of(look.radiusControl, side: BorderSide(color: mt.hairline)) : MuseShape.full;
    final byWifi = museRouteModeByWifi(applied: ref.watch(MusePrefs.wifiModeApplied), current: mode);
    return Material(
      color: outlined ? MusePalette.transparent : mt.inner,
      shape: shape,
      child: InkWell(
        key: const ValueKey('home_mode_pill'),
        customBorder: shape,
        onTap: () => ref.read(ConfigOptions.museRouteMode.notifier).update(mode == MuseRouteMode.rule ? MuseRouteMode.global : MuseRouteMode.rule),
        // 1.20.0: 28 high at 1×, grows with the text (never clips at 2×)
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: look.pill),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: outlined ? MuseSpace.s8 : MuseSpace.s12, vertical: MuseSpace.s4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedSwitcher(
                  duration: museMotion(context),
                  child: Text(
                    '${mode.title}模式',
                    key: ValueKey(mode),
                    style: MuseTextLevel.footnote.style(context, color: mt.text1, weight: outlined ? FontWeight.w400 : FontWeight.w600),
                  ),
                ),
                // 1.20.3：模式是「按 Wi‑Fi 切换模式」改的时，静态写一句（不加动画）
                if (byWifi) ...[
                  const SizedBox(width: MuseSpace.s4),
                  Text(
                    '由 Wi‑Fi 设定',
                    key: const ValueKey('home_mode_wifi_hint'),
                    style: MuseTextLevel.footnote.style(context, color: mt.text2),
                  ),
                ],
                const SizedBox(width: MuseSpace.s4),
                Icon(Icons.swap_horiz_outlined, size: MuseHomeA.pillIcon, color: mt.text2),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The hero card's start button.
/// 1.20.0 方向 A: a 56 neutral circle (the card's inner tone) — ▶ in the 已连接 colour (the one accent
/// while disconnected), ❚❚ in the text colour; the glyph cross-fades.
/// 1.21.0 M3：恢复同一形状的形变——留白风格未连接是圆、已连接变圆角方形（[MuseStartButton.morph]），
/// 底色 / 字色随同一进度过渡（数字风格药丸「连接」实心主色 ↔ 「断开」中性底不再瞬切）；
/// 一次性，精简档 ×0.6、关闭档直接终态。
class MuseStartButton extends StatefulWidget {
  const MuseStartButton({super.key, required this.on, required this.onTap, required this.semanticLabel, this.size, this.look = MuseHomeLook.deck});

  /// null = [MuseHomeLook.buttonSize]
  final double? size;

  /// 1.20.1：留白 56 圆形、细线 40 方钮（细线框）、数字 44 高药丸（图标 + [semanticLabel] 文字）
  final MuseHomeLook look;

  final bool on;
  final VoidCallback? onTap;
  final String semanticLabel;

  /// 1.21.0 M3：圆 ↔ 圆角方形形变时长。
  static const morph = Duration(milliseconds: 300);

  /// 1.23.0 N20：水滴松开回弹的弹簧（0.28s / ζ 0.6，只回弹一次）。
  static const dropSpring = MuseSpring(0.28, 0.6);

  /// 已连接时圆角方形的圆角（按钮边长的比例）。
  static const squareRadius = 0.3;

  /// 1.31.0：方钮（实体按键）按下时的凹陷深度（已连接常陷为 1）
  static const pressDepth = 0.8;

  @override
  State<MuseStartButton> createState() => MuseStartButtonState();
}

/// 1.19.1：按压反馈——按下缩到 [MuseMotion.pressScale]（100ms），松开/取消 160ms 回 1.0；
/// 禁用（onTap == null）与关闭档不缩；精简档时长 ×0.6、平稳曲线。隐式动画，可从当前值重定向。
class MuseStartButtonState extends State<MuseStartButton> {
  bool _pressed = false;

  /// 测试用：当前是否处于按下状态。
  bool get pressed => _pressed;

  void _press(bool v) {
    if (_pressed == v) return;
    setState(() => _pressed = v);
  }

  @override
  void didUpdateWidget(MuseStartButton old) {
    super.didUpdateWidget(old);
    if (widget.onTap == null) _pressed = false;
  }

  @override
  Widget build(BuildContext context) {
    final on = widget.on;
    final onTap = widget.onTap;
    final mt = MuseTheme.of(context);
    final level = museMotionLevel(context);
    final canPress = onTap != null && level != MuseMotionLevel.off;
    final scale = canPress && _pressed ? MuseMotion.pressScale : 1.0;
    return Semantics(
      button: true,
      toggled: on,
      enabled: onTap != null,
      label: widget.semanticLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        onTapDown: canPress ? (_) => _press(true) : null,
        onTapUp: canPress ? (_) => _press(false) : null,
        onTapCancel: canPress ? () => _press(false) : null,
        child: AnimatedScale(
          key: const ValueKey('home_connect_press'),
          scale: scale,
          duration: museScaleDuration(level, _pressed ? MuseMotion.pressIn : MuseMotion.pressOut),
          curve: museCurve(context),
          child: museMinTapTarget(
            // 1.22.0 第 2 段：按下时像一滴水被按扁（横向略宽、纵向略矮），松开轻弹回原样；只在标准档。
            // 套在圆 ↔ 圆角方形形变外面：形变改圆角，水滴只改外形比例，两者互不覆盖。
            // 1.23.0 N20：固定曲线（easeOutBack）换成弹簧——快速连点时从当前形状接着弹，不从头重播；
            // 松开只回弹一次（约 9%，主按钮、低频，允许一点俏皮）。
            MuseSpringBuilder(
              key: const ValueKey('home_connect_drop'),
              value: canPress && _pressed && level == MuseMotionLevel.standard ? 1.0 : 0.0,
              spring: _pressed ? MuseSpring.snap : MuseStartButton.dropSpring,
              // 始终是同一个 Transform（静止时为单位矩阵），按下前后子树不重建
              builder: (context, d, child) => Transform(
                alignment: Alignment.center,
                transform: Matrix4.diagonal3Values(1 + MuseGlassLens.dropStretch * d, 1 - MuseGlassLens.dropStretch * d, 1),
                child: child,
              ),
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: on ? 1.0 : 0.0),
                duration: museScaleDuration(level, MuseStartButton.morph),
                curve: museCurve(context),
                builder: (context, t, _) => _face(context, mt, t, on, onTap),
              ),
            ),
            widget.look.button == MuseHomeButton.pill ? MuseSize.minTap : (widget.size ?? widget.look.buttonSize),
          ),
        ),
      ),
    );
  }

  /// [t]：0 = 未连接，1 = 已连接（形变 / 颜色过渡的进度）；端点取精确值，不留插值误差。
  Widget _face(BuildContext context, MuseTheme mt, double t, bool on, VoidCallback? onTap) {
    final look = widget.look;
    final size = widget.size ?? look.buttonSize;
    final scheme = Theme.of(context).colorScheme;
    final pill = look.button == MuseHomeButton.pill;
    Color mix(Color off, Color onC) => t <= 0 ? off : (t >= 1 ? onC : Color.lerp(off, onC, t)!);
    final glyph = mix(museLinkedColor(scheme, mt.inner), mt.text1);
    // 数字：未连接时「连接」是唯一的实心主色按钮；已连接 / 连接中是中性底的次按钮
    final fill = pill ? mix(scheme.primary, mt.inner) : mt.inner;
    final fg = pill ? mix(scheme.onPrimary, glyph) : glyph;
    // 圆角从半边长（≈ 圆）收到 30%；t = 0 时就是圆
    final ShapeBorder shape = switch (look.button) {
      MuseHomeButton.circle => t <= 0 ? const CircleBorder() : MuseShape.of(lerpDouble(size / 2, size * MuseStartButton.squareRadius, t.clamp(0.0, 1.0))!),
      MuseHomeButton.square => MuseShape.of(MuseDSRadius.md, side: BorderSide(color: t >= 1 ? mt.borderStrong : Color.lerp(MusePalette.transparent, mt.borderStrong, t)!)),
      MuseHomeButton.pill => MuseShape.full,
    };
    final square = look.button == MuseHomeButton.square;
    // 1.31.0 细边仪表 · 实体按键（Tactile）：方钮未连接 = 主题色键帽，抬起（底边硬影 + 顶边高光）；
    // 已连接 = 键陷在凹槽里（凹槽底色 + 细边 + 顶边内阴影），按下时同样下沉加深。颜色按形变进度过渡。
    final background = square ? mix(scheme.primary, mt.inner) : fill;
    final squareFg = mix(scheme.onPrimary, mt.text1);
    final icon = AnimatedSwitcher(
      duration: museDuration(context, MuseMotion.fast),
      switchInCurve: MuseMotion.curve,
      switchOutCurve: MuseMotion.exitCurve,
      transitionBuilder: (child, a) => FadeTransition(
        opacity: a,
        child: ScaleTransition(scale: Tween(begin: 0.9, end: 1.0).animate(a), child: child),
      ),
      child: Icon(
        on ? Icons.pause_outlined : Icons.play_arrow_outlined,
        key: ValueKey(on),
        size: look.buttonGlyph,
        color: onTap == null ? (square ? squareFg : fg).withValues(alpha: 0.5) : (square ? squareFg : fg),
      ),
    );
    final face = DecoratedBox(
      key: const ValueKey('home_connect_shape'),
      decoration: ShapeDecoration(
        color: onTap == null && background.a > 0 ? background.withValues(alpha: 0.5) : background,
        shape: shape,
        shadows: square && t < 1 && onTap != null ? MuseDSShadow.key(mt.dark) : null,
      ),
      child: pill
          ? ConstrainedBox(
              constraints: BoxConstraints(minHeight: size, minWidth: size),
              child: Padding(
                padding: const EdgeInsetsDirectional.only(start: MuseSpace.s12, end: MuseSpace.s16),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    icon,
                    const SizedBox(width: MuseSpace.s4),
                    // the button's Semantics already says it
                    ExcludeSemantics(
                      child: Text(
                        widget.semanticLabel,
                        key: const ValueKey('home_connect_label'),
                        maxLines: 1,
                        style: MuseTextLevel.secondary.style(context, color: onTap == null ? fg.withValues(alpha: 0.5) : fg, weight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
            )
          : SizedBox.square(
              dimension: size,
              child: Center(child: icon),
            ),
    );
    if (!square) return face;
    // 凹陷深度：已连接常陷（1），未连接按下时陷（0.8）
    final depth = math.max(t, _pressed ? MuseStartButton.pressDepth : 0.0);
    return DecoratedBox(
      key: const ValueKey('home_connect_inset'),
      position: DecorationPosition.foreground,
      decoration: ShapeDecoration(
        shape: MuseShape.of(MuseDSRadius.md),
        gradient: depth > 0 ? MuseDSShadow.inset(mt.dark, depth) : null,
      ),
      child: face,
    );
  }
}

/// 1.20.1：细线风格的 40 方钮点击区域仍是 48 × 48（Android 触控下限）
Widget museMinTapTarget(Widget child, double size) => size >= MuseSize.minTap
    ? child
    : SizedBox.square(
        dimension: MuseSize.minTap,
        child: Center(child: child),
      );

/// 1.19.1: [child] with a hover tooltip of [message] (none when null).
Widget museMaybeTooltip(String? message, Widget child) => message == null ? child : Tooltip(message: message, child: child);

/// 1.18.0 P3: the node-name sweep stops after this even if the core never answers.
const museSwitchSweepTimeout = Duration(seconds: 10);

/// Bottom row of the hero card: flag | current node | latency ›  (opens the node picker).
/// 1.20.0 方向 A: name 16 / w600 over 「地区 · 协议」 13, a status dot + the delay 15 with 「ms」 13 apart.
class _HeroNodeRow extends ConsumerWidget {
  const _HeroNodeRow({this.large = false, required this.pad, this.look = MuseHomeLook.deck, this.bar = false});

  /// 1.31.0：放在底部连接条里——条是固定高度的一行，上下不留卡片里那种「上 4 / 下 16」的不对称内边距，
  /// 内容（旗帜、两行字、延迟、箭头）以条的中线为中心。1.24.0–1.30.0 连接条沿用卡片里的内边距，内容整体
  /// 比条的中线高约 6 dp（用户截图实测 13 px ÷ 2.2 倍），这才是「底部文字不居中」的根因。
  final bool bar;

  /// 1.20.1：细线 = 顶上一条细线、方形旗帜框、协议做成名字后的小细线标签；数字 = 延迟 20 号
  final MuseHomeLook look;

  /// 1.19.1 A5: the desk card's row (name 17, delay 17; the full name on hover)
  final bool large;

  /// the card's side padding (the row lines up with the status above)
  final double pad;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mt = MuseTheme.of(context);
    final group = ref.watch(museNodeGroupProvider).valueOrNull;
    final since = ref.watch(museConnectedSinceProvider).valueOrNull;
    final item = group?.items.where((e) => e.tag == group.selected).firstOrNull;
    final shown = ref.watch(museShownPickProvider);
    final switching = ref.watch(museNodeSwitchingProvider);
    final fg = mt.text1;
    final fg2 = mt.text2;
    // 1.34.0：名字 / 旗帜 / 图标与出发板共用一个算法（[museCurrentNodeLabel]）
    final current = museCurrentNodeLabel(item, shown);
    final text = current.text;
    final flag = current.flag;
    final icon = current.icon;
    final delay = item == null ? 0 : museFreshDelay(item, since);
    final showDelay = delay > 0 && ConnectionConst.isValidDelay(delay);
    // 1.11.0: the same look as a card on 节点 (A): region small above the bold name, the protocol
    // as a small tag, the delay as a coloured number with a small 「ms」
    final regionCode = item == null || item.isGroup ? null : museRegionCode(museNodeName(item));
    final protocol = item == null || item.isGroup ? '' : museNodeProtocolShort(item);
    final caption = item == null
        ? ''
        : item.isGroup
        ? '自动选择'
        : [if (regionCode != null) museCountryLabel(regionCode), if (protocol.isNotEmpty) protocol].join(' · ');
    final digits = TextStyle(fontFamily: MuseFont.family, fontFamilyFallback: MuseFont.fallback);
    var nameStyle = (large ? MuseTextLevel.headline : MuseTextLevel.body).style(context, color: fg, weight: FontWeight.w600).merge(digits);
    // 1.31.0：连接条里两行字的上下留白相等（名字行距收到字号 + 5，和下面 13/18 的小字一样各留 2.5），
    // 两行字的墨迹整体才落在条的中线上
    if (bar) nameStyle = nameStyle.copyWith(height: (MuseTextLevel.body.size + MuseHomeA.barNameLeading) / MuseTextLevel.body.size);
    final lined = look.kind == MuseHomeLookKind.line;
    // 1.18.0 P3: the name rolls when it changes and sweeps while switching
    // 1.19.1 A5: the full name on hover when the desk row cuts it
    final nameWidget = museMaybeTooltip(
      large ? text : null,
      MuseRoll(
        value: text,
        child: MuseSweep(
          active: switching != null,
          timeout: museSwitchSweepTimeout,
          child: Text(text, key: const ValueKey('home_node_name'), maxLines: 1, overflow: TextOverflow.ellipsis, style: nameStyle),
        ),
      ),
    );
    return Material(
      type: MaterialType.transparency,
      shape: lined ? Border(top: BorderSide(color: mt.hairline)) : null,
      child: InkWell(
        key: const ValueKey('home_current_node'),
        onTap: () => showMuseNodePicker(context),
        child: ConstrainedBox(
          constraints: bar ? const BoxConstraints.tightFor(height: MuseDockSize.bar) : const BoxConstraints(minHeight: MuseSize.heroRow),
          child: Padding(
            padding: bar
                ? EdgeInsets.fromLTRB(pad, 0, pad - MuseHomeA.nodeRowEndTrim, 0)
                : lined
                ? EdgeInsets.fromLTRB(pad, MuseSpace.s8, pad - MuseHomeA.nodeRowEndTrim, MuseSpace.s8)
                : EdgeInsets.fromLTRB(pad, MuseHomeA.nodeRowTop, pad - MuseHomeA.nodeRowEndTrim, MuseHomeA.nodeRowBottom),
            child: Row(
              children: [
                MuseFlagBox(flag: flag, icon: icon, circle: !lined),
                const SizedBox(width: MuseSpace.s12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // 1.18.0 P3: the name rolls when it changes and sweeps while switching
                      // 1.19.1 A5: the full name on hover when the desk row cuts it
                      if (lined && protocol.isNotEmpty)
                        // the protocol tag only when the name still has room (narrow card, large text: name only)
                        LayoutBuilder(
                          builder: (context, c) {
                            final room = c.maxWidth >= MediaQuery.textScalerOf(context).scale(MuseHomeA.tagRoom);
                            return Row(
                              children: [
                                Flexible(child: nameWidget),
                                if (room) ...[
                                  const SizedBox(width: MuseSpace.s8),
                                  Container(
                                    key: const ValueKey('home_node_caption'),
                                    padding: const EdgeInsets.symmetric(horizontal: MuseHomeA.tagPadH),
                                    decoration: ShapeDecoration(
                                      shape: MuseShape.of(MuseRadiusScale.xs, side: BorderSide(color: mt.hairline)),
                                    ),
                                    child: Text(
                                      protocol,
                                      maxLines: 1,
                                      style: MuseTextLevel.footnote.style(context, color: fg2, weight: FontWeight.w500).merge(digits),
                                    ),
                                  ),
                                ],
                              ],
                            );
                          },
                        )
                      else
                        nameWidget,
                      if (caption.isNotEmpty && !lined) ...[
                        const SizedBox(height: MuseSpace.s4 / 2),
                        Text(
                          caption,
                          key: const ValueKey('home_node_caption'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: MuseTextLevel.footnote.style(context, color: fg2).merge(digits),
                        ),
                      ],
                    ],
                  ),
                ),
                if (showDelay) ...[
                  const SizedBox(width: MuseSpace.s8),
                  // 1.23.0 N15：圆点颜色档和数字一起变（200ms，精简 ×0.6，关闭直接换）
                  TweenAnimationBuilder<Color?>(
                    tween: ColorTween(end: MuseColors.delay(context, delay)),
                    duration: museDuration(context, MuseMotion.digit),
                    curve: museCurve(context),
                    builder: (context, c, _) => Container(
                      key: const ValueKey('home_delay_dot'),
                      width: MuseHomeA.delayDot,
                      height: MuseHomeA.delayDot,
                      decoration: BoxDecoration(color: c, shape: BoxShape.circle),
                    ),
                  ),
                  const SizedBox(width: MuseSpace.s4 + MuseSpace.s4 / 2),
                  // 1.20.1: the delay grows with the system font size up to 1.3× (at 2× the node name
                  // keeps its room; 320 wide no longer overflows)
                  // 1.23.0 N15：只有变了的那几位滚动（变快往下、变慢往上），「ms」不动
                  MediaQuery.withClampedTextScaling(
                    maxScaleFactor: MuseHomeA.delayMaxScale,
                    child: Semantics(
                      key: const ValueKey('home_node_delay'),
                      label: '$delay ms',
                      child: ExcludeSemantics(
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            MuseOdometer(
                              value: delay,
                              style: (large ? MuseTextLevel.headline : MuseTextLevel.secondary)
                                  .style(context, color: fg, weight: FontWeight.w500)
                                  .merge(digits)
                                  .copyWith(fontSize: large ? math.max(look.delay, MuseTextLevel.headline.size) : look.delay, fontFeatures: MuseType.tabular),
                            ),
                            Text.rich(
                              TextSpan(
                                text: '\u00A0ms',
                                style: MuseTextLevel.footnote.style(context, color: fg2).merge(digits),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(width: MuseSpace.s4 / 2),
                Icon(Icons.chevron_right_outlined, size: MuseIconSize.small, color: mt.text3),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- tiles

/// The tile grid: every tile the same height, 2 columns on a phone, 3–4 on the desktop.
/// 1.4.0: the column count follows the number of tiles so no row is left with a lone tile (the
/// last row's tiles stretch); on Windows 网速 + 本次流量 are one 「流量」 tile.
class MuseTileGrid extends ConsumerWidget {
  const MuseTileGrid({super.key, this.mergeFlow});

  /// null = Windows only.
  final bool? mergeFlow;

  static const tileHeight = MuseHomeA.tile;
  static const tileHeightDesktop = MuseHomeA.tileDesk;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(museSubInfoProvider);
    final look = ref.watch(museHomeLookProvider);
    final windows = PlatformUtils.isWindows;
    final order = museParseTileOrder(ref.watch(Preferences.museHomeTileOrder));
    final hidden = museParseHiddenTiles(ref.watch(Preferences.museHomeTilesHidden));
    var tiles = museVisibleTiles(
      order,
      hidden,
      hasData: (t) => switch (t) {
        MuseHomeTile.remaining => museHasTrafficCap(info),
        MuseHomeTile.expiry => museHasExpiry(info),
        MuseHomeTile.takeover => windows,
        _ => true,
      },
    );
    if (mergeFlow ?? PlatformUtils.isWindows) tiles = museMergeFlowTiles(tiles);
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = museTileColumnsFor(
          constraints.maxWidth,
          tiles.length,
          textScale: MediaQuery.textScalerOf(context).scale(MuseType.numberSize) / MuseType.numberSize,
        );
        final base = constraints.maxWidth >= 600 ? look.tileDesk : look.tile;
        // 1.4.1: large text grows the row instead of overflowing the fixed tile height
        // 1.5.1: the 去广告 tile's segmented control needs a taller bottom slot
        final bottom = tiles.contains(MuseHomeTile.adBlock) || tiles.contains(MuseHomeTile.takeover) ? MuseSize.segmented : MuseSize.tileBottom;
        final height = math.max(base, museTileHeightFor(MediaQuery.textScalerOf(context), bottom: bottom, look: look));
        // 1.20.1 细线：所有卡片合成一块分格面板，格与格之间一条 1 px 细线（没有卡片间距）
        final merged = look.mergedGrid;
        final line = MuseTheme.of(context).hairline;
        final rows = <Widget>[];
        for (final idx in museTileRows(tiles.length, columns)) {
          if (rows.isNotEmpty) {
            rows.add(merged ? Container(key: ValueKey('home_tiles_rule_${rows.length}'), height: 1, color: line) : SizedBox(height: look.gap));
          }
          rows.add(
            SizedBox(
              height: height,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var j = 0; j < idx.length; j++) ...[
                    if (j > 0) merged ? Container(width: 1, color: line) : SizedBox(width: look.gap),
                    Expanded(child: MuseStagger(index: idx[j], child: RepaintBoundary(child: _tile(tiles[idx[j]])))),
                  ],
                ],
              ),
            ),
          );
        }
        final mt = MuseTheme.of(context);
        if (merged) {
          return DecoratedBox(
            key: const ValueKey('home_tiles'),
            decoration: look.card(color: mt.card, line: mt.hairline, dark: mt.dark),
            child: ClipRSuperellipse(
              borderRadius: look.cardAll,
              child: Column(children: rows),
            ),
          );
        }
        return Column(key: const ValueKey('home_tiles'), children: rows);
      },
    );
  }

  static Widget _tile(MuseHomeTile t) => switch (t) {
    MuseHomeTile.speed => const _SpeedTile(key: ValueKey('tile_speed')),
    MuseHomeTile.traffic => const _TrafficTile(key: ValueKey('tile_traffic')),
    MuseHomeTile.remaining => const _RemainingTile(key: ValueKey('tile_remaining')),
    MuseHomeTile.expiry => const _ExpiryTile(key: ValueKey('tile_expiry')),
    MuseHomeTile.exit => const _ExitTile(key: ValueKey('tile_exit')),
    MuseHomeTile.adBlock => const _AdBlockTile(key: ValueKey('tile_adblock')),
    MuseHomeTile.flow => const _FlowTile(key: ValueKey('tile_flow')),
    MuseHomeTile.services => const _ServicesTile(key: ValueKey('tile_services')),
    MuseHomeTile.groups => const _GroupsTile(key: ValueKey('tile_groups')),
    MuseHomeTile.connections => const _ConnectionsTile(key: ValueKey('tile_connections')),
    MuseHomeTile.lanIp => const _LanIpTile(key: ValueKey('tile_lanip')),
    MuseHomeTile.memory => const _MemoryTile(key: ValueKey('tile_memory')),
    MuseHomeTile.takeover => const _TakeoverTile(key: ValueKey('tile_takeover')),
  };
}

/// 1.4.1: height a tile needs at [scaler]: padding + title caption + big number + bottom element
/// (all scaled with the text) + a little slack.
/// 1.5.1: [bottom] is the tallest bottom element in the grid ([MuseSize.segmented] with 去广告).
/// 1.6.1: the title is a subheadline (15 / 20) now, not a caption.
/// 1.20.0 方向 A: padding 20, the title a footnote (13 / 18), the number 26 / 1.15 — the row grows with
/// the system font size (1.3×, 2×) instead of a fixed height.
/// 1.20.1: per 首页风格 (padding and number size of [look]).
double museTileHeightFor(TextScaler scaler, {double bottom = MuseSize.tileBottom, MuseHomeLook look = MuseHomeLook.deck}) =>
    look.tilePadV * 2 + scaler.scale(MuseHomeA.titleBox + look.valueBox + bottom) + MuseSpace.s8;

/// 1.20.0 方向 A: 「↓ 2.0 KB/s」 → (lead 「↓」, number 「2.0」, unit 「KB/s」); 「28 天」 → (null, 「28」, 「天」);
/// anything else (「已用完」「检测中」「—」「🇯🇵 东京 02」) is one value. The last space splits the unit off.
(String?, String, String?) museSplitValue(String value) {
  var v = value.trim();
  String? lead;
  for (final a in const ['↓', '↑']) {
    if (v.startsWith(a)) {
      lead = a;
      v = v.substring(a.length).trimLeft();
      break;
    }
  }
  // only 「number unit」 splits (「🇯🇵 东京 02」 or 「192.168.1.23」 stay whole)
  final i = v.lastIndexOf(' ');
  if (i > 0) {
    final n = v.substring(0, i);
    final u = v.substring(i + 1);
    if (RegExp(r'^[-+]?[\d.,]+$').hasMatch(n) && u.isNotEmpty && !RegExp('[0-9]').hasMatch(u)) return (lead, n, u);
  }
  return (lead, v, null);
}

/// 1.30.0: values that are no number yet.
bool museIsPlaceholderValue(String v) => const {'—', '…', '检测中', '点按检测'}.contains(v);

/// 1.20.0 方向 A: a tile's number — digits 26 / w600 tabular, the unit 14 in the secondary colour
/// after a no-break space, an arrow lead in the secondary colour; text values (「已用完」) 21 / w600.
Widget museTileValue(BuildContext context, String value, {Color? color, Key? key, MuseHomeLook look = MuseHomeLook.deck, String? rollFrom, VoidCallback? onRolled}) {
  final mt = MuseTheme.of(context);
  final (lead, number, unit) = museSplitValue(value);
  final digits = RegExp('[0-9]').hasMatch(number);
  // 1.30.0：没有数值时（—、检测中、点按检测）用小一号的淡色字，不当大数字
  if (museIsPlaceholderValue(value)) {
    return Text(
      value,
      key: key,
      maxLines: 1,
      style: MuseTextLevel.body.style(context, color: mt.text2, weight: FontWeight.w400).copyWith(height: MuseHomeA.valueLine * look.value / MuseTextLevel.body.size),
    );
  }
  final base = TextStyle(fontFamily: MuseFont.family, fontFamilyFallback: MuseFont.fallback, height: MuseHomeA.valueLine, fontFeatures: MuseType.tabular);
  final big = base.copyWith(
    // text values (「已用完」) at 0.8 of the number size (留白: 21 → title3 20)
    fontSize: digits ? look.value : (look.kind == MuseHomeLookKind.deck ? MuseTextLevel.title.size : look.value * 0.8),
    fontWeight: FontWeight.w600,
    letterSpacing: digits ? look.valueTrack : 0,
    color: color ?? mt.text1,
  );
  final small = base.copyWith(fontSize: look.unit, fontWeight: FontWeight.w500, color: mt.text2);
  return Text.rich(
    key: key,
    TextSpan(
      children: [
        if (lead != null)
          TextSpan(
            text: '$lead\u00A0',
            style: big.copyWith(color: mt.text2, fontWeight: FontWeight.w400),
          ),
        if (rollFrom != null)
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: MuseRollingDigits(from: rollFrom, to: number, style: big, onDone: onRolled),
          )
        else
          TextSpan(text: number, style: big),
        if (unit != null) TextSpan(text: '\u00A0$unit', style: small),
      ],
    ),
    maxLines: 1,
  );
}

/// 1.20.0 方向 A: a tile's captions (title trailing, bottom line) — 13 secondary, tabular digits.
/// (The app's own face: an exit tile's flag emoji falls back glyph by glyph as before.)
TextStyle museTileCaption(BuildContext context) => MuseTextLevel.footnote.style(context, color: MuseTheme.of(context).text2);

/// Max share of a tile row a trailing caption may take before it ellipsizes.
const _trailingShare = 0.6;

bool museHasTrafficCap(SubscriptionInfo? info) => info != null && info.total > 0 && !info.total.isInfinitSize();

bool museHasExpiry(SubscriptionInfo? info) {
  if (info == null) return false;
  final year = info.expire.year;
  return year > 1971 && year < 2100;
}

/// 1.20.1: how many times a tile's shell (card, ink, title row) was built — the 网速 / 本次流量 numbers
/// update in their own small widgets, so a new speed reading does not rebuild the shell (tests read it).
@visibleForTesting
int museTileShellBuilds = 0;

/// One tile: small title (+ optional trailing) → big number → bottom element.
/// 1.20.1: per 首页风格 ([MuseHomeLook]) — 细线 draws no card of its own (the grid is one panel);
/// [valueChild] replaces [value] for a number that changes every second (only it rebuilds).
class _Tile extends ConsumerWidget {
  const _Tile({
    required this.title,
    this.titleTrailing,
    this.value = '',
    this.valueChild,
    this.valueColor,
    required this.bottom,
    this.bottomHeight = MuseSize.tileBottom,
    this.onTap,
  });

  final String title;
  final Widget? titleTrailing;
  final String value;
  final Widget? valueChild;
  final Color? valueColor;
  final Widget bottom;

  /// 1.5.1: height of the bottom slot before text scaling
  final double bottomHeight;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    museTileShellBuilds++;
    final mt = MuseTheme.of(context);
    final look = ref.watch(museHomeLookProvider);
    // 1.4.0: 隐私模式 blurs the numbers (设置 › 外观)
    final masked = ref.watch(MusePrefs.privacyMask);
    final merged = look.mergedGrid;
    final body = Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: merged ? null : look.cardAll,
        onTap: onTap,
        onLongPress: () => showMuseTileEditor(context),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: look.tilePadH, vertical: look.tilePadV),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // 1.4.1: the trailing caption ellipsizes in a narrow tile / at large text
              LayoutBuilder(
                builder: (context, c) {
                  final titleStyle = MuseTextLevel.footnote.style(context, color: mt.text2, weight: look.titleWeight);
                  // 1.20.0: a short title (「网速」) leaves the rest of the row to the trailing caption,
                  // so 「↑ 1.0 KB/s」 is not cut at 800 px; a long title still keeps its share
                  final tp = TextPainter(
                    text: TextSpan(text: title, style: titleStyle),
                    textDirection: TextDirection.ltr,
                    textScaler: MediaQuery.textScalerOf(context),
                    maxLines: 1,
                  )..layout();
                  final trailingMax = math.max(c.maxWidth * _trailingShare, c.maxWidth - tp.width - MuseSpace.s8);
                  tp.dispose();
                  return Row(
                    children: [
                      Expanded(
                        child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: titleStyle),
                      ),
                      if (titleTrailing != null)
                        ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: trailingMax),
                          child: DefaultTextStyle.merge(
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            style: museTileCaption(context),
                            child: museMaybeMask(masked, titleTrailing!),
                          ),
                        ),
                    ],
                  );
                },
              ),
              valueChild ?? _TileValue(value: value, color: valueColor),
              SizedBox(
                height: MediaQuery.textScalerOf(context).scale(bottomHeight),
                // one line: a caption never wraps into a clipped second line
                child: DefaultTextStyle.merge(
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: museTileCaption(context),
                  child: museMaybeMask(masked, bottom),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (merged) return body;
    return DecoratedBox(
      decoration: look.card(color: mt.card, line: mt.hairline, dark: mt.dark),
      child: body,
    );
  }
}

/// A tile's big number: shrinks to fit instead of ending in 「…」 (1.5.0), blurred in 隐私模式.
/// 1.31.0：数字变了（单位不变）时变的那几位里程表滚动（[MuseRollingDigits]，360ms 一次性），滚完换回静态文字；
/// 单位 / 文字值变了仍淡入淡出；[roll] = false（每秒都变的网速）与关闭档直接换。
class _TileValue extends ConsumerStatefulWidget {
  const _TileValue({required this.value, this.color, this.roll = true});

  final String value;
  final Color? color;
  final bool roll;

  @override
  ConsumerState<_TileValue> createState() => _TileValueState();
}

class _TileValueState extends ConsumerState<_TileValue> {
  /// 正在滚动：从哪个值来（null = 静止）
  String? _from;

  @override
  void didUpdateWidget(_TileValue old) {
    super.didUpdateWidget(old);
    if (!widget.roll || old.value == widget.value || museMotionLevel(context) == MuseMotionLevel.off) return;
    final (l0, n0, u0) = museSplitValue(old.value);
    final (l1, n1, u1) = museSplitValue(widget.value);
    final numeric = RegExp(r'^[\d.,]+$');
    if (l0 == l1 && u0 == u1 && numeric.hasMatch(n0) && numeric.hasMatch(n1)) _from = n0;
  }

  @override
  Widget build(BuildContext context) {
    final masked = ref.watch(MusePrefs.privacyMask);
    final look = ref.watch(museHomeLookProvider);
    final from = _from;
    final unitKey = museSplitValue(widget.value).$3 ?? widget.value;
    final Widget content = from != null && !masked
        ? museTileValue(context, widget.value, color: widget.color, look: look, rollFrom: from, onRolled: () => setState(() => _from = null))
        : museTileValue(context, widget.value, color: widget.color, look: look);
    return AnimatedSwitcher(
      duration: museMotion(context),
      transitionBuilder: (child, a) => FadeTransition(opacity: a, child: child),
      layoutBuilder: (current, previous) => Stack(alignment: Alignment.centerLeft, children: [...previous, ?current]),
      child: museMaybeMask(
        masked,
        FittedBox(
          // 同一单位的数字原地滚动，不整块淡入淡出
          key: ValueKey(widget.roll ? unitKey : widget.value),
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: content,
        ),
      ),
    );
  }
}

/// 1.20.1: a value read from the core's per-second stats — only this small widget rebuilds on a new
/// reading (in its own repaint layer), not the tile around it.
class _LiveStat extends ConsumerWidget {
  const _LiveStat(this.pick, {this.big = true, this.style, this.textKey, this.align});

  final String Function(SystemInfo s) pick;

  /// true = the tile's big number; false = a caption [Text]
  final bool big;
  final TextStyle? style;
  final Key? textKey;
  final TextAlign? align;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = ref.watch(museStatsProvider.select(pick));
    return RepaintBoundary(
      child: big ? _TileValue(value: text, roll: false) : Text(text, key: textKey, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: align, style: style),
    );
  }
}

/// 1.11.0: the 网速 tile is idle (shows 今日流量 instead) while disconnected, or connected with the
/// last few samples all under 1 KB/s (a short pause in traffic does not flip it back and forth).
bool museSpeedIdle({required bool running, required List<int> history}) {
  if (!running) return true;
  if (history.length < 3) return false;
  return history.skip(history.length - 3).every((v) => v < 1024);
}

/// 1.11.0: today's ↑ / ↓ bytes from the traffic log.
(int, int) museTodayTraffic(String rawLog, DateTime now) => MuseTrafficLog.parse(rawLog).days[museDayKey(now)] ?? (0, 0);

/// 1.20.1: whether the 网速 tile is idle (the tile's shell rebuilds only when this flips, not on
/// every speed reading).
final museSpeedIdleProvider = Provider<bool>((ref) => museSpeedIdle(running: ref.watch(museRunningProvider), history: ref.watch(museSpeedHistoryProvider)));

class _SpeedTile extends ConsumerWidget {
  const _SpeedTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(museSpeedIdleProvider)) {
      final (up, down) = museTodayTraffic(ref.watch(MusePrefs.trafficLog), DateTime.now());
      return _Tile(
        title: '今日流量',
        value: museBytes(up + down),
        bottom: Align(
          alignment: Alignment.bottomLeft,
          child: Text('↑ ${museBytes(up)}   ↓ ${museBytes(down)}', key: const ValueKey('tile_speed_today'), maxLines: 1, style: museTileCaption(context)),
        ),
        onTap: () => _showSessionSheet(context),
      );
    }
    // 1.20.1: the numbers and the chart each rebuild / repaint on their own
    return _Tile(
      title: '网速',
      titleTrailing: _LiveStat((s) => '↑ ${museSpeedText(s.uplink.toInt())}', big: false, style: museTileCaption(context)),
      valueChild: _LiveStat((s) => '↓ ${museSpeedText(s.downlink.toInt())}'),
      bottom: const SizedBox.expand(child: _SpeedChart()),
      onTap: () => _showSessionSheet(context),
    );
  }
}

/// 1.20.1: the 网速 chart in its own repaint layer, rebuilt only by the speed history.
class _SpeedChart extends ConsumerWidget {
  const _SpeedChart();

  @override
  Widget build(BuildContext context, WidgetRef ref) => RepaintBoundary(child: museSpeedChart(context, ref, ref.watch(museSpeedHistoryProvider)));
}

/// 1.4.0 Windows: 网速 + 本次流量 — ↓ live speed (big) with the sparkline, ↑ speed and this
/// session's ↑ / ↓ totals as captions.
class _FlowTile extends ConsumerWidget {
  const _FlowTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _Tile(
      title: '流量',
      titleTrailing: _LiveStat((s) => '↑ ${museSpeedText(s.uplink.toInt())}', big: false, style: museTileCaption(context)),
      valueChild: _LiveStat((s) => '↓ ${museSpeedText(s.downlink.toInt())}'),
      bottom: Row(
        children: [
          const Expanded(flex: 2, child: SizedBox.expand(child: _SpeedChart())),
          const SizedBox(width: MuseSpace.s12),
          // 1.4.1: may shrink (ellipsis) in a narrow tile / large text instead of overflowing
          Flexible(
            flex: 3,
            child: _LiveStat(
              (s) => '本次 ↑ ${museBytes(s.uplinkTotal.toInt())}  ↓ ${museBytes(s.downlinkTotal.toInt())}',
              big: false,
              textKey: const ValueKey('flow_session'),
              align: TextAlign.end,
              style: museTileCaption(context).copyWith(fontFeatures: MuseType.tabular),
            ),
          ),
        ],
      ),
      onTap: () => _showSessionSheet(context),
    );
  }
}

/// 1.19.0 P4：新首页上网速图按路由颜色堆叠成柱（每根柱 = 一次网速读数，按本次连接各类占比分段，
/// 其余流量用主色）；经典首页或还没有分类数据时退回原来的单色折线。只随已有网速读数重画，不另开计时器。
Widget museSpeedChart(BuildContext context, WidgetRef ref, List<int> history) {
  final hairline = MuseTheme.of(context).hairline;
  final brand = museBrandOf(context);
  ref.watch(museRouteShareProvider.select((s) => s.signature));
  final shares = ref.read(museRouteShareProvider).shares();
  if (shares.isEmpty) {
    // 1.20.1 细线：没有分类数据时也画细柱（一根柱 = 一次读数）
    if (ref.watch(museHomeLookProvider).sparkBars) {
      return CustomPaint(key: const ValueKey('speed_bars'), painter: MuseStackedBarsPainter(history, const [], brand, hairline));
    }
    return CustomPaint(painter: _SparklinePainter(history, brand, hairline));
  }
  final colors = museRouteKindColors(Theme.of(context).colorScheme);
  return CustomPaint(
    key: const ValueKey('speed_stacked_bars'),
    painter: MuseStackedBarsPainter(history, [for (final (k, v) in shares) (colors[k]!, v)], brand, hairline),
  );
}

/// 堆叠速度柱：[segments] 为（颜色, 占比）从下往上，剩下的占比画成 [rest] 色。
class MuseStackedBarsPainter extends CustomPainter {
  MuseStackedBarsPainter(this.values, this.segments, this.rest, this.baseline);

  final List<int> values;
  final List<(Color, double)> segments;
  final Color rest;
  final Color baseline;

  /// 一根柱从下往上各段的高度（像素），总和 = [h]。
  static List<double> split(double h, List<double> shares) {
    final out = <double>[];
    var used = 0.0;
    for (final v in shares) {
      final seg = (h * v.clamp(0.0, 1.0)).clamp(0.0, h - used);
      out.add(seg);
      used += seg;
    }
    out.add(h - used);
    return out;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final y0 = size.height - 1;
    canvas.drawLine(
      Offset(0, y0),
      Offset(size.width, y0),
      Paint()
        ..color = baseline
        ..strokeWidth = 1,
    );
    if (values.isEmpty) return;
    final maxV = math.max(values.reduce(math.max), 1);
    final slot = size.width / MuseSpeedHistory.length;
    final w = math.max(slot - MuseSize.barGap, 1.0);
    final start = size.width - slot * values.length;
    final shares = [for (final s in segments) s.$2];
    final paint = Paint();
    for (var i = 0; i < values.length; i++) {
      final h = (values[i] / maxV) * (size.height - 2);
      if (h <= 0) continue;
      final x = start + slot * i + MuseSize.barGap / 2;
      var y = y0;
      final parts = split(h, shares);
      for (var j = 0; j < parts.length; j++) {
        if (parts[j] <= 0) continue;
        paint.color = j < segments.length ? segments[j].$1 : rest;
        canvas.drawRect(Rect.fromLTWH(x, y - parts[j], w, parts[j]), paint);
        y -= parts[j];
      }
    }
  }

  @override
  bool shouldRepaint(MuseStackedBarsPainter old) => old.values != values || old.rest != rest || old.segments.toString() != segments.toString();
}

/// 1.21.0 V14：网速迷你图至少要这么多个采样才画折线。
const museSparkMinSamples = 3;

class _SparklinePainter extends CustomPainter {
  _SparklinePainter(this.values, this.color, this.baseline);

  final List<int> values;
  final Color color;
  final Color baseline;

  @override
  void paint(Canvas canvas, Size size) {
    final y0 = size.height - 1;
    // 1.21.0 V14：不到 [museSparkMinSamples] 个采样只画基线（两个点只会画出一条没信息的斜线）
    if (values.length < museSparkMinSamples) {
      canvas.drawLine(
        Offset(0, y0),
        Offset(size.width, y0),
        Paint()
          ..color = baseline
          ..strokeWidth = 1,
      );
      return;
    }
    final maxV = math.max(values.reduce(math.max), 1);
    final step = size.width / (MuseSpeedHistory.length - 1);
    final start = size.width - step * (values.length - 1);
    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final x = start + step * i;
      final y = y0 - (values[i] / maxV) * (size.height - 2);
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_SparklinePainter old) => old.values != values || old.color != color;
}

class _TrafficTile extends ConsumerWidget {
  const _TrafficTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 1.20.1: the totals rebuild on their own (the shell does not watch the stats)
    return _Tile(
      title: '本次流量',
      valueChild: _LiveStat((s) => museBytes(s.uplinkTotal.toInt() + s.downlinkTotal.toInt())),
      bottom: Align(
        alignment: Alignment.bottomLeft,
        child: _LiveStat((s) => '↑ ${museBytes(s.uplinkTotal.toInt())}   ↓ ${museBytes(s.downlinkTotal.toInt())}', big: false, style: museTileCaption(context)),
      ),
      onTap: () => _showSessionSheet(context),
    );
  }
}

class _RemainingTile extends ConsumerWidget {
  const _RemainingTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mt = MuseTheme.of(context);
    final info = ref.watch(museSubInfoProvider);
    if (info == null) return const SizedBox.shrink();
    final remaining = info.remainingBW < 0 ? 0 : info.remainingBW;
    final share = info.total <= 0 ? 0.0 : (remaining / info.total).clamp(0.0, 1.0);
    final low = share < 0.1;
    return _Tile(
      title: '剩余流量',
      // 与「共 …」同单位、同小数位（「87 GB」配「共 120 GB」）
      value: remaining <= 0 ? '已用完' : museBytesOf(remaining, info.total).split(' / ').first,
      valueColor: remaining <= 0 ? MusePalette.red : null,
      bottom: LayoutBuilder(
        builder: (context, c) => Row(
          children: [
            Expanded(
              child: ClipRSuperellipse(
                borderRadius: MuseRadius.fullAll,
                // 1.31.0（ola 数值平滑）：首次出现从 0 涨到剩余比例，之后每次变化都从当前值平滑补间过去
                child: TweenAnimationBuilder<double>(
                  key: const ValueKey('tile_remaining_bar'),
                  tween: Tween(begin: 0, end: share),
                  duration: museDuration(context, MuseMotion.tick),
                  curve: MuseMotion.curve,
                  builder: (_, v, _) => LinearProgressIndicator(
                    value: v,
                    minHeight: MuseSize.progressBar,
                    backgroundColor: mt.inner,
                    color: low ? MusePalette.orange : museBrandOf(context),
                  ),
                ),
              ),
            ),
            const SizedBox(width: MuseSpace.s8),
            // 1.4.1: ellipsizes instead of overflowing in a narrow tile / at large text
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: c.maxWidth * _trailingShare),
              child: Text(
                '共 ${museBytesOf(remaining, info.total).split(' / ').last}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: museTileCaption(context),
              ),
            ),
          ],
        ),
      ),
      onTap: () => museOpenSubscriptions(context, ref),
    );
  }
}

class _ExpiryTile extends ConsumerWidget {
  const _ExpiryTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(museSubInfoProvider);
    if (info == null) return const SizedBox.shrink();
    final days = museDaysLeft(info.expire);
    final expired = info.isExpired || days < 0;
    final e = info.expire;
    return _Tile(
      title: '到期',
      // 天数与订阅弹层「N 天后到期」同一算法（不满一天算一天）
      value: expired ? '已到期' : '${museDaysShown(info.expire)} 天',
      valueColor: expired ? MusePalette.red : (days < 7 ? MusePalette.orange : null),
      bottom: Align(
        alignment: Alignment.bottomLeft,
        child: Text('${e.year}-${_two(e.month)}-${_two(e.day)}', style: museTileCaption(context)),
      ),
      onTap: () => museOpenSubscriptions(context, ref),
    );
  }

  static String _two(int n) => n.toString().padLeft(2, '0');
}

class _ExitTile extends ConsumerWidget {
  const _ExitTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mt = MuseTheme.of(context);
    final running = ref.watch(museRunningProvider);
    final result = ref.watch(museExitProvider);
    final reach = ref.watch(museReachProvider);
    final info = result?.info;
    final String value;
    Widget bottom;
    if (!running) {
      value = '—';
      bottom = Text('未连接', style: museTileCaption(context));
    } else if (info != null) {
      value = museMaskIp(info.ip);
      final flag = museCountryFlag(info.country);
      bottom = Row(
        children: [
          Expanded(
            child: Text(
              reach == MuseReach.failed ? '无法访问外网' : '${flag ?? ''} ${museCountryLabel(info.country)}'.trim(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: museTileCaption(context).copyWith(color: reach == MuseReach.failed ? MusePalette.orange : null),
            ),
          ),
          // 1.5.3: re-checking in the background; the last result stays
          if (result?.refreshing ?? false) ...[
            SizedBox(
              key: const ValueKey('exit_refreshing'),
              width: MuseSpace.s12,
              height: MuseSpace.s12,
              child: CircularProgressIndicator(strokeWidth: MuseSize.spinnerStroke, color: mt.text2),
            ),
            const SizedBox(width: MuseSpace.s8),
          ],
          InkResponse(
            key: const ValueKey('exit_copy'),
            radius: 16,
            onTap: () async {
              await Clipboard.setData(ClipboardData(text: info.ip));
              try {
                ref.read(inAppNotificationControllerProvider).showSuccessToast('已复制 IP');
              } catch (_) {}
            },
            child: Icon(Icons.copy_outlined, size: MuseIconSize.tiny, color: mt.text3),
          ),
        ],
      );
    } else if (result?.infoFailed ?? false) {
      value = '—';
      bottom = Text('暂时没查到，点按重试', style: museTileCaption(context).copyWith(color: mt.text3));
    } else {
      value = '检测中';
      bottom = Text(reach == MuseReach.failed ? '无法访问外网' : '…', style: museTileCaption(context));
    }
    return _Tile(
      title: '出口 IP',
      value: value,
      bottom: Align(alignment: Alignment.bottomLeft, child: bottom),
      // 1.12.0: 点开看出口详情（运营商 / ASN / IP 类型），诊断在详情里
      onTap: () => showMuseExitDetailSheet(context),
    );
  }
}

class _AdBlockTile extends ConsumerWidget {
  const _AdBlockTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final level = MuseAdBlockLevel.fromKey(ref.watch(Preferences.museAdBlockLevel));
    return _Tile(
      title: '去广告',
      value: level.title,
      bottomHeight: MuseSize.segmented,
      bottom: MuseSegmented<MuseAdBlockLevel>(
        key: const ValueKey('adblock_segmented'),
        values: MuseAdBlockLevel.values,
        selected: level,
        label: (l) => l.title,
        onChanged: (l) => ref.read(Preferences.museAdBlockLevel.notifier).update(l.key),
      ),
    );
  }
}

/// 网速 / 本次流量 details: this session's numbers (the traffic chart comes later).
Future<void> _showSessionSheet(BuildContext context) =>
    showMuseBottomSheet<void>(context: context, showDragHandle: true, backgroundColor: MuseTheme.of(context).card, builder: (_) => const _SessionSheet());

class _SessionSheet extends ConsumerWidget {
  const _SessionSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mt = MuseTheme.of(context);
    final s = ref.watch(museStatsProvider);
    final since = ref.watch(museConnectedSinceProvider).valueOrNull;
    final rows = <(String, String)>[
      ('下载速度', museSpeedText(s.downlink.toInt())),
      ('上传速度', museSpeedText(s.uplink.toInt())),
      ('本次下载', museBytes(s.downlinkTotal.toInt())),
      ('本次上传', museBytes(s.uplinkTotal.toInt())),
      if (since != null) ('已连接', museFormatDuration(DateTime.now().difference(since))),
    ];
    return SafeArea(
      child: Padding(
        key: const ValueKey('session_sheet'),
        padding: const EdgeInsets.fromLTRB(MuseSpace.s24, 0, MuseSpace.s24, MuseSpace.s24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('本次连接', style: MuseType.title(context)),
            const SizedBox(height: MuseSpace.s12),
            for (final (k, v) in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: MuseSpace.s8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(k, style: MuseType.body(context).copyWith(color: mt.text2)),
                    ),
                    Text(v, style: MuseType.body(context).copyWith(fontFeatures: MuseType.tabular)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 编辑首页 (top bar / end of the tiles) or long-press a tile: drag to reorder, switch to show / hide.
Future<void> showMuseTileEditor(BuildContext context) => showMuseBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  backgroundColor: MuseTheme.of(context).card,
  builder: (_) => const _TileEditor(),
);

class _TileEditor extends ConsumerWidget {
  const _TileEditor();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mt = MuseTheme.of(context);
    final order = museParseTileOrder(ref.watch(Preferences.museHomeTileOrder));
    final hidden = museParseHiddenTiles(ref.watch(Preferences.museHomeTilesHidden));
    final windows = PlatformUtils.isWindows;
    final shown = [
      for (final t in order)
        if (museTileOnPlatform(t, windows: windows)) t,
    ];
    return SafeArea(
      child: Column(
        key: const ValueKey('tile_editor'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(MuseSpace.s24, 0, MuseSpace.s24, MuseSpace.s8),
            child: Text('首页卡片', style: MuseType.title(context)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(MuseSpace.s24, 0, MuseSpace.s24, MuseSpace.s8),
            child: Text(
              '打开开关显示卡片，关闭隐藏；按住左侧把手拖动排序',
              key: const ValueKey('tile_editor_hint'),
              style: MuseType.caption(context).copyWith(color: mt.text2),
            ),
          ),
          Flexible(
            child: ReorderableListView(
              shrinkWrap: true,
              // 1.23.0 N6：长按拖起振一下（中），放下咔哒一下
              onReorderStart: (_) => museHaptic(MuseHaptic.lift),
              onReorderEnd: (_) => museHaptic(MuseHaptic.drop),
              buildDefaultDragHandles: false,
              onReorder: (from, to) {
                final next = museReorderShownTiles(order, shown, from, to);
                ref.read(Preferences.museHomeTileOrder.notifier).update(museTileOrderToRaw(next));
              },
              children: [
                for (final (i, t) in shown.indexed)
                  ListTile(
                    key: ValueKey('tile_edit_${t.key}'),
                    contentPadding: const EdgeInsets.symmetric(horizontal: MuseSpace.s16),
                    leading: ReorderableDragStartListener(
                      index: i,
                      child: Icon(Icons.drag_indicator_outlined, size: MuseIconSize.small, color: mt.text3),
                    ),
                    title: Text(t.title, style: MuseType.body(context)),
                    trailing: Switch.adaptive(
                      value: !hidden.contains(t),
                      activeTrackColor: museBrandOf(context),
                      onChanged: (_) async {
                        final next = museToggleHiddenTile(hidden, t);
                        await ref.read(Preferences.museHomeTilesHidden.notifier).update(museHiddenTilesToRaw(next));
                        // 出口检测 runs only while its tile is shown
                        if (t == MuseHomeTile.exit) {
                          await ref.read(Preferences.museExitCheck.notifier).update(!next.contains(t));
                        }
                      },
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: MuseSpace.s8),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- empty state

/// 1.9.0 #18: the first-run choices (key, icon, label, action); 扫码 only where there is a camera
/// scanner (phones).
List<(String, IconData, String, MuseAddAction)> museFirstRunActions({required bool qr}) => [
  ('first_run_paste', Icons.content_paste_outlined, '粘贴链接', MuseAddAction.paste),
  if (qr) ('first_run_qr', Icons.qr_code_scanner_outlined, '扫码', MuseAddAction.qr),
  ('first_run_file', Icons.insert_drive_file_outlined, '从文件导入', MuseAddAction.file),
];

bool museFirstRunQr() => !PlatformUtils.isDesktop;

class _EmptyState extends ConsumerWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mt = MuseTheme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.symmetric(horizontal: MuseSpace.page(context), vertical: MuseSpace.s32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Container(
            key: const ValueKey('home_empty_guide'),
            padding: const EdgeInsets.all(MuseSpace.s24),
            decoration: mt.cardDecoration(),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: MuseSize.emptyArt,
                  height: MuseSize.emptyArt,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: museBrandOf(context).withValues(alpha: 0.1), shape: BoxShape.circle),
                  child: Assets.images.glyph.svg(
                    width: MuseSize.emptyIcon,
                    height: MuseSize.emptyIcon,
                    colorFilter: ColorFilter.mode(museBrandOf(context), BlendMode.srcIn),
                  ),
                ),
                const SizedBox(height: MuseSpace.s16),
                Text('还没有订阅', style: MuseType.title(context)),
                const SizedBox(height: MuseSpace.s8),
                // 1.9.0 #18: first run — three ways to add, the same import the add sheet uses
                Text('选一种方式导入订阅', style: MuseType.caption(context).copyWith(color: mt.text2)),
                const SizedBox(height: MuseSpace.s24),
                for (final (key, icon, label, action) in museFirstRunActions(qr: museFirstRunQr()))
                  Padding(
                    padding: const EdgeInsets.only(bottom: MuseSpace.s8),
                    child: SizedBox(
                      width: double.infinity,
                      height: MuseSize.button,
                      child: action == MuseAddAction.paste
                          ? FilledButton.icon(
                              key: ValueKey(key),
                              style: FilledButton.styleFrom(backgroundColor: museBrandOf(context), shape: MuseShape.full),
                              onPressed: () => ref.read(bottomSheetsNotifierProvider.notifier).showAddProfile(action: action),
                              icon: Icon(icon),
                              label: Text(label),
                            )
                          : OutlinedButton.icon(
                              key: ValueKey(key),
                              style: OutlinedButton.styleFrom(shape: MuseShape.full),
                              onPressed: () => ref.read(bottomSheetsNotifierProvider.notifier).showAddProfile(action: action),
                              icon: Icon(icon),
                              label: Text(label),
                            ),
                    ),
                  ),
                TextButton(
                  key: const ValueKey('empty_add_button'),
                  onPressed: () => ref.read(bottomSheetsNotifierProvider.notifier).showAddProfile(),
                  child: Text('更多方式（手动输入等）', style: TextStyle(color: museBrandOf(context))),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// [child] blurred when [masked] (隐私模式).
Widget museMaybeMask(bool masked, Widget child) => masked
    ? ImageFiltered(
        key: const ValueKey('privacy_mask'),
        imageFilter: ImageFilter.blur(sigmaX: MuseSize.privacyBlur, sigmaY: MuseSize.privacyBlur),
        child: child,
      )
    : child;

/// 1.30.0 错峰入场：首次出现时淡入并上移 8，每格晚 40 ms（最多前 8 格，总长 ≤ 400 ms），只播一次；
/// 系统「移除动画」或省电时直接到位。
class MuseStagger extends StatefulWidget {
  const MuseStagger({super.key, required this.index, required this.child});

  final int index;
  final Widget child;

  static const step = Duration(milliseconds: 40);
  /// 1.31.0：240 → 360ms、上移 8 → 16 dp（明显档，用户 2026-12-14 要求）
  static const base = Duration(milliseconds: 360);
  static const rise = 16.0;
  static const maxIndex = 8;

  @override
  State<MuseStagger> createState() => _MuseStaggerState();
}

class _MuseStaggerState extends State<MuseStagger> with SingleTickerProviderStateMixin {
  AnimationController? _c;
  Animation<double>? _a;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_c != null) return;
    if (museReduceMotion(context)) return;
    final n = widget.index.clamp(0, MuseStagger.maxIndex);
    final total = MuseStagger.base + MuseStagger.step * n;
    final c = AnimationController(vsync: this, duration: total)..forward();
    _c = c;
    _a = CurvedAnimation(
      parent: c,
      curve: Interval(MuseStagger.step.inMilliseconds * n / total.inMilliseconds, 1, curve: MuseMotion.curve),
    );
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final a = _a;
    if (a == null) return widget.child;
    return AnimatedBuilder(
      animation: a,
      child: widget.child,
      builder: (context, child) => Opacity(
        opacity: a.value,
        child: Transform.translate(offset: Offset(0, MuseStagger.rise * (1 - a.value)), child: child),
      ),
    );
  }
}
