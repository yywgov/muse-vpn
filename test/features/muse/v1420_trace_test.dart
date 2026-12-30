// 穿云 1.42.0 - 单个网址走线追踪（logic/route_trace.dart、settings/route_trace_page.dart）。
// Part of 穿云 (GPLv3).

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/logic/category_exit.dart';
import 'package:hiddify/features/muse/logic/route_trace.dart';
import 'package:hiddify/features/muse/logic/rules_tools.dart';
import 'package:hiddify/hiddifycore/generated/v2/config/route_rule.pb.dart';

List<Rule> _rules() => [
  Rule(name: 'mine', enabled: true, outbound: Outbound.direct, domainSuffixes: ['example.cn'], listOrder: 0),
  Rule(name: 'ads', enabled: true, outbound: Outbound.block, domainSuffixes: ['ads.test'], listOrder: 1),
];

List<String> _v(List<MuseTraceStep> s) => [for (final x in s) '${x.label}=${x.value}'];

void main() {
  test('取域名：带协议、路径、端口都行；空或乱输返回 null', () {
    expect(museTraceHost(' https://ChatGPT.com/c/123?x=1 '), 'chatgpt.com');
    expect(museTraceHost('www.google.com:443'), 'www.google.com');
    expect(museTraceHost('google.com/path'), 'google.com');
    expect(museTraceHost(''), isNull);
    expect(museTraceHost('不是网址'), isNull);
  });

  group('路线', () {
    List<MuseTraceStep> trace(String host, {List<MuseNodeRule> user = const [], Map<MuseTrafficCategory, MuseCategoryChoice> cat = const {}, String node = '🇯🇵 日本 01', bool directMode = false}) =>
        museTraceRoute(host: host, userNodeRules: user, categories: cat, rules: _rules(), currentNode: node, nameOf: (t) => {'us2': '🇺🇸 美国 02', 'hk1': '🇭🇰 香港 01'}[t], directMode: directMode);

    test('用户指定节点最先', () {
      expect(_v(trace('api.openai.com', user: [const MuseNodeRule(node: 'hk1', domains: ['openai.com'])], cat: {MuseTrafficCategory.ai: const MuseCategoryChoice(region: 'US', node: 'us2')})),
          ['命中规则=指定节点（你手动设的）', '策略=指定节点', '出口=🇭🇰 香港 01']);
    });
    test('其次按类别选出口；国内直连', () {
      final cat = {MuseTrafficCategory.ai: const MuseCategoryChoice(region: 'US', node: 'us2'), MuseTrafficCategory.cn: const MuseCategoryChoice(region: museCategoryDirect)};
      expect(_v(trace('gemini.google.com', cat: cat)), ['命中规则=按类别选出口：AI', '策略=固定节点', '出口=🇺🇸 美国 02']);
      expect(_v(trace('www.baidu.com', cat: cat)), ['命中规则=按类别选出口：国内', '策略=直连', '出口=直连']);
    });
    test('再按规则：直连 / 拦截 / 没命中走当前节点；未连接时说明', () {
      expect(_v(trace('a.example.cn')).last, '出口=本机网络');
      final blocked = trace('x.ads.test');
      expect(blocked[1].value, '拦截');
      expect(blocked[1].ok, isFalse);
      expect(_v(trace('github.com')), ['命中规则=没有规则命中，走节点', '策略=走节点', '出口=🇯🇵 日本 01']);
      expect(trace('github.com', node: '').last.value, contains('未连接'));
    });
  });

  group('测量（注入，不走网络）', () {
    test('成功给毫秒；失败给中文；被拦截不测首字节', () async {
      final ok = await museTraceProbe('a.com', proxyPort: 2334, dns: (_) async => 12, ttfb: (h, p) async => p == 2334 ? 210 : null);
      expect(_v(ok), ['DNS 解析=12 ms', '首字节=210 ms']);
      final bad = await museTraceProbe('a.com', dns: (_) async => null, ttfb: (_, _) async => null);
      expect(bad.every((s) => !s.ok), isTrue);
      expect(bad.first.value, '解析失败');
      var called = false;
      final blocked = await museTraceProbe('a.com', blocked: true, dns: (_) async => 5, ttfb: (_, _) async {
        called = true;
        return 1;
      });
      expect(called, isFalse);
      expect(blocked.last.value, contains('拦截'));
    });
  });

  test('只在点「追踪」时跑：页面里没有定时器 / 周期流；分流规则页「工具」里有入口；设置搜索能搜到', () {
    final page = File('lib/features/muse/settings/route_trace_page.dart').readAsStringSync();
    final logic = File('lib/features/muse/logic/route_trace.dart').readAsStringSync();
    for (final s in [page, logic]) {
      expect(s.contains('Timer.periodic'), isFalse);
      expect(s.contains('Stream.periodic'), isFalse);
    }
    expect(File('lib/features/muse/settings/routing_pages.dart').readAsStringSync().contains('MuseRouteTracePage()'), isTrue);
    expect(File('lib/features/muse/logic/settings_index.dart').readAsStringSync().contains("'走线追踪'"), isTrue);
  });
}
