// 穿云 1.35.2 首页提示条与切换提示的纯逻辑（测试 v1352_hints_test）：
//   第 5 项  时间不准：偏差超过 90 秒（clock_skew.dart 记下的 Date 头读数）→「手机时间不准，可能导致连不上」
//   第 9 项  VPN 权限被拒 / 被其他 VPN 占用：中文说明 +「重新授权」「打开 VPN 设置」
//   第 10 项 热切换节点后：正在进行的连接还在旧节点上 →「正在进行的连接稍后才会换到新节点」+「立即断开旧连接」
// 只是判断与文案；不计时、不轮询。
// Part of 穿云 (GPLv3).

import 'package:hiddify/features/muse/logic/clock_skew.dart';

// ---------------------------------------------------------------- 第 5 项 时间不准

/// 提示条标题：手机上说「手机」，电脑上说「电脑」
String museClockSkewTitle({bool desktop = false}) => desktop ? '电脑时间不准，可能导致连不上' : museClockSkewText;

/// 提示条正文
String museClockSkewBody(Duration skew) =>
    '${museClockSkewDetail(skew)}。证书和加密握手都依赖准确的时间，请在系统设置里打开「自动设置时间」或把时间调准。';

/// 要不要显示（偏差超过 90 秒、且用户没点过「知道了」）
bool museShowClockSkew(Duration? skew, {required bool dismissed}) => !dismissed && museClockSkewWarn(skew);

const museClockSkewGoSettings = '去设置';
const museHintGotIt = '知道了';

// ---------------------------------------------------------------- 第 9 项 VPN 权限

enum MuseVpnBlock {
  denied(
    'VPN 权限没有授予',
    '系统没有允许穿云建立 VPN 连接，可能是授权窗口里点了取消。点「重新授权」会再次弹出系统授权窗口，选「确定」即可。',
  ),
  occupied(
    'VPN 被其他应用占用',
    '系统里另一个 VPN 正在运行，或被设成了「始终开启的 VPN」，穿云拿不到 VPN。请在 VPN 设置里关掉它（含「始终开启」），再点「重新授权」。',
  );

  const MuseVpnBlock(this.title, this.text);

  final String title;
  final String text;
}

const museVpnReauthorize = '重新授权';
const museVpnOpenSettings = '打开 VPN 设置';

/// 连接失败后判断是不是 VPN 权限的问题。[failed]：最近一次连接失败；[permissionFailure]：失败原因是缺少 VPN 权限；
/// [otherVpn]：系统里有别的 VPN 在跑（null = 不知道）。别的 VPN 在跑优先算「占用」。
MuseVpnBlock? museVpnBlockOf({required bool failed, required bool permissionFailure, bool? otherVpn}) {
  if (!failed) return null;
  if (otherVpn == true) return MuseVpnBlock.occupied;
  if (permissionFailure) return MuseVpnBlock.denied;
  return null;
}

// ---------------------------------------------------------------- 第 10 项 热切换

const museSwitchHintText = '正在进行的连接稍后才会换到新节点';
const museSwitchHintAction = '立即断开旧连接';

/// 切换节点后要不要提示：连着、且旧连接没有被关掉（「切换节点时关闭旧连接」关着，或关闭失败）。
bool museShowSwitchHint({required bool running, required bool closedOld}) => running && !closedOld;

/// 自动切换（失效替补 / 换回）的提示：原来那句 + 旧连接的说明
String museFailoverToastWithHint(String toast) => '$toast。$museSwitchHintText';
