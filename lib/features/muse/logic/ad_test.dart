// 穿云 1.37.0 - 设置里的「测试去广告」（测试 v1370_adblock_test）：点一下，对几个已知的广告域名和两个正常
// 域名各发一次请求，看是否被拦截。经本机代理端口用 HTTP CONNECT 到 80 端口，再发一个 HEAD：
//   * 收到任何回应 = 放行；
//   * 连接被内核直接关掉 / 重置、一个字节都没回 = 已拦截（规则里的「拦截」就是这样表现的）；
//   * 超时 = 无法判断。
// 本机代理端口不在监听时（例如安卓 VPN 模式下）直接连目标（本应用的流量也进隧道、按同样的规则走）。
// 只在用户点按时运行，逐个进行，不轮询。
// Part of 穿云 (GPLv3).

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:hiddify/features/muse/logic/node_prefs.dart' show museGentleAdDomains;

enum MuseAdProbe {
  blocked('已拦截'),
  allowed('已放行'),
  unknown('无法判断');

  const MuseAdProbe(this.title);

  final String title;
}

/// 测哪几个广告域名（都在温和档名单里）、哪几个正常域名（必须放行）。
const museAdTestAds = ['googleads.g.doubleclick.net', 'pagead2.googlesyndication.com', 'mobads.baidu.com', 'adx.ads.oppomobile.com', 'alog.umeng.com'];
const museAdTestNormal = ['www.baidu.com', 'www.apple.com'];

/// [host] 是否在温和档名单的后缀里。
bool museGentleBlocks(String host) {
  final h = host.toLowerCase();
  return museGentleAdDomains.any((d) => h == d || h.endsWith('.$d'));
}

class MuseAdTestRow {
  const MuseAdTestRow(this.host, this.result, {required this.ad});

  final String host;
  final MuseAdProbe result;

  /// 广告域名（应拦截）还是正常域名（应放行）
  final bool ad;

  /// 结果符合预期
  bool get expected => ad ? result == MuseAdProbe.blocked : result == MuseAdProbe.allowed;
}

/// 一次请求的原始结果：收到的字节数、是否超时、是否出错。
typedef MuseAdRaw = ({int bytes, bool timedOut, bool error});

MuseAdProbe museAdVerdict(MuseAdRaw r) {
  if (r.bytes > 0) return MuseAdProbe.allowed;
  if (r.timedOut) return MuseAdProbe.unknown;
  return MuseAdProbe.blocked;
}

/// 整体一句话。[level] = 当前去广告档的中文名（关 / 温和 / 强力）。
String museAdTestSummary(List<MuseAdTestRow> rows, {required String level, required bool connected}) {
  if (!connected) return '未连接：连上后再测（去广告在连接时生效）';
  final ads = rows.where((r) => r.ad).toList();
  final normal = rows.where((r) => !r.ad).toList();
  final blocked = ads.where((r) => r.result == MuseAdProbe.blocked).length;
  final normalOk = normal.every((r) => r.result == MuseAdProbe.allowed);
  final unknown = rows.where((r) => r.result == MuseAdProbe.unknown).length;
  if (level == '关') return '去广告已关闭：$blocked/${ads.length} 个广告域名被拦截（关闭时只拦恶意和钓鱼网站）';
  final head = '广告域名拦截 $blocked/${ads.length}';
  final tail = normalOk ? '，正常网站都能打开' : '，有正常网站没打开，请把结果反馈给我们';
  final more = unknown > 0 ? '；$unknown 项超时无法判断' : '';
  return '$head$tail$more';
}

typedef MuseAdConnect = Future<MuseAdRaw> Function(String host);

/// 逐个测（广告在前），每个最多 [timeout]。
Future<List<MuseAdTestRow>> museRunAdTest(MuseAdConnect probe, {List<String> ads = museAdTestAds, List<String> normal = museAdTestNormal}) async {
  final out = <MuseAdTestRow>[];
  for (final h in ads) {
    out.add(MuseAdTestRow(h, museAdVerdict(await probe(h)), ad: true));
  }
  for (final h in normal) {
    out.add(MuseAdTestRow(h, museAdVerdict(await probe(h)), ad: false));
  }
  return out;
}

/// 真实请求：CONNECT host:80 经 127.0.0.1:[port]（不在监听时直连 host:80），再发 HEAD，看有没有回应。
MuseAdConnect museAdHttpProbe(int port, {Duration timeout = const Duration(seconds: 6)}) => (host) async {
  Socket? s;
  var bytes = 0;
  try {
    var viaProxy = false;
    try {
      final t = await Socket.connect(InternetAddress.loopbackIPv4, port, timeout: const Duration(milliseconds: 500));
      t.destroy();
      viaProxy = true;
    } catch (_) {}
    final head = 'HEAD / HTTP/1.1\r\nHost: $host\r\nUser-Agent: Mozilla/5.0\r\nConnection: close\r\n\r\n';
    if (viaProxy) {
      s = await Socket.connect(InternetAddress.loopbackIPv4, port, timeout: timeout);
      s.write('CONNECT $host:80 HTTP/1.1\r\nHost: $host:80\r\n\r\n');
    } else {
      s = await Socket.connect(host, 80, timeout: timeout);
      s.write(head);
    }
    final done = Completer<void>();
    var established = !viaProxy;
    final buf = StringBuffer();
    final sub = s.listen(
      (data) {
        if (!established) {
          buf.write(latin1.decode(data, allowInvalid: true));
          final text = buf.toString();
          final end = text.indexOf('\r\n\r\n');
          if (end < 0) return;
          if (!text.startsWith(RegExp(r'HTTP/1\.[01] 200'))) {
            if (!done.isCompleted) done.complete();
            return;
          }
          established = true;
          final rest = text.length - end - 4;
          bytes += rest;
          s!.write(head);
          if (rest > 0 && !done.isCompleted) done.complete();
          return;
        }
        bytes += data.length;
        if (!done.isCompleted) done.complete();
      },
      onError: (_) {
        if (!done.isCompleted) done.complete();
      },
      onDone: () {
        if (!done.isCompleted) done.complete();
      },
      cancelOnError: true,
    );
    var timedOut = false;
    await done.future.timeout(timeout, onTimeout: () => timedOut = true);
    await sub.cancel();
    return (bytes: bytes, timedOut: timedOut && bytes == 0, error: false);
  } on SocketException {
    return (bytes: bytes, timedOut: false, error: true);
  } on TimeoutException {
    return (bytes: bytes, timedOut: true, error: false);
  } catch (_) {
    return (bytes: bytes, timedOut: false, error: true);
  } finally {
    s?.destroy();
  }
};
