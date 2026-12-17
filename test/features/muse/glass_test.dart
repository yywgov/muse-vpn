// 穿云 1.22.0 Liquid Glass 方向 B 第 1 段：玻璃引擎——降级路径、令牌（含所有配色的对比度）、
// 底栏不遮内容、静止时不重绘、弹窗 / 弹层 / 菜单装上玻璃。
// 第 2 段：栏的淡着色底 + 墨底（全部配色）、选中透镜（弹簧、精简 / 关闭档、静止不重绘）、开关 / 滑块拇指、
// 锚定玻璃菜单（从按钮长出来、键盘、读屏、返回键）。
// Part of 穿云 (GPLv3).

import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/widget/muse_haptics.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/core/theme/app_theme.dart';
import 'package:hiddify/core/theme/app_theme_mode.dart';
import 'package:hiddify/features/muse/glass/muse_glass.dart';
import 'package:hiddify/features/muse/glass/muse_liquid.dart';
import 'package:hiddify/features/muse/home/muse_home_page.dart';
import 'package:hiddify/features/muse/shell/muse_shell.dart';
import 'package:hiddify/features/muse/widget/grouped_list.dart';
import 'package:hiddify/features/muse/widget/muse_sheet.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_board.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_color.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_glass.dart';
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
              children: [for (var i = 0; i < 40; i++) SizedBox(height: 48, child: Text('第 $i 行', key: i == 39 ? const ValueKey('last') : null))],
            ),
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

/// 全部配色：10 色 × 风格 × 深浅色 × 纯黑，加主题自带配色（200+ 套）。
Map<String, ColorScheme> _allSchemes() {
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
  // 1.35.0：暖纸删去，没有自带色板的配色了
  return schemes;
}

/// 手机外壳，点底栏真的换栏（[level] = 动效档）。
Future<void> _pumpSwitchingDock(WidgetTester t, {MuseMotionLevel level = MuseMotionLevel.standard, String style = 'floating'}) async {
  final c = await _container(t, {'muse_dock_style': style});
  t.view.physicalSize = const Size(390, 760);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  var index = 0;
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        theme: _theme(Brightness.light),
        home: MuseMotionScope(
          level: level,
          child: StatefulBuilder(
            builder: (ctx, set) => MuseShellFrame(isMobile: true, currentIndex: index, onTap: (i) => set(() => index = i), child: const SizedBox.expand()),
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

Rect _lensRect(WidgetTester t, String key) {
  final f = find.byKey(ValueKey(key));
  return t.renderObject<RenderMuseLens>(f).lensRect!.shift(t.getTopLeft(f));
}

Rect _slotRect(WidgetTester t, int i) => t.getRect(find.byKey(const ValueKey('muse_dock_indicator')).at(i));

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
      await t.pumpWidget(
        MaterialApp(
          theme: _theme(Brightness.light),
          home: const Scaffold(body: GlassSurface(child: SizedBox.expand())),
        ),
      );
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
      for (final w in [probe(level: MuseMotionLevel.reduced), probe(level: MuseMotionLevel.off), probe(powerSave: true), probe(disable: true)]) {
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
      final schemes = _allSchemes();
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
      expect(material.color?.a, closeTo(museGlassFloatAlpha(s, MuseGlassFloat.alert), 0.01));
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
                    onPressed: () => showMuseBottomSheet<void>(
                      context: ctx,
                      showDragHandle: true,
                      builder: (_) => const SizedBox(height: 120, child: Text('弹层内容')),
                    ),
                    child: const Text('弹层'),
                  ),
                  MuseAnchorMenu(
                    items: const [
                      MuseMenuItem(label: '复制链接'),
                      MuseMenuItem(label: '删除', destructive: true),
                    ],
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
  group('第 2 段：栏按区域自适应着色', () {
    test('栏（底栏 / 侧栏 / 顶部栏）着色底降到 30% / 36%，远低于浮层；字和图标的墨底保住 4.5:1（全部配色，含侧栏透镜底）', () {
      final schemes = _allSchemes();
      expect(schemes.length, greaterThan(200));
      final bad = <String>[];
      for (final e in schemes.entries) {
        final s = e.value;
        final bar = museGlassBarTintAlpha(s);
        expect(bar, lessThan(museGlassTintAlpha(s)), reason: '${e.key}：栏应比浮层透，折射才看得见');
        expect(bar, lessThanOrEqualTo(0.36));
        final h = museGlassHaloAlpha(s);
        if (!museGlassHaloReadable(s, h)) bad.add(e.key);
        // 没有墨底时，淡着色底本身不够（证明墨底确实在起作用，而不是着色底在撑）
        expect(museGlassHaloReadable(s, 0), isFalse, reason: e.key);
        // 墨底是一圈同色影子
        final shadows = museGlassHaloShadows(s);
        expect(shadows, hasLength(MuseGlassShape.haloSteps));
        expect(shadows.every((x) => x.color == museGlassHalo(s) && x.blurRadius == 0 && (x.offset.distance - MuseGlassShape.haloRadius).abs() < 1e-9), isTrue);
      }
      expect(bad, isEmpty, reason: bad.join('\n'));
    });

    testWidgets('底栏、顶部栏用栏着色底；1.31.0 浮条底近乎实色，字和图标不再带墨底', (t) async {
      await _pumpDockPage(t);
      final s = museSeededScheme(brightness: Brightness.light);
      final glass = t.widget<GlassSurface>(find.byKey(const ValueKey('muse_dock_glass')));
      expect(glass.region, MuseGlassRegion.bar);
      // 1.31.0：浮条底 = 卡片色 94%，未选中格的字和图标不加墨底
      final bar = t.widget<Material>(find.byKey(const ValueKey('muse_dock_floating')));
      expect(bar.color!.a, closeTo(MuseDock.barOpacity, 0.01));
      expect(t.widget<Text>(find.text('节点')).style?.shadows, isNull);
      expect(t.widget<Icon>(find.byIcon(Icons.language_outlined)).shadows, isNull);
      expect(t.widget<Text>(find.text('首页')).style?.shadows, isNull);
      expect(t.widget<Icon>(find.byIcon(Icons.home_outlined)).shadows, isNull);
      // 1.31.0：选中块 = 主题色 10% 淡底（叠在卡片色上，不透明）+ 主题色细边
      // 1.34.0 Inlet：浮条是主题色深玻璃，选中块是页面色（不透明）的缺口，从浮条上沿接进来
      // 1.35.0 拟物导航栏：浮条是凸起的卡片面（实色），选中块是凹槽（实色底 + 内阴影），不再接凹角
      final lens = t.renderObject<RenderMuseLens>(find.byKey(const ValueKey('muse_dock_lens')));
      expect(lens.fill, MuseNavBar.cell(s));
      expect(lens.fill.a, 1.0);
      expect(bar.color, MuseNavBar.bar(s).withValues(alpha: MuseDock.barOpacity));
      expect(bar.color, MuseSurface.card.color(s));
      await t.pumpWidget(
        MaterialApp(
          theme: _theme(Brightness.light),
          home: MuseScaffold(
            title: '外观',
            body: MuseGroupedBody(children: [for (var i = 0; i < 40; i++) SizedBox(height: 48, child: Text('设置 $i'))]),
          ),
        ),
      );
      await t.drag(find.text('设置 3'), const Offset(0, -200));
      await t.pumpAndSettle();
      expect(
        t.widget<GlassSurface>(find.descendant(of: find.byKey(const ValueKey('muse_glass_bar')), matching: find.byType(GlassSurface))).region,
        MuseGlassRegion.bar,
      );
      expect(t.widget<AppBar>(find.byType(AppBar)).titleTextStyle?.shadows, hasLength(MuseGlassShape.haloSteps));
    });
  });

  group('第 2 段：选中透镜', () {
    test('1.23.0 N2：弹簧阻尼比 0.80：过冲约 1.5%，1 秒内收住', () {
      final sp = MuseGlassLens.spring;
      final zeta = sp.damping / (2 * math.sqrt(sp.stiffness * sp.mass));
      expect(zeta, closeTo(0.80, 0.005));
      final sim = SpringSimulation(sp, 0, 1, 0);
      var peak = 0.0;
      for (var i = 0; i < 600; i++) {
        peak = math.max(peak, sim.x(i / 600));
      }
      expect(peak, greaterThan(1.005), reason: '仍略欠阻尼');
      expect(peak, lessThan(1.03), reason: '过冲不超过 3%');
      expect(museLensSettle(), lessThan(const Duration(seconds: 1)));
      expect(museLensSettle(), greaterThan(const Duration(milliseconds: 300)));
    });

    for (final style in ['floating', 'docked']) {
      testWidgets('$style：换栏时透镜按弹簧滑过去，经过的图标被放大；收住后落在新栏上、不再要帧', (t) async {
        await _pumpSwitchingDock(t, style: style);
        expect(_lensRect(t, 'muse_dock_lens'), _slotRect(t, 0));
        final ticks = MuseGlassLensGroupState.debugTicks;
        await t.tap(find.text('设置'));
        await t.pump();
        final scales = <double>[];
        var maxLeft = 0.0;
        for (var i = 0; i < 12; i++) {
          await t.pump(const Duration(milliseconds: 16));
          final r = _lensRect(t, 'muse_dock_lens');
          maxLeft = math.max(maxLeft, r.left);
          for (var k = 0; k < 3; k++) {
            scales.add(t.renderObject<RenderMuseLensSlot>(find.byKey(const ValueKey('muse_dock_indicator')).at(k)).debugScale);
          }
        }
        // 中途在第 0 和第 2 栏之间（1.35.0 底栏三项），且有图标被放大
        expect(scales.any((x) => x > 1.02), isTrue);
        expect(scales.every((x) => x <= 1 + MuseGlassLens.magnify + 1e-9), isTrue);
        expect(MuseGlassLensGroupState.debugTicks, greaterThan(ticks));
        // 过冲：透镜一度越过「设置」
        for (var i = 0; i < 20; i++) {
          await t.pump(const Duration(milliseconds: 16));
          maxLeft = math.max(maxLeft, _lensRect(t, 'muse_dock_lens').left);
        }
        // 1.23.0 N2：ζ 0.80 几乎不过冲（最多约 3%）
        expect(maxLeft, lessThan(_slotRect(t, 2).left + 0.03 * (_slotRect(t, 2).left - _slotRect(t, 0).left) + 1));
        await t.pumpAndSettle();
        final end = _lensRect(t, 'muse_dock_lens');
        expect(end.left, closeTo(_slotRect(t, 2).left, 0.5));
        expect(end.width, closeTo(_slotRect(t, 2).width, 0.5));
        for (var k = 0; k < 3; k++) {
          expect(t.renderObject<RenderMuseLensSlot>(find.byKey(const ValueKey('muse_dock_indicator')).at(k)).debugScale, 1);
        }
        expect(t.binding.hasScheduledFrame, isFalse);
      });
    }

    for (final level in [MuseMotionLevel.reduced, MuseMotionLevel.off]) {
      testWidgets('${level.name}：透镜直接跳到位，不跑弹簧', (t) async {
        await _pumpSwitchingDock(t, level: level);
        final ticks = MuseGlassLensGroupState.debugTicks;
        await t.tap(find.text('节点'));
        await t.pump();
        expect(_lensRect(t, 'muse_dock_lens'), rectMoreOrLessEquals(_slotRect(t, 1), epsilon: 1e-6), reason: '下一帧就在新栏上');
        await t.pumpAndSettle();
        expect(_lensRect(t, 'muse_dock_lens'), rectMoreOrLessEquals(_slotRect(t, 1), epsilon: 1e-6));
        expect(MuseGlassLensGroupState.debugTicks, ticks, reason: '没有弹簧帧');
        expect(t.binding.hasScheduledFrame, isFalse);
      });
    }

    testWidgets('静止时零重绘：透镜两层、栏玻璃都不重画，也不要帧', (t) async {
      await _pumpSwitchingDock(t);
      await t.tap(find.text('节点'));
      await t.pumpAndSettle();
      final lens = RenderMuseLens.debugPaintCount;
      final glass = RenderMuseGlass.debugPaintCount;
      final ticks = MuseGlassLensGroupState.debugTicks;
      for (var i = 0; i < 20; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(RenderMuseLens.debugPaintCount, lens);
      expect(RenderMuseGlass.debugPaintCount, glass);
      expect(MuseGlassLensGroupState.debugTicks, ticks);
      expect(t.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('1.23.0 N6：底栏切到另一栏咔哒一下，点当前栏不振', (t) async {
      museHapticLog.clear();
      await _pumpSwitchingDock(t);
      await t.tap(find.text('首页'));
      await t.pumpAndSettle();
      expect(museHapticLog, isEmpty);
      await t.tap(find.text('设置'));
      await t.pumpAndSettle();
      expect(museHapticLog, [MuseHaptic.selection]);
    });

    testWidgets('换栏：弹簧的每一帧只重画透镜和格子，不重画栏玻璃本身', (t) async {
      await _pumpSwitchingDock(t);
      await t.tap(find.text('设置'));
      // 换栏这一下（选中字重变化引起的一次重排）之后，弹簧跑的每一帧都不碰栏玻璃
      await t.pump();
      final glass = RenderMuseGlass.debugPaintCount;
      final lens = RenderMuseLens.debugPaintCount;
      await t.pumpAndSettle();
      // 1.23.0 N2：ζ 0.80 收得更快（pumpAndSettle 每步 100ms，约 4 帧）
      expect(RenderMuseLens.debugPaintCount, greaterThan(lens + 2));
      expect(RenderMuseGlass.debugPaintCount, glass);
    });
  });

  group('第 2 段：开关 / 滑块 / 连接按钮', () {
    testWidgets('开关按住时拇指变透明玻璃，松开回原色', (t) async {
      final theme = AppTheme(AppThemeMode.light, '').lightTheme(null);
      var v = false;
      await t.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: Center(
              child: StatefulBuilder(
                builder: (ctx, set) => Switch(value: v, onChanged: (x) => set(() => v = x)),
              ),
            ),
          ),
        ),
      );
      final thumb = theme.switchTheme.thumbColor!;
      expect(thumb.resolve({WidgetState.pressed}), museGlassThumb(false));
      expect(thumb.resolve({WidgetState.pressed, WidgetState.selected}), museGlassThumb(false));
      expect(thumb.resolve({WidgetState.pressed, WidgetState.disabled}), isNot(museGlassThumb(false)));
      expect(thumb.resolve({}), isNot(museGlassThumb(false)));
      expect(museGlassThumb(false).a, lessThan(1));
      final g = await t.startGesture(t.getCenter(find.byType(Switch)));
      await t.pumpAndSettle();
      await g.up();
      await t.pumpAndSettle();
      expect(t.binding.hasScheduledFrame, isFalse);
    });

    for (final level in MuseMotionLevel.values) {
      testWidgets('连接按钮按下的水滴形变（${level.name}）：与圆 ↔ 圆角方形形变叠加，松开按弹簧回原样（1.23.0 N20）、不再要帧', (t) async {
        await t.pumpWidget(
          MaterialApp(
            theme: _theme(Brightness.light),
            home: MuseMotionScope(
              level: level,
              child: Scaffold(
                body: Center(
                  child: MuseStartButton(on: false, onTap: () {}, semanticLabel: '连接'),
                ),
              ),
            ),
          ),
        );
        Matrix4 m() =>
            t.widget<Transform>(find.descendant(of: find.byKey(const ValueKey('home_connect_drop')), matching: find.byType(Transform)).first).transform;
        expect(m(), Matrix4.identity());
        final g = await t.startGesture(t.getCenter(find.byType(MuseStartButton)));
        await t.pump();
        for (var i = 0; i < 25; i++) {
          await t.pump(const Duration(milliseconds: 16));
        }
        final pressed = m();
        if (level == MuseMotionLevel.standard) {
          expect(pressed.entry(0, 0), closeTo(1 + MuseGlassLens.dropStretch, 1e-6), reason: '横向略宽');
          expect(pressed.entry(1, 1), closeTo(1 - MuseGlassLens.dropStretch, 1e-6), reason: '纵向略矮');
        } else {
          expect(pressed, Matrix4.identity(), reason: '精简 / 关闭档没有水滴形变');
        }
        await g.up();
        await t.pump();
        var minX = 2.0;
        for (var i = 0; i < 40; i++) {
          await t.pump(const Duration(milliseconds: 16));
          minX = math.min(minX, m().entry(0, 0));
        }
        if (level == MuseMotionLevel.standard) {
          // 松开回弹一次（ζ 0.6）：一度比原样略窄
          expect(minX, lessThan(1 - 0.02 * MuseGlassLens.dropStretch));
          expect(minX, greaterThan(1 - 0.3 * MuseGlassLens.dropStretch));
        }
        expect(m().entry(0, 0), closeTo(1, 1e-6));
        expect(m().entry(1, 1), closeTo(1, 1e-6));
        await t.pumpAndSettle();
        expect(t.binding.hasScheduledFrame, isFalse);
      });
    }

    test('滑块拇指按住鼓到 1.45 倍、变透明玻璃', () {
      const shape = MuseGlassSliderThumb(dark: false);
      expect(shape.radiusAt(0), 10);
      expect(shape.radiusAt(1), closeTo(10 * MuseGlassLens.thumbSwell, 1e-9));
      expect(shape.getPreferredSize(true, false).width, closeTo(2 * 10 * MuseGlassLens.thumbSwell, 1e-9));
      expect(AppTheme(AppThemeMode.dark, '').darkTheme(null).sliderTheme.thumbShape, isA<MuseGlassSliderThumb>());
    });
  });

  group('第 2 段：锚定玻璃菜单', () {
    Future<List<String>> pumpMenu(WidgetTester t, {MuseMotionLevel level = MuseMotionLevel.standard}) async {
      final picked = <String>[];
      await t.pumpWidget(
        MaterialApp(
          theme: _theme(Brightness.light),
          home: MuseMotionScope(
            level: level,
            child: Scaffold(
              appBar: AppBar(
                actions: [
                  MusePopupMenuButton<String>(
                    key: const ValueKey('more'),
                    tooltip: '更多',
                    icon: const Icon(Icons.more_horiz_outlined),
                    initialValue: 'b',
                    onSelected: picked.add,
                    itemBuilder: (_) => const [
                      PopupMenuItem(key: ValueKey('item_a'), value: 'a', child: Text('导入规则')),
                      PopupMenuItem(key: ValueKey('item_b'), value: 'b', child: Text('粘贴规则')),
                      PopupMenuDivider(),
                      CheckedPopupMenuItem(key: ValueKey('item_c'), value: 'c', checked: true, child: Text('导出规则')),
                      PopupMenuItem(key: ValueKey('item_d'), value: 'd', enabled: false, child: Text('不可用')),
                    ],
                  ),
                ],
              ),
              body: const Text('页面'),
            ),
          ),
        ),
      );
      return picked;
    }

    testWidgets('从按钮那里长出来（一次性、收住后不要帧），是玻璃面；选中后先收回再回调', (t) async {
      final picked = await pumpMenu(t);
      await t.tap(find.byKey(const ValueKey('more')));
      await t.pump();
      expect(find.byKey(const ValueKey('muse_glass_menu')), findsOneWidget);
      final grow = t.state<MuseMenuGrowState>(find.byType(MuseMenuGrow));
      expect(grow.progress, lessThan(1));
      await t.pump(const Duration(milliseconds: 100));
      expect(grow.progress, inExclusiveRange(0, 1));
      await t.pumpAndSettle();
      expect(grow.progress, 1);
      expect(t.binding.hasScheduledFrame, isFalse);
      // 缩放原点 = 按钮中心（夹在菜单范围内）：按钮在右上角，原点在菜单的右上部
      final origin = t.renderObject<RenderMuseGrow>(find.byType(MuseMenuGrow)).debugOrigin!;
      final menu = t.getRect(find.byType(MuseMenuGrow));
      expect(origin.dx, greaterThan(menu.width / 2));
      expect(origin.dy, lessThan(menu.height / 2));
      // initialValue / CheckedPopupMenuItem 打勾
      expect(find.descendant(of: find.byKey(const ValueKey('item_b')), matching: find.byIcon(Icons.check_outlined)), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('item_c')), matching: find.byIcon(Icons.check_outlined)), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('item_a')), matching: find.byIcon(Icons.check_outlined)), findsNothing);
      await t.tap(find.text('导入规则'));
      await t.pump();
      expect(picked, isEmpty, reason: '先收回');
      await t.pumpAndSettle();
      expect(picked, ['a']);
      expect(find.byKey(const ValueKey('muse_glass_menu')), findsNothing);
      // 不可用的项点了没反应
      await t.tap(find.byKey(const ValueKey('more')));
      await t.pumpAndSettle();
      await t.tap(find.text('不可用'), warnIfMissed: false);
      await t.pumpAndSettle();
      expect(picked, ['a']);
    });

    testWidgets('键盘：方向键移动、回车选中、Esc 关闭', (t) async {
      final picked = await pumpMenu(t);
      await t.tap(find.byKey(const ValueKey('more')));
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('muse_glass_menu')), findsNothing);
      await t.tap(find.byKey(const ValueKey('more')));
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.pump();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      // 焦点从第一项起，下、下 → 第三项（分隔线跳过）
      expect(picked, ['c']);
    });

    testWidgets('读屏：每项是可点、可聚焦的菜单项，带文字；不可用的项标为不可用', (t) async {
      final handle = t.ensureSemantics();
      await pumpMenu(t);
      await t.tap(find.byKey(const ValueKey('more')));
      await t.pumpAndSettle();
      expect(
        t.getSemantics(find.byKey(const ValueKey('item_a'))),
        containsSemantics(label: '导入规则', hasTapAction: true, isEnabled: true, hasEnabledState: true, isFocusable: true),
      );
      expect(
        t.getSemantics(find.byKey(const ValueKey('item_d'))),
        containsSemantics(label: '不可用', hasTapAction: false, hasEnabledState: true, isEnabled: false),
      );
      handle.dispose();
    });

    testWidgets('返回键：菜单开着时先关菜单，不退出页面', (t) async {
      final nav = GlobalKey<NavigatorState>();
      await t.pumpWidget(
        MaterialApp(
          navigatorKey: nav,
          theme: _theme(Brightness.light),
          home: const Scaffold(body: Text('首页')),
        ),
      );
      nav.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            appBar: AppBar(
              actions: [
                MusePopupMenuButton<String>(
                  key: const ValueKey('more'),
                  itemBuilder: (_) => const [PopupMenuItem(value: 'a', child: Text('导入规则'))],
                ),
              ],
            ),
            body: const Text('子页'),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('more')));
      await t.pumpAndSettle();
      expect(find.text('导入规则'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('导入规则'), findsNothing);
      expect(find.text('子页'), findsOneWidget, reason: '只关了菜单');
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('子页'), findsNothing);
      expect(find.text('首页'), findsOneWidget);
    });

    for (final level in [MuseMotionLevel.reduced, MuseMotionLevel.off]) {
      testWidgets('${level.name}：菜单${level == MuseMotionLevel.off ? '直接出现' : '只淡入，不缩放'}', (t) async {
        await pumpMenu(t, level: level);
        await t.tap(find.byKey(const ValueKey('more')));
        await t.pump();
        final grow = t.state<MuseMenuGrowState>(find.byType(MuseMenuGrow));
        if (level == MuseMotionLevel.off) expect(grow.progress, 1);
        await t.pumpAndSettle();
        expect(grow.progress, 1);
        expect(t.binding.hasScheduledFrame, isFalse);
      });
    }

    testWidgets('右键菜单（取代 showMenu）：在点击处打开玻璃菜单', (t) async {
      var deleted = 0;
      await t.pumpWidget(
        MaterialApp(
          theme: _theme(Brightness.light),
          home: Scaffold(
            body: MuseContextMenu<void>(
              itemBuilder: (_) => [PopupMenuItem(onTap: () => deleted++, child: const Text('删除'))],
              child: const SizedBox(width: 300, height: 60, child: Text('规则')),
            ),
          ),
        ),
      );
      await t.tap(find.text('规则'), buttons: kSecondaryButton);
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('muse_glass_menu')), findsOneWidget);
      await t.tap(find.text('删除'));
      await t.pumpAndSettle();
      expect(deleted, 1);
      expect(find.byKey(const ValueKey('muse_glass_menu')), findsNothing);
    });

    test('lib 里不再有 PopupMenuButton / showMenu（全部换成锚定玻璃菜单）', () {
      final hits = <String>[];
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
        final lines = f.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          final l = lines[i].trimLeft();
          if (l.startsWith('//')) continue;
          if (RegExp(r'(?<![A-Za-z])PopupMenuButton<|(?<![A-Za-z])PopupMenuButton\(|(?<![A-Za-z])showMenu(<|\()').hasMatch(l)) hits.add('${f.path}:${i + 1}');
        }
      }
      expect(hits, isEmpty, reason: hits.join('\n'));
    });
  });
}
