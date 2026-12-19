// 穿云 1.37.0 - 诊断里的出口与服务检查、Gemini 结论（纯逻辑，测试 v1370_diag_test）。
// 输入是诊断跑出来的事实（出口 IP 与 ASN、Google 判定的地区、IPv6、DNS、规则、QUIC、分应用代理、5 项服务），
// 输出：每项一行（MuseDiagItem），出问题时一律 fail（结论就不会写「正常」）；Gemini 判为地区不支持 / IP 被拒时，
// 按可能性从高到低列出原因和可以照做的处理（一键：Google 全家走同一个节点、屏蔽 QUIC、关闭 IPv6、自动选节点）。
// Google 账号本身的归属地区检测不到，只放在建议的最后。
// Part of 穿云 (GPLv3).

import 'package:hiddify/features/muse/logic/diagnosis.dart';
import 'package:hiddify/features/muse/logic/exit_asn.dart';
import 'package:hiddify/features/muse/logic/svc_avail.dart';

/// 诊断跑出来的事实。null = 没测到（显示为跳过）。
class MuseExitFacts {
  const MuseExitFacts({
    this.asn,
    this.nodeRegion,
    this.googleRegion,
    this.v6Country,
    this.v6Leak,
    this.dnsLeak,
    this.dnsGeo = '',
    this.googleDirect = const [],
    this.geminiRuleOn = false,
    this.quicBlocked = false,
    this.bypassedGooglePkgs = const [],
    this.avail = const {},
  });

  /// 出口 IPv4 的国家 / ASN / 机房家宽
  final MuseAsnInfo? asn;

  /// 节点名里的地区（两位代码）
  final String? nodeRegion;

  /// Google 判定的地区（Gemini 页面里的代码，两位）
  final String? googleRegion;

  /// 经代理查到的 IPv6 出口所在国家（'' = 没有 IPv6 出口；null = 没测）
  final String? v6Country;

  /// IPv6 绕过隧道（直连）
  final bool? v6Leak;

  /// DNS 泄漏到国内运营商
  final bool? dnsLeak;
  final String dnsGeo;

  /// 被规则分到直连的 Gemini 关键域名
  final List<String> googleDirect;

  /// 设置里「Gemini 专用分流」开着
  final bool geminiRuleOn;

  /// Google 的 QUIC 被屏蔽（Gemini 专用分流或全局「屏蔽 QUIC」）
  final bool quicBlocked;

  /// 分应用代理挡在外面的 Google 应用（安卓）
  final List<String> bypassedGooglePkgs;

  /// 5 项服务的结论
  final Map<String, MuseAvailResult> avail;

  MuseAvailResult? get gemini => avail['gemini'];

  bool get geminiBad => gemini != null && gemini!.avail.bad;
}

String _r(String code) => museAvailRegionLabel(code);

/// 出口一行：国家、ASN、机房 / 家宽；IP 库判定的地区和节点名不符时报问题。
MuseDiagItem museDiagExitAsn(MuseExitFacts f) {
  final a = f.asn;
  if (a == null) return const MuseDiagItem('出口网络', MuseDiagLevel.skip, '没能查到出口的运营商');
  final where = a.country.isEmpty ? '地区未知' : _r(a.country);
  final text = '$where · ${a.summary}';
  final node = f.nodeRegion;
  if (node != null && a.country.isNotEmpty && node != a.country) {
    return MuseDiagItem('出口网络', MuseDiagLevel.fail, '$text。IP 库把出口定位到$where，和节点名写的${_r(node)}不符');
  }
  if (a.kind == MuseNetKind.datacenter && f.geminiBad) {
    return MuseDiagItem('出口网络', MuseDiagLevel.fail, '$text。机房 IP 常被 Google 等服务限制');
  }
  return MuseDiagItem('出口网络', MuseDiagLevel.ok, text);
}

/// Google 判定的地区（只在测到 Gemini 页面时有）。
MuseDiagItem museDiagGoogleRegion(MuseExitFacts f) {
  final g = f.googleRegion;
  if (g == null) return const MuseDiagItem('Google 地区', MuseDiagLevel.skip, '没能读到 Google 判定的地区');
  if (museAiUnsupported.contains(g)) return MuseDiagItem('Google 地区', MuseDiagLevel.fail, 'Google 把这个出口定位到${_r(g)}，Gemini 在那里不提供服务');
  final ip = f.asn?.country ?? '';
  if (ip.isNotEmpty && ip != g) return MuseDiagItem('Google 地区', MuseDiagLevel.fail, 'Google 判定为${_r(g)}，IP 库判定为${_r(ip)}，两边不一致');
  return MuseDiagItem('Google 地区', MuseDiagLevel.ok, 'Google 判定为${_r(g)}');
}

/// IPv6：泄露（直连）或 IPv6 出口在另一个国家。
MuseDiagItem museDiagIpv6Exit(MuseExitFacts f) {
  if (f.v6Leak == true) return const MuseDiagItem('IPv6', MuseDiagLevel.fail, 'IPv6 流量绕过了代理直接出去，Google 会看到你本地的 IPv6');
  final v6 = f.v6Country, v4 = f.asn?.country ?? '';
  if (v6 != null && v6.isNotEmpty && v4.isNotEmpty && v6 != v4) {
    return MuseDiagItem('IPv6', MuseDiagLevel.fail, 'IPv6 出口在${_r(v6)}，IPv4 出口在${_r(v4)}，不在同一个国家');
  }
  if (v6 == null && f.v6Leak == null) return const MuseDiagItem('IPv6', MuseDiagLevel.skip, '没能检查 IPv6');
  if (v6 == null || v6.isEmpty) return const MuseDiagItem('IPv6', MuseDiagLevel.ok, '没有 IPv6 出口，只走 IPv4');
  return MuseDiagItem('IPv6', MuseDiagLevel.ok, 'IPv6 与 IPv4 出口都在${_r(v6)}');
}

MuseDiagItem museDiagDnsLeakItem(MuseExitFacts f) => switch (f.dnsLeak) {
  null => const MuseDiagItem('DNS 泄漏', MuseDiagLevel.skip, '没能检查 DNS 泄漏'),
  true => MuseDiagItem('DNS 泄漏', MuseDiagLevel.fail, '境外域名由国内运营商的 DNS 解析${f.dnsGeo.isEmpty ? '' : '（${f.dnsGeo}）'}'),
  false => const MuseDiagItem('DNS 泄漏', MuseDiagLevel.ok, '境外域名没有经过国内运营商解析'),
};

MuseDiagItem museDiagGoogleRoute(MuseExitFacts f) {
  if (f.googleDirect.isNotEmpty) {
    return MuseDiagItem('Google 分流', MuseDiagLevel.fail, '${f.googleDirect.join('、')} 被规则分到了直连');
  }
  if (f.bypassedGooglePkgs.isNotEmpty) {
    return MuseDiagItem('Google 分流', MuseDiagLevel.fail, '分应用代理让 ${f.bypassedGooglePkgs.join('、')} 不走代理');
  }
  return MuseDiagItem('Google 分流', MuseDiagLevel.ok, f.geminiRuleOn ? 'Google 全家固定走代理（Gemini 专用分流已开）' : 'Google 域名都走代理');
}

MuseDiagItem museDiagQuic(MuseExitFacts f) {
  if (f.quicBlocked) return const MuseDiagItem('QUIC', MuseDiagLevel.ok, 'Google 的 QUIC（UDP 443）已屏蔽，只走 TCP');
  if (f.geminiBad) return const MuseDiagItem('QUIC', MuseDiagLevel.fail, 'Google 的 QUIC（UDP 443）没有屏蔽，可能走了另一条路');
  return const MuseDiagItem('QUIC', MuseDiagLevel.ok, '没有屏蔽 QUIC（Gemini 可用，无需处理）');
}

/// 一项服务一行。
MuseDiagItem museDiagAvailItem(MuseAvailResult r) {
  final name = museAvailName(r.key);
  if (r.avail == MuseAvail.ok) return MuseDiagItem(name, MuseDiagLevel.ok, r.reason.isEmpty ? '可用' : '可用 · ${r.reason}'); // 1.37.0：没有说明时不留尾巴「可用 ·」
  return MuseDiagItem(name, MuseDiagLevel.fail, '${r.avail.title}${r.reason.isEmpty ? '' : ' · ${r.reason}'}${r.advice.isEmpty ? '' : '。${r.advice}'}');
}

/// 诊断里「出口与服务」这一组的全部行（服务没测时只给出口几行）。
List<MuseDiagItem> museExitDiagItems(MuseExitFacts f) => [
  museDiagExitAsn(f),
  museDiagGoogleRegion(f),
  museDiagIpv6Exit(f),
  museDiagDnsLeakItem(f),
  museDiagGoogleRoute(f),
  museDiagQuic(f),
  for (final s in museAvailServices)
    if (f.avail[s.key] case final r?) museDiagAvailItem(r),
];

// ---------------------------------------------------------------- Gemini 结论

/// 一键处理里的每一步。
enum MuseGeminiFix {
  pinGoogle('让 Google 全家走同一个节点'),
  blockQuic('屏蔽 QUIC'),
  ipv6Off('关闭 IPv6'),
  pickNode('自动选 Gemini 可用节点');

  const MuseGeminiFix(this.title);

  final String title;
}

/// Gemini 打不开时的原因（可能性从高到低）与处理步骤。
class MuseGeminiAdvice {
  const MuseGeminiAdvice({required this.headline, required this.causes, required this.steps, required this.fixes});

  final String headline;
  final List<String> causes;
  final List<String> steps;
  final List<MuseGeminiFix> fixes;
}

/// 账号地区这一条检测不到，只能放在最后提醒。
const museGeminiAccountHint = 'Google 账号本身的归属地区不支持（检测不到）：在 Google 账号的「付款和订阅 › 国家/地区」或服务条款地区里申请改到支持的地区';

/// 一键处理完成后的提示。
const museGeminiAfterFixHint = '节点已切好。请先在系统设置里强行停止 Gemini 和 Google 两个应用，再重新打开（它们会缓存地区判定）；浏览器里清除 gemini.google.com 的缓存后重新登录。仍然提示地区不支持时，多半是 Google 账号的归属地区有问题';

/// Gemini 可用时 null；否则给出结论。
MuseGeminiAdvice? museGeminiAdvice(MuseExitFacts f) {
  final g = f.gemini;
  if (g == null || !g.avail.bad) return null;
  final scored = <(int, String)>[];
  final gr = f.googleRegion, ip = f.asn?.country ?? '';
  if (gr != null && (museAiUnsupported.contains(gr) || (ip.isNotEmpty && gr != ip))) {
    scored.add((100, '出口 IP 被 Google 定位到${_r(gr)}${ip.isNotEmpty && gr != ip ? '（IP 库判定为${_r(ip)}）' : ''}，不在支持地区'));
  } else if (f.nodeRegion != null && ip.isNotEmpty && f.nodeRegion != ip) {
    scored.add((95, 'IP 库把出口定位到${_r(ip)}，和节点名写的${_r(f.nodeRegion!)}不符，Google 多半也这样判定'));
  }
  if (f.googleDirect.isNotEmpty) scored.add((90, '${f.googleDirect.join('、')} 被规则分到了直连，Google 看到的是你本地的 IP'));
  if (f.bypassedGooglePkgs.isNotEmpty) scored.add((88, '分应用代理让 ${f.bypassedGooglePkgs.join('、')} 不走代理，Gemini APP 的请求从本地网络出去'));
  if (f.v6Leak == true) {
    scored.add((85, 'IPv6 走了直连，Google 通过 IPv6 看到你本地的地址'));
  } else if (f.v6Country != null && f.v6Country!.isNotEmpty && ip.isNotEmpty && f.v6Country != ip) {
    scored.add((80, 'IPv6 出口在${_r(f.v6Country!)}，和 IPv4 出口不在同一个国家'));
  }
  if (g.avail == MuseAvail.denied) scored.add((75, 'Google 认为这个出口 IP 的信誉不好（被很多人共用或被标成代理）'));
  if (f.asn?.kind == MuseNetKind.datacenter) scored.add((70, '出口是机房 IP（${f.asn!.summary}），Google 对机房 IP 限制更严'));
  if (!f.quicBlocked) scored.add((50, 'QUIC（UDP 443）没有屏蔽，部分 Google 请求可能走了另一条路'));
  if (f.dnsLeak == true) scored.add((40, 'DNS 泄漏到国内运营商，Google 的解析结果可能指向不合适的地区'));
  scored.sort((a, b) => b.$1.compareTo(a.$1));
  final causes = [for (final s in scored) s.$2, museGeminiAccountHint];
  final steps = <String>[
    '点「一键修复」：Google 全家固定走同一个节点、屏蔽 QUIC、关闭 IPv6，并自动挑出实测 Gemini 可用的节点',
    if (f.asn?.kind == MuseNetKind.datacenter || g.avail == MuseAvail.denied) '换一个标为家宽的节点（节点卡背面能看到「Gemini 可用」标签）',
    '强行停止 Gemini 和 Google 应用后重新打开；网页版清除浏览器缓存后重新登录',
    '以上都做了仍提示地区不支持，到 Google 账号里申请把归属地区改到支持的地区',
  ];
  return MuseGeminiAdvice(
    headline: g.avail == MuseAvail.region ? 'Gemini 判定为「地区不支持」，最可能的原因：' : 'Gemini ${g.avail.title}，最可能的原因：',
    causes: causes,
    steps: steps,
    fixes: MuseGeminiFix.values,
  );
}
