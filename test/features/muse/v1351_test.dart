// 穿云 1.35.1 测试：首页编辑入口只留右上角铅笔、翻牌（首页翻页钟 / 选中节点卡）跟随浅色 / 深色配色。
// 二级页面统一、导入不失败、速度稳定的测试分别在 v1351_pages_test / v1351_import_test / v1351_speed_test。
// Part of 穿云 (GPLv3).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/home/muse_home_page.dart';
import 'package:hiddify/features/muse/nodes/muse_nodes_page.dart';
import 'package:hiddify/features/muse/shell/muse_shell.dart';
import 'package:hiddify/features/muse/widget/muse_split_flap.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_board.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_color.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_theme.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'shot_harness.dart';

Future<void> _pump(WidgetTester t, Widget page, int tab, MuseThemeStyle style) async {
  final c = await museShotContainer(t, since: DateTime.now().subtract(const Duration(minutes: 3)));
  t.view.physicalSize = museShotSize * 2;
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
        home: MuseShellFrame(isMobile: true, currentIndex: tab, onTap: (_) {}, child: page),
      ),
    ),
  );
  await t.pump(const Duration(milliseconds: 100));
  await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  await t.pump(const Duration(seconds: 1));
}

Future<void> _done(WidgetTester t) async {
  await t.pumpWidget(const SizedBox.shrink());
  await t.pump(const Duration(seconds: 2));
}

/// 浅色配色下的翻牌：浅格（亮度 > 0.6）深字（< 0.1）；深色配色：深格（< 0.1）浅字（> 0.6）；字对格 ≥ 4.5。
void _expectFollows(MuseFlapColors c, MuseThemeStyle style, String where) {
  final tile = c.tile.computeLuminance();
  final ink = c.ink.computeLuminance();
  if (style == MuseThemeStyle.light) {
    expect(tile, greaterThan(0.6), reason: '$where 浅色：格是浅底');
    expect(ink, lessThan(0.1), reason: '$where 浅色：字是深色');
  } else {
    expect(tile, lessThan(0.1), reason: '$where 深色：格是深底');
    expect(ink, greaterThan(0.6), reason: '$where 深色：字是浅色');
  }
  expect(museContrast(c.ink, c.tile), greaterThanOrEqualTo(4.5), reason: '$where 对比度');
}

void main() {
  group('1.35.1 翻牌跟随配色', () {
    for (final style in [MuseThemeStyle.light, MuseThemeStyle.black]) {
      test('${style.name}：首页翻牌格与选中节点卡（底、字、次要字、翻牌格）颜色与对比度', () {
        final s = museShotTheme(style).colorScheme;
        final card = MuseSurface.card.color(s);
        _expectFollows(MuseFlapColors.of(s, museBoardSurface(s, card)), style, '首页');
        final bg = MuseSelectedFace.bg(s, card);
        if (style == MuseThemeStyle.light) {
          expect(bg.computeLuminance(), greaterThan(0.6), reason: '浅色：选中卡是浅底');
          expect(bg, isNot(card), reason: '选中卡和普通卡仍看得出来');
        } else {
          expect(bg, s.inverseSurface, reason: '深色：保持 1.35.0 的反色面');
          expect(MuseSelectedFace.ink(s), s.onInverseSurface);
        }
        expect(museContrast(MuseSelectedFace.ink(s), bg), greaterThanOrEqualTo(MuseSelectedFace.minContrast));
        expect(museContrast(Color.alphaBlend(MuseSelectedFace.ink2(s), bg), bg), greaterThanOrEqualTo(MuseSelectedFace.minContrast), reason: '次要字');
        final flaps = MuseFlapColors.selected(s, bg);
        expect(museContrast(flaps.ink, flaps.tile), greaterThanOrEqualTo(4.5));
        if (style == MuseThemeStyle.light) {
          _expectFollows(flaps, style, '选中卡');
        } else {
          expect(flaps, MuseFlapColors.inverse(s, bg), reason: '深色保持原样');
        }
      });

      testWidgets('${style.name}：首页所有翻牌格的颜色跟随配色', (t) async {
        await _pump(t, const MuseHomePage(), 0, style);
        final cells = t.widgetList<MuseSplitFlap>(find.byType(MuseSplitFlap)).toList();
        expect(cells, isNotEmpty);
        for (final c in cells) {
          _expectFollows(c.colors, style, '首页 ${c.text}');
        }
        await _done(t);
      });

      testWidgets('${style.name}：节点页选中卡的延迟翻牌格跟随配色', (t) async {
        await _pump(t, const MuseNodesPage(), 1, style);
        final selected = find.byKey(const ValueKey('node_card_selected'));
        expect(selected, findsOneWidget);
        final flap = t.widget<MuseSplitFlap>(find.descendant(of: selected, matching: find.byType(MuseSplitFlap)).first);
        if (style == MuseThemeStyle.light) {
          _expectFollows(flap.colors, style, '选中卡');
        } else {
          expect(flap.colors.tile.computeLuminance(), greaterThan(0.3), reason: '深色：反色面上是浅格（保持原样）');
          expect(museContrast(flap.colors.ink, flap.colors.tile), greaterThanOrEqualTo(4.5));
        }
        await _done(t);
      });
    }
  });

  group('1.35.1 首页编辑入口', () {
    testWidgets('只有右上角铅笔，列表底部没有「编辑首页」', (t) async {
      await _pump(t, const MuseHomePage(), 0, MuseThemeStyle.light);
      expect(find.byKey(const ValueKey('home_edit_button')), findsOneWidget);
      final scrollable = find.descendant(of: find.byKey(const ValueKey('home_dashboard')), matching: find.byType(Scrollable)).first;
      final pos = t.state<ScrollableState>(scrollable).position;
      pos.jumpTo(pos.maxScrollExtent);
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const ValueKey('home_edit_tiles')), findsNothing);
      expect(find.text('编辑首页'), findsNothing);
      await _done(t);
    });
  });
}
