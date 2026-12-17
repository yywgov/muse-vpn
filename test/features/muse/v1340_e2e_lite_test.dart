// 穿云 1.34.0 e2e 对照开关（MUSE_E2E_LITE）：只有对照构建关掉 1.34.0 的玻璃层与翻牌字；默认（生产）不变。
// Part of 穿云 (GPLv3).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/glass/muse_liquid.dart';
import 'package:hiddify/features/muse/home/muse_home_page.dart';
import 'package:hiddify/features/muse/shell/muse_shell.dart';
import 'package:hiddify/features/muse/widget/muse_e2e_flags.dart';
import 'package:hiddify/features/muse/widget/muse_split_flap.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_board.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'shot_harness.dart';

const _colors = MuseFlapColors(tile: Color(0xFFEEEEEE), ink: Color(0xFF111111), split: Color(0xFFFFFFFF), hinge: Color(0xFF999999));

Widget _flapApp(String text, {bool cells = true}) => MaterialApp(
  home: Scaffold(
    body: Center(
      child: SizedBox(
        width: 300,
        child: MuseSplitFlap(key: const ValueKey('flap'), text: text, colors: _colors, cells: cells),
      ),
    ),
  ),
);

void _lite(bool? on) {
  MuseE2eFlags.debugLite = on;
  addTearDown(() => MuseE2eFlags.debugLite = null);
}

Future<void> _home(WidgetTester t, {Size size = museShotSize}) async {
  final c = await museShotContainer(t, since: DateTime.now().subtract(const Duration(minutes: 3)));
  t.view.physicalSize = size * 2;
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: MaterialApp(home: MuseShellFrame(isMobile: size.width < 600, currentIndex: 0, onTap: (_) {}, child: const MuseHomePage())),
    ),
  );
  await t.pump(const Duration(milliseconds: 100));
  await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  await t.pump(const Duration(seconds: 1));
}

Future<void> _done(WidgetTester t) async {
  await t.pumpWidget(const SizedBox.shrink());
  await t.pump(const Duration(seconds: 1));
}

MuseGlassLensGroup _lens(WidgetTester t, Type bar) => t.widget<MuseGlassLensGroup>(find.descendant(of: find.byType(bar), matching: find.byType(MuseGlassLensGroup)).first);

void main() {
  test('默认（没有 --dart-define）关着：生产与 CI 构建行为不变', () {
    expect(MuseE2eFlags.liteDefine, isFalse);
    expect(MuseE2eFlags.lite, isFalse);
  });

  group('翻牌字', () {
    testWidgets('默认：画翻牌片，值变了翻一次', (t) async {
      _lite(null);
      final before = MuseSplitFlap.debugFlips;
      await t.pumpWidget(_flapApp('173'));
      expect(find.byKey(const ValueKey('muse_flap_lite')), findsNothing);
      await t.pumpWidget(_flapApp('86'));
      expect(MuseSplitFlap.debugFlips, before + 1);
      await t.pumpAndSettle();
    });

    testWidgets('对照构建：同字普通文字、不画翻牌片；换字直接换、不翻、不要帧；读屏照旧', (t) async {
      _lite(true);
      final before = MuseSplitFlap.debugFlips;
      await t.pumpWidget(_flapApp('173'));
      expect(find.byKey(const ValueKey('muse_flap_lite')), findsOneWidget);
      expect(find.text('173'), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('flap')), matching: find.byType(CustomPaint)), findsNothing);
      await t.pumpWidget(_flapApp('86'));
      expect(MuseSplitFlap.debugFlips, before);
      expect(t.state<MuseSplitFlapState>(find.byKey(const ValueKey('flap'))).flipping, isFalse);
      expect(find.text('86'), findsOneWidget);
      expect(t.binding.hasScheduledFrame, isFalse);
      expect(find.bySemanticsLabel('86'), findsOneWidget);
    });

    testWidgets('对照构建：整条长名字不溢出', (t) async {
      _lite(true);
      await t.pumpWidget(_flapApp('🇺🇸 美国 · DediRock-HY2 · 一个很长很长很长很长很长很长的节点名字', cells: false));
      expect(t.takeException(), isNull);
      expect(find.byKey(const ValueKey('muse_flap_lite')), findsOneWidget);
    });
  });

  group('玻璃层', () {
    testWidgets('默认：出发板顶边高光带在、手机浮条与电脑侧栏是 Inlet', (t) async {
      _lite(null);
      await _home(t);
      expect(find.byKey(const ValueKey('home_board_sheen')), findsOneWidget);
      // 1.35.0 需求 9：手机浮条与电脑侧栏改为新导航栏（实色栏 + 凹槽选中块 MuseNavBar.cell），Inlet 退役
      final dockScheme = Theme.of(t.element(find.byType(MuseDock))).colorScheme;
      expect(_lens(t, MuseDock).style.inlet, isNull);
      expect(_lens(t, MuseDock).style.fill, MuseNavBar.cell(dockScheme));
      await _done(t);
      await _home(t, size: const Size(1280, 800));
      final sideScheme = Theme.of(t.element(find.byType(MuseSidebar))).colorScheme;
      expect(_lens(t, MuseSidebar).style.inlet, isNull);
      expect(_lens(t, MuseSidebar).style.fill, MuseNavBar.cell(sideScheme));
      await _done(t);
    });

    testWidgets('对照构建：不画高光带与伪玻璃底；浮条与侧栏的选中块回到圆角块；翻牌区是普通文字', (t) async {
      _lite(true);
      await _home(t);
      expect(find.byKey(const ValueKey('home_board_sheen')), findsNothing);
      final card = t.widget<DecoratedBox>(find.byKey(const ValueKey('home_hero_card')));
      final deco = card.decoration;
      if (deco is BoxDecoration) expect(deco.gradient, isNull);
      if (deco is ShapeDecoration) expect(deco.gradient, isNull);
      expect(_lens(t, MuseDock).style.inlet, isNull);
      expect(find.byKey(const ValueKey('muse_flap_lite')), findsWidgets);
      expect(t.takeException(), isNull);
      await _done(t);
      await _home(t, size: const Size(1280, 800));
      expect(_lens(t, MuseSidebar).style.inlet, isNull);
      expect(t.takeException(), isNull);
      await _done(t);
    });
  });
}
