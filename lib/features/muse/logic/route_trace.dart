// 穿云 1.42.0 - 单个网址走线追踪（只在用户点「追踪」时跑一次，不轮询）：
//   输入域名 → DNS 解析耗时 → 命中哪条规则（指定节点 / 按类别选出口优先，因为内核把它们排在所有规则前）
//   → 策略（走节点 / 直连 / 拦截）→ 出口节点 → 首字节时间（经本机代理端口取一次应答头；未连接时直连）。
// 纯逻辑在 [museTraceRoute]；网络测量 [museTraceProbe] 的两个动作可注入，测试不走网络。
// Part of 穿云 (GPLv3).

import 'dart:async';
import 'dart:io';

import 'package:hiddify/features/muse/logic/category_exit.dart';
import 'package:hiddify/features/muse/logic/rules_tools.dart';
import 'package:hiddify/hiddifycore/generated/v2/config/route_rule.pb.dart';

class MuseTraceStep {
  const MuseTraceStep(this.label, this.value, {this.ok = true});

  final String label;
  final String value;

  /// false = 这一步出了问题（解析失败 / 被拦截 / 打不开）
  final bool ok;
}

/// 从用户输入里取出域名（可带 https:// 和路径）；取不到返回 null。
String? museTraceHost(String input) {
  var h = input.trim().toLowerCase();
  if (h.isEmpty) return null;
  if (h.contains('://')) {
    try {
      h = Uri.parse(h).host;
    } catch (_) {
      return null;
    }
  }
  h = h.split('/').first.split('?').first;
  final colon = h.lastIndexOf(':');
  if (colon > 0 && !h.contains(']') && h.indexOf(':') == colon) h = h.substring(0, colon);
  if (h.isEmpty || h.contains(' ') || !(h.contains('.') || h == 'localhost')) return null;
  return h;
}

/// 指定节点里命中 [host] 的那条（后缀匹配，和内核一致）。
MuseNodeRule? museNodeRuleFor(List<MuseNodeRule> rules, String host) {
  for (final r in rules) {
    for (final d in r.domains) {
      final s = d.toLowerCase().replaceFirst(RegExp(r'^\.'), '');
      if (host == s || host.endsWith('.$s')) return r;
    }
  }
  return null;
}

/// 路线（不含测量）：命中规则、策略、出口。
/// [userNodeRules] = 用户「指定节点」；[categories] = 按类别选出口；[rules] = 连接时发给内核的规则；
/// [currentNode] = 现在选中的节点（显示名）；[nameOf] 把节点 tag 换成显示名；[directMode] = 直连模式。
List<MuseTraceStep> museTraceRoute({
  required String host,
  required List<MuseNodeRule> userNodeRules,
  required Map<MuseTrafficCategory, MuseCategoryChoice> categories,
  required List<Rule> rules,
  required String currentNode,
  String? Function(String tag)? nameOf,
  bool directMode = false,
}) {
  String name(String tag) => tag == museCoreDirectTag ? '直连' : (nameOf?.call(tag) ?? tag);
  if (directMode) {
    return const [MuseTraceStep('命中规则', '直连模式（不分流）'), MuseTraceStep('策略', '直连'), MuseTraceStep('出口', '本机网络')];
  }
  final own = museNodeRuleFor(userNodeRules, host);
  if (own != null) {
    return [const MuseTraceStep('命中规则', '指定节点（你手动设的）'), MuseTraceStep('策略', own.node == museCoreDirectTag ? '直连' : '指定节点'), MuseTraceStep('出口', name(own.node))];
  }
  for (final c in MuseTrafficCategory.values) {
    final ch = categories[c];
    if (ch == null) continue;
    final r = museCategoryNodeRules({c: ch}, userRules: userNodeRules);
    if (r.isEmpty || museNodeRuleFor(r, host) == null) continue;
    return [
      MuseTraceStep('命中规则', '按类别选出口：${c.label}'),
      MuseTraceStep('策略', ch.isDirect ? '直连' : '固定节点'),
      MuseTraceStep('出口', name(r.first.node)),
    ];
  }
  final m = museTestRules(rules, host, port: 443);
  final rule = m.rule == null ? m.reason : '${m.rule!.name.startsWith('muse:') || m.rule!.name.startsWith('preset:') ? '内置 / 预设' : '我的规则'}：${m.reason}';
  return switch (m.outbound) {
    Outbound.block => [MuseTraceStep('命中规则', rule), const MuseTraceStep('策略', '拦截', ok: false), const MuseTraceStep('出口', '不出去（被拦截）', ok: false)],
    Outbound.direct || Outbound.direct_with_fragment => [MuseTraceStep('命中规则', rule), const MuseTraceStep('策略', '直连'), const MuseTraceStep('出口', '本机网络')],
    _ => [MuseTraceStep('命中规则', rule), const MuseTraceStep('策略', '走节点'), MuseTraceStep('出口', currentNode.isEmpty ? '当前节点（未连接）' : currentNode)],
  };
}

typedef MuseTraceDns = Future<int?> Function(String host);
typedef MuseTraceTtfb = Future<int?> Function(String host, int? proxyPort);

/// 两步测量：DNS 解析耗时（本机解析，连接后经穿云）与首字节时间。null = 失败。[proxyPort] = 本机代理端口（未连接为 null）。
Future<List<MuseTraceStep>> museTraceProbe(String host, {int? proxyPort, MuseTraceDns? dns, MuseTraceTtfb? ttfb, bool blocked = false}) async {
  final d = await (dns ?? museTraceDnsMs)(host);
  final dnsStep = d == null ? const MuseTraceStep('DNS 解析', '解析失败', ok: false) : MuseTraceStep('DNS 解析', '$d ms');
  if (blocked) return [dnsStep, const MuseTraceStep('首字节', '已拦截，不测', ok: false)];
  final t = await (ttfb ?? museTraceTtfbMs)(host, proxyPort);
  return [dnsStep, t == null ? const MuseTraceStep('首字节', '打不开（8 秒内没有应答）', ok: false) : MuseTraceStep('首字节', '$t ms')];
}

Future<int?> museTraceDnsMs(String host) async {
  final sw = Stopwatch()..start();
  try {
    final a = await InternetAddress.lookup(host).timeout(const Duration(seconds: 5));
    return a.isEmpty ? null : sw.elapsedMilliseconds;
  } catch (_) {
    return null;
  }
}

Future<int?> museTraceTtfbMs(String host, int? proxyPort) async {
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 8)
    ..idleTimeout = const Duration(seconds: 1)
    ..userAgent = 'Mozilla/5.0';
  if (proxyPort != null) client.findProxy = (_) => 'PROXY 127.0.0.1:$proxyPort';
  final sw = Stopwatch()..start();
  try {
    final req = await client.headUrl(Uri.https(host, '/')).timeout(const Duration(seconds: 8));
    req.followRedirects = false;
    final res = await req.close().timeout(const Duration(seconds: 8));
    final ms = sw.elapsedMilliseconds;
    unawaited(res.drain<void>().catchError((_) {}));
    return ms;
  } catch (_) {
    return null;
  } finally {
    client.close(force: true);
  }
}
