// 穿云 1.3.0 - 诊断: the one sheet for every check (was 一键诊断 + 出口检测 + 外网检测).
// 网络 → DNS → 节点 → 系统代理/VPN → 外网 → 出口 (IP / region, Google · ChatGPT · Netflix), each in
// plain Chinese (logic/diagnosis.dart), plus 复制 / 导出 the redacted log.
// Opened from the 首页 出口 IP tile; 1.10.0: also the 「诊断」 tab of 设置 › 活动 (MuseDiagnosePage).
// Part of 穿云 (GPLv3).

import 'package:hiddify/utils/uri_utils.dart';
import 'package:hiddify/core/app_info/app_info_provider.dart';
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart' hide Text;
import 'package:hiddify/core/localization/zh_text.dart';
import 'package:hiddify/features/muse/glass/muse_glass.dart';
import 'package:flutter/services.dart';
import 'package:hiddify/core/notification/in_app_notification_controller.dart';
import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/features/muse/data/chuanyun_platform.dart';
import 'package:hiddify/features/muse/data/crash_recorder.dart';
import 'package:hiddify/features/muse/data/diagnostics.dart';
import 'package:hiddify/features/muse/settings/connect_doctor_sheet.dart';
import 'package:hiddify/features/muse/settings/dns_leak_card.dart';
import 'package:hiddify/features/muse/settings/diagnose_services.dart';
import 'package:hiddify/features/muse/logic/net_tools.dart';
import 'package:hiddify/features/muse/nodes/node_list.dart';
import 'package:hiddify/features/muse/shell/muse_shell.dart' show museScrollEndGap;
import 'package:hiddify/features/muse/settings/more_settings.dart' show museSaveTextFile;
import 'package:hiddify/features/profile/notifier/active_profile_notifier.dart';
import 'package:hiddify/features/profile/notifier/profiles_update_notifier.dart';
import 'package:hiddify/features/muse/data/windows_proxy_guard.dart';
import 'package:hiddify/features/muse/home/exit_card.dart';
import 'package:hiddify/features/muse/home/muse_home_page.dart' show museServicesProvider, museServiceLabel;
import 'package:hiddify/features/muse/logic/service_probe.dart' show museServices, MuseSvcState;
import 'package:hiddify/features/muse/widget/muse_motion.dart' show museMotion;
import 'package:hiddify/features/muse/home/reachability.dart';
import 'package:hiddify/features/muse/logic/diagnosis.dart';
import 'package:hiddify/features/muse/logic/exit_check.dart';
import 'package:hiddify/features/muse/widget/grouped_list.dart';
import 'package:hiddify/features/proxy/overview/proxies_overview_notifier.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hiddify/singbox/model/singbox_config_enum.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

Future<void> showMuseDiagnoseSheet(BuildContext context) => showMuseBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  backgroundColor: MuseColors.card(context),
  builder: (_) => const MuseDiagnoseView(),
);

/// 1.20.3：诊断是设置一级（/settings/diagnose）。首页健康横幅「诊断」、出口详情「诊断」、服务状态弹层、
/// 活动旧的 ?tab=diagnose 都跳到这里。
const museDiagnoseRoute = 'diagnose';
const museDiagnosePath = '/settings/diagnose';

/// 1.37.0：基础检查做完、出口与常用服务还在测时的结论（不提前说「正常」）。
const museDiagServicesPending = '基础检查已完成，正在检测出口与常用服务';

/// 打开诊断页的某一块：[section] = 'exit'（出口与解锁）；null = 页顶。
String museDiagnoseLocation({String? section}) => section == null ? museDiagnosePath : '$museDiagnosePath?section=$section';

/// 1.20.3：设置 › 诊断 —— 页顶「连不上」流程（原一键诊断，点了才查），下面依次是检查结果、出口与解锁、
/// DNS 泄漏、日志与反馈。检查在打开时跑一次，不轮询。
class MuseDiagnoseHubPage extends StatelessWidget {
  const MuseDiagnoseHubPage({super.key, this.section});

  final String? section;

  @override
  Widget build(BuildContext context) => MuseScaffold(
    key: const ValueKey('diagnose_hub_page'),
    title: '诊断',
    body: MuseDiagnoseView(inSheet: false, hub: true, section: section),
  );
}

/// 1.10.0–1.20.2 的「活动 › 诊断」tab；1.20.3 起活动不再有这个 tab，保留给旧调用方，内容与诊断页相同。
class MuseDiagnosePage extends StatelessWidget {
  const MuseDiagnosePage({super.key, required this.header});

  final Widget header;

  @override
  Widget build(BuildContext context) => MuseScaffold(
    title: '诊断',
    body: Column(children: [header, const Expanded(child: MuseDiagnoseView(inSheet: false, hub: true))]),
  );
}

class MuseDiagnoseView extends ConsumerStatefulWidget {
  const MuseDiagnoseView({super.key, this.inSheet = true, this.hub = false, this.section});

  /// in the bottom sheet (closes itself for 切换节点 / 连接) rather than the 活动 tab
  final bool inSheet;

  /// 1.20.3：设置 › 诊断（「连不上」流程直接放在页顶，不再另开弹层）
  final bool hub;

  /// 1.20.3：打开后滚到的区块（'exit' = 出口与解锁）
  final String? section;

  @override
  ConsumerState<MuseDiagnoseView> createState() => _DiagnoseSheetState();
}

class _DiagnoseSheetState extends ConsumerState<MuseDiagnoseView> {
  final _items = <MuseDiagItem>[];
  var _running = true;

  /// 1.37.0：「出口与服务」各行（出口 ASN、Google 地区、IPv6、DNS、Google 分流、QUIC、5 项服务）；有问题结论就不写「正常」
  List<MuseDiagItem> _extra = const [];

  final _exitKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    unawaited(_run());
    if (widget.section == 'exit') {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final c = _exitKey.currentContext;
        if (c != null) Scrollable.ensureVisible(c, duration: museMotion(c));
      });
    }
  }

  void _add(MuseDiagItem item) {
    if (mounted) setState(() => _items.add(item));
  }

  Future<void> _run() async {
    final connected = ref.read(serviceRunningProvider);
    // 出口 / services: checked alongside, shown live below
    // 1.5.3: the saved result when it is still fresh (刷新 next to 出口 asks again)
    if (connected) unawaited(ref.read(museExitProvider.notifier).ensure().catchError((_) {}));
    // 网络: a domestic site, straight out (not through the proxy); its Date header checks the clock
    final direct = await _get('http://www.baidu.com/', direct: true);
    // 1.10.2: 诊断 is also a tab of 活动 now; leaving it mid-run (another tab, back) ends the run
    // here instead of touching ref after the view is gone (a StateError)
    if (!mounted) return;
    _add(museDiagNetwork(directOk: direct != null));
    // 1.4.1 时间: a clock off by minutes breaks TLS / VMess
    if (direct != null) _add(museDiagClock(museClockSkew(direct.date, DateTime.now())));
    // 1.4.1 Windows: a system proxy left pointing at a dead local port (穿云 closed abnormally)
    if (Platform.isWindows && !connected) {
      final stale = await WindowsProxyGuard.checkStale(connected: false);
      if (!mounted) return;
      if (stale.port != null || stale.stale) _add(museDiagStaleProxy(stale: stale.stale, port: stale.port));
    }
    // DNS
    final domestic = await _resolves('www.baidu.com');
    final foreign = await _resolves('www.google.com');
    if (!mounted) return;
    _add(museDiagDns(domesticOk: domestic, foreignOk: foreign));
    // 节点
    final group = ref.read(proxiesOverviewNotifierProvider).valueOrNull;
    final sel = group?.items.where((e) => e.tag == group.selected).firstOrNull;
    if (connected && group != null && sel != null && !sel.isGroup) {
      try {
        await ref.read(proxiesOverviewNotifierProvider.notifier).urlTest(sel.tag);
        await Future<void>.delayed(const Duration(seconds: 4));
      } catch (_) {}
      if (!mounted) return;
    }
    final now = ref.read(proxiesOverviewNotifierProvider).valueOrNull;
    final cur = now?.items.where((e) => e.tag == now.selected).firstOrNull;
    _add(
      museDiagNode(
        connected: connected,
        delay: cur?.urlTestDelay ?? 0,
        name: cur == null ? null : (cur.tagDisplay.isNotEmpty ? cur.tagDisplay : cur.tag),
      ),
    );
    // 代理方式（系统代理 / VPN）
    final tun = !Platform.isAndroid && ref.read(ConfigOptions.serviceMode) == ServiceMode.tun;
    bool? ours;
    if (connected && Platform.isWindows && !tun) ours = await WindowsProxyGuard.pointsAtUsNow();
    if (!mounted) return;
    _add(museDiagRouting(connected: connected, android: Platform.isAndroid, tun: tun, systemProxyOurs: ours));
    // 外网 (generate_204)
    var internet = false;
    if (connected) {
      await ref.read(museReachProvider.notifier).check();
      if (!mounted) return;
      internet = ref.read(museReachProvider) == MuseReach.ok;
    }
    _add(museDiagInternet(connected: connected, ok: internet));
    if (mounted) setState(() => _running = false);
  }

  static Future<bool> _resolves(String host) async {
    try {
      final r = await InternetAddress.lookup(host).timeout(const Duration(seconds: 5));
      return r.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  static Future<({int status, String? date})?> _get(String url, {bool direct = false}) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    if (direct) client.findProxy = (_) => 'DIRECT';
    try {
      final req = await client.getUrl(Uri.parse(url)).timeout(const Duration(seconds: 8));
      final res = await req.close().timeout(const Duration(seconds: 8));
      unawaited(res.drain<void>().catchError((_) {}));
      return (status: res.statusCode, date: res.headers.value(HttpHeaders.dateHeader));
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  bool _acting = false;

  /// 1.4.1: what the wizard's buttons do.
  Future<void> _act(MuseDiagAction a) async {
    if (_acting) return;
    setState(() => _acting = true);
    try {
      switch (a) {
        case MuseDiagAction.repairProxy:
          final ok = await WindowsProxyGuard.repairStale();
          _toast(ok ? '已修复系统代理' : '修复失败，请在 Windows 设置 › 网络 › 代理 中关闭「使用代理服务器」', error: !ok);
        case MuseDiagAction.switchNode:
          if (mounted && widget.inSheet) Navigator.of(context).pop();
          if (mounted) await showMuseNodePicker(context);
          return;
        case MuseDiagAction.testNodes:
          await museRunNodeTest(ref);
          _toast('已开始测延迟');
        case MuseDiagAction.updateSubs:
          await ref.read(foregroundProfilesUpdateNotifierProvider.notifier).trigger();
          _toast('正在更新订阅');
        case MuseDiagAction.reconnect:
          await ref.read(connectionNotifierProvider.notifier).reconnect(await ref.read(activeProfileProvider.future));
          _toast('已重新连接');
        case MuseDiagAction.connect:
          if (mounted && widget.inSheet) Navigator.of(context).pop();
          await ref.read(connectionNotifierProvider.notifier).toggleConnection();
          return;
        case MuseDiagAction.fixClock:
          if (Platform.isWindows) {
            await Process.start('cmd', ['/c', 'start', 'ms-settings:dateandtime'], mode: ProcessStartMode.detached);
          } else {
            await ChuanyunPlatform.openDateSettings();
          }
      }
      if (!mounted) return;
      setState(() {
        _items.clear();
        _running = true;
      });
      await _run();
    } catch (e) {
      _toast('操作失败：$e', error: true);
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  void _toast(String text, {bool error = false}) {
    try {
      final n = ref.read(inAppNotificationControllerProvider);
      error ? n.showErrorToast(text) : n.showSuccessToast(text);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final mt = MuseTheme.of(context);
    final connected = ref.watch(serviceRunningProvider);
    final exit = ref.watch(museExitProvider);
    (IconData, Color) icon(MuseDiagLevel l) => switch (l) {
      MuseDiagLevel.ok => (Icons.check_circle_outlined, MusePalette.green),
      MuseDiagLevel.warn => (Icons.error_outlined, MusePalette.orange),
      MuseDiagLevel.fail => (Icons.cancel_outlined, MusePalette.red),
      MuseDiagLevel.skip => (Icons.remove_circle_outlined, mt.text3),
    };
    Widget line(Widget leading, String title, Widget value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: MuseSpace.s8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1.37.0 排版：图标与第一行字的中线对齐；标签列与内容之间留空
          Padding(
            padding: EdgeInsets.only(top: ((MediaQuery.textScalerOf(context).scale(MuseTextLevel.body.lineHeight) - MuseIconSize.small) / 2).clamp(0, 99).toDouble()),
            child: leading,
          ),
          const SizedBox(width: MuseSpace.s12),
          SizedBox(width: MuseSize.labelColumnWide, child: Text(title, style: MuseType.body(context).copyWith(color: mt.text2))),
          const SizedBox(width: MuseSpace.s8),
          Expanded(child: value),
        ],
      ),
    );
    final info = exit?.info;
    return SafeArea(
      top: widget.inSheet,
      child: SingleChildScrollView(
        child: Padding(
          key: const ValueKey('diagnose_sheet'),
          padding: widget.inSheet
              ? const EdgeInsets.fromLTRB(MuseSpace.s24, 0, MuseSpace.s24, MuseSpace.s16)
              : EdgeInsets.fromLTRB(MuseSpace.page(context), 0, MuseSpace.page(context), museScrollEndGap(context, MuseSpace.s16)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.inSheet) ...[
                Text('诊断', style: MuseType.title(context)),
                const SizedBox(height: MuseSpace.s8),
              ],
              // 1.20.3：没连上时「连不上」流程放在页顶（原「连不上？一键诊断」弹层，点「开始诊断」才查）
              if (widget.hub && !connected) ...[
                const MuseConnectDoctorView(embedded: true),
                const SizedBox(height: MuseSpace.s16),
                Text('基础检查', style: MuseType.body(context).copyWith(fontWeight: FontWeight.w600)),
              ],
              for (final item in _items)
                line(
                  Icon(icon(item.level).$1, color: icon(item.level).$2, size: MuseIconSize.small),
                  item.title,
                  Text(item.text, style: MuseType.body(context)),
                ),
              if (connected) ...[
                SizedBox(key: _exitKey, height: MuseSpace.s8),
                Text('出口与解锁', style: MuseType.body(context).copyWith(fontWeight: FontWeight.w600)),
                line(
                  Icon(
                    info != null ? Icons.check_circle_outlined : Icons.travel_explore_outlined,
                    color: info != null ? MusePalette.green : mt.text3,
                    size: MuseIconSize.small,
                  ),
                  '出口',
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                        key: const ValueKey('diagnose_exit'),
                        info != null
                            ? '${museCountryFlag(info.country) ?? ''} ${museCountryLabel(info.country)} · ${museMaskIp(info.ip)}'.trim()
                            : (exit?.infoFailed ?? false)
                            ? '获取出口失败'
                            : '检测中…',
                        style: MuseType.body(context).copyWith(fontFeatures: MuseType.tabular),
                        ),
                      ),
                      SizedBox(
                        width: MuseSize.flagBox,
                        height: MuseIconSize.small,
                        child: exit?.refreshing ?? false
                            ? Center(
                                key: const ValueKey('diagnose_exit_refreshing'),
                                child: SizedBox(
                                  width: MuseIconSize.tiny,
                                  height: MuseIconSize.tiny,
                                  child: CircularProgressIndicator(strokeWidth: MuseSize.spinnerStroke, color: mt.text2),
                                ),
                              )
                            : IconButton(
                                key: const ValueKey('diagnose_exit_refresh'),
                                tooltip: museZh('刷新'),
                                padding: EdgeInsets.zero,
                                iconSize: MuseIconSize.small,
                                icon: Icon(Icons.refresh_outlined, color: mt.text3),
                                onPressed: () => unawaited(ref.read(museExitProvider.notifier).check().catchError((_) {})),
                              ),
                      ),
                    ],
                  ),
                ),
                // 1.20.3：出口区和首页「服务状态」用同一套解锁检测数据，点了才检测（不再单独测 Google / ChatGPT / Netflix）
                const SizedBox(height: MuseSpace.s4),
                const MuseDiagnoseUnlockBlock(),
                // 1.37.0：常用服务可用性（四态）与出口网络检查，打开诊断时跑一次
                MuseDiagnoseServicesBlock(onItems: (items) => mounted ? setState(() => _extra = items) : null),
              ],
              if (_running)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: MuseSpace.s12),
                  child: Center(child: SizedBox(width: MuseIconSize.small, height: MuseIconSize.small, child: CircularProgressIndicator(strokeWidth: 2))),
                )
              else ...[
                const SizedBox(height: MuseSpace.s16),
                Text(
                  connected && _extra.isEmpty ? museDiagServicesPending : museDiagConclusion([..._items, ..._extra]),
                  key: const ValueKey('diagnose_conclusion'),
                  style: MuseType.body(context).copyWith(fontWeight: FontWeight.w600),
                ),
                // 1.4.1 向导: one tap for the fix
                if (museDiagActions(_items, connected: connected).isNotEmpty) ...[
                  const SizedBox(height: MuseSpace.s12),
                  Wrap(
                    key: const ValueKey('diagnose_actions'),
                    spacing: MuseSpace.s8,
                    runSpacing: MuseSpace.s8,
                    children: [
                      for (final a in museDiagActions(_items, connected: connected))
                        FilledButton.tonal(
                          key: ValueKey('diagnose_action_${a.name}'),
                          onPressed: _acting ? null : () => _act(a),
                          child: Text(a.title),
                        ),
                    ],
                  ),
                ],
              ],
              // 1.13.0: 连不上 → the connect doctor (端口占用、其他 VPN、节点可达, with fixes)
              // 1.20.3：诊断页上它在页顶（见上），这里只在旧弹层里留按钮
              if (!connected && !widget.hub) ...[
                const SizedBox(height: MuseSpace.s8),
                TextButton.icon(
                  key: const ValueKey('diagnose_connect_doctor'),
                  onPressed: () => showMuseConnectDoctor(context),
                  icon: const Icon(Icons.medical_services_outlined, size: MuseIconSize.small),
                  label: const Text('连不上？查原因'),
                ),
              ],
              // 1.15.0 R20: DNS 泄漏检测（点按才测）
              const SizedBox(height: MuseSpace.s16),
              const MuseDnsLeakCard(),
              const SizedBox(height: MuseSpace.s16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const ValueKey('diagnose_copy_log'),
                      icon: const Icon(Icons.copy_outlined, size: MuseIconSize.small),
                      label: const Text('复制日志'),
                      onPressed: () async {
                        final text = await MuseDiagnostics.redactedText(ref);
                        if (text == null) return _toast('读取日志失败', error: true);
                        await Clipboard.setData(ClipboardData(text: text));
                        _toast('已复制（已脱敏）');
                      },
                    ),
                  ),
                  const SizedBox(width: MuseSpace.s12),
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const ValueKey('diagnose_export_log'),
                      icon: const Icon(Icons.ios_share_outlined, size: MuseIconSize.small),
                      label: const Text('导出日志'),
                      onPressed: () async {
                        if (!await MuseDiagnostics.export(ref)) _toast('导出失败', error: true);
                      },
                    ),
                  ),
                ],
              ),
              // 1.4.1: the local crash log, redacted (nothing is uploaded)
              Wrap(
                spacing: MuseSpace.s8,
                children: [
                  // 1.5.0 #233: diagnosis + crash log copied, an issue opened with version / system
                  TextButton.icon(
                    key: const ValueKey('diagnose_feedback'),
                    icon: const Icon(Icons.feedback_outlined, size: MuseIconSize.small),
                    label: const Text('反馈问题'),
                    onPressed: () async {
                      final log = await MuseDiagnostics.redactedText(ref) ?? '';
                      final crashes = MuseCrashRecorder.exportText(ref.read(sharedPreferencesProvider).requireValue);
                      await Clipboard.setData(ClipboardData(text: [log, if (crashes.isNotEmpty) crashes].join('\n\n')));
                      final info = ref.read(appInfoProvider).valueOrNull;
                      final uri = museFeedbackIssueUri(
                        version: info == null ? '未知' : '${info.version} (${info.buildNumber})',
                        system: '${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
                      );
                      _toast('诊断信息已复制，请粘贴到反馈里');
                      await UriUtils.tryLaunch(uri);
                    },
                  ),
                  TextButton.icon(
                  key: const ValueKey('diagnose_export_crashes'),
                  icon: const Icon(Icons.bug_report_outlined, size: MuseIconSize.small),
                  label: const Text('导出崩溃记录'),
                  onPressed: () async {
                    final text = MuseCrashRecorder.exportText(ref.read(sharedPreferencesProvider).requireValue);
                    if (text.isEmpty) return _toast('没有崩溃记录');
                    if (!context.mounted) return;
                    final ok = await museSaveTextFile(context, 'chuanyun-crashes.txt', text);
                    if (ok) _toast('已导出（已脱敏）');
                  },
                ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 1.20.3：诊断页「出口与解锁」——读首页「服务状态」同一个 provider，点「检测解锁」才检测。
class MuseDiagnoseUnlockBlock extends ConsumerWidget {
  const MuseDiagnoseUnlockBlock({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mt = MuseTheme.of(context);
    final s = ref.watch(museServicesProvider);
    return Column(
      key: const ValueKey('diagnose_unlock'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (s.results.isEmpty && !s.checking)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: MuseSpace.s4),
            child: Text('解锁检测还没做过，点下面按钮检测 ${museServices.length} 个常用服务', style: MuseType.caption(context).copyWith(color: mt.text2)),
          )
        else
          for (final sv in museServices)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: MuseSpace.s4),
              child: Row(
                children: [
                  SizedBox(width: MuseSize.labelColumnWide + MuseIconSize.small + MuseSpace.s12, child: Text(sv.name, style: MuseType.body(context).copyWith(color: mt.text2))),
                  Expanded(
                    child: Text(
                      museServiceLabel(s.results[sv.key] ?? (s.checking ? MuseSvcState.checking : MuseSvcState.unknown), s.ms[sv.key], region: s.regions[sv.key]),
                      style: MuseType.body(context).copyWith(fontFeatures: MuseType.tabular),
                    ),
                  ),
                ],
              ),
            ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            key: const ValueKey('diagnose_unlock_check'),
            onPressed: s.checking ? null : () => ref.read(museServicesProvider.notifier).check(force: true),
            icon: const Icon(Icons.travel_explore_outlined, size: MuseIconSize.small),
            label: Text(s.checking ? '正在检测' : (s.results.isEmpty ? '检测解锁' : '重新检测')),
          ),
        ),
      ],
    );
  }
}
