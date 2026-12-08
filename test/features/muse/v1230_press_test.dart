// 穿云 1.23.0 第 1 段：N19 按压反馈。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/theme/app_theme.dart';
import 'package:hiddify/core/theme/app_theme_mode.dart';
import 'package:hiddify/features/muse/widget/muse_card.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart';

double _scale(WidgetTester t) => t
    .widget<Transform>(find.descendant(of: find.byKey(const ValueKey('muse_card_press')), matching: find.byType(Transform)).first)
    .transform
    .entry(0, 0);

Future<void> _pump(WidgetTester t, MuseMotionLevel level, {VoidCallback? onTap}) => t.pumpWidget(
  MaterialApp(
    theme: AppTheme(AppThemeMode.light, '').lightTheme(null),
    home: MuseMotionScope(
      level: level,
      child: Scaffold(
        body: Center(
          child: SizedBox(width: 200, child: MuseCard(onTap: onTap, child: const Text('卡片'))),
        ),
      ),
    ),
  ),
);

void main() {
  test('令牌：高亮 8%、卡片 0.98', () {
    expect(MusePress.highlightAlpha, 0.08);
    expect(MusePress.cardScale, 0.98);
    expect(MusePress.down.damping, 1.0);
  });

  test('主题：按下高亮 8%，普通水波（不用着色器水波）', () {
    final th = AppTheme(AppThemeMode.light, '').lightTheme(null);
    expect(th.splashFactory, InkRipple.splashFactory);
    expect(th.highlightColor, th.colorScheme.onSurface.withValues(alpha: 0.08));
  });

  testWidgets('可点卡片：按下即缩到 0.98（约 100ms），松开弹回 1，收住后无帧；点按照常', (t) async {
    var taps = 0;
    await _pump(t, MuseMotionLevel.standard, onTap: () => taps++);
    expect(_scale(t), 1);
    final g = await t.startGesture(t.getCenter(find.byType(MuseCard)));
    await t.pump();
    await t.pump(const Duration(milliseconds: 16)); // 弹簧从这一帧开始计时
    await t.pump(const Duration(milliseconds: 16));
    expect(_scale(t), lessThan(1), reason: '按下一两帧内就在缩');
    await t.pump(const Duration(milliseconds: 120));
    expect(_scale(t), closeTo(MusePress.cardScale, 0.002));
    await g.up();
    await t.pumpAndSettle();
    expect(taps, 1);
    expect(_scale(t), 1);
    expect(t.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('关闭档不缩；不可点的卡片没有按压层', (t) async {
    await _pump(t, MuseMotionLevel.off, onTap: () {});
    expect(find.byKey(const ValueKey('muse_card_press')), findsNothing);
    await _pump(t, MuseMotionLevel.standard);
    expect(find.byKey(const ValueKey('muse_card_press')), findsNothing);
  });
}
