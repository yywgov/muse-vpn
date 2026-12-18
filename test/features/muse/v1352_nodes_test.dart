// 穿云 1.35.2 第 3、4、7 项：节点质量历史、首字节时间、跳过证书校验的风险标注。
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/home/node_label.dart';
import 'package:hiddify/features/muse/home/node_quality.dart';
import 'package:hiddify/features/muse/logic/failover_tracker.dart';
import 'package:hiddify/features/muse/logic/node_history.dart';
import 'package:hiddify/features/muse/logic/node_order.dart';
import 'package:hiddify/features/muse/logic/node_tools.dart';
import 'package:hiddify/hiddifycore/generated/v2/hcore/hcore.pb.dart';

void main() {
  final now = DateTime(2026, 12, 18, 12);
  int ms(Duration ago) => now.subtract(ago).millisecondsSinceEpoch;

  group('近 7 天历史', () {
    test('记录、去重、统计成功率与中位数', () {
      final h = MuseNodeHistory();
      expect(h.record('a', at: ms(const Duration(hours: 3)), delay: 100, now: now), isTrue);
      expect(h.record('a', at: ms(const Duration(hours: 3)), delay: 100, now: now), isFalse, reason: '同一次结果只记一次');
      h.record('a', at: ms(const Duration(hours: 2)), delay: 300, now: now);
      h.record('a', at: ms(const Duration(hours: 1)), delay: 0, now: now);
      h.record('a', at: ms(const Duration(minutes: 1)), delay: 200, now: now);
      final s = h.stats('a', now)!;
      expect(s.samples, 4);
      expect(s.successes, 3);
      expect(s.median, 200);
      expect(s.rate, closeTo(0.75, 1e-9));
      expect(s.label, '近 7 天成功 75% · 中位 200 ms');
      expect(h.stats('nope', now), isNull);
    });

    test('只留 7 天、每节点有上限、节点数有上限；存取往返', () {
      final h = MuseNodeHistory();
      h.record('old', at: ms(const Duration(days: 8)), delay: 50, now: now);
      expect(h.byTag.containsKey('old'), isFalse);
      for (var i = 0; i < museHistoryPerNode + 10; i++) {
        h.record('b', at: ms(Duration(minutes: 200 - i)), delay: 100 + i, now: now);
      }
      expect(h.byTag['b']!.length, museHistoryPerNode);
      for (var i = 0; i < museHistoryMaxNodes + 5; i++) {
        h.record('n$i', at: ms(Duration(minutes: 1000 - i)), delay: 80, now: now);
      }
      expect(h.byTag.length, museHistoryMaxNodes);
      final back = MuseNodeHistory.parse(h.toRaw());
      expect(back.stats('b', now)!.samples, museHistoryPerNode);
      expect(MuseNodeHistory.parse('{oops').byTag, isEmpty);
      expect(MuseNodeHistory.parse(jsonEncode({'x': [[1, 2], 'bad']})).byTag['x']!.length, 1);
    });
  });

  group('质量与粘性', () {
    MuseNodeStats st(int n, int ok, int median) => MuseNodeStats(samples: n, successes: ok, median: median);

    test('历史好的节点比这一次偶然快的节点排前；不稳定的算不可靠', () {
      final steady = museNodeQuality(delay: 120, valid: true, stats: st(20, 20, 110));
      final lucky = museNodeQuality(delay: 90, valid: true, stats: st(20, 8, 400));
      expect(steady.score, lessThan(lucky.score));
      expect(lucky.unreliable, isTrue);
      expect(steady.unreliable, isFalse);
      // 样本太少不参与
      expect(museNodeQuality(delay: 90, valid: true, stats: st(2, 0, 0)).score, 90);
      // 首字节打不开：延迟再低也不可靠
      expect(museNodeQuality(delay: 40, valid: true, ttfb: MuseTtfb(ms: 0, at: now)).unreliable, isTrue);
    });

    test('粘性：要明显更快（低 30 % 且至少 50 ms）才换', () {
      const cur = MuseNodeQuality(score: 200);
      expect(museShouldSwitch(current: cur, candidate: const MuseNodeQuality(score: 170)), isFalse);
      expect(museShouldSwitch(current: cur, candidate: const MuseNodeQuality(score: 139)), isTrue);
      expect(museShouldSwitch(current: const MuseNodeQuality(score: 100), candidate: const MuseNodeQuality(score: 60)), isFalse, reason: '只快 40 ms');
      expect(museShouldSwitch(current: const MuseNodeQuality(score: 100, unreliable: true), candidate: const MuseNodeQuality(score: 99)), isTrue);
      expect(museShouldSwitch(current: null, candidate: const MuseNodeQuality(score: 99)), isTrue);
      final q = {'a': const MuseNodeQuality(score: 200), 'b': const MuseNodeQuality(score: 180), 'c': const MuseNodeQuality(score: 100)};
      expect(museStickyPick(['a', 'b'], current: 'a', quality: (t) => q[t]!), 'a');
      expect(museStickyPick(['a', 'b', 'c'], current: 'a', quality: (t) => q[t]!), 'c');
      expect(museStickyPick(['a', 'b'], quality: (t) => q[t]!), 'b');
    });

    test('排序按有效延迟，不可靠的排在可用之后、未测之前', () {
      final items = [('g', true, 0), ('fastFlaky', false, 50), ('steady', false, 120), ('untested', false, 0), ('dead', false, 70000)];
      final quality = {
        'fastFlaky': const MuseNodeQuality(score: 50, unreliable: true),
        'steady': const MuseNodeQuality(score: 120),
        'untested': const MuseNodeQuality(score: 65000),
        'dead': const MuseNodeQuality(score: 65000),
      };
      final sorted = museOrderNodes<(String, bool, int)>(
        items,
        sort: MuseNodeSort.delay,
        isGroup: (e) => e.$2,
        delay: (e) => e.$3,
        isValidDelay: (d) => d > 0 && d < 65000,
        region: (_) => null,
        quality: (e) => quality[e.$1]!,
      );
      expect(sorted.map((e) => e.$1), ['g', 'steady', 'fastFlaky', 'untested', 'dead']);
      // 不给 quality：行为不变
      expect(museSortNodes<(String, bool, int)>(items, isGroup: (e) => e.$2, delay: (e) => e.$3, isValidDelay: (d) => d > 0 && d < 65000).map((e) => e.$1), [
        'g',
        'fastFlaky',
        'steady',
        'untested',
        'dead',
      ]);
    });

    test('失效替补按质量挑，且粘着上次的替补（没被明显超过就不换）', () {
      const failed = MuseNodeSample(tag: 'x', delay: 65000, testedAt: 1, region: 'jp');
      final items = [
        failed,
        const MuseNodeSample(tag: 'j1', delay: 80, testedAt: 1, region: 'jp'),
        const MuseNodeSample(tag: 'j2', delay: 100, testedAt: 1, region: 'jp'),
      ];
      final q = {'j1': const MuseNodeQuality(score: 80, unreliable: true), 'j2': const MuseNodeQuality(score: 100)};
      expect(museFailoverTarget(failed: failed, items: items, autoTag: null, quality: (s) => q[s.tag]!), 'j2');
      final q2 = {'j1': const MuseNodeQuality(score: 90), 'j2': const MuseNodeQuality(score: 100)};
      expect(museFailoverTarget(failed: failed, items: items, autoTag: null, quality: (s) => q2[s.tag]!, prefer: 'j2'), 'j2');
      expect(museFailoverTarget(failed: failed, items: items, autoTag: null, quality: (s) => q2[s.tag]!), 'j1');
      // 不给 quality：行为不变
      expect(museFailoverTarget(failed: failed, items: items, autoTag: null), 'j1');
    });
  });

  group('首字节', () {
    test('测延迟最低的若干个；失败记为打不开；并发受限', () async {
      final group = OutboundGroup(
        tag: 'select',
        items: [
          OutboundInfo(tag: 'auto', isGroup: true),
          OutboundInfo(tag: 'a', urlTestDelay: 300),
          OutboundInfo(tag: 'b', urlTestDelay: 80),
          OutboundInfo(tag: 'c', urlTestDelay: 0),
          OutboundInfo(tag: 'd', urlTestDelay: 65535),
          OutboundInfo(tag: 'e', urlTestDelay: 150),
        ],
      );
      expect(museTtfbTargets(group, n: 2), ['b', 'e']);
      var running = 0, peak = 0;
      final got = await museRunTtfb(['a', 'b', 'e', 'z'], (tag) async {
        running++;
        peak = running > peak ? running : peak;
        await Future<void>.delayed(const Duration(milliseconds: 5));
        running--;
        return tag == 'b' ? null : 210;
      }, pool: 2, now: () => now);
      expect(peak, 2);
      expect(got['b']!.failed, isTrue);
      expect(got['b']!.label, '打不开');
      expect(got['a']!.label, '210 ms');
    });

    test('经本地接口的标准延迟接口测，地址是小文件；测速结束后自动跑', () {
      final api = File('lib/features/muse/local_api/local_api_client.dart').readAsStringSync();
      expect(api, contains("'/proxies/\${Uri.encodeComponent(tag)}/delay'"));
      expect(museTtfbUrl, isNot(contains('generate_204')));
      final q = File('lib/features/muse/home/node_quality.dart').readAsStringSync();
      expect(q, contains('if (prev != null && next == null) unawaited(museTtfbAfterTest(ref.read));'));
      expect(q.contains('Timer.periodic'), isFalse);
      final app = File('lib/features/app/widget/app.dart').readAsStringSync();
      expect(app, contains('ref.listen(museNodeHistoryRecorderProvider'));
      expect(app, contains('ref.listen(museTtfbTriggerProvider'));
    });
  });

  group('跳过证书校验', () {
    test('从配置里找出 tls.insecure 的节点；卡片小字标注、不拦使用', () {
      final raw = jsonEncode({
        'outbounds': [
          {'tag': 'safe', 'type': 'vless', 'tls': {'enabled': true}},
          {'tag': 'risky', 'type': 'trojan', 'tls': {'enabled': true, 'insecure': true}},
          {'tag': 'plain', 'type': 'shadowsocks'},
        ],
        'endpoints': [
          {'tag': 'hy', 'type': 'hysteria2', 'tls': {'insecure': true}},
        ],
      });
      expect(museInsecureTags(raw), {'risky', 'hy'});
      expect(museInsecureTags(''), isEmpty);
      expect(museInsecureTags('{bad'), isEmpty);
      final rows = File('lib/features/muse/nodes/node_rows.dart').readAsStringSync();
      expect(rows, contains("key: const ValueKey('node_card_insecure')"));
      expect(rows, contains('museInsecureNote'));
      expect(museInsecureNote, contains('风险'));
    });
  });
}
