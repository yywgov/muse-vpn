// 穿云 1.39.0：外观 › 主题风格（经典 / 飞行仪表台）——切换与持久化、与配色（浅 / 深）独立、
// 默认（没存过、升级上来）是经典且经典的配色与界面不变、飞行仪表台的令牌与状态色。
// Part of 穿云 (GPLv3).

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/core/theme/app_theme.dart';
import 'package:hiddify/core/theme/app_theme_mode.dart';
import 'package:hiddify/features/muse/data/muse_prefs.dart';
import 'package:hiddify/features/muse/home/muse_home_page.dart';
import 'package:hiddify/features/muse/logic/settings_index.dart';
import 'package:hiddify/features/muse/settings/more_settings.dart';
import 'package:hiddify/features/muse/settings/ui_theme_picker.dart';
import 'package:hiddify/features/muse/widget/grouped_list.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_color.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_theme.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_flight.dart';
import 'package:hiddify/features/settings/overview/settings_page.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'type_harness.dart';

Future<ProviderContainer> _container(Map<String, Object> values) async {
  SharedPreferences.setMockInitialValues(values);
  final sp = await SharedPreferences.getInstance();
  final c = ProviderContainer(overrides: [sharedPreferencesProvider.overrideWith((ref) async => sp)]);
  await c.read(sharedPreferencesProvider.future);
  return c;
}

void main() {
  group('主题风格：读写与持久化', () {
    test('没存过、空值、不认识的值都读作经典；flight 读作飞行仪表台', () {
      expect(MuseUiTheme.fromKey(null), MuseUiTheme.classic);
      expect(MuseUiTheme.fromKey(''), MuseUiTheme.classic);
      expect(MuseUiTheme.fromKey('paper'), MuseUiTheme.classic);
      expect(MuseUiTheme.fromKey('classic'), MuseUiTheme.classic);
      expect(MuseUiTheme.fromKey('flight'), MuseUiTheme.flight);
      expect(MuseUiTheme.values.map((e) => e.title), ['经典', '飞行仪表台']);
      expect(museUiThemeKey, 'muse_ui_theme');
      expect(museUiThemeDefault, 'classic');
    });

    test('升级上来（旧版本的设置里没有这个键）默认是经典', () async {
      final c = await _container({'theme_mode': 'dark', 'muse_theme_style': 'black', 'muse_home_look': 'deck'});
      expect(c.read(museUiThemeProvider), MuseUiTheme.classic);
      c.dispose();
    });

    test('切到飞行仪表台后写进存储，重开（新容器读同一份存储）仍是飞行仪表台；切回经典同样保留', () async {
      final c = await _container({});
      await c.read(MusePrefs.uiTheme.notifier).update(MuseUiTheme.flight.key);
      expect(c.read(museUiThemeProvider), MuseUiTheme.flight);
      final sp = await SharedPreferences.getInstance();
      expect(sp.getString('muse_ui_theme'), 'flight');
      c.dispose();
      final again = ProviderContainer(overrides: [sharedPreferencesProvider.overrideWith((ref) async => sp)]);
      await again.read(sharedPreferencesProvider.future);
      expect(again.read(museUiThemeProvider), MuseUiTheme.flight);
      await again.read(MusePrefs.uiTheme.notifier).update(MuseUiTheme.classic.key);
      expect(sp.getString('muse_ui_theme'), 'classic');
      again.dispose();
    });

    test('主题风格与配色互不影响：改主题风格不动深浅色的两个键，改深浅色也不动主题风格', () async {
      final c = await _container({'theme_mode': 'black', 'muse_theme_style': 'black'});
      await c.read(MusePrefs.uiTheme.notifier).update('flight');
      final sp = await SharedPreferences.getInstance();
      expect(sp.getString('theme_mode'), 'black');
      expect(sp.getString('muse_theme_style'), 'black');
      await c.read(MusePrefs.themeStyle.notifier).update('light');
      expect(c.read(museUiThemeProvider), MuseUiTheme.flight);
      c.dispose();
    });
  });

  group('主题：经典不变，飞行仪表台浅 / 深两版', () {
    for (final dark in [false, true]) {
      final b = dark ? Brightness.dark : Brightness.light;
      test('经典${dark ? '深' : '浅'}色：配色与 1.38 相同（种子配色），主题上没有飞行仪表台令牌', () {
        final t = AppTheme(dark ? AppThemeMode.black : AppThemeMode.light, '', style: dark ? MuseThemeStyle.black : MuseThemeStyle.light);
        expect(t.ui, MuseUiTheme.classic);
        final s = t.scheme(b);
        expect(s, museSeededScheme(seed: MusePalette.seed, brightness: b, style: MuseColorStyle.fromKey(MusePalette.colorStyle), pureBlack: dark));
        final data = dark ? t.darkTheme(null) : t.lightTheme(null);
        expect(data.extension<MuseFlight>(), isNull);
      });

      test('飞行仪表台${dark ? '深' : '浅'}色：自带配色（页面 = 舞台底，卡片 = 阅读面，强调 = 墨色），主题上挂着同深浅的令牌', () {
        final t = AppTheme(AppThemeMode.light, '', ui: MuseUiTheme.flight);
        final s = t.scheme(b);
        final f = MuseFlight.forBrightness(b);
        expect(s.brightness, b);
        expect(s.surface, f.stageBottom);
        expect(MuseSurface.card.color(s), f.sheet);
        expect(s.primary, f.ink);
        expect(s.onSurface, f.ink);
        expect(s.outlineVariant, f.sheetHair);
        expect(s.error, MuseFlight.alert);
        final data = dark ? t.darkTheme(null) : t.lightTheme(null);
        expect(data.extension<MuseFlight>(), f);
        expect(data.extension<MuseFlight>()!.dark, dark);
      });
    }

    test('深色阅读面是 #2A2A2E 面板；状态色：可用绿 / 偏慢黄 / 超时红，紫色只给选中的标签', () {
      expect(MuseFlight.darkTokens.sheet, const Color(0xFF2A2A2E));
      expect(MuseFlight.light.sheet, const Color(0xFFFFFFFF));
      expect(MuseFlight.stateOf(0), MuseFlight.ok);
      expect(MuseFlight.stateOf(1), MuseFlight.caution);
      expect(MuseFlight.stateOf(2), MuseFlight.alert);
      expect(MuseFlight.stateOf(3), isNull);
      expect(MuseFlight.onStateOf(MuseFlight.caution), MuseFlight.onCaution);
      expect(MuseFlight.selected, const Color(0xFF8E7CF8));
      // 舞台只用线性渐变
      expect(MuseFlight.light.stage, isA<LinearGradient>());
    });

    test('同一份字体：飞行仪表台不新增字体（沿用内置 OFL 的 Inter / 思源黑体），pubspec 只有原来的字体家族', () {
      final pub = File('pubspec.yaml').readAsStringSync();
      final families = RegExp(r'^\s+- family: (\S+)', multiLine: true).allMatches(pub).map((m) => m.group(1)).toList();
      expect(families, ['Emoji', 'MuseSans', 'MuseHei', 'MuseHeiTC']);
    });
  });

  group('界面', () {
    testWidgets('延迟颜色：经典用原来的灯色，飞行仪表台用它自己的状态色', (t) async {
      late Color classic, flight;
      await t.pumpWidget(MaterialApp(key: const ValueKey('a'), theme: AppTheme(AppThemeMode.light, '').lightTheme(null), home: Builder(builder: (c) => Text('${classic = MuseColors.delay(c, 80)}'))));
      await t.pumpWidget(MaterialApp(key: const ValueKey('b'), theme: AppTheme(AppThemeMode.light, '', ui: MuseUiTheme.flight).lightTheme(null), home: Builder(builder: (c) => Text('${flight = MuseColors.delay(c, 80)}'))));
      expect(classic, MusePalette.green);
      expect(flight, MuseFlight.ok);
    });

    testWidgets('外观页有「主题风格」两张预览；点「飞行仪表台」写进设置，选中跟着换', (t) async {
      await museTypePump(t, const MuseTypeEnv(hant: false, dark: false, scale: 1, desktop: false), 2, const MuseAppearancePage());
      // 主题风格在主题色之后（经典主题下外观页上半部分不变）
      await t.scrollUntilVisible(find.byKey(const ValueKey('ui_theme_flight')), 200, scrollable: find.byType(Scrollable).first);
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const ValueKey('appearance_ui_theme')), findsOneWidget);
      expect(find.text('主题风格'), findsOneWidget);
      expect(find.byKey(const ValueKey('ui_theme_classic')), findsOneWidget);
      expect(find.byKey(const ValueKey('ui_theme_flight')), findsOneWidget);
      final c = ProviderScope.containerOf(t.element(find.byType(MuseAppearancePage)));
      expect(c.read(museUiThemeProvider), MuseUiTheme.classic);
      await t.tap(find.byKey(const ValueKey('ui_theme_flight')));
      await t.pump(const Duration(milliseconds: 500));
      expect(c.read(museUiThemeProvider), MuseUiTheme.flight);
      expect((await SharedPreferences.getInstance()).getString('muse_ui_theme'), 'flight');
      final card = t.widget<Semantics>(find.ancestor(of: find.byKey(const ValueKey('ui_theme_flight')), matching: find.byType(Semantics)).first);
      expect(card.properties.selected, isTrue);
      await museTypeDone(t);
    });

    testWidgets('设置首页「外观」一行的状态（副标题）：经典照旧写配色与首页风格，飞行仪表台写主题名', (t) async {
      await museTypePump(t, const MuseTypeEnv(hant: false, dark: false, scale: 1, desktop: false), 2, const SettingsPage());
      await t.scrollUntilVisible(find.byKey(const ValueKey('theme_mode')), 200, scrollable: find.byType(Scrollable).first);
      expect(t.widget<MuseTile>(find.byKey(const ValueKey('theme_mode'))).subtitle, '配色：浅色 · 首页：细线');
      await museTypeDone(t);
      await museTypePump(t, const MuseTypeEnv(hant: false, dark: false, scale: 1, desktop: false), 2, const SettingsPage(), ui: MuseUiTheme.flight);
      await t.scrollUntilVisible(find.byKey(const ValueKey('theme_mode')), 200, scrollable: find.byType(Scrollable).first);
      expect(t.widget<MuseTile>(find.byKey(const ValueKey('theme_mode'))).subtitle, '主题：飞行仪表台 · 配色：浅色');
      await museTypeDone(t);
    });

    testWidgets('默认（经典）首页不变：没有仪表台首页；飞行仪表台首页换成仪表台', (t) async {
      const env = MuseTypeEnv(hant: false, dark: false, scale: 1, desktop: false);
      await museTypePump(t, env, 0, const MuseHomePage());
      expect(find.byKey(const ValueKey('flight_home')), findsNothing);
      expect(find.byKey(const ValueKey('home_connect_switch')), findsOneWidget);
      await museTypeDone(t);
      await museTypePump(t, env, 0, const MuseHomePage(), ui: MuseUiTheme.flight);
      expect(find.byKey(const ValueKey('flight_home')), findsOneWidget);
      expect(find.byKey(const ValueKey('home_connect_switch')), findsNothing);
      await museTypeDone(t);
    });

    test('设置搜索能搜到「主题风格」「飞行仪表台」', () {
      expect(museSearchSettings('飞行仪表台', android: true, windows: false).map((e) => e.title), contains('主题风格'));
      expect(museSearchSettings('主题风格', android: true, windows: false).map((e) => e.title), contains('主题风格'));
    });
  });
}
