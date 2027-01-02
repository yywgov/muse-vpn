// 穿云 1.45.0 ⑦ - 局域网共享（logic/lan_share.dart、settings/lan_share_section.dart）。
// Part of 穿云 (GPLv3).

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/muse/data/muse_prefs.dart';
import 'package:hiddify/features/muse/logic/lan_share.dart';
import 'package:hiddify/features/muse/settings/lan_share_section.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_color.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('只列别的设备能连到的局域网 IPv4：去掉 TUN、VPN、虚拟机、公网和 IPv6；Wi‑Fi 在前', () {
    final ips = museLanShareAddresses(const [
      ('tun0', '172.19.0.1'),
      ('docker0', '172.17.0.1'),
      ('rmnet_data0', '10.34.5.6'),
      ('wlan0', '192.168.1.23'),
      ('wlan0', '192.168.1.23'),
      ('eth1', '8.8.8.8'),
      ('en0', 'fe80::1'),
      ('vEthernet (WSL)', '172.24.0.1'),
      ('以太网', '192.168.50.2'),
      ('utun3', '10.0.0.2'),
    ]);
    expect(ips, ['192.168.1.23', '192.168.50.2', '10.34.5.6']);
    expect(museLanShareEndpoint('192.168.1.23', 7890), '192.168.1.23:7890');
    expect(museLanShareAddresses(const []), isEmpty);
  });

  test('做不到的如实说明：没有密码、不能当网关、不共享 TUN；平台各有说明', () {
    final all = museLanShareLimits.join();
    expect(all.contains('没有密码'), isTrue);
    expect(all.contains('网关'), isTrue);
    expect(all.contains('TUN'), isTrue);
    expect(museLanSharePlatformNote(android: false, windows: true, macos: false)!.contains('防火墙'), isTrue);
    expect(museLanSharePlatformNote(android: true, windows: false, macos: false)!.contains('热点'), isTrue);
    expect(museLanSharePlatformNote(android: false, windows: false, macos: true), isNotNull);
  });

  test('默认关；内核只在打开时监听所有网卡（内核现有 allow-connection-from-lan，不改内核）', () {
    expect(File('lib/features/muse/data/muse_prefs.dart').readAsStringSync().contains('"muse_lan_share", false'), isTrue);
    expect(
      File('lib/features/settings/data/config_option_repository.dart').readAsStringSync().contains('allowConnectionFromLan: ref.watch(MusePrefs.lanShare),'),
      isTrue,
    );
    expect(File('lib/features/muse/settings/network_page.dart').readAsStringSync().contains('const MuseLanShareSection()'), isTrue);
    final section = File('lib/features/muse/settings/lan_share_section.dart').readAsStringSync();
    expect(section.contains('Timer'), isFalse);
    expect(section.contains('Stream.periodic'), isFalse);
    expect(File('lib/features/muse/logic/settings_index.dart').readAsStringSync().contains("MuseSettingEntry('局域网共享'"), isTrue);
  });

  Future<ProviderContainer> pump(WidgetTester t, {bool on = false, bool running = false}) async {
    SharedPreferences.setMockInitialValues({if (on) 'muse_lan_share': true});
    final sp = await SharedPreferences.getInstance();
    final c = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWith((ref) => sp),
        serviceRunningProvider.overrideWithValue(running),
        museLanNicsProvider.overrideWith((ref) async => const [('wlan0', '192.168.1.23'), ('tun0', '172.19.0.1')]),
      ],
    );
    addTearDown(c.dispose);
    await t.runAsync(() => c.read(sharedPreferencesProvider.future));
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: ThemeData(colorScheme: museSeededScheme(brightness: Brightness.light)),
          home: const Scaffold(body: SingleChildScrollView(child: MuseLanShareSection(android: false, windows: true, macos: false))),
        ),
      ),
    );
    await t.pumpAndSettle();
    return c;
  }

  testWidgets('关着：只有开关，不列地址', (t) async {
    final c = await pump(t);
    expect(find.text('局域网共享'), findsWidgets);
    expect(find.byKey(const ValueKey('lan_share_ip_192.168.1.23')), findsNothing);
    expect(find.byKey(const ValueKey('lan_share_limits')), findsNothing);
    await t.tap(find.byKey(const ValueKey('lan_share')));
    await t.pumpAndSettle();
    expect(c.read(MusePrefs.lanShare), isTrue);
    expect(find.byKey(const ValueKey('lan_share_ip_192.168.1.23')), findsOneWidget);
  });

  testWidgets('打开：列出本机 IP:端口、没连接时说明连接后生效、写明限制', (t) async {
    final c = await pump(t, on: true);
    final port = c.read(ConfigOptions.mixedPort);
    expect(find.text('192.168.1.23:$port'), findsOneWidget);
    expect(find.byKey(const ValueKey('lan_share_ip_172.19.0.1')), findsNothing);
    expect(find.text(museLanShareNotRunning), findsOneWidget);
    expect(find.textContaining('没有密码'), findsOneWidget);
    expect(find.textContaining('防火墙'), findsOneWidget);
  });

  testWidgets('已连接时不显示「连接后生效」', (t) async {
    await pump(t, on: true, running: true);
    expect(find.text(museLanShareNotRunning), findsNothing);
  });
}
