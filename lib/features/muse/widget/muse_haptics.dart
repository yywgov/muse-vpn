// 穿云 1.23.0 N6 - 触感：连接成功 / 失败、分段控件与底栏切换、列表拖起与放下，共 6 处。
// 只在 Android / iOS 上振；跟随系统的触感开关（系统关了就不振，平台通道本身遵守系统设置），不新增设置项。
// 触感不是动效：动效「关闭」档和系统「移除动画」时也保留（它正是减动效时的替代反馈）。
// 没有计时器、没有帧开销。
// Part of 穿云 (GPLv3).

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hiddify/features/connection/model/connection_status.dart';

/// 触感的种类（每种对应一个系统触感）。
enum MuseHaptic {
  /// 连接成功：落地涟漪开始的那一帧（轻）
  connected,

  /// 连接失败（错误通知）
  failed,

  /// 分段控件、底栏切换、拖过一段（选择咔哒）
  selection,

  /// 列表长按拖起（中）
  lift,

  /// 列表放下（选择咔哒）
  drop,
}

/// 测试用：振过的触感（按顺序）。
@visibleForTesting
final museHapticLog = <MuseHaptic>[];

/// 这个平台振不振（只有手机）。
bool museHapticsSupported([TargetPlatform? platform]) =>
    switch (platform ?? defaultTargetPlatform) { TargetPlatform.android || TargetPlatform.iOS => true, _ => false };

/// 振一下 [kind]。电脑上什么也不做。
void museHaptic(MuseHaptic kind) {
  if (!museHapticsSupported()) return;
  museHapticLog.add(kind);
  switch (kind) {
    case MuseHaptic.connected:
      HapticFeedback.lightImpact();
    case MuseHaptic.failed:
      HapticFeedback.errorNotification();
    case MuseHaptic.lift:
      HapticFeedback.mediumImpact();
    case MuseHaptic.selection:
    case MuseHaptic.drop:
      HapticFeedback.selectionClick();
  }
}

/// 连接状态从 [prev] 变成 [next] 时要不要振「失败」：连接中 / 已连接 → 带失败原因的断开。
/// （「成功」由首页地图在落地那一帧振，见 MuseRouteMap。）
bool museIsConnectFailure(ConnectionStatus? prev, ConnectionStatus next) =>
    next is Disconnected && next.connectionFailure != null && (prev is Connecting || prev is Connected);
