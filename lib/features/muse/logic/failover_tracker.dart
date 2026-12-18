// 穿云 1.2 - 节点失效自动切换 (pure logic, unit-tested).
// A node the user picked by hand that fails [failThreshold] fresh url tests in a row is swapped
// for a stand-in; once it passes [recoverThreshold] fresh tests in a row the user's pick comes back.
// 1.11.0: the stand-in is the fastest working node of the same region (by flag / region code),
// else 自动最快, else the fastest working node of the group ([museFailoverTarget]).
// Part of 穿云, a fork of Hiddify (https://github.com/hiddify/hiddify-app), GPLv3.

import 'package:hiddify/features/muse/logic/node_history.dart' show MuseNodeQuality, museShouldSwitch;

class MuseNodeSample {
  const MuseNodeSample({required this.tag, required this.delay, required this.testedAt, this.isGroup = false, this.region});

  final String tag;

  /// 1.11.0: ISO region code ('us', 'jp', …; null = unknown)
  final String? region;

  /// url test delay in ms; 0 = not tested yet, >= [MuseFailoverTracker.maxDelay] = timed out
  final int delay;

  /// when the delay was measured (any monotonic number: ms since epoch)
  final int testedAt;
  final bool isGroup;
}

class MuseFailoverTracker {
  MuseFailoverTracker({this.failThreshold = 2, this.recoverThreshold = 2});

  static const maxDelay = 65000;
  final int failThreshold;
  final int recoverThreshold;

  /// the node the user picked, while [standIn] stands in for it
  String? failedFrom;

  /// 1.11.0: what was switched to (a node of the same region, 自动最快 or the fastest node)
  String? standIn;

  /// 1.35.2：上一次用过的替补（粘性：下次失效时它若仍可用且没被明显超过就还用它）
  String? lastStandIn;
  int _fails = 0;
  int _oks = 0;
  final Map<String, int> _seen = {};

  bool get active => failedFrom != null;

  static bool isValid(int delay) => delay > 0 && delay < maxDelay;

  bool _fresh(MuseNodeSample s) {
    if (s.testedAt == 0 || s.delay == 0) return false;
    if (_seen[s.tag] == s.testedAt) return false;
    _seen[s.tag] = s.testedAt;
    return true;
  }

  /// Feed the main group's latest state; returns the tag to select, or null to leave it.
  /// 1.35.2：[quality] 给出时，替补按节点质量历史（近 7 天成功率 + 中位延迟 + 首字节）挑，而不只看这一次的延迟。
  String? update({required String selected, required List<MuseNodeSample> items, required String? autoTag, MuseNodeQuality Function(MuseNodeSample)? quality}) {
    MuseNodeSample? find(String? tag) => tag == null ? null : items.where((e) => e.tag == tag).firstOrNull;
    final from = failedFrom;
    if (from == null) {
      final current = find(selected);
      if (current == null || current.isGroup) {
        _fails = 0;
        return null;
      }
      if (_fresh(current)) {
        _fails = isValid(current.delay) ? 0 : _fails + 1;
      }
      if (_fails >= failThreshold) {
        final target = museFailoverTarget(failed: current, items: items, autoTag: autoTag, quality: quality, prefer: lastStandIn);
        if (target == null) return null; // nothing works either: stay (the count keeps going)
        _fails = 0;
        _oks = 0;
        failedFrom = selected;
        standIn = target;
        lastStandIn = target;
        return target;
      }
      return null;
    }
    // failover active
    if (selected == from) {
      // the user picked it again (or the group has not switched yet): stand down
      final s = find(from);
      if (s != null && isValid(s.delay)) _clear();
      return null;
    }
    if (selected != standIn) {
      // the user chose something else meanwhile
      _clear();
      return null;
    }
    final original = find(from);
    if (original == null) {
      _clear();
      return null;
    }
    if (_fresh(original)) {
      _oks = isValid(original.delay) ? _oks + 1 : 0;
    }
    if (_oks >= recoverThreshold) {
      _clear();
      return from;
    }
    return null;
  }

  void _clear() {
    failedFrom = null;
    standIn = null;
    _fails = 0;
    _oks = 0;
  }

  void reset() {
    _clear();
    _seen.clear();
  }
}

/// 1.11.0: where a failing [failed] node is switched to: the fastest node of its region that
/// passed its last test, else [autoTag] (自动最快), else the fastest working node; null = none.
/// 1.35.2：[quality] 给出时按质量排（不可靠的最后），否则按这次的延迟。
String? museFailoverTarget({
  required MuseNodeSample failed,
  required List<MuseNodeSample> items,
  required String? autoTag,
  MuseNodeQuality Function(MuseNodeSample)? quality,
  String? prefer,
}) {
  final working = [
    for (final e in items)
      if (!e.isGroup && e.tag != failed.tag && MuseFailoverTracker.isValid(e.delay)) e,
  ];
  if (quality == null) {
    working.sort((a, b) => a.delay.compareTo(b.delay));
  } else {
    final q = {for (final e in working) e.tag: quality(e)};
    working.sort((a, b) {
      final qa = q[a.tag]!, qb = q[b.tag]!;
      if (qa.unreliable != qb.unreliable) return qa.unreliable ? 1 : -1;
      return qa.score.compareTo(qb.score);
    });
  }
  // 1.35.2 粘性：上次用过的替补还能用、新的又没有明显更快，就还用它（不来回跳）
  if (quality != null && prefer != null) {
    final p = working.where((e) => e.tag == prefer).firstOrNull;
    final region = failed.region;
    final pool = region != null && region.isNotEmpty && working.any((e) => e.region == region)
        ? working.where((e) => e.region == region).toList()
        : working;
    final best = pool.firstOrNull;
    if (p != null && best != null && pool.contains(p) && !museShouldSwitch(current: quality(p), candidate: quality(best))) return p.tag;
  }
  final region = failed.region;
  if (region != null && region.isNotEmpty) {
    final same = working.where((e) => e.region == region).firstOrNull;
    if (same != null) return same.tag;
  }
  if (autoTag != null) return autoTag;
  return working.firstOrNull?.tag;
}

/// 穿云 1.2 - core watchdog (pure logic): [failThreshold] failed health pings in a row while
/// connected mean the core hung or died, and it gets restarted.
class MuseWatchdogCounter {
  MuseWatchdogCounter({this.failThreshold = 3, this.maxRestarts = 3, this.healthyAfter = 4});

  final int failThreshold;

  /// 1.35.1 需求 18：内核反复卡死时最多连着重启几次（之后等它恢复应答再说，不无限重启）
  final int maxRestarts;

  /// 连续几次应答正常，才把重启次数清零
  final int healthyAfter;

  int _fails = 0;
  int _restarts = 0;
  int _oks = 0;

  int get fails => _fails;
  int get restarts => _restarts;

  /// 1.35.1：第 n 次重启前要连续失败几次——3、6、12（退避），第一次与以前一样
  int get threshold => failThreshold << _restarts.clamp(0, 4);

  /// Returns true when the core should be restarted now.
  bool record({required bool ok}) {
    if (ok) {
      _fails = 0;
      if (++_oks >= healthyAfter) _restarts = 0;
      return false;
    }
    _oks = 0;
    _fails++;
    if (_fails >= threshold) {
      _fails = 0;
      if (_restarts >= maxRestarts) return false;
      _restarts++;
      return true;
    }
    return false;
  }
}
