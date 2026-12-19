// 穿云 1.37.0 - Gemini 专用分流（纯逻辑，测试 v1370_gemini_test）。
// 美国节点打开 Gemini 提示「地区不支持」，常见原因是 Google 的一部分流量没走同一个出口：gstatic /
// googleapis / googleusercontent 被规则分到直连，QUIC（UDP 443）或 IPv6 走了别的路，Gemini APP 和
// Google Play 服务被分应用代理挡在外面。这里把 Google 全家放进一组规则，排在局域网 / 屏蔽域名 / 出口检测
// 之后、其他所有规则之前：
//   1. Google 全家的 UDP 443（QUIC）拦截 → 回落到 TCP，走代理；
//   2. Google 自有的 IPv6 网段拦截 → 应用回落到 IPv4（出口只有一个 IPv4 地址被 Google 定位）；
//   3. Google 全家域名（安卓上加 Gemini / Google / Play 服务 / Play 商店四个包）→ 代理，禁止直连；
//      走代理的域名由远端 DNS 解析（内核按出站选 DNS，这是 sing-box 的标准行为）。
// 广告档里本来要拦的 Google 广告域名（adservice.google.com 等）在第 3 条之前单独拦，去广告不受影响。
// Part of 穿云 (GPLv3).

import 'package:hiddify/features/app_based_routing/model/per_app_proxy_mode.dart';
import 'package:hiddify/features/muse/logic/exit_race.dart' show museExitCheckRuleName;
import 'package:hiddify/features/muse/logic/rules_tools.dart' show museLanRuleName, museBlockedHostsRuleName;
import 'package:hiddify/hiddifycore/generated/v2/config/route_rule.pb.dart';

/// Gemini 网页、APP 和登录会用到的 Google 全家域名（后缀匹配，含子域名）。
/// google.com 覆盖 gemini / bard / aistudio / accounts / www / alkalimakersuite-pa.clients6 等；
/// googleapis.com 覆盖 generativelanguage.googleapis.com。
const museGeminiDomains = [
  'google.com',
  'googleapis.com',
  'gstatic.com',
  'googleusercontent.com',
  'gvt1.com',
  'gvt2.com',
  'ggpht.com',
  'google.dev',
  'withgoogle.com',
  'google',
];

/// 规则里必须单独列出的 Gemini 入口（都已被上面的后缀覆盖；诊断按这几个检查有没有被分到直连）。
const museGeminiKeyHosts = [
  'gemini.google.com',
  'bard.google.com',
  'aistudio.google.com',
  'generativelanguage.googleapis.com',
  'alkalimakersuite-pa.clients6.google.com',
  'accounts.google.com',
  'www.google.com',
  'www.gstatic.com',
  'lh3.googleusercontent.com',
  'play.googleapis.com',
];

/// 安卓上 Gemini 会用到的 4 个应用：Gemini、Google、Play 服务、Play 商店。
const museGeminiPackages = [
  'com.google.android.apps.bard',
  'com.google.android.googlequicksearchbox',
  'com.google.android.gms',
  'com.android.vending',
];

/// Google 自有服务的 IPv6 网段（https://www.gstatic.com/ipranges/goog.json，2026-12-19；不含 Google Cloud 客户网段）。
const museGoogleIpv6Cidrs = [
  '2001:4860::/32',
  '2404:6800::/32',
  '2404:f340::/32',
  '2607:f8b0::/32',
  '2800:3f0::/32',
  '2a00:1450::/32',
  '2c0f:fb50::/32',
  '2620:120:e000::/40',
  '2620:11a:a000::/40',
];

const museGeminiRuleName = 'muse:gemini';
const museGeminiQuicRuleName = 'muse:gemini:quic';
const museGeminiIpv6RuleName = 'muse:gemini:ipv6';
const museGeminiAdsRuleName = 'muse:gemini:ads';

/// [host] 是否落在 Google 全家域名里。
bool museIsGeminiHost(String host) {
  final h = host.trim().toLowerCase();
  return museGeminiDomains.any((d) => h == d || h.endsWith('.$d'));
}

/// Google 全家后缀下、本来要被去广告拦掉的域名（例如 adservice.google.com），要排在代理规则前面单独拦。
List<String> museGeminiAdOverlap(Iterable<String> adDomains) => [for (final d in adDomains) if (museIsGeminiHost(d)) d];

/// 把 Gemini 专用分流插在局域网、屏蔽域名、出口检测之后、其他规则之前。[on] = 设置里「Gemini 专用分流」；
/// [android] 时代理规则带上 4 个包名；[adDomains] = 当前去广告档要拦的域名（与 Google 全家重叠的会先拦）。
List<Rule> museApplyGeminiRule(List<Rule> rules, {required bool on, bool android = false, List<String> adDomains = const []}) {
  final rest = rules.where((r) => !r.name.startsWith(museGeminiRuleName)).toList();
  if (!on) return rest.length == rules.length ? rules : _order(rest);
  final ads = museGeminiAdOverlap(adDomains);
  final add = <Rule>[
    Rule(name: museGeminiQuicRuleName, enabled: true, outbound: Outbound.block, network: Network.udp, portRanges: const ['443'], domainSuffixes: museGeminiDomains),
    Rule(name: museGeminiIpv6RuleName, enabled: true, outbound: Outbound.block, ipCidrs: museGoogleIpv6Cidrs),
    if (ads.isNotEmpty) Rule(name: museGeminiAdsRuleName, enabled: true, outbound: Outbound.block, domainSuffixes: ads),
    Rule(name: museGeminiRuleName, enabled: true, outbound: Outbound.proxy, domainSuffixes: museGeminiDomains),
    if (android) Rule(name: '$museGeminiRuleName:apps', enabled: true, outbound: Outbound.proxy, packageNames: museGeminiPackages),
  ];
  var head = 0;
  while (head < rest.length &&
      (rest[head].name == museLanRuleName || rest[head].name.startsWith(museBlockedHostsRuleName) || rest[head].name.startsWith(museExitCheckRuleName))) {
    head++;
  }
  return _order([...rest.take(head), ...add, ...rest.skip(head)]);
}

List<Rule> _order(List<Rule> list) => [for (var k = 0; k < list.length; k++) list[k].deepCopy()..listOrder = k];

/// 分应用代理交给系统的名单：开着 Gemini 专用分流时，「只代理选中的应用」一定带上 4 个包，「绕过选中的应用」
/// 一定去掉 4 个包（它们的流量要和 Gemini 网页走同一个节点）。
List<String> museGeminiPerAppList(AppProxyMode mode, List<String> pkgs, {required bool on}) {
  if (!on) return pkgs;
  return switch (mode) {
    AppProxyMode.include => [...pkgs, for (final p in museGeminiPackages) if (!pkgs.contains(p)) p],
    AppProxyMode.exclude => [for (final p in pkgs) if (!museGeminiPackages.contains(p)) p],
  };
}

/// 规则列表里，[host]（TCP 443）会被哪条规则交给哪个出站。只看域名类条件（域名 / 后缀 / 关键词 / 正则），
/// 只有规则集或包名、IP 条件的规则看不出来，跳过；UDP 专用或端口不含 443 的规则跳过。null = 没有规则命中（走默认出站）。
({String rule, Outbound outbound})? museRuleFor(List<Rule> rules, String host) {
  final h = host.trim().toLowerCase();
  for (final r in rules) {
    if (!r.enabled) continue;
    if (r.network == Network.udp) continue;
    if (r.portRanges.isNotEmpty && !r.portRanges.any(_has443)) continue;
    if (r.packageNames.isNotEmpty || r.processNames.isNotEmpty || r.processPaths.isNotEmpty || r.sourceIpCidrs.isNotEmpty) continue;
    final hasDomain = r.domains.isNotEmpty || r.domainSuffixes.isNotEmpty || r.domainKeywords.isNotEmpty || r.domainRegexes.isNotEmpty;
    if (!hasDomain) continue;
    final hit =
        r.domains.any((d) => d.toLowerCase() == h) ||
        r.domainSuffixes.any((d) {
          final s = d.toLowerCase().replaceFirst(RegExp(r'^\.'), '');
          return h == s || h.endsWith('.$s');
        }) ||
        r.domainKeywords.any((k) => h.contains(k.toLowerCase())) ||
        r.domainRegexes.any((x) {
          try {
            return RegExp(x).hasMatch(h);
          } catch (_) {
            return false;
          }
        });
    if (hit) return (rule: r.name, outbound: r.outbound);
  }
  return null;
}

bool _has443(String p) {
  final t = p.trim();
  if (t == '443') return true;
  final m = RegExp(r'^(\d+)[:\-](\d+)$').firstMatch(t);
  if (m == null) return false;
  final a = int.parse(m[1]!), b = int.parse(m[2]!);
  return a <= 443 && 443 <= b;
}

/// 诊断用：哪些 Gemini 关键域名会被规则分到直连。[directMode] = 直连模式（全部直连）。
List<String> museGeminiDirectHosts(List<Rule> rules, {bool directMode = false}) {
  if (directMode) return List.of(museGeminiKeyHosts);
  return [
    for (final h in museGeminiKeyHosts)
      if (museRuleFor(rules, h)?.outbound case final o? when o == Outbound.direct || o == Outbound.direct_with_fragment) h,
  ];
}
