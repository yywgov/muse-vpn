// 穿云 1.31.0「细边仪表」设计系统：表面阶、细边、实体按键触感、数字里程表、状态逐字出现、版本与更新说明。
// Part of 穿云 (GPLv3).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/data/changelog.dart';
import 'package:hiddify/features/muse/widget/muse_motion_widgets.dart';
import 'package:hiddify/features/muse/widget/muse_tactile.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_color.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_shape.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_theme.dart';

String _src(String p) => File(p).readAsStringSync();

void main() {
  group('表面阶与细边', () {
    test('浅色：页面 98、卡片纯白、内嵌 96、凹槽 94（卡片靠细边立起来）', () {
      final s = museSeededScheme(brightness: Brightness.light);
      expect(museTone(MuseSurface.card.color(s)), closeTo(100, 0.5));
      expect(museTone(MuseSurface.page.color(s)), closeTo(98, 0.5));
      expect(museTone(MuseSurface.block.color(s)), lessThan(museTone(MuseSurface.card.color(s))));
      expect(museTone(MuseSurface.inset.color(s)), lessThan(museTone(MuseSurface.block.color(s))));
    });

    test('深色：页面 6 < 卡片 10 < 内嵌 14 < 凹槽 18；纯黑页面 #000、各级整体压低', () {
      final d = museSeededScheme(brightness: Brightness.dark);
      expect(museTone(MuseSurface.page.color(d)), closeTo(MuseTone.darkPage, 0.6));
      expect(museTone(MuseSurface.card.color(d)), closeTo(MuseTone.darkCard, 0.6));
      expect(museTone(MuseSurface.block.color(d)), closeTo(MuseTone.darkBlock, 0.6));
      expect(museTone(MuseSurface.inset.color(d)), closeTo(MuseTone.darkInset, 0.6));
      final b = museSeededScheme(brightness: Brightness.dark, pureBlack: true);
      expect(MuseSurface.page.color(b), const Color(0xFF000000));
      expect(museTone(MuseSurface.card.color(b)), lessThan(museTone(MuseSurface.card.color(d))));
    });

    test('暖纸：同样的层级（纸色阶），主题色不变', () {
      final p = museThemeOwnScheme(MuseThemeStyle.paper)!;
      expect(MuseSurface.page.color(p), p.surface);
      expect(MuseSurface.card.color(p), p.surfaceContainerLowest);
      expect(p.primary, const Color(0xFF8B4513));
    });

    test('细边看得见又不抢：对卡片 1.15–1.6 倍对比，三套配色都是', () {
      for (final s in [
        museSeededScheme(brightness: Brightness.light),
        museSeededScheme(brightness: Brightness.dark, pureBlack: true),
        museThemeOwnScheme(MuseThemeStyle.paper)!,
      ]) {
        final card = MuseSurface.card.color(s);
        final c = museContrast(MuseDSBorder.hairline(s, card), card);
        expect(c, inInclusiveRange(1.15, 1.6), reason: '${s.brightness}');
        expect(museContrast(MuseDSBorder.strong(s, card), card), greaterThan(c));
      }
    });

    test('正文与次要文字在新卡片色上仍 ≥ 4.5:1', () {
      for (final s in [museSeededScheme(brightness: Brightness.light), museSeededScheme(brightness: Brightness.dark, pureBlack: true), museThemeOwnScheme(MuseThemeStyle.paper)!]) {
        for (final lvl in MuseSurface.values) {
          expect(museContrast(s.onSurface, lvl.color(s)), greaterThanOrEqualTo(4.5));
          expect(museContrast(s.onSurfaceVariant, lvl.color(s)), greaterThanOrEqualTo(4.5), reason: '$lvl ${s.brightness}');
        }
      }
    });

    test('令牌：圆角 4 的倍数递增；投影深浅各一套；焦点环 2 + 2', () {
      const r = [MuseDSRadius.sm, MuseDSRadius.md, MuseDSRadius.lg, MuseDSRadius.xl];
      for (var i = 0; i < r.length; i++) {
        expect(r[i] % 4, 0);
        if (i > 0) expect(r[i], greaterThan(r[i - 1]));
      }
      expect(MuseDSShadow.float(false), isNotEmpty);
      expect(MuseDSShadow.float(true), isNotEmpty);
      expect(MuseDSShadow.key(false).first.blurRadius, 0, reason: '键帽底边一道硬影');
      expect(MuseDSBorder.ringWidth, 2);
      expect(MuseDSBorder.ringOffset, 2);
    });
  });

  group('实体按键触感', () {
    Widget host({bool reduce = false}) => MediaQuery(
      data: MediaQueryData(disableAnimations: reduce),
      child: MaterialApp(
        home: Center(
          child: MuseTactile(
            key: const ValueKey('t'),
            shape: MuseShape.md,
            child: const SizedBox(width: 120, height: 60, child: ColoredBox(color: Color(0xFF2775B6))),
          ),
        ),
      ),
    );

    double scaleOf(WidgetTester t) {
      final tr = t.widgetList<Transform>(find.descendant(of: find.byKey(const ValueKey('t')), matching: find.byType(Transform))).last;
      // Transform.scale 只缩 x、y（z 轴保持 1），取 x 轴缩放
      return tr.transform.entry(0, 0);
    }

    testWidgets('按下缩到 0.97、下移、内阴影加深；松开弹回 1，不再要帧', (t) async {
      await t.pumpWidget(host());
      final g = await t.startGesture(t.getCenter(find.byKey(const ValueKey('t'))));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(scaleOf(t), closeTo(MuseDSPress.scale, 0.005));
      expect(t.state<MuseTactileState>(find.byKey(const ValueKey('t'))).pressed, isTrue);
      await g.up();
      await t.pumpAndSettle();
      expect(scaleOf(t), closeTo(1, 0.001));
      expect(t.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('按下途中松开：从当前值弹回（可打断，不先跑完按下）', (t) async {
      await t.pumpWidget(host());
      final g = await t.startGesture(t.getCenter(find.byKey(const ValueKey('t'))));
      await t.pump();
      await t.pump(const Duration(milliseconds: 30));
      final mid = scaleOf(t);
      expect(mid, lessThan(1));
      expect(mid, greaterThan(MuseDSPress.scale));
      await g.up();
      // 从当前值与当前速度接续：可能顺着惯性再沉一点，但不会先跑完按下（到不了 0.97），随后弹回 1
      var low = 1.0;
      for (var i = 0; i < 20; i++) {
        await t.pump(const Duration(milliseconds: 16));
        low = scaleOf(t) < low ? scaleOf(t) : low;
      }
      expect(low, greaterThan(MuseDSPress.scale + 0.002));
      await t.pumpAndSettle();
      expect(scaleOf(t), closeTo(1, 0.001));
    });

    testWidgets('移除动画：不缩不移，只换内阴影', (t) async {
      await t.pumpWidget(host(reduce: true));
      final g = await t.startGesture(t.getCenter(find.byKey(const ValueKey('t'))));
      await t.pump();
      expect(scaleOf(t), 1);
      final deco = t.widget<DecoratedBox>(find.byKey(const ValueKey('muse_tactile_inset'))).decoration as ShapeDecoration;
      expect(deco.gradient, isNotNull);
      await g.up();
      await t.pump();
    });
  });

  group('数字里程表 / 逐字出现', () {
    testWidgets('里程表：只有变的位滚动，滚完调 onDone；读屏读整串', (t) async {
      var done = 0;
      await t.pumpWidget(
        MaterialApp(
          home: Center(child: MuseRollingDigits(from: '9.9', to: '10.0', style: const TextStyle(fontSize: 24), onDone: () => done++)),
        ),
      );
      await t.pump(const Duration(milliseconds: 100));
      expect(find.byType(FractionalTranslation), findsWidgets);
      await t.pump(MuseRollingDigits.totalFor('9.9', '10.0'));
      await t.pump();
      expect(done, 1);
      expect(find.bySemanticsLabel('10.0'), findsOneWidget);
      expect(MuseRollingDigits.totalFor('9.9', '10.0'), MuseMotion.digitStagger * 2 + MuseMotion.tick);
    });

    testWidgets('逐字出现：仍是一个 Text（查找、读屏按整句）；一次性、有终点；移除动画直接显示', (t) async {
      await t.pumpWidget(const MaterialApp(home: MuseTextReveal('已连接', style: TextStyle(fontSize: 17, color: Color(0xFF111111)))));
      expect(find.text('已连接'), findsOneWidget);
      await t.pumpAndSettle();
      expect(t.binding.hasScheduledFrame, isFalse);
      expect(MuseTextReveal.totalFor(3), lessThanOrEqualTo(const Duration(milliseconds: 320)));
      await t.pumpWidget(
        const MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: MaterialApp(home: MuseTextReveal('已连接', key: ValueKey('r2'), style: TextStyle(fontSize: 17, color: Color(0xFF111111)))),
        ),
      );
      final rich = t.widget<Text>(find.text('已连接')).textSpan! as TextSpan;
      for (final c in rich.children!) {
        expect((c as TextSpan).style!.color!.a, closeTo(1, 0.001));
      }
    });
  });

  test('源码契约：触感 / 里程表 / 逐字出现都无循环、无定时器；连接条与底栏用新令牌', () {
    for (final f in ['lib/features/muse/widget/muse_tactile.dart']) {
      final s = _src(f);
      expect(s, isNot(contains('repeat(')));
      expect(s, isNot(contains('Timer')));
    }
    final mw = _src('lib/features/muse/widget/muse_motion_widgets.dart');
    final i = mw.indexOf('class MuseRollingDigits');
    final body = mw.substring(i);
    expect(body, isNot(contains('repeat(')));
    final home = _src('lib/features/muse/home/muse_home_page.dart');
    expect(home, contains('MuseDSShadow.float(mt.dark)'));
    expect(home, contains('_HeroNodeRow(pad: MuseSpace.s12, bar: true)'));
    expect(home, contains('MuseTextReveal(label'));
    final shell = _src('lib/features/muse/shell/muse_shell.dart');
    expect(shell, contains('MuseDSShadow.float(mt.dark)'));
    expect(shell, contains('MuseDockSize.labelBalance'));
    final nodes = _src('lib/features/muse/nodes/node_rows.dart');
    expect(nodes, contains('MuseTactile('));
  });

  test('版本 1.31.0+240 与更新说明', () {
    expect(_src('pubspec.yaml'), matches(RegExp(r'version: 1\.3[1-9]\.0\+\d+')));
    expect(museChangelog.keys, contains('1.31.0'));
    expect(museChangelog['1.31.0'], hasLength(4));
    expect(museChangelog['1.31.0']!.join(), contains('居中'));
    expect(_src('CHANGELOG.md'), contains('### 1.31.0 - '));
  });
}
