// 穿云 1.37.0：手动「穿云 Android e2e」新增三步（去广告拦截 / 放行；Gemini 规则：走代理、QUIC 与 IPv6 拦截；
// 经代理真实连一次 Gemini 并核对节点计数）都在，且测试节点会记录目标、就地回应测试域名。
// Part of 穿云 (GPLv3).

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/logic/ad_test.dart';
import 'package:hiddify/features/muse/logic/gemini_route.dart';

void main() {
  final host = File('test_driver/muse_e2e_test.dart').readAsStringSync();
  final app = File('test_driver/muse_e2e.dart').readAsStringSync();
  final nodes = File('tool/emulator/socks_nodes.py').readAsStringSync();

  test('e2e 主流程调用新三步，失败写进 failures', () {
    expect(host, contains("results['adblock-gemini'] = await adAndGemini();"));
    for (final s in [
      "failures.add('adblock: \$h was answered (should be blocked)",
      "failures.add('adblock: \$h reached a node (should be blocked)')",
      "failures.add('adblock: www.example.com was not let through",
      "failures.add('gemini: QUIC (UDP 443) block rule missing or wrong",
      "failures.add('gemini: Google IPv6 block rule missing or wrong",
      "failures.add('gemini: proxy rule for Google missing or wrong",
      "failures.add('gemini: Google IPv6 address reached a node",
      "failures.add('gemini: gemini.google.com did not go through a node",
      "await trafficPhase('gemini', loopFor('gemini.google.com'), 12)",
    ]) {
      expect(host, contains(s), reason: s);
    }
  });

  test('e2e 用的广告域名都在温和档名单里；规则名与应用一致', () {
    for (final h in ['googleads.g.doubleclick.net', 'pagead2.googlesyndication.com', 'mobads.baidu.com']) {
      expect(museGentleBlocks(h), isTrue, reason: h);
      expect(host, contains("'$h'"));
    }
    expect(museGentleBlocks('www.example.com'), isFalse);
    for (final n in [museGeminiQuicRuleName, museGeminiIpv6RuleName, museGeminiRuleName]) {
      expect(host, contains("at('$n')"));
    }
    expect(museIsGeminiHost('gemini.google.com'), isTrue);
    expect(museGoogleIpv6Cidrs, containsAll(['2001:4860::/32', '2607:f8b0::/32']));
  });

  test('应用端给出交给内核的分流规则', () {
    expect(app, contains("case 'routeRules':"));
    expect(app, contains('ConfigOptions.singboxConfigOptions'));
  });

  test('测试节点记录目标与 Host、就地回应 gemini.google.com / www.example.com', () {
    expect(nodes, contains('LOCAL_HOSTS = {"gemini.google.com": "stream", "www.example.com": "page"}'));
    expect(nodes, contains('"hosts": {str(p): h for p, h in hosts.items()}'));
    expect(nodes, contains('seen(port, "http:" + h)'));
  });
}
