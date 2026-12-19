// 穿云 1.37.0 - 自动选出「Gemini 可用」的节点（纯逻辑，测试 v1370_gemini_test）。
// 只测美国和其他支持地区的节点（节点名认不出地区的也测，排在后面），美国优先、延迟低的优先，最多 [museGeminiPickMax] 个。
// 判定标准是 Gemini 页面有没有给出「地区不支持」（logic/svc_avail.dart），不是 generate_204 能不能通。
// 通过的节点记下来（节点卡上显示「Gemini 可用」），选的时候家宽 / 移动网络优先、机房最后，同类按延迟。
// Part of 穿云 (GPLv3).

import 'dart:convert';

import 'package:hiddify/features/muse/logic/exit_asn.dart';
import 'package:hiddify/features/muse/logic/svc_avail.dart';

/// 一次最多实测几个节点（逐个切换实测，每个约 5–15 秒）。
const museGeminiPickMax = 8;

class MuseGeminiCandidate {
  const MuseGeminiCandidate({required this.tag, this.region, this.delay = 0});

  final String tag;

  /// 节点名里的地区（两位代码；null = 认不出）
  final String? region;

  /// 最近一次延迟（0 = 未测，≥ 65535 = 超时）
  final int delay;
}

/// 要实测的节点：去掉不支持地区与测速超时的，美国优先，再按「认得出地区 → 延迟」排序。
List<MuseGeminiCandidate> museGeminiCandidates(List<MuseGeminiCandidate> nodes, {int max = museGeminiPickMax}) {
  final list = [
    for (final n in nodes)
      if (!(n.region != null && museAiUnsupported.contains(n.region)) && n.delay < 65535) n,
  ];
  int rank(MuseGeminiCandidate n) => n.region == 'US' ? 0 : (n.region != null ? 1 : 2);
  int d(MuseGeminiCandidate n) => n.delay <= 0 ? 99999 : n.delay;
  list.sort((a, b) {
    final r = rank(a).compareTo(rank(b));
    return r != 0 ? r : d(a).compareTo(d(b));
  });
  return list.take(max).toList();
}

/// 一个节点的实测结果。
class MuseGeminiTest {
  const MuseGeminiTest({required this.tag, required this.avail, this.kind = MuseNetKind.unknown, this.delay = 0, this.at});

  final String tag;
  final MuseAvail avail;
  final MuseNetKind kind;
  final int delay;
  final DateTime? at;

  bool get ok => avail == MuseAvail.ok;

  Map<String, Object?> toJson() => {'a': avail.name, 'k': kind.name, 'd': delay, 't': at?.millisecondsSinceEpoch};

  static MuseGeminiTest? fromJson(String tag, Object? j) {
    if (j is! Map) return null;
    final a = MuseAvail.values.where((e) => e.name == j['a']).firstOrNull;
    if (a == null) return null;
    return MuseGeminiTest(
      tag: tag,
      avail: a,
      kind: MuseNetKind.values.where((e) => e.name == j['k']).firstOrNull ?? MuseNetKind.unknown,
      delay: j['d'] is int ? j['d'] as int : 0,
      at: j['t'] is int ? DateTime.fromMillisecondsSinceEpoch(j['t'] as int) : null,
    );
  }
}

/// 选哪个：通过的里面家宽 / 移动网络 > 未知 > 机房，同类延迟低的优先。都没通过 = null。
MuseGeminiTest? museGeminiBest(List<MuseGeminiTest> tests) {
  final ok = tests.where((t) => t.ok).toList();
  if (ok.isEmpty) return null;
  int k(MuseGeminiTest t) => switch (t.kind) {
    MuseNetKind.residential || MuseNetKind.mobile => 0,
    MuseNetKind.unknown => 1,
    MuseNetKind.datacenter => 2,
  };
  int d(MuseGeminiTest t) => t.delay <= 0 ? 99999 : t.delay;
  ok.sort((a, b) {
    final c = k(a).compareTo(k(b));
    return c != 0 ? c : d(a).compareTo(d(b));
  });
  return ok.first;
}

/// 保存的实测结果（节点名 → 结果），节点卡据此显示「Gemini 可用」。
class MuseGeminiLabels {
  const MuseGeminiLabels(this.byTag);

  final Map<String, MuseGeminiTest> byTag;

  static MuseGeminiLabels parse(String raw) {
    try {
      final j = jsonDecode(raw);
      if (j is! Map) return const MuseGeminiLabels({});
      return MuseGeminiLabels({
        for (final e in j.entries)
          if (MuseGeminiTest.fromJson('${e.key}', e.value) case final t?) '${e.key}': t,
      });
    } catch (_) {
      return const MuseGeminiLabels({});
    }
  }

  bool okFor(String tag) => byTag[tag]?.ok ?? false;

  /// 记下新测的结果（同名覆盖），最多保留 [max] 个。
  MuseGeminiLabels merge(List<MuseGeminiTest> tests, {int max = 64}) {
    final next = {...byTag};
    for (final t in tests) {
      next.remove(t.tag);
      next[t.tag] = t;
    }
    final keys = next.keys.toList();
    return MuseGeminiLabels({for (final k in keys.skip(keys.length > max ? keys.length - max : 0)) k: next[k]!});
  }

  String toRaw() => jsonEncode({for (final e in byTag.entries) e.key: e.value.toJson()});
}

/// 节点卡上的标签文字（没测过 = null）。
String? museGeminiLabel(MuseGeminiTest? t) {
  if (t == null) return null;
  if (!t.ok) return 'Gemini ${t.avail.title}';
  return t.kind == MuseNetKind.unknown ? 'Gemini 可用' : 'Gemini 可用 · ${t.kind.title}';
}

/// 所有实测节点都没通过时的中文说明。
String museGeminiNoneText(List<MuseGeminiTest> tests) {
  if (tests.isEmpty) return '没有可以实测的节点：订阅里没有美国等支持地区的节点，或这些节点测速都超时。先更新订阅或测速后再试';
  final dc = tests.where((t) => t.kind == MuseNetKind.datacenter).length;
  final denied = tests.where((t) => t.avail == MuseAvail.denied).length;
  final unreachable = tests.where((t) => t.avail == MuseAvail.unreachable).length;
  final parts = <String>[
    '实测了 ${tests.length} 个节点，Gemini 都不可用。',
    if (unreachable == tests.length)
      '这些节点都连不上 Gemini，先确认节点本身能用（测速、换订阅）。'
    else ...[
      '可能是节点的 IP 被 Google 判定为不支持的地区，或被识别为机房 IP${dc > 0 ? '（其中 $dc 个是机房 IP）' : ''}${denied > 0 ? '，有 $denied 个被 Google 直接拒绝' : ''}，可以向节点提供方要家宽或「AI 解锁」的美国节点；',
      '也可能是 Google 账号本身的归属地区不支持，需要你自己在 Google 账号里申请把地区改到支持的国家。',
    ],
  ];
  return parts.join();
}
