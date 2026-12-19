// 穿云 1.37.0 - 诊断页「出口与服务」：出口的国家 / ASN / 机房家宽、Google 判定的地区、IPv6、DNS 泄漏、Google 分流、
// QUIC，以及 Gemini、ChatGPT、Claude、YouTube、Netflix 五项可用性（四态 + 中文原因与建议）。打开诊断时跑一次
// （连接状态下），并发有限，不轮询。Gemini 打不开时按可能性列原因、给「一键修复」。
// 判定都在 logic/（svc_avail / exit_asn / gemini_diag / gemini_route），这里只取数和显示。
// Part of 穿云 (GPLv3).

import 'dart:async';

import 'package:flutter/material.dart' hide Text;
import 'package:hiddify/core/localization/zh_text.dart';
import 'package:hiddify/core/notification/in_app_notification_controller.dart';
import 'package:hiddify/features/muse/home/home_data.dart' show museRunningProvider;
import 'package:hiddify/features/muse/data/gemini_service.dart';
import 'package:hiddify/features/muse/data/ipv6_leak_check.dart';
import 'package:hiddify/features/muse/data/muse_prefs.dart';
import 'package:hiddify/features/muse/data/per_app_bypass.dart';
import 'package:hiddify/features/muse/data/port_override.dart';
import 'package:hiddify/features/muse/home/node_label.dart';
import 'package:hiddify/features/muse/logic/diagnosis.dart';
import 'package:hiddify/features/muse/logic/dns_leak.dart';
import 'package:hiddify/features/muse/logic/gemini_diag.dart';
import 'package:hiddify/features/muse/logic/gemini_route.dart';
import 'package:hiddify/features/muse/logic/ipv6_leak.dart';
import 'package:hiddify/features/muse/settings/more_settings.dart' show museEffectiveRules;
import 'package:hiddify/features/muse/widget/grouped_list.dart';
import 'package:hiddify/features/proxy/overview/proxies_overview_notifier.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// 诊断「出口与服务」：跑完后把各行交给 [onItems]（诊断结论据此不写「正常」）。
/// 1.37.0：测试用——设了就直接显示这组结果，不发请求（v1370_type_test 的排版截图）。
@visibleForTesting
MuseExitFacts? museDiagServicesDebugFacts;

class MuseDiagnoseServicesBlock extends ConsumerStatefulWidget {
  const MuseDiagnoseServicesBlock({super.key, this.onItems});

  final void Function(List<MuseDiagItem> items)? onItems;

  @override
  ConsumerState<MuseDiagnoseServicesBlock> createState() => _ServicesState();
}

class _ServicesState extends ConsumerState<MuseDiagnoseServicesBlock> {
  MuseExitFacts? _facts;
  var _running = false;
  var _fixing = false;
  String? _fixText;
  bool? _fixOk;

  @override
  void initState() {
    super.initState();
    if (museDiagServicesDebugFacts case final f?) {
      _facts = f;
      return;
    }
    if (ref.read(museRunningProvider)) unawaited(_run());
  }

  String? _currentNode() {
    final g = ref.read(proxiesOverviewNotifierProvider).valueOrNull;
    final sel = g?.items.where((e) => e.tag == g.selected).firstOrNull;
    return sel == null || sel.isGroup ? g?.selected : sel.tag;
  }

  Future<void> _run() async {
    if (_running) return;
    setState(() => _running = true);
    final port = museEffectiveMixedPort(ref.read);
    final get = museAvailGetFactory(port);
    final g = ref.read(proxiesOverviewNotifierProvider).valueOrNull;
    final sel = g?.items.where((e) => e.tag == g.selected).firstOrNull;
    final nodeName = sel == null ? '' : (sel.tagDisplay.isNotEmpty ? sel.tagDisplay : sel.tag);
    final node = _currentNode() ?? '';
    // 同时最多 2 个请求：服务检测自己限 2 个；出口与 DNS 在它之后
    final availF = ref.read(museAvailProvider.notifier).check(node);
    final avail = (await availF)?.results ?? ref.read(museAvailProvider).cache.of(node)?.results ?? const {};
    if (!mounted) return;
    final net = await museProbeExitNetwork(get);
    if (!mounted) return;
    final dns = await museRunDnsLeakTest(port: port, connected: true);
    if (!mounted) return;
    final geminiOn = ref.read(MusePrefs.geminiRoute);
    final rules = museEffectiveRules(ref);
    final perApp = ref.read(musePerAppStateProvider).valueOrNull ?? (mode: null, active: const <String>{});
    final leak = ref.read(museIpv6LeakProvider)?.verdict;
    final facts = MuseExitFacts(
      asn: net.asn,
      nodeRegion: nodeName.isEmpty ? null : museRegionCode(nodeName),
      googleRegion: avail['gemini']?.region,
      v6Country: net.v6Country,
      v6Leak: leak == null || leak == MuseIpv6Leak.checking || leak == MuseIpv6Leak.unknown ? null : leak == MuseIpv6Leak.leak,
      dnsLeak: dns.failed ? null : dns.verdict == MuseDnsLeakVerdict.leak,
      dnsGeo: dns.resolverGeo,
      googleDirect: museGeminiDirectHosts(rules),
      geminiRuleOn: geminiOn,
      quicBlocked: geminiOn || ref.read(MusePrefs.blockQuic),
      bypassedGooglePkgs: geminiOn ? const [] : museBypassedPackages(museGeminiPackages, perApp),
      avail: avail,
    );
    if (!mounted) return;
    setState(() {
      _facts = facts;
      _running = false;
    });
    widget.onItems?.call(museExitDiagItems(facts));
  }

  Future<void> _fix() async {
    if (_fixing) return;
    setState(() {
      _fixing = true;
      _fixText = '正在准备';
      _fixOk = null;
    });
    final r = await museRunGeminiFix(ref.read, onProgress: (t) => mounted ? setState(() => _fixText = t) : null);
    if (!mounted) return;
    setState(() {
      _fixing = false;
      _fixText = r.text;
      _fixOk = r.ok;
    });
    try {
      final n = ref.read(inAppNotificationControllerProvider);
      r.ok ? n.showSuccessToast('已切到 Gemini 可用的节点') : n.showErrorToast('没有找到 Gemini 可用的节点');
    } catch (_) {}
    if (r.ok) unawaited(_run());
  }

  @override
  Widget build(BuildContext context) {
    final mt = MuseTheme.of(context);
    final f = _facts;
    final body = MuseTextLevel.body.style(context, color: mt.text1);
    final label = MuseTextLevel.body.style(context, color: mt.text2);
    (IconData, Color) icon(MuseDiagLevel l) => switch (l) {
      MuseDiagLevel.ok => (Icons.check_circle_outlined, MusePalette.green),
      MuseDiagLevel.warn => (Icons.error_outlined, MusePalette.orange),
      MuseDiagLevel.fail => (Icons.cancel_outlined, MusePalette.red),
      MuseDiagLevel.skip => (Icons.remove_circle_outlined, mt.text3),
    };
    final advice = f == null ? null : museGeminiAdvice(f);
    return Column(
      key: const ValueKey('diagnose_services'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: MuseSpace.s8),
        Text('常用服务可用性', style: body.copyWith(fontWeight: FontWeight.w600)),
        if (f == null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: MuseSpace.s8),
            child: Text(_running ? '正在检测出口和 Gemini、ChatGPT、Claude、YouTube、Netflix…' : '连接后打开诊断会检测这一组', style: label),
          )
        else
          for (final item in museExitDiagItems(f))
            Padding(
              key: ValueKey('diagnose_svc_${item.title}'),
              padding: const EdgeInsets.symmetric(vertical: MuseSpace.s8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 1.37.0 排版：图标与第一行字的中线对齐（行高 24 × 字号倍数，图标 20）
                  Padding(
                    padding: EdgeInsets.only(top: ((MediaQuery.textScalerOf(context).scale(MuseTextLevel.body.lineHeight) - MuseIconSize.small) / 2).clamp(0, 99).toDouble()),
                    child: Icon(icon(item.level).$1, color: icon(item.level).$2, size: MuseIconSize.small),
                  ),
                  const SizedBox(width: MuseSpace.s12),
                  SizedBox(width: MuseSize.labelColumnWide, child: Text(item.title, style: label)),
                  const SizedBox(width: MuseSpace.s8), // 1.37.0 排版：标签列与内容之间留空，长标签不再贴着内容
                  Expanded(child: Text(item.text, style: body)),
                ],
              ),
            ),
        if (advice != null) ...[
          const SizedBox(height: MuseSpace.s8),
          Text(advice.headline, key: const ValueKey('diagnose_gemini_headline'), style: body.copyWith(fontWeight: FontWeight.w600)),
          for (var i = 0; i < advice.causes.length; i++)
            Padding(
              padding: const EdgeInsets.only(top: MuseSpace.s4),
              child: museHangingLine('${i + 1}.', advice.causes[i], body),
            ),
          const SizedBox(height: MuseSpace.s8),
          Text('可以这样处理：', style: body.copyWith(fontWeight: FontWeight.w600)),
          for (final s in advice.steps)
            Padding(
              padding: const EdgeInsets.only(top: MuseSpace.s4),
              child: museHangingLine('·', s, body),
            ),
        ],
        if (f != null && (advice != null || _fixText != null)) ...[
          const SizedBox(height: MuseSpace.s12),
          Wrap(
            spacing: MuseSpace.s8,
            runSpacing: MuseSpace.s8,
            children: [
              FilledButton.tonal(
                key: const ValueKey('diagnose_gemini_fix'),
                onPressed: _fixing ? null : _fix,
                child: Text(_fixing ? '正在修复' : '一键修复'),
              ),
            ],
          ),
          if (advice != null)
            Padding(
              padding: const EdgeInsets.only(top: MuseSpace.s4),
              child: Text('包含：${[for (final x in advice.fixes) x.title].join('、')}', style: MuseTextLevel.footnote.style(context, color: mt.text2)),
            ),
        ],
        if (_fixText != null)
          Padding(
            padding: const EdgeInsets.only(top: MuseSpace.s8),
            child: Text(
              _fixText!,
              key: const ValueKey('diagnose_gemini_fix_text'),
              style: body.copyWith(color: _fixOk == false ? MusePalette.red : mt.text1),
            ),
          ),
        if (f != null)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              key: const ValueKey('diagnose_services_again'),
              onPressed: _running || _fixing ? null : _run,
              icon: const Icon(Icons.refresh_outlined, size: MuseIconSize.small),
              label: Text(_running ? '正在检测' : '重新检测'),
            ),
          ),
      ],
    );
  }
}

/// 设置 › 分流规则里「Gemini 专用分流」开关下的说明。
const museGeminiRouteInfo = 'Google 全家（gemini.google.com、googleapis.com、gstatic.com、googleusercontent.com 等）和安卓上的 Gemini、Google、Play 服务、Play 商店固定走代理、不直连，域名由远端 DNS 解析；屏蔽 Google 的 QUIC（UDP 443）和 IPv6 网段，让这部分流量只走 IPv4';

/// 1.37.0 排版：编号 / 项目符号列表的悬挂缩进——第二行与正文对齐，不再折回到编号下面。
Widget museHangingLine(String mark, String text, TextStyle style) => Row(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    ConstrainedBox(constraints: const BoxConstraints(minWidth: MuseSpace.s16), child: Text(mark, style: style)),
    const SizedBox(width: MuseSpace.s4),
    Expanded(child: Text(text, style: style)),
  ],
);
