// 穿云 1.35.2 第 6 项 IPv6 泄露：每次连上后跑一次（等 3 秒让隧道就绪），结果放在「出口 IP 详情」。
// 读网卡（NetworkInterface.list）+ 直连查一次 IPv6（api6.ipify.org，只有 AAAA 记录）；分应用代理开着时只看网卡。
// 断开即清空；不计时、不轮询。判断在 logic/ipv6_leak.dart。
// Part of 穿云 (GPLv3).

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:hiddify/core/preferences/general_preferences.dart';
import 'package:hiddify/features/muse/home/home_data.dart' show museRunningProvider;
import 'package:hiddify/features/muse/logic/ipv6_leak.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hiddify/singbox/model/singbox_config_enum.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// 最近一次结果（null = 没连接 / 还没测）
final museIpv6LeakProvider = StateProvider<MuseIpv6LeakResult?>((ref) => null);

/// 连上后等这么久再测
const museIpv6LeakDelay = Duration(seconds: 3);

/// 测试可替换
Future<List<(String, String)>?> Function() museIpv6Interfaces = _interfaces;
Future<String?> Function() museIpv6Probe = _probe;

Future<List<(String, String)>?> _interfaces() async {
  try {
    final list = await NetworkInterface.list(includeLinkLocal: true);
    return [for (final i in list) for (final a in i.addresses) (i.name, a.address)];
  } catch (_) {
    return null;
  }
}

/// 直连（不经本地代理端口）查一次；隧道模式下本应用自己的流量也在隧道里
Future<String?> _probe() async {
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 5)
    ..findProxy = ((_) => 'DIRECT');
  try {
    final req = await client.getUrl(Uri.parse(museIpv6ProbeUrl)).timeout(const Duration(seconds: 6));
    final res = await req.close().timeout(const Duration(seconds: 6));
    if (res.statusCode != 200) {
      unawaited(res.drain<void>().catchError((_) {}));
      return null;
    }
    return (await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 6))).trim();
  } catch (_) {
    return null;
  } finally {
    client.close(force: true);
  }
}

/// 在 app.dart 里 listen；连上 → 跑一次，断开 → 清空。
final museIpv6LeakWatchProvider = Provider<void>((ref) {
  var session = 0;
  ref.listen<bool>(museRunningProvider, (prev, running) async {
    if (running && prev == true) return;
    session++;
    final mine = session;
    if (!running) {
      ref.read(museIpv6LeakProvider.notifier).state = null;
      return;
    }
    ref.read(museIpv6LeakProvider.notifier).state = const MuseIpv6LeakResult(MuseIpv6Leak.checking);
    await Future<void>.delayed(museIpv6LeakDelay);
    if (mine != session || !ref.read(museRunningProvider)) return;
    final r = await museRunIpv6LeakCheck(
      tunMode: ref.read(ConfigOptions.serviceMode) == ServiceMode.tun,
      perAppProxy: Platform.isAndroid && ref.read(Preferences.perAppProxyModeInUse) != null,
      interfaces: museIpv6Interfaces,
      probe: museIpv6Probe,
    );
    if (mine != session || !ref.read(museRunningProvider)) return;
    ref.read(museIpv6LeakProvider.notifier).state = r;
  }, fireImmediately: true);
});
