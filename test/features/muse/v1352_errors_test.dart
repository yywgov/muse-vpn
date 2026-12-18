// 穿云 1.35.2 第 2 项：错误提示全部中文（映射层 logic/error_text.dart）。
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/model/failures.dart';
import 'package:hiddify/core/router/dialog/widgets/custom_alert_dialog.dart';
import 'package:hiddify/features/muse/logic/error_text.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

void main() {
  group('常见错误逐条映射', () {
    final cases = <Object, String>{
      // sing-box / Go
      'dial tcp 1.2.3.4:443: i/o timeout': '连接超时',
      'dial tcp 1.2.3.4:443: connect: connection refused': '服务器拒绝连接',
      'read tcp: connection reset by peer': '连接被中途切断',
      'lookup example.com: no such host': '域名解析失败',
      'x509: certificate signed by unknown authority': '证书校验失败',
      'x509: certificate has expired or is not yet valid': '系统时间不对',
      'listen tcp 127.0.0.1:2080: bind: address already in use': '本地端口被占用',
      'reality verification failed': 'REALITY 校验失败',
      'remote error: tls: handshake failure': '握手失败',
      'decode config: json: unknown field "foo"': '配置读取失败',
      'initialize outbound[3]: unknown outbound type': '节点配置有误',
      'start inbound/tun[tun-in]: open tun: operation not permitted': '没有权限',
      'start inbound/mixed[mixed-in]: listen failed': '本地入口启动失败',
      'context deadline exceeded': '连接超时',
      'network is unreachable': '网络不可达',
      'authentication failed, status code: 401': '需要验证（HTTP 401）',
      // Dart / 平台
      TimeoutException('x'): '连接超时',
      const SocketException('Failed host lookup: \'sub.example.com\''): '域名解析失败',
      const SocketException('Connection refused'): '服务器拒绝连接',
      const HandshakeException('Connection terminated during handshake'): '握手失败',
      const HttpException('Connection closed before full header was received'): '连接被中途切断',
      const FormatException('Unexpected character'): '内容格式不对',
      PlatformException(code: 'VPN_PERMISSION', message: 'vpn permission denied'): '没有权限',
      // HTTP
      'HTTP 403': '拒绝访问（HTTP 403）',
      'Http status error [404]': '找不到（HTTP 404）',
      'status code 503': '服务器出错（HTTP 503）',
      'statusCode: 429': '请求太频繁（HTTP 429）',
    };
    for (final MapEntry(:key, :value) in cases.entries) {
      test('$key → $value', () {
        final e = museErrorText(key);
        expect(e.title, value);
        expect(e.unknown, isFalse);
        expect(museHasEnglishSentence(e.line), isFalse, reason: e.line);
      });
    }

    test('认不出：未知错误 + 简短原文（可展开）', () {
      final e = museErrorText('something weird happened in the flux capacitor');
      expect(e.title, '未知错误');
      expect(e.unknown, isTrue);
      expect(e.raw, 'something weird happened in the flux capacitor');
      expect(museErrorText('x' * 1000).raw.length, lessThanOrEqualTo(museErrorRawMax + 1));
    });

    test('已经是中文的原样返回', () {
      expect(museErrorText('切换节点失败，请重试').title, '切换节点失败，请重试');
      expect(museUserText('已复制 IP'), '已复制 IP');
    });
  });

  group('界面文字', () {
    test('纯英文换成「标题：说明」；中文前缀只换后半句；认不出 = 未知错误', () {
      expect(museUserText('connection refused'), startsWith('服务器拒绝连接：'));
      expect(museUserText('复制失败：Bad state: No element found here'), '复制失败：未知错误');
      expect(museUserText('更新订阅失败：Connection timed out after 10 seconds'), '更新订阅失败：连接超时');
      expect(museUserText('foo bar baz'), '未知错误');
      // 用户自己的名字不动；非错误的认不出就原样
      expect(museUserText('「Tokyo Premium 01」连续测速失败，已自动切换到「HK Fast」'), '「Tokyo Premium 01」连续测速失败，已自动切换到「HK Fast」');
      expect(museUserText('已切换到：Tokyo Premium', error: false), '已切换到：Tokyo Premium');
      expect(museUserText('Tokyo Premium', error: false), 'Tokyo Premium');
    });

    test('弹窗：英文标题 / 正文换成中文，原文单独给出', () {
      final c = museChinesePair((type: '意外连接错误', message: 'dial tcp: i/o timeout'));
      expect(c.type, '意外连接错误');
      expect(c.message, startsWith('连接超时'));
      expect(c.raw, 'dial tcp: i/o timeout');
      final d = museChinesePair((type: '连接超时', message: '服务器没有回应\n\n详细信息：dial tcp: i/o timeout'));
      expect(d.message, '服务器没有回应');
      expect(d.raw, 'dial tcp: i/o timeout');
      final u = museChinesePair((type: 'Unexpected Failure', message: null));
      expect(u.type, '未知错误');
      expect(u.raw, 'Unexpected Failure');
      final z = museChinesePair((type: '缺少 VPN 权限', message: null));
      expect(z.raw, isEmpty);
    });

    test('ErrorPresenter：异常对象呈现成中文，原文在末尾', () {
      final t = AppLocale.zhCn.buildSync();
      final p = t.presentError(const SocketException('Connection refused'));
      expect(p.type, '服务器拒绝连接');
      expect(museHasEnglishSentence(p.type), isFalse);
      final u = t.presentError(StateError('flux capacitor overloaded badly'));
      expect(u.type, '未知错误');
      expect(t.presentShortError(TimeoutException('t')), '连接超时');
    });

    test('日志页摘要：错误 / 警告行给中文一句，其他不加', () {
      expect(museLogSummary('error', 'outbound/vless[a]: dial tcp: i/o timeout'), '连接超时');
      expect(museLogSummary('warning', 'weird thing nobody knows'), '未知错误');
      expect(museLogSummary('info', 'inbound connection from 127.0.0.1'), isNull);
      expect(museLogSummary('error', '已经是中文'), isNull);
    });
  });

  testWidgets('弹窗：中文标题正文，「查看原文」展开英文原文', (tester) async {
    final t = AppLocale.zhCn.buildSync();
    final container = ProviderContainer(overrides: [translationsProvider.overrideWith((ref) async => t)]);
    addTearDown(container.dispose);
    await tester.runAsync(() => container.read(translationsProvider.future));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: Scaffold(body: CustomAlertDialog.fromErr((type: '意外错误', message: 'dial tcp 1.2.3.4:443: connect: connection refused')))),
      ),
    );
    await tester.pump();
    expect(find.textContaining('服务器拒绝连接'), findsOneWidget);
    expect(find.byKey(const ValueKey('alert_raw')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('alert_raw_toggle')));
    await tester.pump();
    expect(find.byKey(const ValueKey('alert_raw')), findsOneWidget);
    expect(find.text('收起原文'), findsOneWidget);
  });
}
