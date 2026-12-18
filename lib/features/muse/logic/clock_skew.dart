// 穿云 1.35.2 系统时间偏差提醒：从已有请求（出口检测、出口详情等）的响应 Date 头取服务器时间，与本机时间比较，
// 偏差超过 90 秒就提示「手机时间不准，可能导致连不上」（证书、REALITY / TLS 握手都依赖时间）。不额外发请求。
// 纯逻辑 + 一个全局的最近读数（测试 v1352_hints_test）。
// Part of 穿云 (GPLv3).

import 'dart:io';

import 'package:flutter/foundation.dart';

/// 超过这么多就提醒
const museClockSkewLimit = Duration(seconds: 90);

const museClockSkewText = '手机时间不准，可能导致连不上';

/// 服务器时间 − 本机时间（正 = 本机慢）；Date 头读不出 = null。
Duration? museClockSkewOf(String? dateHeader, DateTime localNow) {
  if (dateHeader == null || dateHeader.trim().isEmpty) return null;
  try {
    final server = HttpDate.parse(dateHeader.trim());
    return server.difference(localNow.toUtc());
  } catch (_) {
    return null;
  }
}

/// 偏差是否大到要提醒（Date 头只到秒、再加上往返时间，所以门槛放在 90 秒）
bool museClockSkewWarn(Duration? skew) => skew != null && skew.abs() > museClockSkewLimit;

/// 「快了 3 分钟」/「慢了 2 小时」
String museClockSkewDetail(Duration skew) {
  final ahead = skew.isNegative; // 本机比服务器快
  final a = skew.abs();
  final amount = a.inDays >= 1
      ? '${a.inDays} 天'
      : a.inHours >= 1
      ? '${a.inHours} 小时'
      : a.inMinutes >= 1
      ? '${a.inMinutes} 分钟'
      : '${a.inSeconds} 秒';
  return '比网络时间${ahead ? '快' : '慢'}了约 $amount';
}

/// 最近一次读到的偏差（null = 还没有读数）；界面监听它。两次读数都超限才算（单次读数可能来自缓存的旧响应）。
final museClockSkewNotifier = ValueNotifier<Duration?>(null);
Duration? _lastSkew;

/// 记下一个响应的 Date 头。
void museNoteServerDate(String? dateHeader, {DateTime? now}) {
  final skew = museClockSkewOf(dateHeader, now ?? DateTime.now());
  if (skew == null) return;
  final prev = _lastSkew;
  _lastSkew = skew;
  if (!museClockSkewWarn(skew)) {
    museClockSkewNotifier.value = skew;
    return;
  }
  // 连着两次都偏、且方向一致才提醒
  if (prev != null && museClockSkewWarn(prev) && prev.isNegative == skew.isNegative) museClockSkewNotifier.value = skew;
}

@visibleForTesting
void museResetClockSkew() {
  _lastSkew = null;
  museClockSkewNotifier.value = null;
}
