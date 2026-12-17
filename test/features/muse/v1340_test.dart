// 穿云 1.34.0 UI 重构（A 玻璃液态 × D 车站翻牌）：翻牌字、出发板 + 换乘、Inlet 液态选中块、Glass Tabs 透镜滑块。
// Part of 穿云 (GPLv3).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/preferences/general_preferences.dart';
import 'package:hiddify/features/connection/model/connection_status.dart';
import 'package:hiddify/features/muse/glass/muse_liquid.dart';
import 'package:hiddify/features/muse/home/home_data.dart';
import 'package:hiddify/features/muse/home/muse_home_page.dart';
import 'package:hiddify/features/muse/shell/muse_shell.dart';
import 'package:hiddify/features/muse/widget/muse_segmented.dart';
import 'package:hiddify/features/muse/widget/muse_split_flap.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_board.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_color.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_theme.dart';
import 'package:hiddify/hiddifycore/generated/google/protobuf/timestamp.pb.dart';
import 'package:hiddify/hiddifycore/generated/v2/hcore/hcore.pb.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'shot_harness.dart';

const _colors = MuseFlapColors(tile: Color(0xFFEEEEEE), ink: Color(0xFF111111), split: Color(0xFFFFFFFF), hinge: Color(0xFF999999));

Widget _flapApp(String text, {bool animate = true, bool reduce = false, int minCells = 0, bool cells = true}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: reduce),
    child: Scaffold(
      body: Center(
        child: SizedBox(
          width: 300,
          child: MuseSplitFlap(key: const ValueKey('flap'), text: text, colors: _colors, animate: animate, minCells: minCells, cells: cells),
        ),
      ),
    ),
  ),
);

MuseSplitFlapState _flap(WidgetTester t) => t.state<MuseSplitFlapState>(find.byKey(const ValueKey('flap')));

OutboundInfo _n(String tag, String type, int delay) =>
    OutboundInfo(tag: tag, tagDisplay: tag, type: type, urlTestDelay: delay, urlTestTime: Timestamp.fromDateTime(DateTime.now().add(const Duration(minutes: 5))));

OutboundGroup _group() => OutboundGroup(
  tag: 'select',
  type: 'selector',
  selected: '🇺🇸 洛杉矶 DediRock-HY2',
  selectable: true,
  items: [
    _n('🇺🇸 洛杉矶 DediRock-HY2', 'hysteria2', 173),
    _n('🇯🇵 东京 02', 'vless', 86),
    _n('🇭🇰 香港 01', 'vless', 42),
    _n('🇸🇬 新加坡 03', 'trojan', 61),
    _n('🇩🇪 法兰克福 01', 'shadowsocks', 238),
    _n('🇬🇧 伦敦 09', 'vless', 0),
  ],
);

Future<ProviderContainer> _home(WidgetTester t, {bool connected = false, MuseThemeStyle style = MuseThemeStyle.light, Size size = museShotSize}) async {
  final c = await museShotContainer(t, connected: connected, group: _group(), since: DateTime.now().subtract(const Duration(minutes: 3)));
  t.view.physicalSize = size * 2;
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);
  final theme = museShotTheme(style);
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        theme: theme,
        darkTheme: theme,
        themeMode: style == MuseThemeStyle.black ? ThemeMode.dark : ThemeMode.light,
        home: StatefulBuilder(
          builder: (context, set) => MuseShellFrame(isMobile: size.width < 600, currentIndex: 0, onTap: (_) {}, child: const MuseHomePage()),
        ),
      ),
    ),
  );
  await t.pump(const Duration(milliseconds: 100));
  await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  await t.pump(const Duration(seconds: 1));
  return c;
}

Future<void> _done(WidgetTester t) async {
  await t.pumpWidget(const SizedBox.shrink());
  await t.pump(const Duration(seconds: 1));
}

void main() {
  group('翻牌字 MuseSplitFlap', () {
    test('错峰：每片晚 45 ms、一片 300 ms，整组不超过 600 ms；片的进度单调', () {
      expect(museFlapTotal(1), MuseBoard.flap);
      expect(museFlapTotal(3), MuseBoard.flap + MuseBoard.stagger * 2);
      for (final n in [1, 3, 8, 30]) {
        expect(museFlapTotal(n), lessThanOrEqualTo(MuseBoard.flapMax));
      }
      expect(museFlapProgress(0, 0, 3), 0);
      expect(museFlapProgress(1, 2, 3), 1);
      // 第 0 片先动、第 2 片后动
      expect(museFlapProgress(0.3, 0, 3), greaterThan(museFlapProgress(0.3, 2, 3)));
      var last = -1.0;
      for (var i = 0; i <= 20; i++) {
        final p = museFlapProgress(i / 20, 1, 3);
        expect(p, greaterThanOrEqualTo(last));
        last = p;
      }
    });

    testWidgets('首次出现不翻；值变了翻一次、收住后不要帧；同值不翻', (t) async {
      final before = MuseSplitFlap.debugFlips;
      await t.pumpWidget(_flapApp('173'));
      await t.pumpAndSettle();
      expect(MuseSplitFlap.debugFlips, before);
      expect(_flap(t).flipping, isFalse);
      expect(t.binding.hasScheduledFrame, isFalse);
      await t.pumpWidget(_flapApp('86', minCells: 3));
      expect(MuseSplitFlap.debugFlips, before + 1);
      await t.pump(const Duration(milliseconds: 100));
      expect(_flap(t).flipping, isTrue, reason: '中途还在翻');
      await t.pumpAndSettle();
      expect(_flap(t).flipping, isFalse);
      expect(_flap(t).shown, ['8', '6', '']);
      expect(t.binding.hasScheduledFrame, isFalse);
      await t.pumpWidget(_flapApp('86', minCells: 3));
      expect(MuseSplitFlap.debugFlips, before + 1);
    });

    testWidgets('变短（洛杉矶 → 东京）：多的片翻成空白留在原位，宽度不跳', (t) async {
      await t.pumpWidget(_flapApp('洛杉矶'));
      final w = t.getSize(find.byKey(const ValueKey('flap'))).width;
      await t.pumpWidget(_flapApp('东京'));
      await t.pumpAndSettle();
      expect(_flap(t).shown, ['东', '京', '']);
      expect(t.getSize(find.byKey(const ValueKey('flap'))).width, w);
    });

    testWidgets('时长（animate: false）与系统「移除动画」：直接换字，不翻、不要帧', (t) async {
      final before = MuseSplitFlap.debugFlips;
      await t.pumpWidget(_flapApp('00:00:01', animate: false));
      await t.pumpWidget(_flapApp('00:00:02', animate: false));
      expect(_flap(t).flipping, isFalse);
      expect(_flap(t).shown.last, '2');
      await t.pumpWidget(_flapApp('洛杉矶', reduce: true));
      await t.pumpWidget(_flapApp('东京', reduce: true));
      expect(_flap(t).flipping, isFalse);
      expect(MuseSplitFlap.debugFlips, before);
      expect(t.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('整条翻牌：长名字不溢出；读屏念文字本身', (t) async {
      final handle = t.ensureSemantics();
      await t.pumpWidget(_flapApp('一个非常非常非常非常非常非常长的节点名字 HY2 备用线路', cells: false));
      expect(t.takeException(), isNull);
      expect(t.getSize(find.byKey(const ValueKey('flap'))).width, 300);
      expect(find.bySemanticsLabel('一个非常非常非常非常非常非常长的节点名字 HY2 备用线路'), findsOneWidget);
      handle.dispose();
    });

    test('两套配色：翻牌字对翻牌片 ≥ 4.5:1', () {
      for (final style in [MuseThemeStyle.light, MuseThemeStyle.black]) {
        final s = museShotTheme(style).colorScheme;
        final card = MuseSurface.card.color(s);
        final board = museBoardSurface(s, card);
        final c = MuseFlapColors.of(s, board);
        expect(museContrast(c.ink, c.tile), greaterThanOrEqualTo(4.5), reason: style.name);
      }
    });
  });

  group('Inlet 液态选中块', () {
    test('栏底色：十个主题色 × 浅 / 深 + 暖纸，栏上的白字 ≥ 4.6:1；选中块是页面色', () {
      final schemes = <String, ColorScheme>{
        for (final a in MuseAccent.values)
          for (final b in Brightness.values) '${a.key} ${b.name}': museSeededScheme(seed: a.color, brightness: b),
      };
      for (final e in schemes.entries) {
        final s = e.value;
        final bar = MuseInlet.bar(s);
        expect(museContrast(MuseInlet.onBar(s), bar), greaterThanOrEqualTo(MuseInlet.minContrast), reason: e.key);
        expect(MuseInlet.onBar(s).a, 1.0);
      }
    });

    test('凹角路径：底栏缺口从上沿接进来、侧栏从右沿接进来', () {
      const bar = Rect.fromLTWH(0, 0, 400, 72);
      const tab = Rect.fromLTWH(110, 10, 80, 52);
      const top = MuseInletSpec(edge: MuseInletEdge.top, tab: Color(0xFFFFFFFF), fillet: 9, tabRadius: 10);
      final p = museInletTabPath(bar, tab, top);
      expect(p.contains(const Offset(150, 2)), isTrue, reason: '缺口一直通到栏的上沿');
      expect(p.contains(const Offset(150, 40)), isTrue);
      expect(p.contains(const Offset(108, 0.5)), isTrue, reason: '左上凹角');
      expect(p.contains(const Offset(108, 12)), isFalse, reason: '凹角只在上沿那一小块');
      expect(p.contains(const Offset(150, 66)), isFalse, reason: '底边留着栏');
      const side = Rect.fromLTWH(0, 0, 184, 600);
      const row = Rect.fromLTWH(12, 100, 160, 40);
      const right = MuseInletSpec(edge: MuseInletEdge.right, tab: Color(0xFFFFFFFF), fillet: 12, tabRadius: 6);
      final q = museInletTabPath(side, row, right);
      expect(q.contains(const Offset(183.5, 120)), isTrue, reason: '一直通到侧栏右沿');
      expect(q.contains(const Offset(183.5, 98)), isTrue, reason: '上凹角');
      expect(q.contains(const Offset(183.5, 142)), isTrue, reason: '下凹角');
      expect(q.contains(const Offset(150, 98)), isFalse);
    });

    test('字色跟着选中块：0.35 格以内全盖、0.65 格以外不盖', () {
      expect(MuseLensTint.coverAt(2, 2), 1);
      expect(MuseLensTint.coverAt(2.3, 2), 1);
      expect(MuseLensTint.coverAt(2.5, 2), closeTo(0.5, 1e-9));
      expect(MuseLensTint.coverAt(2.7, 2), 0);
      expect(MuseLensTint.coverAt(1.2, 2), 0);
    });

    // 1.35.0 需求 9：底栏改拟物（实色卡片栏 + 凹槽选中块，MuseNavBar），Inlet 只留路径与颜色函数；
    // 断言随改为新令牌：栏面实色、选中凹槽色、选中主题字色 / 未选中次要字色，对比度 ≥ 4.5
    for (final style in [MuseThemeStyle.light, MuseThemeStyle.black]) {
      testWidgets('手机浮条（${style.title}）：深玻璃底 + Inlet；未选中白字、选中主题字色；换栏前缘先到', (t) async {
        await _home(t, style: style);
        final ctx = t.element(find.byType(MuseDock));
        final s = Theme.of(ctx).colorScheme;
        final bar = t.widget<Material>(find.byKey(const ValueKey('muse_dock_floating')));
        expect(bar.color, MuseNavBar.bar(s).withValues(alpha: MuseDock.barOpacity));
        final lens = t.renderObject<RenderMuseLens>(find.byKey(const ValueKey('muse_dock_lens')));
        expect(lens.fill, MuseNavBar.cell(s));
        expect(t.widget<Text>(find.descendant(of: find.byType(MuseDock), matching: find.text('首页'))).style!.color, MuseNavBar.onCell(s));
        expect(t.widget<Text>(find.descendant(of: find.byType(MuseDock), matching: find.text('节点'))).style!.color, MuseNavBar.onBar(s));
        expect(museContrast(MuseNavBar.onCell(s), MuseNavBar.cell(s)), greaterThanOrEqualTo(MuseNavBar.minContrast));
        expect(museContrast(MuseNavBar.onBar(s), MuseNavBar.bar(s)), greaterThanOrEqualTo(MuseNavBar.minContrast));
        await _done(t);
      });
    }

    testWidgets('换栏：前缘按速度往前伸、后缘留在弹簧位置；收住后落回格子、不要帧', (t) async {
      final c = await museShotContainer(t);
      t.view.physicalSize = museShotSize * 2;
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      var index = 0;
      await t.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp(
            home: StatefulBuilder(
              builder: (context, set) => MuseShellFrame(isMobile: true, currentIndex: index, onTap: (i) => set(() => index = i), child: const SizedBox.expand()),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      Rect lens() {
        final f = find.byKey(const ValueKey('muse_dock_lens'));
        return t.renderObject<RenderMuseLens>(f).lensRect!.shift(t.getTopLeft(f));
      }

      Rect slot(int i) => t.getRect(find.byKey(const ValueKey('muse_dock_indicator')).at(i));
      expect(lens(), slot(0));
      await t.tap(find.text('设置'));
      await t.pump();
      var stretched = false;
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 16));
        final r = lens();
        if (r.width > slot(0).width + 4) stretched = true;
      }
      expect(stretched, isTrue, reason: '前缘先到：块被拉长');
      await t.pumpAndSettle();
      // 1.35.0 需求 11：底栏 3 栏（首页 / 节点 / 设置），设置是第 3 格
      expect(lens().left, closeTo(slot(2).left, 0.5));
      expect(lens().width, closeTo(slot(2).width, 0.5));
      expect(t.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('电脑侧栏：深玻璃侧栏 + 选中项从右沿接进页面；未选中字白、选中正文色', (t) async {
      await _home(t, size: const Size(1280, 800));
      final ctx = t.element(find.byType(MuseSidebar));
      final s = Theme.of(ctx).colorScheme;
      final box = t.widget<AnimatedContainer>(find.byKey(const ValueKey('muse_sidebar_collapsed')).evaluate().isEmpty ? find.byKey(const ValueKey('muse_sidebar_expanded')) : find.byKey(const ValueKey('muse_sidebar_collapsed')));
      // 1.35.0 需求 9：侧栏纯色（与底栏同一套 MuseNavBar），右沿细边；选中项 = 凹槽 + 主题色竖条
      final deco = box.decoration! as BoxDecoration;
      expect(deco.gradient, isNull);
      expect(deco.color, MuseNavBar.bar(s));
      final lens = t.widget<MuseGlassLensGroup>(find.descendant(of: find.byType(MuseSidebar), matching: find.byType(MuseGlassLensGroup)));
      expect(lens.style.fill, MuseNavBar.cell(s));
      expect(lens.style.marker, s.primary);
      await _done(t);
    });
  });

  group('Glass Tabs 透镜滑块', () {
    Future<void> pumpSeg(WidgetTester t, {bool reduce = false}) async {
      var v = 0;
      await t.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: reduce),
            child: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 300,
                  child: StatefulBuilder(
                    builder: (context, set) => MuseSegmented<int>(values: const [0, 1, 2], selected: v, label: (i) => const ['规则', '全局', '直连'][i], onChanged: (i) => set(() => v = i)),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    Matrix4 thumb(WidgetTester t) => t.widget<Transform>(find.ancestor(of: find.byKey(museSegmentThumbKey), matching: find.byType(Transform)).first).transform;

    test('缩放：速度拉长挤扁、停下轻弹', () {
      expect(museSegmentLensScale(0, 0), (1.0, 1.0));
      final (x, y) = museSegmentLensScale(1, 0);
      expect(x, closeTo(1 + MuseGlassTabs.stretch, 1e-9));
      expect(y, closeTo(1 - MuseGlassTabs.squash, 1e-9));
      expect(museSegmentSpeed(100), 1);
      expect(museSegmentSpeed(0), 0);
    });

    testWidgets('规则 → 直连：途中横向拉长、纵向挤扁，停下轻弹一次后回到 1，不要帧；玻璃层在', (t) async {
      await pumpSeg(t);
      expect(find.byKey(const ValueKey('muse_seg_lens')), findsOneWidget);
      await t.tap(find.text('直连'));
      await t.pump();
      var maxX = 1.0, minY = 1.0;
      for (var i = 0; i < 40; i++) {
        await t.pump(const Duration(milliseconds: 16));
        final m = thumb(t);
        maxX = m.entry(0, 0) > maxX ? m.entry(0, 0) : maxX;
        minY = m.entry(1, 1) < minY ? m.entry(1, 1) : minY;
      }
      expect(maxX, greaterThan(1.05));
      expect(minY, lessThan(0.97));
      await t.pumpAndSettle();
      expect(thumb(t).entry(0, 0), 1);
      expect(thumb(t).entry(1, 1), 1);
      expect(t.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('系统「移除动画」：直接到位，不拉伸', (t) async {
      await pumpSeg(t, reduce: true);
      await t.tap(find.text('直连'));
      await t.pump();
      expect(thumb(t).entry(0, 0), 1);
      await t.pump(const Duration(milliseconds: 16));
      expect(thumb(t).entry(0, 0), 1);
      expect(t.binding.hasScheduledFrame, isFalse);
    });
  });

  group('首页出发板 + 换乘', () {
    testWidgets('出发板：读屏一句话念出口、延迟、节点、协议；时长是翻牌字（不翻动）', (t) async {
      final handle = t.ensureSemantics();
      await _home(t, connected: true);
      expect(find.byKey(const ValueKey('home_board')), findsOneWidget);
      final label = t.getSemantics(find.byKey(const ValueKey('home_board'))).label;
      expect(label, contains('出口 洛杉矶'));
      expect(label, contains('延迟 173 毫秒'));
      expect(label, contains('节点 洛杉矶 DediRock-HY2'));
      expect(label, contains('协议 HY2'));
      final timer = t.widget<MuseSplitFlap>(find.byKey(const ValueKey('home_timer')));
      expect(timer.animate, isFalse);
      // 航图仍在出发板里（硬约束）
      expect(find.descendant(of: find.byKey(const ValueKey('home_hero_card')), matching: find.byKey(const ValueKey('home_hero_map'))), findsOneWidget);
      handle.dispose();
      await _done(t);
    });

    testWidgets('换乘：同组其他已测速节点按延迟取前 3（没测过的不列）；点一行换过去（未连接时记住下次用）', (t) async {
      final c = await _home(t);
      final rows = [for (var i = 0; i < 3; i++) find.byKey(ValueKey('home_transfer_$i'))];
      for (final r in rows) {
        expect(r, findsOneWidget);
      }
      expect(find.byKey(const ValueKey('home_transfer_3')), findsNothing);
      expect(find.descendant(of: rows[0], matching: find.text('42')), findsOneWidget);
      expect(find.descendant(of: rows[1], matching: find.text('61')), findsOneWidget);
      expect(find.descendant(of: rows[2], matching: find.text('86')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('home_transfer')), matching: find.textContaining('伦敦')), findsNothing);
      await t.ensureVisible(rows[0]);
      await t.tap(rows[0]);
      await t.pump();
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      expect(c.read(Preferences.museLastNodes), contains('香港 01'));
      await _done(t);
    });

    test('换乘行的挑选规则', () {
      final rows = museTransferNodes(_group(), null);
      expect(rows.map((e) => e.urlTestDelay), [42, 61, 86]);
      expect(museTransferNodes(null, null), isEmpty);
      expect(museBoardDelay(0), '');
      expect(museBoardDelay(173), '173');
    });

    testWidgets('360 宽 + 2 倍字号：出发板与换乘不溢出', (t) async {
      final c = await museShotContainer(t, group: _group());
      t.view.physicalSize = const Size(360, 780) * 2;
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(size: Size(360, 780), textScaler: TextScaler.linear(2)),
              child: MuseShellFrame(isMobile: true, currentIndex: 0, onTap: (_) {}, child: const MuseHomePage()),
            ),
          ),
        ),
      );
      await t.pump(const Duration(seconds: 1));
      expect(t.takeException(), isNull);
      expect(find.byKey(const ValueKey('home_board')), findsOneWidget);
      await _done(t);
    });
  });

  test('1.34.0：出发板只用当前配色推出的颜色（深色板 = 卡片 + 一点白 / 主题色，浅色板 = 卡片提亮）', () {
    final light = museShotTheme(MuseThemeStyle.light).colorScheme;
    final black = museShotTheme(MuseThemeStyle.black).colorScheme;
    final lc = MuseSurface.card.color(light);
    final bc = MuseSurface.card.color(black);
    // 浅色板不压成一块黑板：板面明度接近卡片
    expect(museContrast(MuseBoard.glassTop(light, lc), lc), lessThan(1.1));
    expect(museContrast(MuseBoard.glassBottom(light, lc), lc), lessThan(1.1));
    expect(museContrast(MuseBoard.glassTop(black, bc), bc), lessThan(1.4));
    expect(const Connected(), isA<ConnectionStatus>());
    expect(museConnectionProvider, isNotNull);
  });
}
