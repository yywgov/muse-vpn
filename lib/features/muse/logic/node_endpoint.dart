// 穿云 1.35.2 - 节点卡背面的地址、端口、流量（纯逻辑，单元测试覆盖）。
//
// 1.35.0 起背面的「地址」「端口」读的是内核节点信息（OutboundInfo）的 host / port，但内核
// （hcore GetProxyInfo / 兼容内核 groups.go）从不填这两项，所以永远是空，显示成「—」。
// 这里改为从当前订阅保存的配置里按节点名读：sing-box JSON（outbounds / endpoints，含 WireGuard
// peers、Hysteria2 端口跳跃）、Xray JSON（vnext / servers）、YAML 订阅（server / port / ports）、
// 节点链接（vless / vmess / trojan / ss / hysteria2 / tuic / wireguard 等，整段 Base64 也认）。
// Part of 穿云 (GPLv3).

import 'dart:convert';

import 'package:hiddify/features/muse/logic/import_rescue.dart';
import 'package:hiddify/features/muse/logic/node_order.dart';

/// 一个节点的服务器地址与端口（端口是文字：单个端口「443」，或端口跳跃「20000-30000」）。
class MuseNodeEndpoint {
  const MuseNodeEndpoint(this.host, this.port);

  final String host;
  final String port;

  @override
  bool operator ==(Object other) => other is MuseNodeEndpoint && other.host == host && other.port == port;

  @override
  int get hashCode => Object.hash(host, port);

  @override
  String toString() => '$host:$port';
}

const _notNodes = {'direct', 'block', 'dns', 'selector', 'urltest', 'url-test', 'select', 'fallback', 'load-balance', 'relay', 'balancer', 'reject', 'pass', 'compatible', 'freedom', 'blackhole'};

/// 内核给节点名加的「 § 序号」去掉后的名字（与内核 TrimTagName 一致）。
String museTrimTag(String tag) => tag.split('§').first.trim();

String _portText(Object? v) {
  if (v is num && v > 0) return '${v.toInt()}';
  if (v is String && RegExp(r'^\d{1,5}([,\-:]\d{1,5})*$').hasMatch(v.trim())) return v.trim().replaceAll(':', '-');
  if (v is List) {
    final l = [for (final e in v) _portText(e)].where((e) => e.isNotEmpty).toList();
    return l.join('、');
  }
  return '';
}

String _hostText(Object? v) {
  final s = v is String ? v.trim() : '';
  return s.startsWith('[') && s.endsWith(']') ? s.substring(1, s.length - 1) : s;
}

MuseNodeEndpoint? _fromJson(Map o) {
  var host = _hostText(o['server']);
  var port = _portText(o['server_port']);
  if (port.isEmpty) port = _portText(o['server_ports']);
  // sing-box WireGuard（endpoints 新格式：peers[].address / port；旧 outbound：peers[].server / server_port）
  final peers = o['peers'];
  if (host.isEmpty && peers is List && peers.isNotEmpty && peers.first is Map) {
    final p = peers.first as Map;
    host = _hostText(p['address'] ?? p['server']);
    port = _portText(p['port'] ?? p['server_port']);
  }
  // Xray JSON：settings.vnext[0] / settings.servers[0] / settings.peers[0].endpoint
  final settings = o['settings'];
  if (host.isEmpty && settings is Map) {
    for (final k in const ['vnext', 'servers']) {
      final l = settings[k];
      if (host.isEmpty && l is List && l.isNotEmpty && l.first is Map) {
        host = _hostText((l.first as Map)['address']);
        port = _portText((l.first as Map)['port']);
      }
    }
    final wp = settings['peers'];
    if (host.isEmpty && wp is List && wp.isNotEmpty && wp.first is Map) {
      final ep = '${(wp.first as Map)['endpoint'] ?? ''}';
      final m = RegExp(r'^\[?([^\]]+?)\]?:(\d+)$').firstMatch(ep.trim());
      if (m != null) {
        host = m[1]!;
        port = m[2]!;
      }
    }
  }
  if (host.isEmpty && port.isEmpty) return null;
  return MuseNodeEndpoint(host, port);
}

final _linkHostPort = RegExp(r'^[A-Za-z][A-Za-z0-9+.\-]*://(?:[^@/?#]*@)?(\[[^\]]+\]|[^:/?#@\[\]]+)(?::([\d,\-]+))?');

/// 一条节点链接的地址与端口（读不出为 null）。
MuseNodeEndpoint? museLinkEndpoint(String link) {
  final l = link.trim();
  final scheme = l.split('://').first.toLowerCase();
  if (scheme == 'vmess') {
    final j = museVmessJson(l);
    if (j != null) return MuseNodeEndpoint(_hostText(j['add']), _portText(j['port'] is String ? (j['port'] as String).trim() : j['port']));
  }
  // ss://Base64(方法:密码@地址:端口)#名字（整段编码的旧写法）
  if (scheme == 'ss' || scheme == 'ssr') {
    final body = l.substring(l.indexOf('://') + 3).split('#').first.split('?').first;
    if (!body.contains('@')) {
      final text = museDecodeBase64Loose(body);
      if (text != null) {
        // ssr：地址:端口:协议:方法:混淆:密码
        if (scheme == 'ssr') {
          final p = text.split(':');
          if (p.length >= 2) return MuseNodeEndpoint(p[0], _portText(p[1]));
        }
        final m = RegExp(r'@\[?([^\]@]+?)\]?:(\d+)').firstMatch(text);
        if (m != null) return MuseNodeEndpoint(m[1]!, m[2]!);
      }
    }
  }
  final m = _linkHostPort.firstMatch(l);
  if (m == null) return null;
  var host = m[1]!;
  if (host.startsWith('[')) host = host.substring(1, host.length - 1);
  var port = (m[2] ?? '').replaceAll(RegExp(r'^[,\-]+|[,\-]+$'), '').replaceAll(',', '、');
  // hysteria2 的端口跳跃也可能写在 ?mport= 里
  final mport = RegExp(r'[?&]mport=([\d,\-]+)').firstMatch(l)?.group(1);
  if (mport != null && mport.isNotEmpty) port = port.isEmpty ? mport : '$port、$mport';
  return MuseNodeEndpoint(host, port);
}

/// 当前订阅配置里每个节点的地址与端口，以节点名为键。读不出时为空表。
Map<String, MuseNodeEndpoint> museNodeEndpoints(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return const {};
  final out = <String, MuseNodeEndpoint>{};
  // JSON（sing-box / Xray）
  if (text.startsWith('{') || text.startsWith('[')) {
    try {
      final j = jsonDecode(text);
      final all = j is Map
          ? [...((j['outbounds'] as List?) ?? const []), ...((j['endpoints'] as List?) ?? const [])]
          : (j is List ? j : const []);
      for (final o in all.whereType<Map>()) {
        final type = '${o['type'] ?? o['protocol'] ?? ''}'.toLowerCase();
        final tag = '${o['tag'] ?? ''}';
        if (tag.isEmpty || _notNodes.contains(type)) continue;
        final e = _fromJson(o);
        if (e != null) out[tag] = e;
      }
      return out;
    } catch (_) {}
  }
  // YAML 订阅
  if (RegExp(r'^proxies\s*:', multiLine: true).hasMatch(text)) {
    for (final item in museYamlProxyItemTexts(text)) {
      final type = (museYamlField(item, 'type') ?? '').toLowerCase();
      final name = museYamlField(item, 'name') ?? '';
      if (name.isEmpty || _notNodes.contains(type)) continue;
      final host = _hostText(museYamlField(item, 'server'));
      var port = _portText(museYamlField(item, 'port') ?? '');
      if (port.isEmpty) port = _portText((museYamlField(item, 'ports') ?? '').replaceAll('/', ','));
      if (host.isNotEmpty || port.isNotEmpty) out[name] = MuseNodeEndpoint(host, port);
    }
    if (out.isNotEmpty) return out;
  }
  // 节点链接（可能整段 Base64）
  var links = museExtractNodeLinks(text);
  if (links.isEmpty) {
    final decoded = museDecodeBase64Loose(text);
    if (decoded != null) links = museExtractNodeLinks(decoded);
  }
  for (final l in links) {
    final e = museLinkEndpoint(l);
    if (e != null) out.putIfAbsent(museLinkName(l), () => e);
  }
  return out;
}

/// 节点 [tag] 的地址与端口：先按原名找，再按去掉「 § 序号」的名字找。找不到为 null。
MuseNodeEndpoint? museFindEndpoint(Map<String, MuseNodeEndpoint> all, String tag) {
  final direct = all[tag];
  if (direct != null) return direct;
  final t = museTrimTag(tag);
  if (all[t] != null) return all[t];
  for (final e in all.entries) {
    if (museTrimTag(e.key) == t) return e.value;
  }
  return null;
}

/// 背面「地址」一栏：中间打码；读不到时「未能读取」（不再显示「—」）。
String museEndpointHostText(MuseNodeEndpoint? e, String Function(String) mask) =>
    e == null || e.host.isEmpty ? '未能读取' : mask(e.host);

/// 背面「端口」一栏；读不到时「未能读取」。
String museEndpointPortText(MuseNodeEndpoint? e) => e == null || e.port.isEmpty ? '未能读取' : e.port;

/// 背面「流量」一栏：这次连接以来经过该节点的上传 + 下载；没有数据时「0 B」。
String museNodeTrafficText(int upload, int download) {
  final total = (upload < 0 ? 0 : upload) + (download < 0 ? 0 : download);
  return total <= 0 ? '0 B' : '本次 ${museBytes(total)}';
}
