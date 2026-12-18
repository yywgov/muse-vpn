// 穿云 1.35.1 需求 18（速度与稳定）的纯逻辑（测试 v1351_speed_test）：
//   * 冷启动：互不依赖的初始化步骤同时做（museBootParallel）；
//   * 连接耗时：等内核启动 / 端口打开的轮询间隔从 25 ms 起逐步放宽到 100 ms（museConnectPollDelay）；
//   * 测速并发：多选测速限定同时几个（musePool），不再一个接一个等；
//   * 断网恢复：网络变化（事件触发，不轮询）后查一次能否上网，不通就有限次退避重连（MuseNetRecovery）。
// 不改内核标准行为；不新增常驻定时器（v1351_speed_test 守住周期定时器的文件清单）。
// Part of 穿云 (GPLv3).

import 'dart:async';
import 'dart:math' as math;

/// 同时跑 [steps]（每步自己吞掉异常），全部结束才返回。
Future<void> museBootParallel(List<Future<void> Function()> steps) async {
  await Future.wait([
    for (final s in steps)
      Future<void>.sync(s).catchError((Object _) {}),
  ]);
}

/// 第 [attempt] 次（从 0 起）轮询前等多久：25、50、100、100… ms。
Duration museConnectPollDelay(int attempt) => Duration(milliseconds: math.min(100, 25 << math.min(attempt, 3)));

/// 多选测速同时几个
const museTestPoolSize = 4;

/// 对 [items] 逐个跑 [task]，最多同时 [size] 个；单个失败不影响其他。返回成功的个数。
Future<int> musePool<T>(Iterable<T> items, Future<void> Function(T item) task, {int size = museTestPoolSize}) async {
  final queue = items.toList();
  var next = 0;
  var ok = 0;
  Future<void> worker() async {
    while (next < queue.length) {
      final item = queue[next++];
      try {
        await task(item);
        ok++;
      } catch (_) {}
    }
  }

  await Future.wait([for (var i = 0; i < math.max(1, math.min(size, queue.length)); i++) worker()]);
  return ok;
}

/// 断网恢复：网络变化后等 [settle] 查一次；不通就重连，第 n 次重连后隔 [retryDelays][n] 再查；
/// 用完次数就停（不无限重试、不轮询），网络再次变化或查到能上网时从头算。
class MuseNetRecovery {
  MuseNetRecovery({this.settle = const Duration(seconds: 3), this.retryDelays = const [Duration(seconds: 5), Duration(seconds: 15), Duration(seconds: 45)]});

  final Duration settle;
  final List<Duration> retryDelays;
  int _restarts = 0;

  int get restarts => _restarts;

  /// 网络变了 / 查到能上网：从头算
  void reset() => _restarts = 0;

  /// 查到不通：返回重连之后隔多久再查；null = 次数用完，不再重连
  Duration? onUnreachable() {
    if (_restarts >= retryDelays.length) return null;
    return retryDelays[_restarts++];
  }
}
