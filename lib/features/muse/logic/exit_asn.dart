// 穿云 1.37.0 - 出口 IP 的国家 / 地区、ASN，以及机房还是家宽（纯逻辑 + 赛跑，测试 v1370_avail_test）。
// 免费、无需密钥的 4 个来源同时问（多源赛跑）：ip-api.com（带 hosting / mobile 标志，只有 http）、api.ipapi.is
// （带 is_datacenter 与 asn.type）、ipwho.is、api.ip.sb/geoip。先给出带「机房 / 家宽」标志的答案胜出；
// 都没有标志时用最先返回的 ASN，按运营商名字里的机房关键词判断（标明是推断）。只在诊断时跑一次，不轮询。
// Part of 穿云 (GPLv3).

import 'dart:async';
import 'dart:convert';

/// 出口网络的类型。
enum MuseNetKind {
  datacenter('机房'),
  residential('家宽'),
  mobile('移动网络'),
  unknown('未知');

  const MuseNetKind(this.title);

  final String title;
}

class MuseAsnInfo {
  const MuseAsnInfo({this.ip = '', this.country = '', this.asn = 0, this.org = '', this.kind = MuseNetKind.unknown, this.flagged = false, this.source = ''});

  final String ip;

  /// 两位国家 / 地区代码（大写，'' = 未知）
  final String country;
  final int asn;
  final String org;
  final MuseNetKind kind;

  /// [kind] 来自来源给的标志（true），还是按名字推断（false）
  final bool flagged;
  final String source;

  bool get valid => asn > 0 || country.isNotEmpty;

  /// 「AS16509 Amazon.com · 机房」
  String get summary {
    final as = asn > 0 ? 'AS$asn${org.isEmpty ? '' : ' $org'}' : org;
    final k = kind == MuseNetKind.unknown ? '类型未知' : (flagged ? kind.title : '${kind.title}（推断）');
    return [if (as.isNotEmpty) as, k].join(' · ');
  }

  MuseAsnInfo copyWith({MuseNetKind? kind, bool? flagged}) =>
      MuseAsnInfo(ip: ip, country: country, asn: asn, org: org, kind: kind ?? this.kind, flagged: flagged ?? this.flagged, source: source);
}

enum MuseAsnSourceKind { ipApi, ipapiIs, ipwho, ipsb }

class MuseAsnSource {
  const MuseAsnSource(this.kind, this.url);

  final MuseAsnSourceKind kind;

  /// 不带 IP 时问的就是请求方自己（经代理时 = 出口 IP）
  final String url;
}

const museAsnSources = [
  MuseAsnSource(MuseAsnSourceKind.ipApi, 'http://ip-api.com/json/?fields=status,query,countryCode,as,org,isp,hosting,mobile,proxy'),
  MuseAsnSource(MuseAsnSourceKind.ipapiIs, 'https://api.ipapi.is/'),
  MuseAsnSource(MuseAsnSourceKind.ipwho, 'https://ipwho.is/?fields=success,ip,country_code,connection'),
  MuseAsnSource(MuseAsnSourceKind.ipsb, 'https://api.ip.sb/geoip'),
];

/// 名字里带这些词的运营商按机房算（云厂商、主机商、VPS 商）。
const museDatacenterWords = [
  'amazon', 'aws', 'google cloud', 'google llc', 'microsoft', 'azure', 'oracle', 'alibaba', 'aliyun', 'tencent', 'huawei cloud',
  'digitalocean', 'linode', 'akamai', 'vultr', 'choopa', 'the constant company', 'ovh', 'hetzner', 'contabo', 'leaseweb',
  'm247', 'datacamp', 'cdn77', 'hostinger', 'hostwinds', 'racknerd', 'colocrossing', 'dedirock', 'bandwagon', 'it7',
  'psychz', 'quadranet', 'multacom', 'zenlayer', 'cloudflare', 'fastly', 'g-core', 'gcore', 'kamatera', 'scaleway',
  'online s.a.s', 'ionos', 'servers.com', 'serverion', 'buyvm', 'frantech', 'greencloud', 'dmit', 'cogent', 'hosting',
  'datacenter', 'data center', 'server', 'cloud', 'vps', 'colo',
];

/// 名字里带这些词的按家宽算（常见的家庭宽带运营商）。
const museResidentialWords = [
  'comcast', 'charter', 'spectrum', 'verizon', 'at&t', 'att services', 'cox communications', 'centurylink', 'lumen', 'frontier',
  'optimum', 'altice', 'mediacom', 'windstream', 'rcn', 'astound', 'google fiber', 'ziply', 'bell canada', 'rogers', 'shaw',
  'telus', 'ntt', 'kddi', 'softbank', 'so-net', 'biglobe', 'chunghwa', 'hinet', 'pccw', 'hkbn', 'singtel', 'starhub',
  'virgin media', 'british telecom', 'sky broadband', 'deutsche telekom', 'vodafone', 'orange', 'telefonica', 'kt corporation',
  'sk broadband', 'lg uplus', 'telstra', 'optus',
];

MuseNetKind museGuessNetKind(String org) {
  final o = org.toLowerCase();
  if (o.isEmpty) return MuseNetKind.unknown;
  if (museResidentialWords.any(o.contains)) return MuseNetKind.residential;
  if (museDatacenterWords.any(o.contains)) return MuseNetKind.datacenter;
  return MuseNetKind.unknown;
}

int _asnOf(Object? v) {
  if (v is int) return v;
  final m = RegExp(r'(?:AS)?(\d{1,10})', caseSensitive: false).firstMatch('${v ?? ''}');
  return m == null ? 0 : int.tryParse(m[1]!) ?? 0;
}

String _cc(Object? v) {
  final c = '${v ?? ''}'.trim().toUpperCase();
  return RegExp(r'^[A-Z]{2}$').hasMatch(c) && c != 'XX' ? c : '';
}

/// 一个来源的回答 → 信息（认不出 = null）。
MuseAsnInfo? museParseAsn(MuseAsnSourceKind kind, String body) {
  Map<dynamic, dynamic> j;
  try {
    final d = jsonDecode(body);
    if (d is! Map) return null;
    j = d;
  } catch (_) {
    return null;
  }
  MuseAsnInfo? out;
  switch (kind) {
    case MuseAsnSourceKind.ipApi:
      if (j['status'] != 'success') return null;
      final asText = '${j['as'] ?? ''}';
      final org = asText.replaceFirst(RegExp(r'^AS\d+\s*'), '').trim();
      final hosting = j['hosting'] == true, mobile = j['mobile'] == true;
      final hasFlag = j.containsKey('hosting');
      out = MuseAsnInfo(
        ip: '${j['query'] ?? ''}',
        country: _cc(j['countryCode']),
        asn: _asnOf(asText),
        org: org.isEmpty ? '${j['isp'] ?? ''}' : org,
        kind: hosting ? MuseNetKind.datacenter : (mobile ? MuseNetKind.mobile : (hasFlag ? MuseNetKind.residential : MuseNetKind.unknown)),
        flagged: hasFlag,
        source: 'ip-api.com',
      );
    case MuseAsnSourceKind.ipapiIs:
      final asn = j['asn'] is Map ? j['asn'] as Map : const {};
      final loc = j['location'] is Map ? j['location'] as Map : const {};
      final type = '${asn['type'] ?? ''}'.toLowerCase();
      final dc = j['is_datacenter'] == true || type == 'hosting';
      final mobile = j['is_mobile'] == true;
      final hasFlag = j.containsKey('is_datacenter') || type.isNotEmpty;
      out = MuseAsnInfo(
        ip: '${j['ip'] ?? ''}',
        country: _cc(loc['country_code']),
        asn: _asnOf(asn['asn']),
        org: '${asn['org'] ?? ''}',
        kind: dc ? MuseNetKind.datacenter : (mobile ? MuseNetKind.mobile : (type == 'isp' || hasFlag ? MuseNetKind.residential : MuseNetKind.unknown)),
        flagged: hasFlag,
        source: 'ipapi.is',
      );
    case MuseAsnSourceKind.ipwho:
      if (j['success'] == false) return null;
      final c = j['connection'] is Map ? j['connection'] as Map : const {};
      out = MuseAsnInfo(ip: '${j['ip'] ?? ''}', country: _cc(j['country_code']), asn: _asnOf(c['asn']), org: '${c['org'] ?? c['isp'] ?? ''}', source: 'ipwho.is');
    case MuseAsnSourceKind.ipsb:
      out = MuseAsnInfo(
        ip: '${j['ip'] ?? ''}',
        country: _cc(j['country_code']),
        asn: _asnOf(j['asn']),
        org: '${j['asn_organization'] ?? j['organization'] ?? ''}',
        source: 'ip.sb',
      );
  }
  if (!out.valid) return null;
  if (out.kind == MuseNetKind.unknown) out = out.copyWith(kind: museGuessNetKind(out.org), flagged: false);
  return out;
}

/// GET [url] → (状态码, 正文)；没回应 = null。
typedef MuseAsnGet = Future<(int, String)?> Function(String url);

/// 多源赛跑：带「机房 / 家宽」标志的答案一到就用；全部回来（或到 [timeout]）还没有标志时，用最先到的那个。
Future<MuseAsnInfo?> museRaceAsn(MuseAsnGet get, {List<MuseAsnSource> sources = museAsnSources, Duration timeout = const Duration(seconds: 8)}) async {
  final done = Completer<MuseAsnInfo?>();
  MuseAsnInfo? first;
  var left = sources.length;
  for (final s in sources) {
    unawaited(() async {
      MuseAsnInfo? info;
      try {
        final r = await get(s.url);
        if (r != null && r.$1 >= 200 && r.$1 < 300) info = museParseAsn(s.kind, r.$2);
      } catch (_) {}
      left--;
      if (done.isCompleted) return;
      if (info != null) {
        first ??= info;
        if (info.flagged) return done.complete(info);
      }
      if (left == 0) done.complete(first);
    }());
  }
  return done.future.timeout(timeout, onTimeout: () => first);
}
