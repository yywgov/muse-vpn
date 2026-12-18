// 穿云 1.35.2 IPv6 泄露检测（第 6 项，纯逻辑，测试 v1352_hints_test）：连接后看 IPv6 有没有绕过隧道。
//   * 设备在真实网卡上有公网 IPv6，而隧道（TUN / VPN）没有 IPv6 地址：其他应用的 IPv6 流量会直接走真实网络 = 泄露；
//   * 设备没有公网 IPv6：没有可泄露的 IPv6；
//   * 隧道有 IPv6：IPv6 也被隧道接管 = 安全；
//   * 还能做一次直连探测（只在本应用自己的流量也在隧道里时有意义）：经 IPv6 专用地址查到的 IP 就是本机网卡的地址（或同一 /64）= 泄露；
//   * 系统代理模式没有隧道，不适用。
//   * 分应用代理开着时本应用自己的流量可能不在隧道里，直连探测不可信 → 只看网卡信息。
// 连接后跑一次（data/ipv6_leak_check.dart），结果放在「出口 IP 详情」；有泄露时建议在 设置 › 网络 把 IPv6 调成「优先 IPv4」。
// Part of 穿云 (GPLv3).

import 'dart:io';

enum MuseIpv6Leak {
  checking('检测中', ''),
  safe('未泄露', 'IPv6 流量也经过隧道'),
  noIpv6('未泄露', '当前网络没有公网 IPv6'),
  leak('有泄露', 'IPv6 流量绕过了隧道，网站可能看到你的真实 IPv6。建议在 设置 › 网络 把 IPv6 调成「优先 IPv4」，让 IPv6 也走隧道'),
  notApplicable('不适用', '系统代理模式没有隧道，只有走代理的应用受保护'),
  unknown('无法判断', '读不到网卡信息');

  const MuseIpv6Leak(this.title, this.hint);

  final String title;
  final String hint;

  bool get bad => this == MuseIpv6Leak.leak;
}

/// IPv6 专用的查 IP 地址（只有 AAAA 记录）
const museIpv6ProbeUrl = 'https://api6.ipify.org/';

final _tunnelIf = RegExp('^(tun|utun|wintun|tap|ppp|ipsec|wg)|singbox|sing-box|hiddify|chuanyun|穿云', caseSensitive: false);

/// 公网 IPv6（全球单播 2000::/3；不含链路本地、回环、ULA）
bool museIsGlobalIpv6(String a) {
  final ip = InternetAddress.tryParse(a.split('%').first);
  if (ip == null || ip.type != InternetAddressType.IPv6) return false;
  final first = ip.rawAddress[0];
  return first & 0xE0 == 0x20;
}

/// 前 64 位相同（同一个网段）
bool museSameV6Prefix64(String a, String b) {
  final x = InternetAddress.tryParse(a.split('%').first);
  final y = InternetAddress.tryParse(b.split('%').first);
  if (x == null || y == null || x.type != InternetAddressType.IPv6 || y.type != InternetAddressType.IPv6) return false;
  for (var i = 0; i < 8; i++) {
    if (x.rawAddress[i] != y.rawAddress[i]) return false;
  }
  return true;
}

/// [interfaces]：(网卡名, 地址)；[tunMode]：现在是隧道模式；[probeIp]：直连探测查到的 IPv6（null = 没做 / 不通）。
MuseIpv6Leak museIpv6LeakVerdict({required Iterable<(String, String)> interfaces, required bool tunMode, String? probeIp}) {
  if (!tunMode) return MuseIpv6Leak.notApplicable;
  final local = <String>[];
  var tunV6 = false;
  for (final (name, addr) in interfaces) {
    final ip = InternetAddress.tryParse(addr.split('%').first);
    if (ip == null || ip.type != InternetAddressType.IPv6) continue;
    if (_tunnelIf.hasMatch(name)) {
      if (!ip.isLinkLocal && !ip.isLoopback) tunV6 = true;
    } else if (museIsGlobalIpv6(addr)) {
      local.add(addr);
    }
  }
  if (probeIp != null && local.any((l) => l == probeIp || museSameV6Prefix64(l, probeIp))) return MuseIpv6Leak.leak;
  if (local.isEmpty) return MuseIpv6Leak.noIpv6;
  return tunV6 ? MuseIpv6Leak.safe : MuseIpv6Leak.leak;
}

/// 一次检测的结果；[probed] = 做了直连探测（分应用代理开着时只看网卡，为 false）。
class MuseIpv6LeakResult {
  const MuseIpv6LeakResult(this.verdict, {this.probed = false});

  final MuseIpv6Leak verdict;
  final bool probed;

  /// 出口详情里的小字
  String get detail {
    final how = probed ? '' : (verdict == MuseIpv6Leak.notApplicable || verdict == MuseIpv6Leak.unknown ? '' : '（分应用代理开着，只看了网卡信息）');
    return '${verdict.hint}$how';
  }
}

/// 跑一次检测。[interfaces]：读网卡（null = 读不到）；[probe]：直连查 IPv6（null = 不通）。
/// 系统代理模式不读也不探测；分应用代理开着时不探测。
Future<MuseIpv6LeakResult> museRunIpv6LeakCheck({
  required bool tunMode,
  required bool perAppProxy,
  required Future<List<(String, String)>?> Function() interfaces,
  required Future<String?> Function() probe,
}) async {
  if (!tunMode) return const MuseIpv6LeakResult(MuseIpv6Leak.notApplicable);
  List<(String, String)>? list;
  try {
    list = await interfaces();
  } catch (_) {}
  if (list == null) return const MuseIpv6LeakResult(MuseIpv6Leak.unknown);
  String? ip;
  if (!perAppProxy) {
    try {
      final raw = (await probe())?.trim();
      final a = raw == null ? null : InternetAddress.tryParse(raw);
      if (a != null && a.type == InternetAddressType.IPv6) ip = raw;
    } catch (_) {}
  }
  return MuseIpv6LeakResult(museIpv6LeakVerdict(interfaces: list, tunMode: true, probeIp: ip), probed: !perAppProxy);
}
