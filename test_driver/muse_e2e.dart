// 穿云 1.2.1 - emulator end-to-end target (debug build only, never shipped).
// Runs the real app (prod environment, real core, real VPN service) with a Flutter Driver
// extension whose commands let test_driver/muse_e2e_test.dart switch theme, open pages, add a
// test profile, connect, read the speed stats and time a node test. The host side takes real
// device screenshots (status bar included) with adb.
// Part of 穿云, a fork of Hiddify (https://github.com/hiddify/hiddify-app), GPLv3.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_driver/driver_extension.dart';
import 'package:hiddify/features/muse/nodes/subs_sheet.dart' show MuseSubsPanel;
import 'package:hiddify/features/muse/widget/signal_arrow.dart' show SignalArrow;
import 'package:hiddify/features/muse/data/rule_set_updater.dart' show MuseRuleSetUpdater;
import 'package:hiddify/bootstrap.dart';
import 'package:hiddify/core/model/environment.dart';
import 'package:hiddify/core/preferences/general_preferences.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/features/muse/data/crash_recorder.dart';
import 'package:hiddify/features/muse/data/muse_prefs.dart';
import 'package:hiddify/core/router/bottom_sheets/bottom_sheets_notifier.dart';
import 'package:hiddify/core/router/go_router/go_router_notifier.dart';
import 'package:hiddify/core/theme/app_theme_mode.dart';
import 'package:hiddify/features/app_based_routing/overview/app_list_notifier.dart';
import 'package:hiddify/core/directories/directories_provider.dart';
import 'package:hiddify/core/theme/theme_preferences.dart';
import 'package:hiddify/hiddifycore/core_interface/core_interface_mobile.dart';
import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/profile/notifier/active_profile_notifier.dart';
import 'package:hiddify/features/profile/notifier/profile_notifier.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart' show ConfigOptions;
import 'package:hiddify/features/proxy/overview/proxies_overview_notifier.dart';
import 'package:hiddify/features/stats/notifier/stats_notifier.dart';
import 'package:hiddify/hiddifycore/generated/v2/hcore/hcore.pb.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

ProviderContainer? _container;
ProviderSubscription<Object?>? _statsSub;

ProviderContainer _c() {
  if (_container != null) return _container!;
  ProviderContainer? found;
  void visit(Element e) {
    if (found != null) return;
    if (e.widget is UncontrolledProviderScope) {
      found = (e.widget as UncontrolledProviderScope).container;
      return;
    }
    e.visitChildElements(visit);
  }

  WidgetsBinding.instance.rootElement?.visitChildElements(visit);
  if (found == null) throw StateError('app not up yet');
  return _container = found!; // ignore: unnecessary_null_checks
}

BuildContext? _navigatorContext() {
  BuildContext? ctx;
  void visit(Element e) {
    if (e.widget is Scaffold) ctx = e; // the last (deepest, top-most) scaffold wins
    e.visitChildElements(visit);
  }

  WidgetsBinding.instance.rootElement?.visitChildElements(visit);
  return ctx;
}

Future<String> _handler(String? message) async {
  final msg = message ?? '';
  final i = msg.indexOf(':');
  final cmd = i < 0 ? msg : msg.substring(0, i);
  final arg = i < 0 ? '' : msg.substring(i + 1);
  try {
    switch (cmd) {
      case 'ready':
        _c();
        return 'ok';
      case 'theme':
        await _c().read(themePreferencesProvider.notifier).changeThemeMode(AppThemeMode.values.byName(arg));
        return 'ok';
      case 'go':
        _c().read(goRouterNotiferProvider).goNamed(arg);
        return 'ok';
      case 'back':
        // closes every open dialog / bottom sheet (on any navigator)
        final navs = <NavigatorState>[];
        void visit(Element e) {
          if (e is StatefulElement && e.state is NavigatorState) navs.add(e.state as NavigatorState);
          e.visitChildElements(visit);
        }

        WidgetsBinding.instance.rootElement?.visitChildElements(visit);
        for (final nav in navs.reversed) {
          nav.popUntil((route) => route is! PopupRoute);
        }
        return 'ok:${navs.length}';
      case 'ui':
        // 1.39.0：切换外观 › 主题风格（classic 经典 / flight 飞行仪表台），与深浅色独立
        await _c().read(MusePrefs.uiTheme.notifier).update(arg);
        return 'ok:${_c().read(MusePrefs.uiTheme)}';
      case 'prefs':
        await _c().read(Preferences.keepAliveGuideShown.notifier).update(true);
        return 'ok';
      case 'addProfile':
        await _c().read(addProfileNotifierProvider.notifier).addClipboard(arg);
        // the active-profile stream emits the new row a moment after the insert (e2e #19/#20 read the
        // old null): wait for it, up to 15 s, before reporting
        final sub = _c().listen(activeProfileProvider, (_, _) {});
        try {
          for (var i = 0; i < 60; i++) {
            final p = _c().read(activeProfileProvider).valueOrNull;
            if (p != null) return 'ok:${p.name}';
            await Future<void>.delayed(const Duration(milliseconds: 250));
          }
          return 'no-active-profile';
        } finally {
          sub.close();
        }
      case 'connect':
      case 'disconnect':
        final running = _c().read(serviceRunningProvider);
        if ((cmd == 'connect') != running) await _c().read(connectionNotifierProvider.notifier).toggleConnection();
        return 'ok';
      case 'status':
        final s = _c().read(connectionNotifierProvider);
        return jsonEncode({'status': '${s.valueOrNull}', 'running': _c().read(serviceRunningProvider), 'error': '${s.error ?? ''}'});
      case 'stats':
        // keep the provider alive the way the home page does (it is auto-dispose)
        _statsSub ??= _c().listen(statsNotifierProvider, (_, __) {});
        final st = _c().read(statsNotifierProvider).valueOrNull;
        return jsonEncode({
          'up': st?.uplink.toInt() ?? -1,
          'down': st?.downlink.toInt() ?? -1,
          'upTotal': st?.uplinkTotal.toInt() ?? -1,
          'downTotal': st?.downlinkTotal.toInt() ?? -1,
          'current': st?.currentOutbound ?? '',
        });
      case 'nodes':
        final g = _c().read(proxiesOverviewNotifierProvider).valueOrNull;
        return jsonEncode({
          'tag': g?.tag,
          'selected': g?.selected,
          'items': [
            for (final OutboundInfo e in g?.items ?? <OutboundInfo>[])
              {
                'tag': e.tag,
                'type': e.type,
                'group': e.isGroup,
                'delay': e.urlTestDelay,
                'testedAt': e.hasUrlTestTime() ? e.urlTestTime.toDateTime().millisecondsSinceEpoch : 0,
              },
          ],
        });
      case 'urltest':
        // full manual test of the main group; returns how long until every node reported anew
        final g = _c().read(proxiesOverviewNotifierProvider).valueOrNull;
        if (g == null) return 'no-group';
        final start = DateTime.now();
        await _c().read(proxiesOverviewNotifierProvider.notifier).urlTest(g.tag);
        final deadline = start.add(const Duration(seconds: 90));
        while (DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 250));
          final now = _c().read(proxiesOverviewNotifierProvider).valueOrNull;
          final nodes = (now?.items ?? <OutboundInfo>[]).where((e) => !e.isGroup).toList();
          if (nodes.isNotEmpty &&
              nodes.every((e) => e.hasUrlTestTime() && !e.urlTestTime.toDateTime().isBefore(start.subtract(const Duration(milliseconds: 500))))) {
            return jsonEncode({'ms': DateTime.now().difference(start).inMilliseconds, 'nodes': nodes.length});
          }
        }
        return jsonEncode({'ms': -1});
      case 'staleBgCore':
        // 1.12.1: what a failed widget / quick-tile / boot start left behind before the fix: the
        // background core (mode 4) set up on 127.0.0.1:17079 while the VPN service is stopped
        final d = await _c().read(appDirectoriesProvider.future);
        await CoreInterfaceMobile.methodChannel.invokeMethod('setup', {
          'baseDir': d.baseDir.path,
          'workingDir': d.workingDir.path,
          'tempDir': d.tempDir.path,
          'grpcPort': CoreInterfaceMobile.portBack,
          'mode': 4,
          'debug': false,
        });
        return (await isPortOpen('127.0.0.1', CoreInterfaceMobile.portBack)) ? 'open' : 'closed';
      // 1.13.0: launch paths — 开机自启 (the receiver's own code; a shell may not send BOOT_COMPLETED),
      // 小组件更新, and what 首页 reads about 安全模式 / 上次异常
      case 'e2eBoot':
        return '${await const MethodChannel('com.chuanyun.app/system').invokeMethod<bool>('e2e_boot')}';
      case 'e2eWidget':
        return '${await const MethodChannel('com.chuanyun.app/system').invokeMethod<bool>('e2e_widget_update')}';
      case 'wantConnected':
        await _c().read(Preferences.startedByUser.notifier).update(true);
        return 'ok';
      case 'crashLog':
        // 1.17.0: the local crash log (redacted), so the host can fail on framework assertions
        return MuseCrashRecorder.exportText(await _c().read(sharedPreferencesProvider.future));
      case 'health':
        return jsonEncode(await const MethodChannel('com.chuanyun.app/system').invokeMethod<Map<Object?, Object?>>('health_state'));
      case 'bgPort':
        return (await isPortOpen('127.0.0.1', CoreInterfaceMobile.portBack)) ? 'open' : 'closed';
      case 'routeRules':
        // 1.37.0：交给内核的分流规则（与连接时同一份，含 Gemini 专用分流），主机端核对 QUIC / IPv6 拦截与走代理
        return jsonEncode(_c().read(ConfigOptions.singboxConfigOptions).routeRule);
      case 'select':
        final g = _c().read(proxiesOverviewNotifierProvider).valueOrNull;
        if (g == null) return 'no-group';
        await _c().read(proxiesOverviewNotifierProvider.notifier).changeProxy(g.tag, arg);
        return 'ok';
      case 'pickApps':
        // pick a few installed apps for the per-app list (the 「共 N 个 App」 row)
        final mode = _c().read(Preferences.perAppProxyMode);
        final notifier = _c().read(AppListProvider(mode).notifier);
        for (final pkg in arg.split(',')) {
          await notifier.updatePkg(pkg);
        }
        final flags = await _c().read(AppListProvider(mode).future);
        return 'ok:${flags.length}';
      case 'subs':
        // 1.20.2: how many 订阅 sheets are open (0 / 1)
        var n = 0;
        void count(Element e) {
          if (e.widget is MuseSubsPanel) n++;
          e.visitChildElements(count);
        }

        WidgetsBinding.instance.rootElement?.visitChildElements(count);
        return 'open:$n';
      case 'sheet':
        unawaited(_c().read(bottomSheetsNotifierProvider.notifier).showAddProfile());
        return 'ok';
      case 'dialog':
        final ctx = _navigatorContext();
        if (ctx == null) return 'no-context';
        unawaited(
          showDialog<void>(
            context: ctx,
            builder: (context) => AlertDialog(
              title: const Text('对话框'),
              content: const Text('状态栏图标检查'),
              actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('好'))],
            ),
          ),
        );
        return 'ok';
    }
    return 'unknown:$cmd';
  } catch (e, st) {
    return 'error:$e\n$st';
  }
}

Future<void> main() async {
  enableFlutterDriverExtension(handler: _handler, enableTextEntryEmulation: false);
  final binding = WidgetsFlutterBinding.ensureInitialized();
  // 1.35.0：信号箭头在 e2e 里停在静态双色（截图确定、不留定时器；与模拟器关动画无关也成立）
  SignalArrow.enabled = false;
  // 1.35.2 #1：启动后的规则集自动检查不在 e2e 里跑（测试中途换规则会让内核重载）
  MuseRuleSetUpdater.autoCheck = false;
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(statusBarColor: Colors.transparent, systemNavigationBarColor: Colors.transparent),
  );
  await lazyBootstrap(binding, Environment.prod);
}
