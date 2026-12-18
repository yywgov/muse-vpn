// 穿云 1.35.2：节点卡背面修复——地址、端口从保存的订阅配置读（内核节点信息不带这两项，原先永远「—」），
// 各导入方式（sing-box JSON / Xray JSON / YAML 订阅 / 节点链接 / 整段 Base64）与各协议都能读出；
// 流量没数据时「0 B」；背面也显示延迟、近 7 天、首字节；同时只翻开一张；长名字背面两行、读屏读全名。
// Part of 穿云 (GPLv3).

import 'dart:convert';

import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/logic/node_endpoint.dart';
import 'package:hiddify/features/muse/nodes/node_list.dart';
import 'package:hiddify/hiddifycore/generated/google/protobuf/timestamp.pb.dart';
import 'package:hiddify/hiddifycore/generated/v2/hcore/hcore.pb.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/library_source.dart';

const _e = MuseNodeEndpoint.new;

void main() {
  tearDown(() {
    MuseNodeCardFlip.openDetails.value = 0;
    MuseNodeCardFlip.openTag.value = null;
  });

  group('sing-box JSON：各协议', () {
    final raw = jsonEncode({
      'outbounds': [
        {'type': 'selector', 'tag': '选择', 'outbounds': ['a']},
        {'type': 'urltest', 'tag': '自动', 'outbounds': ['a']},
        {'type': 'direct', 'tag': 'direct'},
        {'type': 'vless', 'tag': '美国 · DediRock-01', 'server': 'us1.example.com', 'server_port': 443},
        {'type': 'vmess', 'tag': 'vmess 节点', 'server': '45.76.112.9', 'server_port': 8443},
        {'type': 'trojan', 'tag': 'trojan 节点', 'server': 'tj.example.net', 'server_port': '2053'},
        {'type': 'shadowsocks', 'tag': 'ss 节点', 'server': '1.2.3.4', 'server_port': 8388},
        {'type': 'hysteria2', 'tag': 'hy2 节点', 'server': 'hy.example.org', 'server_port': 443},
        {'type': 'hysteria2', 'tag': 'hy2 跳跃', 'server': 'hy.example.org', 'server_ports': ['20000:30000']},
        {'type': 'tuic', 'tag': 'tuic 节点', 'server': '2001:db8::1', 'server_port': 10443},
        {'type': 'anytls', 'tag': 'anytls 节点', 'server': 'at.example.com', 'server_port': 443},
        {'type': 'wireguard', 'tag': 'wg 旧写法', 'server': 'wg.example.com', 'server_port': 51820},
      ],
      'endpoints': [
        {'type': 'wireguard', 'tag': 'wg 节点', 'address': ['10.0.0.2/32'], 'peers': [{'address': '9.8.7.6', 'port': 51820}]},
      ],
    });
    final m = museNodeEndpoints(raw);

    test('每个协议的地址、端口', () {
      expect(m['美国 · DediRock-01'], _e('us1.example.com', '443'));
      expect(m['vmess 节点'], _e('45.76.112.9', '8443'));
      expect(m['trojan 节点'], _e('tj.example.net', '2053'));
      expect(m['ss 节点'], _e('1.2.3.4', '8388'));
      expect(m['hy2 节点'], _e('hy.example.org', '443'));
      expect(m['hy2 跳跃'], _e('hy.example.org', '20000-30000'));
      expect(m['tuic 节点'], _e('2001:db8::1', '10443'));
      expect(m['anytls 节点'], _e('at.example.com', '443'));
      expect(m['wg 节点'], _e('9.8.7.6', '51820'));
      expect(m['wg 旧写法'], _e('wg.example.com', '51820'));
    });

    test('分组、直连不算节点', () {
      expect(m.keys, isNot(contains('选择')));
      expect(m.keys, isNot(contains('自动')));
      expect(m.keys, isNot(contains('direct')));
    });

    test('内核给重名节点加的「 § 序号」也能对上', () {
      expect(museFindEndpoint(m, '美国 · DediRock-01 § 2'), _e('us1.example.com', '443'));
      expect(museFindEndpoint(m, '不存在'), isNull);
    });
  });

  test('Xray JSON（vnext / servers / WireGuard peers）', () {
    final raw = jsonEncode({
      'outbounds': [
        {'protocol': 'vless', 'tag': 'x-vless', 'settings': {'vnext': [{'address': 'xv.example.com', 'port': 443}]}},
        {'protocol': 'trojan', 'tag': 'x-trojan', 'settings': {'servers': [{'address': '5.6.7.8', 'port': 8443}]}},
        {'protocol': 'wireguard', 'tag': 'x-wg', 'settings': {'peers': [{'endpoint': 'xw.example.com:51820'}]}},
        {'protocol': 'freedom', 'tag': 'direct'},
      ],
    });
    final m = museNodeEndpoints(raw);
    expect(m['x-vless'], _e('xv.example.com', '443'));
    expect(m['x-trojan'], _e('5.6.7.8', '8443'));
    expect(m['x-wg'], _e('xw.example.com', '51820'));
    expect(m.containsKey('direct'), isFalse);
  });

  test('YAML 订阅', () {
    const raw = '''
proxies:
  - {name: "香港 01", type: vless, server: hk.example.com, port: 443, uuid: abc}
  - name: 日本 02
    type: ss
    server: 3.3.3.3
    port: 8388
    cipher: aes-128-gcm
  - {name: 跳跃, type: hysteria2, server: hy.example.org, ports: 20000-30000}
  - {name: 直连, type: direct}
proxy-groups:
  - {name: 选择, type: select, proxies: [香港 01]}
''';
    final m = museNodeEndpoints(raw);
    expect(m['香港 01'], _e('hk.example.com', '443'));
    expect(m['日本 02'], _e('3.3.3.3', '8388'));
    expect(m['跳跃'], _e('hy.example.org', '20000-30000'));
    expect(m.containsKey('直连'), isFalse);
  });

  group('节点链接', () {
    final vmess = 'vmess://${base64.encode(utf8.encode(jsonEncode({'v': '2', 'ps': 'vmess 链接', 'add': 'vm.example.com', 'port': '8080', 'id': 'x'})))}';
    final ssOld = 'ss://${base64.encode(utf8.encode('aes-256-gcm:pw@7.7.7.7:8388'))}#${Uri.encodeComponent('ss 旧写法')}';
    final ssNew = 'ss://${base64.encode(utf8.encode('aes-256-gcm:pw'))}@8.8.4.4:8389#${Uri.encodeComponent('ss 新写法')}';
    final links = [
      'vless://uuid@vl.example.com:443?security=reality&type=tcp#${Uri.encodeComponent('美国 · DediRock-02')}',
      vmess,
      'trojan://pw@tj.example.com:2083?sni=x#trojan',
      ssOld,
      ssNew,
      'hysteria2://pw@hy.example.org:443?mport=20000-30000#hy2',
      'hy2://pw@hy2.example.org:443,20000-30000/?sni=x#hy2b',
      'tuic://uuid:pw@[2001:db8::2]:10443?congestion_control=bbr#tuic',
      'wireguard://key@6.6.6.6:51820?address=10.0.0.2#wg',
    ];

    void check(Map<String, MuseNodeEndpoint> m) {
      expect(m['美国 · DediRock-02'], _e('vl.example.com', '443'));
      expect(m['vmess 链接'], _e('vm.example.com', '8080'));
      expect(m['trojan'], _e('tj.example.com', '2083'));
      expect(m['ss 旧写法'], _e('7.7.7.7', '8388'));
      expect(m['ss 新写法'], _e('8.8.4.4', '8389'));
      expect(m['hy2'], _e('hy.example.org', '443、20000-30000'));
      expect(m['hy2b'], _e('hy2.example.org', '443、20000-30000'));
      expect(m['tuic'], _e('2001:db8::2', '10443'));
      expect(m['wg'], _e('6.6.6.6', '51820'));
    }

    test('逐行链接', () => check(museNodeEndpoints(links.join('\n'))));
    test('整段 Base64 订阅', () => check(museNodeEndpoints(base64.encode(utf8.encode(links.join('\n'))))));
  });

  test('背面文字：读不到不再是「—」；流量没数据为「0 B」', () {
    String mask(String h) => '••••${h.substring(h.length - 3)}';
    expect(museEndpointHostText(null, mask), '未能读取');
    expect(museEndpointPortText(null), '未能读取');
    expect(museEndpointHostText(const MuseNodeEndpoint('us1.example.com', '443'), mask), '••••com');
    expect(museEndpointPortText(const MuseNodeEndpoint('a', '443')), '443');
    expect(museNodeTrafficText(0, 0), '0 B');
    expect(museNodeTrafficText(-1, 0), '0 B');
    expect(museNodeTrafficText(1024, 1024), '本次 2 KB');
    expect(museNodeTrafficText(3 * 1024 * 1024, 0), '本次 3.0 MB');
  });

  group('节点卡背面', () {
    const longName = '🇺🇸 美国 · DediRock-Los Angeles 高速线路 02 专线 IPLC';
    OutboundInfo node(String tag, {int delay = 197, int up = 0, int down = 0}) => OutboundInfo(
      tag: tag,
      tagDisplay: tag,
      type: 'vless',
      urlTestDelay: delay,
      urlTestTime: Timestamp.fromDateTime(DateTime.now()),
      upload: Int64(up),
      download: Int64(down),
    );

    Widget page({int down = 0}) => ProviderScope(
      overrides: [
        museNodeEndpointsProvider.overrideWith(
          (ref) => Future.value({
            longName: const MuseNodeEndpoint('us1.example.com', '443'),
            '🇯🇵 东京 02': const MuseNodeEndpoint('45.76.112.9', '20000-30000'),
          }),
        ),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              SizedBox(width: 200, child: MuseNodeCard(key: const ValueKey('a'), proxy: node(longName, down: down), since: null, selected: false, onTap: () {}, onLongPress: () {})),
              SizedBox(width: 200, child: MuseNodeCard(key: const ValueKey('b'), proxy: node('🇯🇵 东京 02', delay: 0), since: null, selected: false, onTap: () {}, onLongPress: () {})),
            ],
          ),
        ),
      ),
    );

    String kv(WidgetTester t, String key) {
      final row = find.byKey(ValueKey(key));
      expect(row, findsOneWidget, reason: key);
      final texts = t.widgetList<Text>(find.descendant(of: row, matching: find.byWidgetPredicate((w) => w is Text))).toList();
      return texts.last.data ?? '';
    }

    Future<void> open(WidgetTester t, String tag) async {
      await t.tap(find.byKey(ValueKey('node_card_info_$tag')));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      await t.pump();
    }

    testWidgets('地址打码、端口、流量 0 B、延迟、近 7 天、首字节；没有一栏是「—」', (t) async {
      SharedPreferences.setMockInitialValues({});
      await t.pumpWidget(page());
      await t.pumpAndSettle();
      await open(t, longName);
      expect(kv(t, 'node_card_addr'), '••••.example.com');
      expect(kv(t, 'node_card_port'), '443');
      expect(kv(t, 'node_card_traffic'), '0 B');
      expect(kv(t, 'node_card_delay_text'), contains('197'));
      expect(kv(t, 'node_card_history'), '暂无');
      expect(kv(t, 'node_card_ttfb'), '未测');
      for (final k in ['node_card_addr', 'node_card_port', 'node_card_transport', 'node_card_traffic', 'node_card_delay_text', 'node_card_history', 'node_card_ttfb']) {
        expect(kv(t, k), isNot('—'), reason: k);
      }
      // 长名字：背面两行；读屏读全名
      final title = t.widget<Text>(find.descendant(of: find.byKey(const ValueKey('node_card_back')), matching: find.byKey(const ValueKey('node_card_name'))));
      expect(title.maxLines, 2);
      expect(find.bySemanticsLabel(RegExp('DediRock-Los Angeles 高速线路 02 专线 IPLC')), findsWidgets);
      expect(t.takeException(), isNull);
    });

    testWidgets('有流量时显示本次用量', (t) async {
      SharedPreferences.setMockInitialValues({});
      await t.pumpWidget(page(down: 5 * 1024 * 1024));
      await t.pumpAndSettle();
      await open(t, longName);
      expect(kv(t, 'node_card_traffic'), '本次 5.0 MB');
      expect(kv(t, 'node_card_port'), '443');
    });

    testWidgets('同时只翻开一张：翻新卡时旧卡自动翻回', (t) async {
      SharedPreferences.setMockInitialValues({});
      await t.pumpWidget(page());
      await t.pumpAndSettle();
      MuseNodeCardState st(String k) => t.state<MuseNodeCardState>(find.byKey(ValueKey(k)));
      await open(t, longName);
      expect(st('a').face, MuseNodeFace.back);
      expect(st('b').face, MuseNodeFace.front);
      await open(t, '🇯🇵 东京 02');
      await t.pumpAndSettle();
      expect(st('b').face, MuseNodeFace.back);
      expect(st('a').face, MuseNodeFace.front, reason: '旧卡翻回');
      expect(MuseNodeCardFlip.openDetails.value, 1);
      expect(kv(t, 'node_card_port'), '20000-30000');
      expect(find.byKey(const ValueKey('node_card_back')), findsOneWidget);
      // 再点回去：都在正面
      await open(t, '🇯🇵 东京 02');
      await t.pumpAndSettle();
      expect(st('b').face, MuseNodeFace.front);
      expect(MuseNodeCardFlip.openDetails.value, 0);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump(const Duration(seconds: 2));
    });
  });

  test('源码守住：背面不再读内核的 host / port，单卡翻开接线在', () {
    final src = museLibrarySource('lib/features/muse/nodes/node_list.dart');
    expect(src, isNot(contains('museMaskHost(proxy.host)')));
    expect(src, isNot(contains("proxy.port > 0 ? '\${proxy.port}' : '—'")));
    expect(src, contains('museNodeEndpointsProvider'));
    expect(src, contains('museNodeTrafficText('));
    expect(src, contains('MuseNodeCardFlip.openTag'));
  });
}
