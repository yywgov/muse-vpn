// 穿云 1.40.0：全局去小字（用户 12-26「下一波优化改进，全局去小字」）。
// 全应用所有文字的实际渲染字号 ≥ 14（逻辑像素，系统字号 1.0 时；FittedBox / 自己的 textScaler 缩小的也算）：
//   · 经典与飞行仪表台两个主题 × 浅深 × 简繁，一级页（首页 / 节点 / 设置）、二三级页、订阅弹层、底部弹层、
//     对话框、提示条（toast）、tooltip、底栏 / 侧栏标签，手机与桌面（Windows / macOS 同一套侧栏布局）；
//   · 去掉小字不能造成溢出或截断：320 宽窄屏、系统字号 1.3 / 2.0 下不溢出、没有其他 FlutterError，
//     一级页与订阅弹层的字不被省略号截断（用户自己起的超长名字除外）。
// 源码 lint（lib 里不许出现 < 14 的字号字面量或令牌）在 v1400_min_text_lint_test。
// 本文件是页面清单与检查；四个测试文件（v1400_min_text_test / _2 / _3 / _4）各跑四分之一（单个文件跑得完）。
// Part of 穿云 (GPLv3).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/notification/in_app_notification_controller.dart';
import 'package:hiddify/features/about/widget/about_page.dart';
import 'package:hiddify/features/about/widget/open_source_page.dart';
import 'package:hiddify/features/muse/activity/activity_page.dart';
import 'package:hiddify/features/muse/config/muse_config_page.dart';
import 'package:hiddify/features/muse/config/rules_page.dart';
import 'package:hiddify/features/muse/config/sub_override_page.dart';
import 'package:hiddify/features/muse/connections/connections_page.dart';
import 'package:hiddify/features/muse/home/changelog_dialog.dart';
import 'package:hiddify/features/muse/home/exit_detail_sheet.dart';
import 'package:hiddify/features/muse/home/muse_home_page.dart';
import 'package:hiddify/features/muse/local_api/local_api_client.dart';
import 'package:hiddify/features/muse/logs/logs_page.dart';
import 'package:hiddify/features/muse/nodes/muse_nodes_page.dart';
import 'package:hiddify/features/muse/nodes/node_list.dart';
import 'package:hiddify/features/muse/settings/auto_connect_page.dart';
import 'package:hiddify/features/muse/settings/connect_doctor_sheet.dart';
import 'package:hiddify/features/muse/settings/diagnose_sheet.dart';
import 'package:hiddify/features/muse/settings/more_settings.dart';
import 'package:hiddify/features/muse/settings/resources_page.dart';
import 'package:hiddify/features/muse/settings/settings_search.dart';
import 'package:hiddify/features/muse/settings/theme_preview_page.dart';
import 'package:hiddify/features/muse/settings/wifi_mode_page.dart';
import 'package:hiddify/features/muse/settings/windows_extras.dart';
import 'package:hiddify/features/muse/traffic/traffic_page.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_flight.dart';
import 'package:hiddify/features/route_rules/overview/rule_page.dart';
import 'package:hiddify/features/settings/overview/sections/tls_tricks_page.dart';
import 'package:hiddify/features/settings/overview/settings_page.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:toastification/toastification.dart';

import 'flight_harness.dart';
import 'min_text_harness.dart';
import 'type_harness.dart';

/// 打开一个弹层 / 对话框 / 提示条的页面：底下是 [base]，第一帧后调 [open]。
class _Open extends ConsumerStatefulWidget {
  const _Open(this.open, {this.base = const MuseNodesPage()});

  final void Function(BuildContext context, WidgetRef ref) open;
  final Widget base;

  @override
  ConsumerState<_Open> createState() => _OpenState();
}

class _OpenState extends ConsumerState<_Open> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.open(context, ref);
    });
  }

  @override
  Widget build(BuildContext context) => ToastificationWrapper(child: widget.base);
}

MuseConn _conn() => MuseConn(
  id: 'c1',
  host: 'www.google.com',
  destination: '142.250.1.1:443',
  network: 'tcp',
  inbound: 'mixed',
  chains: const ['🇭🇰 香港 01 IPLC 专线'],
  rule: 'final',
  process: 'com.android.chrome',
  upload: 1024,
  download: 204800,
  start: DateTime(2026, 12, 26, 2),
);

/// 一页：名字、外壳里选中的一级页、页面、是否查截断
typedef MusePageCase = (String, int, Widget, bool);

/// 一级页 + 订阅弹层（查截断）
final List<MusePageCase> musePrimaryPages = [
  ('首页', 0, const MuseHomePage(), true),
  ('节点', 1, const MuseNodesPage(), true),
  ('设置', 2, const SettingsPage(), true),
  ('订阅弹层', 1, const MuseFlightSubsShot(), true),
];

/// 二、三级页（与 v1351_pages_test 同一张清单）
final List<MusePageCase> museSubPages = [
  ('外观', 2, const MuseAppearancePage(android: true, windows: false), false),
  ('外观 Windows', 2, const MuseAppearancePage(android: false, windows: true), false),
  ('自动连接', 2, const MuseAutoConnectPage(android: true, windows: false), false),
  ('网络', 2, const MuseNetworkPage(windows: false), false),
  ('网络 Windows', 2, const MuseNetworkPage(windows: true), false),
  ('节点设置', 2, const MuseNodeSettingsPage(), false),
  ('订阅设置', 2, const MuseSubSettingsPage(), false),
  ('内核与资源', 2, const MuseResourcesPage(), false),
  ('开发者选项', 2, const MuseDeveloperPage(), false),
  ('隐私', 2, const MusePrivacyPage(android: true), false),
  ('统计', 2, const MuseStatsPage(), false),
  ('主题预览', 2, const MuseThemePreviewPage(), false),
  ('按 Wi‑Fi', 2, const MuseWifiRulesPage(), false),
  ('快捷键', 2, const MuseHotkeysPage(), false),
  ('诊断', 2, const MuseDiagnoseHubPage(), false),
  ('关于', 2, const AboutPage(), false),
  ('开源许可', 2, const OpenSourcePage(), false),
  ('订阅管理', 2, const MuseConfigPage(), false),
  ('规则', 2, const MuseRulesPage(), false),
  ('分流规则', 2, const MuseRoutingPage(), false),
  ('分流预设', 2, const MusePresetsPage(), false),
  ('指定节点', 2, const MuseNodeRulesPage(), false),
  ('远程规则集', 2, const MuseRemoteRuleSetsPage(), false),
  ('规则测试', 2, const MuseRuleTesterPage(), false),
  ('订阅覆写', 2, const MuseSubOverridePage(profileId: 'p0', profileName: '一个名字非常长的机场订阅（备用线路 · 每月 200 GB）'), false),
  ('分流与活动', 2, const MuseTrafficPage(), false),
  for (final tab in MuseActivityTab.values) ('活动 ${tab.title}', 2, MuseActivityPage(initial: tab), false),
  ('连接', 2, const MuseConnectionsPage(), false),
  ('日志', 2, const MuseLogsPage(), false),
  ('TLS 技巧', 2, const TlsTricksPage(), false),
  ('规则编辑', 2, const RulePage(), false),
];

/// 弹层、对话框、提示条、tooltip
final List<MusePageCase> museOverlays = [
  ('出口详情弹层', 0, _Open((c, r) => showMuseExitDetailSheet(c), base: const MuseHomePage()), false),
  ('选节点弹层', 0, _Open((c, r) => showMuseNodePicker(c), base: const MuseHomePage()), false),
  ('首页卡片编辑弹层', 0, _Open((c, r) => showMuseTileEditor(c), base: const MuseHomePage()), false),
  ('诊断弹层', 2, _Open((c, r) => showMuseDiagnoseSheet(c), base: const SettingsPage()), false),
  ('连不上排查弹层', 2, _Open((c, r) => showMuseConnectDoctor(c), base: const SettingsPage()), false),
  ('设置搜索', 2, _Open((c, r) => showMuseSettingsSearch(c, android: true, windows: false), base: const SettingsPage()), false),
  ('拦截记录弹层', 2, _Open((c, r) => showMuseBlockedHostsSheet(c), base: const SettingsPage()), false),
  ('快捷规则弹层', 2, _Open((c, r) => showMuseQuickRulesSheet(c), base: const SettingsPage()), false),
  ('更新说明对话框', 0, _Open((c, r) => showMuseChangelogDialog(c, r, version: '1.40.0'), base: const MuseHomePage()), false),
  ('单选对话框', 2, _Open((c, r) => musePick<int>(c, '主题风格', [(0, '经典'), (1, '飞行仪表台')], 0), base: const SettingsPage()), false),
  ('连接详情弹层', 2, _Open((c, r) => showMuseConnDetail(c, r, _conn()), base: const MuseConnectionsPage()), false),
  ('提示条', 1, _Open((c, r) => r.read(inAppNotificationControllerProvider).showInfoToast('已复制 3 个节点', action: (label: '撤销', onPressed: () {}))), false),
  ('错误提示条', 1, _Open((c, r) => r.read(inAppNotificationControllerProvider).showErrorToast('连接超时，请换一个节点再试')), false),
  ('tooltip', 1, _Open((c, r) {
    final e = find.byType(Tooltip).evaluate().firstOrNull;
    if (e is StatefulElement && e.state is TooltipState) (e.state as TooltipState).ensureTooltipVisible();
  }), false),
];

/// 用户自己起的超长名字（测试数据故意超长）：一行放不下时省略是预期的
const _allowTruncate = {'一个名字非常长', '一個名字非常長', 'DediRock', '家宽 AI', '家寬 AI'};

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 6; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await t.pump(const Duration(milliseconds: 300));
  }
}

/// 装上一页，查小字（含滚到底）、溢出；[truncate] 时查截断。
Future<List<String>> museCheckPage(WidgetTester t, MuseTypeEnv env, MusePageCase p, MuseUiTheme ui, {Size? size, bool small = true, bool truncate = false}) async {
  final errors = <String>[];
  final old = FlutterError.onError;
  FlutterError.onError = (d) => errors.add(d.exceptionAsString().split('\n').take(3).join(' '));
  final problems = <String>[];
  try {
    await museTypePump(t, env, p.$2, p.$3, ui: ui, profiles: p.$1 == '订阅弹层' ? museFlightProfiles() : null, size: size);
    await _settle(t);
    void scan() {
      if (small) problems.addAll(museSmallText(t, textScale: env.scale).where((e) => !problems.contains(e)));
      if (truncate) problems.addAll(museTypeScan(t, allowTruncate: _allowTruncate).where((e) => e.startsWith('截断') && !problems.contains(e)));
      problems.addAll(museFloorClipped(t).where((e) => !problems.contains(e)));
    }

    scan();
    // 滚到底再查（最多前三个可滚动区，直接跳到底，不用拖动手势）
    final scrolls = find.byType(Scrollable, skipOffstage: false).evaluate().whereType<StatefulElement>().map((e) => e.state).whereType<ScrollableState>().take(3).toList();
    for (final st in scrolls) {
      if (!st.mounted || !st.position.hasContentDimensions) continue;
      st.position.jumpTo(st.position.maxScrollExtent);
      await t.pump(const Duration(milliseconds: 600));
      scan();
    }
  } finally {
    FlutterError.onError = old;
  }
  final exc = t.takeException();
  if (exc != null) errors.add('$exc'.split('\n').first);
  await museTypeDone(t);
  return [...errors.map((e) => '错误：$e'), ...problems];
}

const _themes = [MuseUiTheme.classic, MuseUiTheme.flight];

String _ui(MuseUiTheme u) => u == MuseUiTheme.classic ? '经典' : '仪表台';

/// 全部检查，按 [shard] / [shards] 分片（每片取页面清单里下标 % shards == shard 的页面）。
void museMinTextTests(int shard, int shards) {
  final all = [...musePrimaryPages, ...museSubPages, ...museOverlays];
  bool mine(int i) => i % shards == shard;

  group('实际字号 ≥ 14：两主题 × 浅深 × 简繁（手机 1.0）', () {
    for (final (i, p) in all.indexed) {
      if (!mine(i)) continue;
      for (final ui in _themes) {
        testWidgets('${p.$1} ${_ui(ui)}：浅深 × 简繁 没有小于 14 的字、不溢出', (t) async {
          final out = <String>[];
          for (final hant in [false, true]) {
            for (final dark in [false, true]) {
              final env = MuseTypeEnv(hant: hant, dark: dark, scale: 1, desktop: false);
              out.addAll((await museCheckPage(t, env, p, ui, truncate: p.$4)).map((e) => '${env.name} $e'));
            }
          }
          expect(out, isEmpty, reason: out.join('\n'));
        });
      }
    }
  });

  group('桌面布局（Windows / macOS）1.0', () {
    for (final (i, p) in all.indexed) {
      if (!mine(i)) continue;
      for (final ui in _themes) {
        testWidgets('${p.$1} ${_ui(ui)} 桌面：没有小于 14 的字、不溢出', (t) async {
          final out = <String>[];
          for (final dark in [false, true]) {
            final env = MuseTypeEnv(hant: dark, dark: dark, scale: 1, desktop: true);
            out.addAll((await museCheckPage(t, env, p, ui, truncate: p.$4)).map((e) => '${env.name} $e'));
          }
          expect(out, isEmpty, reason: out.join('\n'));
        });
      }
    }
  });

  group('去小字不造成溢出 / 截断：320 宽 × 系统字号 1.0 / 1.3 / 2.0', () {
    for (final (i, p) in all.indexed) {
      if (!mine(i)) continue;
      for (final ui in _themes) {
        testWidgets('${p.$1} ${_ui(ui)}：320 宽 1.0 / 1.3 / 2.0 不溢出${p.$4 ? '、不截断' : ''}', (t) async {
          final out = <String>[];
          for (final scale in [1.0, 1.3, 2.0]) {
            final env = MuseTypeEnv(hant: scale == 1.3, dark: scale == 2.0, scale: scale, desktop: false);
            out.addAll((await museCheckPage(t, env, p, ui, size: const Size(320, 640), small: scale == 1.0, truncate: p.$4)).map((e) => '320 ${env.name} $e'));
          }
          expect(out, isEmpty, reason: out.join('\n'));
        });
      }
    }
  });
}
