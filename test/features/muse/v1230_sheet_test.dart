// 穿云 1.23.0 第 3 段：N11 底部弹层跟手拖、按速度关、往上递增阻尼、遮罩跟拖动进度。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/glass/muse_glass.dart';
import 'package:hiddify/features/muse/widget/muse_motion.dart';
import 'package:hiddify/features/muse/widget/muse_sheet.dart';
import 'package:hiddify/features/muse/widget/muse_sheet_route.dart';

Widget _app(MuseMotionLevel level, {bool snap = false}) => MaterialApp(
  home: MuseMotionScope(
    level: level,
    child: Scaffold(
      body: Builder(
        builder: (ctx) => Center(
          child: TextButton(
            onPressed: () => snap
                ? showMuseSnapSheet<void>(ctx, title: '标题', builder: (_, c) => ListView(controller: c, children: [for (var i = 0; i < 30; i++) ListTile(title: Text('行 $i'))]))
                : showMuseBottomSheet<void>(
                    context: ctx,
                    showDragHandle: true,
                    builder: (_) => const SizedBox(height: 300, child: Center(child: Text('弹层内容'))),
                  ),
            child: const Text('打开'),
          ),
        ),
      ),
    ),
  ),
);

double _scrim(WidgetTester t) => t.widget<ColoredBox>(find.byKey(const ValueKey('muse_sheet_scrim'))).color.a;
MuseSheetPageState _page(WidgetTester t) => t.state<MuseSheetPageState>(find.byType(MuseSheetPage));
final _sheet = find.byKey(const ValueKey('muse_glass_sheet'));

Future<void> _open(WidgetTester t, MuseMotionLevel level, {bool snap = false}) async {
  await t.pumpWidget(_app(level, snap: snap));
  await t.tap(find.text('打开'));
  await t.pumpAndSettle();
}

void main() {
  test('令牌：400 dp/s 关、拖过一半关、往上递增阻尼且永远小于弹层高', () {
    expect(MuseSheetDrag.closeVelocity, 400);
    expect(MuseSheetDrag.shouldClose(offset: 10, height: 300, velocity: 401), isTrue);
    expect(MuseSheetDrag.shouldClose(offset: 10, height: 300, velocity: 390), isFalse);
    expect(MuseSheetDrag.shouldClose(offset: 160, height: 300, velocity: 0), isTrue);
    expect(MuseSheetDrag.shouldClose(offset: 160, height: 300, velocity: -500), isFalse);
    final a = MuseSheetDrag.rubberBand(50, 300);
    final b = MuseSheetDrag.rubberBand(100, 300);
    final c = MuseSheetDrag.rubberBand(10000, 300);
    expect(a, lessThan(50 * MuseSheetDrag.rubber + 1));
    expect(b - a, lessThan(a)); // 递增阻尼：第二个 50 拉得更少
    expect(c, lessThan(300));
  });

  testWidgets('慢慢往下拖：1:1 跟手，遮罩按拖动进度变淡；松手不到一半就弹回，停稳后无帧', (t) async {
    await _open(t, MuseMotionLevel.standard);
    final full = _scrim(t);
    expect(full, closeTo(MuseSheetDrag.scrimAlpha, 0.01));
    final top0 = t.getTopLeft(_sheet).dy;
    final h = t.getSize(_sheet).height;
    final g = await t.startGesture(t.getCenter(_sheet));
    await g.moveBy(const Offset(0, 20));
    await g.moveBy(const Offset(0, 60));
    await t.pump();
    final moved = t.getTopLeft(_sheet).dy - top0;
    expect(moved, greaterThan(50));
    expect(_scrim(t), closeTo(full * (1 - _page(t).dragOffset / h), 0.01));
    expect(MuseSheetPage.debugMoving, 1);
    await t.pump(const Duration(milliseconds: 500));
    await g.up();
    await t.pumpAndSettle();
    expect(t.getTopLeft(_sheet).dy, closeTo(top0, 0.5));
    expect(_scrim(t), closeTo(full, 0.01));
    expect(MuseSheetPage.debugMoving, 0);
    expect(t.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('往下甩超过 400 dp/s：即使只拖了一小段也关', (t) async {
    await _open(t, MuseMotionLevel.standard);
    await t.fling(_sheet, const Offset(0, 60), 1200);
    await t.pumpAndSettle();
    expect(_sheet, findsNothing);
    expect(MuseSheetPage.debugMoving, 0);
  });

  testWidgets('往上拖有递增阻尼，松手弹回', (t) async {
    await _open(t, MuseMotionLevel.standard);
    final top0 = t.getTopLeft(_sheet).dy;
    final g = await t.startGesture(t.getCenter(_sheet));
    await g.moveBy(const Offset(0, -20));
    await g.moveBy(const Offset(0, -180));
    await t.pump();
    final up = top0 - t.getTopLeft(_sheet).dy;
    expect(up, greaterThan(0));
    expect(up, lessThan(200 * MuseSheetDrag.rubber));
    await g.up();
    await t.pumpAndSettle();
    expect(t.getTopLeft(_sheet).dy, closeTo(top0, 0.5));
    expect(_sheet, findsOneWidget);
  });

  testWidgets('精简档：只淡入，不从下面滑上来', (t) async {
    await t.pumpWidget(_app(MuseMotionLevel.reduced));
    await t.tap(find.text('打开'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 40));
    expect(find.descendant(of: find.byType(MuseSheetPage), matching: find.byType(FractionalTranslation)), findsNothing);
    expect(find.descendant(of: find.byType(MuseSheetPage), matching: find.byType(Opacity)), findsWidgets);
    await t.pumpAndSettle();
    expect(_sheet, findsOneWidget);
  });

  testWidgets('关闭档：一帧就到位，关也一帧', (t) async {
    await t.pumpWidget(_app(MuseMotionLevel.off));
    await t.tap(find.text('打开'));
    await t.pump();
    await t.pump();
    expect(_scrim(t), closeTo(MuseSheetDrag.scrimAlpha, 0.01));
    final top = t.getTopLeft(_sheet).dy;
    await t.pumpAndSettle();
    expect(t.getTopLeft(_sheet).dy, top);
    await t.tapAt(const Offset(10, 10));
    await t.pump();
    await t.pump();
    expect(_sheet, findsNothing);
  });

  testWidgets('吸附弹层：遮罩跟着列表把弹层拉低而变淡，拖动条处整体跟手', (t) async {
    await _open(t, MuseMotionLevel.standard, snap: true);
    final full = _scrim(t);
    final g = await t.startGesture(t.getCenter(find.text('行 1')));
    await g.moveBy(const Offset(0, 20));
    await g.moveBy(const Offset(0, 100));
    await t.pump();
    expect(_scrim(t), lessThan(full - 0.02));
    await t.pump(const Duration(milliseconds: 500));
    await g.up();
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('muse_snap_sheet')), findsOneWidget);
    expect(_scrim(t), closeTo(full, 0.01));
    // 标题处往下甩：整块关
    await t.fling(find.text('标题'), const Offset(0, 80), 1500);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('muse_snap_sheet')), findsNothing);
  });
}
