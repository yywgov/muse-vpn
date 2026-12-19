// 穿云 1.37.0：常用服务可用性（四态 + 中文原因与建议）、Gemini 判定、出口 ASN 与机房 / 家宽、多源赛跑、按节点缓存。
// Part of 穿云 (GPLv3).

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/logic/exit_asn.dart';
import 'package:hiddify/features/muse/logic/service_probe.dart';
import 'package:hiddify/features/muse/logic/svc_avail.dart';
import 'package:hiddify/features/muse/logic/unlock_check.dart';

MuseProbeAnswer _ok(String body, {int status = 200, String location = '', String finalUrl = ''}) =>
    MuseProbeAnswer(status: status, body: body, location: location, finalUrl: finalUrl);

/// Gemini 首页的两种写法（真实页面里是转义的 JSON 串）
const _geminiUsEscaped = r'x \"45736566\":true,\"45631641\":true,\"45841483\":true y ...,"",2,1,200,"USA",null,null,"269"';
const _geminiBlockedHk = r'x \"45631641\":false y ,2,1,200,"HKG",null';
const _geminiOld = 'abc 45631641,null,true def ,2,1,200,"JPN"';

void main() {
  group('Gemini：以「地区不支持」为依据，不是能连上就算正常', () {
    test('可用开关 true + 地区 USA = 可用（Google 判定美国）', () {
      final r = museGeminiAvail(_ok(_geminiUsEscaped));
      expect(r.avail, MuseAvail.ok);
      expect(r.region, 'US');
      expect(r.reason, contains('美国'));
      expect(museGeminiAvail(_ok(_geminiOld)).avail, MuseAvail.ok);
      expect(museGeminiAvail(_ok(_geminiOld)).region, 'JP');
    });
    test('开关 false = 地区不支持（即 APP 弹「不支持此国家/地区」的情况），带建议', () {
      final r = museGeminiAvail(_ok(_geminiBlockedHk));
      expect(r.avail, MuseAvail.region);
      expect(r.region, 'HK');
      expect(r.reason, contains('香港'));
      expect(r.advice, contains('家宽'));
      expect(r.advice, contains('Google 全家走同一个节点'));
    });
    test('能连上（200）但 Google 判定的地区在不支持名单里，也判地区不支持', () {
      final r = museGeminiAvail(_ok('<html>,2,1,200,"CHN"</html>'));
      expect(r.avail, MuseAvail.region);
      expect(r.region, 'CN');
    });
    test('跳到不支持页面 = 地区不支持；/sorry/ 或 429 = IP 被拒；403 = IP 被拒', () {
      expect(museGeminiAvail(_ok('', status: 200, location: 'https://support.google.com/gemini/answer/13575153')).avail, MuseAvail.region);
      expect(museGeminiAvail(_ok('', status: 200, finalUrl: 'https://gemini.google.com/faq?unsupported')).avail, MuseAvail.region);
      expect(museGeminiAvail(_ok('', status: 429)).avail, MuseAvail.denied);
      expect(museGeminiAvail(_ok('', status: 200, location: 'https://www.google.com/sorry/index?continue=')).avail, MuseAvail.denied);
      expect(museGeminiAvail(_ok('', status: 403)).avail, MuseAvail.denied);
    });
    test('读不出开关和地区、5xx、失败 = 连不上，并写清原因', () {
      expect(museGeminiAvail(_ok('<html>hello</html>')).avail, MuseAvail.unreachable);
      expect(museGeminiAvail(_ok('', status: 502)).avail, MuseAvail.unreachable);
      final t = museGeminiAvail(const MuseProbeAnswer.failed(MuseFetchError.timeout));
      expect(t.avail, MuseAvail.unreachable);
      expect(t.reason, contains('超时'));
      final c = museGeminiAvail(const MuseProbeAnswer.failed(MuseFetchError.cert));
      expect(c.reason, contains('证书'));
      expect(c.advice, contains('时间'));
    });
    test('首页「服务状态」的 Gemini 也用同一判定（地区不支持 → 不支持；被拒 → 受限）', () {
      expect(museGeminiUnlock(const MuseHttpAnswer(200, body: _geminiBlockedHk)).state, MuseSvcState.unsupported);
      expect(museGeminiUnlock(const MuseHttpAnswer(200, body: _geminiUsEscaped)).state, MuseSvcState.ok);
      expect(museGeminiUnlock(const MuseHttpAnswer(200, body: _geminiUsEscaped)).region, 'US');
      expect(museGeminiUnlock(const MuseHttpAnswer(429)).state, MuseSvcState.limited);
      expect(museGeminiUnlock(const MuseHttpAnswer(200, body: 'nothing')).state, MuseSvcState.failed);
      expect(museGeminiUnlock(null).state, MuseSvcState.failed);
      expect(museUnlockKeys, contains('gemini'));
    });
    test('地区代码三位转两位；认不出时原样', () {
      expect(museAlpha3To2('USA'), 'US');
      expect(museAlpha3To2('hkg'), 'HK');
      expect(museGoogleRegion(',2,1,200,"ZZZ"'), 'ZZZ');
      expect(museGoogleRegion('none'), isNull);
      expect(museGeminiFlag('none'), isNull);
    });
  });

  group('ChatGPT / Claude / YouTube / Netflix', () {
    const traceUs = 'fl=1\nip=1.2.3.4\nloc=US\n';
    const traceHk = 'fl=1\nip=1.2.3.4\nloc=HK\n';
    test('ChatGPT：unsupported_country = 地区不支持；trace 在香港 = 地区不支持；403 = IP 被拒；正常 = 可用', () {
      expect(museChatGptAvail(_ok('{"cf_details":"unsupported_country"}'), _ok(traceUs)).avail, MuseAvail.region);
      expect(museChatGptAvail(_ok('{}'), _ok(traceHk)).avail, MuseAvail.region);
      expect(museChatGptAvail(_ok('', status: 403), _ok(traceUs)).avail, MuseAvail.denied);
      final ok = museChatGptAvail(_ok('{}'), _ok(traceUs));
      expect(ok.avail, MuseAvail.ok);
      expect(ok.region, 'US');
      expect(museChatGptAvail(const MuseProbeAnswer.failed(MuseFetchError.reset), const MuseProbeAnswer.failed(MuseFetchError.reset)).avail, MuseAvail.unreachable);
    });
    test('Claude：跳到 app-unavailable-in-region = 地区不支持；403 = 被拒；正常 = 可用', () {
      expect(museClaudeAvail(_ok('', finalUrl: 'https://www.anthropic.com/app-unavailable-in-region'), _ok(traceUs)).avail, MuseAvail.region);
      expect(museClaudeAvail(_ok('', status: 403), _ok(traceUs)).avail, MuseAvail.denied);
      expect(museClaudeAvail(_ok('<html>'), _ok(traceUs)).avail, MuseAvail.ok);
      expect(museClaudeAvail(_ok('<html>'), _ok(traceHk)).avail, MuseAvail.region);
    });
    test('YouTube：Premium 不提供 / google.cn = 地区不支持；sorry = 被拒；带地区', () {
      expect(museYoutubeAvail(_ok('Premium is not available in your country')).avail, MuseAvail.region);
      final cn = museYoutubeAvail(_ok('<a href="https://www.google.cn">'));
      expect(cn.avail, MuseAvail.region);
      expect(cn.region, 'CN');
      expect(museYoutubeAvail(_ok('', status: 429)).avail, MuseAvail.denied);
      final ok = museYoutubeAvail(_ok('"INNERTUBE_CONTEXT_GL":"JP" ad-free'));
      expect(ok.avail, MuseAvail.ok);
      expect(ok.region, 'JP');
    });
    test('Netflix：两部片都「Oh no!」= 只有自制剧（地区不支持）；403 = 被拒；能看 = 可用', () {
      expect(museNetflixAvail(_ok('Oh no!'), _ok('Oh no!')).avail, MuseAvail.region);
      expect(museNetflixAvail(_ok('', status: 403), _ok('')).avail, MuseAvail.denied);
      final ok = museNetflixAvail(_ok('"requestCountry":{"id":"US"}'), _ok('fine'));
      expect(ok.avail, MuseAvail.ok);
      expect(ok.region, 'US');
      expect(museNetflixAvail(const MuseProbeAnswer.failed(MuseFetchError.timeout), const MuseProbeAnswer.failed(MuseFetchError.timeout)).avail, MuseAvail.unreachable);
    });
    test('每个结论都有中文原因；不可用的都有建议；四态名称', () {
      expect([for (final a in MuseAvail.values) a.title], ['可用', '地区不支持', 'IP 被拒', '连不上']);
      for (final e in MuseFetchError.values) {
        final r = museAvailUnreachable('chatgpt', e);
        expect(r.reason, contains('ChatGPT'));
        expect(r.advice, isNotEmpty);
        expect(RegExp('[A-Za-z]{4,}').allMatches(r.reason).map((m) => m[0]).where((w) => w != 'ChatGPT'), isEmpty, reason: '原因用中文');
      }
    });
  });

  group('失败种类', () {
    test('超时 / 证书 / 拒绝 / 重置 / 解析失败', () {
      expect(museClassifyFetchError(TimeoutException('x')), MuseFetchError.timeout);
      expect(museClassifyFetchError(const HandshakeException('CERTIFICATE_VERIFY_FAILED')), MuseFetchError.cert);
      expect(museClassifyFetchError(const SocketException('Connection refused')), MuseFetchError.refused);
      expect(museClassifyFetchError(const SocketException('Connection reset by peer')), MuseFetchError.reset);
      expect(museClassifyFetchError(const SocketException('Failed host lookup: x')), MuseFetchError.dns);
      expect(museClassifyFetchError(StateError('?')), MuseFetchError.other);
    });
  });

  group('运行：并发有限、超时算连不上、按完成回调', () {
    test('同时最多 2 个请求；5 项都有结果；卡住的那项超时 = 连不上 · 超时', () async {
      var inFlight = 0, peak = 0;
      Future<MuseProbeAnswer> get(String url, {Map<String, String> headers = const {}}) async {
        inFlight++;
        peak = inFlight > peak ? inFlight : peak;
        try {
          if (url.contains('netflix')) await Future<void>.delayed(const Duration(seconds: 5));
          await Future<void>.delayed(const Duration(milliseconds: 10));
          if (url.contains('gemini')) return _ok(_geminiUsEscaped);
          return _ok(url.contains('trace') ? 'loc=US\n' : '{}');
        } finally {
          inFlight--;
        }
      }

      final seen = <String>[];
      final r = await museRunAvail(get, timeout: const Duration(milliseconds: 300), onResult: (x) => seen.add(x.key));
      expect(r.keys.toSet(), {'gemini', 'chatgpt', 'claude', 'youtube', 'netflix'});
      expect(r['gemini']!.avail, MuseAvail.ok);
      expect(r['gemini']!.ms, isNotNull);
      expect(r['netflix']!.avail, MuseAvail.unreachable);
      expect(r['netflix']!.reason, contains('超时'));
      // 每项内部可能并行 2 个请求（如 ChatGPT），同时最多 2 项 → 不超过 4
      expect(peak, lessThanOrEqualTo(4));
      expect(seen.length, 5);
      expect(museAvailConcurrency, 2);
    });

    test('按节点缓存：新的在前、同节点覆盖、最多 32 个', () {
      var c = MuseAvailCache();
      for (var i = 0; i < 40; i++) {
        c = c.put(MuseNodeAvail(node: 'n$i', at: DateTime(2026), results: const {}));
      }
      expect(c.items.length, MuseAvailCache.max);
      expect(c.items.first.node, 'n39');
      c = c.put(MuseNodeAvail(node: 'n20', at: DateTime(2027), results: {'gemini': const MuseAvailResult('gemini', MuseAvail.ok, reason: 'r', advice: '')}));
      expect(c.items.first.node, 'n20');
      expect(c.of('n20')!.gemini!.avail, MuseAvail.ok);
      expect(c.items.where((e) => e.node == 'n20').length, 1);
    });

    test('结果 JSON 往返', () {
      const r = MuseAvailResult('claude', MuseAvail.denied, reason: '原因', advice: '建议', region: 'US', ms: 12);
      final b = MuseAvailResult.fromJson(r.toJson())!;
      expect([b.key, b.avail, b.reason, b.advice, b.region, b.ms], ['claude', MuseAvail.denied, '原因', '建议', 'US', 12]);
      expect(MuseAvailResult.fromJson({'k': 'x', 'a': 'nope'}), isNull);
    });
  });

  group('出口 ASN 与机房 / 家宽', () {
    test('ip-api.com：hosting 标志 = 机房（来源给的）', () {
      final i = museParseAsn(
        MuseAsnSourceKind.ipApi,
        '{"status":"success","query":"52.26.208.45","countryCode":"US","isp":"Amazon.com, Inc.","org":"AWS EC2 (us-west-2)","as":"AS16509 Amazon.com, Inc.","mobile":false,"proxy":false,"hosting":true}',
      )!;
      expect([i.country, i.asn, i.kind, i.flagged], ['US', 16509, MuseNetKind.datacenter, true]);
      expect(i.summary, 'AS16509 Amazon.com, Inc. · 机房');
      final home = museParseAsn(MuseAsnSourceKind.ipApi, '{"status":"success","countryCode":"US","as":"AS7922 Comcast Cable Communications, LLC","hosting":false,"mobile":false}')!;
      expect(home.kind, MuseNetKind.residential);
      expect(home.flagged, isTrue);
      expect(museParseAsn(MuseAsnSourceKind.ipApi, '{"status":"fail"}'), isNull);
    });
    test('ipapi.is：is_datacenter / asn.type', () {
      final i = museParseAsn(MuseAsnSourceKind.ipapiIs, '{"ip":"1.2.3.4","is_datacenter":false,"is_mobile":false,"asn":{"asn":7018,"org":"AT&T","type":"isp"},"location":{"country_code":"US"}}')!;
      expect([i.asn, i.kind, i.flagged, i.country], [7018, MuseNetKind.residential, true, 'US']);
      final dc = museParseAsn(MuseAsnSourceKind.ipapiIs, '{"asn":{"asn":20473,"org":"The Constant Company","type":"hosting"},"location":{"country_code":"JP"}}')!;
      expect(dc.kind, MuseNetKind.datacenter);
    });
    test('ipwho.is / ip.sb 没有标志：按运营商名字推断，并标明「推断」', () {
      final w = museParseAsn(MuseAsnSourceKind.ipwho, '{"success":true,"country_code":"US","connection":{"asn":16509,"org":"Amazon Technologies Inc.","isp":"Amazon.com, Inc."}}')!;
      expect([w.asn, w.kind, w.flagged], [16509, MuseNetKind.datacenter, false]);
      expect(w.summary, contains('机房（推断）'));
      final s = museParseAsn(MuseAsnSourceKind.ipsb, '{"ip":"1.2.3.4","asn":7922,"asn_organization":"Comcast Cable","country_code":"US"}')!;
      expect(s.kind, MuseNetKind.residential);
      final u = museParseAsn(MuseAsnSourceKind.ipsb, '{"asn":1234,"asn_organization":"Some Net","country_code":"US"}')!;
      expect(u.kind, MuseNetKind.unknown);
      expect(u.summary, contains('类型未知'));
      expect(museParseAsn(MuseAsnSourceKind.ipwho, 'not json'), isNull);
      expect(museParseAsn(MuseAsnSourceKind.ipwho, '{"success":false}'), isNull);
    });
    test('赛跑：带标志的一到就用；都没标志用最先到的；全失败 = null；都是免费无需密钥的来源', () async {
      Future<(int, String)?> get(String url) async {
        if (url.contains('ipwho')) return (200, '{"success":true,"country_code":"US","connection":{"asn":1,"org":"Fast Net"}}');
        if (url.contains('ip-api')) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          return (200, '{"status":"success","countryCode":"US","as":"AS2 Slow","hosting":true}');
        }
        return null;
      }

      final won = await museRaceAsn(get);
      expect(won!.asn, 2, reason: '带标志的优先');
      final noFlag = await museRaceAsn((u) async => u.contains('ipwho') ? (200, '{"success":true,"country_code":"US","connection":{"asn":1,"org":"Fast Net"}}') : null);
      expect(noFlag!.asn, 1);
      expect(await museRaceAsn((u) async => null), isNull);
      for (final s in museAsnSources) {
        expect(s.url, isNot(contains('key=')));
        expect(s.url, isNot(contains('token')));
      }
      expect(museAsnSources.length, greaterThanOrEqualTo(3));
    });
  });
}
