// 穿云 1.35.2 第 5 / 6 / 9 / 10 项与 Windows 电量分支：
//   5  时间不准提示条（偏差 > 90 秒，用已记录的 Date 头；去设置 / 知道了）
//   6  IPv6 泄露（连接后跑一次，结果在出口详情；分应用代理开着只看网卡；建议「优先 IPv4」）
//   9  VPN 权限被拒 / 被其他 VPN 占用（重新授权 / 打开 VPN 设置）
//   10 热切换后「正在进行的连接稍后才会换到新节点」+「立即断开旧连接」
//   Windows 电量：SYSTEM_POWER_STATUS 字段 → MusePowerState（模拟返回）
// Part of 穿云 (GPLv3).

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/features/connection/model/connection_failure.dart';
import 'package:hiddify/features/connection/model/connection_status.dart';
import 'package:hiddify/features/muse/data/muse_health.dart';
import 'package:hiddify/features/muse/data/power_state.dart';
import 'package:hiddify/features/muse/home/health_banner.dart';
import 'package:hiddify/features/muse/home/home_data.dart';
import 'package:hiddify/features/muse/logic/banner_hints.dart';
import 'package:hiddify/features/muse/logic/clock_skew.dart';
import 'package:hiddify/features/muse/logic/health_tools.dart';
import 'package:hiddify/features/muse/logic/ipv6_leak.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _src(String p) => File(p).readAsStringSync();

String _between(String s, String a, String b) {
  final i = s.indexOf(a);
  expect(i, greaterThanOrEqualTo(0), reason: a);
  final j = s.indexOf(b, i + a.length);
  return s.substring(i, j < 0 ? s.length : j);
}

class _Health extends MuseHealthNotifier {
  @override
  Future<MuseHealthState> build() async => MuseHealthState.none;
}

Future<void> _pump(WidgetTester t, ConnectionStatus s, {bool? otherVpn}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWith((ref) async => prefs),
        museHealthProvider.overrideWith(_Health.new),
        museConnectionProvider.overrideWithValue(AsyncData(s)),
        museOtherVpnProvider.overrideWith((ref) async => otherVpn),
      ],
      child: const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: MuseHealthBanner()))),
    ),
  );
  await t.pumpAndSettle();
}

const _date = 'Fri, 18 Dec 2026 05:00:00 GMT';

void main() {
  tearDown(museResetClockSkew);

  group('第 5 项 时间不准', () {
    test('偏差超过 90 秒、两次同向才算；文案', () {
      final server = HttpDate.parse(_date);
      museNoteServerDate(_date, now: server.add(const Duration(minutes: 5)));
      expect(museClockSkewNotifier.value, isNull, reason: '单次读数不提醒');
      museNoteServerDate(_date, now: server.add(const Duration(minutes: 5)));
      final skew = museClockSkewNotifier.value;
      expect(museShowClockSkew(skew, dismissed: false), isTrue);
      expect(museShowClockSkew(skew, dismissed: true), isFalse);
      expect(museShowClockSkew(const Duration(seconds: 60), dismissed: false), isFalse);
      expect(museShowClockSkew(null, dismissed: false), isFalse);
      expect(museClockSkewTitle(), '手机时间不准，可能导致连不上');
      expect(museClockSkewTitle(desktop: true), '电脑时间不准，可能导致连不上');
      expect(museClockSkewBody(skew!), contains('快了约 5 分钟'));
      expect(museClockSkewBody(skew), contains('自动设置时间'));
    });

    testWidgets('首页提示条：去设置 / 知道了，知道了之后本次不再显示', (t) async {
      await _pump(t, const ConnectionStatus.connected());
      expect(find.byKey(const ValueKey('home_clock_skew')), findsNothing);
      final server = HttpDate.parse(_date);
      museNoteServerDate(_date, now: server.subtract(const Duration(minutes: 3)));
      museNoteServerDate(_date, now: server.subtract(const Duration(minutes: 3)));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('home_clock_skew')), findsOneWidget);
      expect(find.textContaining('时间不准，可能导致连不上'), findsOneWidget); // 手机上「手机」、电脑上「电脑」
      expect(find.text('去设置'), findsOneWidget);
      await t.tap(find.text('知道了'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('home_clock_skew')), findsNothing);
    });

    test('去设置接到系统日期设置；Date 头来自已有请求，不额外发请求', () {
      final b = _src('lib/features/muse/home/health_banner.dart');
      expect(b, contains('ChuanyunPlatform.openDateSettings()'));
      expect(b, contains("'ms-settings:dateandtime'"));
      expect(b, contains('useValueListenable(museClockSkewNotifier)'));
      expect(_src('lib/features/muse/logic/clock_skew.dart'), isNot(contains('HttpClient')));
    });
  });

  group('第 9 项 VPN 权限', () {
    test('判断：别的 VPN 在跑优先算占用；没失败不提示', () {
      expect(museVpnBlockOf(failed: false, permissionFailure: true, otherVpn: true), isNull);
      expect(museVpnBlockOf(failed: true, permissionFailure: true), MuseVpnBlock.denied);
      expect(museVpnBlockOf(failed: true, permissionFailure: true, otherVpn: true), MuseVpnBlock.occupied);
      expect(museVpnBlockOf(failed: true, permissionFailure: false, otherVpn: true), MuseVpnBlock.occupied);
      expect(museVpnBlockOf(failed: true, permissionFailure: false, otherVpn: false), isNull);
      expect(museVpnBlockOf(failed: true, permissionFailure: false), isNull);
    });

    testWidgets('权限被拒：中文说明 + 重新授权 / 打开 VPN 设置，不再叠一张「连接没有成功」', (t) async {
      await _pump(t, const ConnectionStatus.disconnected(ConnectionFailure.missingVpnPermission()));
      expect(find.byKey(const ValueKey('home_vpn_denied')), findsOneWidget);
      expect(find.text('VPN 权限没有授予'), findsOneWidget);
      expect(find.text('重新授权'), findsOneWidget);
      expect(find.text('打开 VPN 设置'), findsOneWidget);
      expect(find.byKey(const ValueKey('home_connect_failed')), findsNothing);
    });

    testWidgets('被其他 VPN 占用', (t) async {
      await _pump(t, const ConnectionStatus.disconnected(ConnectionFailure.unexpected('x')), otherVpn: true);
      expect(find.byKey(const ValueKey('home_vpn_occupied')), findsOneWidget);
      expect(find.text('VPN 被其他应用占用'), findsOneWidget);
      expect(find.text('重新授权'), findsOneWidget);
      expect(find.text('打开 VPN 设置'), findsOneWidget);
    });

    testWidgets('别的失败照旧给「诊断」', (t) async {
      await _pump(t, const ConnectionStatus.disconnected(ConnectionFailure.unexpected('x')), otherVpn: false);
      expect(find.byKey(const ValueKey('home_vpn_occupied')), findsNothing);
      expect(find.byKey(const ValueKey('home_vpn_denied')), findsNothing);
      expect(find.byKey(const ValueKey('home_connect_failed')), findsOneWidget);
    });

    test('按钮接线：重新连接触发系统授权、打开系统 VPN 设置；只在失败时问一次', () {
      final b = _src('lib/features/muse/home/health_banner.dart');
      expect(b, contains('(museVpnReauthorize, () => ref.read(connectionNotifierProvider.notifier).toggleConnection())'));
      expect(b, contains('ChuanyunPlatform.openVpnSettings()'));
      expect(b, contains("'ms-settings:network-vpn'"));
      final p = _between(b, 'final museOtherVpnProvider', '});');
      expect(p, contains('connectionFailure == null'));
      expect(p, isNot(contains('Timer')));
    });
  });

  group('第 6 项 IPv6 泄露', () {
    const lan = ('wlan0', '2408:8207:1:2::abcd');
    const tunV4 = ('tun0', '172.19.0.1');
    const tunV6 = ('tun0', 'fdfe:dcba:9876::1');

    test('判断', () {
      expect(museIpv6LeakVerdict(interfaces: [lan, tunV4], tunMode: false), MuseIpv6Leak.notApplicable);
      expect(museIpv6LeakVerdict(interfaces: [tunV4, ('wlan0', '192.168.1.2')], tunMode: true), MuseIpv6Leak.noIpv6);
      expect(museIpv6LeakVerdict(interfaces: [lan, tunV4], tunMode: true), MuseIpv6Leak.leak);
      expect(museIpv6LeakVerdict(interfaces: [lan, tunV4, tunV6], tunMode: true), MuseIpv6Leak.safe);
      // 隧道有 IPv6，但直连探测查到的是本机网段 → 泄露
      expect(museIpv6LeakVerdict(interfaces: [lan, tunV6], tunMode: true, probeIp: '2408:8207:1:2::9'), MuseIpv6Leak.leak);
      expect(museIpv6LeakVerdict(interfaces: [lan, tunV6], tunMode: true, probeIp: '2a0a:1:2:3::5'), MuseIpv6Leak.safe);
      // 链路本地、ULA 不算公网
      expect(museIsGlobalIpv6('fe80::1'), isFalse);
      expect(museIsGlobalIpv6('fd00::1'), isFalse);
      expect(museIsGlobalIpv6('2001:db8::1'), isTrue);
      expect(museIpv6LeakVerdict(interfaces: [('Wintun 穿云', '2001:db8::1'), ('以太网', '2001:db9::2')], tunMode: true), MuseIpv6Leak.safe);
    });

    test('有泄露时建议在 设置 › 网络 把 IPv6 调成「优先 IPv4」', () {
      expect(MuseIpv6Leak.leak.hint, contains('设置 › 网络'));
      expect(MuseIpv6Leak.leak.hint, contains('「优先 IPv4」'));
      expect(MuseIpv6Leak.leak.bad, isTrue);
    });

    test('检测流程：系统代理不查；分应用代理开着只看网卡、不探测；读不到网卡 = 无法判断', () async {
      var probes = 0;
      var reads = 0;
      Future<List<(String, String)>?> ifs() async {
        reads++;
        return [lan, tunV6];
      }

      Future<String?> probe() async {
        probes++;
        return '2408:8207:1:2::77';
      }

      final a = await museRunIpv6LeakCheck(tunMode: false, perAppProxy: false, interfaces: ifs, probe: probe);
      expect(a.verdict, MuseIpv6Leak.notApplicable);
      expect((reads, probes), (0, 0));

      final b = await museRunIpv6LeakCheck(tunMode: true, perAppProxy: true, interfaces: ifs, probe: probe);
      expect(b.verdict, MuseIpv6Leak.safe);
      expect(b.probed, isFalse);
      expect(b.detail, contains('只看了网卡信息'));
      expect(probes, 0);

      final c = await museRunIpv6LeakCheck(tunMode: true, perAppProxy: false, interfaces: ifs, probe: probe);
      expect(c.verdict, MuseIpv6Leak.leak);
      expect(c.probed, isTrue);
      expect(probes, 1);

      // 探测返回的不是 IPv6（或出错）就当没探测到
      final d = await museRunIpv6LeakCheck(tunMode: true, perAppProxy: false, interfaces: ifs, probe: () async => '1.2.3.4');
      expect(d.verdict, MuseIpv6Leak.safe);
      final e = await museRunIpv6LeakCheck(tunMode: true, perAppProxy: false, interfaces: ifs, probe: () async => throw const SocketException('x'));
      expect(e.verdict, MuseIpv6Leak.safe);

      final f = await museRunIpv6LeakCheck(tunMode: true, perAppProxy: false, interfaces: () async => null, probe: probe);
      expect(f.verdict, MuseIpv6Leak.unknown);
    });

    test('接线：连上后跑一次、断开清空、不轮询；结果在出口详情', () {
      final w = _src('lib/features/muse/data/ipv6_leak_check.dart');
      expect(w, contains('ref.listen<bool>(museRunningProvider'));
      expect(w, contains('museRunIpv6LeakCheck('));
      expect(w, contains('Preferences.perAppProxyModeInUse'));
      expect(w, contains('ServiceMode.tun'));
      for (final bad in ['Timer.periodic', 'Stream.periodic', 'while (']) {
        expect(w, isNot(contains(bad)), reason: bad);
      }
      expect(_src('lib/features/app/widget/app.dart'), contains('ref.listen(museIpv6LeakWatchProvider'));
      final sheet = _src('lib/features/muse/home/exit_detail_sheet.dart');
      expect(sheet, contains("ValueKey('exit_detail_ipv6')"));
      expect(sheet, contains('ref.watch(museIpv6LeakProvider)'));
    });
  });

  group('第 10 项 热切换', () {
    test('提示与判断', () {
      expect(museSwitchHintText, '正在进行的连接稍后才会换到新节点');
      expect(museSwitchHintAction, '立即断开旧连接');
      expect(museShowSwitchHint(running: true, closedOld: false), isTrue);
      expect(museShowSwitchHint(running: true, closedOld: true), isFalse, reason: '已经关掉旧连接就不用说');
      expect(museShowSwitchHint(running: false, closedOld: false), isFalse);
      expect(
        museFailoverToastWithHint('「香港 01」连续测速失败，已自动切换到「香港 02」'),
        '「香港 01」连续测速失败，已自动切换到「香港 02」。正在进行的连接稍后才会换到新节点',
      );
    });

    test('手动切换（museSelectNode）与失效切换都给提示，按钮断开全部连接；切换本身不等它', () {
      final api = _src('lib/features/muse/local_api/local_api_providers.dart');
      final after = _between(api, 'Future<bool> museCloseConnectionsAfterSwitch(', '\n}\n');
      expect(after, contains('museShowSwitchHint('));
      expect(after, contains('showInfoToast(museSwitchHintText, action: museCloseOldAction(read))'));
      final now = _between(api, 'Future<bool> museCloseAllConnectionsNow(', '\n}\n');
      expect(now, contains('api.closeAll()'));
      expect(_between(api, 'ToastAction museCloseOldAction(', '\n);\n'), contains('museCloseAllConnectionsNow(read)'));
      final sel = _between(_src('lib/features/muse/home/node_memory.dart'), 'Future<void> _select(', '\n}\n');
      expect(sel, contains('unawaited(museCloseConnectionsAfterSwitch(read))'));
      final fo = _src('lib/features/muse/home/node_failover.dart');
      expect(fo, contains('museFailoverToastWithHint('));
      expect(fo, contains('action: museCloseOldAction(ref.read)'));
    });
  });

  group('Windows 电量（模拟 GetSystemPowerStatus 返回）', () {
    test('笔记本用电池、低电量 → 省着用', () {
      final p = museWindowsPowerFrom(acLineStatus: 0, batteryFlag: 2, batteryLifePercent: 15, systemStatusFlag: 0);
      expect((p.level, p.charging, p.saver, p.low, p.testPool, p.autoExitCheck), (15, false, false, true, 2, false));
    });

    test('接着电源充电时电量低也不省', () {
      final p = museWindowsPowerFrom(acLineStatus: 1, batteryFlag: 8 | 2, batteryLifePercent: 10, systemStatusFlag: 0);
      expect((p.charging, p.low, p.testPool), (true, false, 4));
      // 电源状态不知道（255）但电池标记在充电
      final q = museWindowsPowerFrom(acLineStatus: 255, batteryFlag: 8, batteryLifePercent: 10, systemStatusFlag: 0);
      expect(q.charging, isTrue);
    });

    test('节电模式开着 → 省', () {
      final p = museWindowsPowerFrom(acLineStatus: 1, batteryFlag: 1, batteryLifePercent: 90, systemStatusFlag: 1);
      expect((p.saver, p.low), (true, true));
    });

    test('台式机没有电池（128）/ 不知道（255）→ 电量未知、不省', () {
      for (final flag in [128, 255]) {
        final p = museWindowsPowerFrom(acLineStatus: 1, batteryFlag: flag, batteryLifePercent: 255, systemStatusFlag: 0);
        expect((p.level, p.low, p.testPool), (null, false, 4), reason: '$flag');
      }
      final x = museWindowsPowerFrom(acLineStatus: 0, batteryFlag: 0, batteryLifePercent: 255, systemStatusFlag: 0);
      expect(x.level, isNull, reason: '百分比 255 = 不知道');
    });

    test('Windows 分支只在 Windows 上调 GetSystemPowerStatus，并经纯函数换算', () {
      final s = _src('lib/features/muse/data/power_state.dart');
      expect(s, contains('if (Platform.isWindows) return _windows();'));
      expect(_between(s, 'MusePowerState _windows()', '\n}\n'), contains('museWindowsPowerFrom('));
      expect(s, contains('calloc.free(p)'));
    });
  });
}
