// 穿云 1.37.0：Gemini 专用分流、分应用代理名单、自动选 Gemini 可用节点、规则命中判断。
// Part of 穿云 (GPLv3).

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/app_based_routing/model/per_app_proxy_mode.dart';
import 'package:hiddify/features/muse/logic/exit_asn.dart';
import 'package:hiddify/features/muse/logic/exit_race.dart';
import 'package:hiddify/features/muse/logic/gemini_pick.dart';
import 'package:hiddify/features/muse/logic/gemini_route.dart';
import 'package:hiddify/features/muse/logic/node_prefs.dart';
import 'package:hiddify/features/muse/logic/rules_tools.dart';
import 'package:hiddify/features/muse/logic/svc_avail.dart';
import 'package:hiddify/hiddifycore/generated/v2/config/route_rule.pb.dart';

List<Rule> _base() => [
  Rule(name: museLanRuleName, enabled: true, outbound: Outbound.direct, ipCidrs: ['192.168.0.0/16']),
  Rule(name: museBlockedHostsRuleName, enabled: true, outbound: Outbound.block, domainSuffixes: ['bad.example']),
  Rule(name: 'user:google-direct', enabled: true, outbound: Outbound.direct, domainSuffixes: ['gstatic.com', 'googleapis.com']),
  Rule(name: 'builtin:cn', enabled: true, outbound: Outbound.direct, ruleSets: ['geosite-cn']),
];

void main() {
  group('Gemini 专用分流规则', () {
    test('排在局域网 / 屏蔽域名 / 出口检测之后、用户规则之前：QUIC 拦截 → IPv6 网段拦截 → Google 全家走代理', () {
      final out = museApplyGeminiRule(museApplyExitCheckRule(_base()), on: true);
      final names = [for (final r in out) r.name];
      final q = names.indexOf(museGeminiQuicRuleName), v6 = names.indexOf(museGeminiIpv6RuleName), p = names.indexOf(museGeminiRuleName);
      expect(names.first, museLanRuleName);
      expect(q, greaterThan(names.indexOf(museBlockedHostsRuleName)));
      expect(q, greaterThan(names.lastIndexOf('$museExitCheckRuleName:ip')));
      expect(v6, q + 1);
      expect(p, greaterThan(v6));
      expect(p, lessThan(names.indexOf('user:google-direct')));
      for (var k = 0; k < out.length; k++) {
        expect(out[k].listOrder, k);
      }
      final quic = out[q];
      expect(quic.outbound, Outbound.block);
      expect(quic.network, Network.udp);
      expect(quic.portRanges, ['443']);
      expect(quic.domainSuffixes, containsAll(['google.com', 'googleapis.com', 'gstatic.com', 'googleusercontent.com', 'gvt1.com', 'ggpht.com']));
      expect(out[v6].outbound, Outbound.block);
      expect(out[v6].ipCidrs, containsAll(['2001:4860::/32', '2404:6800::/32', '2607:f8b0::/32', '2a00:1450::/32']));
      expect(out[v6].ipCidrs.every((c) => c.contains(':')), isTrue, reason: '只拦 IPv6');
      expect(out[p].outbound, Outbound.proxy);
      expect(out[p].network, Network.all);
    });

    test('关掉时去掉全部 Gemini 规则，规则表原样', () {
      final on = museApplyGeminiRule(_base(), on: true);
      final off = museApplyGeminiRule(on, on: false);
      expect(off.any((r) => r.name.startsWith(museGeminiRuleName)), isFalse);
      expect([for (final r in off) r.name], [for (final r in _base()) r.name]);
      expect(museApplyGeminiRule(_base(), on: false).length, _base().length);
    });

    test('再套一次不会重复', () {
      final twice = museApplyGeminiRule(museApplyGeminiRule(_base(), on: true), on: true);
      expect(twice.where((r) => r.name == museGeminiRuleName).length, 1);
    });

    test('安卓上带上 Gemini、Google、Play 服务、Play 商店四个包（走代理）；其他平台不带包名规则', () {
      final a = museApplyGeminiRule(_base(), on: true, android: true);
      final apps = a.firstWhere((r) => r.name == '$museGeminiRuleName:apps');
      expect(apps.outbound, Outbound.proxy);
      expect(apps.packageNames, [
        'com.google.android.apps.bard',
        'com.google.android.googlequicksearchbox',
        'com.google.android.gms',
        'com.android.vending',
      ]);
      expect(museApplyGeminiRule(_base(), on: true).any((r) => r.packageNames.isNotEmpty), isFalse);
    });

    test('用户要求的域名都被覆盖：gemini / bard / aistudio / generativelanguage / alkalimakersuite-pa / *.googleapis / *.gstatic / accounts / www', () {
      for (final h in [
        'gemini.google.com',
        'bard.google.com',
        'aistudio.google.com',
        'generativelanguage.googleapis.com',
        'alkalimakersuite-pa.clients6.google.com',
        'play.googleapis.com',
        'www.gstatic.com',
        'fonts.gstatic.com',
        'accounts.google.com',
        'www.google.com',
        'lh3.googleusercontent.com',
        'r1---sn-x.gvt1.com',
        'yt3.ggpht.com',
      ]) {
        expect(museIsGeminiHost(h), isTrue, reason: h);
        expect(museRuleFor(museApplyGeminiRule(_base(), on: true), h)?.outbound, Outbound.proxy, reason: h);
      }
      for (final h in ['example.com', 'notgoogle.com', 'google.com.evil.net']) {
        expect(museIsGeminiHost(h), isFalse, reason: h);
      }
    });

    test('去广告要拦的 Google 广告域名在代理规则前面单独拦（去广告不受影响）', () {
      final out = museApplyGeminiRule(_base(), on: true, adDomains: museGentleAdDomains);
      final ads = out.firstWhere((r) => r.name == museGeminiAdsRuleName);
      expect(ads.outbound, Outbound.block);
      expect(ads.domainSuffixes, contains('adservice.google.com'));
      expect(out.indexOf(ads), lessThan(out.indexWhere((r) => r.name == museGeminiRuleName)));
      expect(museRuleFor(out, 'adservice.google.com')?.outbound, Outbound.block);
      expect(museRuleFor(museApplyGeminiRule(_base(), on: true), 'adservice.google.com')?.outbound, Outbound.proxy);
    });
  });

  group('规则命中判断（诊断：Google 域名有没有被分到直连）', () {
    test('关掉 Gemini 专用分流时，用户规则把 gstatic / googleapis 分到直连会被找出来；打开后一个都没有', () {
      final direct = museGeminiDirectHosts(_base());
      expect(direct, containsAll(['generativelanguage.googleapis.com', 'www.gstatic.com', 'play.googleapis.com']));
      expect(direct, isNot(contains('gemini.google.com')));
      expect(museGeminiDirectHosts(museApplyGeminiRule(_base(), on: true)), isEmpty);
    });

    test('UDP 专用、端口不含 443、只有规则集或包名的规则不算；端口范围含 443 算', () {
      final rules = [
        Rule(name: 'udp', enabled: true, outbound: Outbound.direct, network: Network.udp, domainSuffixes: ['google.com']),
        Rule(name: 'p80', enabled: true, outbound: Outbound.direct, portRanges: ['80'], domainSuffixes: ['google.com']),
        Rule(name: 'pkg', enabled: true, outbound: Outbound.direct, packageNames: ['x.y'], domainSuffixes: ['google.com']),
        Rule(name: 'off', enabled: false, outbound: Outbound.direct, domainSuffixes: ['google.com']),
        Rule(name: 'range', enabled: true, outbound: Outbound.direct, portRanges: ['400:500'], domainKeywords: ['gemini']),
      ];
      expect(museRuleFor(rules, 'gemini.google.com')?.rule, 'range');
      expect(museRuleFor(rules, 'www.google.com'), isNull);
    });

    test('全部直连时所有关键域名都算直连', () {
      expect(museGeminiDirectHosts(const [], directMode: true), museGeminiKeyHosts);
    });
  });

  group('分应用代理名单', () {
    const pkgs = ['com.tencent.mm', 'com.google.android.gms', 'com.android.vending'];
    test('「绕过选中的应用」去掉四个 Google 包；「只代理选中的应用」补上四个包', () {
      expect(museGeminiPerAppList(AppProxyMode.exclude, pkgs, on: true), ['com.tencent.mm']);
      final inc = museGeminiPerAppList(AppProxyMode.include, pkgs, on: true);
      expect(inc, containsAll(museGeminiPackages));
      expect(inc.toSet().length, inc.length, reason: '不重复');
      expect(inc.first, 'com.tencent.mm');
    });
    test('开关关掉时名单原样', () {
      expect(museGeminiPerAppList(AppProxyMode.exclude, pkgs, on: false), pkgs);
      expect(museGeminiPerAppList(AppProxyMode.include, pkgs, on: false), pkgs);
    });
    test('源码：写给安卓的两份名单都经过 museGeminiPerAppList，开关变了重写', () {
      final src = File('lib/features/app_based_routing/overview/app_based_routing_notifier.dart').readAsStringSync();
      expect(src, contains('museGeminiPerAppList(AppProxyMode.include, pkgs, on: ref.read(MusePrefs.geminiRoute))'));
      expect(src, contains('museGeminiPerAppList(AppProxyMode.exclude, pkgs, on: ref.read(MusePrefs.geminiRoute))'));
      expect(src, contains('ref.listen<bool>(MusePrefs.geminiRoute'));
    });
  });

  group('连接时的规则拼接', () {
    test('源码：Gemini 规则包在出口检测外面、跟随设置开关，规则测试用同一顺序', () {
      final repo = File('lib/features/settings/data/config_option_repository.dart').readAsStringSync();
      expect(repo, contains('museApplyRuleSetVersions(museApplyGeminiRule(museApplyExitCheckRule(museApplyBlockedHosts('));
      expect(repo, contains('on: ref.watch(MusePrefs.geminiRoute),'));
      final routing = File('lib/features/muse/settings/routing_pages.dart').readAsStringSync();
      expect(routing, contains('return museApplyGeminiRule('));
      expect(File('lib/features/muse/data/muse_prefs.dart').readAsStringSync(), contains('PreferencesNotifier.create<bool, bool>("muse_gemini_route", true)'));
    });
  });

  group('自动选 Gemini 可用节点', () {
    test('只测支持地区：去掉香港 / 中国大陆 / 俄罗斯等与测速超时的；美国优先，再按延迟；最多 8 个', () {
      final nodes = [
        const MuseGeminiCandidate(tag: 'hk', region: 'HK', delay: 50),
        const MuseGeminiCandidate(tag: 'jp', region: 'JP', delay: 80),
        const MuseGeminiCandidate(tag: 'us-slow', region: 'US', delay: 300),
        const MuseGeminiCandidate(tag: 'us-fast', region: 'US', delay: 120),
        const MuseGeminiCandidate(tag: 'us-dead', region: 'US', delay: 65535),
        const MuseGeminiCandidate(tag: 'cn', region: 'CN', delay: 10),
        const MuseGeminiCandidate(tag: 'unknown', delay: 60),
        const MuseGeminiCandidate(tag: 'us-untested', region: 'US'),
      ];
      expect([for (final c in museGeminiCandidates(nodes)) c.tag], ['us-fast', 'us-slow', 'us-untested', 'jp', 'unknown']);
      expect(museGeminiCandidates([for (var i = 0; i < 20; i++) MuseGeminiCandidate(tag: '$i', region: 'US', delay: 100 + i)]).length, museGeminiPickMax);
    });

    test('选通过的：家宽 / 移动 > 未知 > 机房，同类延迟低的优先；都没通过 = null', () {
      final tests = [
        const MuseGeminiTest(tag: 'dc', avail: MuseAvail.ok, kind: MuseNetKind.datacenter, delay: 50),
        const MuseGeminiTest(tag: 'res-slow', avail: MuseAvail.ok, kind: MuseNetKind.residential, delay: 300),
        const MuseGeminiTest(tag: 'res-fast', avail: MuseAvail.ok, kind: MuseNetKind.residential, delay: 200),
        const MuseGeminiTest(tag: 'bad', avail: MuseAvail.region, kind: MuseNetKind.residential, delay: 10),
      ];
      expect(museGeminiBest(tests)?.tag, 'res-fast');
      expect(museGeminiBest([tests.first, tests.last])?.tag, 'dc');
      expect(museGeminiBest([tests.last]), isNull);
      expect(museGeminiBest(const []), isNull);
    });

    test('实测标签：保存 / 读回 / 覆盖 / 上限；节点卡文字', () {
      final l = const MuseGeminiLabels({}).merge([
        MuseGeminiTest(tag: 'a', avail: MuseAvail.ok, kind: MuseNetKind.residential, delay: 100, at: DateTime(2026, 12, 20)),
        const MuseGeminiTest(tag: 'b', avail: MuseAvail.region),
      ]);
      final back = MuseGeminiLabels.parse(l.toRaw());
      expect(back.okFor('a'), isTrue);
      expect(back.okFor('b'), isFalse);
      expect(back.byTag['a']!.kind, MuseNetKind.residential);
      expect(museGeminiLabel(back.byTag['a']), 'Gemini 可用 · 家宽');
      expect(museGeminiLabel(back.byTag['b']), 'Gemini 地区不支持');
      expect(museGeminiLabel(null), isNull);
      expect(back.merge([const MuseGeminiTest(tag: 'a', avail: MuseAvail.denied)]).okFor('a'), isFalse);
      expect(MuseGeminiLabels.parse('not json').byTag, isEmpty);
      final many = const MuseGeminiLabels({}).merge([for (var i = 0; i < 80; i++) MuseGeminiTest(tag: '$i', avail: MuseAvail.ok)]);
      expect(many.byTag.length, 64);
      expect(many.byTag.containsKey('79'), isTrue);
    });

    test('都没通过时的中文说明：机房 IP / 不支持地区，以及账号归属地区要自己去改；不提其他 APP 名', () {
      final text = museGeminiNoneText(const [
        MuseGeminiTest(tag: 'a', avail: MuseAvail.region, kind: MuseNetKind.datacenter),
        MuseGeminiTest(tag: 'b', avail: MuseAvail.denied),
      ]);
      expect(text, contains('实测了 2 个节点'));
      expect(text, contains('不支持的地区'));
      expect(text, contains('机房 IP'));
      expect(text, contains('Google 账号本身的归属地区'));
      expect(text, contains('在 Google 账号里申请'));
      expect(museGeminiNoneText(const []), contains('没有可以实测的节点'));
      expect(museGeminiNoneText(const [MuseGeminiTest(tag: 'a', avail: MuseAvail.unreachable)]), contains('都连不上'));
      for (final w in ['Clash', 'Shadowrocket', 'Quantumult', 'Surge', 'v2ray', '小火箭']) {
        expect(text.contains(w), isFalse);
      }
    });

    test('源码：一键修复打开专用分流、处理 IPv6、逐个切换实测并选最好的，都没通过回到原节点', () {
      final src = File('lib/features/muse/data/gemini_service.dart').readAsStringSync();
      expect(src, contains('MusePrefs.geminiRoute.notifier).update(true)'));
      expect(src, contains("leak ? 'prefer_v4' : 'off'"));
      expect(src, contains('museGeminiCandidates('));
      expect(src, contains("museGeminiAvail(await get('https://gemini.google.com/'))"));
      expect(src, contains('final target = best?.tag ?? original;'));
      expect(src, contains('museGeminiNoneText(tests)'));
      expect(src, isNot(contains('Timer.periodic')));
    });
  });
}
