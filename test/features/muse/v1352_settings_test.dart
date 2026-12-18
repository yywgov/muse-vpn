// 穿云 1.35.2 第二批 #4：设置做减法（不删功能）——少用项收进「高级」，重复入口合并，常用项一屏内；
// 列出每项功能入口仍可达。
// Part of 穿云 (GPLv3).

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/logic/settings_index.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_theme.dart';
import 'package:hiddify/features/settings/overview/settings_page.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'shot_harness.dart';

/// 1.35.2 之前设置首页的每个功能入口（行标题 → key）。
const _before = <String, String>{
  '网络': 'settings_network',
  '自动化': 'settings_auto_connect',
  '内核与资源': 'settings_resources',
  '分流规则': 'settings_rules',
  '活动': 'settings_activity',
  '订阅列表': 'settings_subs_list',
  '订阅设置': 'settings_sub_settings',
  '节点设置': 'settings_node_settings',
  '订阅修改': 'settings_overrides',
  '外观': 'theme_mode',
  '隐私与通知': 'settings_privacy_home',
  '诊断': 'settings_diagnose',
  '关于穿云': 'settings_about',
  '开发者选项': 'settings_developer',
};

/// 常用项（一屏内）。
const _common = ['settings_search', 'settings_network', 'settings_auto_connect', 'settings_rules', 'settings_subs_list', 'settings_sub_settings', 'theme_mode', 'settings_privacy_home', 'settings_diagnose'];

Future<void> _pump(WidgetTester t, Widget page, {Size size = const Size(390, 844), bool dev = false}) async {
  final c = await museShotContainer(t, connected: false, prefs: {if (dev) 'muse_dev_mode': true});
  museShotView(t, size: size, dpr: 2);
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        theme: museShotTheme(MuseThemeStyle.light),
        home: MediaQuery(data: MediaQueryData(size: size), child: page),
      ),
    ),
  );
  await t.pump(const Duration(milliseconds: 600));
}

Future<void> _done(WidgetTester t) async {
  await t.pumpWidget(const SizedBox.shrink());
  await t.pump(const Duration(seconds: 1));
}

void main() {
  test('首页 9 行 + 高级；收进高级的 5 项一个不少；没有行出现在两处', () {
    final home = museSettingsHomeRows(android: true, developer: true);
    final adv = museSettingsAdvancedRows(developer: true);
    expect(home, hasLength(9));
    expect(home.last, '高级');
    expect(adv, ['内核与资源', '节点设置', '订阅修改', '活动', '开发者选项']);
    expect(home.toSet().intersection(adv.toSet()), isEmpty, reason: '重复入口合并：一项只在一处');
    expect(museSettingsAdvancedRows(developer: false), isNot(contains('开发者选项')));
  });

  testWidgets('每项功能入口仍可达（设置首页或 设置 › 高级）', (t) async {
    final found = <String>{};
    await _pump(t, const SettingsPage(), dev: true);
    for (final k in _before.values) {
      final f = find.byKey(ValueKey(k), skipOffstage: false);
      if (f.evaluate().isNotEmpty) found.add(k);
    }
    expect(find.byKey(const ValueKey('settings_advanced_home'), skipOffstage: false), findsOneWidget);
    await _done(t);
    await _pump(t, const MuseAdvancedSettingsPage(), dev: true);
    for (final k in _before.values) {
      if (find.byKey(ValueKey(k), skipOffstage: false).evaluate().isNotEmpty) found.add(k);
    }
    expect(t.takeException(), isNull);
    await _done(t);
    for (final e in _before.entries) {
      expect(found, contains(e.value), reason: '${e.key} 不可达');
    }
  });

  testWidgets('常用项一屏内（390×844，不用滚动）', (t) async {
    await _pump(t, const SettingsPage());
    for (final k in _common) {
      final f = find.byKey(ValueKey(k));
      expect(f, findsOneWidget, reason: k);
      expect(t.getRect(f).bottom, lessThanOrEqualTo(844), reason: '$k 要滚动才看得到');
    }
    expect(t.takeException(), isNull);
    await _done(t);
  });

  test('搜索：每个条目都能打开（设置首页的跳转处理了每一种页面），「高级」本身也搜得到', () {
    final src = File('lib/features/settings/overview/settings_page.dart').readAsStringSync();
    for (final p in MuseSettingPage.values) {
      expect(src, contains(RegExp('case (MuseSettingPage\\.\\w+ \\|\\| )*MuseSettingPage\\.${p.name}\\b')), reason: p.name);
    }
    expect(museSearchSettings('高级设置', android: true, windows: false).first.page, MuseSettingPage.advancedHome);
    // 收进高级的页面，搜索路径随新位置
    for (final p in [MuseSettingPage.resources, MuseSettingPage.activity, MuseSettingPage.nodes, MuseSettingPage.overrides, MuseSettingPage.developer]) {
      expect(p.path, startsWith('设置 › 高级 › '), reason: p.name);
    }
    expect(museSearchSettings('内核', android: true, windows: false).first.page, MuseSettingPage.resources);
  });
}
