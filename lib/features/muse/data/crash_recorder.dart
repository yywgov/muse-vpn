// 穿云 1.4.1 - 崩溃记录: uncaught errors are kept on the device (the newest 30, stack traces cut
// short) for 诊断 › 导出崩溃记录, redacted. Nothing is uploaded.
// Part of 穿云 (GPLv3).

import 'package:flutter/foundation.dart';
import 'package:hiddify/core/logger/logger_setup.dart';
import 'package:hiddify/features/muse/data/muse_health.dart';
import 'package:hiddify/features/muse/logic/net_tools.dart';
import 'package:hiddify/features/muse/logic/redact.dart';
import 'package:hiddify/features/muse/logic/stats_tools.dart';
import 'package:shared_preferences/shared_preferences.dart';

abstract final class MuseCrashRecorder {
  static const key = 'muse_crash_log';
  static SharedPreferences? _prefs;
  static DateTime _lastWrite = DateTime.fromMillisecondsSinceEpoch(0);

  static void attach(SharedPreferences prefs) => _prefs = prefs;

  /// Records one error (at most one write per second, so an error loop can't hammer storage).
  static void record(Object error, StackTrace? stack) {
    final prefs = _prefs;
    if (prefs == null) return;
    final now = DateTime.now();
    if (now.difference(_lastWrite) < const Duration(seconds: 1)) return;
    _lastWrite = now;
    try {
      // 1.35.2 #3：存进本机的崩溃记录本身就脱敏（不只在导出时）
      final log = museAddCrash(museParseCrashes(prefs.getString(key) ?? ''), MuseCrash(now, museRedact('$error'), museRedact('${stack ?? ''}')));
      prefs.setString(key, museCrashesToRaw(log));
      // 1.13.0: 首页 shows 「上次异常」 next time (one line, no stack)
      MuseHealth.markAppCrash('界面异常：${museRedact('$error'.split('\n').first)}');
    } catch (_) {}
  }

  static void onFlutterError(FlutterErrorDetails d) => record(d.exception, d.stack);

  /// The crash log as text, redacted, newest first ('' = none).
  static String exportText(SharedPreferences prefs) {
    final log = museParseCrashes(prefs.getString(key) ?? '');
    if (log.isEmpty) return '';
    return [
      for (final c in log.reversed) '[${c.at.toIso8601String()}] ${museRedact(c.message)}\n${museRedact(c.stack)}',
    ].join('\n\n');
  }

  // 1.5.0 #15: the core's own log right before it stopped with an error
  static const coreTailKey = 'muse_core_tail';
  static const coreLoggers = {'core.core', 'core.service', 'core.config'};

  /// Keeps the newest 200 lines the core logged (redacted), with when and why, for 诊断.
  static void recordCoreTail(String reason) {
    final prefs = _prefs;
    if (prefs == null) return;
    try {
      final lines = museTailLines(logRing.records.where((r) => coreLoggers.contains(r.loggerName)).map(formatRecord));
      final text = '[${DateTime.now().toIso8601String()}] ${museRedact(reason)}\n${museRedact(lines.join('\n'))}';
      prefs.setString(coreTailKey, text);
    } catch (_) {}
  }

  static String coreTailText(SharedPreferences prefs) => prefs.getString(coreTailKey) ?? '';
}
