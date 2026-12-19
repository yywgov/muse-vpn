// 穿云 1.37.0：诊断改准——出口网络与服务检查任一项有问题，结论都不写「正常」；Gemini 地区不支持时按可能性列原因、
// 给一键处理与账号地区提醒；诊断页、节点卡背面、首页服务状态接入。
// Part of 穿云 (GPLv3).

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/logic/diagnosis.dart';
import 'package:hiddify/features/muse/logic/exit_asn.dart';
import 'package:hiddify/features/muse/logic/gemini_diag.dart';
import 'package:hiddify/features/muse/logic/svc_avail.dart';

const _usHome = MuseAsnInfo(country: 'US', asn: 7922, org: 'Comcast', kind: MuseNetKind.residential, flagged: true);
const _usDc = MuseAsnInfo(country: 'US', asn: 16509, org: 'Amazon', kind: MuseNetKind.datacenter, flagged: true);

MuseAvailResult _g(MuseAvail a, {String? region}) => MuseAvailResult('gemini', a, reason: 'r', advice: 'd', region: region);

MuseExitFacts _good({Map<String, MuseAvailResult>? avail}) => MuseExitFacts(
  asn: _usHome,
  nodeRegion: 'US',
  googleRegion: 'US',
  v6Country: '',
  v6Leak: false,
  dnsLeak: false,
  geminiRuleOn: true,
  quicBlocked: true,
  avail: avail ?? {'gemini': _g(MuseAvail.ok, region: 'US')},
);

const _baseOk = [MuseDiagItem('网络', MuseDiagLevel.ok, '本机网络正常'), MuseDiagItem('外网', MuseDiagLevel.ok, '可以正常访问外网')];

String _conclusion(MuseExitFacts f) => museDiagConclusion([..._baseOk, ...museExitDiagItems(f)]);

void main() {
  group('全部正常才说正常', () {
    test('美国家宽、Google 判定美国、无 IPv6 / DNS 问题、Google 走代理、Gemini 可用 = 一切正常', () {
      expect(_conclusion(_good()), '一切正常');
    });

    final problems = <String, MuseExitFacts>{
      'IP 库地区与节点名不符': MuseExitFacts(asn: const MuseAsnInfo(country: 'HK', asn: 1, org: 'x'), nodeRegion: 'US', googleRegion: 'HK', v6Country: '', v6Leak: false, dnsLeak: false, quicBlocked: true),
      'Google 判定为不支持地区': const MuseExitFacts(asn: _usHome, nodeRegion: 'US', googleRegion: 'HK', v6Country: '', v6Leak: false, dnsLeak: false, quicBlocked: true),
      'Google 地区与 IP 库不一致': const MuseExitFacts(asn: _usHome, nodeRegion: 'US', googleRegion: 'JP', v6Country: '', v6Leak: false, dnsLeak: false, quicBlocked: true),
      'IPv6 绕过代理': const MuseExitFacts(asn: _usHome, googleRegion: 'US', v6Country: '', v6Leak: true, dnsLeak: false, quicBlocked: true),
      'IPv6 出口在另一个国家': const MuseExitFacts(asn: _usHome, googleRegion: 'US', v6Country: 'DE', v6Leak: false, dnsLeak: false, quicBlocked: true),
      'DNS 泄漏': const MuseExitFacts(asn: _usHome, googleRegion: 'US', v6Country: '', v6Leak: false, dnsLeak: true, dnsGeo: 'China - Telecom', quicBlocked: true),
      'Google 域名分到直连': const MuseExitFacts(asn: _usHome, googleRegion: 'US', v6Country: '', v6Leak: false, dnsLeak: false, quicBlocked: true, googleDirect: ['www.gstatic.com']),
      '分应用代理挡住 Google 应用': const MuseExitFacts(asn: _usHome, googleRegion: 'US', v6Country: '', v6Leak: false, dnsLeak: false, quicBlocked: true, bypassedGooglePkgs: ['com.google.android.gms']),
      'Gemini 地区不支持': MuseExitFacts(asn: _usDc, googleRegion: 'US', v6Country: '', v6Leak: false, dnsLeak: false, quicBlocked: false, avail: {'gemini': _g(MuseAvail.region)}),
      'ChatGPT 被拒': MuseExitFacts(asn: _usHome, googleRegion: 'US', v6Country: '', v6Leak: false, dnsLeak: false, quicBlocked: true, avail: {'chatgpt': const MuseAvailResult('chatgpt', MuseAvail.denied, reason: 'r', advice: 'd')}),
      'Netflix 连不上': MuseExitFacts(asn: _usHome, googleRegion: 'US', v6Country: '', v6Leak: false, dnsLeak: false, quicBlocked: true, avail: {'netflix': museAvailUnreachable('netflix', MuseFetchError.timeout)}),
    };
    for (final e in problems.entries) {
      test('${e.key} → 结论不写「正常」', () {
        final c = _conclusion(e.value);
        expect(c, isNot(contains('正常')), reason: c);
        expect(c, startsWith('发现问题'));
      });
    }

    test('每一行都有中文标题与说明；IPv6 与 DNS 的文字写清楚是哪种问题', () {
      final items = museExitDiagItems(problems['IPv6 出口在另一个国家']!);
      expect(items.firstWhere((i) => i.title == 'IPv6').text, contains('德国'));
      expect(museExitDiagItems(problems['DNS 泄漏']!).firstWhere((i) => i.title == 'DNS 泄漏').text, contains('China - Telecom'));
      expect(museExitDiagItems(problems['IP 库地区与节点名不符']!).first.text, contains('和节点名写的美国不符'));
      expect(museDiagGoogleRegion(problems['Google 地区与 IP 库不一致']!).text, 'Google 判定为日本，IP 库判定为美国，两边不一致');
    });

    test('没测到的项目是跳过，不冒充正常', () {
      final items = museExitDiagItems(const MuseExitFacts());
      expect(items.where((i) => i.level == MuseDiagLevel.skip).map((i) => i.title), containsAll(['出口网络', 'Google 地区', 'IPv6', 'DNS 泄漏']));
    });

    test('Gemini 可用时 QUIC 没屏蔽、机房 IP 不算问题（不误报）', () {
      final f = MuseExitFacts(asn: _usDc, googleRegion: 'US', v6Country: '', v6Leak: false, dnsLeak: false, quicBlocked: false, avail: {'gemini': _g(MuseAvail.ok, region: 'US')});
      expect(_conclusion(f), '一切正常');
    });
  });

  group('Gemini「地区不支持」的结论', () {
    test('按可能性从高到低：Google 定位到不支持地区 > Google 域名直连 > 分应用 > IPv6 > 机房 IP > QUIC > DNS，账号地区永远最后', () {
      const f = MuseExitFacts(
        asn: _usDc,
        nodeRegion: 'US',
        googleRegion: 'HK',
        v6Leak: true,
        dnsLeak: true,
        googleDirect: ['www.gstatic.com'],
        bypassedGooglePkgs: ['com.google.android.gms'],
        avail: {'gemini': MuseAvailResult('gemini', MuseAvail.region, reason: 'r', advice: 'd', region: 'HK')},
      );
      final a = museGeminiAdvice(f)!;
      expect(a.headline, 'Gemini 判定为「地区不支持」，最可能的原因：');
      expect(a.causes[0], contains('被 Google 定位到香港'));
      expect(a.causes[1], contains('www.gstatic.com'));
      expect(a.causes[2], contains('分应用代理'));
      expect(a.causes[3], contains('IPv6 走了直连'));
      expect(a.causes[4], contains('机房 IP'));
      expect(a.causes[5], contains('QUIC'));
      expect(a.causes[6], contains('DNS'));
      expect(a.causes.last, museGeminiAccountHint);
      expect(a.causes.last, contains('检测不到'));
      expect(a.fixes, [MuseGeminiFix.pinGoogle, MuseGeminiFix.blockQuic, MuseGeminiFix.ipv6Off, MuseGeminiFix.pickNode]);
      expect([for (final x in a.fixes) x.title], ['让 Google 全家走同一个节点', '屏蔽 QUIC', '关闭 IPv6', '自动选 Gemini 可用节点']);
      expect(a.steps.join(), allOf(contains('一键修复'), contains('家宽'), contains('强行停止 Gemini 和 Google'), contains('Google 账号')));
    });

    test('节点名写美国、IP 库说是香港：提示不符（Google 多半也这样判定）', () {
      final a = museGeminiAdvice(MuseExitFacts(asn: const MuseAsnInfo(country: 'HK', asn: 1, org: 'x'), nodeRegion: 'US', avail: {'gemini': _g(MuseAvail.region)}))!;
      expect(a.causes.first, contains('和节点名写的美国不符'));
    });

    test('Gemini 被拒：原因里有 IP 信誉；可用时没有结论', () {
      final a = museGeminiAdvice(MuseExitFacts(asn: _usHome, quicBlocked: true, avail: {'gemini': _g(MuseAvail.denied)}))!;
      expect(a.headline, contains('IP 被拒'));
      expect(a.causes.first, contains('信誉'));
      expect(museGeminiAdvice(_good()), isNull);
      expect(museGeminiAdvice(const MuseExitFacts()), isNull);
    });

    test('一键修复后的提示：先强行停止 Gemini 和 Google 再打开；还不行看 Google 账号归属地区', () {
      expect(museGeminiAfterFixHint, contains('强行停止 Gemini 和 Google'));
      expect(museGeminiAfterFixHint, contains('缓存地区判定'));
      expect(museGeminiAfterFixHint, contains('Google 账号的归属地区'));
    });
  });

  group('接入', () {
    test('诊断页：打开时跑「出口与服务」，结论合并它的各行，服务没测完前不说正常', () {
      final sheet = File('lib/features/muse/settings/diagnose_sheet.dart').readAsStringSync();
      expect(sheet, contains('MuseDiagnoseServicesBlock(onItems:'));
      expect(sheet, contains('museDiagConclusion([..._items, ..._extra])'));
      expect(sheet, contains('connected && _extra.isEmpty ? museDiagServicesPending'));
      final block = File('lib/features/muse/settings/diagnose_services.dart').readAsStringSync();
      expect(block, contains('museRunDnsLeakTest('));
      expect(block, contains('museProbeExitNetwork('));
      expect(block, contains('museGeminiDirectHosts('));
      expect(block, contains("key: const ValueKey('diagnose_gemini_fix')"));
    });

    test('节点卡背面：常用服务结果按节点、Gemini 标签、只有在用节点能检测', () {
      final rows = File('lib/features/muse/nodes/node_rows.dart').readAsStringSync();
      expect(rows, contains('MuseNodeAvailSection(tag: proxy.tag, inUse: widget.inUse'));
      final card = File('lib/features/muse/nodes/node_avail.dart').readAsStringSync();
      expect(card, contains('state.cache.of(tag)'));
      expect(card, contains('museGeminiLabel('));
      expect(card, contains('inUse && connected'));
    });

    test('不后台轮询：新文件里没有周期计时器', () {
      for (final p in [
        'lib/features/muse/logic/svc_avail.dart',
        'lib/features/muse/logic/exit_asn.dart',
        'lib/features/muse/logic/gemini_route.dart',
        'lib/features/muse/logic/gemini_diag.dart',
        'lib/features/muse/logic/gemini_pick.dart',
        'lib/features/muse/logic/ad_test.dart',
        'lib/features/muse/data/gemini_service.dart',
        'lib/features/muse/settings/diagnose_services.dart',
        'lib/features/muse/settings/ad_test_sheet.dart',
        'lib/features/muse/nodes/node_avail.dart',
      ]) {
        final s = File(p).readAsStringSync();
        expect(s, isNot(contains('Timer.periodic')), reason: p);
        expect(s, isNot(contains('Stream.periodic')), reason: p);
        expect(s, isNot(contains('repeat(')), reason: p);
        expect(s.split('\n').length, lessThanOrEqualTo(1000), reason: p);
      }
    });
  });
}
