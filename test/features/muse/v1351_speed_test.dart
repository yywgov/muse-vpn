// 穿云 1.35.1 需求 18（速度与稳定）：冷启动并行初始化、连接轮询间隔、节点热切换不重启隧道、多选测速限并发、
// 断网后有限次退避重连（事件触发、不轮询）、内核看门狗有限次退避重启、空闲不新增常驻定时器。
// 用户说不需要前后对比数据：这里只用断言守住行为。
// Part of 穿云 (GPLv3).

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/muse/desktop/wifi_mode.dart';
import 'package:hiddify/features/muse/home/net_recover.dart';
import 'package:hiddify/features/muse/logic/failover_tracker.dart';
import 'package:hiddify/features/muse/logic/speed_tools.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/library_source.dart';

String _src(String p) => museLibrarySource(p); // 1.35.2 #8：大文件拆成 part，按整库读

/// [from] 到 [to] 之间的源码
String _between(String s, String from, String to) {
  final i = s.indexOf(from);
  expect(i, greaterThanOrEqualTo(0), reason: from);
  final j = s.indexOf(to, i + from.length);
  expect(j, greaterThan(i), reason: to);
  return s.substring(i, j);
}

void main() {
  group('冷启动', () {
    test('互不依赖的步骤同时开始；单步出错不影响其他、不抛出', () async {
      final started = <int>[];
      final gate = Completer<void>();
      final done = <int>[];
      final f = museBootParallel([
        for (var i = 0; i < 3; i++)
          () async {
            started.add(i);
            await gate.future;
            if (i == 1) throw StateError('x');
            done.add(i);
          },
      ]);
      await Future<void>.delayed(Duration.zero);
      expect(started, [0, 1, 2], reason: '三步都已开始，没有一个在等另一个');
      gate.complete();
      await expectLater(f, completes);
      expect(done, [0, 2]);
    });

    test('启动流程：内置规则集 / 订阅库 / 界面文字并行，内核初始化在它们之后', () {
      final boot = _src('lib/bootstrap.dart');
      final par = _between(boot, 'await museBootParallel([', ']);');
      for (final step in ['"bundled rule-sets"', '"profile repository"', '"translations"']) {
        expect(par, contains(step));
        expect(step.allMatches(boot).length, 1, reason: '$step 只做一次');
      }
      expect(boot.indexOf('"hiddify-core"'), greaterThan(boot.indexOf('await museBootParallel([')));
      expect(boot.indexOf('"active profile"'), greaterThan(boot.indexOf('await museBootParallel([')));
    });
  });

  group('连接耗时', () {
    test('轮询间隔 25 → 50 → 100 ms 封顶', () {
      expect([for (var i = 0; i < 6; i++) museConnectPollDelay(i).inMilliseconds], [25, 50, 100, 100, 100, 100]);
    });

    test('等端口打开：总等待不少于原来的 2 秒（只是前几次更快）', () {
      final src = _src('lib/hiddifycore/core_interface/core_interface_mobile.dart');
      final m = RegExp(r'int maxTry = (\d+)').firstMatch(src)!;
      final total = [for (var i = 0; i < int.parse(m[1]!); i++) museConnectPollDelay(i).inMilliseconds].reduce((a, b) => a + b);
      expect(total, greaterThanOrEqualTo(2000));
      expect('museConnectPollDelay('.allMatches(src).length, 2, reason: '等内核状态、等端口两处都用');
      expect(src, isNot(contains('Future.delayed(const Duration(milliseconds: 100))')));
    });
  });

  group('节点热切换', () {
    test('切换节点只让内核的选择器换一个出口，不重启隧道、不重连', () {
      final sel = _between(_src('lib/features/muse/home/node_memory.dart'), 'Future<void> _select(', '\n}\n');
      expect(sel, contains('changeProxy(groupTag, tag)'));
      final change = _between(_src('lib/features/proxy/overview/proxies_overview_notifier.dart'), 'Future<void> changeProxy(', '\n  }\n');
      expect(change, contains('selectProxy(groupTag, outboundTag)'));
      for (final s in [sel, change]) {
        for (final bad in ['reconnect', 'restart', 'disconnect', 'toggleConnection', 'stop(']) {
          expect(s, isNot(contains(bad)), reason: bad);
        }
      }
      // 关旧连接、刷 DNS 不挡切换（不 await）
      expect(sel, contains('unawaited(museCloseConnectionsAfterSwitch(read))'));
      expect(sel, contains('unawaited(museFlushDnsAfterSwitch(read))'));
    });
  });

  group('测速并发', () {
    test('同时最多 4 个、全部测到、单个失败不影响其他', () async {
      var running = 0;
      var peak = 0;
      final seen = <int>[];
      final ok = await musePool(List.generate(11, (i) => i), (i) async {
        running++;
        peak = running > peak ? running : peak;
        await Future<void>.delayed(Duration(milliseconds: 5 + i % 3));
        running--;
        seen.add(i);
        if (i == 5) throw StateError('timeout');
      });
      expect(peak, museTestPoolSize);
      expect(seen..sort(), List.generate(11, (i) => i));
      expect(ok, 10);
      expect(await musePool(<int>[], (_) async {}), 0);
    });

    test('多选测速用 musePool（不再一个接一个），批量测速仍交给内核自己的有限工人', () {
      final src = _between(_src('lib/features/muse/nodes/node_actions.dart'), 'Future<void> museTestNodes(', '\n}\n');
      expect(src, contains('musePool('));
      expect(src, isNot(contains('for (final t in tags')));
    });
  });

  group('断网自动恢复（有限次退避，不轮询）', () {
    test('计划：5 / 15 / 45 秒，用完就停；网络变化或能上网时从头算', () {
      final p = MuseNetRecovery();
      expect([p.onUnreachable(), p.onUnreachable(), p.onUnreachable(), p.onUnreachable()], [const Duration(seconds: 5), const Duration(seconds: 15), const Duration(seconds: 45), null]);
      p.reset();
      expect(p.onUnreachable(), const Duration(seconds: 5));
    });

    Future<(ProviderContainer, StreamController<Object?>, List<String>)> setUp({required bool reachable, bool running = true, bool byUser = true}) async {
      SharedPreferences.setMockInitialValues({'started_by_user': byUser});
      final sp = await SharedPreferences.getInstance();
      final events = StreamController<Object?>.broadcast();
      final log = <String>[];
      final c = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWith((ref) => sp),
          serviceRunningProvider.overrideWithValue(running),
          museWifiEventsProvider.overrideWithValue(events.stream),
          museNetRecoverEnabledProvider.overrideWithValue(true),
          museNetRecoveryPlanProvider.overrideWithValue(MuseNetRecovery(settle: const Duration(milliseconds: 10), retryDelays: const [Duration(milliseconds: 10), Duration(milliseconds: 10)])),
          museNetRecoverActionsProvider.overrideWithValue(
            MuseNetRecoverActions(
              reachable: () async {
                log.add('check');
                return reachable;
              },
              reconnect: () async => log.add('reconnect'),
            ),
          ),
        ],
      );
      await c.read(sharedPreferencesProvider.future);
      c.listen(museNetRecoverProvider, (_, _) {});
      addTearDown(() {
        c.dispose();
        events.close();
      });
      return (c, events, log);
    }

    test('没有网络变化：什么都不做（不轮询）', () async {
      final (_, _, log) = await setUp(reachable: false);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(log, isEmpty);
    });

    test('网络变化后能上网：只查一次', () async {
      final (_, events, log) = await setUp(reachable: true);
      events.add('wifi_on');
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(log, ['check']);
    });

    test('网络变化后不通：重连，有限次后停', () async {
      final (_, events, log) = await setUp(reachable: false);
      events.add('wifi_off');
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(log, ['check', 'reconnect', 'check', 'reconnect', 'check']);
    });

    test('用户自己断开 / 未连接：不管', () async {
      for (final (running, byUser) in [(false, true), (true, false)]) {
        final (_, events, log) = await setUp(reachable: false, running: running, byUser: byUser);
        events.add('wifi_on');
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(log, isEmpty);
      }
    });

    test('接在 App 上（Android）', () {
      expect(_src('lib/features/app/widget/app.dart'), contains('ref.listen(museNetRecoverProvider'));
      final src = _src('lib/features/muse/home/net_recover.dart');
      expect(src, isNot(contains('Timer.periodic')));
      expect(src, isNot(contains('Stream.periodic')));
    });
  });

  group('内核看门狗：有限次退避重启', () {
    test('第一次与以前一样连续 3 次失败就重启；之后要 6、12 次；最多 3 次；恢复正常一阵后从头算', () {
      final w = MuseWatchdogCounter();
      int failsUntilRestart() {
        for (var i = 1; i <= 100; i++) {
          if (w.record(ok: false)) return i;
        }
        return -1;
      }

      expect(failsUntilRestart(), 3);
      expect(failsUntilRestart(), 6);
      expect(failsUntilRestart(), 12);
      expect(failsUntilRestart(), -1, reason: '3 次后不再重启');
      for (var i = 0; i < 4; i++) {
        w.record(ok: true);
      }
      expect(w.restarts, 0);
      expect(failsUntilRestart(), 3);
    });
  });

  group('空闲占用不回退', () {
    test('常驻定时器（Timer.periodic / Stream.periodic）只在已有的这些文件里，1.35.1 不新增', () {
      const allowed = {
        'lib/features/app_based_routing/overview/app_based_routing_notifier.dart',
        'lib/features/auto_start/notifier/auto_start_notifier.dart',
        'lib/features/muse/data/speed_test.dart',
        'lib/features/muse/data/traffic_recorder.dart',
        'lib/features/muse/desktop/connection_keeper.dart',
        'lib/features/muse/desktop/on_demand.dart',
        'lib/features/muse/home/core_watchdog.dart',
        'lib/features/muse/home/exit_card.dart',
        'lib/features/muse/home/hero_card.dart', // 1.35.2 #8：连接时长计时随连接卡拆到 hero_card.dart（原 muse_home_page.dart）
        'lib/features/muse/home/net_watch.dart',
        'lib/features/muse/widget/signal_arrow.dart',
      };
      final found = Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .where((f) {
            final s = f.readAsStringSync();
            return s.contains('Timer.periodic') || s.contains('Stream.periodic');
          })
          .map((f) => f.path.replaceAll('\\', '/'))
          .toSet();
      expect(found.difference(allowed), isEmpty);
    });
  });
}
