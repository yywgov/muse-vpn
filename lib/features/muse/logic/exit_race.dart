// 穿云 1.35.2 出口 IP 检测稳定（纯逻辑，测试 v1352_exit_test）：
//   * 多源赛跑：Cloudflare 主站与 1.1.1.1 的 /cdn-cgi/trace，加 3 个纯文本 IP 服务，同时发出，先返回有效 IP 的胜出；
//     胜出者没带地区（纯文本服务）时再补查一次地区（两个地区服务同样赛跑）。
//   * 等内核端口可连再测（有限次、逐步放宽的探测，最多约 8 秒，不是常驻轮询）。
//   * 失败按 1、3、6 秒退避，最多再试 3 次；之后停下，保留上次结果，等用户点按重试。
//   * 切节点 / 断开时取消：令牌作废，正在进行的请求的连接被关掉，结果丢弃。
// 规则模式下检测请求一定走代理：这些检测地址在分流规则最前面（局域网之后）固定走节点（museApplyExitCheckRule）。
// Part of 穿云 (GPLv3).

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:hiddify/features/muse/logic/exit_check.dart';
import 'package:hiddify/features/muse/logic/rules_tools.dart' show museLanRuleName, museBlockedHostsRuleName;
import 'package:hiddify/hiddifycore/generated/v2/config/route_rule.pb.dart';

/// 一个出口 IP 来源：trace = `ip=…\nloc=…`，plain = 只有 IP 的纯文本。
enum MuseExitSourceKind { trace, plain }

class MuseExitSource {
  const MuseExitSource(this.url, this.kind);

  final String url;
  final MuseExitSourceKind kind;
}

/// 赛跑的 5 个来源（顺序只影响同时返回时的先后）。
const museExitSources = <MuseExitSource>[
  MuseExitSource('https://www.cloudflare.com/cdn-cgi/trace', MuseExitSourceKind.trace),
  MuseExitSource('https://1.1.1.1/cdn-cgi/trace', MuseExitSourceKind.trace),
  MuseExitSource('https://api.ipify.org/', MuseExitSourceKind.plain),
  MuseExitSource('https://ipv4.icanhazip.com/', MuseExitSourceKind.plain),
  MuseExitSource('https://api.ip.sb/ip', MuseExitSourceKind.plain),
];

/// 补查地区的来源（同样赛跑）。
List<String> museExitCountryUrls(String ip) => ['https://api.country.is/$ip', 'https://ipwho.is/$ip?fields=success,country_code'];

/// 检测用到的域名与 IP：在规则模式下固定走节点（见 [museApplyExitCheckRule]）。
const museExitCheckDomains = [
  'www.cloudflare.com',
  'api.ipify.org',
  'ipv4.icanhazip.com',
  'api.ip.sb',
  'api.country.is',
  'ipwho.is',
];
const museExitCheckIps = ['1.1.1.1/32'];
const museExitCheckRuleName = 'muse:exit-check';

/// 规则里加两条「检测地址 → 节点」：域名（精确匹配）一条，1.1.1.1 的 TCP 443 一条（不碰 53 端口的 DNS）。
/// 放在局域网 / 屏蔽域名之后、其他规则之前；全局模式本来就全走节点，加了也一样。
List<Rule> museApplyExitCheckRule(List<Rule> rules) {
  final add = [
    Rule(name: museExitCheckRuleName, enabled: true, outbound: Outbound.proxy, domains: museExitCheckDomains),
    Rule(
      name: '$museExitCheckRuleName:ip',
      enabled: true,
      outbound: Outbound.proxy,
      ipCidrs: museExitCheckIps,
      network: Network.tcp,
      portRanges: const ['443'],
    ),
  ];
  var head = 0;
  while (head < rules.length && (rules[head].name == museLanRuleName || rules[head].name.startsWith(museBlockedHostsRuleName))) {
    head++;
  }
  final list = [...rules.take(head), ...add, ...rules.skip(head).where((r) => !r.name.startsWith(museExitCheckRuleName))];
  return [for (var k = 0; k < list.length; k++) list[k].deepCopy()..listOrder = k];
}

/// 纯文本 IP（去掉空白；不是合法 IPv4 / IPv6 就是 null）。
MuseExitInfo? museParsePlainIp(String body) {
  final t = body.trim();
  if (t.isEmpty || t.length > 64 || t.contains('\n')) return null;
  final a = InternetAddress.tryParse(t);
  if (a == null) return null;
  return MuseExitInfo(ip: a.address, country: '');
}

/// 一个来源的应答 → 出口信息（无效 = null）。
MuseExitInfo? museParseExitSource(MuseExitSourceKind kind, int status, String body) {
  if (status < 200 || status >= 300) return null;
  final info = switch (kind) {
    MuseExitSourceKind.trace => museParseCfTrace(body),
    MuseExitSourceKind.plain => museParsePlainIp(body),
  };
  if (info == null || InternetAddress.tryParse(info.ip) == null) return null;
  return info;
}

/// 地区服务的 JSON：`{"country":"JP"}`（country.is）或 `{"country_code":"JP"}`（ipwho.is）→ 大写两位代码，认不出 = ''。
String museParseCountryJson(String body) {
  try {
    final j = jsonDecode(body);
    if (j is! Map) return '';
    if (j['success'] == false) return '';
    final c = '${j['country'] ?? j['country_code'] ?? ''}'.trim().toUpperCase();
    return RegExp(r'^[A-Z]{2}$').hasMatch(c) && c != 'XX' ? c : '';
  } catch (_) {
    return '';
  }
}

/// 取消令牌：作废后，赛跑与等待都尽快结束，结果被丢弃。
class MuseExitCancel {
  bool _cancelled = false;
  final _hooks = <void Function()>[];

  bool get cancelled => _cancelled;

  /// 作废时要做的事（关连接）；已作废则立刻做。
  void onCancel(void Function() f) {
    if (_cancelled) {
      f();
    } else {
      _hooks.add(f);
    }
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    for (final f in _hooks) {
      try {
        f();
      } catch (_) {}
    }
    _hooks.clear();
  }
}

/// GET [url] → (状态码, 正文)；没回应 = null。
typedef MuseExitGet = Future<(int, String)?> Function(String url);

/// 多源赛跑：同时问 [sources]，第一个有效 IP 胜出；全部失败 / 超时 / 取消 = null。
/// 胜出者没有地区时再赛跑地区服务补上（补不到就留空）。
Future<MuseExitInfo?> museRaceExitIp(
  MuseExitGet get, {
  List<MuseExitSource> sources = museExitSources,
  Duration timeout = const Duration(seconds: 8),
  MuseExitCancel? cancel,
}) async {
  if (cancel?.cancelled ?? false) return null;
  final done = Completer<MuseExitInfo?>();
  var left = sources.length;
  void finishOne(MuseExitInfo? info) {
    left--;
    if (done.isCompleted) return;
    if (info != null) {
      done.complete(info);
    } else if (left == 0) {
      done.complete(null);
    }
  }

  for (final s in sources) {
    unawaited(() async {
      MuseExitInfo? info;
      try {
        final r = await get(s.url);
        if (r != null) info = museParseExitSource(s.kind, r.$1, r.$2);
      } catch (_) {}
      finishOne(info);
    }());
  }
  cancel?.onCancel(() {
    if (!done.isCompleted) done.complete(null);
  });
  MuseExitInfo? won;
  try {
    won = await done.future.timeout(timeout, onTimeout: () => null);
  } catch (_) {
    won = null;
  }
  if (won == null || (cancel?.cancelled ?? false)) return null;
  if (won.country.isNotEmpty) return won;
  final country = await museRaceCountry(get, won.ip, timeout: timeout, cancel: cancel);
  if (cancel?.cancelled ?? false) return null;
  return MuseExitInfo(ip: won.ip, country: country);
}

/// 地区补查：两个服务赛跑，先给出有效代码的胜出；都没有 = ''。
Future<String> museRaceCountry(MuseExitGet get, String ip, {Duration timeout = const Duration(seconds: 8), MuseExitCancel? cancel}) async {
  final urls = museExitCountryUrls(ip);
  final done = Completer<String>();
  var left = urls.length;
  for (final u in urls) {
    unawaited(() async {
      var c = '';
      try {
        final r = await get(u);
        if (r != null && r.$1 >= 200 && r.$1 < 300) c = museParseCountryJson(r.$2);
      } catch (_) {}
      left--;
      if (done.isCompleted) return;
      if (c.isNotEmpty) {
        done.complete(c);
      } else if (left == 0) {
        done.complete('');
      }
    }());
  }
  cancel?.onCancel(() {
    if (!done.isCompleted) done.complete('');
  });
  return done.future.timeout(timeout, onTimeout: () => '');
}

/// 失败后的退避：第 n 次重试前等 [delays][n]；用完就停（不轮询）。
const museExitRetryDelays = [Duration(seconds: 1), Duration(seconds: 3), Duration(seconds: 6)];

/// 等内核端口可连的探测间隔（合计约 8 秒）：刚连上时端口可能还没开，先密后疏，有限次。
const museExitPortWaits = [
  Duration.zero,
  Duration(milliseconds: 300),
  Duration(milliseconds: 500),
  Duration(seconds: 1),
  Duration(milliseconds: 1500),
  Duration(seconds: 2),
  Duration(milliseconds: 2700),
];

/// 按 [waits] 依次等待后探测端口，第一次可连就返回 true；全部不通（或已取消）= false。
Future<bool> museWaitForPort(
  Future<bool> Function() probe, {
  List<Duration> waits = museExitPortWaits,
  Future<void> Function(Duration)? sleep,
  MuseExitCancel? cancel,
}) async {
  final nap = sleep ?? (Duration d) => Future<void>.delayed(d);
  for (final w in waits) {
    if (w > Duration.zero) await nap(w);
    if (cancel?.cancelled ?? false) return false;
    bool ok;
    try {
      ok = await probe();
    } catch (_) {
      ok = false;
    }
    if (ok) return true;
  }
  return false;
}

/// 出口 IP：第一次 + 按 [delays] 退避重试；拿到就返回，次数用完 / 取消 = null。
Future<MuseExitInfo?> museExitIpWithRetry(
  Future<MuseExitInfo?> Function() attempt, {
  List<Duration> delays = museExitRetryDelays,
  Future<void> Function(Duration)? sleep,
  MuseExitCancel? cancel,
  void Function(int attempt)? onAttempt,
}) async {
  final nap = sleep ?? (Duration d) => Future<void>.delayed(d);
  for (var i = 0; i <= delays.length; i++) {
    if (cancel?.cancelled ?? false) return null;
    if (i > 0) {
      await nap(delays[i - 1]);
      if (cancel?.cancelled ?? false) return null;
    }
    onAttempt?.call(i);
    MuseExitInfo? got;
    try {
      got = await attempt();
    } catch (_) {
      got = null;
    }
    if (cancel?.cancelled ?? false) return null;
    if (got != null) return got;
  }
  return null;
}
