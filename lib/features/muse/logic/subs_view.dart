// 穿云 1.38.0 - 订阅弹层改版用到的纯文字逻辑（可单测）：当前订阅卡的「已用」行、每行更新状态文字、
// 顶部「全部更新」的状态。
// Part of 穿云 (GPLv3).

import 'package:hiddify/features/muse/logic/node_order.dart' show museBytes, museUpdatedAgo;

/// 当前订阅大卡「剩 87 GB / 120 GB」下面的一行：「已用 33.0 GB · 28%」。总量未知（0）时返回 null。
String? museSubUsedLine({required int upload, required int download, required int total}) {
  if (total <= 0) return null;
  final used = (upload < 0 ? 0 : upload) + (download < 0 ? 0 : download);
  final pct = (used * 100 / total).clamp(0, 100);
  // 用了一点点也不显示「0%」，免得像没统计到
  final shown = used > 0 && pct < 1 ? '<1%' : '${pct.round()}%';
  return '已用 ${museBytes(used)} · $shown';
}

/// 一行订阅的更新状态：正在更新 > 上次更新失败 > 「3 小时前更新」。
String museSubUpdateState({required bool updating, required bool failed, required DateTime lastUpdate, required DateTime now}) {
  if (updating) return '正在更新…';
  if (failed) return '更新失败，可再试一次';
  return museUpdatedAgo(lastUpdate, now: now);
}

/// 顶部「全部更新」：有订阅在更新时不可再点，提示文字说还剩几个。
({bool enabled, String tooltip}) museSubsUpdateAllState({required int remotes, required int updating}) {
  if (updating > 0) return (enabled: false, tooltip: '正在更新 $updating / $remotes 个订阅');
  return (enabled: remotes > 0, tooltip: '更新全部订阅');
}
