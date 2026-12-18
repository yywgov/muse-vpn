// 穿云 1.6.0 C10 资源 / 备份增强 / 关于 / 开发者选项 (+ 主题预览, C7 顺延): the restore plan
// (恢复范围 × 恢复策略, subscriptions only added), the preview dialog and 覆盖 second
// confirmation, 资源 page (bundled rule-set files, remote sets, placeholders), 关于 (版本与构建号,
// 内核版本, GPL credits, version ×7 → 开发者选项), hidden 开发者选项 in 设置 and search,
// 清除缓存 only touching the app's own temp files.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/app_info/app_info_provider.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/model/app_info_entity.dart';
import 'package:hiddify/core/model/environment.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/features/about/widget/about_page.dart';
import 'package:hiddify/features/about/widget/open_source_page.dart';
import 'package:hiddify/features/muse/data/bundled_rule_sets.dart';
import 'package:hiddify/features/muse/data/muse_prefs.dart';
import 'package:hiddify/features/muse/home/home_data.dart';
import 'package:hiddify/features/muse/local_api/local_api_providers.dart';
import 'package:hiddify/features/muse/logic/resources.dart';
import 'package:hiddify/features/muse/logic/settings_index.dart';
import 'package:hiddify/features/muse/settings/more_settings.dart';
import 'package:hiddify/features/muse/settings/resources_page.dart';
import 'package:hiddify/features/muse/settings/theme_preview_page.dart';
import 'package:hiddify/features/muse/update/muse_updater.dart';
import 'package:hiddify/features/settings/overview/settings_page.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 1.10.0: counts 检查更新 calls from the 关于 version line; never touches the network.
class _CountingUpdater extends MuseUpdater {
  static int checks = 0;
  @override
  Future<MuseRelease?> check() async {
    checks++;
    return null;
  }
}

class _Info extends AppInfo {
  @override
  Future<AppInfoEntity> build() async => const AppInfoEntity(
    name: '穿云',
    version: '1.6.0',
    buildNumber: '160',
    release: Release.general,
    operatingSystem: 'android',
    operatingSystemVersion: '14',
    environment: Environment.prod,
  );
}

Future<ProviderContainer> _pump(
  WidgetTester tester,
  Widget page, {
  Map<String, Object> prefs = const {},
  Size size = const Size(412, 915),
  double textScale = 1,
  String? engine,
  List<Override> extra = const [],
}) async {
  SharedPreferences.setMockInitialValues(prefs);
  final sp = await SharedPreferences.getInstance();
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWith((ref) async => sp),
      museRunningProvider.overrideWithValue(false),
      appInfoProvider.overrideWith(_Info.new),
      museEngineVersionProvider.overrideWith((ref) async => engine),
      ...extra,
    ],
  );
  addTearDown(container.dispose);
  await tester.runAsync(() => container.read(sharedPreferencesProvider.future));
  await tester.runAsync(() => container.read(translationsProvider.future));
  await tester.runAsync(() => container.read(appInfoProvider.future));
  tester.view.physicalSize = size * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(size: size, textScaler: TextScaler.linear(textScale)),
          child: page,
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 300));
  return container;
}

void main() {


  group('C10 资源', () {
    test('rule-set names, kinds and the bundled core release', () {
      expect(museRuleSetTitle('geosite-cn'), '国内网站');
      expect(museRuleSetTitle('geoip-cn'), '国内 IP');
      expect(museRuleSetTitle('geosite-openai'), 'openai');
      expect(museRuleSetKind('geoip-malware'), 'IP');
      expect(museRuleSetKind('geosite-cn'), '域名');
      final props = File('dependencies.properties').readAsStringSync();
      expect(RegExp(r'muse\.core\.version=(\S+)').firstMatch(props)?.group(1), museCoreRelease, reason: 'keep resources.dart in step with dependencies.properties');
    });

    test('engine version parsing and the 内核版本 label', () {
      expect(museEngineVersion('engine 1.12.3'), '1.12.3');
      expect(museEngineVersion('1.11.0-beta.2 something'), '1.11.0-beta.2');
      expect(museEngineVersion('none'), isNull);
      expect(museEngineVersion(null), isNull);
      expect(museCoreVersionLabel(), museCoreRelease);
      expect(museCoreVersionLabel(engine: '1.12.3'), '$museCoreRelease · 引擎 1.12.3');
      expect(museRemoteRuleSetSource('https://r.example/lists/ads.srs'), 'r.example · ads.srs');
      expect(museRemoteRuleSetSource('https://r.example'), 'r.example');
    });

    test('reads the files on this device; missing ones marked', () {
      final dir = Directory.systemTemp.createTempSync('c10-rs');
      addTearDown(() => dir.deleteSync(recursive: true));
      Directory('${dir.path}/rule-sets').createSync();
      File('${dir.path}/rule-sets/geosite-cn.srs').writeAsBytesSync(List.filled(2048, 1));
      final files = museReadRuleSetFiles(dir.path, ['geosite-cn', 'geoip-cn']);
      expect(files.first.present, isTrue);
      expect(files.first.size, 2048);
      expect(files.first.modified, isNotNull);
      expect(files.last.present, isFalse);
      expect(museRuleSetTotal(files), 2048);
      expect(museReadRuleSetFiles('/nonexistent-c10', ['geosite-cn']).single.present, isFalse);
    });

    testWidgets('page: built-in list, remote sets, 管理 opens 远程规则集 (1.9.0 #8: 内核与资源, no placeholders)', (tester) async {
      final dir = Directory.systemTemp.createTempSync('c10-page');
      addTearDown(() => dir.deleteSync(recursive: true));
      Directory('${dir.path}/rule-sets').createSync();
      File('${dir.path}/rule-sets/geosite-cn.srs').writeAsBytesSync(List.filled(4096, 1));
      await _pump(
        tester,
        MuseResourcesPage(baseDir: dir.path),
        prefs: {'muse_remote_rule_sets': '[{"url":"https://r.example/lists/ads.srs","outbound":"block"}]'},
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      expect(find.text('内核与资源'), findsOneWidget);
      expect(find.textContaining('1 / ${museBundledRuleSets.length} 个'), findsOneWidget);
      expect(find.byKey(const ValueKey('res_builtin_geosite-cn')), findsOneWidget);
      expect(find.textContaining('本机缺少'), findsWidgets);
      await tester.scrollUntilVisible(find.byKey(const ValueKey('res_remote_0')), 300);
      expect(find.text('ads.srs'), findsOneWidget);
      expect(find.textContaining('r.example · ads.srs'), findsOneWidget);
      expect(find.byKey(const ValueKey('res_script_placeholder')), findsNothing);
      expect(find.text('数据库与脚本 · 双内核版本提供'), findsNothing);
      // 1.20.3：只读，管理只在 设置 › 分流规则 › 远程规则集
      expect(find.byKey(const ValueKey('res_remote_manage')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('page at 320 px and 2× text does not overflow', (tester) async {
      await _pump(tester, MuseResourcesPage(baseDir: Directory.systemTemp.path), size: const Size(320, 640), textScale: 2);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });

  group('C10 关于', () {
    testWidgets('1.10.0 only icon, name and one version line; 开源许可 link (1.20.3: was 开源许可与致谢)', (tester) async {
      await _pump(tester, const AboutPage(), engine: '1.12.3');
      await tester.pump();
      expect(find.text('1.6.0（160）'), findsOneWidget); // 1.20.3: no 「 · 内核 muse.xx」
      expect(find.byKey(const ValueKey('about_open_source')), findsOneWidget);
      expect(find.text('界面设计参考 FlClash'), findsNothing);
      expect(find.byType(ListTile), findsNothing);
      expect(tester.takeException(), isNull);
    });

    // 1.20.3: 开源许可与致谢 → 开源许可; the 致谢 group is gone, the upstream stays named and linked
    // (Hiddify licence, additional term 3): the note on top + 「上游项目 Hiddify」 in 许可与源代码
    testWidgets('开源许可: license, source and the upstream link; no 致谢 (1.20.3)', (tester) async {
      await _pump(tester, const OpenSourcePage());
      await tester.pump();
      expect(find.text('开源许可'), findsOneWidget);
      expect(find.byKey(const ValueKey('open_source_code')), findsOneWidget);
      expect(find.byKey(const ValueKey('open_source_license')), findsOneWidget);
      expect(find.byKey(const ValueKey('open_source_upstream')), findsOneWidget);
      expect(find.text('上游项目 Hiddify'), findsOneWidget);
      expect(find.textContaining('穿云基于开源项目 Hiddify'), findsOneWidget);
      expect(find.textContaining('感谢'), findsNothing);
      for (final gone in ['about_credit_ui', 'about_credit_base', 'about_credit_font', 'about_credit_font_cjk', 'about_credit_map']) {
        expect(find.byKey(ValueKey(gone)), findsNothing, reason: gone);
      }
      expect(find.text('致谢'), findsNothing);
      expect(File('lib/features/about/widget/open_source_page.dart').readAsStringSync(), contains("open('https://github.com/hiddify/hiddify-app')"));
      expect(tester.takeException(), isNull);
    });

    testWidgets('320 px and 2× text: nothing overflows', (tester) async {
      await _pump(tester, const AboutPage(), engine: '1.12.3-beta.1', size: const Size(320, 640), textScale: 2);
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    // 1.20.3: the version line no longer names the core (it is on 设置 › 内核与资源 › 内核版本)
    testWidgets('disconnected: the version line has no core release (1.20.3)', (tester) async {
      await _pump(tester, const AboutPage());
      await tester.pump();
      expect(find.textContaining('内核 ${museCoreShort(museCoreRelease)}'), findsNothing);
      expect(find.text('1.6.0（160）'), findsOneWidget);
    });

    testWidgets('tapping the icon 7 times turns 开发者选项 on (1.10.0: the version line checks for updates)', (tester) async {
      final c = await _pump(tester, const AboutPage());
      for (var i = 0; i < 6; i++) {
        await tester.tap(find.byKey(const ValueKey('about_icon')));
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(c.read(MusePrefs.devMode), isFalse);
      await tester.tap(find.byKey(const ValueKey('about_icon')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(c.read(MusePrefs.devMode), isTrue);
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('1.10.1: 「点击检测更新」 is shown and checks for updates; the version line below is not tappable', (tester) async {
      _CountingUpdater.checks = 0;
      await _pump(tester, const AboutPage(), extra: [museUpdaterProvider.overrideWith(_CountingUpdater.new)]);
      expect(find.text('点击检测更新'), findsOneWidget);
      expect(find.text('检查更新'), findsNothing);
      expect(find.text('更新内容'), findsNothing);
      final version = find.text('1.6.0（160）'); // 1.20.3: no 「 · 内核 muse.xx」
      expect(version, findsOneWidget);
      // the version sits right below the update line, as small text
      expect(tester.getTopLeft(version).dy, greaterThan(tester.getTopLeft(find.text('点击检测更新')).dy));
      expect(
        tester.widget<Text>(version).style!.fontSize!,
        lessThan(tester.widget<Text>(find.text('点击检测更新')).style!.fontSize!),
      );
      await tester.tap(version);
      await tester.pump(const Duration(milliseconds: 100));
      expect(_CountingUpdater.checks, 0, reason: 'the version line does not check');
      await tester.tap(find.text('点击检测更新'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(_CountingUpdater.checks, 1);
      expect(find.byKey(const ValueKey('about_icon')), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
    });

    test('1.10.1: the update line says 点击检测更新 when idle, progress while busy', () {
      expect(museAboutCheckUpdateLabel, '点击检测更新');
      expect(museAboutUpdateStatus(const MuseUpdateIdle()), isNull);
      expect(museAboutUpdateStatus(const MuseUpdateChecking()), '正在检查更新…');
      expect(museAboutUpdateStatus(const MuseUpdateDownloading(0.42)), '正在下载 42%');
    });

    test('1.10.1: 设置搜索「检查更新」 still opens 关于', () {
      final hits = museSearchSettings('检查更新', android: true, windows: false);
      expect(hits.first.page, MuseSettingPage.about);
    });

    test('tap counter: 7 in a row, a pause starts over', () {
      final t = MuseDevTaps();
      final t0 = DateTime(2026, 10, 27, 12);
      for (var i = 1; i < museDevTapsNeeded; i++) {
        expect(t.tap(t0.add(Duration(milliseconds: 300 * i))), museDevTapsNeeded - i);
      }
      expect(t.tap(t0.add(const Duration(seconds: 5))), museDevTapsNeeded - 1, reason: 'a pause over 2 s starts over');
      final u = MuseDevTaps();
      var left = -1;
      for (var i = 0; i < museDevTapsNeeded; i++) {
        left = u.tap(t0.add(Duration(milliseconds: 200 * i)));
      }
      expect(left, 0);
      expect(u.tap(t0.add(const Duration(seconds: 2))), museDevTapsNeeded - 1, reason: 'counts again from scratch');
    });

    test('the upstream project is named only on 关于 › 开源许可 (1.20.3: was 开源许可与致谢)', () {
      for (final p in [
        'lib/features/muse/logic/resources.dart',
        'lib/features/muse/settings/resources_page.dart',
        'lib/features/muse/settings/theme_preview_page.dart',
      ]) {
        final s = File(p).readAsLinesSync().where((l) => !l.startsWith('import ')).join('\n').toLowerCase();
        for (final w in ['flclash', 'clash', 'hiddify', 'sing-box']) {
          expect(s.contains(w), isFalse, reason: '$p: $w');
        }
      }
      // 1.20.3: the 致谢 group is gone; the upstream stays as 「上游项目 Hiddify」
      final credits = File('lib/features/about/widget/open_source_page.dart').readAsStringSync();
      expect(credits, isNot(contains('FlClash')));
      expect(credits, contains("'上游项目 Hiddify'"));
    });
  });

  group('C10 开发者选项', () {
    // 1.22.0 F2：开发者选项在 设置 › 关于 组里；内核与资源在 设置 › 连接与网络 组里
    testWidgets('设置: hidden by default, shown after it was turned on', (tester) async {
      // 1.25.0：设置首页直接分组，关于与开发者选项在「帮助与关于」，内核与资源在「连接」
      // 1.35.2 第二批 #4：内核与资源、开发者选项收进 设置 › 高级
      await _pump(tester, const SettingsPage());
      await tester.scrollUntilVisible(find.byKey(const ValueKey('settings_about')), 300);
      expect(find.byKey(const ValueKey('settings_about')), findsOneWidget);
      expect(find.byKey(const ValueKey('settings_advanced_home')), findsOneWidget);
      expect(find.byKey(const ValueKey('settings_developer')), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await _pump(tester, const MuseAdvancedSettingsPage());
      expect(find.byKey(const ValueKey('settings_resources')), findsOneWidget);
      expect(find.byKey(const ValueKey('settings_developer')), findsNothing);
      await tester.pumpWidget(const SizedBox());

      await _pump(tester, const MuseAdvancedSettingsPage(), prefs: {'muse_dev_mode': true});
      await tester.scrollUntilVisible(find.byKey(const ValueKey('settings_developer')), 300);
      expect(find.byKey(const ValueKey('settings_developer')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    test('search: developer entries only once it is on; new entries found', () {
      expect(museSearchSettings('调试日志', android: true, windows: false), isEmpty);
      expect(museSearchSettings('测速并发', android: true, windows: false), isEmpty);
      expect(museSearchSettings('调试日志', android: true, windows: false, developer: true).single.page, MuseSettingPage.developer);
      expect(museSearchSettings('清除缓存', android: false, windows: true, developer: true), isNotEmpty);
      expect(museSearchSettings('资源', android: true, windows: false).first.page, MuseSettingPage.resources);
      expect(museSearchSettings('geosite', android: true, windows: false).first.page, MuseSettingPage.resources);
      expect(museSearchSettings('主题预览', android: true, windows: false), isEmpty, reason: '1.9.0 #9: a debug-build 测试页');
      expect(museSearchSettings('主题预览', android: true, windows: false, developer: true).single.page, MuseSettingPage.themePreview);
      expect(museSearchSettings('内核版本', android: true, windows: true).first.page, MuseSettingPage.resources, reason: '1.9.0 #8: 内核与资源');
    });

    testWidgets('page: 调试日志, 清除缓存, 消息样式, 崩溃记录测试, 重置引导, 隐藏', (tester) async {
      final c = await _pump(
        tester,
        const MuseDeveloperPage(),
        prefs: {'muse_dev_mode': true, 'keep_alive_guide_shown': true, 'muse_changelog_seen': '1.6.0'},
      );
      for (final k in ['node_test_workers', 'dev_debug_log', 'dev_clear_cache', 'dev_toast_test', 'dev_crash_test']) {
        await tester.scrollUntilVisible(find.byKey(ValueKey(k)), 200);
        expect(find.byKey(ValueKey(k)), findsOneWidget, reason: k);
      }
      await tester.scrollUntilVisible(find.byKey(const ValueKey('dev_debug_log')), -200);
      await tester.tap(find.descendant(of: find.byKey(const ValueKey('dev_debug_log')), matching: find.byType(Switch)));
      await tester.pump();
      expect(c.read(MusePrefs.devMode), isTrue);
      expect((await SharedPreferences.getInstance()).getString('log-level'), 'debug');
      await tester.scrollUntilVisible(find.byKey(const ValueKey('dev_reset_guides')), 200);
      await tester.tap(find.byKey(const ValueKey('dev_reset_guides')));
      await tester.pump();
      final sp = await SharedPreferences.getInstance();
      expect(sp.getBool('keep_alive_guide_shown'), isFalse);
      expect(sp.getString('muse_changelog_seen'), '');
      await tester.scrollUntilVisible(find.byKey(const ValueKey('dev_turn_off')), 200);
      await tester.tap(find.byKey(const ValueKey('dev_turn_off')));
      await tester.pump();
      expect(c.read(MusePrefs.devMode), isFalse);
      expect(tester.takeException(), isNull);
    });

    test('清除缓存 only removes what the app put there (Windows %TEMP% is shared)', () async {
      final dir = Directory.systemTemp.createTempSync('c10-tmp');
      addTearDown(() => dir.deleteSync(recursive: true));
      File('${dir.path}/chuanyun-diagnostics-1.txt').writeAsBytesSync(List.filled(100, 1));
      Directory('${dir.path}/chuanyun-update').createSync();
      File('${dir.path}/chuanyun-update/setup.exe').writeAsBytesSync(List.filled(50, 1));
      Directory('${dir.path}/updates').createSync();
      File('${dir.path}/updates/a.apk').writeAsBytesSync(List.filled(30, 1));
      File('${dir.path}/someone-else.tmp').writeAsBytesSync(List.filled(10, 1));
      expect(await museClearTempFiles(dir: dir, android: false), 150);
      expect(File('${dir.path}/someone-else.tmp').existsSync(), isTrue);
      expect(Directory('${dir.path}/updates').existsSync(), isTrue, reason: 'not ours on Windows');
      expect(await museClearTempFiles(dir: dir, android: true), 30);
      expect(File('${dir.path}/someone-else.tmp').existsSync(), isTrue);
      expect(museIsOwnTempEntry('updates', android: false), isFalse);
      expect(await museClearTempFiles(dir: Directory('/nonexistent-c10')), 0);
    });

  });

  group('C10 主题预览', () {
    for (final b in [Brightness.light, Brightness.dark]) {
      testWidgets('renders every sample (${b.name}), 320 px 2× without overflow', (tester) async {
        await _pump(
          tester,
          Theme(data: ThemeData(brightness: b), child: const MuseThemePreviewPage()),
          size: const Size(320, 640),
          textScale: 2,
        );
        expect(find.byKey(const ValueKey('preview_home_card')), findsOneWidget);
        expect(find.byKey(const ValueKey('preview_nodes')), findsOneWidget);
        await tester.scrollUntilVisible(find.byKey(const ValueKey('preview_dialog')), 300);
        expect(find.text('弹窗标题'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
    testWidgets('1.9.0 #9: 主题预览 left 外观 for 开发者选项 (debug builds)', (tester) async {
      await _pump(tester, const MuseAppearancePage());
      expect(find.byKey(const ValueKey('appearance_preview'), skipOffstage: false), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await _pump(tester, const MuseDeveloperPage() /* tests run as a debug build */, prefs: {'muse_dev_mode': true});
      await tester.scrollUntilVisible(find.byKey(const ValueKey('dev_theme_preview')), 300);
      await tester.tap(find.byKey(const ValueKey('dev_theme_preview')));
      await tester.pumpAndSettle();
      expect(find.text('主题预览'), findsWidgets);
      expect(find.byKey(const ValueKey('preview_home_card')), findsOneWidget);
    });
  });
}
