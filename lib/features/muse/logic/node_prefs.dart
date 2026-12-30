// 穿云 1.2.8 - node list helpers (pure, unit-tested): 非节点条目过滤, 收藏置顶, 每个订阅记住上次的节点
// （去广告档位 1.44.0 移除）.
// Part of 穿云 (GPLv3).

import 'dart:convert';


// ---------------------------------------------------------------- 非节点条目

/// Words that mark a subscription's info line posing as a node
/// (「剩余流量：12 GB」「套餐到期：2026-12-01」「官网 xxx.com」…).
const museInfoNodeWords = [
  '剩余流量',
  '已用流量',
  '流量重置',
  '下次重置',
  '距离下次',
  '到期',
  '过期',
  '有效期',
  '官网',
  '网址',
  '套餐',
  '公告',
  '客服',
  '交流群',
  '续费',
  '最新地址',
  '发布页',
  'expire',
  'remaining',
  'traffic',
  'website',
];

/// Whether [name] is a subscription info line rather than a real node.
bool museIsInfoNode(String name) {
  final n = name.toLowerCase();
  return museInfoNodeWords.any(n.contains);
}

// ---------------------------------------------------------------- 收藏

/// Stored as one tag per line.
Set<String> museParseFavorites(String raw) => raw.split('\n').where((e) => e.isNotEmpty).toSet();

String museToggleFavorite(String raw, String tag) {
  final s = museParseFavorites(raw);
  if (!s.remove(tag)) s.add(tag);
  return s.join('\n');
}

/// Groups first (as they came), then favourites, then the rest; each part keeps [items]' order.
/// 1.6.0 #34: with [favoriteOrder] (the user's own order) favourites follow that order instead.
List<T> museFavoritesFirst<T>(
  List<T> items, {
  required bool Function(T) isGroup,
  required String Function(T) tag,
  required Set<String> favorites,
  List<String>? favoriteOrder,
}) {
  if (favorites.isEmpty) return items;
  final favs = items.where((e) => !isGroup(e) && favorites.contains(tag(e))).toList();
  if (favoriteOrder != null) {
    final rank = {for (final (i, t) in favoriteOrder.indexed) t: i};
    final orig = {for (final (i, e) in favs.indexed) tag(e): i};
    favs.sort((a, b) {
      final ra = rank[tag(a)] ?? (favoriteOrder.length + orig[tag(a)]!);
      final rb = rank[tag(b)] ?? (favoriteOrder.length + orig[tag(b)]!);
      return ra.compareTo(rb);
    });
  }
  return [
    ...items.where(isGroup),
    ...favs,
    ...items.where((e) => !isGroup(e) && !favorites.contains(tag(e))),
  ];
}

// ---------------------------------------------------------------- 每个订阅记住上次的节点

/// `{profileId: tag}` as JSON; anything unreadable is an empty map.
Map<String, String> museParseLastNodes(String raw) {
  try {
    final m = jsonDecode(raw);
    if (m is Map) return {for (final e in m.entries) '${e.key}': '${e.value}'};
  } catch (_) {}
  return {};
}

/// Remembers [tag] for [profileId]; keeps at most 50 subscriptions.
String museRememberNode(String raw, String profileId, String tag) {
  final m = museParseLastNodes(raw)
    ..remove(profileId)
    ..[profileId] = tag;
  final keep = m.entries.toList();
  final trimmed = keep.length > 50 ? keep.sublist(keep.length - 50) : keep;
  return jsonEncode({for (final e in trimmed) e.key: e.value});
}

/// The node to bring back for [profileId], or null when nothing is saved, it is already
/// selected, or the subscription no longer has it.
String? museNodeToRestore(String raw, String profileId, {required String selected, required Iterable<String> tags}) {
  final saved = museParseLastNodes(raw)[profileId];
  if (saved == null || saved == selected) return null;
  return tags.contains(saved) ? saved : null;
}

// 1.44.0：去广告（关 / 温和 / 强力）整项移除（用户要求），档位偏好由 MuseRemovedAdBlockV144Migration 清掉。
