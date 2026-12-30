// 穿云 1.42.0 - 按流量类别选出口：AI / 流媒体 / 游戏 / 国内 四类，每类可以「跟随规则」（默认，和以前一样）、
// 选一个地区，国内还可以选「直连」。选地区时穿云在该地区的节点里挑延迟最低的一个并记住（不加测速、不加定时器），
// 用内核已有的「指定节点」（muse-node-rules）把这一类的网站 / 应用送到那个节点。
//
// 内核限制（muse-core 不改）：内核只认「指定某个节点」，不能做「某地区里自动最快」的独立分组，所以挑中的节点
// 失效时不会自动换到同地区的另一个，需要在类别里点「重挑」；该地区一个节点都没有时这一类回到跟随规则。
// 类别规则排在用户自己的「指定节点」之后，同一网站以用户手动指定的为准。
// Part of 穿云 (GPLv3).

import 'dart:convert';

import 'package:hiddify/features/muse/logic/gemini_route.dart' show museGeminiDomains, museGeminiPackages;
import 'package:hiddify/features/muse/logic/rules_tools.dart' show MuseNodeRule;

enum MuseTrafficCategory { ai, stream, game, cn }

/// 「直连」（只给国内这一类）。
const museCategoryDirect = 'direct';

/// 内核里直连出站的 tag（muse-core builder.go OutboundDirectTag）。
const museCoreDirectTag = 'direct';

extension MuseTrafficCategoryText on MuseTrafficCategory {
  String get key => name;

  String get label => switch (this) {
    MuseTrafficCategory.ai => 'AI',
    MuseTrafficCategory.stream => '流媒体',
    MuseTrafficCategory.game => '游戏',
    MuseTrafficCategory.cn => '国内',
  };

  String get hint => switch (this) {
    MuseTrafficCategory.ai => 'ChatGPT、Claude、Gemini（含 Google 全家）等',
    MuseTrafficCategory.stream => 'YouTube、Netflix、Disney+、Spotify 等',
    MuseTrafficCategory.game => 'Steam、Epic、PlayStation、Xbox、Nintendo 等',
    MuseTrafficCategory.cn => '国内常用网站，可选直连或回国节点',
  };

  /// 这一类可不可以选「直连」。
  bool get allowsDirect => this == MuseTrafficCategory.cn;

  /// 域名后缀（含子域名）。
  List<String> get domains => switch (this) {
    MuseTrafficCategory.ai => const [
      'openai.com',
      'chatgpt.com',
      'oaistatic.com',
      'oaiusercontent.com',
      'anthropic.com',
      'claude.ai',
      'claude.com',
      'perplexity.ai',
      'x.ai',
      'grok.com',
      'mistral.ai',
      ...museGeminiDomains,
    ],
    MuseTrafficCategory.stream => const [
      'youtube.com',
      'youtu.be',
      'googlevideo.com',
      'ytimg.com',
      'netflix.com',
      'netflix.net',
      'nflxvideo.net',
      'nflximg.net',
      'nflxext.com',
      'nflxso.net',
      'disneyplus.com',
      'disney-plus.net',
      'dssott.com',
      'bamgrid.com',
      'max.com',
      'hbomax.com',
      'primevideo.com',
      'aiv-cdn.net',
      'hulu.com',
      'spotify.com',
      'scdn.co',
      'twitch.tv',
      'ttvnw.net',
      'tiktok.com',
      'tiktokv.com',
      'tiktokcdn.com',
    ],
    MuseTrafficCategory.game => const [
      'steampowered.com',
      'steamcommunity.com',
      'steamstatic.com',
      'steamcontent.com',
      'steamserver.net',
      'epicgames.com',
      'epicgames.dev',
      'playstation.com',
      'playstation.net',
      'xbox.com',
      'xboxlive.com',
      'nintendo.com',
      'nintendo.net',
      'ea.com',
      'battle.net',
      'blizzard.com',
      'riotgames.com',
      'ubisoft.com',
      'rockstargames.com',
    ],
    MuseTrafficCategory.cn => const [
      'cn',
      'qq.com',
      'baidu.com',
      'bdstatic.com',
      'taobao.com',
      'tmall.com',
      'alicdn.com',
      'alipay.com',
      'aliyun.com',
      'jd.com',
      'bilibili.com',
      'hdslb.com',
      'weibo.com',
      '163.com',
      '126.net',
      'douyin.com',
      'zhihu.com',
      'xiaohongshu.com',
      'meituan.com',
      'pinduoduo.com',
      'ctrip.com',
    ],
  };

  /// 安卓应用包名（分应用流量也跟着这一类走）。
  List<String> get packages => switch (this) {
    MuseTrafficCategory.ai => const ['com.openai.chatgpt', 'com.anthropic.claude', ...museGeminiPackages],
    MuseTrafficCategory.stream => const [
      'com.google.android.youtube',
      'com.netflix.mediaclient',
      'com.disney.disneyplus',
      'com.spotify.music',
      'tv.twitch.android.app',
    ],
    MuseTrafficCategory.game => const ['com.valvesoftware.android.steam.community'],
    MuseTrafficCategory.cn => const [],
  };
}

/// 一类的选择：[region] '' = 跟随规则，'direct' = 直连，否则地区代码（US / HK …）；[node] = 挑中的节点 tag。
class MuseCategoryChoice {
  const MuseCategoryChoice({this.region = '', this.node = ''});

  final String region;
  final String node;

  bool get follows => region.isEmpty;
  bool get isDirect => region == museCategoryDirect;

  Map<String, String> toJson() => {'region': region, if (node.isNotEmpty) 'node': node};

  @override
  bool operator ==(Object other) => other is MuseCategoryChoice && other.region == region && other.node == node;

  @override
  int get hashCode => Object.hash(region, node);
}

Map<MuseTrafficCategory, MuseCategoryChoice> museParseCategoryExits(String raw) {
  try {
    final j = jsonDecode(raw);
    if (j is! Map) return const {};
    final out = <MuseTrafficCategory, MuseCategoryChoice>{};
    for (final c in MuseTrafficCategory.values) {
      final v = j[c.key];
      if (v is! Map) continue;
      final region = '${v['region'] ?? ''}'.trim();
      if (region.isEmpty) continue;
      if (region == museCategoryDirect && !c.allowsDirect) continue;
      out[c] = MuseCategoryChoice(region: region, node: '${v['node'] ?? ''}'.trim());
    }
    return out;
  } catch (_) {
    return const {};
  }
}

String museCategoryExitsToRaw(Map<MuseTrafficCategory, MuseCategoryChoice> m) =>
    jsonEncode({for (final e in m.entries) if (!e.value.follows) e.key.key: e.value.toJson()});

/// 一个候选节点：tag、显示名、地区（null = 认不出）、延迟（毫秒，≤0 = 没测或超时）。
typedef MuseExitCandidate = ({String tag, String name, String? region, int delay});

/// 在 [region] 的节点里挑一个：有延迟的取最低，都没测过取列表里第一个；该地区没有节点返回 null。
MuseExitCandidate? musePickCategoryNode(List<MuseExitCandidate> nodes, String region) {
  final inRegion = [for (final n in nodes) if (n.region == region) n];
  if (inRegion.isEmpty) return null;
  final tested = [for (final n in inRegion) if (n.delay > 0) n]..sort((a, b) => a.delay.compareTo(b.delay));
  return tested.isNotEmpty ? tested.first : inRegion.first;
}

/// 选地区（或直连 / 跟随规则）后要存的选择。地区里没有节点时返回跟随规则（调用方提示用户）。
MuseCategoryChoice museChooseCategoryExit(List<MuseExitCandidate> nodes, String region) {
  if (region.isEmpty) return const MuseCategoryChoice();
  if (region == museCategoryDirect) return const MuseCategoryChoice(region: museCategoryDirect);
  final n = musePickCategoryNode(nodes, region);
  return n == null ? const MuseCategoryChoice() : MuseCategoryChoice(region: region, node: n.tag);
}

/// 发给内核的规则（排在用户「指定节点」之后）。[android] 时带包名；没有挑中节点的地区选择跳过。
/// 用户「指定节点」里已经写了的网站不重复（以用户手动指定的为准）。
List<MuseNodeRule> museCategoryNodeRules(
  Map<MuseTrafficCategory, MuseCategoryChoice> choices, {
  bool android = false,
  List<MuseNodeRule> userRules = const [],
}) {
  final taken = {for (final r in userRules) ...r.domains.map((d) => d.toLowerCase())};
  final takenPkgs = {for (final r in userRules) ...r.packages};
  final out = <MuseNodeRule>[];
  final used = <String>{};
  for (final c in MuseTrafficCategory.values) {
    final ch = choices[c];
    if (ch == null || ch.follows) continue;
    final node = ch.isDirect ? museCoreDirectTag : ch.node;
    if (node.isEmpty) continue;
    final domains = [for (final d in c.domains) if (!taken.contains(d) && used.add(d)) d];
    final pkgs = android ? [for (final p in c.packages) if (!takenPkgs.contains(p) && used.add('pkg:$p')) p] : const <String>[];
    final r = MuseNodeRule(node: node, domains: domains, packages: pkgs);
    if (!r.isEmpty) out.add(r);
  }
  return out;
}

/// 类别那一行显示的当前选择。[nameOf] 把节点 tag 换成显示名（找不到返回 null）。
String museCategoryChoiceLabel(MuseCategoryChoice ch, {required String Function(String code) regionLabel, String? Function(String tag)? nameOf}) {
  if (ch.follows) return '跟随规则';
  if (ch.isDirect) return '直连';
  final name = ch.node.isEmpty ? null : nameOf?.call(ch.node);
  final r = regionLabel(ch.region);
  if (ch.node.isNotEmpty && nameOf != null && name == null) return '$r · 节点已不在，点此重挑';
  return name == null ? r : '$r · $name';
}

/// 节点页上那一行的概要：「AI 美国 · 流媒体 香港」；都跟随规则时说「都跟随规则」。
String museCategorySummary(Map<MuseTrafficCategory, MuseCategoryChoice> choices, {required String Function(String code) regionLabel}) {
  final parts = <String>[
    for (final c in MuseTrafficCategory.values)
      if (choices[c] case final ch? when !ch.follows) '${c.label} ${ch.isDirect ? '直连' : regionLabel(ch.region)}',
  ];
  return parts.isEmpty ? '都跟随规则' : parts.join(' · ');
}

/// 发给内核的全部「指定节点」：用户的在前，类别的在后。
List<Map<String, dynamic>> museAllNodeRules(List<MuseNodeRule> user, Map<MuseTrafficCategory, MuseCategoryChoice> choices, {bool android = false}) => [
  for (final r in user) r.toJson(),
  for (final r in museCategoryNodeRules(choices, android: android, userRules: user)) r.toJson(),
];
