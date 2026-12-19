import 'dart:io';

import 'package:hiddify/features/muse/logic/home_tiles.dart' as tiles;
import 'package:flutter/material.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/logger/logger_setup.dart';
import 'package:hiddify/core/model/constants.dart';
import 'package:hiddify/features/connection/model/connection_status.dart';
import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/auto_start/notifier/auto_start_notifier.dart';
import 'package:hiddify/features/muse/desktop/desktop_actions.dart';
import 'package:hiddify/features/muse/home/node_label.dart';
import 'package:hiddify/features/muse/logic/proxy_env.dart';
import 'package:hiddify/singbox/model/singbox_config_enum.dart';
import 'package:hiddify/features/muse/model/route_mode.dart';
import 'package:hiddify/features/proxy/overview/proxies_overview_notifier.dart';
import 'package:hiddify/features/muse/home/node_memory.dart';
import 'package:hiddify/core/preferences/general_preferences.dart';
import 'package:hiddify/features/muse/data/muse_prefs.dart';
import 'package:hiddify/features/muse/logic/node_prefs.dart' show museParseFavorites;
import 'package:hiddify/features/muse/logic/node_tools.dart' show museAddRecent, museRecentFromRaw, museRecentToRaw;
import 'package:hiddify/features/muse/home/reachability.dart';
import 'package:hiddify/features/stats/notifier/stats_notifier.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart' show Notifier, NotifierProvider;
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hiddify/features/proxy/active/active_proxy_notifier.dart';
import 'package:hiddify/features/window/notifier/window_notifier.dart';
import 'package:hiddify/gen/assets.gen.dart';
import 'package:hiddify/utils/utils.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';
import 'package:hiddify/core/localization/zh_hant.dart' show museZh;

part 'system_tray_notifier.g.dart';

@Riverpod(keepAlive: true)
class SystemTrayNotifier extends _$SystemTrayNotifier with TrayListener, AppLogger {
  bool listenerAdded = false;
  String? _lastMenuLine;
  String? _lastIcon;
  String? _lastMenuKey;
  @override
  Future<void> build() async {
    assert(PlatformUtils.isDesktop);
    if (!listenerAdded) {
      trayManager.addListener(this);
      listenerAdded = true;
    }
    await _initializeTray();
  }

  Future<void> _initializeTray() async {
    final t = await ref.watch(translationsProvider.future);
    // 穿云 1.2.8: the icon follows the real connection status; the delay only goes into the tooltip.
    // Both are watched without waiting, so a missing delay (no 测速 yet) never holds the tray back
    // and every status / delay change rebuilds it.
    final connection = await ref.watch(connectionNotifierProvider.future).catchError((e) {
      loggy.warning("error getting connection status", e);
      return const ConnectionStatus.disconnected();
    });
    final urlTestDelay = ref.watch(activeProxyNotifierProvider).valueOrNull?.urlTestDelay ?? 0;
    final speed = ref.watch(museTraySpeedProvider);

    // 1.5.0 #144: orange while connected but the internet can't be reached through the node
    final reach = ref.watch(museReachProvider);
    final icon = museTrayWarning(connection, reach)
        ? (PlatformUtils.isWindows ? museTrayWarningIco : museTrayWarningPng)
        : _trayIconPath(museTrayIconStatus(connection));
    if (icon != _lastIcon) {
      _lastIcon = icon;
      // 1.36.0 macOS：未连接用纯黑模板图（菜单栏随深浅色自动反色），其余状态保留颜色
      await trayManager.setIcon(icon, isTemplate: PlatformUtils.isMacOS && icon == museTrayMacIdlePng);
    }
    if (Platform.isMacOS) {
      windowManager.setBadgeLabel(connection is Connected && ConnectionConst.isValidDelay(urlTestDelay) ? "${urlTestDelay}ms" : "-ms");
    }
    if (!PlatformUtils.isLinux) {
      await trayManager.setToolTip(museTrayTooltip(connection, urlTestDelay, connection.present(t), speed: speed));
    }
    // 穿云 1.2.3: 节点 submenu (switch node, see delays, 测速) while connected
    final running = ref.watch(serviceRunningProvider);
    final group = running ? ref.watch(proxiesOverviewNotifierProvider).valueOrNull : null;
    _groupTag = group?.tag;
    final items = group == null
        ? const <({String tag, String name, int delay})>[]
        : [
            for (final e in group.items)
              if (!e.isGroup) (tag: e.tag, name: e.tagDisplay.isNotEmpty ? e.tagDisplay : e.tag, delay: e.urlTestDelay),
          ];
    final nodes = group == null ? const <MuseTrayNode>[] : museTrayNodes(items, selected: group.selected);
    final pinned = group == null
        ? (favorites: const <MuseTrayNode>[], recent: const <MuseTrayNode>[])
        : museTrayPinned(
            items,
            selected: group.selected,
            favorites: museParseFavorites(ref.watch(Preferences.museFavoriteNodes)),
            recent: museRecentFromRaw(ref.watch(MusePrefs.recentNodes)),
          );
    final windows = PlatformUtils.isWindows;
    final desktopPc = windows || PlatformUtils.isMacOS; // 1.36.0：Mac 菜单栏同样能切接管方式、开机自启
    final spec = museTrayMenuSpec(
      connection,
      ref.watch(ConfigOptions.museRouteMode),
      nodes: nodes,
      favorites: pinned.favorites,
      recent: pinned.recent,
      speed: speed,
      moreNodes: group != null && group.items.where((e) => !e.isGroup).length > museTrayMaxNodes,
      serviceMode: desktopPc ? ref.watch(ConfigOptions.serviceMode) : null,
      autoStart: desktopPc ? (ref.watch(autoStartNotifierProvider).valueOrNull ?? false) : null,
      copyEnv: desktopPc,
      mac: PlatformUtils.isMacOS,
    );
    final menuKey = _specKey(spec);
    if (menuKey != _lastMenuKey) {
      _lastMenuKey = menuKey;
      await trayManager.setContextMenu(_trayMenu(spec));
    }
  }

  String? _groupTag;

  // 穿云: 显示 / 连接|断开 / 退出 — nothing else
  String _specKey(List<MuseTrayItem> spec) =>
      spec.map((e) => '${e.key}=${e.label}${e.checked}${e.disabled}[${_specKey(e.children)}]').join(';');

  Menu _trayMenu(List<MuseTrayItem> spec) {
    // 穿云 1.2: one line in app.log, checked by the Windows smoke test
    // (app.log keeps errors only, so the line goes in as a marker, once per distinct menu;
    // the 网速 line changes every few seconds and is left out of it)
    final line =
        "tray menu: ${spec.where((e) => e.key != 'speed').map((e) => e.key == '-' ? '|' : '${e.label}${e.checked ? '*' : ''}').join(' ')}";
    loggy.info(line);
    if (line != _lastMenuLine) {
      _lastMenuLine = line;
      logMarkLine(line);
    }
    return _menuOf(spec);
  }

  Menu _menuOf(List<MuseTrayItem> spec) => Menu(
    items: [
      for (final e in spec)
        if (e.key == '-')
          MenuItem.separator()
        else if (e.children.isNotEmpty)
          MenuItem.submenu(key: e.key, label: museZh(e.label), disabled: e.disabled, submenu: _menuOf(e.children))
        else if (e.checkable)
          MenuItem.checkbox(key: e.key, label: museZh(e.label), checked: e.checked, disabled: e.disabled)
        else
          MenuItem(key: e.key, label: museZh(e.label), disabled: e.disabled),
    ],
  );

  String _trayIconPath(ConnectionStatus status) {
    final isDarkMode = WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.dark;
    const images = Assets.images;
    final isWindows = PlatformUtils.isWindows;
    switch (status) {
      case Connected():
        return isWindows ? images.trayIconConnectedIco : images.trayIconConnectedPng.path;
      // 1.21.0 I6：连接中单独一张（字形 + 琥珀色半圆角标）；断开中仍用灰色
      case Connecting():
        return isWindows ? museTrayConnectingIco : museTrayConnectingPng;
      case Disconnecting():
        return isWindows ? images.trayIconDisconnectedIco : images.trayIconDisconnectedPng.path;
      // 未连接只有字形：深色用浅色字形，浅色用景泰蓝字形（两个平台一致）
      case Disconnected():
        if (PlatformUtils.isMacOS) return museTrayMacIdlePng;
        return isWindows
            ? isDarkMode
                  ? images.trayIconDarkIco
                  : images.trayIconIco
            : isDarkMode
            ? images.trayIconDarkPng.path
            : images.trayIconPng.path;
    }
  }

  @override
  Future<void> onTrayMenuItemClick(MenuItem menuItem) async {
    final key = menuItem.key ?? '';
    try {
      if (key == 'dashboard') {
        await ref.read(windowNotifierProvider.notifier).show();
      } else if (key == 'connection') {
        await museRunDesktopAction(ref, MuseDesktopAction.toggleConnection);
      } else if (key.startsWith('mode:')) {
        await ref.read(ConfigOptions.museRouteMode.notifier).update(MuseRouteMode.fromKey(key.substring(5)));
      } else if (key == 'nodes:more') {
        await museRunDesktopAction(ref, MuseDesktopAction.openNodes);
      } else if (key.startsWith('node:')) {
        final group = _groupTag;
        if (group == null) return;
        final tag = key.substring(5);
        await museSelectNodeFrom(ref, group, tag);
        // 1.17.0 R18: a switch from the tray counts as 最近使用 too (same list as the 节点 page)
        final c = ref.container;
        await c
            .read(MusePrefs.recentNodes.notifier)
            .update(museRecentToRaw(museAddRecent(museRecentFromRaw(c.read(MusePrefs.recentNodes)), tag, keep: 8)));
      } else if (key == 'urltest') {
        final group = _groupTag;
        if (group == null) return;
        await ref.read(proxiesOverviewNotifierProvider.notifier).urlTest(group);
      } else if (key == 'svc:proxy') {
        await museRunDesktopAction(ref, MuseDesktopAction.systemProxy);
      } else if (key == 'svc:tun') {
        await museRunDesktopAction(ref, MuseDesktopAction.tun);
      } else if (key == 'autostart') {
        await museRunDesktopAction(ref, MuseDesktopAction.toggleAutoStart);
      } else if (key.startsWith('env:')) {
        await museRunDesktopAction(ref, MuseDesktopAction.copyEnv, shell: MuseShellKind.fromKey(key.substring(4)));
      } else if (key == 'quit') {
        await ref.read(windowNotifierProvider.notifier).exit();
      }
    } catch (e) {
      loggy.warning('tray: $key failed', e);
    }
  }

  @override
  Future<void> onTrayIconMouseDown() async {
    // if (Platform.isMacOS) {
    //   await trayManager.popUpContextMenu();
    // } else {
    //   await ref.read(windowNotifierProvider.notifier).hideOrShow();
    // }
    // 1.36.0 macOS：点菜单栏图标弹出菜单（Mac 的习惯，菜单里有「显示窗口」）
    if (PlatformUtils.isMacOS) return trayManager.popUpContextMenu();
    // 穿云: a left click on the tray icon always brings the window up (Windows convention)
    await ref.read(windowNotifierProvider.notifier).show();
  }

  @override
  Future<void> onTrayIconRightMouseDown() async {
    await trayManager.popUpContextMenu();
  }
}

// @Riverpod(keepAlive: true)
// class SystemTrayNotifier extends _$SystemTrayNotifier with AppLogger {
//   @override
//   Future<void> build() async {
//     if (!PlatformUtils.isDesktop) return;

//     final activeProxy = await ref.watch(activeProxyNotifierProvider.future);
//     final delay = activeProxy.urlTestDelay;
//     final newConnectionStatus = delay > 0 && delay < 65000;
//     ConnectionStatus connection;
//     try {
//       connection = await ref.watch(connectionNotifierProvider.future);
//     } catch (e) {
//       loggy.warning("error getting connection status", e);
//       connection = const ConnectionStatus.disconnected();
//     }

//     final t = await ref.watch(translationsProvider.future);

//     var tooltip = Constants.appName;
//     final serviceMode = ref.watch(ConfigOptions.serviceMode);
//     if (connection is Disconnected) {
//       setIcon(connection);
//     } else if (newConnectionStatus) {
//       setIcon(const Connected());
//       tooltip = "$tooltip - ${connection.present(t)}";
//       if (newConnectionStatus) {
//         tooltip = "$tooltip : ${delay}ms";
//       } else {
//         tooltip = "$tooltip : -";
//       }
//       // else if (delay>1000)
//       //   SystemTrayNotifier.setIcon(timeout ? Disconnecting() : Connecting());
//     } else {
//       setIcon(const Disconnecting());
//       tooltip = "$tooltip - ${connection.present(t)}";
//     }
//     if (Platform.isMacOS) {
//       windowManager.setBadgeLabel("${delay}ms");
//     }
//     if (!Platform.isLinux) await trayManager.setToolTip(tooltip);

//     // final destinations = <(String label, String location)>[
//     //   (t.home.pageTitle, const HomeRoute().location),
//     //   (t.proxies.pageTitle, const ProfilesOverviewRoute().location),
//     //   (t.logs.title, const LogsOverviewRoute().location),
//     //   // (t.settings.pageTitle, const SettingsRoute().location),
//     //   (t.about.pageTitle, const AboutRoute().location),
//     // ];

//     // loggy.debug('updating system tray');

//     final menu = Menu(
//       items: [
//         MenuItem(
//           label: t.tray.dashboard,
//           onClick: (_) async {
//             await ref.read(windowNotifierProvider.notifier).open();
//           },
//         ),
//         MenuItem.separator(),
//         MenuItem.checkbox(
//           label: switch (connection) {
//             Disconnected() => t.tray.status.connect,
//             Connecting() => t.tray.status.connecting,
//             Connected() => t.tray.status.disconnect,
//             Disconnecting() => t.tray.status.disconnecting,
//           },
//           // checked: connection.isConnected,
//           checked: false,
//           disabled: connection.isSwitching,
//           onClick: (_) async {
//            await ref.read(connectionNotifierProvider.notifier).toggleConnection();
//          },
//        ),
//         MenuItem.separator(),
//         MenuItem(
//           label: t.config.serviceMode,
//           icon: Assets.images.trayIconIco,
//           disabled: true,
//         ),

//         ...ServiceMode.values.map(
//           (e) => MenuItem.checkbox(
//             checked: e == serviceMode,
//             key: e.name,
//             label: e.present(t),
//             onClick: (menuItem) async {
//               final newMode = ServiceMode.values.byName(menuItem.key!);
//               loggy.debug("switching service mode: [$newMode]");
//               await ref.read(ConfigOptions.serviceMode.notifier).update(newMode);
//             },
//           ),
//         ),

//         // MenuItem.submenu(
//         //   label: t.tray.open,
//         //   submenu: Menu(
//         //     items: [
//         //       ...destinations.map(
//         //         (e) => MenuItem(
//         //           label: e.$1,
//         //           onClick: (_) async {
//         //             await ref.read(windowNotifierProvider.notifier).open();
//         //             ref.read(routerProvider).go(e.$2);
//         //           },
//         //         ),
//         //       ),
//         //     ],
//         //   ),
//         // ),
//         MenuItem.separator(),
//         MenuItem(
//           label: t.tray.quit,
//           onClick: (_) async {
//             return ref.read(windowNotifierProvider.notifier).quit();
//           },
//         ),
//       ],
//     );

//     await trayManager.setContextMenu(menu);
//   }

//   static void setIcon(ConnectionStatus status) {
//     if (!PlatformUtils.isDesktop) return;
//     trayManager
//         .setIcon(
//           _trayIconPath(status),
//           isTemplate: Platform.isMacOS,
//         )
//         .asStream();
//   }

//   static String _trayIconPath(ConnectionStatus status) {
//     if (Platform.isWindows) {
//       final Brightness brightness = WidgetsBinding.instance.platformDispatcher.platformBrightness;
//       final isDarkMode = brightness == Brightness.dark;
//       switch (status) {
//         case Connected():
//           return Assets.images.trayIconConnectedIco;
//         case Connecting():
//           return Assets.images.trayIconDisconnectedIco;
//         case Disconnecting():
//           return Assets.images.trayIconDisconnectedIco;
//         case Disconnected():
//           if (isDarkMode) {
//             return Assets.images.trayIconIco;
//           } else {
//             return Assets.images.trayIconDarkIco;
//           }
//       }
//     }
//     // const isDarkMode = false;
//     switch (status) {
//       case Connected():
//         return Assets.images.trayIconConnectedPng.path;
//       case Connecting():
//         return Assets.images.trayIconDisconnectedPng.path;
//       case Disconnecting():
//         return Assets.images.trayIconDisconnectedPng.path;
//       case Disconnected():
//         // if (isDarkMode) {
//         //   return Assets.images.trayIconDarkPng.path;
//         // } else {
//         //   return Assets.images.trayIconPng.path;
//         // }
//         return Assets.images.trayIconPng.path;
//     }
//     // return Assets.images.trayIconPng.path;
//   }
// }

/// One entry of the tray menu ('-' = separator).
class MuseTrayItem {
  const MuseTrayItem(
    this.key,
    this.label, {
    this.checkable = false,
    this.checked = false,
    this.disabled = false,
    this.children = const [],
  });

  /// a submenu when not empty
  final List<MuseTrayItem> children;

  final String key;
  final String label;
  final bool checkable;
  final bool checked;
  final bool disabled;
}

/// One node in the tray's 节点 submenu.
class MuseTrayNode {
  const MuseTrayNode(this.tag, this.label, {this.selected = false});

  final String tag;
  final String label;
  final bool selected;
}

/// The tray lists at most this many nodes (fastest first); the window has the full list.
const museTrayMaxNodes = 30;

/// Nodes for the tray: fastest first (untested and timed-out last), the selected one always
/// included, each labelled `name   123 ms` / `超时`.
List<MuseTrayNode> museTrayNodes(List<({String tag, String name, int delay})> items, {required String selected}) {
  final sorted = museSortNodes<({String tag, String name, int delay})>(
    items,
    isGroup: (_) => false,
    delay: (e) => e.delay,
    isValidDelay: ConnectionConst.isValidDelay,
  );
  final picked = sorted.take(museTrayMaxNodes).toList();
  if (!picked.any((e) => e.tag == selected)) {
    final sel = sorted.where((e) => e.tag == selected).firstOrNull;
    if (sel != null) picked.insert(0, sel);
  }
  return [for (final e in picked) MuseTrayNode(e.tag, '${e.name}${museTrayDelayText(e.delay)}', selected: e.tag == selected)];
}

/// 1.17.0 R18: `   123 ms`, `   超时` or `   未测` (never tested since the list was loaded).
String museTrayDelayText(int d) => d == 0 ? '   未测' : (ConnectionConst.isValidDelay(d) ? '   $d ms' : '   超时');

/// 1.17.0 R18: the tray's 收藏 / 最近使用 submenus: only nodes of the current group, in the user's
/// order (favourites as stored, recent newest first), at most [max] each. Read from the stored
/// lists when the menu is rebuilt; nothing is tested for it.
({List<MuseTrayNode> favorites, List<MuseTrayNode> recent}) museTrayPinned(
  List<({String tag, String name, int delay})> items, {
  required String selected,
  required Iterable<String> favorites,
  required List<String> recent,
  int max = 10,
}) {
  final byTag = {for (final e in items) e.tag: e};
  List<MuseTrayNode> pick(Iterable<String> tags) => [
    for (final t in tags.where(byTag.containsKey).take(max))
      MuseTrayNode(t, '${byTag[t]!.name}${museTrayDelayText(byTag[t]!.delay)}', selected: t == selected),
  ];
  return (favorites: pick(favorites), recent: pick(recent));
}

/// 穿云 tray right-click menu: 连接/断开 · 规则/全局 · 节点 ▸ (1.2.3, while connected) · 显示窗口 · 退出.
/// 1.6.0 C8 (Windows, when the values are given): 系统代理 / TUN 模式 (checked), 开机自启 (checked),
/// 复制终端代理命令 ▸ (CMD / PowerShell / Bash), 节点 ▸ 更多… when the group has more than
/// [museTrayMaxNodes]. 「连接」「规则」「全局」「显示窗口」「退出」 keep their wording and relative order
/// (tool/smoke/app_smoke.ps1 tray-menu check).
List<MuseTrayItem> museTrayMenuSpec(
  ConnectionStatus connection,
  MuseRouteMode mode, {
  List<MuseTrayNode> nodes = const [],
  List<MuseTrayNode> favorites = const [],
  List<MuseTrayNode> recent = const [],
  String? speed,
  bool moreNodes = false,
  ServiceMode? serviceMode,
  bool? autoStart,
  bool copyEnv = false,
  bool mac = false,
}) {
  final desktop = [
    if (serviceMode != null) ...[
      MuseTrayItem('svc:proxy', '系统代理', checkable: true, checked: serviceMode != ServiceMode.tun),
      MuseTrayItem('svc:tun', mac ? 'TUN 增强模式' : 'TUN 模式', checkable: true, checked: serviceMode == ServiceMode.tun),
    ],
    if (autoStart != null) MuseTrayItem('autostart', '开机自启', checkable: true, checked: autoStart),
    if (copyEnv)
      MuseTrayItem(
        'env',
        '复制终端代理命令',
        // 1.36.0 macOS：终端只有 Bash / Zsh 这一种写法
        children: [
          for (final k in MuseShellKind.values)
            if (!mac || k == MuseShellKind.bash) MuseTrayItem('env:${k.name}', mac ? 'Bash / Zsh' : k.title),
        ],
      ),
  ];
  return [
    // 穿云 1.2.8: current speed (read-only line) while connected
    if (connection is Connected && speed != null && speed.isNotEmpty) MuseTrayItem('speed', speed, disabled: true),
    MuseTrayItem(
      'connection',
      switch (connection) {
        Disconnected() => '连接',
        Connecting() => '连接中…',
        Connected() => '断开',
        Disconnecting() => '断开中…',
      },
      disabled: connection.isSwitching,
    ),
    const MuseTrayItem('-', ''),
    for (final m in MuseRouteMode.values) MuseTrayItem('mode:${m.key}', m.title, checkable: true, checked: m == mode),
    const MuseTrayItem('-', ''),
    if (connection is Connected && nodes.isNotEmpty)
      MuseTrayItem(
        'nodes',
        '节点',
        children: [
          // 1.17.0 R18: 收藏 / 最近使用 first (only when there are any)
          if (favorites.isNotEmpty)
            MuseTrayItem('nodes:fav', '收藏', children: [
              for (final n in favorites) MuseTrayItem('node:${n.tag}', n.label, checkable: true, checked: n.selected),
            ]),
          if (recent.isNotEmpty)
            MuseTrayItem('nodes:recent', '最近使用', children: [
              for (final n in recent) MuseTrayItem('node:${n.tag}', n.label, checkable: true, checked: n.selected),
            ]),
          if (favorites.isNotEmpty || recent.isNotEmpty) const MuseTrayItem('-', ''),
          for (final n in nodes) MuseTrayItem('node:${n.tag}', n.label, checkable: true, checked: n.selected),
          const MuseTrayItem('-', ''),
          if (moreNodes) const MuseTrayItem('nodes:more', '更多…'),
          const MuseTrayItem('urltest', '测延迟'),
        ],
      ),
    if (desktop.isNotEmpty) ...[...desktop, const MuseTrayItem('-', '')],
    const MuseTrayItem('dashboard', '显示窗口'),
    const MuseTrayItem('quit', '退出'),
  ];
}

/// 1.5.0 #144: the tray has three looks: grey (off / switching), blue (connected), orange
/// (connected, but the post-connect check found no internet through the node).
const museTrayWarningIco = 'assets/images/tray_icon_warning.ico';
const museTrayWarningPng = 'assets/images/tray_icon_warning.png';
const museTrayConnectingIco = 'assets/images/tray_icon_connecting.ico';
const museTrayConnectingPng = 'assets/images/tray_icon_connecting.png';

/// 1.36.0 macOS：菜单栏未连接时的模板图（tool/gen_mac_icons.py 生成）
const museTrayMacIdlePng = 'assets/images/tray_icon_mac.png';

bool museTrayWarning(ConnectionStatus connection, MuseReach reach) => connection is Connected && reach == MuseReach.failed;

/// 穿云 1.2.8: the tray icon is blue as soon as the tunnel is really up (no delay needed).
ConnectionStatus museTrayIconStatus(ConnectionStatus connection) => connection;

/// Tray tooltip: `穿云 - 已连接 · 123ms · ↓1.2 MB/s ↑30 KB/s`; delay / speed only when known.
String museTrayTooltip(ConnectionStatus connection, int urlTestDelay, String statusText, {String? speed}) {
  final parts = ["${Constants.appName} - $statusText"];
  if (connection is Connected) {
    if (ConnectionConst.isValidDelay(urlTestDelay)) parts.add('${urlTestDelay}ms');
    if (speed != null && speed.isNotEmpty) parts.add(speed);
  }
  return parts.join(' · ');
}

/// `↓1.2 MB/s ↑30 KB/s` for the tray (1.4.0: KB/s at least).
String museSpeedText(int uplink, int downlink) => '↓${tiles.museSpeedText(downlink)} ↑${tiles.museSpeedText(uplink)}';

/// 穿云 1.2.8: the current speed for the tray, at most one change every 3 s (so the tray isn't
/// rebuilt every second); null while disconnected.
final museTraySpeedProvider = NotifierProvider<MuseTraySpeed, String?>(MuseTraySpeed.new);

class MuseTraySpeed extends Notifier<String?> {
  DateTime _last = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  String? build() {
    if (!ref.watch(serviceRunningProvider)) return null;
    ref.listen(statsNotifierProvider, (_, next) {
      final v = next.valueOrNull;
      if (v == null) return;
      final now = DateTime.now();
      if (now.difference(_last) < const Duration(seconds: 3)) return;
      _last = now;
      final text = museSpeedText(v.uplink.toInt(), v.downlink.toInt());
      if (text != state) state = text;
    });
    return null;
  }
}
