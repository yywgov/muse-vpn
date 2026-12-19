// 穿云 1.36.0 (macOS) - 系统代理模式下绝不让 Mac 断网。
//
// 系统代理模式由内核（sing-box 标准行为）用 networksetup 把各网络服务的 HTTP / HTTPS / SOCKS 代理
// 指向 127.0.0.1:<混合端口>，正常停止时内核自己关掉。穿云另外做三件事：
// - 每次连接前记下用户自己的代理设置（mac-proxy-backup.json），断开、连接失败后按原样放回；
// - 同时写一份还原脚本（mac-proxy-restore.sh），由一个守护进程在穿云退出时执行：守护进程只等
//   穿云给它的管道关闭（穿云退出、崩溃、被强制结束时系统都会关闭管道），不轮询、不常驻计时；
// - 启动时发现上次异常退出留下的代理还指向穿云，先还原再继续。
// 守护进程在穿云正常断开后什么也不做（还原脚本已删除）。
// Part of 穿云, a fork of Hiddify (https://github.com/hiddify/hiddify-app), GPLv3.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:hiddify/utils/custom_loggers.dart';
import 'package:hiddify/utils/platform_utils.dart';
import 'package:path/path.dart' as p;

/// 一个网络服务（Wi‑Fi、以太网…）上的一种代理。
class MuseMacProxy {
  const MuseMacProxy({required this.enabled, this.server = '', this.port = 0});

  final bool enabled;
  final String server;
  final int port;

  Map<String, Object> toJson() => {'enabled': enabled, 'server': server, 'port': port};

  static MuseMacProxy fromJson(Object? j) {
    if (j is! Map) return const MuseMacProxy(enabled: false);
    return MuseMacProxy(
      enabled: j['enabled'] == true,
      server: '${j['server'] ?? ''}',
      port: j['port'] is int ? j['port'] as int : int.tryParse('${j['port']}') ?? 0,
    );
  }

  bool pointsAt(int ourPort) => enabled && museMacIsLoopback(server) && port == ourPort;
}

/// networksetup 的三种代理：HTTP、HTTPS、SOCKS。
enum MuseMacProxyKind {
  web('webproxy'),
  secureWeb('securewebproxy'),
  socks('socksfirewallproxy');

  const MuseMacProxyKind(this.verb);

  final String verb;
}

bool museMacIsLoopback(String host) {
  final h = host.trim().toLowerCase();
  return h == '127.0.0.1' || h == 'localhost' || h == '::1';
}

/// `networksetup -listallnetworkservices` → 启用的服务名（第一行是说明，带 * 的是已停用的服务）。
List<String> museMacParseServices(String out) => [
  for (final line in const LineSplitter().convert(out).skip(1))
    if (line.trim().isNotEmpty && !line.startsWith('*')) line.trim(),
];

/// `networksetup -getwebproxy <服务>` 的输出：Enabled / Server / Port。
MuseMacProxy museMacParseProxy(String out) {
  String field(String name) {
    for (final line in const LineSplitter().convert(out)) {
      final i = line.indexOf(':');
      if (i > 0 && line.substring(0, i).trim().toLowerCase() == name) return line.substring(i + 1).trim();
    }
    return '';
  }

  return MuseMacProxy(
    enabled: field('enabled').toLowerCase() == 'yes',
    server: field('server'),
    port: int.tryParse(field('port')) ?? 0,
  );
}

/// `scutil --proxy` 的输出里 HTTP / HTTPS / SOCKS 是否有一个开着并指向 127.0.0.1:[port]。
bool museMacScutilPointsAtUs(String out, int port) {
  final kv = <String, String>{};
  for (final line in const LineSplitter().convert(out)) {
    final i = line.indexOf(':');
    if (i > 0) kv[line.substring(0, i).trim()] = line.substring(i + 1).trim();
  }
  for (final k in const ['HTTP', 'HTTPS', 'SOCKS']) {
    if (kv['${k}Enable'] == '1' && museMacIsLoopback(kv['${k}Proxy'] ?? '') && kv['${k}Port'] == '$port') return true;
  }
  return false;
}

String _q(String s) => "'${s.replaceAll("'", r"'\''")}'";

/// 把 [saved]（服务 → 种类 → 设置）放回去的 networksetup 命令。只在当前设置仍指向穿云
/// （或已被内核关掉）时才动，用户连接期间自己改成别的代理的不动。
List<List<String>> museMacRestoreCommands(Map<String, Map<MuseMacProxyKind, MuseMacProxy>> saved) => [
  for (final svc in saved.entries)
    for (final e in svc.value.entries)
      // 地址也放回原样（networksetup 设地址时会顺带打开，所以再按原来的开关设一次）
      if (e.value.server.isNotEmpty && e.value.port > 0) ...[
        ['-set${e.key.verb}', svc.key, e.value.server, '${e.value.port}'],
        ['-set${e.key.verb}state', svc.key, e.value.enabled ? 'on' : 'off'],
      ] else
        ['-set${e.key.verb}state', svc.key, 'off'],
];

/// 守护进程执行的还原脚本：系统代理仍指向 127.0.0.1:[port] 时按 [saved] 放回（没有备份时关掉）。
String museMacRestoreScript(Map<String, Map<MuseMacProxyKind, MuseMacProxy>> saved, int port) {
  final b = StringBuffer()
    ..writeln('#!/bin/sh')
    ..writeln('# 穿云：退出或崩溃后还原系统代理（穿云正常断开时会删掉本文件）')
    ..writeln('NS=/usr/sbin/networksetup')
    ..writeln('/usr/sbin/scutil --proxy | /usr/bin/grep -Eq "(HTTP|HTTPS|SOCKS)Port : $port\$" || exit 0');
  for (final c in museMacRestoreCommands(saved)) {
    b.writeln('\$NS ${c.map(_q).join(' ')} >/dev/null 2>&1');
  }
  return b.toString();
}

/// 守护进程：读到管道结束（穿云已退出）后，若还原脚本还在就执行它。
String museMacGuardScript(String restoreScript) =>
    'cat >/dev/null 2>&1; sleep 1; [ -f ${_q(restoreScript)} ] && /bin/sh ${_q(restoreScript)}; exit 0';

Map<String, Map<MuseMacProxyKind, MuseMacProxy>> museMacDecodeBackup(String text) {
  final out = <String, Map<MuseMacProxyKind, MuseMacProxy>>{};
  try {
    final j = jsonDecode(text);
    if (j is! Map) return out;
    for (final svc in j.entries) {
      final kinds = svc.value;
      if (kinds is! Map) continue;
      out['${svc.key}'] = {
        for (final k in MuseMacProxyKind.values)
          if (kinds.containsKey(k.name)) k: MuseMacProxy.fromJson(kinds[k.name]),
      };
    }
  } catch (_) {}
  return out;
}

String museMacEncodeBackup(Map<String, Map<MuseMacProxyKind, MuseMacProxy>> saved) => jsonEncode({
  for (final svc in saved.entries) svc.key: {for (final e in svc.value.entries) e.key.name: e.value.toJson()},
});

abstract final class MacProxyGuard {
  static final _logger = infraLogger('MacProxyGuard');
  static const _ns = '/usr/sbin/networksetup';

  /// <工作目录>/data（启动时设置）
  static String? stateDir;
  static int port = 12334;
  static Process? _guard;

  static bool get available => PlatformUtils.isMacOS && stateDir != null;
  static String get _backup => p.join(stateDir!, 'mac-proxy-backup.json');
  static String get _script => p.join(stateDir!, 'mac-proxy-restore.sh');

  static Future<String> _run(List<String> args) async {
    final r = await Process.run(_ns, args).timeout(const Duration(seconds: 8));
    return '${r.stdout}';
  }

  static Future<Map<String, Map<MuseMacProxyKind, MuseMacProxy>>> _readAll() async {
    final out = <String, Map<MuseMacProxyKind, MuseMacProxy>>{};
    for (final svc in museMacParseServices(await _run(['-listallnetworkservices']))) {
      out[svc] = {for (final k in MuseMacProxyKind.values) k: museMacParseProxy(await _run(['-get${k.verb}', svc]))};
    }
    return out;
  }

  /// 启动时（内核运行前）：上次被强制结束留下的代理先还原，再启动守护进程。
  static Future<void> startUp({required String dataDir, required int mixedPort}) async {
    if (!PlatformUtils.isMacOS) return;
    stateDir = dataDir;
    port = mixedPort;
    await restore('启动');
    await _startGuard();
  }

  static Future<void> _startGuard() async {
    if (!available || _guard != null) return;
    try {
      _guard = await Process.start('/bin/sh', ['-c', museMacGuardScript(_script)], mode: ProcessStartMode.detachedWithStdio);
      _logger.info('proxy guard started (port $port)');
    } catch (e) {
      _logger.warning('could not start the proxy guard', e);
    }
  }

  /// 连接前：记下用户自己的设置（指向穿云的不记），写好还原脚本。
  static Future<void> saveBeforeConnect(int mixedPort) async {
    if (!available) return;
    port = mixedPort;
    try {
      final now = await _readAll();
      final mine = {
        for (final svc in now.entries)
          svc.key: {
            for (final e in svc.value.entries) e.key: e.value.pointsAt(port) ? const MuseMacProxy(enabled: false) : e.value,
          },
      };
      final f = File(_backup);
      // 上次的备份还在（没正常断开）时保留它：那份才是用户自己的
      if (!f.existsSync()) await f.writeAsString(museMacEncodeBackup(mine));
      final saved = museMacDecodeBackup(await f.readAsString());
      await File(_script).writeAsString(museMacRestoreScript(saved, port));
      await _startGuard();
    } catch (e) {
      _logger.warning('could not save the proxy settings', e);
    }
  }

  /// 断开 / 失败后：把用户自己的设置放回（当前仍指向穿云或已被关掉的才动）。有改动时返回 true。
  static Future<bool> restore(String why) async {
    if (!available) return false;
    final f = File(_backup);
    var changed = false;
    try {
      final saved = f.existsSync() ? museMacDecodeBackup(await f.readAsString()) : const <String, Map<MuseMacProxyKind, MuseMacProxy>>{};
      final now = await _readAll();
      for (final svc in now.entries) {
        for (final e in svc.value.entries) {
          final cur = e.value;
          final want = saved[svc.key]?[e.key];
          if (cur.enabled && !cur.pointsAt(port)) continue; // 用户自己的代理，不动
          if (want == null) {
            if (cur.pointsAt(port)) {
              await _run(['-set${e.key.verb}state', svc.key, 'off']);
              changed = true;
            }
            continue;
          }
          if (want.enabled == cur.enabled && want.server == cur.server && want.port == cur.port) continue;
          for (final c in museMacRestoreCommands({svc.key: {e.key: want}})) {
            await _run(c);
          }
          changed = true;
        }
      }
      if (f.existsSync()) await f.delete();
      final s = File(_script);
      if (s.existsSync()) await s.delete();
      if (changed) _logger.info('system proxy restored ($why)');
    } catch (e) {
      _logger.warning('could not restore the proxy settings ($why)', e);
    }
    return changed;
  }

  /// 系统代理此刻是否指向穿云（读不到时 null）。
  static Future<bool?> pointsAtUsNow() async {
    try {
      final r = await Process.run('/usr/sbin/scutil', ['--proxy']).timeout(const Duration(seconds: 5));
      return museMacScutilPointsAtUs('${r.stdout}', port);
    } catch (_) {
      return null;
    }
  }
}
