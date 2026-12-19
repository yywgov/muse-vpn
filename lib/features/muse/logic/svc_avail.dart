// 穿云 1.37.0 - 诊断「常用服务可用性」（纯逻辑，测试 v1370_avail_test）。
// 旧的外网检查只探 https://www.google.com/generate_204：Google 通了不等于 Gemini 能用（Gemini 按地区和
// IP 信誉拦截）。这里对 Gemini、ChatGPT、Claude、YouTube、Netflix 各做一次真实请求（经本机代理端口，与其他
// 应用同路），判定特征参考开源的流媒体 / AI 解锁检测脚本（lmc999/RegionRestrictionCheck）：
//   * Gemini：首页内嵌的功能开关 45631641 = true 为可用、false 为地区不支持；页面里 `,2,1,200,"USA"` 是 Google
//     判定的地区（三位代码）；跳到 /sorry/ 或 429 = Google 认为这个 IP 流量异常（被拒）；跳到 faq / 不支持页面
//     = 地区不支持。能连上但没有开关、地区又在不支持名单里，也判地区不支持（不会「能连上就算正常」）。
//   * ChatGPT：api.openai.com/compliance/cookie_requirements 回 unsupported_country = 地区不支持；
//     chatgpt.com/cdn-cgi/trace 的 loc 给地区。
//   * Claude：跳到 anthropic.com/app-unavailable-in-region = 地区不支持；claude.ai/cdn-cgi/trace 给地区。
//   * YouTube：Premium 页「Premium is not available in your country」或跳到 google.cn = 地区不支持；INNERTUBE_CONTEXT_GL 给地区。
//   * Netflix：两部片（自制 81280792 / 授权 70143836）都显示「Oh no!」= 只有自制剧（判地区不支持）；403 = IP 被拒。
// 每项结果四种：可用 / 地区不支持 / IP 被拒 / 连不上，都带中文原因和建议。只在用户点「诊断」或节点卡上的
// 「检测」时运行，同时最多 [museAvailConcurrency] 个请求，不后台轮询。结果按节点缓存（[MuseAvailCache]）。
// Part of 穿云 (GPLv3).

import 'dart:async';
import 'dart:convert';
import 'dart:io';

enum MuseAvail {
  ok('可用'),
  region('地区不支持'),
  denied('IP 被拒'),
  unreachable('连不上');

  const MuseAvail(this.title);

  final String title;

  bool get bad => this != MuseAvail.ok;
}

/// 请求失败的种类（连不上时用来说清原因）。
enum MuseFetchError {
  timeout('请求超时'),
  cert('证书错误'),
  refused('连接被拒绝'),
  reset('连接被重置'),
  dns('域名解析失败'),
  other('连接失败');

  const MuseFetchError(this.title);

  final String title;
}

/// 一次请求的结果：状态码、跳转目标、正文开头，或失败种类。
class MuseProbeAnswer {
  const MuseProbeAnswer({this.status = 0, this.location = '', this.body = '', this.error, this.finalUrl = ''});

  const MuseProbeAnswer.failed(MuseFetchError this.error) : status = 0, location = '', body = '', finalUrl = '';

  final int status;
  final String location;
  final String body;
  final MuseFetchError? error;

  /// 跟随跳转后的最后地址（跳转链里任何一步都看）
  final String finalUrl;

  bool get failed => error != null;

  /// 跳转地址与最后地址合在一起（小写），判断「跳到了哪里」时用。
  String get where => '$location $finalUrl'.toLowerCase();
}

typedef MuseProbeGet = Future<MuseProbeAnswer> Function(String url, {Map<String, String> headers});

/// 一项服务的结论。
class MuseAvailResult {
  const MuseAvailResult(this.key, this.avail, {required this.reason, required this.advice, this.region, this.ms});

  final String key;
  final MuseAvail avail;

  /// 中文原因（一句）
  final String reason;

  /// 中文建议（一句；可用时为空）
  final String advice;

  /// 服务看到的地区（两位代码，大写）
  final String? region;
  final int? ms;

  Map<String, Object?> toJson() => {'k': key, 'a': avail.name, 'r': reason, 'd': advice, 'g': region, 'ms': ms};

  static MuseAvailResult? fromJson(Object? j) {
    if (j is! Map) return null;
    final a = MuseAvail.values.where((e) => e.name == j['a']).firstOrNull;
    if (a == null || j['k'] is! String) return null;
    return MuseAvailResult(
      j['k'] as String,
      a,
      reason: '${j['r'] ?? ''}',
      advice: '${j['d'] ?? ''}',
      region: j['g'] is String ? j['g'] as String : null,
      ms: j['ms'] is int ? j['ms'] as int : null,
    );
  }
}

class MuseAvailService {
  const MuseAvailService(this.key, this.name);

  final String key;
  final String name;
}

/// 检测的 5 项（顺序即显示顺序）。
const museAvailServices = [
  MuseAvailService('gemini', 'Gemini'),
  MuseAvailService('chatgpt', 'ChatGPT'),
  MuseAvailService('claude', 'Claude'),
  MuseAvailService('youtube', 'YouTube'),
  MuseAvailService('netflix', 'Netflix'),
];

String museAvailName(String key) => museAvailServices.where((s) => s.key == key).firstOrNull?.name ?? key;

/// 同时最多几个请求；每项的上限时间。
const museAvailConcurrency = 2;
const museAvailTimeout = Duration(seconds: 12);

/// Gemini、ChatGPT、Claude 官方不提供服务的地区（发布的名单，故意只列最常见的）。
const museAiUnsupported = {'CN', 'HK', 'MO', 'RU', 'BY', 'IR', 'KP', 'SY', 'CU'};

/// Google 页面里的三位地区代码 → 两位（常见的；认不出返回 null）。
const _alpha3 = <String, String>{
  'USA': 'US', 'CAN': 'CA', 'GBR': 'GB', 'DEU': 'DE', 'FRA': 'FR', 'NLD': 'NL', 'JPN': 'JP', 'KOR': 'KR',
  'SGP': 'SG', 'TWN': 'TW', 'HKG': 'HK', 'MAC': 'MO', 'CHN': 'CN', 'AUS': 'AU', 'NZL': 'NZ', 'IND': 'IN',
  'MYS': 'MY', 'THA': 'TH', 'VNM': 'VN', 'PHL': 'PH', 'IDN': 'ID', 'TUR': 'TR', 'RUS': 'RU', 'BLR': 'BY',
  'IRN': 'IR', 'PRK': 'KP', 'SYR': 'SY', 'CUB': 'CU', 'BRA': 'BR', 'ARG': 'AR', 'MEX': 'MX', 'ITA': 'IT',
  'ESP': 'ES', 'CHE': 'CH', 'SWE': 'SE', 'IRL': 'IE', 'ARE': 'AE', 'ISR': 'IL', 'POL': 'PL', 'UKR': 'UA',
  'FIN': 'FI', 'NOR': 'NO', 'DNK': 'DK', 'AUT': 'AT', 'BEL': 'BE', 'ZAF': 'ZA', 'PRT': 'PT', 'CZE': 'CZ',
};

String? museAlpha3To2(String code) => _alpha3[code.toUpperCase()];

String? _two(RegExp re, String s) {
  final v = re.firstMatch(s)?.group(1);
  return v == null || v.length != 2 ? null : v.toUpperCase();
}

/// 连不上：失败种类 → 中文原因与建议。
MuseAvailResult museAvailUnreachable(String key, MuseFetchError e) {
  final name = museAvailName(key);
  return switch (e) {
    MuseFetchError.timeout => MuseAvailResult(key, MuseAvail.unreachable, reason: '$name 请求超时，节点没有在 12 秒内返回', advice: '节点可能拥堵或被限速，换一个节点再测'),
    MuseFetchError.cert => MuseAvailResult(
      key,
      MuseAvail.unreachable,
      reason: '$name 的证书校验失败，连接可能被中途篡改',
      advice: '检查手机时间是否准确；仍然失败请换一个节点，不要在这个节点上登录账号',
    ),
    MuseFetchError.refused || MuseFetchError.reset => MuseAvailResult(
      key,
      MuseAvail.unreachable,
      reason: '$name ${e.title}，可能被节点或规则拦下',
      advice: '确认没有把它加进屏蔽规则，再换一个节点试试',
    ),
    MuseFetchError.dns => MuseAvailResult(key, MuseAvail.unreachable, reason: '$name 域名解析失败', advice: '在 设置 › 网络 换一个远程 DNS 后再测'),
    MuseFetchError.other => MuseAvailResult(key, MuseAvail.unreachable, reason: '$name 连接失败', advice: '换一个节点再测'),
  };
}

// ---------------------------------------------------------------- Gemini

/// Gemini 首页里的可用开关：true / false / 没找到（null）。两种写法都认：`45631641,null,true` 与 `"45631641":true`（转义的也认）。
bool? museGeminiFlag(String body) {
  final m = RegExp(r'45631641(?:\\?"?:|,null,)(true|false)').firstMatch(body);
  return m == null ? null : m[1] == 'true';
}

/// Google 判定的地区：页面里的 `,2,1,200,"USA"`（三位）→ 两位代码；认不出三位时原样返回三位。
String? museGoogleRegion(String body) {
  final m = RegExp(r',2,1,200,\\?"([A-Z]{3})\\?"').firstMatch(body);
  if (m == null) return null;
  return museAlpha3To2(m[1]!) ?? m[1];
}

/// Gemini 的结论。判定依据是页面有没有给出「地区不支持」，不是能不能连上。
MuseAvailResult museGeminiAvail(MuseProbeAnswer a) {
  const k = 'gemini';
  if (a.failed) return museAvailUnreachable(k, a.error!);
  final where = a.where;
  final region = museGoogleRegion(a.body);
  final flag = museGeminiFlag(a.body);
  final at = region == null ? '' : '（Google 判定的地区：${_regionLabel(region)}）';
  if (where.contains('/sorry/') || a.status == 429) {
    return const MuseAvailResult(
      k,
      MuseAvail.denied,
      reason: 'Google 认为这个出口 IP 的流量异常，要求人机验证',
      advice: '这个 IP 被很多人共用或是机房 IP，换一个标为家宽的节点',
    );
  }
  if (a.status == 403) {
    return MuseAvailResult(k, MuseAvail.denied, reason: 'Gemini 拒绝了这个出口 IP（HTTP 403）$at', advice: '换一个标为家宽的节点', region: region);
  }
  if (where.contains('unsupported') || where.contains('answer/13575153') || where.contains('/faq')) {
    return MuseAvailResult(k, MuseAvail.region, reason: 'Gemini 跳到了「不支持此国家/地区」页面$at', advice: _geminiRegionAdvice, region: region);
  }
  if (a.status >= 500 || a.status == 0) {
    return MuseAvailResult(k, MuseAvail.unreachable, reason: 'Gemini 返回了错误（HTTP ${a.status}）', advice: '稍后再测，或换一个节点', region: region);
  }
  if (flag == false) {
    return MuseAvailResult(k, MuseAvail.region, reason: 'Gemini 页面表示当前地区不支持$at', advice: _geminiRegionAdvice, region: region);
  }
  if (region != null && museAiUnsupported.contains(region)) {
    return MuseAvailResult(k, MuseAvail.region, reason: 'Google 把这个出口 IP 定位到${_regionLabel(region)}，Gemini 在那里不提供服务', advice: _geminiRegionAdvice, region: region);
  }
  if (flag == true) return MuseAvailResult(k, MuseAvail.ok, reason: '页面给出可用标志$at', advice: '', region: region);
  if (region != null) return MuseAvailResult(k, MuseAvail.ok, reason: '页面没给出可用标志，按 Google 判定的地区${_regionLabel(region)}算可用', advice: '', region: region);
  return const MuseAvailResult(k, MuseAvail.unreachable, reason: 'Gemini 页面打开了，但读不出可用标志和地区', advice: '稍后再测；仍然这样请换一个节点');
}

const _geminiRegionAdvice = '换一个标为家宽、在美国等支持地区的节点，并让 Google 全家走同一个节点（诊断里有一键处理）';

// ---------------------------------------------------------------- ChatGPT / Claude

/// Cloudflare trace 里的 loc。
String? museTraceLoc(String body) => _two(RegExp(r'^loc=([A-Za-z]{2})\s*$', multiLine: true), body);

/// ChatGPT：[compliance] = api.openai.com/compliance/cookie_requirements，[trace] = chatgpt.com/cdn-cgi/trace。
MuseAvailResult museChatGptAvail(MuseProbeAnswer compliance, MuseProbeAnswer trace) {
  const k = 'chatgpt';
  final region = trace.failed ? null : museTraceLoc(trace.body);
  if (compliance.failed && trace.failed) return museAvailUnreachable(k, compliance.error!);
  final b = compliance.body.toLowerCase();
  if (b.contains('unsupported_country')) {
    return MuseAvailResult(k, MuseAvail.region, reason: 'OpenAI 表示这个出口所在的国家或地区不支持${_at(region)}', advice: '换一个美国、日本等支持地区的节点', region: region);
  }
  if (region != null && museAiUnsupported.contains(region)) {
    return MuseAvailResult(k, MuseAvail.region, reason: 'ChatGPT 看到的地区是${_regionLabel(region)}，不提供服务', advice: '换一个支持地区的节点', region: region);
  }
  if (compliance.status == 403 || trace.status == 403) {
    return MuseAvailResult(k, MuseAvail.denied, reason: 'ChatGPT 拒绝了这个出口 IP（HTTP 403）', advice: '这个 IP 可能被标成代理或机房，换一个家宽节点', region: region);
  }
  if (compliance.failed) return museAvailUnreachable(k, compliance.error!);
  return MuseAvailResult(k, MuseAvail.ok, reason: '可以访问${_at(region)}', advice: '', region: region);
}

/// Claude：[site] = claude.ai（跟随跳转），[trace] = claude.ai/cdn-cgi/trace。
MuseAvailResult museClaudeAvail(MuseProbeAnswer site, MuseProbeAnswer trace) {
  const k = 'claude';
  final region = trace.failed ? null : museTraceLoc(trace.body);
  if (site.failed && trace.failed) return museAvailUnreachable(k, site.error!);
  if (site.where.contains('app-unavailable-in-region') || site.where.contains('unavailable')) {
    return MuseAvailResult(k, MuseAvail.region, reason: 'Claude 跳到了「所在地区不可用」页面${_at(region)}', advice: '换一个美国、日本等支持地区的节点', region: region);
  }
  if (region != null && museAiUnsupported.contains(region)) {
    return MuseAvailResult(k, MuseAvail.region, reason: 'Claude 看到的地区是${_regionLabel(region)}，不提供服务', advice: '换一个支持地区的节点', region: region);
  }
  if (site.status == 403) {
    return MuseAvailResult(k, MuseAvail.denied, reason: 'Claude 拒绝了这个出口 IP（HTTP 403）', advice: '这个 IP 可能被标成代理或机房，换一个家宽节点', region: region);
  }
  if (site.failed) return museAvailUnreachable(k, site.error!);
  if (site.status >= 500) return MuseAvailResult(k, MuseAvail.unreachable, reason: 'Claude 返回了错误（HTTP ${site.status}）', advice: '稍后再测', region: region);
  return MuseAvailResult(k, MuseAvail.ok, reason: '可以访问${_at(region)}', advice: '', region: region);
}

// ---------------------------------------------------------------- YouTube / Netflix

MuseAvailResult museYoutubeAvail(MuseProbeAnswer a) {
  const k = 'youtube';
  if (a.failed) return museAvailUnreachable(k, a.error!);
  final region = _two(RegExp(r'"INNERTUBE_CONTEXT_GL"\s*:\s*"([A-Z]{2})"'), a.body) ?? _two(RegExp(r'"GL"\s*:\s*"([A-Z]{2})"'), a.body);
  if (a.body.contains('www.google.cn') || a.where.contains('google.cn')) {
    return const MuseAvailResult(k, MuseAvail.region, reason: 'YouTube 把这个出口当成中国大陆', advice: '这个节点的出口在国内或被识别为国内，换一个节点', region: 'CN');
  }
  if (a.body.contains('Premium is not available in your country')) {
    return MuseAvailResult(k, MuseAvail.region, reason: 'YouTube Premium 在这个地区不提供${_at(region)}', advice: '普通视频一般能看；要用 Premium 换一个支持地区的节点', region: region);
  }
  if (a.status == 429 || a.where.contains('/sorry/')) {
    return MuseAvailResult(k, MuseAvail.denied, reason: 'YouTube 认为这个出口 IP 流量异常', advice: '换一个家宽节点', region: region);
  }
  if (a.status == 403) return MuseAvailResult(k, MuseAvail.denied, reason: 'YouTube 拒绝了这个出口 IP（HTTP 403）', advice: '换一个节点', region: region);
  if (a.status >= 500) return MuseAvailResult(k, MuseAvail.unreachable, reason: 'YouTube 返回了错误（HTTP ${a.status}）', advice: '稍后再测', region: region);
  return MuseAvailResult(k, MuseAvail.ok, reason: '可以访问${_at(region)}', advice: '', region: region);
}

/// Netflix：[original] = 自制剧 81280792，[licensed] = 授权片 70143836（都跟随跳转）。
MuseAvailResult museNetflixAvail(MuseProbeAnswer original, MuseProbeAnswer licensed) {
  const k = 'netflix';
  if (original.failed && licensed.failed) return museAvailUnreachable(k, original.error!);
  if (original.status == 403 || licensed.status == 403) {
    return const MuseAvailResult(k, MuseAvail.denied, reason: 'Netflix 拒绝了这个出口 IP（HTTP 403），多半被识别为代理', advice: '换一个标为家宽或流媒体专用的节点');
  }
  final region = _two(RegExp(r'"requestCountry":\{"id":"([A-Z]{2})"'), original.body) ??
      _two(RegExp(r'"id":"([A-Z]{2})","countryName"'), original.body) ??
      _two(RegExp(r'netflix\.com/([a-z]{2})(?:-[a-z]{2})?/title'), original.where);
  bool ohNo(MuseProbeAnswer a) => a.body.contains('Oh no!') || a.status == 404;
  if (!original.failed && !licensed.failed && ohNo(original) && ohNo(licensed)) {
    return MuseAvailResult(k, MuseAvail.region, reason: 'Netflix 在这个出口只能看自制剧${_at(region)}', advice: '要看完整片库，换一个解锁 Netflix 的节点', region: region);
  }
  if (original.failed) return museAvailUnreachable(k, original.error!);
  if (original.status >= 500) return MuseAvailResult(k, MuseAvail.unreachable, reason: 'Netflix 返回了错误（HTTP ${original.status}）', advice: '稍后再测', region: region);
  return MuseAvailResult(k, MuseAvail.ok, reason: '可以观看完整片库${_at(region)}', advice: '', region: region);
}

String _regionLabel(String code) => code.length == 2 ? (_names[code] ?? code) : code;

String _at(String? region) => region == null ? '' : '（地区：${_regionLabel(region)}）';

const _names = <String, String>{
  'US': '美国', 'HK': '香港', 'TW': '台湾', 'JP': '日本', 'SG': '新加坡', 'KR': '韩国', 'GB': '英国', 'DE': '德国',
  'FR': '法国', 'NL': '荷兰', 'CA': '加拿大', 'AU': '澳大利亚', 'CN': '中国大陆', 'MO': '澳门', 'RU': '俄罗斯',
  'IN': '印度', 'MY': '马来西亚', 'TH': '泰国', 'VN': '越南', 'PH': '菲律宾', 'ID': '印度尼西亚', 'TR': '土耳其',
  'BR': '巴西', 'AR': '阿根廷', 'MX': '墨西哥', 'IT': '意大利', 'ES': '西班牙', 'CH': '瑞士', 'SE': '瑞典', 'IE': '爱尔兰',
  'AE': '阿联酋', 'IL': '以色列', 'NZ': '新西兰', 'PL': '波兰', 'UA': '乌克兰', 'IR': '伊朗', 'BY': '白俄罗斯',
  'KP': '朝鲜', 'SY': '叙利亚', 'CU': '古巴',
};

/// 地区代码 → 中文名（认不出原样返回）。
String museAvailRegionLabel(String code) => _regionLabel(code.toUpperCase());

// ---------------------------------------------------------------- 运行

const museBrowserUa = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

/// 一项服务：发出它需要的请求并给出结论。
Future<MuseAvailResult> museCheckAvail(String key, MuseProbeGet get) async {
  switch (key) {
    case 'gemini':
      return museGeminiAvail(await get('https://gemini.google.com/'));
    case 'chatgpt':
      final r = await Future.wait([
        get('https://api.openai.com/compliance/cookie_requirements', headers: const {'authorization': 'Bearer null', 'origin': 'https://platform.openai.com'}),
        get('https://chatgpt.com/cdn-cgi/trace'),
      ]);
      return museChatGptAvail(r[0], r[1]);
    case 'claude':
      final r = await Future.wait([get('https://claude.ai/'), get('https://claude.ai/cdn-cgi/trace')]);
      return museClaudeAvail(r[0], r[1]);
    case 'youtube':
      return museYoutubeAvail(await get('https://www.youtube.com/premium'));
    case 'netflix':
      final r = await Future.wait([get('https://www.netflix.com/title/81280792'), get('https://www.netflix.com/title/70143836')]);
      return museNetflixAvail(r[0], r[1]);
  }
  return MuseAvailResult(key, MuseAvail.unreachable, reason: '未知的服务', advice: '');
}

/// 依次检测 [keys]，同时最多 [concurrency] 项；每项最多 [timeout]（超时按「连不上 · 请求超时」）。按完成先后回调。
Future<Map<String, MuseAvailResult>> museRunAvail(
  MuseProbeGet get, {
  List<String>? keys,
  int concurrency = museAvailConcurrency,
  Duration timeout = museAvailTimeout,
  void Function(MuseAvailResult r)? onResult,
}) async {
  final list = keys ?? [for (final s in museAvailServices) s.key];
  final out = <String, MuseAvailResult>{};
  var next = 0;
  Future<void> worker() async {
    while (next < list.length) {
      final key = list[next++];
      final watch = Stopwatch()..start();
      MuseAvailResult r;
      try {
        r = await museCheckAvail(key, get).timeout(timeout);
      } on TimeoutException {
        r = museAvailUnreachable(key, MuseFetchError.timeout);
      } catch (_) {
        r = museAvailUnreachable(key, MuseFetchError.other);
      }
      if (r.avail == MuseAvail.ok) r = MuseAvailResult(r.key, r.avail, reason: r.reason, advice: r.advice, region: r.region, ms: watch.elapsedMilliseconds);
      out[key] = r;
      onResult?.call(r);
    }
  }

  await Future.wait([for (var i = 0; i < concurrency.clamp(1, list.isEmpty ? 1 : list.length); i++) worker()]);
  return out;
}

// ---------------------------------------------------------------- 按节点缓存

/// 一个节点的检测结果。
class MuseNodeAvail {
  const MuseNodeAvail({required this.node, required this.at, required this.results});

  final String node;
  final DateTime at;
  final Map<String, MuseAvailResult> results;

  MuseAvailResult? get gemini => results['gemini'];
}

/// 结果按节点（订阅 + 节点名）保存，最多 [max] 个，新的在前；只在内存里（重开应用后要重新检测）。
class MuseAvailCache {
  MuseAvailCache([this.items = const []]);

  static const max = 32;
  final List<MuseNodeAvail> items;

  MuseNodeAvail? of(String node) => items.where((e) => e.node == node).firstOrNull;

  MuseAvailCache put(MuseNodeAvail e) => MuseAvailCache([e, ...items.where((x) => x.node != e.node)].take(max).toList());
}

// ---------------------------------------------------------------- 真实请求

/// 把异常归成失败种类。
MuseFetchError museClassifyFetchError(Object e) {
  if (e is TimeoutException) return MuseFetchError.timeout;
  if (e is HandshakeException || e is TlsException) return MuseFetchError.cert;
  final s = e.toString().toLowerCase();
  if (s.contains('certificate') || s.contains('handshake')) return MuseFetchError.cert;
  if (s.contains('timed out')) return MuseFetchError.timeout;
  if (s.contains('failed host lookup') || s.contains('no address associated') || s.contains('nodename nor servname')) return MuseFetchError.dns;
  if (s.contains('refused')) return MuseFetchError.refused;
  if (s.contains('reset') || s.contains('closed before') || s.contains('connection closed')) return MuseFetchError.reset;
  return MuseFetchError.other;
}

/// 真实请求：经 127.0.0.1:[port]（在监听时；否则直连，例如安卓 VPN 模式下本应用的流量也进隧道），自己跟随最多 4 次
/// 跳转（每一步的地址都记在 finalUrl / location 里），正文最多读 512 KB。
MuseProbeGet museAvailHttpGet(int port, {Duration timeout = const Duration(seconds: 10)}) => (url, {headers = const {}}) async {
  final client = HttpClient()
    ..connectionTimeout = timeout
    ..idleTimeout = const Duration(seconds: 1)
    ..userAgent = museBrowserUa;
  try {
    var viaProxy = false;
    try {
      final s = await Socket.connect(InternetAddress.loopbackIPv4, port, timeout: const Duration(milliseconds: 500));
      s.destroy();
      viaProxy = true;
    } catch (_) {}
    if (viaProxy) client.findProxy = (_) => 'PROXY 127.0.0.1:$port';
    var uri = Uri.parse(url);
    final hops = <String>[];
    for (var i = 0; i < 5; i++) {
      final req = await client.getUrl(uri).timeout(timeout);
      req.followRedirects = false;
      req.headers.set(HttpHeaders.acceptLanguageHeader, 'en-US,en;q=0.9');
      req.headers.set(HttpHeaders.acceptHeader, 'text/html,application/xhtml+xml,application/json;q=0.9,*/*;q=0.8');
      headers.forEach(req.headers.set);
      final res = await req.close().timeout(timeout);
      final loc = res.headers.value(HttpHeaders.locationHeader) ?? '';
      if (res.isRedirect && loc.isNotEmpty && i < 4) {
        unawaited(res.drain<void>().catchError((_) {}));
        uri = uri.resolve(loc);
        hops.add(uri.toString());
        continue;
      }
      final buf = <int>[];
      try {
        await for (final chunk in res.timeout(timeout)) {
          buf.addAll(chunk);
          if (buf.length >= 512 * 1024) break;
        }
      } catch (_) {}
      return MuseProbeAnswer(status: res.statusCode, location: hops.join(' '), finalUrl: uri.toString(), body: utf8.decode(buf, allowMalformed: true));
    }
    return MuseProbeAnswer(status: 310, location: hops.join(' '), finalUrl: uri.toString());
  } catch (e) {
    return MuseProbeAnswer.failed(museClassifyFetchError(e));
  } finally {
    client.close(force: true);
  }
};
