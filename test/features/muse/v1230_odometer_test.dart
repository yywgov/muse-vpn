// 穿云 1.23.0 第 3 段：N15 延迟数字逐位里程表。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/widget/muse_motion.dart';
import 'package:hiddify/features/muse/widget/muse_motion_widgets.dart';

const _style = TextStyle(fontSize: 20, fontFeatures: [FontFeature.tabularFigures()]);

Widget _app(MuseMotionLevel level, int v, {bool disable = false}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: disable),
    child: MuseMotionScope(
      level: level,
      child: Center(child: MuseOdometer(value: v, style: _style)),
    ),
  ),
);

Finder _digit(int place) => find.byKey(ValueKey('odometer_digit_$place'));

/// 这一位里新字（最后一个 FractionalTranslation）的纵向位移
double _newDy(WidgetTester t, int place) =>
    t.widgetList<FractionalTranslation>(find.descendant(of: _digit(place), matching: find.byType(FractionalTranslation))).last.translation.dy;

void main() {
  test('令牌：每位 200ms、错峰 20ms、最多晚 2 步，总长 ≤ 240ms', () {
    expect(MuseMotion.digit, const Duration(milliseconds: 200));
    expect(MuseOdometer.delayOf(0), Duration.zero);
    expect(MuseOdometer.delayOf(1), const Duration(milliseconds: 20));
    expect(MuseOdometer.delayOf(5), const Duration(milliseconds: 40));
    expect(MuseOdometer.totalFor(3), const Duration(milliseconds: 240));
  });

  testWidgets('变快（数变小）：只有变了的个位滚动，新字从上面落下', (t) async {
    await t.pumpWidget(_app(MuseMotionLevel.standard, 128));
    await t.pumpWidget(_app(MuseMotionLevel.standard, 126));
    await t.pump();
    await t.pump(const Duration(milliseconds: 60));
    expect(_digit(0), findsOneWidget);
    expect(_digit(1), findsNothing);
    expect(_digit(2), findsNothing);
    expect(_newDy(t, 0), lessThan(0));
    expect(MuseOdometer.debugRolling, 1);
    await t.pump(const Duration(milliseconds: 200));
    await t.pump();
    expect(MuseOdometer.debugRolling, 0);
    expect(find.text('126'), findsOneWidget);
    expect(t.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('变慢（数变大）：往上滚，个位先动、十位晚 20ms', (t) async {
    await t.pumpWidget(_app(MuseMotionLevel.standard, 118));
    await t.pumpWidget(_app(MuseMotionLevel.standard, 129));
    await t.pump();
    await t.pump(const Duration(milliseconds: 10));
    expect(_digit(2), findsNothing);
    // 个位已经开始，十位还在原位（下方一整格）
    expect(_newDy(t, 0), lessThan(1));
    expect(_newDy(t, 0), greaterThan(0));
    expect(_newDy(t, 1), 1);
    await t.pumpAndSettle();
    expect(find.text('129'), findsOneWidget);
    expect(MuseOdometer.debugRolling, 0);
  });

  testWidgets('位数变多：新的高位淡入，不滚', (t) async {
    await t.pumpWidget(_app(MuseMotionLevel.standard, 98));
    await t.pumpWidget(_app(MuseMotionLevel.standard, 102));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(find.descendant(of: _digit(2), matching: find.byType(FractionalTranslation)), findsNothing);
    expect(find.descendant(of: _digit(2), matching: find.byType(Opacity)), findsOneWidget);
    await t.pumpAndSettle();
    expect(find.text('102'), findsOneWidget);
  });

  testWidgets('精简档：只交叉淡化，时长 ×0.6', (t) async {
    await t.pumpWidget(_app(MuseMotionLevel.reduced, 120));
    await t.pumpWidget(_app(MuseMotionLevel.reduced, 135));
    await t.pump();
    final odo = find.byType(MuseOdometer);
    expect(find.descendant(of: odo, matching: find.byType(FractionalTranslation)), findsNothing);
    expect(find.descendant(of: odo, matching: find.byType(Opacity)), findsWidgets);
    await t.pump(const Duration(milliseconds: 145));
    await t.pump();
    expect(MuseOdometer.debugRolling, 0);
    expect(find.text('135'), findsOneWidget);
  });

  for (final c in [(MuseMotionLevel.off, false), (MuseMotionLevel.standard, true)]) {
    testWidgets('关闭档 / 系统移除动画（${c.$1.name}, disable=${c.$2}）：直接换，无帧', (t) async {
      await t.pumpWidget(_app(c.$1, 120, disable: c.$2));
      await t.pumpWidget(_app(c.$1, 80, disable: c.$2));
      expect(find.text('80'), findsOneWidget);
      expect(_digit(0), findsNothing);
      expect(MuseOdometer.debugRolling, 0);
      await t.pump();
      expect(t.binding.hasScheduledFrame, isFalse);
    });
  }

  testWidgets('读屏只读整个数', (t) async {
    final h = t.ensureSemantics();
    await t.pumpWidget(_app(MuseMotionLevel.standard, 88));
    await t.pumpWidget(_app(MuseMotionLevel.standard, 91));
    await t.pump();
    expect(find.bySemanticsLabel('91'), findsOneWidget);
    await t.pumpAndSettle();
    h.dispose();
  });
}
