// 穿云 1.35.2 节点质量历史（第 3 项）与首字节时间（第 4 项）的纯逻辑（测试 v1352_nodes_test）：
//   * 本机记下每个节点近 7 天的测速结果（成功 / 失败 + 延迟），算成功率与延迟中位数；
//   * 排序与自动选优用「有效延迟」：这次的延迟与历史中位数折中，再按成功率加罚；
//     近 7 天成功率不到一半、或首字节测试打不开的节点算「不可靠」，排在可用节点之后（超时节点之前）；
//   * 粘性：已经在用的节点，新节点要明显更快（有效延迟低 30 % 且至少 50 ms）才换，避免来回跳；
//   * 首字节时间：经节点取一个小文件，从发出请求到收到应答头的时间；打不开 = 失败。
// 只存在本机（偏好里一段 JSON），不上传。
// Part of 穿云 (GPLv3).

import 'dart:convert';
import 'dart:math' as math;

/// 历史保留多久
const museHistoryKeep = Duration(days: 7);

/// 每个节点最多记几次
const museHistoryPerNode = 60;

/// 最多记多少个节点（超出时丢掉最久没测的）
const museHistoryMaxNodes = 400;

/// 历史样本少于这个数时不参与评分（只看这次的延迟）
const museHistoryMinSamples = 3;

/// 成功率低于这个算不可靠（样本足够时）
const museUnreliableRate = 0.5;
const museUnreliableMinSamples = 4;

/// 粘性：新节点的有效延迟要低于当前的这个比例、且至少快这么多毫秒才换
const museStickyRatio = 0.7;
const museStickyMinGainMs = 50;

/// 首字节测试取的小文件（经节点；HEAD / GET 到应答头为止）
const museTtfbUrl = 'https://www.google.com/favicon.ico';
const museTtfbTimeoutMs = 5000;

/// 一次测速结果：[delay] > 0 = 成功，0 = 失败
class MuseNodeRecord {
  const MuseNodeRecord(this.at, this.delay);

  /// 毫秒时间戳
  final int at;
  final int delay;

  bool get ok => delay > 0;
}

class MuseNodeStats {
  const MuseNodeStats({required this.samples, required this.successes, required this.median});

  final int samples;
  final int successes;

  /// 成功那几次延迟的中位数（ms；没有成功 = 0）
  final int median;

  double get rate => samples == 0 ? 0 : successes / samples;

  /// 「近 7 天 95% · 中位 120 ms」
  String get label => samples == 0 ? '暂无记录' : '近 7 天成功 ${(rate * 100).round()}%${median > 0 ? ' · 中位 $median ms' : ''}';
}

int _median(List<int> xs) {
  if (xs.isEmpty) return 0;
  final s = [...xs]..sort();
  final m = s.length ~/ 2;
  return s.length.isOdd ? s[m] : ((s[m - 1] + s[m]) / 2).round();
}

/// 每节点的历史记录（tag → 按时间先后的结果）。
class MuseNodeHistory {
  MuseNodeHistory([Map<String, List<MuseNodeRecord>>? byTag]) : byTag = byTag ?? {};

  final Map<String, List<MuseNodeRecord>> byTag;

  static MuseNodeHistory parse(String raw) {
    if (raw.trim().isEmpty) return MuseNodeHistory();
    try {
      final j = jsonDecode(raw);
      if (j is! Map) return MuseNodeHistory();
      final out = <String, List<MuseNodeRecord>>{};
      for (final e in j.entries) {
        final v = e.value;
        if (e.key is! String || v is! List) continue;
        final list = <MuseNodeRecord>[];
        for (final r in v) {
          if (r is List && r.length == 2 && r[0] is int && r[1] is int) list.add(MuseNodeRecord(r[0] as int, r[1] as int));
        }
        if (list.isNotEmpty) out[e.key as String] = list;
      }
      return MuseNodeHistory(out);
    } catch (_) {
      return MuseNodeHistory();
    }
  }

  String toRaw() => jsonEncode({
    for (final e in byTag.entries) e.key: [for (final r in e.value) [r.at, r.delay]],
  });

  /// 记一次结果（同一时间戳的重复读数只记一次）；顺手丢掉 7 天前的和超量的。
  /// 返回 true = 有新记录。
  bool record(String tag, {required int at, required int delay, required DateTime now}) {
    final list = byTag.putIfAbsent(tag, () => []);
    if (list.any((r) => r.at == at)) return false;
    list.add(MuseNodeRecord(at, delay < 0 ? 0 : delay));
    list.sort((a, b) => a.at.compareTo(b.at));
    prune(now);
    return true;
  }

  void prune(DateTime now) {
    final cutoff = now.subtract(museHistoryKeep).millisecondsSinceEpoch;
    for (final tag in byTag.keys.toList()) {
      final list = byTag[tag]!..removeWhere((r) => r.at < cutoff);
      if (list.length > museHistoryPerNode) list.removeRange(0, list.length - museHistoryPerNode);
      if (list.isEmpty) byTag.remove(tag);
    }
    if (byTag.length > museHistoryMaxNodes) {
      final byLast = byTag.keys.toList()..sort((a, b) => byTag[a]!.last.at.compareTo(byTag[b]!.last.at));
      for (final t in byLast.take(byTag.length - museHistoryMaxNodes)) {
        byTag.remove(t);
      }
    }
  }

  /// 近 7 天的统计（没有记录 = null）
  MuseNodeStats? stats(String tag, DateTime now) {
    final cutoff = now.subtract(museHistoryKeep).millisecondsSinceEpoch;
    final list = [for (final r in byTag[tag] ?? const <MuseNodeRecord>[]) if (r.at >= cutoff) r];
    if (list.isEmpty) return null;
    final ok = [for (final r in list) if (r.ok) r.delay];
    return MuseNodeStats(samples: list.length, successes: ok.length, median: _median(ok));
  }
}

/// 一个节点的首字节测试结果
class MuseTtfb {
  const MuseTtfb({required this.ms, required this.at});

  /// 毫秒；0 = 打不开
  final int ms;
  final DateTime at;

  bool get failed => ms <= 0;

  String get label => failed ? '打不开' : '$ms ms';
}

/// 排序 / 选优用的质量：[score] 越小越好；[unreliable] = 排在可用节点之后。
class MuseNodeQuality {
  const MuseNodeQuality({required this.score, this.unreliable = false});

  final int score;
  final bool unreliable;
}

/// [delay]：这次的延迟（ms；[valid] = 这次成功）。[stats]：近 7 天历史。[ttfb]：首字节结果。
MuseNodeQuality museNodeQuality({required int delay, required bool valid, MuseNodeStats? stats, MuseTtfb? ttfb}) {
  final enough = stats != null && stats.samples >= museHistoryMinSamples;
  double base;
  if (valid && enough && stats.median > 0) {
    base = delay * 0.6 + stats.median * 0.4;
  } else if (valid) {
    base = delay.toDouble();
  } else if (enough && stats.median > 0) {
    base = stats.median.toDouble();
  } else {
    base = 65000;
  }
  if (enough) base = base / math.max(stats.rate, 0.2);
  if (ttfb != null && !ttfb.failed) base = math.max(base, ttfb.ms / 3);
  final unreliable =
      (ttfb?.failed ?? false) || (stats != null && stats.samples >= museUnreliableMinSamples && stats.rate < museUnreliableRate);
  return MuseNodeQuality(score: base.round(), unreliable: unreliable);
}

/// 粘性：从 [current]（正在用的）换到 [candidate] 值不值。当前不可用 / 不可靠时直接换。
bool museShouldSwitch({required MuseNodeQuality? current, required MuseNodeQuality candidate}) {
  if (candidate.unreliable) return false;
  if (current == null || current.unreliable) return true;
  return candidate.score <= current.score * museStickyRatio && current.score - candidate.score >= museStickyMinGainMs;
}

/// 从 [candidates] 里挑最好的，带粘性：[current] 还在候选里且没被明显超过就留着它。
String? museStickyPick(List<String> candidates, {String? current, required MuseNodeQuality Function(String tag) quality}) {
  if (candidates.isEmpty) return null;
  final ranked = [...candidates]..sort((a, b) {
    final qa = quality(a), qb = quality(b);
    if (qa.unreliable != qb.unreliable) return qa.unreliable ? 1 : -1;
    return qa.score.compareTo(qb.score);
  });
  final best = ranked.first;
  if (current == null || !candidates.contains(current) || current == best) return best;
  return museShouldSwitch(current: quality(current), candidate: quality(best)) ? best : current;
}
