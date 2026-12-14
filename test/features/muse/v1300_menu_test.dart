// 穿云 1.30.0 用户反馈（2026-12-14，Windows 纯黑节点页截图）：
// 1. 「⋯」弹出菜单太透、文字贴边、没有图标和分组 → 几乎不透明实底 + 投影、左右 16、行高 ≥ 44、项前图标、当前值靠右淡色、分组细线；
// 2. 侧栏选中项只剩一块空的深色方块 → 不再盖透镜玻璃层，选中底 + 竖条按弹簧滑动，图标看得见。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/glass/muse_glass.dart';
import 'package:hiddify/features/muse/glass/muse_liquid.dart';
import 'package:hiddify/features/muse/shell/muse_shell.dart';
import 'package:hiddify/features/muse/widget/muse_motion.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_color.dart';

ThemeData _theme(Brightness b) => ThemeData(colorScheme: museSeededScheme(brightness: b));

Future<void> _pumpMenu(WidgetTester t, Brightness b) async {
  t.view.physicalSize = const Size(1280, 800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MaterialApp(
      theme: _theme(b),
      home: Scaffold(
        appBar: AppBar(
          actions: [
            MusePopupMenuButton<String>(
              key: const ValueKey('more'),
              tooltip: '更多',
              icon: const Icon(Icons.more_horiz_outlined),
              onSelected: (_) {},
              itemBuilder: (_) => const [
                MuseIconMenuItem(key: ValueKey('m_filter'), value: 'filter', icon: Icons.filter_list_outlined, trailing: '全部', child: Text('筛选')),
                MuseIconMenuItem(key: ValueKey('m_sort'), value: 'sort', icon: Icons.sort_outlined, trailing: '按延迟', child: Text('排序')),
                MuseIconMenuItem(key: ValueKey('m_select'), value: 'select', icon: Icons.checklist_outlined, child: Text('多选')),
                PopupMenuDivider(),
                MuseIconMenuItem(key: ValueKey('m_settings'), value: 'settings', icon: Icons.tune_outlined, child: Text('节点设置')),
              ],
            ),
          ],
        ),
        body: ListView(children: [for (var i = 0; i < 20; i++) Text('节点 $i')]),
      ),
    ),
  );
  await t.tap(find.byKey(const ValueKey('more')));
  await t.pumpAndSettle();
}

void main() {
  group('1.30.0 弹出菜单', () {
    for (final b in Brightness.values) {
      testWidgets('$b：实底几乎不透明 + 投影；左右 16、行高 ≥ 44；项前图标、当前值靠右淡色、分组细线', (t) async {
        await _pumpMenu(t, b);
        final s = museSeededScheme(brightness: b);
        final fill = t.widget<DecoratedBox>(find.byKey(const ValueKey('muse_menu_fill'))).decoration as ShapeDecoration;
        expect(fill.color!.a, greaterThanOrEqualTo(0.95));
        expect(fill.color, MuseGlassMenuPanel.fillOf(s));
        final shadow = t.widget<DecoratedBox>(find.byKey(const ValueKey('muse_menu_shadow'))).decoration as ShapeDecoration;
        expect(shadow.shadows, isNotEmpty);
        final panel = t.getRect(find.byKey(const ValueKey('muse_menu_fill')));
        expect(panel.width, greaterThanOrEqualTo(MuseMenuLook.minWidth));
        for (final k in ['m_filter', 'm_sort', 'm_select', 'm_settings']) {
          final row = t.getRect(find.byKey(ValueKey(k)));
          expect(row.height, greaterThanOrEqualTo(44), reason: k);
          final icon = t.getRect(find.descendant(of: find.byKey(ValueKey(k)), matching: find.byType(Icon)).first);
          expect(icon.left - panel.left, greaterThanOrEqualTo(16), reason: '$k 左内边距');
          // 图标在行里上下居中
          expect((icon.center.dy - row.center.dy).abs(), lessThanOrEqualTo(1), reason: k);
        }
        // 当前值靠右、淡色，与右边缘留 ≥ 16
        final value = find.byKey(const ValueKey('muse_menu_value_filter'));
        expect(t.widget<Text>(value).style!.color, museMenuValueColor(s));
        expect(panel.right - t.getRect(value).right, greaterThanOrEqualTo(16));
        expect(t.getRect(value).left, greaterThan(t.getRect(find.text('筛选')).right));
        expect(find.byKey(const ValueKey('muse_menu_divider')), findsOneWidget);
        final div = t.getRect(find.byKey(const ValueKey('muse_menu_divider')));
        expect(div.top, greaterThanOrEqualTo(t.getRect(find.byKey(const ValueKey('m_select'))).bottom - 0.5));
        expect(div.bottom, lessThanOrEqualTo(t.getRect(find.byKey(const ValueKey('m_settings'))).top + 0.5));
      });
    }

    testWidgets('从按钮处缩放 + 淡入（弹簧，一次性）；移除动画时直接出现', (t) async {
      await _pumpMenu(t, Brightness.dark);
      expect(t.state<MuseMenuGrowState>(find.byType(MuseMenuGrow)).progress, 1);
      expect(t.binding.hasScheduledFrame, isFalse);
    });
  });

  group('1.30.0 侧栏选中项', () {
    Future<void> pumpSidebar(WidgetTester t, int index, {MuseMotionLevel level = MuseMotionLevel.standard, bool settle = true}) async {
      t.view.physicalSize = const Size(1280, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        MaterialApp(
          theme: _theme(Brightness.dark),
          home: MuseMotionScope(
            level: level,
            child: Scaffold(
              body: Row(
                children: [
                  MuseSidebar(
                    expanded: false,
                    canExpand: false,
                    index: index,
                    extras: const [],
                    selectedExtra: null,
                    onTap: (_) {},
                    onExtra: (_) {},
                    onToggle: () {},
                    icon: (i, c) => Icon(museShellActions[i].icon, color: c, key: ValueKey('nav_icon_$i')),
                  ),
                  const Expanded(child: SizedBox()),
                ],
              ),
            ),
          ),
        ),
      );
      if (settle) await t.pumpAndSettle();
    }

    testWidgets('不盖透镜玻璃层：选中项的图标画在选中底上面、用强调色；选中底看得见（主题色 16%）', (t) async {
      await pumpSidebar(t, 1);
      final group = t.widget<MuseGlassLensGroup>(find.byType(MuseGlassLensGroup));
      expect(group.glassLayer, isFalse);
      // 只有底层（底色 + 竖条），没有盖在图标上的玻璃层
      expect(find.byType(MuseLensBackdrop), findsOneWidget);
      final layers = t.renderObjectList<RenderMuseLens>(find.descendant(of: find.byType(MuseGlassLensGroup), matching: find.byWidgetPredicate((w) => w.runtimeType.toString() == '_LensLayer')));
      expect(layers.where((r) => r.glass), isEmpty);
      final s = museSeededScheme(brightness: Brightness.dark);
      final icon = t.widget<Icon>(find.byKey(const ValueKey('nav_icon_1')));
      expect(icon.color, s.accentText);
      expect(icon.color, isNot(MuseNavItem.fillFor(s, selected: true)));
      expect(MuseDesk.selectedAlpha, greaterThanOrEqualTo(0.16));
      final lens = t.renderObject<RenderMuseLens>(find.byKey(const ValueKey('muse_nav_lens')));
      final iconRect = t.getRect(find.byKey(const ValueKey('nav_icon_1')));
      final lensRect = lens.lensRect!.shift(t.getTopLeft(find.byKey(const ValueKey('muse_nav_lens'))));
      expect(lensRect.contains(iconRect.center), isTrue);
      // 图标在选中块里水平垂直居中
      expect((iconRect.center.dx - lensRect.center.dx).abs(), lessThanOrEqualTo(1));
      expect((iconRect.center.dy - lensRect.center.dy).abs(), lessThanOrEqualTo(1));
    });

    testWidgets('换项：选中底按弹簧在项间滑动（中途在两项之间），收住后落在新项上', (t) async {
      await pumpSidebar(t, 0);
      final lensFinder = find.byKey(const ValueKey('muse_nav_lens'));
      Rect rect() => t.renderObject<RenderMuseLens>(lensFinder).lensRect!.shift(t.getTopLeft(lensFinder));
      final from = rect();
      await pumpSidebar(t, 2);
      final to = rect();
      expect(to.top, greaterThan(from.top));
      // 从 2 换回 0：中途在两项之间（滑过去，不是淡入淡出）
      await pumpSidebar(t, 0, settle: false);
      await t.pump(const Duration(milliseconds: 60));
      final group = t.state<MuseGlassLensGroupState>(find.byType(MuseGlassLensGroup));
      expect(group.motion.position, inExclusiveRange(0.0, 2.0));
      final mid = rect();
      expect(mid.top, inExclusiveRange(from.top, to.top));
      await t.pumpAndSettle();
      expect(group.motion.position, closeTo(0, 0.01));
      expect(rect().top, closeTo(from.top, 0.5));
    });

    testWidgets('移除动画：选中底直接跳到位', (t) async {
      await pumpSidebar(t, 0, level: MuseMotionLevel.off);
      await pumpSidebar(t, 2, level: MuseMotionLevel.off);
      await t.pump();
      final group = t.state<MuseGlassLensGroupState>(find.byType(MuseGlassLensGroup));
      expect(group.motion.position, 2);
      expect(t.binding.hasScheduledFrame, isFalse);
    });
  });
}
