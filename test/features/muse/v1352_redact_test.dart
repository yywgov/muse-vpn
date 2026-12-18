// 穿云 1.35.2 #3：日志、诊断报告、崩溃记录、复制日志里不出现订阅地址、节点密码 / UUID、完整 IP。
// 一份带满各种秘密的样本走过每个出口（日志页复制 / 导出、app.log 落盘、断开记录、崩溃记录的存储与导出、
// 首页「复制日志」、诊断报告），出口文本里一个秘密都不能剩。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/logger/logger_setup.dart';
import 'package:hiddify/core/logger/sinks/file_sink.dart';
import 'package:hiddify/features/muse/data/crash_recorder.dart';
import 'package:hiddify/features/muse/local_api/local_api_client.dart';
import 'package:hiddify/features/muse/logic/health_tools.dart';
import 'package:hiddify/features/muse/logic/redact.dart';
import 'package:hiddify/features/muse/logs/logs_page.dart';
import 'package:logging/logging.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 每条：样本里的一段原文 + 不得在出口出现的秘密片段。
const _secrets = <String>[
  'sub.example-airport.com/api/v1/client/subscribe?token=8f3c2b1a9d',
  '8f3c2b1a9d',
  'Zm9vYmFyOnNlY3JldA',
  'b831381d-6324-4d53-ad4f-8cda48b30811',
  'S3cr3tPass!',
  'hy2-p4ss',
  'wgPriv+KEY=',
  'psk-7788',
  '203.0.113.45',
  '198.51.100.7',
  '2001:db8:85a3::8a2e:370:7334',
  '2400:cb00:2049:1::a29f:1804',
  'clash%3A%2F%2Finstall',
  'https%3A%2F%2Fsub.example.org%2Fx%3Ftoken%3Dzz99',
  'zz99',
  'abc-pass-cn',
];

const _sample = '''
订阅更新失败：GET https://sub.example-airport.com/api/v1/client/subscribe?token=8f3c2b1a9d 超时
导入 clash://install-config?url=https%3A%2F%2Fsub.example.org%2Fx%3Ftoken%3Dzz99&name=a
节点 ss://Zm9vYmFyOnNlY3JldA@203.0.113.45:8388#HK
vless://b831381d-6324-4d53-ad4f-8cda48b30811@198.51.100.7:443?security=reality#JP
{"type":"trojan","server":"203.0.113.45","server_port":443,"password":"S3cr3tPass!"}
{"type":"vmess","uuid":"b831381d-6324-4d53-ad4f-8cda48b30811"}
hysteria2 auth_str=hy2-p4ss obfs-password=hy2-p4ss
wireguard private-key: wgPriv+KEY= pre-shared-key: psk-7788
dial tcp [2001:db8:85a3::8a2e:370:7334]:443: i/o timeout; dns 2400:cb00:2049:1::a29f:1804
本地端口 127.0.0.1:2334 正常
节点密码：abc-pass-cn
用户 b831381d-6324-4d53-ad4f-8cda48b30811 鉴权失败
''';

void _clean(String out, String where) {
  for (final s in _secrets) {
    expect(out.contains(s), isFalse, reason: '$where 里还有「$s」：\n$out');
  }
}

void main() {
  test('museRedact：订阅地址、各协议链接、密码 / UUID、完整 IPv4 / IPv6 全部去掉；本机回环保留', () {
    final out = museRedact(_sample);
    _clean(out, 'museRedact');
    expect(out, contains('127.0.0.1:2334'));
    expect(out, contains('https://***'));
    expect(out, contains('clash://***'));
    expect(out, contains('<uuid>'));
    // 已脱敏的文本再脱敏不变
    expect(museRedact(out), out);
  });

  test('日志页复制 / 导出（museLogExportText）', () {
    final lines = [for (final l in _sample.trim().split('\n')) MuseLogLine('error', l, DateTime(2026, 12, 18))];
    _clean(museLogExportText(lines), '日志页导出');
  });

  test('首页「复制日志」（museHealthLogText）即使来源没脱敏也兜底', () {
    _clean(museHealthLogText(version: '1.35.2', system: 'android', serviceLog: _sample, appLog: _sample), '复制日志');
  });

  test('崩溃记录：存进本机的就是脱敏后的，导出同样干净', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    MuseCrashRecorder.attach(prefs);
    MuseCrashRecorder.record(StateError(_sample), StackTrace.fromString('#0 f ($_sample)'));
    final raw = prefs.getString(MuseCrashRecorder.key) ?? '';
    expect(raw, isNotEmpty);
    _clean(raw, '崩溃记录（存储）');
    _clean(MuseCrashRecorder.exportText(prefs), '崩溃记录（导出）');
  });

  test('app.log 落盘前脱敏', () async {
    final dir = Directory.systemTemp.createTempSync('muse_redact');
    final path = '${dir.path}/app.log';
    openLogFile(path);
    logSetFileEnabled(true);
    Logger.root.level = Level.ALL;
    Logger('test').severe(_sample);
    logMarkLine('标记 $_sample');
    await Future<void>.delayed(Duration.zero);
    logSetFileEnabled(false);
    final text = File(path).readAsStringSync();
    expect(text, contains('[ERROR] [test]'));
    _clean(text, 'app.log');
    dir.deleteSync(recursive: true);
  });

  test('出口代码都经过脱敏（诊断报告、断开记录、崩溃记录、复制日志）', () {
    final diag = File('lib/features/muse/data/diagnostics.dart').readAsStringSync();
    expect(diag, contains('return museRedact(b.toString());'));
    expect(diag, contains('museRedact(await _build(ref))'));
    expect(diag, contains('writeAsString(museRedact(text))'));
    expect(File('lib/features/muse/data/chuanyun_platform.dart').readAsStringSync(), contains('final reason = museRedact(rawReason);'));
    expect(File('lib/core/logger/logger_setup.dart').readAsStringSync(), contains('writeLogLine(museRedact(formatRecord(r)))'));
    expect(File('lib/features/muse/data/crash_recorder.dart').readAsStringSync(), contains("museRedact('\$error'), museRedact("));
    final health = File('lib/features/muse/home/health_banner.dart').readAsStringSync();
    expect(health, contains('serviceLog: museRedact(await MuseHealth.serviceLog())'));
    // 诊断页「复制日志」「反馈问题」只用脱敏后的文本
    final sheet = File('lib/features/muse/settings/diagnose_sheet.dart').readAsStringSync();
    expect(RegExp(r'Clipboard\.setData').allMatches(sheet).length, 2);
    expect(sheet, contains('await MuseDiagnostics.redactedText(ref)'));
  });
}
