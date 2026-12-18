// 穿云 1.35.2 第二批 #5 - 新用户三步可用：导入 → 测速并选最快 → 连接。
// 连接前内核还没跑，没法走内核测速；这里按已保存配置（sing-box JSON）里每个节点的服务器地址，
// 量一次 TCP 握手时间（含域名解析），挑最快的记成这个订阅的「上次选择」，连接时由节点记忆换上。
// 只走 UDP 的协议（Hysteria / TUIC / WireGuard）握手量不了，跳过；一个都量不了就保持默认，连上后由「自动最快」接手。
// 一次性动作（点按才跑），无计时器、不轮询。纯函数，测试 v1352_first_run_test。
// Part of 穿云 (GPLv3).

import 'dart:convert';

/// 一个可以提前测速的节点。
typedef MuseProbeTarget = ({String tag, String host, int port});

/// 只走 UDP、TCP 握手量不了的类型。
const _udpOnly = {'hysteria', 'hysteria2', 'tuic', 'wireguard'};

/// 不是节点的出站（分组、直连、拦截等）。
const _notNodes = {'selector', 'urltest', 'direct', 'block', 'dns', 'tor', 'loadbalance'};

/// 单个节点最多等多久。
const museFirstProbeTimeout = Duration(seconds: 2);

/// 最多量多少个（大订阅只量前面这些，免得新用户等太久）。
const museFirstProbeMax = 80;

/// 已保存配置里能提前测速的节点（按配置顺序，去重，最多 [max] 个）。配置读不懂时返回空。
List<MuseProbeTarget> museProbeTargets(String raw, {int max = museFirstProbeMax}) {
  if (raw.trim().isEmpty) return const [];
  try {
    final j = jsonDecode(raw);
    if (j is! Map) return const [];
    final all = [...((j['outbounds'] as List?) ?? const []), ...((j['endpoints'] as List?) ?? const [])].whereType<Map>();
    final out = <MuseProbeTarget>[];
    final seen = <String>{};
    for (final o in all) {
      final type = '${o['type'] ?? ''}'.toLowerCase();
      if (_notNodes.contains(type) || _udpOnly.contains(type)) continue;
      final tag = '${o['tag'] ?? ''}';
      final host = '${o['server'] ?? ''}'.trim();
      final port = (o['server_port'] as num?)?.toInt() ?? 0;
      if (tag.isEmpty || host.isEmpty || port <= 0 || port > 65535 || !seen.add(tag)) continue;
      out.add((tag: tag, host: host, port: port));
      if (out.length >= max) break;
    }
    return out;
  } catch (_) {
    return const [];
  }
}

/// 量到的结果里最快的节点（同样快取配置里靠前的）；一个都没量通返回 null。
String? museFastestPick(List<MuseProbeTarget> targets, Map<String, int> ms) {
  String? best;
  var bestMs = 1 << 30;
  for (final t in targets) {
    final v = ms[t.tag];
    if (v == null || v < 0) continue;
    if (v < bestMs) {
      best = t.tag;
      bestMs = v;
    }
  }
  return best;
}

/// 测速进行中的文字。
String museFastestProgress(int done, int total) => '正在测速 $done / $total…';

/// 测完后的说明（一句中文）。
String museFastestSummary({required int total, required int ok, String? best, int? bestMs}) {
  if (total == 0) return '这个订阅的节点没法提前测速，连接后会自动选最快的';
  if (best == null) return '$total 个节点都没有响应，可以先连接试试，或检查网络 / 更新订阅';
  return '已选最快：$best（${bestMs}ms，$ok / $total 个有响应）';
}
