// 穿云 1.35.1 需求 13：导入不能失败（纯逻辑，测试 v1351_import_test）。
//
// 任意链接或粘贴内容先在这里整理，再交给内核转换：
// 1. 归一：去 BOM、零宽字符、不换行空格，统一换行；
// 2. 识别：整段只是一个 http(s) 地址 → 当订阅链接；JSON 配置（完整配置 / 只有节点列表 / 单个节点 / 旧式 vmess
//    JSON）、通用订阅格式（YAML，也认只有节点条目、没写 proxies: 的片段）、节点链接（一行一条或夹在文字里）、
//    Base64（标准 / URL 安全 / 缺填充 / 带换行，最多套两层）；
// 3. 每个节点单独检查（类型、地址、端口、能否解码），坏的跳过并记下原因，其余照常导入；
// 4. 内核仍然拒收时，[museKeepWorking] 把节点分半重试，找出内核能用的那部分（多级兜底）。
// 内容里没有一个能用的节点才报错，原因分「内容为空」「格式不明」「节点都无法使用」（网络原因由下载那一步给出）。
// 什么都没坏的内容原样交给内核（标准行为不变）；整理只会去掉坏节点，从不删订阅。
// 文案只写「通用订阅格式」，不写其他软件的名字。
// Part of 穿云 (GPLv3).

import 'dart:convert';

import 'package:hiddify/features/muse/logic/sub_tools.dart';

/// 一个被跳过的节点：名字（没有名字时是它的类型 / 前几个字）与原因。
class MuseSkippedNode {
  const MuseSkippedNode(this.name, this.reason);
  final String name;
  final String reason;

  @override
  String toString() => '$name：$reason';
}

/// 整理结果。[body] 为 null 表示内容里没有能用的节点，[error] 是给用户看的中文原因。
class MuseImportResult {
  const MuseImportResult({required this.format, this.body, this.imported = 0, this.skipped = const [], this.error, this.changed = false});

  /// 失败
  const MuseImportResult.fail(this.error, {this.format = MuseSubFormat.unknown, this.skipped = const []}) : body = null, imported = 0, changed = false;

  final MuseSubFormat format;
  final String? body;
  final int imported;
  final List<MuseSkippedNode> skipped;
  final String? error;

  /// 交给内核的内容与原来不同（去掉了坏节点、解开了 Base64、从文字里摘出了链接等）
  final bool changed;

  bool get ok => body != null && error == null;
}

/// 失败原因（中文）
abstract final class MuseImportText {
  static const empty = '内容为空：没有读到任何节点或订阅内容';
  static const unknown = '格式不明：内容不是通用订阅格式、节点链接、Base64 或 JSON 配置';
  static const webPage = '读到的是一个网页而不是订阅内容：链接可能已失效或需要先登录';
  static String allBad(int n, List<MuseSkippedNode> s) => '找到 $n 个节点，但都无法使用（${museSkipReasons(s)}）';
}

/// 跳过原因的简短汇总：同样的原因合并计数，最多列三种。
String museSkipReasons(List<MuseSkippedNode> skipped) {
  final counts = <String, int>{};
  for (final s in skipped) {
    counts.update(s.reason, (v) => v + 1, ifAbsent: () => 1);
  }
  final parts = counts.entries.take(3).map((e) => e.value > 1 ? '${e.key} ×${e.value}' : e.key).toList();
  if (counts.length > 3) parts.add('等');
  return parts.join('；');
}

/// 导入成功后的提示：「已导入 N 个节点」或「已导入 N 个，跳过 M 个（原因）」。
String museImportSummary(MuseImportResult r) =>
    r.skipped.isEmpty ? '已导入 ${r.imported} 个节点' : '已导入 ${r.imported} 个，跳过 ${r.skipped.length} 个（${museSkipReasons(r.skipped)}）';

/// 下载订阅时依次用的 UA（设置 › 节点 › 订阅 UA 的键）：先用设置里的，再换其他几种，最多四次。
List<String> museImportUserAgentOrder(String first) => [first, ...const ['auto', 'clash', 'v2ray', 'singbox'].where((k) => k != first)].take(4).toList();

/// 最近一次导入的整理结果（导入成功的提示用；只在本进程内，不持久化）。
MuseImportResult? museLastImport;

// ---------------------------------------------------------------- 归一

final _invisible = RegExp('[\u200B\u200C\u200D\u2060\uFEFF\u00AD]');

/// 去 BOM / 零宽字符，不换行空格与全角空格换成普通空格，统一换行，去掉每行行尾空白与首尾空行。
String museCleanImportText(String s) {
  final t = s.replaceAll(_invisible, '').replaceAll('\r\n', '\n').replaceAll('\r', '\n').replaceAll('\u00A0', ' ').replaceAll('\u3000', ' ');
  return t.split('\n').map((l) => l.trimRight()).join('\n').trim();
}

/// 整段内容只是一个 http(s) 订阅地址（前后可夹说明文字，如「订阅：https://…」）时返回这个地址；
/// 里面有节点链接、不止一个地址或像配置内容时返回 null。
String? museImportUrl(String raw) {
  final s = museCleanImportText(raw);
  if (s.isEmpty || museExtractNodeLinks(s).isNotEmpty) return null;
  if (s.startsWith('{') || s.startsWith('[') || RegExp(r'^proxies\s*:', multiLine: true).hasMatch(s)) return null;
  final urls = RegExp(r'https?://[^\s"<>，。；、）)】」]+', caseSensitive: false).allMatches(s).map((m) => _trimTail(m.group(0)!)).toSet().toList();
  if (urls.length != 1) return null;
  final u = Uri.tryParse(urls.single);
  if (u == null || u.host.isEmpty) return null;
  // 剩下的文字不能多到像一段配置（最多一行说明）
  final rest = s.replaceFirst(urls.single, '').trim();
  if (rest.split('\n').where((l) => l.trim().isNotEmpty).length > 1) return null;
  return urls.single;
}

// ---------------------------------------------------------------- 节点链接

/// 认得的节点链接协议（长的写在前面，ssr 在 ss 前、hysteria2 在 hysteria 前）
const museNodeSchemes = [
  'vmess', 'vless', 'trojan', 'ssr', 'ss', 'hysteria2', 'hysteria', 'hy2', 'tuic', 'anytls', 'socks5', 'socks', 'wireguard', 'wg', 'ssh', 'naive+https', 'naive+quic',
  // 1.42.0：内核（ray2sing）也认这些：Snell（v1–v6）、AmneziaWG、Mieru、带账号的 HTTP / HTTPS 代理（phttp / phttps）
  'snell', 'awg', 'mieru', 'phttps', 'phttp',
];

/// 1.42.0：带账号的 HTTP(S) 代理（http://用户:密码@主机:端口，无路径、无查询）写成内核认的 phttp(s)://，
/// 用户名和密码原样保留；不是这种形状（例如订阅地址）返回 null。
String? museHttpProxyLink(String line) {
  final m = RegExp(r'^(https?)://([^\s/@:?#]+):([^\s/@?#]*)@(\[[0-9A-Fa-f:.]+\]|[A-Za-z0-9.\-]+):(\d{1,5})/?(#.*)?$', caseSensitive: false).firstMatch(line.trim());
  if (m == null) return null;
  return 'p${m[1]!.toLowerCase()}://${m[2]}:${m[3]}@${m[4]}:${m[5]}${m[6] ?? ''}';
}

/// 1.42.0：交给内核前的写法统一：socks5:// → socks://（内核只认 socks://，默认就是 SOCKS5，用户名密码原样）。
String museNormalizeNodeLink(String link) {
  final i = link.indexOf('://');
  if (i <= 0) return link;
  final scheme = link.substring(0, i).toLowerCase();
  if (scheme == 'socks5') return 'socks${link.substring(i)}';
  return link;
}

final _linkRe = RegExp('(?<![A-Za-z0-9+.-])(?:${museNodeSchemes.map(RegExp.escape).join('|')})://[^\\s"\'<>`]+', caseSensitive: false);

String _trimTail(String s) => s.replaceFirst(RegExp(r'[，。；、）)\]】」』,;!！?？]+$'), '');

/// 文字里所有节点链接（夹在说明文字、表格、聊天记录里也能摘出来），按出现顺序、去重。
/// 一整行就是一条链接时整行算（名字里可以有空格，如「#新加坡 03」）；否则从文字里摘。
List<String> museExtractNodeLinks(String text) {
  final seen = <String>{};
  final out = <String>[];
  for (final raw in text.split('\n')) {
    final line = raw.trim();
    final hp = museHttpProxyLink(line);
    if (hp != null) {
      if (seen.add(hp)) out.add(hp);
      continue;
    }
    final whole = _lineLink(line);
    if (whole != null) {
      if (seen.add(whole)) out.add(whole);
      continue;
    }
    for (final m in _linkRe.allMatches(line)) {
      final l = _trimTail(m.group(0)!);
      if (seen.add(l)) out.add(l);
    }
  }
  return out;
}

/// 这一行从头到尾就是一条链接（# 后的名字里可以有空格；# 前不能有空白）
String? _lineLink(String line) {
  final m = _linkRe.matchAsPrefix(line);
  if (m == null) return null;
  final rest = line.substring(m.end);
  if (rest.isEmpty) return _trimTail(line);
  if (!m.group(0)!.contains('#')) return null;
  return line;
}

/// Base64 解码（标准 / URL 安全 / 缺填充 / 夹换行空格）；解不开或不是正常文字时返回 null。
String? museDecodeBase64Loose(String s) {
  final compact = s.replaceAll(RegExp(r'\s'), '');
  if (compact.isEmpty || !RegExp(r'^[A-Za-z0-9+/=_-]+$').hasMatch(compact)) return null;
  try {
    final norm = compact.replaceAll('=', '').replaceAll('-', '+').replaceAll('_', '/');
    if (norm.length % 4 == 1) return null;
    final bytes = base64.decode(norm.padRight((norm.length + 3) ~/ 4 * 4, '='));
    final text = utf8.decode(bytes, allowMalformed: true);
    final bad = text.runes.where((r) => r == 0xFFFD || (r < 0x20 && r != 0x0A && r != 0x0D && r != 0x09)).length;
    if (text.isEmpty || bad > text.length / 20) return null;
    return text;
  } catch (_) {
    return null;
  }
}

/// 链接的显示名（#后面那段）；没有时用协议名。
String museLinkName(String link) {
  final i = link.indexOf('#');
  if (i >= 0 && i < link.length - 1) {
    try {
      return Uri.decodeComponent(link.substring(i + 1));
    } catch (_) {
      return link.substring(i + 1);
    }
  }
  final scheme = link.split('://').first.toLowerCase();
  if (scheme == 'vmess') {
    final j = _vmessJson(link);
    final ps = j?['ps'];
    if (ps is String && ps.trim().isNotEmpty) return ps.trim();
  }
  return '$scheme 节点';
}

Map<String, dynamic>? _vmessJson(String link) {
  final body = link.substring(link.indexOf('://') + 3).split('#').first;
  final text = museDecodeBase64Loose(body);
  if (text == null) return null;
  try {
    final j = jsonDecode(text.trim());
    return j is Map<String, dynamic> ? j : null;
  } catch (_) {
    return null;
  }
}

bool _portOk(String p) {
  final t = p.trim();
  if (!RegExp(r'^\d{1,5}([,-]\d{1,5})*$').hasMatch(t)) return false;
  return t.split(RegExp('[,-]')).every((x) {
    final n = int.parse(x);
    return n >= 1 && n <= 65535;
  });
}

/// 协议缺端口时的默认（这些协议的分享链接允许不写端口）
const _portOptional = {'hysteria2', 'hy2', 'hysteria', 'trojan', 'anytls', 'naive+https', 'naive+quic', 'tuic'};

final _authorityRe = RegExp(r'^(?:[^@/?#]*@)?(\[[^\]/?#]*\]|[^:/?#\[\]]*)(?::([^/?#]*))?');

/// 检查一条节点链接，能用返回 null，否则返回中文原因。
String? museLinkProblem(String link) {
  final i = link.indexOf('://');
  if (i <= 0) return '不是节点链接';
  final scheme = link.substring(0, i).toLowerCase();
  if (!museNodeSchemes.contains(scheme)) return '不支持的类型 $scheme';
  final rest = link.substring(i + 3);
  if (rest.trim().isEmpty) return '链接不完整';
  switch (scheme) {
    case 'vmess':
      final j = _vmessJson(link);
      if (j != null) {
        final host = '${j['add'] ?? ''}'.trim();
        if (host.isEmpty) return '缺少服务器地址';
        if (!_portOk('${j['port'] ?? ''}')) return '端口无效';
        if ('${j['id'] ?? ''}'.trim().isEmpty) return '缺少用户 ID';
        return null;
      }
      return _uriProblem(scheme, rest, requireUser: true);
    case 'ssr':
      final text = museDecodeBase64Loose(rest.split('#').first);
      if (text == null) return '内容无法解码';
      final parts = text.split('/?').first.split(':');
      if (parts.length < 6) return '链接不完整';
      final port = parts[parts.length - 5];
      final host = parts.sublist(0, parts.length - 5).join(':');
      if (host.trim().isEmpty) return '缺少服务器地址';
      if (!_portOk(port)) return '端口无效';
      return null;
    case 'ss':
      final noName = rest.split('#').first;
      if (!noName.contains('@')) {
        // ss://BASE64(method:password@host:port)
        final text = museDecodeBase64Loose(noName.split('?').first.split('/').first);
        if (text == null || !text.contains('@')) return '内容无法解码';
        return _uriProblem(scheme, text, requireUser: true);
      }
      return _uriProblem(scheme, noName, requireUser: true);
    case 'wireguard' || 'wg':
      return _uriProblem(scheme, rest, requireUser: false);
    default:
      return _uriProblem(scheme, rest, requireUser: false);
  }
}

String? _uriProblem(String scheme, String rest, {required bool requireUser}) {
  final m = _authorityRe.firstMatch(rest);
  if (m == null) return '链接不完整';
  if (requireUser && !rest.split(RegExp('[/?#]')).first.contains('@') && scheme != 'vmess') return '缺少密码或用户信息';
  final host = (m.group(1) ?? '').replaceAll(RegExp(r'[\[\]]'), '').trim();
  if (host.isEmpty) return '缺少服务器地址';
  final port = m.group(2);
  if (port == null || port.isEmpty) return _portOptional.contains(scheme) ? null : '缺少端口';
  if (!_portOk(port)) return '端口无效';
  return null;
}

// ---------------------------------------------------------------- 通用订阅格式（YAML）

final _proxiesKey = RegExp(r'^proxies\s*:', multiLine: true);

/// 顶层 proxies: 下的每个条目（原文，含缩进）与它在全文里的行号范围。
List<({int start, int end, String text})> _yamlProxyItems(List<String> lines) {
  final out = <({int start, int end, String text})>[];
  var inProxies = false;
  int? itemIndent;
  int? start;
  void close(int end) {
    if (start != null) {
      var e = end;
      while (e > start! && lines[e - 1].trim().isEmpty) {
        e--;
      }
      out.add((start: start!, end: e, text: lines.sublist(start!, e).join('\n')));
    }
    start = null;
  }

  for (var i = 0; i < lines.length; i++) {
    final raw = lines[i];
    final t = raw.trimLeft();
    if (t.isEmpty || t.startsWith('#')) continue;
    final indent = raw.length - t.length;
    if (indent == 0 && !t.startsWith('- ') && t != '-') {
      close(i);
      inProxies = _proxiesKey.hasMatch(raw);
      itemIndent = null;
      // proxies: [ {…}, {…} ] 这种一行写完的流式列表不拆
      continue;
    }
    if (!inProxies) continue;
    if ((t.startsWith('- ') || t == '-') && (itemIndent == null || indent == itemIndent)) {
      itemIndent ??= indent;
      close(i);
      start = i;
    }
  }
  close(lines.length);
  return out;
}

String? _yamlField(String item, String key) {
  final m = RegExp('(?:^|[\\s{,-])$key\\s*:\\s*(?:"([^"]*)"|\'([^\']*)\'|([^,}\\n#]*))', multiLine: true).firstMatch(item);
  if (m == null) return null;
  return (m.group(1) ?? m.group(2) ?? m.group(3) ?? '').trim();
}

const _yamlNonNode = {'direct', 'reject', 'dns', 'pass', 'compatible'};

/// 一个 YAML 节点条目能不能用（null = 能）
String? museYamlProxyProblem(String item) {
  final type = (_yamlField(item, 'type') ?? '').toLowerCase();
  if (type.isEmpty) return '缺少类型';
  if (_yamlNonNode.contains(type)) return null;
  final server = _yamlField(item, 'server') ?? '';
  if (server.isEmpty) return '缺少服务器地址';
  final port = _yamlField(item, 'port') ?? '';
  final ports = _yamlField(item, 'ports') ?? '';
  if (port.isEmpty && ports.isEmpty) return '缺少端口';
  if (port.isNotEmpty && !_portOk(port)) return '端口无效';
  return null;
}

String _yamlName(String item) {
  final n = _yamlField(item, 'name');
  if (n != null && n.isNotEmpty) return n;
  return '${_yamlField(item, 'type') ?? '未命名'} 节点';
}

/// 没写 `proxies:` 的节点片段（`- {name: …, type: …}` 条目，或单个节点的 `name/type/server/port` 几行）补上表头。
String? _wrapBareYaml(String s) {
  final lines = s.split('\n');
  final firstReal = lines.firstWhere((l) => l.trim().isNotEmpty && !l.trimLeft().startsWith('#'), orElse: () => '');
  final hasType = RegExp(r'(^|[\s{,])type\s*:', multiLine: true).hasMatch(s);
  final hasServer = RegExp(r'(^|[\s{,])server\s*:', multiLine: true).hasMatch(s);
  if (!hasType || !hasServer) return null;
  if (firstReal.startsWith('- ')) return 'proxies:\n${lines.map((l) => '  $l').join('\n')}';
  if (RegExp(r'^(name|type|server)\s*:').hasMatch(firstReal)) {
    return 'proxies:\n${lines.indexed.map((e) => e.$1 == lines.indexOf(firstReal) ? '  - ${e.$2}' : '    ${e.$2}').join('\n')}';
  }
  return null;
}

MuseImportResult _yaml(String s, {required bool changed}) {
  final lines = s.split('\n');
  final items = _yamlProxyItems(lines);
  final skipped = <MuseSkippedNode>[];
  final bad = <int>{};
  var nodes = 0;
  for (final (i, it) in items.indexed) {
    final p = museYamlProxyProblem(it.text);
    if (p != null) {
      skipped.add(MuseSkippedNode(_yamlName(it.text), p));
      bad.add(i);
    } else if (!_yamlNonNode.contains((_yamlField(it.text, 'type') ?? '').toLowerCase())) {
      nodes++;
    }
  }
  if (items.isEmpty) {
    // proxies: 是一行写完的流式列表，或只靠 proxy-providers：交给内核
    final n = _flowCount(s);
    if (n == 0 && !RegExp(r'^proxy-providers\s*:', multiLine: true).hasMatch(s)) return const MuseImportResult.fail(MuseImportText.empty, format: MuseSubFormat.clash);
    return MuseImportResult(format: MuseSubFormat.clash, body: s, imported: n, changed: changed);
  }
  if (nodes == 0) return MuseImportResult.fail(skipped.isEmpty ? MuseImportText.empty : MuseImportText.allBad(skipped.length, skipped), format: MuseSubFormat.clash, skipped: skipped);
  if (bad.isEmpty) return MuseImportResult(format: MuseSubFormat.clash, body: s, imported: nodes, changed: changed);
  final drop = <int>{for (final i in bad) for (var l = items[i].start; l < items[i].end; l++) l};
  final kept = [for (final (i, l) in lines.indexed) if (!drop.contains(i)) l].join('\n');
  return MuseImportResult(format: MuseSubFormat.clash, body: kept, imported: nodes, skipped: skipped, changed: true);
}

int _flowCount(String s) => RegExp(r'\{[^{}]*\btype\s*:').allMatches(s).length;

// ---------------------------------------------------------------- JSON 配置

const _jsonGroupTypes = {'selector', 'urltest', 'direct', 'block', 'dns', 'loadbalance'};
const _jsonNeedServer = {'snell', 'shadowsocks', 'vmess', 'vless', 'trojan', 'hysteria', 'hysteria2', 'tuic', 'anytls', 'socks', 'http', 'shadowtls', 'ssh', 'naive', 'shadowsocksr'};

String? _jsonOutboundProblem(Object? o) {
  if (o is! Map) return '不是节点';
  final type = '${o['type'] ?? ''}'.toLowerCase();
  if (type.isEmpty) return '缺少类型';
  if (!_jsonNeedServer.contains(type)) return null;
  if ('${o['server'] ?? ''}'.trim().isEmpty) return '缺少服务器地址';
  final port = o['server_port'];
  if (port == null && o['server_ports'] == null) return '缺少端口';
  if (port != null && !_portOk('$port')) return '端口无效';
  return null;
}

MuseImportResult _json(String s, Object j, {required bool changed}) {
  // 旧式 vmess 分享 JSON（add / port / id）→ vmess 链接
  if (j is Map && j['add'] != null && j['port'] != null && j['id'] != null && j['outbounds'] == null) {
    final link = 'vmess://${base64.encode(utf8.encode(jsonEncode(j)))}';
    return _links([link], changed: true, format: MuseSubFormat.links);
  }
  if (j is Map && j['servers'] is List) {
    final n = (j['servers'] as List).length;
    return n == 0 ? const MuseImportResult.fail(MuseImportText.empty, format: MuseSubFormat.sip008) : MuseImportResult(format: MuseSubFormat.sip008, body: s, imported: n, changed: changed);
  }
  if (j is List && j.isNotEmpty && j.first is Map && (j.first as Map).containsKey('server_port') && (j.first as Map).containsKey('method')) {
    return MuseImportResult(format: MuseSubFormat.sip008, body: s, imported: j.length, changed: changed);
  }
  Map<String, dynamic> doc;
  var wrapped = false;
  if (j is Map && (j.containsKey('outbounds') || j.containsKey('endpoints'))) {
    doc = Map<String, dynamic>.from(j);
  } else if (j is List) {
    doc = {'outbounds': j};
    wrapped = true;
  } else if (j is Map && j['type'] != null) {
    doc = {
      'outbounds': [j],
    };
    wrapped = true;
  } else {
    return const MuseImportResult.fail(MuseImportText.unknown);
  }
  final skipped = <MuseSkippedNode>[];
  final removed = <String>{};
  var nodes = 0;
  List<Object?> clean(Object? list) {
    if (list is! List) return const [];
    final out = <Object?>[];
    for (final o in list) {
      final p = _jsonOutboundProblem(o);
      if (p != null) {
        final tag = o is Map ? '${o['tag'] ?? o['type'] ?? '未命名'}' : '未命名';
        skipped.add(MuseSkippedNode(tag, p));
        if (o is Map && o['tag'] is String) removed.add(o['tag'] as String);
        continue;
      }
      if (!_jsonGroupTypes.contains('${(o! as Map)['type']}'.toLowerCase())) nodes++;
      out.add(o);
    }
    return out;
  }

  final outbounds = clean(doc['outbounds']);
  final endpoints = clean(doc['endpoints']);
  if (nodes == 0) return MuseImportResult.fail(skipped.isEmpty ? MuseImportText.empty : MuseImportText.allBad(skipped.length, skipped), format: MuseSubFormat.singBox, skipped: skipped);
  if (skipped.isEmpty && !wrapped) return MuseImportResult(format: MuseSubFormat.singBox, body: s, imported: nodes, changed: changed);
  // 分组里引用了被跳过的节点：一并去掉引用（分组空了就整个去掉）
  final groups = <Object?>[];
  for (final o in outbounds) {
    final m = o! as Map;
    if (m['outbounds'] is List && removed.isNotEmpty) {
      final refs = (m['outbounds'] as List).where((t) => !removed.contains(t)).toList();
      if (refs.isEmpty) continue;
      final g = Map<String, dynamic>.from(m)..['outbounds'] = refs;
      if (removed.contains(g['default'])) g.remove('default');
      groups.add(g);
    } else {
      groups.add(m);
    }
  }
  doc['outbounds'] = groups;
  if (doc.containsKey('endpoints')) doc['endpoints'] = endpoints;
  return MuseImportResult(format: MuseSubFormat.singBox, body: const JsonEncoder.withIndent('  ').convert(doc), imported: nodes, skipped: skipped, changed: true);
}

// ---------------------------------------------------------------- 链接列表

/// 链接列表开头的说明行（#键: 值、//键: 值、STATUS=）原样保留：订阅名、流量、到期从这里读
bool _headerLine(String l) => ((l.startsWith('#') || l.startsWith('//')) && l.contains(':')) || l.startsWith('STATUS=');

MuseImportResult _links(List<String> links, {required bool changed, MuseSubFormat format = MuseSubFormat.links, List<String> header = const [], String? original}) {
  var dirty = changed;
  final skipped = <MuseSkippedNode>[];
  final good = <String>[];
  for (final l in links) {
    final p = museLinkProblem(l);
    if (p == null) {
      final n = museNormalizeNodeLink(l);
      if (n != l) dirty = true;
      good.add(n);
    } else {
      skipped.add(MuseSkippedNode(museLinkName(l), p));
    }
  }
  if (good.isEmpty) return MuseImportResult.fail(MuseImportText.allBad(links.length, skipped), format: format, skipped: skipped);
  if (!dirty && skipped.isEmpty && original != null) return MuseImportResult(format: format, body: original, imported: good.length);
  return MuseImportResult(format: format, body: [...header, ...good].join('\n'), imported: good.length, skipped: skipped, changed: true);
}

// ---------------------------------------------------------------- 入口

/// 整理一段订阅内容或粘贴内容（见文件头）。永不抛异常。
MuseImportResult museRescueImport(String raw) {
  try {
    return _rescue(raw, 0);
  } catch (_) {
    return const MuseImportResult.fail(MuseImportText.unknown);
  }
}

MuseImportResult _rescue(String raw, int depth) {
  final s = museCleanImportText(raw);
  final changed = s != raw.trim() || depth > 0;
  if (s.isEmpty) return const MuseImportResult.fail(MuseImportText.empty);
  if (museIsWireGuardConf(s)) return MuseImportResult(format: MuseSubFormat.unknown, body: s, imported: 1, changed: changed);
  if (s.startsWith('{') || s.startsWith('[')) {
    try {
      return _json(s, jsonDecode(s) as Object, changed: changed);
    } catch (_) {
      // 不是合法 JSON：往下按文字处理（里面可能夹着链接）
    }
  }
  MuseImportResult? yamlFail;
  if (_proxiesKey.hasMatch(s)) {
    final y = _yaml(s, changed: changed);
    // YAML 读不出节点、但文字里有节点链接：按链接走（多级兜底）
    if (y.ok || museExtractNodeLinks(s).isEmpty) return y;
    yamlFail = y;
  }
  final bare = _wrapBareYaml(s);
  if (bare != null && museExtractNodeLinks(s).isEmpty) return _yaml(bare, changed: true);
  final links = museExtractNodeLinks(s);
  if (links.isNotEmpty) {
    final lines = s.split('\n');
    final pure = lines.every((l) => l.trim().isEmpty || _headerLine(l.trim()) || museExtractNodeLinks(l).length == 1 && l.trim() == museExtractNodeLinks(l).single);
    final header = lines.map((l) => l.trim()).take(10).where(_headerLine).toList();
    return _links(links, changed: changed || !pure, header: header, original: pure ? s : null);
  }
  if (depth < 2) {
    final decoded = museDecodeBase64Loose(s);
    if (decoded != null && decoded.trim().isNotEmpty) {
      final inner = _rescue(decoded, depth + 1);
      if (inner.ok) {
        // 内容没坏：原样（Base64）交给内核，兼容内核也能直接读
        final keep = depth == 0 && inner.skipped.isEmpty && inner.format == MuseSubFormat.links && !_innerChanged(decoded, inner);
        return MuseImportResult(
          format: depth == 0 && inner.format == MuseSubFormat.links ? MuseSubFormat.base64 : inner.format,
          body: keep ? raw.trim() : inner.body,
          imported: inner.imported,
          skipped: inner.skipped,
          changed: !keep,
        );
      }
      if (inner.error != MuseImportText.unknown) return inner;
    }
  }
  if (yamlFail != null) return yamlFail;
  final lower = s.toLowerCase();
  if (lower.startsWith('<!doctype') || lower.startsWith('<html') || lower.contains('<body')) return const MuseImportResult.fail(MuseImportText.webPage);
  return const MuseImportResult.fail(MuseImportText.unknown);
}

bool _innerChanged(String decoded, MuseImportResult inner) => inner.body != museCleanImportText(decoded);

// ---------------------------------------------------------------- 内核兜底

/// 内核拒收整份内容时，按节点拆开的单位与拼回去的办法（null = 拆不开，如 WireGuard 配置）。
class MuseImportUnits {
  const MuseImportUnits(this.units, this.build, this.names, this.kind);
  final List<String> units;
  final MuseSubFormat kind;
  final String Function(List<String> units) build;
  final List<String> names;
}

MuseImportUnits? museImportUnits(String body) {
  final s = museCleanImportText(body);
  if (s.isEmpty || museIsWireGuardConf(s)) return null;
  if (s.startsWith('{') || s.startsWith('[')) {
    try {
      final j = jsonDecode(s);
      final list = j is Map ? [...((j['outbounds'] as List?) ?? const []), ...((j['endpoints'] as List?) ?? const [])] : (j is List ? j : const []);
      final nodes = list.whereType<Map>().where((o) => !_jsonGroupTypes.contains('${o['type']}'.toLowerCase())).toList();
      if (nodes.isEmpty) return null;
      return MuseImportUnits(
        [for (final o in nodes) jsonEncode(o)],
        (u) => jsonEncode({'outbounds': u.map(jsonDecode).toList()}),
        [for (final o in nodes) '${o['tag'] ?? o['type']}'],
        MuseSubFormat.singBox,
      );
    } catch (_) {
      return null;
    }
  }
  if (_proxiesKey.hasMatch(s)) {
    final items = _yamlProxyItems(s.split('\n')).where((it) => !_yamlNonNode.contains((_yamlField(it.text, 'type') ?? '').toLowerCase())).toList();
    if (items.isEmpty) return null;
    return MuseImportUnits([for (final it in items) it.text], (u) => 'proxies:\n${u.join('\n')}', [for (final it in items) _yamlName(it.text)], MuseSubFormat.clash);
  }
  var links = museExtractNodeLinks(s);
  if (links.isEmpty) {
    final d = museDecodeBase64Loose(s);
    if (d != null) links = museExtractNodeLinks(d);
  }
  if (links.isEmpty) return null;
  return MuseImportUnits(links, (u) => u.join('\n'), [for (final l in links) museLinkName(l)], MuseSubFormat.links);
}

/// 找出内核能用的那部分：整组试一次，不行就分成两半各自再试，直到单个节点（单个也不行就跳过）。
/// [ok] 用这些下标拼出的内容让内核检查一次；最多检查 [budget] 次，超出的部分按不可用处理。
/// 返回能用的下标（按原顺序）。
Future<List<int>> museKeepWorking(int n, Future<bool> Function(List<int> indexes) ok, {int budget = 40}) async {
  var calls = 0;
  Future<List<int>> solve(List<int> idx) async {
    if (idx.isEmpty || calls >= budget) return const [];
    calls++;
    if (await ok(idx)) return idx;
    if (idx.length == 1) return const [];
    final mid = idx.length ~/ 2;
    final a = await solve(idx.sublist(0, mid));
    final b = await solve(idx.sublist(mid));
    return [...a, ...b];
  }

  return solve(List.generate(n, (i) => i));
}

/// 1.35.2：YAML 订阅里每个节点条目的原文（节点卡背面读地址、端口用）。
List<String> museYamlProxyItemTexts(String s) => [for (final it in _yamlProxyItems(s.split('\n'))) it.text];

/// 1.35.2：YAML 节点条目里某个字段的值（没有时为 null）。
String? museYamlField(String item, String key) => _yamlField(item, key);

/// 1.35.2：vmess 链接里的 JSON（解不开时为 null）。
Map<String, dynamic>? museVmessJson(String link) => _vmessJson(link);
