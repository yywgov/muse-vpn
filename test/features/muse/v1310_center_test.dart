// 穿云 1.31.0 底栏 / 连接条居中：用 App 实际打包的字体在 412×915 dp、2.2 倍下渲染整屏，
// 从像素量文字与图标的墨迹框，和格子 / 条的中心比，偏差 ≤ 0.5 逻辑像素。
// Part of 穿云 (GPLv3).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/glass/muse_liquid.dart';
import 'package:hiddify/features/muse/home/muse_home_page.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart';
import 'package:hiddify/features/muse/shell/muse_shell.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_theme.dart';
import 'package:hiddify/features/muse/widget/signal_arrow.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'shot_harness.dart';

const _tol = 0.5;

Future<void> _pumpPhone(WidgetTester tester, MuseThemeStyle style, {bool connected = true, String look = 'line', String dock = 'floating'}) async {
  final container = await museShotContainer(tester, connected: connected, prefs: {'muse_home_look': look, 'muse_dock_style': dock});
  museShotView(tester);
  final theme = museShotTheme(style);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: RepaintBoundary(
        key: const ValueKey('shot'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: theme,
          darkTheme: theme,
          themeMode: style == MuseThemeStyle.black ? ThemeMode.dark : ThemeMode.light,
          home: MuseShellFrame(isMobile: true, currentIndex: 0, onTap: (_) {}, child: const MuseHomePage()),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 100));
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  await tester.pump(const Duration(seconds: 3));
}

Future<void> _done(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  setUpAll(museLoadRealFonts);

  for (final style in [MuseThemeStyle.light, MuseThemeStyle.black]) {
    testWidgets('底栏三格：文字墨迹水平居中、图标 + 文字整体在选中块 / 格子里垂直居中（${style.title}）', (tester) async {
      await _pumpPhone(tester, style);
      final shot = await museCapture(tester, find.byKey(const ValueKey('shot')), savePath: museShotPath('dock_${style.key}'));
      final slots = find.byKey(const ValueKey('muse_dock_indicator'));
      var lineSum = 0.0;
      expect(slots, findsNWidgets(museShellActions.length));
      for (var i = 0; i < museShellActions.length; i++) {
        final label = museShellActions[i].title;
        final slot = tester.getRect(slots.at(i));
        final textBox = tester.getRect(find.descendant(of: find.byType(MuseDock), matching: find.text(label)));
        final textInk = shot.ink(textBox.inflate(1))!;
        // 图标：文字行框以上的那段格子
        final iconInk = shot.ink(Rect.fromLTRB(slot.left + 6, slot.top + 6, slot.right - 6, textBox.top - 1))!;
        final iconBox = tester.getRect(find.descendant(of: slots.at(i), matching: find.byType(Icon)).first);
        // 垂直：图标按 Material 图标规范的 20 dp 绘制区（24 dp 框四周各留 2；各图标墨迹高矮不同是图标本身的设计，
        // 四格要共用同一条图标线）+ 文字墨迹，整组对格子中线；实际墨迹整体再放宽到 1 dp 兜底
        final group = iconBox.deflate(2).expandToInclude(textInk);
        // 文字墨迹在自己的行框里也要居中（字体上下度量对不对）
        final lineDy = textInk.center.dy - textBox.center.dy;
        final dx = textInk.center.dx - slot.center.dx, idx = iconInk.center.dx - slot.center.dx, dy = group.center.dy - slot.center.dy;
        final inkDy = textInk.expandToInclude(iconInk).center.dy - slot.center.dy;
        // ignore: avoid_print
        print('dock[$i] $label dx=${dx.toStringAsFixed(2)} iconDx=${idx.toStringAsFixed(2)} groupDy=${dy.toStringAsFixed(2)} inkDy=${inkDy.toStringAsFixed(2)} lineDy=${lineDy.toStringAsFixed(2)}');
        expect(dx.abs(), lessThanOrEqualTo(_tol), reason: '$label 文字水平');
        expect(idx.abs(), lessThanOrEqualTo(_tol), reason: '$label 图标水平');
        expect(dy.abs(), lessThanOrEqualTo(_tol), reason: '$label 垂直');
        // 单个词的墨迹在行框里随字形略有高低（「置」下沿更低），单个放宽到 1 dp，四个的平均 ≤ 0.5（字体度量）
        expect(lineDy.abs(), lessThanOrEqualTo(1.0), reason: '$label 文字在行框里');
        lineSum += lineDy;
        expect(inkDy.abs(), lessThanOrEqualTo(1.0), reason: '$label 实际墨迹');
      }
      expect((lineSum / museShellActions.length).abs(), lessThanOrEqualTo(_tol), reason: '标签墨迹在行框里的平均偏差');
      // 选中块（首页）：在浮条里左、上、下三边间距相等，在自己的格子里四边等距内缩；只有一层描边（不叠玻璃透镜高光边）
      final lensRo = tester.renderObject<RenderMuseLens>(find.byKey(const ValueKey('muse_dock_lens')));
      final lens = MatrixUtils.transformRect(lensRo.getTransformTo(null), lensRo.lensRect!);
      final bar = tester.getRect(find.byKey(const ValueKey('muse_dock_floating')));
      final cellW = (bar.width - 2 * MuseSpace.s4) / museShellActions.length;
      final cell = Rect.fromLTWH(bar.left + MuseSpace.s4, bar.top + MuseSpace.s4, cellW, bar.height - 2 * MuseSpace.s4);
      final gl = lens.left - bar.left, gt = lens.top - bar.top, gb = bar.bottom - lens.bottom;
      // ignore: avoid_print
      print('lens=$lens bar=$bar gaps l=$gl t=$gt b=$gb cellR=${cell.right - lens.right}');
      expect((gl - gt).abs(), lessThanOrEqualTo(_tol), reason: '选中块离浮条左边 = 上边');
      expect((gt - gb).abs(), lessThanOrEqualTo(_tol), reason: '选中块离浮条上边 = 下边');
      expect(((cell.right - lens.right) - (lens.left - cell.left)).abs(), lessThanOrEqualTo(_tol), reason: '格子里左右等距');
      expect(((lens.top - cell.top) - (lens.left - cell.left)).abs(), lessThanOrEqualTo(_tol), reason: '格子里上下与左右等距');
      expect(lens.left - cell.left, inInclusiveRange(4.0, 6.0), reason: '内缩 4–6 dp');
      expect(find.descendant(of: find.byType(MuseDock), matching: find.byWidgetPredicate((w) => w is MuseGlassLensGroup && w.glassLayer)), findsNothing,
          reason: '浮条选中块只画一层细边，不叠玻璃透镜的高光边');
      await _done(tester);
    });

    // 1.35.0：底部连接条删去（与出发板节点行重复），连接键回到出发板状态行、当前节点在出发板「节点」行。
    // 同样的居中检查改量新位置：键帽与状态块同一中线、键上图标墨迹在键帽中心、节点行里名字与 ⇅ 都在框的中线上。
    testWidgets('出发板：连接键、状态块、节点行名字与 ⇅ 都以各自的中线为中心（${style.title}）', (tester) async {
      await _pumpPhone(tester, style);
      final shot = await museCapture(tester, find.byKey(const ValueKey('shot')), savePath: museShotPath('connect_${style.key}'));
      expect(find.byKey(const ValueKey('home_connect_dock')), findsNothing);
      final block = tester.getRect(find.byKey(const ValueKey('home_status_block')));
      final key = tester.getRect(find.byKey(const ValueKey('home_connect_shape')));
      final glyph = tester.getRect(find.descendant(of: find.byKey(const ValueKey('home_connect_switch')), matching: find.byType(Icon)));
      final btnInk = shot.ink(glyph)!;
      final pick = tester.getRect(find.byKey(const ValueKey('home_board_node_pick')));
      final name = tester.getRect(find.descendant(of: find.byKey(const ValueKey('home_board_node_pick')), matching: find.byWidgetPredicate((w) => w is Text)).last);
      final nameInk = shot.ink(name.inflate(1))!;
      final arrow = tester.getRect(find.descendant(of: find.byKey(const ValueKey('home_board_node_pick')), matching: find.byType(SignalArrow)));
      final arrowInk = shot.ink(arrow)!;
      // ignore: avoid_print
      print('board block=$block key=$key btn=${(btnInk.center - key.center)} pick=$pick name=${(nameInk.center.dy - pick.center.dy).toStringAsFixed(2)} arrow=${(arrowInk.center.dy - pick.center.dy).toStringAsFixed(2)}');
      expect((key.center.dy - block.center.dy).abs(), lessThanOrEqualTo(_tol), reason: '键帽与状态块');
      expect((btnInk.center.dy - key.center.dy).abs(), lessThanOrEqualTo(_tol), reason: '键上图标垂直');
      expect((btnInk.center.dx - key.center.dx).abs(), lessThanOrEqualTo(_tol), reason: '键上图标水平');
      expect((nameInk.center.dy - pick.center.dy).abs(), lessThanOrEqualTo(_tol), reason: '节点名');
      expect((arrowInk.center.dy - pick.center.dy).abs(), lessThanOrEqualTo(_tol), reason: '⇅');
      await _done(tester);
    });
  }
}
