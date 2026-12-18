// 穿云 1.35.2 低电量 / 省电模式：电量低于 20 % 或系统省电模式开着时，测速并发 4 → 2，出口检测只在用户点按时做。
// 只在用到时问一次（Android 走已有的 com.chuanyun.app/system 通道「battery_state」，Windows 用 GetSystemPowerStatus），
// 不注册监听、不轮询；省电模式的开关另有已有的事件推送（musePowerSaveProvider）。
// Part of 穿云 (GPLv3).

import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:hiddify/features/muse/data/chuanyun_platform.dart';
import 'package:hiddify/features/muse/data/motion_level.dart' show musePowerSaveProvider;
import 'package:hiddify/features/muse/home/home_data.dart' show museRunningProvider;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:win32/win32.dart' as win32;

/// 低电量线（百分比，严格小于才算低）
const museLowBatteryPercent = 20;

/// 正常 / 省电时测速同时几个
const museTestPoolNormal = 4;
const museTestPoolSaving = 2;

class MusePowerState {
  const MusePowerState({this.level, this.saver = false, this.charging = false});

  /// 电量百分比（null = 不知道，例如台式机）
  final int? level;

  /// 系统省电模式
  final bool saver;

  /// 正在充电（充电时电量低也不算省电）
  final bool charging;

  static const unknown = MusePowerState();

  /// 该省着用：省电模式，或没在充电且电量 < 20 %
  bool get low => saver || (!charging && level != null && level! < museLowBatteryPercent);

  /// 测速同时几个
  int get testPool => low ? museTestPoolSaving : museTestPoolNormal;

  /// 出口检测能否自动做（否则只在用户点按时做）
  bool get autoExitCheck => !low;
}

/// 测试可替换；null = 问系统。
MusePowerState? musePowerOverride;

/// 问一次当前电量与省电模式；问不到 = [MusePowerState.unknown]（不省电）。
Future<MusePowerState> musePowerState() async {
  final o = musePowerOverride;
  if (o != null) return o;
  try {
    if (Platform.isAndroid) {
      final m = await ChuanyunPlatform.batteryState();
      if (m == null) return MusePowerState.unknown;
      final level = (m['level'] as num?)?.toInt();
      return MusePowerState(
        level: level == null || level < 0 ? null : level,
        saver: m['saver'] == true,
        charging: m['charging'] == true,
      );
    }
    if (Platform.isWindows) return _windows();
  } catch (_) {}
  return MusePowerState.unknown;
}

MusePowerState _windows() {
  final p = calloc<win32.SYSTEM_POWER_STATUS>();
  try {
    if (win32.GetSystemPowerStatus(p) == 0) return MusePowerState.unknown;
    final s = p.ref;
    return museWindowsPowerFrom(
      acLineStatus: s.ACLineStatus,
      batteryFlag: s.BatteryFlag,
      batteryLifePercent: s.BatteryLifePercent,
      systemStatusFlag: s.SystemStatusFlag,
    );
  } finally {
    calloc.free(p);
  }
}

/// Windows：把 SYSTEM_POWER_STATUS 的四个字段换成 [MusePowerState]（纯函数，单元测试用模拟值覆盖）。
///   BatteryFlag 位标记：128 = 没有电池、255 = 不知道、8 = 正在充电；BatteryLifePercent 255 = 不知道；
///   SystemStatusFlag 1 = 节电模式开着；ACLineStatus 1 = 接着电源（0 = 没接，255 = 不知道）。
MusePowerState museWindowsPowerFrom({
  required int acLineStatus,
  required int batteryFlag,
  required int batteryLifePercent,
  required int systemStatusFlag,
}) {
  // BatteryFlag 是位标记：128 位（含 255）= 没有电池 / 不知道；8 = 正在充电
  final hasBattery = batteryFlag & 128 == 0 && batteryLifePercent <= 100;
  return MusePowerState(
    level: hasBattery ? batteryLifePercent : null,
    saver: systemStatusFlag == 1,
    charging: acLineStatus == 1 || (hasBattery && batteryFlag & 8 != 0),
  );
}

/// 首页出口卡：现在是否省电（连接状态变化、省电模式开关时重新问一次；不轮询）。
final museLowPowerProvider = FutureProvider<bool>((ref) async {
  ref.watch(museRunningProvider);
  ref.watch(musePowerSaveProvider);
  return (await musePowerState()).low;
});
