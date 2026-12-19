// 穿云 1.37.0：去广告「温和」档补齐国内外主流广告 SDK 与统计、不误拦 App 必需的域名；两档说明写清局限；
// 「测试去广告」的判定（用本机假代理真走一遍 CONNECT）；设置入口。
// Part of 穿云 (GPLv3).

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/logic/ad_test.dart';
import 'package:hiddify/features/muse/logic/node_prefs.dart';

bool _blocks(String host) => museGentleBlocks(host);

/// 本机假代理：CONNECT 到 [blocked] 里的域名就像内核「拦截」一样回 200 后立刻关掉；其他域名回一段 HTTP。
Future<ServerSocket> _fakeProxy(Set<String> blocked) async {
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((s) {
    var buf = '';
    var tunnel = false;
    String? host;
    s.listen((data) {
      buf += latin1.decode(data);
      if (!tunnel && buf.contains('\r\n\r\n')) {
        host = RegExp(r'^CONNECT ([^:]+):').firstMatch(buf)?.group(1);
        s.add(latin1.encode('HTTP/1.1 200 Connection established\r\n\r\n'));
        tunnel = true;
        buf = '';
        if (blocked.contains(host)) s.destroy();
        return;
      }
      if (tunnel && buf.contains('\r\n\r\n')) {
        s.add(latin1.encode('HTTP/1.1 301 Moved\r\nContent-Length: 0\r\n\r\n'));
        unawaited(s.flush().then((_) => s.close()));
      }
    }, onError: (_) {});
  });
  return server;
}

void main() {
  group('温和档名单', () {
    test('覆盖要求的厂商：穿山甲、广点通、快手、百度、小米、OPPO、vivo、华为、友盟、AppsFlyer、Adjust 与海外主流广告网络', () {
      final want = <String, String>{
        '穿山甲': 'api-access.pangolin-sdk-toutiao.com',
        '穿山甲海外': 'api16-access-sg.pangle.io',
        '广点通': 'mi.gdt.qq.com',
        '广点通素材': 'pgdt.gtimg.cn',
        '快手': 'open.e.kuaishou.com',
        '快手联盟': 'api.adukwai.com',
        '百度': 'mobads.baidu.com',
        '百度统计': 'hm.baidu.com',
        '小米': 'api.ad.xiaomi.com',
        '小米统计': 'data.mistat.xiaomi.com',
        'OPPO': 'adx.ads.oppomobile.com',
        'vivo': 'adsdk.vivo.com.cn',
        '华为': 'adx-dra.op.hicloud.com',
        '友盟': 'alog.umeng.com',
        'AppsFlyer': 'launches.appsflyer.com',
        'AppsFlyer SDK': 'inapps.appsflyersdk.com',
        'Adjust': 'app.adjust.com',
        'Google 广告': 'googleads.g.doubleclick.net',
        'Firebase 统计': 'app-measurement.com',
        'Unity': 'unityads.unity3d.com',
        'Mintegral': 'net.rayjump.com',
      };
      for (final e in want.entries) {
        expect(_blocks(e.value), isTrue, reason: '${e.key} ${e.value}');
      }
    });

    test('不影响 App 正常使用：登录、推送、支付、内容、系统服务、深链接域名一个都不拦', () {
      for (final h in [
        'qq.com', 'weixin.qq.com', 'api.weixin.qq.com', 'wx.qlogo.cn', 'gtimg.cn', 'mat1.gtimg.com',
        'baidu.com', 'www.baidu.com', 'pan.baidu.com', 'xiaomi.com', 'account.xiaomi.com', 'api.io.mi.com', 'mi.com',
        'huawei.com', 'hicloud.com', 'push-api.cloud.huawei.com', 'oppomobile.com', 'heytapmobi.com', 'vivo.com.cn',
        'kuaishou.com', 'www.kuaishou.com', 'douyin.com', 'toutiao.com', 'snssdk.com', 'zijieapi.com', 'oceanengine.com',
        'umeng.com', 'msg.umeng.com', 'umengcloud.com', 'onelink.me', 'app.link', 'unity3d.com',
        'google.com', 'gemini.google.com', 'googleapis.com', 'gstatic.com', 'apple.com', 'icloud.com',
        'alipay.com', 'taobao.com', 'jd.com', 'meituan.com', 'facebook.com', 'twitter.com', 'tiktok.com', 'github.com',
      ]) {
        expect(_blocks(h), isFalse, reason: h);
      }
    });

    test('名单本身：小写、合法域名、不重复、不以点开头', () {
      expect(museGentleAdDomains.toSet().length, museGentleAdDomains.length);
      for (final d in museGentleAdDomains) {
        expect(d, d.toLowerCase());
        expect(RegExp(r'^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$').hasMatch(d), isTrue, reason: d);
      }
      expect(museGentleAdDomains.length, greaterThanOrEqualTo(85));
    });

    test('两档说明写清局限：同域名下的视频贴片广告、信息流广告去不掉', () {
      for (final l in [MuseAdBlockLevel.gentle, MuseAdBlockLevel.strong]) {
        expect(l.explain, contains('视频贴片广告'));
        expect(l.explain, contains('信息流广告'));
        expect(l.explain, contains('去不掉'));
      }
      expect(MuseAdBlockLevel.gentle.explain, contains('不影响 App 正常使用'));
      final routing = File('lib/features/muse/settings/routing_pages.dart').readAsStringSync();
      expect(routing, contains('subtitle: adLevel.explain,'));
    });
  });

  group('测试去广告', () {
    test('判定：有回应 = 放行；没回应就被关 = 已拦截；超时 = 无法判断', () {
      expect(museAdVerdict((bytes: 10, timedOut: false, error: false)), MuseAdProbe.allowed);
      expect(museAdVerdict((bytes: 0, timedOut: false, error: false)), MuseAdProbe.blocked);
      expect(museAdVerdict((bytes: 0, timedOut: false, error: true)), MuseAdProbe.blocked);
      expect(museAdVerdict((bytes: 0, timedOut: true, error: false)), MuseAdProbe.unknown);
    });

    test('测的广告域名都在温和档里，正常域名都不在', () {
      for (final h in museAdTestAds) {
        expect(museGentleBlocks(h), isTrue, reason: h);
      }
      for (final h in museAdTestNormal) {
        expect(museGentleBlocks(h), isFalse, reason: h);
      }
    });

    test('结论中文：拦截数、正常网站能否打开、未连接、关闭档', () {
      final rows = [
        for (final h in museAdTestAds) MuseAdTestRow(h, MuseAdProbe.blocked, ad: true),
        for (final h in museAdTestNormal) MuseAdTestRow(h, MuseAdProbe.allowed, ad: false),
      ];
      expect(museAdTestSummary(rows, level: '温和', connected: true), '广告域名拦截 5/5，正常网站都能打开');
      expect(rows.every((r) => r.expected), isTrue);
      final bad = [...rows.take(4), MuseAdTestRow(museAdTestAds.last, MuseAdProbe.unknown, ad: true), MuseAdTestRow('www.baidu.com', MuseAdProbe.blocked, ad: false)];
      expect(museAdTestSummary(bad, level: '强力', connected: true), '广告域名拦截 4/5，有正常网站没打开，请把结果反馈给我们；1 项超时无法判断');
      expect(museAdTestSummary(rows, level: '温和', connected: false), contains('未连接'));
      expect(museAdTestSummary(rows, level: '关', connected: true), contains('去广告已关闭'));
    });

    test('真实走一遍本机代理：被拦的域名判已拦截，其他判放行', () async {
      final server = await _fakeProxy({'googleads.g.doubleclick.net'});
      addTearDown(server.close);
      final probe = museAdHttpProbe(server.port, timeout: const Duration(seconds: 3));
      final rows = await museRunAdTest(probe, ads: const ['googleads.g.doubleclick.net'], normal: const ['www.baidu.com']);
      expect(rows[0].result, MuseAdProbe.blocked);
      expect(rows[1].result, MuseAdProbe.allowed);
      expect(rows.every((r) => r.expected), isTrue);
    });

    test('设置入口：分流规则 › 规则来源里有「测试去广告」和「Gemini 专用分流」', () {
      final routing = File('lib/features/muse/settings/routing_pages.dart').readAsStringSync();
      expect(routing, contains("key: const ValueKey('ad_block_test')"));
      expect(routing, contains("title: '测试去广告'"));
      expect(routing, contains("key: const ValueKey('gemini_route')"));
      expect(routing, contains("title: 'Gemini 专用分流'"));
    });
  });
}
