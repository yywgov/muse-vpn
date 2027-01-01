// 穿云 1.3.0 - 首页 dashboard tiles: which tiles exist, their order and which are hidden
// (pure logic, unit-tested). Saved as comma lists in Preferences.museHomeTileOrder / museHomeTilesHidden.
// Part of 穿云 (GPLv3).

import 'package:hiddify/features/muse/widget/muse_tokens.dart';

enum MuseHomeTile {
  speed('speed', '网速'),
  traffic('traffic', '本次流量'),
  remaining('remaining', '剩余流量'),
  expiry('expiry', '到期'),
  exit('exit', '出口 IP'),
  // 1.44.0：「去广告」小块随功能移除；存过的 adblock 键读时丢掉（museParseTileOrder / museParseHiddenTiles）
  // 1.6.0 C4: dashboard cards (hidden by default; added from 编辑首页)
  services('services', '服务状态'),
  groups('groups', '分组'),
  connections('connections', '连接统计'),
  lanIp('lanip', '内网 IP'),
  memory('memory', '内存'),
  // Windows: 系统代理 / TUN in one tap
  // 1.20.3：原「网络接管」，与 设置 › 网络 ›「运行模式」统一
  takeover('takeover', '接管方式'),
  // 穿云 1.4.0 (Windows only): 网速 + 本次流量 in one tile
  flow('flow', '流量');

  const MuseHomeTile(this.key, this.title);

  final String key;
  final String title;

  static MuseHomeTile? fromKey(String key) => values.where((e) => e.key == key.trim()).firstOrNull;
}

/// The tiles that are saved / edited (流量 is derived on Windows from 网速 + 本次流量).
final museStoredTiles = [
  for (final t in MuseHomeTile.values)
    if (t != MuseHomeTile.flow) t,
];

/// The saved order, completed: unknown keys and duplicates dropped, tiles missing from the saved
/// list (new in a later version) appended in their default order.
List<MuseHomeTile> museParseTileOrder(String raw) {
  final out = <MuseHomeTile>[];
  for (final part in raw.split(',')) {
    final t = MuseHomeTile.fromKey(part);
    if (t != null && !out.contains(t)) out.add(t);
  }
  for (final t in MuseHomeTile.values) {
    if (t == MuseHomeTile.flow) continue; // derived, never stored
    if (!out.contains(t)) out.add(t);
  }
  out.remove(MuseHomeTile.flow);
  return out;
}

String museTileOrderToRaw(List<MuseHomeTile> order) => order.map((e) => e.key).join(',');

Set<MuseHomeTile> museParseHiddenTiles(String raw) =>
    {for (final part in raw.split(',')) ?MuseHomeTile.fromKey(part)}..remove(MuseHomeTile.flow);

String museHiddenTilesToRaw(Set<MuseHomeTile> hidden) =>
    MuseHomeTile.values.where(hidden.contains).map((e) => e.key).join(',');

/// [tile] moved one place towards the start ([by] = -1) or the end ([by] = 1) of [order].
List<MuseHomeTile> museMoveTile(List<MuseHomeTile> order, MuseHomeTile tile, int by) {
  final list = [...order];
  final from = list.indexOf(tile);
  if (from < 0) return list;
  final to = (from + by).clamp(0, list.length - 1);
  if (to == from) return list;
  list
    ..removeAt(from)
    ..insert(to, tile);
  return list;
}

/// [order] with [tile] moved to [to] (drag and drop).
List<MuseHomeTile> museMoveTileTo(List<MuseHomeTile> order, MuseHomeTile tile, int to) {
  final list = [...order]..remove(tile);
  list.insert(to.clamp(0, list.length), tile);
  return list;
}

Set<MuseHomeTile> museToggleHiddenTile(Set<MuseHomeTile> hidden, MuseHomeTile tile) =>
    hidden.contains(tile) ? ({...hidden}..remove(tile)) : {...hidden, tile};

/// The tiles 首页 shows, in order: not hidden by the user, and with something to show
/// ([hasData] false = e.g. a subscription that reports no traffic cap).
List<MuseHomeTile> museVisibleTiles(
  List<MuseHomeTile> order,
  Set<MuseHomeTile> hidden, {
  required bool Function(MuseHomeTile) hasData,
}) => [
  for (final t in order)
    if (!hidden.contains(t) && hasData(t)) t,
];

/// Grid columns for a content width. 1.6.0: 2 up to 860 dp, 4 above (fixed columns of the
/// dashboard).
int museTileColumns(double width) {
  if (width >= MuseBreak.dashFour) return 4;
  return 2;
}

/// 1.6.0 C4: tiles added in 1.6.0 start hidden (so a dashboard looks as before an update).
const museNewTiles16 = {
  MuseHomeTile.services,
  MuseHomeTile.groups,
  MuseHomeTile.connections,
  MuseHomeTile.lanIp,
  MuseHomeTile.memory,
  MuseHomeTile.takeover,
};

/// 1.6.0 C4: [raw] hidden list with the 1.6.0 tiles added (the 1→2 preference migration).
String museHideNewTiles16(String raw) => museHiddenTilesToRaw({...museParseHiddenTiles(raw), ...museNewTiles16});

/// 1.6.0 C4: tiles that only make sense on one platform.
bool museTileOnPlatform(MuseHomeTile t, {required bool windows}) => t != MuseHomeTile.takeover || windows;

/// 1.6.0 C4: drag [from] → [to] (ReorderableListView indexes) in the editor's [shown] list (the
/// tiles of this platform); tiles of other platforms keep their place at the end.
List<MuseHomeTile> museReorderShownTiles(List<MuseHomeTile> order, List<MuseHomeTile> shown, int from, int to) {
  if (from < 0 || from >= shown.length) return order;
  final moved = museMoveTileTo(shown, shown[from], to > from ? to - 1 : to);
  return [
    ...moved,
    for (final t in order)
      if (!shown.contains(t)) t,
  ];
}

/// 1.4.0 (Windows): 网速 and 本次流量 become one 「流量」 tile where the first of them was.
List<MuseHomeTile> museMergeFlowTiles(List<MuseHomeTile> tiles) {
  final i = tiles.indexWhere((t) => t == MuseHomeTile.speed || t == MuseHomeTile.traffic);
  if (i < 0) return tiles;
  final out = [
    for (final t in tiles)
      if (t != MuseHomeTile.speed && t != MuseHomeTile.traffic) t,
  ];
  out.insert(i.clamp(0, out.length), MuseHomeTile.flow);
  return out;
}

/// 1.4.0: columns for [count] tiles at [width] so no row is left with a lone tile: the widest
/// column count that divides the tiles evenly, else the one that fills the last row best
/// (the last row's tiles then stretch to the full width).
int museTileColumnsFor(double width, int count, {double textScale = 1, double gap = 12}) {
  var max = museTileColumns(width);
  // 1.5.0: each tile keeps room for its number at the current text size (320 px + 2× text
  // ends up as one column instead of two squeezed ones)
  while (max > 1 && (width - gap * (max - 1)) / max < museTileMinWidth * textScale) {
    max--;
  }
  if (max == 1) return 1;
  if (count <= 0) return max;
  if (count <= max) return count == 1 ? max.clamp(1, 2) : count;
  var best = 2;
  var bestScore = -1.0;
  for (var c = max; c >= 2; c--) {
    final rest = count % c;
    // an even split scores best, then the fullest last row; wider wins a tie
    final score = rest == 0 ? 2.0 : rest / c;
    if (score > bestScore) {
      best = c;
      bestScore = score;
    }
  }
  return best;
}

/// 1.5.0: narrowest a tile may get at 1× text (scaled with the text size).
/// 1.40.0 全局去小字：120 → 140——卡片里的字不再缩成小字，320 宽这类窄屏改一列（360 宽起仍两列）
const museTileMinWidth = 140.0;

/// Rows of tile indexes for [count] tiles in [columns] columns (the last row may be shorter;
/// its tiles stretch).
List<List<int>> museTileRows(int count, int columns) {
  final rows = <List<int>>[];
  for (var i = 0; i < count; i += columns) {
    rows.add([for (var j = i; j < count && j < i + columns; j++) j]);
  }
  return rows;
}

/// 「2.4 MB/s」: one decimal below 100, none above (stable width). 1.45.0: adaptive down to B/s, so a
/// trickle shows 「110 B/s」 rather than 「0.1 KB/s」; exactly 0 stays 「0 KB/s」.
String museSpeedText(int bytesPerSecond) {
  if (bytesPerSecond > 0 && bytesPerSecond < 1000) return '$bytesPerSecond B/s';
  const units = ['KB/s', 'MB/s', 'GB/s'];
  var v = bytesPerSecond <= 0 ? 0.0 : bytesPerSecond / 1024;
  var i = 0;
  while (v >= 1000 && i < units.length - 1) {
    v /= 1024;
    i++;
  }
  if (v == 0) return '0 KB/s';
  final n = v >= 100 ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
  return '$n ${units[i]}';
}

/// 1.44.0：测试用的「现在」（只给到期天数用；为 null 时就是 DateTime.now()）。截图测试固定它，
/// 「到期 N 天」不再随运行日期变，golden 才能逐日稳定。正式运行从不设置。
DateTime Function()? museDebugNow;

/// 1.20.2: the day count the UI shows for an expiry, the same on 首页「到期」 and in the 订阅 sheet:
/// calendar days from today to the expiry date (the date shown under it), 0 on the day itself and
/// once expired. Before, 首页 floored hours (28) while the sheet rounded up (29) for the same plan.
/// Use [museDaysLeft] for thresholds.
int museDaysShown(DateTime expire, {DateTime? now}) {
  final at = now ?? museDebugNow?.call() ?? DateTime.now();
  if (!expire.isAfter(at)) return 0;
  final e = expire.toLocal();
  final n = at.toLocal();
  return DateTime.utc(e.year, e.month, e.day).difference(DateTime.utc(n.year, n.month, n.day)).inDays;
}

/// Days left until [expire] (0 on the last day, negative once expired).
int museDaysLeft(DateTime expire, {DateTime? now}) {
  final at = now ?? museDebugNow?.call() ?? DateTime.now();
  return expire.difference(at).inHours ~/ 24;
}
