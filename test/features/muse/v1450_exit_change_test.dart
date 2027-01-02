// 穿云 1.45.0 ④ - 出口 IP 变化提示（logic/exit_change.dart，接线在 home/exit_card.dart）。
// Part of 穿云 (GPLv3).

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/home/exit_card.dart';
import 'package:hiddify/features/muse/logic/exit_change.dart';
import 'package:hiddify/features/muse/logic/exit_check.dart';

void main() {
  final t0 = DateTime(2027, 1, 2, 12);

  test('没有事件：不比对、不记；第一次只记下不提示', () {
    final g = MuseExitChangeGate();
    expect(g.take(ip: '1.1.1.1', last: '2.2.2.2', now: t0), (message: null, remember: null));
    g.arm(MuseExitChangeTrigger.connect, t0);
    expect(g.take(ip: '1.1.1.1', last: '', now: t0), (message: null, remember: '1.1.1.1'));
    expect(g.armed, isNull);
  });

  test('变了提示一次（含触发原因与地区）；没变不提示；一次事件只提示一次', () {
    final g = MuseExitChangeGate()..arm(MuseExitChangeTrigger.node, t0);
    final r = g.take(ip: '5.6.7.8', last: '1.2.3.4', now: t0.add(const Duration(seconds: 5)), country: '日本');
    expect(r.message, '切换节点后出口 IP 变了：1.2.3.4 → 5.6.7.8（日本）');
    expect(r.remember, '5.6.7.8');
    expect(g.take(ip: '9.9.9.9', last: '5.6.7.8', now: t0), (message: null, remember: null));
    g.arm(MuseExitChangeTrigger.connect, t0);
    expect(g.take(ip: '5.6.7.8', last: '5.6.7.8', now: t0), (message: null, remember: null));
  });

  test('超过窗口不提示；关掉提示时仍记下新 IP', () {
    final g = MuseExitChangeGate()..arm(MuseExitChangeTrigger.connect, t0);
    expect(g.take(ip: '5.6.7.8', last: '1.2.3.4', now: t0.add(museExitChangeWindow + const Duration(seconds: 1))).message, isNull);
    g.arm(MuseExitChangeTrigger.connect, t0);
    expect(g.take(ip: '5.6.7.8', last: '1.2.3.4', now: t0, enabled: false), (message: null, remember: '5.6.7.8'));
  });

  test('切换场景引起的重连仍算「切换场景后」', () {
    final g = MuseExitChangeGate()..arm(MuseExitChangeTrigger.scene, t0);
    g.arm(MuseExitChangeTrigger.connect, t0.add(const Duration(seconds: 2)));
    expect(g.armed, MuseExitChangeTrigger.scene);
    expect(g.take(ip: 'b', last: 'a', now: t0.add(const Duration(seconds: 4))).message, '切换场景后出口 IP 变了：a → b');
    // 很久以后的连接就是「连接后」
    g.arm(MuseExitChangeTrigger.scene, t0);
    g.arm(MuseExitChangeTrigger.connect, t0.add(const Duration(minutes: 5)));
    expect(g.armed, MuseExitChangeTrigger.connect);
  });

  test('出口检测查到新 IP 时回调 onInfo（新查到的才算，失败不算）', () async {
    final got = <String>[];
    final n = MuseExitNotifier(
      () => 1,
      network: () async => '',
      onInfo: (i) => got.add(i.ip),
      fetch: (start, set) async => start.copyWith(info: const MuseExitInfo(ip: '8.8.4.4', country: 'US')),
    );
    await n.check();
    expect(got, ['8.8.4.4']);
    final n2 = MuseExitNotifier(() => 1, network: () async => '', onInfo: (i) => got.add(i.ip), fetch: (start, set) async => start.copyWith(infoFailed: true));
    await n2.check();
    expect(got, ['8.8.4.4']);
    n.dispose();
    n2.dispose();
  });

  test('只在三件事上比对：连接、切换节点、切换场景；没有新增定时器或轮询', () {
    final logic = File('lib/features/muse/logic/exit_change.dart').readAsStringSync();
    for (final w in ['Timer', 'Stream.periodic', 'Future.delayed']) {
      expect(logic.contains(w), isFalse, reason: w);
    }
    final card = File('lib/features/muse/home/exit_card.dart').readAsStringSync();
    expect(card.contains('arm(MuseExitChangeTrigger.connect'), isTrue);
    expect(card.contains('arm(MuseExitChangeTrigger.node'), isTrue);
    expect(RegExp('Timer\\.periodic').allMatches(card).length, 1, reason: '只有原来那一个（出口结果过期才重查）');
    expect(File('lib/features/muse/settings/scenes_page.dart').readAsStringSync().contains('museExitChangeArmScene(ref.read)'), isTrue);
    final prefs = File('lib/features/muse/data/muse_prefs.dart').readAsStringSync();
    expect(prefs.contains('"muse_exit_change_hint", true'), isTrue);
    expect(File('lib/features/muse/settings/privacy_settings_page.dart').readAsStringSync().contains("title: '出口 IP 变化时提示'"), isTrue);
  });
}
