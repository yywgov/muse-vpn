// 穿云 1.43.0 - 连接 › 域名排行：把进行中和已结束的连接按「主域名」合并，按流量从大到小。纯函数，不取数、不轮询。
// Part of 穿云 (GPLv3).

import 'package:hiddify/features/muse/local_api/local_api_client.dart';

/// 一个主域名的合计。
class MuseHostRank {
  const MuseHostRank({required this.domain, required this.count, required this.total});
  final String domain;
  final int count;
  final int total;
}

const _secondLevel = {'com', 'co', 'net', 'org', 'gov', 'edu', 'ac'};

/// `a.b.example.com` → `example.com`；`x.example.co.uk` → `example.co.uk`；IP 与单标签原样返回。
String museRegistrableDomain(String host) {
  final h = host.trim().toLowerCase();
  if (h.isEmpty) return '';
  if (h.contains(':') || RegExp(r'^\d+(\.\d+){3}$').hasMatch(h)) return h;
  final p = h.split('.');
  if (p.length <= 2) return h;
  final n = p.length;
  final keep = (p[n - 1].length == 2 && _secondLevel.contains(p[n - 2])) ? 3 : 2;
  return p.sublist(n - keep).join('.');
}

List<MuseHostRank> museHostRanking(Iterable<MuseConn> conns, {String query = ''}) {
  final q = query.trim().toLowerCase();
  final count = <String, int>{};
  final total = <String, int>{};
  for (final c in conns) {
    final d = museRegistrableDomain(c.host.isEmpty ? c.destination : c.host);
    if (d.isEmpty) continue;
    count[d] = (count[d] ?? 0) + 1;
    total[d] = (total[d] ?? 0) + c.total;
  }
  final out = [
    for (final e in total.entries)
      if (q.isEmpty || e.key.contains(q)) MuseHostRank(domain: e.key, count: count[e.key]!, total: e.value),
  ];
  out.sort((a, b) => b.total != a.total ? b.total.compareTo(a.total) : a.domain.compareTo(b.domain));
  return out;
}
