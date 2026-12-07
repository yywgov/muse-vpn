// 穿云 1.22.0 Liquid Glass 方向 B 第 1 段：玻璃引擎——降级路径、令牌（含所有配色的对比度）、
// 底栏不遮内容、静止时不重绘、弹窗 / 弹层 / 菜单装上玻璃。
// Part of 穿云 (GPLv3).

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/features/muse/glass/muse_glass.dart';
import 'package:hiddify/features/muse/shell/muse_shell.dart';
import 'package:hiddify/features/muse/widget/grouped_list.dart';
import 'package:hiddify/features/muse/widget/muse_sheet.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_color.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_glass.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_theme.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

ThemeData _theme(Brightness b) => ThemeData(colorScheme: museSeededScheme(brightness: b));

Future<ProviderContainer> _container(WidgetTester t, [Map<String, Object> prefs = const {}]) async {
  SharedPreferences.setMockInitialValues(prefs);
  final sp = await SharedPreferences.getInstance();
  final c = ProviderContainer(overrides: [sharedPreferencesProvider.overrideWith((ref) => sp)]);
  addTearDown(c.dispose);
  await t.runAsync(() => c.read(sharedPreferencesProvider.future));
  return c;
}

/// 手机窗口里的外壳 + 一页长列表（最后一项 key = last）。
Future<void> _pumpDockPage(WidgetTester t, {Brightness b = Brightness.light, Map<String, Object> prefs = const {}}) async {
  final c = await _container(t, prefs);
  t.view.physicalSize = const Size(390, 760);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        theme: _theme(b),
        home: MuseShellFrame(
          isMobile: true,
          currentIndex: 0,
          onTap: (_) {},
          child: Builder(
            builder: (ctx) => ListView(
              key: const ValueKey('page_list'),
              padding: museScrollPadding(ctx, EdgeInsets.zero),
              children: [
                for (var i = 0; i < 40; i++)
                  SizedBox(height: 48, child: Text('第 $i 行', key: i == 39 ? const ValueKey('last') : null)),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  setUp(MuseGlassEngine.debugReset);
  tearDown(MuseGlassEngine.debugReset);

  group('降级路径', () {
    test('只有支持着色器 + 已加载 + 标准档 + 不省电 + 不在转场时才折射', () {
      MuseGlassMode m({bool s = true, bool r = true, MuseMotionLevel l = MuseMotionLevel.standard, bool p = false, bool tr = false}) =>
          museResolveGlassMode(shaderSupported: s, shaderReady: r, level: l, powerSave: p, transitioning: tr);
      expect(m(), MuseGlassMode.refract);
      expect(m(s: false), MuseGlassMode.frost, reason: '不支持 ImageFilter.shader 的后端（Skia）');
      expect(m(r: false), MuseGlassMode.frost, reason: '着色器没加载成');
      expect(m(l: MuseMotionLevel.reduced), MuseGlassMode.frost, reason: '动效「精简」');
      expect(m(l: MuseMotionLevel.off), MuseGlassMode.frost, reason: '动效「关闭」/ 系统移除动画');
      expect(m(p: true), MuseGlassMode.frost, reason: '系统省电');
      expect(m(tr: true), MuseGlassMode.frost, reason: '所在页面正在转场');
    });

    testWidgets('测试环境（Skia）不支持着色器滤镜：玻璃是静态毛玻璃，不加载着色器', (t) async {
      expect(MuseGlassEngine.shaderSupported, isFalse);
      await t.pumpWidget(MaterialApp(theme: _theme(Brightness.light), home: const Scaffold(body: GlassSurface(child: SizedBox.expand()))));
      expect(RenderMuseGlass.debugLastMode, MuseGlassMode.frost);
      expect(MuseGlassEngine.program.value, isNull);
      // 静态毛玻璃 = BackdropFilter（模糊）+ 着色底 + 高光边
      expect(t.layers.whereType<BackdropFilterLayer>(), isNotEmpty);
    });

    testWidgets('支持但没加载成、精简档、关闭档、省电、移除动画：都退回静态毛玻璃', (t) async {
      MuseGlassEngine.debugShaderSupported = true; // 不加载（测试里没有 Impeller）
      MuseGlassMode? seen;
      Widget probe({MuseMotionLevel level = MuseMotionLevel.standard, bool powerSave = false, bool disable = false}) => MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: disable),
          child: MuseMotionScope(
            level: level,
            child: MuseGlassScope(
              powerSave: powerSave,
              child: Builder(
                builder: (ctx) {
                  seen = museGlassModeOf(ctx);
                  return const SizedBox();
                },
              ),
            ),
          ),
        ),
      );
      await t.pumpWidget(probe());
      expect(seen, MuseGlassMode.frost, reason: '着色器未就绪');
      for (final w in [
        probe(level: MuseMotionLevel.reduced),
        probe(level: MuseMotionLevel.off),
        probe(powerSave: true),
        probe(disable: true),
      ]) {
        await t.pumpWidget(w);
        expect(seen, MuseGlassMode.frost);
      }
    });
  });

  group('令牌', () {
    test('深浅色两套；参数都是正数，色散 / 高光在 0..1', () {
      expect(MuseGlassTokens.of(Brightness.light), same(MuseGlassTokens.light));
      expect(MuseGlassTokens.of(Brightness.dark), same(MuseGlassTokens.dark));
      expect(MuseGlassTokens.light, isNot(MuseGlassTokens.dark));
      for (final t in [MuseGlassTokens.light, MuseGlassTokens.dark]) {
        expect(t.blurSigma, greaterThan(0));
        expect(t.refraction, greaterThan(0));
        expect(t.edgeWidth, greaterThan(t.refraction / 2));
        expect(t.dispersion, inInclusiveRange(0, 1));
        expect(t.highlight, inInclusiveRange(0, 1));
        expect(t.tintAlpha, inInclusiveRange(0, 1));
      }
    });

    test('所有配色 × 深浅色 × 纯黑 × 主题：玻璃上的字和图标在纯黑 / 纯白背景上都 ≥ 4.5:1', () {
      final schemes = <String, ColorScheme>{};
      for (final accent in MuseAccent.values) {
        for (final style in MuseColorStyle.values) {
          for (final b in Brightness.values) {
            for (final black in [false, true]) {
              if (black && b == Brightness.light) continue;
              schemes['${accent.title}/${style.title}/$b/$black'] = museSeededScheme(seed: accent.color, brightness: b, style: style, pureBlack: black);
            }
          }
        }
      }
      for (final s in MuseThemeStyle.values) {
        final own = museThemeOwnScheme(s);
        if (own != null) schemes[s.title] = own;
      }
      final bad = <String>[];
      for (final e in schemes.entries) {
        final s = e.value;
        final a = museGlassTintAlpha(s);
        expect(a, greaterThanOrEqualTo(MuseGlassTokens.of(s.brightness).tintAlpha));
        if (!museGlassReadable(museGlassTint(s), a, museGlassInk(s))) bad.add(e.key);
      }
      expect(bad, isEmpty, reason: bad.join('\n'));
      expect(schemes.length, greaterThan(200));
    });

    test('着色底不够时会自动加深（必要时加着色底）', () {
      final s = museSeededScheme(brightness: Brightness.light);
      const thin = MuseGlassTokens(
        blurSigma: 1,
        refraction: 1,
        edgeWidth: 1,
        dispersion: 0,
        highlight: 0,
        tintAlpha: 0.05,
        borderAlpha: 0,
        borderLowAlpha: 0,
        pressHighlight: 0,
        pressRadius: 1,
      );
      final a = museGlassTintAlpha(s, tokens: thin);
      expect(a, greaterThan(0.3));
      expect(museGlassReadable(museGlassTint(s), a, museGlassInk(s)), isTrue);
      expect(museGlassReadable(museGlassTint(s), 0.05, museGlassInk(s)), isFalse);
    });
  });

  group('底栏不遮内容', () {
    for (final style in ['floating', 'docked']) {
      testWidgets('$style：页面延伸到玻璃底栏下面，最后一项能滚到底栏上方完整露出', (t) async {
        await _pumpDockPage(t, prefs: {'muse_dock_style': style});
        final glass = find.byKey(const ValueKey('muse_dock_glass'));
        expect(glass, findsOneWidget);
        final list = find.byKey(const ValueKey('page_list'));
        // 页面延伸到底栏下面（内容从玻璃后面过去）
        expect(t.getRect(list).bottom, greaterThan(t.getRect(glass).top));
        await t.drag(list, const Offset(0, -5000));
        await t.pumpAndSettle();
        final last = t.getRect(find.byKey(const ValueKey('last')));
        expect(last.bottom, lessThanOrEqualTo(t.getRect(glass).top), reason: '最后一项被底栏挡住（1.6.1 滑不到底）');
      });
    }
  });

  group('静止时不重绘', () {
    testWidgets('静止 2 秒玻璃不重画；背后列表滚动也不让底栏重画', (t) async {
      await _pumpDockPage(t);
      final before = RenderMuseGlass.debugPaintCount;
      for (var i = 0; i < 20; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(RenderMuseGlass.debugPaintCount, before, reason: '静止时零重绘');
      expect(t.binding.hasScheduledFrame, isFalse, reason: '没有循环动画 / 计时器在要帧');
      await t.drag(find.byKey(const ValueKey('page_list')), const Offset(0, -300));
      await t.pumpAndSettle();
      expect(RenderMuseGlass.debugPaintCount, before, reason: '滚动只重新合成，不重画玻璃（RepaintBoundary 隔离）');
      expect(find.ancestor(of: find.byKey(const ValueKey('muse_dock_floating')), matching: find.byType(RepaintBoundary)), findsWidgets);
    });

    testWidgets('静态毛玻璃时按下不重画（事件高光只在折射时有）', (t) async {
      await _pumpDockPage(t);
      final before = RenderMuseGlass.debugPaintCount;
      final g = await t.startGesture(t.getCenter(find.byKey(const ValueKey('muse_dock_glass'))));
      await g.moveBy(const Offset(20, 0));
      await g.up();
      // 底栏按到的是「首页」本身，墨水效果在玻璃里面另一层；玻璃本身不重画
      await t.pumpAndSettle();
      expect(RenderMuseGlass.debugPaintCount, before);
    });
  });

  group('装到浮层上', () {
    testWidgets('对话框：弹窗面背后是玻璃，底色是按对比度算好的半透明着色底', (t) async {
      await t.pumpWidget(
        MaterialApp(
          theme: _theme(Brightness.dark),
          home: Builder(
            builder: (ctx) => TextButton(
              onPressed: () => showMuseDialog<void>(
                context: ctx,
                builder: (_) => const AlertDialog(title: Text('删除订阅'), content: Text('确定删除？')),
              ),
              child: const Text('打开'),
            ),
          ),
        ),
      );
      await t.tap(find.text('打开'));
      await t.pumpAndSettle();
      final host = t.renderObject<RenderMuseGlassBehind>(find.byType(MuseGlassDialogHost));
      expect(host.debugSurface, isNotNull);
      final dialogRect = t.getRect(find.byType(AlertDialog));
      expect(host.debugSurface!.width, closeTo(t.getSize(find.descendant(of: find.byType(AlertDialog), matching: find.byType(Material)).first).width, 1));
      expect(dialogRect.contains(t.getCenter(find.text('确定删除？'))), isTrue);
      final material = t.widget<Material>(find.descendant(of: find.byType(AlertDialog), matching: find.byType(Material)).first);
      final s = museSeededScheme(brightness: Brightness.dark);
      expect(material.color?.a, closeTo(museGlassTintAlpha(s), 0.01));
      expect(material.elevation, 0);
    });

    testWidgets('底部弹层与菜单：都是玻璃面', (t) async {
      await t.pumpWidget(
        MaterialApp(
          theme: _theme(Brightness.light),
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Column(
                children: [
                  TextButton(
                    onPressed: () => showMuseBottomSheet<void>(context: ctx, showDragHandle: true, builder: (_) => const SizedBox(height: 120, child: Text('弹层内容'))),
                    child: const Text('弹层'),
                  ),
                  MuseAnchorMenu(
                    items: const [MuseMenuItem(label: '复制链接'), MuseMenuItem(label: '删除', destructive: true)],
                    builder: (c, toggle) => TextButton(onPressed: toggle, child: const Text('菜单')),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('弹层'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('muse_glass_sheet')), findsOneWidget);
      expect(find.text('弹层内容'), findsOneWidget);
      await t.tapAt(const Offset(10, 10));
      await t.pumpAndSettle();
      await t.tap(find.text('菜单'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('muse_glass_menu')), findsOneWidget);
      expect(find.text('复制链接'), findsOneWidget);
    });

    testWidgets('标准列表页：内容滚到顶部栏下面时，顶部栏显出玻璃；回到顶上又透明', (t) async {
      await t.pumpWidget(
        MaterialApp(
          theme: _theme(Brightness.light),
          home: MuseScaffold(
            title: '外观',
            body: MuseGroupedBody(children: [for (var i = 0; i < 40; i++) SizedBox(height: 48, child: Text('设置 $i'))]),
          ),
        ),
      );
      await t.pumpAndSettle();
      double opacity() => t.widget<AnimatedOpacity>(find.byKey(const ValueKey('muse_glass_bar'))).opacity;
      expect(opacity(), 0);
      // 第一项不在顶部栏下面
      expect(t.getRect(find.text('设置 0')).top, greaterThanOrEqualTo(t.getRect(find.byType(AppBar)).bottom));
      await t.drag(find.text('设置 3'), const Offset(0, -200));
      await t.pumpAndSettle();
      expect(opacity(), 1);
      await t.drag(find.text('设置 8'), const Offset(0, 600));
      await t.pumpAndSettle();
      expect(opacity(), 0);
    });
  });
}
