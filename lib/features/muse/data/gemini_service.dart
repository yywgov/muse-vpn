// 穿云 1.37.0 - 常用服务可用性检测（按节点缓存）与 Gemini 一键修复的运行部分。判定在 logic/svc_avail.dart、
// logic/gemini_diag.dart、logic/gemini_pick.dart（都有单测）。只在用户点「诊断」「检测」「一键修复」时运行，
// 并发有限（同时 2 个请求），没有计时器、不轮询。
// Part of 穿云 (GPLv3).

import 'dart:async';

import 'package:hiddify/core/preferences/preferences_provider.dart';

import 'package:hiddify/features/muse/home/home_data.dart' show museRunningProvider;
import 'package:hiddify/features/muse/data/ipv6_leak_check.dart';
import 'package:hiddify/features/muse/data/muse_prefs.dart';
import 'package:hiddify/features/muse/data/port_override.dart';
import 'package:hiddify/features/muse/home/node_label.dart';
import 'package:hiddify/features/muse/logic/exit_asn.dart';
import 'package:hiddify/features/muse/logic/exit_race.dart';
import 'package:hiddify/features/muse/logic/gemini_diag.dart';
import 'package:hiddify/features/muse/logic/gemini_pick.dart';
import 'package:hiddify/features/muse/logic/ipv6_leak.dart';
import 'package:hiddify/features/muse/logic/node_prefs.dart' show museIsInfoNode;
import 'package:hiddify/features/muse/logic/svc_avail.dart';
import 'package:hiddify/features/muse/settings/service_mode_switch.dart' show MuseRead;
import 'package:hiddify/features/proxy/overview/proxies_overview_notifier.dart';
import 'package:hiddify/hiddifycore/generated/v2/hcore/hcore.pb.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// 节点卡与诊断看到的状态：按节点缓存的结果，和正在检测的节点。
class MuseAvailState {
  const MuseAvailState({required this.cache, this.running = const {}});

  final MuseAvailCache cache;
  final Set<String> running;
}

/// 测试可替换：发请求的方式（默认经本机代理端口）。
MuseProbeGet Function(int port) museAvailGetFactory = museAvailHttpGet;

class MuseAvailNotifier extends StateNotifier<MuseAvailState> {
  MuseAvailNotifier(this._port) : super(MuseAvailState(cache: MuseAvailCache()));

  final int Function() _port;

  /// 检测 [node]（必须是当前在用的节点：请求经本机代理端口走当前节点）。同一节点同时只跑一次。
  Future<MuseNodeAvail?> check(String node) async {
    if (node.isEmpty || state.running.contains(node)) return null;
    state = MuseAvailState(cache: state.cache, running: {...state.running, node});
    try {
      final results = await museRunAvail(museAvailGetFactory(_port()));
      final r = MuseNodeAvail(node: node, at: DateTime.now(), results: results);
      if (mounted) state = MuseAvailState(cache: state.cache.put(r), running: {...state.running}..remove(node));
      return r;
    } catch (_) {
      if (mounted) state = MuseAvailState(cache: state.cache, running: {...state.running}..remove(node));
      return null;
    }
  }

  /// 外部测到的结果（Gemini 一键修复逐个节点实测时）也记进缓存。
  void store(MuseNodeAvail r) {
    if (mounted) state = MuseAvailState(cache: state.cache.put(r), running: state.running);
  }
}

final museAvailProvider = StateNotifierProvider<MuseAvailNotifier, MuseAvailState>((ref) => MuseAvailNotifier(() => museEffectiveMixedPort(ref.read)));

/// 保存的 Gemini 实测标签。
/// 设置还没读出来时（启动最早的一帧）先当没有标签，不抛错。
final museGeminiLabelsProvider = Provider<MuseGeminiLabels>(
  (ref) => ref.watch(sharedPreferencesProvider).hasValue ? MuseGeminiLabels.parse(ref.watch(MusePrefs.geminiNodes)) : MuseGeminiLabels.parse(''),
);

/// 经代理的 GET（出口 / ASN 赛跑用的形状）。
MuseExitGet museAvailExitGet(MuseProbeGet get) => (url) async {
  final a = await get(url);
  return a.failed ? null : (a.status, a.body);
};

/// 诊断里「出口与服务」要的事实（出口 ASN、IPv6 出口国家），并发有限。
Future<({MuseAsnInfo? asn, String? v6Country})> museProbeExitNetwork(MuseProbeGet get) async {
  final exitGet = museAvailExitGet(get);
  final asnF = museRaceAsn(exitGet);
  // IPv6 出口：只有 AAAA 记录的地址经代理问一次；IPv6 关闭时内核解析不到，即「没有 IPv6 出口」
  String? v6Country;
  final v6 = await get('https://api6.ipify.org/');
  if (v6.failed) {
    v6Country = v6.error == MuseFetchError.dns || v6.error == MuseFetchError.refused || v6.error == MuseFetchError.other ? '' : null;
  } else {
    final ip = v6.body.trim();
    v6Country = ip.contains(':') ? await museRaceCountry(exitGet, ip) : '';
  }
  return (asn: await asnF, v6Country: v6Country);
}

/// 一键修复的进度（给界面显示）。
typedef MuseGeminiProgress = void Function(String text);

/// 一键修复的结果。
class MuseGeminiFixResult {
  const MuseGeminiFixResult({required this.ok, required this.text, this.node, this.tests = const []});

  final bool ok;
  final String text;
  final String? node;
  final List<MuseGeminiTest> tests;
}

/// 测试可替换：等设置生效（重连）的时间、切换节点后的等待。
Duration museGeminiApplyWait = const Duration(seconds: 4);
Duration museGeminiSwitchWait = const Duration(milliseconds: 1500);

/// Gemini 一键修复：1. 打开 Gemini 专用分流（Google 全家固定走代理、屏蔽 Google 的 QUIC 与 IPv6 网段）；
/// 2. IPv6：有泄露时改成「优先 IPv4」（让 IPv6 进隧道再被 Google 网段规则拦下），否则关闭；
/// 3. 逐个切到美国等支持地区的节点实测 Gemini（最多 8 个），选家宽优先的通过者；都没通过时回到原来的节点并说明原因。
Future<MuseGeminiFixResult> museRunGeminiFix(MuseRead read, {MuseGeminiProgress? onProgress}) async {
  void say(String t) => onProgress?.call(t);
  if (!read(museRunningProvider)) return const MuseGeminiFixResult(ok: false, text: '未连接：先连接，再做一键修复');
  say('正在打开 Gemini 专用分流');
  var changed = false;
  if (!read(MusePrefs.geminiRoute)) {
    await read(MusePrefs.geminiRoute.notifier).update(true);
    changed = true;
  }
  final leak = read(museIpv6LeakProvider)?.verdict == MuseIpv6Leak.leak;
  final wantV6 = leak ? 'prefer_v4' : 'off';
  if (read(MusePrefs.ipv6Policy) != wantV6) {
    await read(MusePrefs.ipv6Policy.notifier).update(wantV6);
    changed = true;
  }
  if (changed) {
    say('设置已改，正在重新应用');
    await Future<void>.delayed(museGeminiApplyWait);
  }
  final group = read(proxiesOverviewNotifierProvider).valueOrNull;
  if (group == null) return const MuseGeminiFixResult(ok: false, text: '读不到节点列表，稍后再试');
  final original = group.selected;
  String name(OutboundInfo e) => e.tagDisplay.isNotEmpty ? e.tagDisplay : e.tag;
  final candidates = museGeminiCandidates([
    for (final e in group.items)
      if (!e.isGroup && !museIsInfoNode(name(e))) MuseGeminiCandidate(tag: e.tag, region: museRegionCode(name(e)), delay: e.urlTestDelay),
  ]);
  final tests = <MuseGeminiTest>[];
  final notifier = read(proxiesOverviewNotifierProvider.notifier);
  final get = museAvailGetFactory(museEffectiveMixedPort(read));
  for (var i = 0; i < candidates.length; i++) {
    final c = candidates[i];
    if (!read(museRunningProvider)) break;
    say('正在实测第 ${i + 1}/${candidates.length} 个节点');
    try {
      if (group.selected != c.tag || i > 0) await notifier.changeProxy(group.tag, c.tag);
      await Future<void>.delayed(museGeminiSwitchWait);
      final gemini = museGeminiAvail(await get('https://gemini.google.com/'));
      final asn = gemini.avail == MuseAvail.ok ? await museRaceAsn(museAvailExitGet(get)) : null;
      final t = MuseGeminiTest(tag: c.tag, avail: gemini.avail, kind: asn?.kind ?? MuseNetKind.unknown, delay: c.delay, at: DateTime.now());
      tests.add(t);
      read(museAvailProvider.notifier).store(MuseNodeAvail(node: c.tag, at: DateTime.now(), results: {'gemini': gemini}));
      // 家宽 / 移动网络通过就不用再测了
      if (t.ok && (t.kind == MuseNetKind.residential || t.kind == MuseNetKind.mobile)) break;
    } catch (_) {
      tests.add(MuseGeminiTest(tag: c.tag, avail: MuseAvail.unreachable, delay: c.delay, at: DateTime.now()));
    }
  }
  final labels = read(museGeminiLabelsProvider).merge(tests);
  await read(MusePrefs.geminiNodes.notifier).update(labels.toRaw());
  final best = museGeminiBest(tests);
  final target = best?.tag ?? original;
  try {
    await notifier.changeProxy(group.tag, target);
  } catch (_) {}
  if (best == null) return MuseGeminiFixResult(ok: false, text: museGeminiNoneText(tests), tests: tests);
  return MuseGeminiFixResult(ok: true, text: museGeminiAfterFixHint, node: best.tag, tests: tests);
}
