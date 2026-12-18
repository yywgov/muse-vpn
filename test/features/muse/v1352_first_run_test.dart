// 穿云 1.35.2 第二批 #5：新用户三步可用——导入 → 测速并选最快 → 连接，三次点按内完成。
// Part of 穿云 (GPLv3).

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/home/first_fastest_dialog.dart';
import 'package:hiddify/features/muse/home/first_guide.dart';
import 'package:hiddify/features/muse/logic/first_fastest.dart';
import 'package:hiddify/features/profile/add/add_profile_modal.dart' show MuseAddAction;

final _config = jsonEncode({
  'outbounds': [
    {'type': 'selector', 'tag': '节点选择', 'outbounds': ['香港 01', '日本 02']},
    {'type': 'urltest', 'tag': 'lowest', 'outbounds': ['香港 01', '日本 02']},
    {'type': 'vless', 'tag': '香港 01', 'server': 'hk.example.com', 'server_port': 443},
    {'type': 'trojan', 'tag': '日本 02', 'server': 'jp.example.com', 'server_port': 8443},
    {'type': 'shadowsocks', 'tag': '美国 03', 'server': '203.0.113.9', 'server_port': 8388},
    {'type': 'hysteria2', 'tag': '新加坡 04', 'server': 'sg.example.com', 'server_port': 443},
    {'type': 'vmess', 'tag': '香港 01', 'server': 'dup.example.com', 'server_port': 443},
    {'type': 'vmess', 'tag': '坏的', 'server': '', 'server_port': 443},
    {'type': 'direct', 'tag': 'direct'},
  ],
  'endpoints': [
    {'type': 'wireguard', 'tag': 'wg', 'server': 'wg.example.com', 'server_port': 51820},
  ],
});

const _ms = {'hk.example.com': 120, 'jp.example.com': 45, '203.0.113.9': null};

void main() {
  group('纯函数', () {
    test('能提前测速的节点：跳过分组 / 直连 / 只走 UDP 的、缺地址的、重名的', () {
      final t = museProbeTargets(_config);
      expect(t.map((e) => e.tag), ['香港 01', '日本 02', '美国 03']);
      expect(t.first.host, 'hk.example.com');
      expect(t.first.port, 443);
      expect(museProbeTargets(''), isEmpty);
      expect(museProbeTargets('vless://abc'), isEmpty, reason: '读不懂的配置（兼容内核原样保存）就不提前测');
      expect(museProbeTargets(_config, max: 2), hasLength(2));
    });

    test('挑最快：最小毫秒，同样快取靠前的；都不通为 null', () {
      final t = museProbeTargets(_config);
      expect(museFastestPick(t, {'香港 01': 120, '日本 02': 45}), '日本 02');
      expect(museFastestPick(t, {'香港 01': 45, '日本 02': 45}), '香港 01');
      expect(museFastestPick(t, {}), isNull);
    });

    test('说明文字全中文', () {
      for (final s in [
        museFastestSummary(total: 0, ok: 0),
        museFastestSummary(total: 3, ok: 0),
        museFastestSummary(total: 3, ok: 2, best: '日本 02', bestMs: 45),
        museFastestProgress(1, 3),
      ]) {
        expect(RegExp('[A-Za-z]{3,}').hasMatch(s), isFalse, reason: s);
      }
      expect(museFastestSummary(total: 3, ok: 2, best: '日本 02', bestMs: 45), contains('日本 02'));
    });
  });

  test('museRunFastest：量完记住最快的；并发不超过上限；出错不抛', () async {
    var running = 0;
    var peak = 0;
    String? remembered;
    final deps = MuseFastestDeps(
      loadConfig: () async => _config,
      probe: (t) async {
        running++;
        peak = running > peak ? running : peak;
        await Future<void>.delayed(const Duration(milliseconds: 5));
        running--;
        return _ms[t.host];
      },
      remember: (tag) async => remembered = tag,
      connect: () async {},
      concurrency: 2,
    );
    final progress = <int>[];
    final r = await museRunFastest(deps, onProgress: (d, _) => progress.add(d));
    expect(r.best, '日本 02');
    expect(r.bestMs, 45);
    expect(r.total, 3);
    expect(r.ok, 2);
    expect(remembered, '日本 02');
    expect(peak, lessThanOrEqualTo(2));
    expect(progress.last, 3);
    final bad = await museRunFastest(
      MuseFastestDeps(loadConfig: () async => throw StateError('x'), probe: (_) async => 1, remember: (_) async {}, connect: () async {}),
    );
    expect(bad.total, 0);
    expect(bad.best, isNull);
  });

  testWidgets('导入 → 测速并选最快 → 连接：三次点按完成，连接前已选中最快节点', (t) async {
    var taps = 0;
    Future<void> tap(Finder f) async {
      taps++;
      await t.tap(f);
      await t.pumpAndSettle();
    }

    String? remembered;
    String? rememberedAtConnect;
    var connected = 0;
    final deps = MuseFastestDeps(
      loadConfig: () async => _config,
      probe: (p) async => _ms[p.host],
      remember: (tag) async => remembered = tag,
      connect: () async {
        rememberedAtConnect = remembered;
        connected++;
      },
    );
    late BuildContext home;
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) {
            home = c;
            return const Scaffold(body: SizedBox.expand());
          },
        ),
      ),
    );
    // 新安装第一次打开时引导自动弹出（不算用户点按）
    final picked = showModalBottomSheet<MuseAddAction>(context: home, builder: (_) => const MuseFirstGuideSheet(qr: false));
    await t.pumpAndSettle();
    // 第 1 下：粘贴订阅链接（导入）
    await tap(find.byKey(const ValueKey('guide_paste')));
    expect(await picked, MuseAddAction.paste);
    // 导入成功 → 首页监听到有了订阅，弹「订阅已添加」（与 museGuideAskConnect 同一个对话框）
    unawaited(museShowFastestDialog(home, deps: deps));
    await t.pumpAndSettle();
    expect(find.text('订阅已添加'), findsOneWidget);
    expect(find.byKey(const ValueKey('guide_fastest')), findsOneWidget);
    // 第 2 下：测速并选最快
    await t.runAsync(() async {
      await t.tap(find.byKey(const ValueKey('guide_fastest')));
      taps++;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('fastest_summary')), findsOneWidget);
    expect(find.textContaining('日本 02'), findsOneWidget);
    expect(remembered, '日本 02');
    // 第 3 下：连接
    await tap(find.byKey(const ValueKey('guide_connect_now')));
    expect(connected, 1);
    expect(rememberedAtConnect, '日本 02', reason: '连接时最快的节点已经选好');
    expect(find.text('订阅已添加'), findsNothing);
    expect(taps, 3);
  });

  testWidgets('稍后：不测速、不连接', (t) async {
    var connected = 0;
    var probed = 0;
    late BuildContext home;
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) => (home = c, const Scaffold()).$2)));
    unawaited(
      museShowFastestDialog(
        home,
        deps: MuseFastestDeps(
          loadConfig: () async => _config,
          probe: (_) async => ++probed,
          remember: (_) async {},
          connect: () async => connected++,
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('guide_connect_later')));
    await t.pumpAndSettle();
    expect(probed, 0);
    expect(connected, 0);
  });

  test('接线：引导 / 首页空状态导入后弹测速对话框；导入成功提示条给同一入口；进度条是确定进度', () {
    String read(String p) => File(p).readAsStringSync();
    expect(read('lib/features/muse/home/first_guide.dart'), contains('museShowFastestDialog(context)'));
    expect(read('lib/features/muse/home/muse_home_page.dart'), contains('museGuideAskConnect(context, ref)'));
    final empty = read('lib/features/muse/home/tile_extras.dart');
    expect(empty, contains('museEmptyStateAdd(ref, action)'));
    expect(empty, contains('museGuideAwaitConnectProvider.notifier).state = true'));
    expect(read('lib/features/profile/notifier/profile_notifier.dart'), contains('museFastestToastAction()'));
    final dialog = read('lib/features/muse/home/first_fastest_dialog.dart');
    expect(dialog, contains('LinearProgressIndicator(value:'));
    expect(dialog.contains('CircularProgressIndicator'), isFalse);
    expect(dialog.contains('Timer.periodic'), isFalse);
  });
}
