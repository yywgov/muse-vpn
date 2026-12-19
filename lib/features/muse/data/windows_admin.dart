// 穿云 Windows: TUN mode (wintun) only works when the app runs as administrator.
// The app defaults to 系统代理; TUN is offered as an option that relaunches 穿云 elevated.
// Part of 穿云, a fork of Hiddify (https://github.com/hiddify/hiddify-app), GPLv3.

import 'dart:io';

import 'package:hiddify/utils/custom_loggers.dart';
import 'package:hiddify/utils/platform_utils.dart';

abstract final class WindowsAdmin {
  static final _logger = infraLogger('WindowsAdmin');

  static bool _elevated = false;

  /// Whether this process runs elevated (Windows only; false elsewhere or before [detect]).
  static bool get isElevated => _elevated;

  /// Reads the process token's integrity level once at start-up ("High" = elevated).
  static Future<void> detect() async {
    // 1.36.0 (macOS)：TUN 增强模式要以 root 运行（输入管理员密码后重新打开）
    if (PlatformUtils.isMacOS) {
      try {
        final r = await Process.run('/usr/bin/id', ['-u']).timeout(const Duration(seconds: 5));
        _elevated = '${r.stdout}'.trim() == '0';
      } catch (_) {
        _elevated = false;
      }
      _logger.info('running as root: $_elevated');
      return;
    }
    if (!PlatformUtils.isWindows) return;
    try {
      final result = await Process.run('whoami', ['/groups']).timeout(const Duration(seconds: 5));
      // S-1-16-12288 = High Mandatory Level, S-1-16-16384 = System
      final out = result.stdout.toString();
      _elevated = out.contains('S-1-16-12288') || out.contains('S-1-16-16384');
    } catch (e) {
      _logger.warning('could not read the integrity level', e);
      _elevated = false;
    }
    _logger.info('running elevated: $_elevated');
  }

  /// 1.7.0 M3: starts a new copy of 穿云 a moment after this one quits (内核 switch). An elevated
  /// run starts the new copy through its own (elevated) PowerShell, so it stays elevated.
  static Future<bool> relaunch() async {
    if (!PlatformUtils.isWindows) return false;
    final exe = Platform.resolvedExecutable.replaceAll("'", "''");
    try {
      await Process.start(
        'powershell.exe',
        [
          '-NoProfile',
          '-NonInteractive',
          '-WindowStyle',
          'Hidden',
          '-Command',
          "Start-Sleep -Milliseconds 2500; Start-Process -FilePath '$exe'",
        ],
        mode: ProcessStartMode.detached,
      );
      return true;
    } catch (e) {
      _logger.warning('could not relaunch', e);
      return false;
    }
  }

  /// Starts a second, elevated copy of 穿云 (UAC prompt) a moment after this one quits.
  /// The caller quits the app right after; the delay lets the single-instance check pass.
  static Future<bool> relaunchElevated() async {
    if (PlatformUtils.isMacOS) return _relaunchElevatedMac();
    if (!PlatformUtils.isWindows) return false;
    final exe = Platform.resolvedExecutable.replaceAll("'", "''");
    try {
      await Process.start(
        'powershell.exe',
        [
          '-NoProfile',
          '-NonInteractive',
          '-WindowStyle',
          'Hidden',
          '-Command',
          "Start-Sleep -Milliseconds 2500; Start-Process -FilePath '$exe' -Verb RunAs",
        ],
        mode: ProcessStartMode.detached,
      );
      return true;
    } catch (e) {
      _logger.warning('could not relaunch elevated', e);
      return false;
    }
  }

  /// 1.36.0 (macOS)：系统弹出管理员密码框，通过后约 2 秒以 root 重新打开穿云（本进程随后退出）。
  /// 用户取消密码框时返回 false，什么都不改。
  static Future<bool> _relaunchElevatedMac() async {
    try {
      final r = await Process.run('/usr/bin/osascript', [
        '-e',
        museMacAdminAppleScript(Platform.resolvedExecutable, Platform.environment['HOME'] ?? ''),
      ]).timeout(const Duration(minutes: 5));
      if (r.exitCode != 0) _logger.info('administrator password not given: ${r.stderr}');
      return r.exitCode == 0;
    } catch (e) {
      _logger.warning('could not relaunch as root', e);
      return false;
    }
  }
}

/// 1.36.0 (macOS)：osascript 的「以管理员身份执行」脚本。HOME 保持当前用户的，数据目录（订阅、设置）不变。
String museMacAdminAppleScript(String exe, String home) {
  String sh(String s) => "'${s.replaceAll("'", r"'\''")}'";
  String as(String s) => s.replaceAll(r'\', r'\\').replaceAll('"', r'\"');
  final cmd = '(sleep 2; HOME=${sh(home)} ${sh(exe)} --tun-elevated >/dev/null 2>&1) >/dev/null 2>&1 &';
  return 'do shell script "${as(cmd)}" with prompt "${as(museMacAdminPrompt)}" with administrator privileges';
}

/// 系统密码框上的说明
const museMacAdminPrompt = '穿云要以管理员身份重新打开，用 TUN 增强模式接管所有应用的流量。';
