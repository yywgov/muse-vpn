// 穿云 1.35.1：二级、三级页面按 1.35 设计语言统一（用户 12-18）。每个非一级页面（设置下各子页、分流规则与活动
// /settings/traffic、订阅 / 覆写编辑、日志、连接、关于、开源许可…）在 320 宽、系统字号 1.3、浅色与深色下：
// 不溢出、没有其他 FlutterError；渲染出来的字中文 ≥ 14、拉丁 / 数字 ≥ 12；页标题只在 AppBar 出现一次。
// 源码扫描（硬编码颜色 / 阴影、旧字阶）在 v1351_pages_scan_test。
// Part of 穿云 (GPLv3).


import 'package:flutter/rendering.dart';
import 'package:hiddify/features/muse/connections/connections_page.dart';
import 'package:hiddify/features/muse/logs/logs_page.dart';
import 'package:hiddify/features/route_rules/overview/rule_page.dart';
import 'package:hiddify/features/settings/overview/sections/tls_tricks_page.dart';
import 'package:hiddify/features/muse/settings/diagnose_sheet.dart';
import 'package:hiddify/features/muse/settings/theme_preview_page.dart';
import 'package:hiddify/features/muse/settings/wifi_mode_page.dart';
import 'package:hiddify/features/muse/settings/windows_extras.dart';
import 'package:hiddify/features/muse/traffic/traffic_page.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart';
import 'dart:async';

import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/app_info/app_info_provider.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/model/app_info_entity.dart';
import 'package:hiddify/core/model/environment.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/core/theme/app_theme.dart';
import 'package:hiddify/core/theme/app_theme_mode.dart';
import 'package:hiddify/features/about/widget/about_page.dart';
import 'package:hiddify/features/about/widget/open_source_page.dart';
import 'package:hiddify/features/connection/model/connection_status.dart';
import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/muse/activity/activity_page.dart';
import 'package:hiddify/features/muse/config/muse_config_page.dart';
import 'package:hiddify/features/muse/config/rules_page.dart';
import 'package:hiddify/features/muse/config/sub_override_page.dart';
import 'package:hiddify/features/muse/desktop/hotkeys.dart';
import 'package:hiddify/features/muse/desktop/on_demand.dart';
import 'package:hiddify/features/muse/home/exit_card.dart';
import 'package:hiddify/features/muse/home/home_data.dart';
import 'package:hiddify/features/muse/home/reachability.dart';
import 'package:hiddify/features/muse/local_api/local_api_client.dart';
import 'package:hiddify/features/muse/local_api/local_api_providers.dart';
import 'package:hiddify/features/muse/logic/core_kind.dart';
import 'package:hiddify/features/muse/logic/exit_check.dart';
import 'package:hiddify/features/muse/settings/auto_connect_page.dart';
import 'package:hiddify/features/muse/settings/more_settings.dart';
import 'package:hiddify/features/muse/settings/resources_page.dart';
import 'package:hiddify/features/muse/shell/muse_shell.dart';
import 'package:hiddify/features/muse/widget/muse_common.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/features/profile/overview/profiles_notifier.dart';
import 'package:hiddify/hiddifycore/generated/google/protobuf/timestamp.pb.dart';
import 'package:hiddify/hiddifycore/generated/v2/hcore/hcore.pb.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Info extends AppInfo {
  @override
  Future<AppInfoEntity> build() async => const AppInfoEntity(
    name: '穿云',
    version: '1.10.2',
    buildNumber: '195',
    release: Release.general,
    operatingSystem: 'android',
    operatingSystemVersion: '14',
    environment: Environment.prod,
  );
}

class _Exit extends MuseExitNotifier {
  _Exit() : super(() => 0) {
    state = const MuseExitResult(info: MuseExitInfo(ip: '45.76.112.9', country: 'JP'));
  }
}

class _Reach extends MuseReachNotifier {
  _Reach() : super(() => 0) {
    state = MuseReach.ok;
  }
}

class _History extends MuseSpeedHistory {
  @override
  List<int> build() => [for (var i = 0; i < 30; i++) 1000 * i];
}

class _Profiles extends ProfilesNotifier {
  _Profiles(this.count);

  final int count;

  @override
  Stream<List<ProfileEntity>> build() => Stream.value([
    for (var i = 0; i < count; i++)
      ProfileEntity.remote(
        id: 'p$i',
        active: i == 0,
        name: i == 0 ? '一个名字非常非常非常长的机场订阅（备用线路 · 每月 200 GB）' : '订阅 $i',
        url: 'https://sub.example.com/p$i',
        lastUpdate: DateTime(2026, 10),
      ),
  ]);
}

OutboundInfo _node(String tag, String type, int delay, {bool group = false, String pick = ''}) => OutboundInfo(
  tag: tag,
  tagDisplay: tag,
  type: type,
  isGroup: group,
  urlTestDelay: delay,
  urlTestTime: Timestamp.fromDateTime(DateTime.now()),
  groupSelectedTagDisplay: pick,
);

OutboundGroup _group({String selected = '🇬🇧 伦敦 01 · 一个很长很长的节点名字用来测试换行与省略'}) => OutboundGroup(
  tag: 'select',
  type: 'selector',
  selected: selected,
  selectable: true,
  items: [
    _node('自动选择', 'URLTest', 86, group: true, pick: '🇯🇵 东京 02'),
    _node('🇯🇵 东京 02', 'vless', 86),
    _node('🇭🇰 香港 01', 'hysteria2', 42),
    _node('🇸🇬 新加坡 03', 'trojan', 120),
    _node('🇺🇸 洛杉矶 01', 'vless', 386),
    _node('🇹🇼 台北 01', 'vmess', 652),
    _node('🇰🇷 首尔 01', 'anytls', 154),
    _node('🇩🇪 法兰克福 01', 'shadowsocks', 238),
    _node('🇬🇧 伦敦 01 · 一个很长很长的节点名字用来测试换行与省略', 'trojan', 65535),
    for (var i = 0; i < 30; i++) _node('🇺🇸 美国 ${i + 10}', 'vless', 300 + i),
  ],
);

MuseConn _conn(int i) => MuseConn(
  id: 'c$i',
  host: 'host$i.example.com',
  destination: '1.2.3.4:443',
  network: 'tcp',
  inbound: 'mixed',
  chains: const ['🇭🇰 香港 01'],
  rule: 'final',
  process: '',
  upload: i,
  download: i * 10,
  start: DateTime(2026),
);

class _Screen {
  const _Screen(this.name, this.size);

  final String name;
  final Size size;
  final bool mobile = true;
}


class _Opts {
  const _Opts({this.prefs = const {}, this.textScale = 1.0});

  final bool connected = true;
  final bool hasProfile = true;
  final OutboundGroup? group = null;
  final bool noGroup = false;
  final int profiles = 3;
  final Map<String, Object> prefs;
  final double textScale;
}

List<Override> _overrides(_Opts o, SharedPreferences sp, MuseRequestHistory history) {
  final group = o.noGroup ? null : (o.group ?? _group());
  return [
      sharedPreferencesProvider.overrideWith((ref) async => sp),
      appInfoProvider.overrideWith(_Info.new),
      museConnectionProvider.overrideWithValue(AsyncData(o.connected ? const Connected() : const Disconnected())),
      museConnectPreparingProvider.overrideWith((ref) => false),
      museRunningProvider.overrideWithValue(o.connected),
      serviceRunningProvider.overrideWithValue(false),
      museHasProfileProvider.overrideWithValue(o.hasProfile),
      museActiveProfileIdProvider.overrideWithValue(o.hasProfile ? 'p0' : null),
      museActiveProfileNameProvider.overrideWithValue(o.hasProfile ? '订阅 0' : null),
      museAppVersionProvider.overrideWithValue(null),
      museStatsProvider.overrideWithValue(SystemInfo(uplink: Int64(1000), downlink: Int64(2000))),
      museNodeGroupProvider.overrideWithValue(group == null ? const AsyncData(null) : AsyncData(group)),
      museConnectedSinceProvider.overrideWith((ref) async => null),
      museEngineVersionProvider.overrideWith((ref) async => null),
      profilesNotifierProvider.overrideWith(() => _Profiles(o.hasProfile ? o.profiles : 0)),
      museSubInfoProvider.overrideWithValue(null),
      museSpeedHistoryProvider.overrideWith(_History.new),
      museExitProvider.overrideWith((ref) => _Exit()),
      museReachProvider.overrideWith((ref) => _Reach()),
      museLocalApiProvider.overrideWithValue(null),
      museRunningCoreKindProvider.overrideWithValue(MuseCoreKind.standard),
      museConnectionsProvider.overrideWith((ref) => Stream.value(MuseConnState(connections: [for (var i = 0; i < 40; i++) _conn(i)]))),
      museRequestHistoryProvider.overrideWithValue(history),
      museLogsProvider.overrideWith((ref) => Stream.value([for (var i = 0; i < 60; i++) MuseLogLine('info', 'line $i', DateTime(2026))])),
      museDnsQueriesProvider.overrideWith((ref) => Stream.value(const MuseDnsState())),
      museHotkeysForceProvider.overrideWithValue(true),
      museOnDemandForceProvider.overrideWithValue(true),
  ];
}

Future<ProviderContainer> _pump(WidgetTester t, _Screen s, Brightness b, int tab, Widget page, [_Opts o = const _Opts()]) async {
  SharedPreferences.setMockInitialValues({'muse_node_sort': 'delay', ...o.prefs});
  final sp = await SharedPreferences.getInstance();
  final history = MuseRequestHistory();
  for (var i = 0; i < 40; i++) {
    history.add(_conn(1000 + i));
  }
  final c = ProviderContainer(overrides: _overrides(o, sp, history));
  _live = c;
  await t.runAsync(() => c.read(sharedPreferencesProvider.future));
  await t.runAsync(() => c.read(translationsProvider.future));
  await t.runAsync(() => c.read(appInfoProvider.future));
  const dpr = 2.0;
  t.view.physicalSize = s.size * dpr;
  t.view.devicePixelRatio = dpr;
  t.platformDispatcher.textScaleFactorTestValue = o.textScale;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  final theme = AppTheme(b == Brightness.dark ? AppThemeMode.dark : AppThemeMode.light, '');
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        theme: theme.lightTheme(null),
        darkTheme: theme.darkTheme(null),
        themeMode: b == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
        home: MuseShellFrame(isMobile: s.mobile, currentIndex: tab, onTap: (_) {}, child: page),
      ),
    ),
  );
  for (var i = 0; i < 4; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await t.pump(const Duration(milliseconds: 200));
  }
  return c;
}

ProviderContainer? _live;

/// No overflow and no other FlutterError since the last check (the whole message on failure).
void _clean(WidgetTester t) {
  final e = t.takeException();
  if (e != null) fail(e is FlutterError ? e.toStringDeep() : '$e');
}



/// 1.35.1：二级、三级页面清单（一级页 首页 / 节点 / 设置 之外的所有页面）
final pages = <(String, int, Widget, _Opts)>[
  ('外观', 2, const MuseAppearancePage(android: true, windows: false), const _Opts()),
  ('外观 Windows', 2, const MuseAppearancePage(android: false, windows: true), const _Opts()),
  ('自动连接', 2, const MuseAutoConnectPage(android: true, windows: false), const _Opts()),
  ('网络', 2, const MuseNetworkPage(windows: false), const _Opts()),
  ('网络 Windows', 2, const MuseNetworkPage(windows: true), const _Opts()),
  ('节点设置', 2, const MuseNodeSettingsPage(), const _Opts()),
  ('订阅设置', 2, const MuseSubSettingsPage(), const _Opts()),
  ('内核与资源', 2, const MuseResourcesPage(), const _Opts()),
  ('开发者选项', 2, const MuseDeveloperPage(), const _Opts(prefs: {'muse_dev_mode': true})),
  ('隐私', 2, const MusePrivacyPage(android: true), const _Opts()),
  ('统计', 2, const MuseStatsPage(), const _Opts()),
  ('主题预览', 2, const MuseThemePreviewPage(), const _Opts()),
  ('按 Wi‑Fi', 2, const MuseWifiRulesPage(), const _Opts()),
  ('快捷键', 2, const MuseHotkeysPage(), const _Opts()),
  ('诊断', 2, const MuseDiagnoseHubPage(), const _Opts()),
  ('关于', 2, const AboutPage(), const _Opts()),
  ('开源许可', 2, const OpenSourcePage(), const _Opts()),
  ('订阅管理', 2, const MuseConfigPage(), const _Opts()),
  ('规则', 2, const MuseRulesPage(), const _Opts()),
  ('规则 订阅覆写', 2, const MuseRulesPage(initialTab: MuseRulesTab.overrides), const _Opts()),
  ('分流规则', 2, const MuseRoutingPage(), const _Opts()),
  ('分流预设', 2, const MusePresetsPage(), const _Opts()),
  ('指定节点', 2, const MuseNodeRulesPage(), const _Opts()),
  ('远程规则集', 2, const MuseRemoteRuleSetsPage(), const _Opts()),
  ('规则测试', 2, const MuseRuleTesterPage(), const _Opts()),
  ('订阅覆写', 2, const MuseSubOverridePage(profileId: 'p0', profileName: '一个名字非常非常非常长的机场订阅（备用线路 · 每月 200 GB）'), const _Opts()),
  ('覆写 JSON', 2, const MuseOverrideJsonPage(profileId: 'p0', profileName: '一个名字非常非常非常长的机场订阅（备用线路 · 每月 200 GB）'), const _Opts()),
  ('分流与活动 /settings/traffic', 2, const MuseTrafficPage(), const _Opts()),
  ('分流与活动 规则段', 2, const MuseTrafficPage(seg: MuseTrafficSeg.rules), const _Opts()),
  for (final tab in MuseActivityTab.values) ('活动 ${tab.title}', 2, MuseActivityPage(initial: tab), const _Opts()),
  ('连接', 2, const MuseConnectionsPage(), const _Opts()),
  ('日志', 2, const MuseLogsPage(), const _Opts()),
  ('TLS 技巧', 2, const TlsTricksPage(), const _Opts()),
  ('规则编辑', 2, const RulePage(), const _Opts()),
];

final _cjk = RegExp(r'[\u3400-\u9fff\uff00-\uffef]');
final _word = RegExp(r'[A-Za-z0-9]');

/// 页面上每段字的字号（未乘系统字号）：中文 ≥ 14、拉丁 / 数字 ≥ 12（图标字体、表情不算）。
List<String> smallText(WidgetTester t) {
  final bad = <String>[];
  void walk(InlineSpan span, double? size, String? family) {
    final s = span.style?.fontSize ?? size;
    final f = span.style?.fontFamily ?? family;
    if (span is TextSpan) {
      final text = span.text ?? '';
      final icon = f != null && (f.contains('MaterialIcons') || f.contains('Emoji') || f.contains('CupertinoIcons'));
      if (text.trim().isNotEmpty && !icon && s != null) {
        if (_cjk.hasMatch(text) && s < MuseTextLevel.cjkMin) bad.add('$s 「$text」');
        if (!_cjk.hasMatch(text) && _word.hasMatch(text) && s < MuseTextLevel.tag.size) bad.add('$s 「$text」');
      }
      for (final c in span.children ?? const <InlineSpan>[]) {
        walk(c, s, f);
      }
    }
  }

  for (final e in find.byType(RichText).evaluate()) {
    final ro = e.renderObject;
    if (ro is RenderParagraph && ro.attached) walk(ro.text, null, null);
  }
  return bad;
}

/// 页标题在正文里又出现一次（去重：标题只出现在 AppBar）
List<String> repeatedTitle(WidgetTester t) {
  final out = <String>[];
  for (final bar in find.byType(AppBar).evaluate()) {
    final title = (bar.widget as AppBar).title;
    if (title is! Text || title.data == null) continue;
    final all = find.text(title.data!).evaluate().length;
    if (all > 1) out.add(title.data!);
  }
  return out;
}

Future<void> _done(WidgetTester t) async {
  await t.pumpWidget(const SizedBox.shrink());
  await t.pump(const Duration(minutes: 2));
  _live?.dispose();
  _live = null;
  await t.pump(const Duration(minutes: 2));
  _clean(t);
}

const _narrow = _Screen('窄', Size(320, 640));

void main() {
  for (final b in [Brightness.light, Brightness.dark]) {
    final mode = b == Brightness.light ? '浅色' : '深色';
    for (final p in pages) {
      testWidgets('320 宽 字号 1.3 $mode：${p.$1} 不溢出、字号不低于下限、标题不重复', (t) async {
        await _pump(t, _narrow, b, p.$2, p.$3, _Opts(prefs: p.$4.prefs, textScale: 1.3));
        _clean(t);
        expect(smallText(t), isEmpty, reason: p.$1);
        expect(repeatedTitle(t), isEmpty, reason: p.$1);
        await _done(t);
      });
    }
  }
}
