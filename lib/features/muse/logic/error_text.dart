// 穿云 1.35.2 错误提示全部中文：所有用户可见的错误（提示条、弹窗、系统通知、日志页摘要）都先经过这里。
//   * 内核（sing-box）返回的英文错误、Dart / 平台异常、HTTP 状态码、超时、证书错误：常见的逐条映射成「标题 + 一句说明」；
//   * 认不出的：标题「未知错误」，原文简短保留，界面上可展开查看；
//   * 已经是中文的文字原样返回；「中文前缀：英文原因」只换掉后半句。
// 纯逻辑（测试 v1352_errors_test；v1352_text_scan_test 扫描 lib 里的用户可见字符串）。
// Part of 穿云 (GPLv3).

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:hiddify/features/muse/logic/connect_flow.dart' show museFriendlyError;

class MuseErrorText {
  const MuseErrorText(this.title, this.hint, {this.raw = '', this.unknown = false});

  /// 一句话标题（「连接超时」）
  final String title;

  /// 说明 + 建议（可空）
  final String hint;

  /// 原文（可展开查看；已脱去换行，最多 [museErrorRawMax] 字）
  final String raw;

  /// 认不出 = 「未知错误」
  final bool unknown;

  /// 提示条里用的一句：「连接超时：服务器没有回应…」
  String get line => hint.isEmpty ? title : '$title：$hint';
}

/// 原文保留多长
const museErrorRawMax = 300;

/// 技术名词白名单：这些词连在一起不算「英文句子」（协议名、缩写、服务名、文件格式等）。
const museEnglishWhitelist = <String>{
  'vless', 'vmess', 'trojan', 'shadowsocks', 'shadowtls', 'hysteria', 'hysteria2', 'tuic', 'wireguard', 'reality', 'naive',
  'socks', 'socks5', 'http', 'https', 'tls', 'sni', 'dns', 'doh', 'dot', 'quic', 'tcp', 'udp', 'ipv4', 'ipv6', 'tun', 'mtu',
  'grpc', 'ws', 'websocket', 'xtls', 'utls', 'alpn', 'asn', 'isp', 'ip', 'url', 'api', 'id', 'uuid', 'json', 'yaml', 'base64',
  'clash', 'sing', 'box', 'singbox', 'mixed', 'fake', 'geoip', 'geosite', 'wi', 'fi', 'wifi', 'vpn', 'pac', 'ss', 'ssr',
  'google', 'chatgpt', 'openai', 'netflix', 'cloudflare', 'github', 'disney', 'hbo', 'prime', 'video', 'docker', 'hub',
  'pypi', 'npm', 'youtube', 'telegram', 'windows', 'android', 'mac', 'macos', 'linux', 'emoji', 'ms', 'kb', 'mb', 'gb', 'tb',
  'cdn', 'cgi', 'trace', 'proxy', 'direct', 'block', 'rule', 'global', 'lan', 'nat', 'icmp', 'stun', 'ntp', 'ok', 'ca', 'pem',
  'sha', 'sha256', 'md5', 'hcore', 'core', 'mrs', 'srs', 'zip', 'apk', 'exe', 'msix', 'txt', 'csv', 'utf', 'gzip', 'qr',
  'domain', 'suffix', 'keyword', 'regex', 'cidr', 'match', 'final', 'select', 'urltest', 'fallback', 'balance', 'lowest',
  'inter', 'noto', 'sans', 'sc', 'hei', 'muse', 'ofl', 'gpl', 'gplv3', 'hiddify', 'chuanyun',
};

final _words = RegExp(r"[A-Za-z][A-Za-z'’]*");

/// 文字里有没有「英文句子」：连续两个以上不在白名单里的英文单词（单词间只隔空格 / 逗号）。
bool museHasEnglishSentence(String s) {
  final t = s.replaceAll(RegExp(r'\$\{[^}]*(?:\}|$)|\$\w+'), ' ');
  var run = 0;
  var lastEnd = -1;
  for (final m in _words.allMatches(t)) {
    final w = m.group(0)!.toLowerCase().replaceAll(RegExp(r"['’].*"), '');
    final gap = lastEnd < 0 ? '' : t.substring(lastEnd, m.start);
    final joined = lastEnd >= 0 && RegExp(r'^[ ,]+$').hasMatch(gap);
    final counts = w.length >= 2 && !museEnglishWhitelist.contains(w);
    if (!counts) {
      run = 0;
    } else {
      run = joined && run > 0 ? run + 1 : 1;
      if (run >= 2) return true;
    }
    lastEnd = m.end;
  }
  return false;
}

bool _hasCjk(String s) => RegExp(r'[\u4e00-\u9fff]').hasMatch(s);

/// 需要换成中文吗：有英文句子，或者整段没有中文、却有不在白名单里的英文词（如「dial tcp: i/o timeout」）。
bool museNeedsChinese(String s) {
  if (museHasEnglishSentence(s)) return true;
  if (_hasCjk(s)) return false;
  for (final m in _words.allMatches(s)) {
    final w = m.group(0)!.toLowerCase();
    if (w.length >= 3 && !museEnglishWhitelist.contains(w)) return true;
  }
  return false;
}

String _short(String raw) {
  final one = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
  return one.length > museErrorRawMax ? '${one.substring(0, museErrorRawMax)}…' : one;
}

/// 原文去掉常见的包装前缀（「Exception: 」「GrpcError: 」等），留下真正的原因。
String _unwrap(String s) => s
    .replaceFirst(RegExp(r'^(Exception|Error|PlatformException|GrpcError|SocketException|HttpException|HandshakeException|TlsException|FormatException|TimeoutException)\s*[:(]\s*'), '')
    .trim();

/// HTTP 状态码 → 说明（null = 不是错误码）
MuseErrorText? museHttpStatusText(int code) => switch (code) {
  400 => const MuseErrorText('请求无效（HTTP 400）', '服务器认为请求不对，链接可能有误'),
  401 || 407 => MuseErrorText('需要验证（HTTP $code）', '服务器要求登录或令牌，链接可能已失效'),
  403 => const MuseErrorText('拒绝访问（HTTP 403）', '服务器拒绝了请求：链接失效、令牌过期或地区受限'),
  404 => const MuseErrorText('找不到（HTTP 404）', '地址不存在：链接可能已更换或订阅已删除'),
  408 => const MuseErrorText('请求超时（HTTP 408）', '服务器等待太久，稍后再试'),
  410 => const MuseErrorText('已失效（HTTP 410）', '这个地址已经不再提供'),
  429 => const MuseErrorText('请求太频繁（HTTP 429）', '服务器限制了访问次数，过几分钟再试'),
  >= 500 && < 600 => MuseErrorText('服务器出错（HTTP $code）', '对方服务器暂时出了问题，稍后再试'),
  _ => null,
};

/// 不走 [museFriendlyError] 的那些常见英文错误（内核与 Dart / 平台）。顺序 = 优先级。
final _table = <(List<String>, MuseErrorText)>[
  (['reality verification failed', 'reality: '], const MuseErrorText('REALITY 校验失败', '节点的公钥、短 ID 或伪装域名不对，或已被更换。请更新订阅后再试')),
  (['authentication failed', 'auth failed', 'invalid user', 'bad password', 'unauthorized'], const MuseErrorText('认证失败', '密码、UUID 或用户名不对，或账号已到期。请更新订阅')),
  (['handshake', 'wrong version number', 'protocol version', 'tls alert', 'remote error: tls'], const MuseErrorText('握手失败', '连上了服务器但加密握手没成功。检查设备时间，或换个节点')),
  (['decode config', 'parse config', 'unmarshal', 'json: ', 'invalid character', 'unexpected end of json'], const MuseErrorText('配置读取失败', '配置内容格式不对。请更新订阅，或检查自定义规则')),
  (['unknown outbound', 'outbound not found', 'missing outbound', 'outbound/'], const MuseErrorText('节点配置有误', '配置里引用了不存在或无法使用的节点。请更新订阅')),
  (['initialize inbound', 'start inbound', 'inbound/'], const MuseErrorText('本地入口启动失败', '代理端口或 TUN 没能打开。请检查端口是否被占用')),
  (['rule-set', 'rule set', 'parse rule', 'initialize rule'], const MuseErrorText('分流规则加载失败', '某条规则或规则集读不出来。请检查分流规则')),
  (['unsupported', 'not supported', 'not implemented'], const MuseErrorText('不支持的设置', '内核不支持这个协议或选项。请换个节点或更新穿云')),
  (['context canceled', 'operation canceled', 'cancelled', 'canceled'], const MuseErrorText('已取消', '操作被中途取消')),
  (['no available', 'no route', 'unreachable'], const MuseErrorText('网络不可达', '设备当前没有可用网络，或到服务器的路由不通')),
  (['failed host lookup', 'nodename nor servname', 'name or service not known', 'temporary failure in name resolution'], const MuseErrorText('域名解析失败', '找不到服务器的地址。检查网络，或在 设置 › 网络 里换一个 DNS')),
  (['connection closed', 'connection terminated', 'broken pipe', 'connection abort', 'software caused connection abort'], const MuseErrorText('连接被中途切断', '网络不稳定或节点已失效。稍后再试，或换个节点')),
  (['too many open files', 'out of memory', 'cannot allocate'], const MuseErrorText('系统资源不足', '设备内存或文件句柄不够用。关闭一些应用后再试')),
  (['no space left', 'disk full'], const MuseErrorText('存储空间不足', '设备存储已满，清理一些空间后再试')),
  (['read-only file system', 'file system exception', 'filesystemexception', 'cannot open file', 'no such file'], const MuseErrorText('文件读写失败', '读不到或写不进需要的文件。请检查存储权限和空间')),
  (['service unavailable', 'unavailable', 'connection to the core', 'core is not running', 'grpc'], const MuseErrorText('内核暂不可用', '穿云的内核没有响应。请断开后重新连接')),
  (['vpn permission', 'vpnservice', 'prepare vpn', 'vpn not prepared'], const MuseErrorText('缺少 VPN 权限', '系统没有允许穿云建立 VPN。请点「重新授权」，在系统弹窗里选「允许」')),
  (['notification permission', 'post_notifications'], const MuseErrorText('缺少通知权限', '没有通知权限时系统可能会结束后台连接。请在系统设置里允许通知')),
  (['format', 'invalid', 'malformed', 'bad request'], const MuseErrorText('内容格式不对', '收到的内容无法识别。请检查链接或内容是否完整')),
];

/// 任何错误（异常对象或文字）→ 中文说明。
MuseErrorText museErrorText(Object? error) {
  if (error == null) return const MuseErrorText('未知错误', '', unknown: true);
  final raw = switch (error) {
    PlatformException(:final code, :final message) => [code, ?message].join(': '),
    _ => '$error',
  };
  final short = _short(_unwrap(raw));
  // 已经是中文（没有英文句子）：原样当标题
  if (!museNeedsChinese(raw) && _hasCjk(raw)) return MuseErrorText(raw.trim(), '');
  // 类型优先
  final byType = switch (error) {
    TimeoutException() => const MuseErrorText('连接超时', '服务器没有回应：网络不稳定、节点失效或被限速。换个节点或稍后再试'),
    HandshakeException() || TlsException() =>
      museFriendlyError(raw) != null ? null : const MuseErrorText('握手失败', '连上了服务器但加密握手没成功。检查设备时间，或换个节点'),
    _ => null,
  };
  if (byType != null) return MuseErrorText(byType.title, byType.hint, raw: short);
  // HTTP 状态码
  final code = RegExp(r'(?:HTTP|status)[^0-9\n]{0,14}(\d{3})\b', caseSensitive: false).firstMatch(raw)?.group(1);
  final http = code == null ? null : museHttpStatusText(int.parse(code));
  if (http != null) return MuseErrorText(http.title, http.hint, raw: short);
  // 已有的连接错误映射（证书 / 时间 / 端口 / 拒绝 / 重置 / 解析 / 超时 / 权限 / 不可达）
  final f = museFriendlyError(raw);
  if (f != null) return MuseErrorText(f.title, f.hint, raw: short);
  final lower = raw.toLowerCase();
  for (final (words, text) in _table) {
    if (words.any(lower.contains)) return MuseErrorText(text.title, text.hint, raw: short);
  }
  return MuseErrorText('未知错误', '', raw: short, unknown: true);
}

/// 给界面的一句：已经是中文就原样；纯英文换成「标题：说明」（认不出 = 「未知错误」，原文另行可展开）；
/// [error] 时「中文前缀：英文原因」只把原因换成中文标题。夹着用户自己的名字（节点名、订阅名、Wi‑Fi 名）的中文句子不动。
/// 非错误（[error] = false）的纯英文只有认得出才换，认不出原样。
String museUserText(String s, {bool error = true}) {
  if (!museNeedsChinese(s)) return s;
  if (!_hasCjk(s)) {
    // 非错误里的命令行 / 链接（终端代理命令等）原样
    if (!error && (s.contains('://') || s.contains('='))) return s;
    final e = museErrorText(s);
    return e.unknown && !error ? s : e.line;
  }
  if (!error) return s;
  final m = RegExp(r'^([^:：]*[\u4e00-\u9fff][^:：]*)[:：]\s*(.+)$', dotAll: true).firstMatch(s);
  final tail = m?.group(2) ?? '';
  if (m != null && !_hasCjk(tail) && museNeedsChinese(tail) && !museNeedsChinese(m.group(1)!)) {
    return '${m.group(1)!.trim()}：${museErrorText(tail).title}';
  }
  return s;
}

/// 弹窗用的（标题, 正文, 原文）：标题与正文都是中文；有英文原文时单独给出，界面放在可展开的「查看原文」里。
({String type, String? message, String raw}) museChinesePair(({String type, String? message}) err) {
  final typeEn = museNeedsChinese(err.type);
  final msg = err.message ?? '';
  // 正文里可能已带「详细信息：英文」（museFriendlyPresent）或「原文：英文」：前半句是中文就拆开
  for (final marker in const ['原文：', '详细信息：']) {
    final at = msg.indexOf(marker);
    if (typeEn || at < 0) continue;
    final head = msg.substring(0, at).trim();
    final rawPart = msg.substring(at + marker.length).trim();
    if (!museNeedsChinese(head)) return (type: err.type, message: head.isEmpty ? null : head, raw: _short(rawPart));
  }
  final msgEn = museNeedsChinese(msg);
  if (!typeEn && !msgEn) return (type: err.type, message: err.message, raw: '');
  final e = museErrorText(msgEn ? msg : err.type);
  final type = typeEn ? e.title : err.type;
  final message = msgEn ? (e.unknown ? (typeEn ? null : '未知错误') : (typeEn ? e.hint : e.line)) : err.message;
  return (type: type, message: (message ?? '').isEmpty ? null : message, raw: _short([if (typeEn) err.type, if (msgEn) msg].join('\n')));
}

/// 日志页的中文摘要：错误 / 警告行认得出就给一句标题，认不出给「未知错误」；其他级别不加摘要（null）。
String? museLogSummary(String level, String text) {
  if (level != 'error' && level != 'warning') return null;
  if (!museNeedsChinese(text)) return null;
  final e = museErrorText(text);
  return e.unknown ? '未知错误' : e.title;
}

/// [error] 是不是 Dart 的网络类异常（给调用方决定要不要提示「检查网络」用）
bool museIsNetworkError(Object? error) => error is SocketException || error is TimeoutException || error is HttpException || error is HandshakeException;
