// 穿云 1.18.0 P6 - 动效档位（1.25.0 固定标准档、删去设置项，仍跟随系统「移除动画」与 Android 省电模式）。
// 省电模式由 Kotlin ChuanyunPowerWatch 推送（动态注册 ACTION_POWER_SAVE_MODE_CHANGED，只在订阅时注册，
// 不轮询）；只有选「跟随系统」时才订阅。系统「移除动画」在界面里读（museMotionLevel）。
// Part of 穿云 (GPLv3).

import 'package:flutter/services.dart';
import 'package:hiddify/features/muse/widget/muse_motion.dart';
import 'package:hiddify/utils/platform_utils.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const musePowerChannel = 'com.chuanyun.app/power';

/// Android：省电模式开关事件（订阅时先推一次当前值）；其他平台没有；测试可覆盖。
final musePowerSaveEventsProvider = Provider<Stream<Object?>>((ref) {
  if (!PlatformUtils.isAndroid) return const Stream.empty();
  return const EventChannel(musePowerChannel).receiveBroadcastStream();
});

/// 1.25.0：动效固定「标准」档，设置项已删（用户 2026-12-11）；仍跟随系统「移除动画」（→ 关闭）与 Android
/// 省电模式（→ 精简），即原来的「跟随系统」。旧版本存下的档位（muse_motion_level）不再读，等于迁移成标准。
final museMotionChoiceProvider = Provider<MuseMotionChoice>((ref) => MuseMotionChoice.auto);

/// 省电模式是否开启；手动选了档位时不订阅（系统广播接收器也随之注销）。
final musePowerSaveProvider = StreamProvider<bool>((ref) {
  if (ref.watch(museMotionChoiceProvider) != MuseMotionChoice.auto) return Stream.value(false);
  return ref.watch(musePowerSaveEventsProvider).map((e) => e == true || e == 'on');
});

/// 应用层档位（不含系统「移除动画」，那个由界面的 MediaQuery 决定）。
final museAppMotionLevelProvider = Provider<MuseMotionLevel>((ref) {
  final choice = ref.watch(museMotionChoiceProvider);
  final powerSave = ref.watch(musePowerSaveProvider).valueOrNull ?? false;
  return museResolveMotionLevel(choice: choice, systemDisable: false, powerSave: powerSave);
});

/// 1.22.0 玻璃：系统省电是否开着。「跟随系统」沿用 [musePowerSaveProvider]；手动选「标准」时玻璃也要知道省电
/// （省电时折射退回静态毛玻璃），所以这时单独订阅同一个系统广播（事件推送，不轮询）；精简 / 关闭档玻璃
/// 本来就不折射，不订阅。
final museGlassPowerSaveProvider = StreamProvider<bool>((ref) {
  final choice = ref.watch(museMotionChoiceProvider);
  if (choice == MuseMotionChoice.auto) return Stream.value(ref.watch(musePowerSaveProvider).valueOrNull ?? false);
  if (choice != MuseMotionChoice.standard) return Stream.value(false);
  return ref.watch(musePowerSaveEventsProvider).map((e) => e == true || e == 'on');
});
