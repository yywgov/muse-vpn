// 穿云 1.35.1 需求 18：断网自动恢复（Android；Windows 由连接守护 connection_keeper 负责）。
// 网络变化（Wi‑Fi 连上 / 断开事件，ChuanyunWifiWatch）后等几秒查一次能否上网；不通就重连，
// 有限次退避（5 s / 15 s / 45 s 后再查），用完就停——事件触发、不轮询，不改内核标准行为。
// 跟「智能保持连接」开关走；用户自己断开（startedByUser = false）时什么都不做。
// Part of 穿云 (GPLv3).

import 'dart:async';

import 'package:hiddify/core/preferences/general_preferences.dart';
import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/muse/data/chuanyun_platform.dart';
import 'package:hiddify/features/muse/desktop/wifi_mode.dart';
import 'package:hiddify/features/muse/home/reachability.dart';
import 'package:hiddify/features/muse/logic/speed_tools.dart';
import 'package:hiddify/utils/platform_utils.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// 查能否上网、重连（测试可覆盖）
class MuseNetRecoverActions {
  const MuseNetRecoverActions({required this.reachable, required this.reconnect});
  final Future<bool> Function() reachable;
  final Future<void> Function() reconnect;
}

final museNetRecoverActionsProvider = Provider<MuseNetRecoverActions>(
  (ref) => MuseNetRecoverActions(
    reachable: () async {
      await ref.read(museReachProvider.notifier).check();
      return ref.read(museReachProvider) == MuseReach.ok;
    },
    reconnect: () async {
      unawaited(ChuanyunPlatform.recordDisconnect('智能保持连接 · 网络变化后无法上网，自动重连'));
      await ref.read(connectionNotifierProvider.notifier).restartAfterWatchdog();
    },
  ),
);

/// 只在 Android 上开（测试可覆盖）
final museNetRecoverEnabledProvider = Provider<bool>((ref) => PlatformUtils.isAndroid);

/// 重连计划（测试可覆盖时间）
final museNetRecoveryPlanProvider = Provider<MuseNetRecovery>((ref) => MuseNetRecovery());

final museNetRecoverProvider = Provider<void>((ref) {
  if (!ref.watch(museNetRecoverEnabledProvider)) return;
  if (!ref.watch(Preferences.museKeepAlive)) return;
  final plan = ref.watch(museNetRecoveryPlanProvider);
  Timer? pending;
  var busy = false;
  bool live() => ref.read(serviceRunningProvider) && ref.read(Preferences.startedByUser);

  Future<void> check() async {
    if (busy || !live()) return;
    busy = true;
    try {
      final actions = ref.read(museNetRecoverActionsProvider);
      if (await actions.reachable()) {
        plan.reset();
        return;
      }
      if (!live()) return;
      final wait = plan.onUnreachable();
      if (wait == null) return; // 次数用完：等下一次网络变化
      await actions.reconnect();
      pending?.cancel();
      pending = Timer(wait, check);
    } catch (_) {
      // 下一次网络变化再试
    } finally {
      busy = false;
    }
  }

  final sub = ref.read(museWifiEventsProvider).listen((_) {
    if (!live()) return;
    plan.reset();
    pending?.cancel();
    pending = Timer(plan.settle, check);
  }, onError: (_) {});
  ref.onDispose(() {
    pending?.cancel();
    unawaited(sub.cancel());
  });
});
