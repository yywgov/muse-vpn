// 穿云 1.45.0 ⑦ - 局域网共享：打开后内核的本地代理端口（HTTP + SOCKS5 混合端口）改为监听所有网卡
// （内核现有选项 allow-connection-from-lan：IPv4 0.0.0.0，开了 IPv6 时 ::），同一局域网的手机、电脑、
// 电视在自己的代理设置里填「本机 IP + 端口」就能走穿云。默认关（关着时只监听 127.0.0.1）。
// 内核不改：共享端口没有密码、不能当网关（别的设备得手动填代理）——这些限制在设置页如实写明。
// 纯逻辑（测试 v1450_lan_share_test）；页面在 settings/lan_share_section.dart。只在打开设置页时读一次网卡，不轮询。
// Part of 穿云 (GPLv3).

/// 一块网卡的一个地址。
typedef MuseNicAddr = (String name, String address);

bool _isPrivateV4(List<int> o) =>
    o[0] == 10 || (o[0] == 172 && o[1] >= 16 && o[1] <= 31) || (o[0] == 192 && o[1] == 168);

List<int>? _v4(String a) {
  final p = a.split('.');
  if (p.length != 4) return null;
  final o = [for (final x in p) int.tryParse(x) ?? -1];
  return o.any((x) => x < 0 || x > 255) ? null : o;
}

/// 虚拟网卡（穿云自己的 TUN、其他 VPN、虚拟机、容器）的名字特征：这些地址别的设备连不到。
const _virtualNames = ['tun', 'utun', 'wintun', 'wg', 'tap', 'ppp', 'ipsec', 'vethernet', 'docker', 'br-', 'virbr', 'vmnet', 'vbox', 'zt', 'tailscale'];

/// 别的设备能连到的本机局域网 IPv4 地址（私有网段、去掉虚拟网卡和穿云 TUN 的 172.19.0.0/28），
/// 常见的 Wi‑Fi / 以太网在前，去重。
List<String> museLanShareAddresses(Iterable<MuseNicAddr> nics) {
  final out = <String>[];
  final scored = <(int, String)>[];
  for (final (name, addr) in nics) {
    final o = _v4(addr);
    if (o == null || !_isPrivateV4(o)) continue;
    if (o[0] == 172 && o[1] == 19 && o[2] == 0 && o[3] < 16) continue; // 穿云 TUN
    final n = name.toLowerCase();
    if (_virtualNames.any(n.startsWith) || n.contains('virtual') || n.contains('vpn')) continue;
    // wlan / en / eth / Wi-Fi / 以太网 在前；192.168 在前
    final wifi = n.startsWith('wlan') || n.startsWith('en') || n.startsWith('eth') || n.contains('wi-fi') || n.contains('wifi') || n.contains('以太网') || n.contains('ethernet') || n.startsWith('ap') || n.startsWith('swlan');
    scored.add(((wifi ? 0 : 2) + (o[0] == 192 ? 0 : 1), addr));
  }
  scored.sort((a, b) => a.$1.compareTo(b.$1));
  for (final (_, a) in scored) {
    if (!out.contains(a)) out.add(a);
  }
  return out;
}

/// 「192.168.1.5:7890」
String museLanShareEndpoint(String ip, int port) => '$ip:$port';

/// 开关下面的说明。
const museLanShareSubtitle = '允许同一局域网的设备通过本机上网：在对方的代理设置里填本机 IP 和端口（HTTP 或 SOCKS5）';

/// 打开时没有找到局域网地址。
const museLanShareNoAddress = '没有找到局域网地址：请先连上 Wi‑Fi 或有线网络（手机也可以打开热点）';

/// 没连接时。
const museLanShareNotRunning = '连接后生效；断开后其他设备也连不上';

/// 各平台都一样的限制（内核不改，做不到的如实写）。
const museLanShareLimits = [
  '共享端口没有密码：同一网络里的任何设备都能用，只在家里等可信的网络打开',
  '其他设备要在自己的 Wi‑Fi / 网络设置里手动填代理；穿云不能当网关或路由器，不能让对方免设置就走代理',
  '只共享 HTTP 和 SOCKS5 代理端口，不共享 TUN；对方设备上不走代理的 App（有些游戏、系统服务）仍然直连',
  '路由器开了「AP 隔离 / 访客网络」时，设备之间连不上，需要换到主网络',
];

/// 平台相关的说明（null = 没有额外限制）。
String? museLanSharePlatformNote({required bool android, required bool windows, required bool macos}) {
  if (android) {
    return '安卓：穿云在后台被系统清理时共享也会中断，建议在系统设置里把穿云的电池使用设为「不限制」；手机开热点时，连热点的设备填热点地址即可';
  }
  if (windows) {
    return 'Windows：第一次打开时系统防火墙可能弹窗，请勾选「专用网络」并允许；没弹窗或之前点了取消，请在「Windows 安全中心 › 防火墙和网络保护 › 允许应用通过防火墙」里勾选穿云。网络类型是「公用」时 Windows 默认会拦截';
  }
  if (macos) {
    return 'Mac：如果开了系统防火墙，第一次会询问是否允许穿云接受传入连接，请选「允许」';
  }
  return null;
}
