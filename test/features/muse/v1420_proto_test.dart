// 穿云 1.42.0 - 补协议导入（logic/import_rescue.dart）：内核（ray2sing，muse-core v5.0.0-chuanyun.25）认的
// snell:// awg:// mieru:// phttp(s):// 也能导入；socks5:// 改写成内核认的 socks://（用户名密码原样）；
// 带账号的 http://用户:密码@主机:端口 当成 HTTP 代理节点，不当订阅地址。
// Part of 穿云 (GPLv3).

import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/logic/import_rescue.dart';

void main() {
  test('新协议链接能认出、能通过检查', () {
    const links = [
      'snell://psk123@1.2.3.4:8443?version=4&obfs=http#Snell%20v4',
      'snell://psk123@1.2.3.4:8443?version=5#v5',
      'snell://psk123@[2001:db8::1]:8443?version=6&mode=default#v6',
      'awg://priv@5.6.7.8:51820?publickey=abc#AWG',
      'mieru://user:pass@9.9.9.9:2999#mieru',
      'phttps://u:p@a.example.com:443#https-proxy',
    ];
    for (final l in links) {
      expect(museExtractNodeLinks(l), [l], reason: l);
      expect(museLinkProblem(l), isNull, reason: l);
    }
    expect(museLinkProblem('snell://psk@1.2.3.4'), '缺少端口');
  });

  test('socks5:// 改写成 socks://，用户名密码与名字原样', () {
    expect(museNormalizeNodeLink('socks5://alice:p%40ss@1.2.3.4:1080#家里'), 'socks://alice:p%40ss@1.2.3.4:1080#家里');
    expect(museNormalizeNodeLink('vless://x@h:1#a'), 'vless://x@h:1#a');
    final r = museRescueImport('socks5://alice:secret@1.2.3.4:1080#家里');
    expect(r.ok, isTrue);
    expect(r.body, 'socks://alice:secret@1.2.3.4:1080#家里');
    expect(r.imported, 1);
  });

  test('带账号的 HTTP 代理：当节点导入（phttp），用户名保留；订阅地址不受影响', () {
    expect(museHttpProxyLink('http://bob:pw@10.0.0.2:8080#公司'), 'phttp://bob:pw@10.0.0.2:8080#公司');
    expect(museHttpProxyLink('https://bob:pw@proxy.example.com:443/'), 'phttps://bob:pw@proxy.example.com:443');
    expect(museHttpProxyLink('https://sub.example.com/api/v1/client/subscribe?token=abc'), isNull);
    expect(museHttpProxyLink('https://sub.example.com:8443/link'), isNull);
    expect(museHttpProxyLink('http://10.0.0.2:8080'), isNull);
    final r = museRescueImport('http://bob:pw@10.0.0.2:8080#公司');
    expect(r.ok, isTrue);
    expect(r.body, 'phttp://bob:pw@10.0.0.2:8080#公司');
    expect(museImportUrl('http://bob:pw@10.0.0.2:8080'), isNull);
    expect(museImportUrl('订阅：https://sub.example.com/s?token=abc'), 'https://sub.example.com/s?token=abc');
  });

  test('sing-box JSON 里的 snell 节点要有服务器和端口', () {
    final ok = museRescueImport('{"outbounds":[{"type":"snell","tag":"S","server":"1.2.3.4","server_port":8443,"psk":"x","version":4}]}');
    expect(ok.ok, isTrue);
    expect(ok.imported, 1);
    final bad = museRescueImport('{"outbounds":[{"type":"snell","tag":"S","psk":"x"},{"type":"vless","tag":"V","server":"h","server_port":443,"uuid":"u"}]}');
    expect(bad.ok, isTrue);
    expect(bad.skipped.single.reason, '缺少服务器地址');
  });

  test('已有协议照旧：anytls / wireguard / ssh 链接', () {
    for (final l in ['anytls://pw@1.2.3.4:443#a', 'wireguard://k@1.2.3.4:51820?publickey=x#w', 'ssh://root:pw@1.2.3.4:22#s']) {
      expect(museLinkProblem(l), isNull, reason: l);
    }
  });
}
