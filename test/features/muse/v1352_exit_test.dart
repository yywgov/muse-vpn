// 穿云 1.35.2 第 1 项：出口 IP 检测稳定（多源赛跑、等端口、退避、保留上次结果、端口不通不直连、切节点取消）。
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/data/power_state.dart';
import 'package:hiddify/features/muse/home/exit_card.dart';
import 'package:hiddify/features/muse/logic/exit_check.dart';
import 'package:hiddify/features/muse/logic/exit_race.dart';
import 'package:hiddify/features/muse/logic/rules_tools.dart';
import 'package:hiddify/hiddifycore/generated/v2/config/route_rule.pb.dart';

typedef _Route = Future<(int, String)?> Function();

class _Session implements MuseExitSession {
  _Session(this.net);

  final _FakeNet net;
  bool closed = false;

  @override
  Future<(int, String)?> get(String url, {bool readBody = true}) async {
    net.urls.add(url);
    if (closed) return null;
    final r = net.routes.entries.where((e) => url.startsWith(e.key)).firstOrNull;
    if (r == null) return null;
    return r.value();
  }

  @override
  void close() {
    if (!closed) net.closed++;
    closed = true;
  }
}

class _FakeNet implements MuseExitNet {
  /// 第几次探测起端口可连（0 = 一开始就通；-1 = 一直不通）
  int openFrom = 0;
  int probes = 0;
  int opened = 0;
  int closed = 0;
  final urls = <String>[];
  final routes = <String, _Route>{};
  final sessions = <_Session>[];

  @override
  Future<bool> portOpen(int port) async {
    final n = probes++;
    return openFrom >= 0 && n >= openFrom;
  }

  @override
  MuseExitSession open(int port) {
    opened++;
    final s = _Session(this);
    sessions.add(s);
    return s;
  }
}

void main() {
  late _FakeNet net;
  late List<Duration> slept;
  Future<void> sleep(Duration d) async => slept.add(d);
  MuseExitNotifier make() => MuseExitNotifier(() => 7890, network: () async => '', net: net, sleep: sleep, nodeOf: () => 'n1');

  void services() {
    net.routes['https://www.google.com'] = () async => (204, '');
    net.routes['https://api.openai.com'] = () async => (200, '{}');
    net.routes['https://www.netflix.com'] = () async => (200, '');
  }

  setUp(() {
    net = _FakeNet();
    slept = [];
  });

  group('解析', () {
    test('纯文本 IP、trace、地区 JSON', () {
      expect(museParsePlainIp(' 1.2.3.4\n')?.ip, '1.2.3.4');
      expect(museParsePlainIp('2001:db8::1')?.ip, '2001:db8::1');
      expect(museParsePlainIp('<html>blocked</html>'), isNull);
      expect(museParsePlainIp(''), isNull);
      expect(museParseExitSource(MuseExitSourceKind.trace, 200, 'ip=9.9.9.9\nloc=SG\n')?.country, 'SG');
      expect(museParseExitSource(MuseExitSourceKind.trace, 403, 'ip=9.9.9.9\nloc=SG\n'), isNull);
      expect(museParseExitSource(MuseExitSourceKind.plain, 200, 'not an ip'), isNull);
      expect(museParseCountryJson('{"ip":"1.2.3.4","country":"jp"}'), 'JP');
      expect(museParseCountryJson('{"success":true,"country_code":"US"}'), 'US');
      expect(museParseCountryJson('{"success":false}'), '');
      expect(museParseCountryJson('oops'), '');
    });

    test('五个来源：Cloudflare 主站与 1.1.1.1 的 trace，加 3 个纯文本服务', () {
      expect(museExitSources.where((s) => s.kind == MuseExitSourceKind.trace).map((s) => s.url), [
        'https://www.cloudflare.com/cdn-cgi/trace',
        'https://1.1.1.1/cdn-cgi/trace',
      ]);
      expect(museExitSources.where((s) => s.kind == MuseExitSourceKind.plain).length, 3);
    });
  });

  group('赛跑', () {
    test('先返回有效 IP 的胜出；纯文本胜出时补查地区', () async {
      final slow = Completer<(int, String)?>();
      final info = await museRaceExitIp((url) {
        if (url.contains('cloudflare.com')) return slow.future; // 主源卡住
        if (url.contains('1.1.1.1')) return Future.value(null); // 失败
        if (url.contains('ipify')) return Future.value((200, '5.6.7.8'));
        if (url.contains('country.is')) return Future.value((200, '{"country":"DE"}'));
        return Future.value((500, ''));
      });
      expect(info?.ip, '5.6.7.8');
      expect(info?.country, 'DE');
    });

    test('全部超时 = null（不无限等）', () async {
      final info = await museRaceExitIp((_) => Completer<(int, String)?>().future, timeout: const Duration(milliseconds: 50));
      expect(info, isNull);
    });

    test('无效应答（劫持页、非 2xx）不算', () async {
      final info = await museRaceExitIp((url) async => url.contains('icanhazip') ? (200, '1.1.1.1') : (200, '<html>portal</html>'));
      expect(info?.ip, '1.1.1.1');
    });
  });

  group('检测流程', () {
    test('主源失败：其他来源顶上，结果写入并缓存', () async {
      services();
      net.routes['https://www.cloudflare.com'] = () async => null;
      net.routes['https://1.1.1.1'] = () async => (200, 'ip=8.8.4.4\nloc=US\n');
      var store = '';
      final n = MuseExitNotifier(() => 7890, network: () async => '', net: net, sleep: sleep, loadCache: () => store, saveCache: (r) => store = r);
      await n.check();
      expect(n.state?.info?.ip, '8.8.4.4');
      expect(n.state?.info?.country, 'US');
      expect(n.state?.infoFailed, isFalse);
      expect(n.state?.stale, isFalse);
      expect(n.state?.google, MuseServiceState.ok);
      expect(store, contains('8.8.4.4'));
      expect(n.debugIpAttempts, 1);
      expect(slept, isEmpty);
      n.dispose();
    });

    test('全部超时：1、3、6 秒退避最多再试 3 次，然后停；上次结果保留并标未更新', () async {
      services();
      net.routes['https://www.cloudflare.com'] = () async => (200, 'ip=1.2.3.4\nloc=JP\n');
      final n = make();
      await n.check();
      expect(n.state?.info?.ip, '1.2.3.4');
      net.routes.remove('https://www.cloudflare.com'); // 之后谁都不回
      n.debugIpAttempts = 0;
      slept.clear();
      await n.check();
      expect(n.debugIpAttempts, 4);
      expect(slept.where((d) => d >= const Duration(seconds: 1)).toList(), const [Duration(seconds: 1), Duration(seconds: 3), Duration(seconds: 6)]);
      expect(n.state?.info?.ip, '1.2.3.4', reason: '不清空');
      expect(n.state?.stale, isTrue);
      expect(n.state?.infoFailed, isTrue);
      expect(n.state?.refreshing, isFalse);
      n.dispose();
    });

    test('内核晚就绪：等端口可连再测（有限次探测）', () async {
      services();
      net.openFrom = 3;
      net.routes['https://api.ipify.org'] = () async => (200, '4.4.4.4');
      net.routes['https://api.country.is'] = () async => (200, '{"country":"HK"}');
      final n = make();
      await n.check();
      expect(net.probes, 4);
      expect(n.state?.info?.ip, '4.4.4.4');
      expect(n.state?.info?.country, 'HK');
      expect(n.state?.offline, isFalse);
      n.dispose();
    });

    test('端口关闭：不直连、不发任何请求，显示未连接', () async {
      services();
      net.openFrom = -1;
      net.routes['https://www.cloudflare.com'] = () async => (200, 'ip=1.2.3.4\nloc=JP\n');
      final n = make();
      await n.check();
      expect(net.probes, museExitPortWaits.length);
      expect(net.opened, 0);
      expect(net.urls, isEmpty);
      expect(n.state?.offline, isTrue);
      expect(n.state?.info, isNull);
      expect(n.state?.busy, isFalse);
      n.dispose();
    });

    test('IP 先测，服务探测在 IP 之后、另开连接', () async {
      services();
      net.routes['https://www.cloudflare.com'] = () async => (200, 'ip=1.2.3.4\nloc=JP\n');
      final n = make();
      await n.check();
      final firstService = net.urls.indexWhere((u) => u.contains('google') || u.contains('openai') || u.contains('netflix'));
      final lastIp = net.urls.lastIndexWhere((u) => museExitSources.any((s) => s.url == u));
      expect(firstService, greaterThan(lastIp));
      expect(net.opened, 2);
      expect(net.closed, 2);
      n.dispose();
    });

    test('切节点中途取消：连接关掉、结果丢弃', () async {
      services();
      final gate = Completer<(int, String)?>();
      net.routes['https://www.cloudflare.com'] = () => gate.future;
      final n = make();
      final f = n.check();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(n.state?.refreshing, isTrue);
      n.cancelRunning();
      expect(net.sessions.first.closed, isTrue);
      gate.complete((200, 'ip=6.6.6.6\nloc=FR\n'));
      await f;
      expect(n.state?.info, isNull);
      expect(n.state?.refreshing, isFalse);
      expect(net.urls.any((u) => u.contains('google')), isFalse, reason: '取消后不再做服务探测');
      n.dispose();
    });
  });

  group('规则模式下检测走代理', () {
    test('检测地址的规则在局域网 / 屏蔽之后、其他规则之前，走节点；1.1.1.1 只管 TCP 443', () {
      final rules = museApplyExitCheckRule([
        Rule(name: museLanRuleName, outbound: Outbound.direct),
        Rule(name: museBlockedHostsRuleName, outbound: Outbound.block),
        Rule(name: 'user', outbound: Outbound.direct, domainSuffixes: ['cloudflare.com']),
      ]);
      expect(rules.map((r) => r.name), [museLanRuleName, museBlockedHostsRuleName, museExitCheckRuleName, '$museExitCheckRuleName:ip', 'user']);
      expect(rules[2].outbound, Outbound.proxy);
      expect(rules[2].domains, containsAll(['www.cloudflare.com', 'api.ipify.org', 'api.country.is']));
      expect(rules[3].ipCidrs, ['1.1.1.1/32']);
      expect(rules[3].portRanges, ['443']);
      expect(rules[3].network, Network.tcp);
      expect([for (final r in rules) r.listOrder], [0, 1, 2, 3, 4]);
      // 重复套用不会叠两份
      expect(museApplyExitCheckRule(rules).where((r) => r.name.startsWith(museExitCheckRuleName)).length, 2);
    });

    test('配置里接上了这一步；检测连接只经本地代理端口', () {
      final repo = File('lib/features/settings/data/config_option_repository.dart').readAsStringSync();
      expect(repo, contains('museApplyExitCheckRule(museApplyBlockedHosts('));
      final card = File('lib/features/muse/home/exit_card.dart').readAsStringSync();
      expect(card, contains("findProxy = ((_) => 'PROXY 127.0.0.1:\$port')"));
      expect(card.contains('viaProxy'), isFalse, reason: '端口不通时不再直连');
      expect(card.contains('clearInfo: true'), isFalse, reason: '失败不再清空上次结果');
    });
  });

  group('低电量 / 省电', () {
    test('电量 < 20 % 或省电模式：测速并发 2，出口检测不自动做；充电时不算', () {
      expect(const MusePowerState(level: 19).low, isTrue);
      expect(const MusePowerState(level: 20).low, isFalse);
      expect(const MusePowerState(level: 10, charging: true).low, isFalse);
      expect(const MusePowerState(level: 80, saver: true).low, isTrue);
      expect(MusePowerState.unknown.low, isFalse);
      expect(const MusePowerState(level: 5).testPool, 2);
      expect(const MusePowerState(level: 90).testPool, 4);
      expect(const MusePowerState(saver: true).autoExitCheck, isFalse);
    });
  });
}
