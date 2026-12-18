// 穿云 1.35.2 #1 - 「更新规则」：下载内置规则集的新版，逐个校验后原子替换本机副本（<baseDir>/rule-sets，内核的
// initial_path）；失败的恢复成随应用提供的内置版。只在用户点按，或启动后（每天最多一次）跑一次；没有计时器、不轮询。
// 已连接时经本地代理端口下载，未连接时直连。规则见 logic/rule_set_update.dart。
// Part of 穿云 (GPLv3).

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:hiddify/features/muse/data/bundled_rule_sets.dart';
import 'package:hiddify/features/muse/logic/rule_set_update.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

/// 一次下载的回答：304 = 没变（[bytes] 为空）。
typedef MuseRuleSetFetch = Future<({int status, Uint8List bytes, String etag})> Function(String url, {String? etag});

/// 偏好里的两个键（与 MusePrefs 同名，MusePrefs 用它们做界面监听）。
const museRuleSetUpdatesKey = 'muse_rule_set_updates';
const museRuleSetLastCheckKey = 'muse_rule_set_last_check';

abstract final class MuseRuleSetUpdater {
  static Future<MuseRuleSetUpdateResult>? _running;

  /// 启动时的自动检查开关：Windows 冒烟（CHUANYUN_SMOKE_CONTROL）与 Android e2e 构建（test_driver/muse_e2e.dart 置 false）
  /// 里不跑，免得测试中途换规则；「更新规则」按钮不受影响。
  static bool autoCheck = !Platform.environment.containsKey('CHUANYUN_SMOKE_CONTROL');

  /// 正在更新时再点不会再开一次，返回同一个结果。
  static Future<MuseRuleSetUpdateResult> run({
    required String baseDir,
    required SharedPreferences prefs,
    MuseRuleSetFetch? fetch,
    AssetBundle? bundle,
    int? proxyPort,
    DateTime? now,
    Iterable<String>? names,
  }) =>
      _running ??= _run(
        baseDir: baseDir,
        prefs: prefs,
        fetch: fetch ?? museHttpRuleSetFetch(proxyPort: proxyPort),
        bundle: bundle ?? rootBundle,
        now: now ?? DateTime.now(),
        names: (names ?? museBundledRuleSets).toList(),
      ).whenComplete(() => _running = null);

  /// 启动时调用：今天查过就什么都不做（返回 null）。
  static Future<MuseRuleSetUpdateResult?> runIfDue({
    required String baseDir,
    required SharedPreferences prefs,
    MuseRuleSetFetch? fetch,
    AssetBundle? bundle,
    int? proxyPort,
    DateTime? now,
  }) async {
    final at = now ?? DateTime.now();
    if (!autoCheck) return null;
    if (!museRuleSetCheckDue(prefs.getString(museRuleSetLastCheckKey), at)) return null;
    return run(baseDir: baseDir, prefs: prefs, fetch: fetch, bundle: bundle, proxyPort: proxyPort, now: at);
  }

  static Future<MuseRuleSetUpdateResult> _run({
    required String baseDir,
    required SharedPreferences prefs,
    required MuseRuleSetFetch fetch,
    required AssetBundle bundle,
    required DateTime now,
    required List<String> names,
  }) async {
    var updates = MuseRuleSetUpdates.parse(prefs.getString(museRuleSetUpdatesKey) ?? '{}');
    final dir = Directory(p.join(baseDir, 'rule-sets'));
    await dir.create(recursive: true);
    final updated = <String>[], unchanged = <String>[], reverted = <String, String>{};
    for (final name in names) {
      final bundled = await _bundled(bundle, name);
      final file = File(p.join(dir.path, '$name.srs'));
      try {
        final r = await fetch(museRuleSetSourceUrl(name), etag: updates.entries[name]?.etag);
        if (r.status == 304) {
          unchanged.add(name);
          continue;
        }
        if (r.status != 200) throw MuseRuleSetUpdateError('下载失败（HTTP ${r.status}）');
        final bad = museValidateRuleSet(r.bytes, bundledSize: bundled?.length);
        if (bad != null) throw MuseRuleSetUpdateError(bad);
        if (file.existsSync() && _same(file.readAsBytesSync(), r.bytes)) {
          unchanged.add(name);
          updates = updates.entries.containsKey(name) ? updates.withUpdated(name, updates.entries[name]!.v, r.etag) : updates;
          continue;
        }
        if (bundled != null && _same(bundled, r.bytes)) {
          // 与内置版一样：写回内置版即可，不必让内核换地址
          await _writeAtomic(file, bundled);
          updates = updates.without(name);
          unchanged.add(name);
          continue;
        }
        await _writeAtomic(file, r.bytes);
        updates = updates.withUpdated(name, museRuleSetStamp(now), r.etag);
        updated.add(name);
      } catch (e) {
        reverted[name] = e is MuseRuleSetUpdateError ? e.message : '下载失败';
        // 退回内置版：本机副本换回随应用提供的那份，交给内核的地址恢复原样
        if (bundled != null) {
          try {
            if (!file.existsSync() || !_same(file.readAsBytesSync(), bundled)) await _writeAtomic(file, bundled);
          } catch (_) {}
        }
        updates = updates.without(name);
      }
    }
    await prefs.setString(museRuleSetUpdatesKey, updates.encode());
    await prefs.setString(museRuleSetLastCheckKey, now.toIso8601String());
    return MuseRuleSetUpdateResult(updated: updated, unchanged: unchanged, reverted: reverted);
  }

  static Future<Uint8List?> _bundled(AssetBundle bundle, String name) async {
    try {
      final d = await bundle.load('assets/rule-sets/$name.srs');
      return d.buffer.asUint8List(d.offsetInBytes, d.lengthInBytes);
    } catch (_) {
      return null;
    }
  }

  static bool _same(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// 先写临时文件再改名：写到一半断电也不会留下半个规则集。
  static Future<void> _writeAtomic(File file, List<int> bytes) async {
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(file.path);
  }
}

class MuseRuleSetUpdateError implements Exception {
  const MuseRuleSetUpdateError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// 真实下载：已连接时经本地代理端口，否则直连；每个文件最多 30 秒。
MuseRuleSetFetch museHttpRuleSetFetch({int? proxyPort}) => (url, {etag}) async {
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 10)
        ..findProxy = ((_) => proxyPort == null ? 'DIRECT' : 'PROXY 127.0.0.1:$proxyPort');
      try {
        final req = await client.getUrl(Uri.parse(url)).timeout(const Duration(seconds: 15));
        if (etag != null && etag.isNotEmpty) req.headers.set(HttpHeaders.ifNoneMatchHeader, etag);
        final res = await req.close().timeout(const Duration(seconds: 15));
        if (res.statusCode == 304) {
          await res.drain<void>();
          return (status: 304, bytes: Uint8List(0), etag: etag ?? '');
        }
        final b = BytesBuilder(copy: false);
        await for (final chunk in res.timeout(const Duration(seconds: 30))) {
          b.add(chunk);
          if (b.length > museRuleSetMaxBytes) break;
        }
        return (status: res.statusCode, bytes: b.takeBytes(), etag: res.headers.value(HttpHeaders.etagHeader) ?? '');
      } finally {
        client.close(force: true);
      }
    };
