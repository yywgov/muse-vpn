// 穿云 1.23.0 第 2 段：P13 浮层投影与发丝边、P23 浮层更透（菜单 / 弹层与警告弹窗两套参数，按真实背景算 4.5:1）。
// Part of 穿云 (GPLv3).

import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/glass/muse_glass.dart';
import 'package:hiddify/features/muse/widget/muse_sheet.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_color.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_glass.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_theme.dart';

ThemeData _theme(Brightness b) => ThemeData(colorScheme: museSeededScheme(brightness: b));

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
  for (final s in MuseThemeStyle.values) {
    final own = museThemeOwnScheme(s);
    if (own != null) schemes[s.title] = own;
  }
  return schemes;
}

Future<void> _pumpFloats(WidgetTester t, Brightness b) async {
  await t.pumpWidget(
    MaterialApp(
      theme: _theme(b),
      home: Scaffold(
        body: Builder(
          builder: (ctx) => Column(
            children: [
              TextButton(
                onPressed: () => showMuseBottomSheet<void>(
                  context: ctx,
                  builder: (_) => const SizedBox(height: 120, child: Text('弹层内容')),
                ),
                child: const Text('弹层'),
              ),
              MuseAnchorMenu(
                items: const [MuseMenuItem(label: '复制链接')],
                builder: (c, toggle) => TextButton(onPressed: toggle, child: const Text('菜单')),
              ),
              TextButton(
                onPressed: () => showMuseDialog<void>(
                  context: ctx,
                  builder: (_) => const AlertDialog(title: Text('删除订阅'), content: Text('确定删除？')),
                ),
                child: const Text('弹窗'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

void main() {
  group('P23 浮层两套参数', () {
    test('菜单 / 弹层从 0.72 起、模糊 24；警告弹窗从 0.86 起；深浅色各一套', () {
      for (final b in Brightness.values) {
        final menu = MuseGlassTokens.floatOf(b, MuseGlassFloat.menu);
        final alert = MuseGlassTokens.floatOf(b, MuseGlassFloat.alert);
        expect(menu.tintAlpha, 0.72);
        expect(alert.tintAlpha, greaterThanOrEqualTo(0.86));
        expect(menu.blurSigma, 24);
        expect(alert.blurSigma, 24);
        expect(menu.blurSigma, greaterThan(MuseGlassTokens.of(b).blurSigma));
      }
      expect(MuseGlassTokens.floatOf(Brightness.light, MuseGlassFloat.menu), same(MuseGlassTokens.menuLight));
      expect(MuseGlassTokens.floatOf(Brightness.dark, MuseGlassFloat.alert), same(MuseGlassTokens.alertDark));
    });

    test('所有配色：浮层上的字和图标在本主题真实背景（页面底 / 卡片 / inner / 选中卡 / 主题色）上都 ≥ 4.5:1，弹窗不比菜单透', () {
      final schemes = _allSchemes();
      final bad = <String>[];
      for (final e in schemes.entries) {
        final s = e.value;
        final menu = museGlassFloatAlpha(s, MuseGlassFloat.menu);
        final alert = museGlassFloatAlpha(s, MuseGlassFloat.alert);
        expect(menu, greaterThanOrEqualTo(0.72), reason: e.key);
        expect(alert, greaterThanOrEqualTo(menu - 1e-9), reason: e.key);
        final backs = museGlassFloatBacks(s);
        expect(backs, [MuseSurface.page.color(s), MuseSurface.card.color(s), MuseSurface.block.color(s), s.secondaryContainer, s.primary]);
        for (final a in [menu, alert]) {
          if (!museGlassReadableOn(museGlassFloatTint(s), a, museGlassInk(s), backs)) bad.add('${e.key} @ $a');
        }
      }
      expect(bad, isEmpty, reason: bad.join('\n'));
      expect(schemes.length, greaterThan(200));
    });

    test('默认配色浅色：菜单比 1.22 的浮层更透；着色色不再等于卡片色', () {
      final s = museSeededScheme(brightness: Brightness.light);
      expect(museGlassFloatAlpha(s, MuseGlassFloat.menu), lessThan(museGlassTintAlpha(s)));
      expect(museGlassFloatTint(s), isNot(MuseSurface.card.color(s)));
      final d = museSeededScheme(brightness: Brightness.dark);
      // 深色：能保住强调字 4.5:1 时比卡片高一阶，否则退回卡片色
      expect([d.surfaceContainerHigh, MuseSurface.card.color(d)], contains(museGlassFloatTint(d)));
      for (final c in museGlassInk(d)) {
        final tint = museGlassFloatTint(d);
        expect(museContrast(Color.alphaBlend(c, tint), tint), greaterThanOrEqualTo(4.5));
      }
    });

    test('按配色缓存：同一配色两次结果相同', () {
      final s = museSeededScheme(brightness: Brightness.light);
      expect(museGlassFloatAlpha(s, MuseGlassFloat.menu), museGlassFloatAlpha(s, MuseGlassFloat.menu));
    });
  });

  group('P13 浮层投影与边', () {
    test('令牌：浅色两层投影 0 8 24 黑 10% + 0 1 3 黑 6%、0.5px 黑 6% 发丝边；深色无投影、1px 白 10% 描边', () {
      final light = MuseElevation.float(false);
      expect(light, hasLength(2));
      expect(light[0].offset, const Offset(0, 8));
      expect(light[0].blurRadius, 24);
      expect(light[0].color, const Color(0x1A000000));
      expect(light[1].offset, const Offset(0, 1));
      expect(light[1].blurRadius, 3);
      expect(light[1].color, const Color(0x0F000000));
      expect(MuseElevation.float(true), isEmpty);
      expect(MuseElevation.floatSide(false), const BorderSide(color: Color(0x0F000000), width: 0.5));
      expect(MuseElevation.floatSide(true), const BorderSide(color: Color(0x1AFFFFFF)));
    });

    test('投影只画在形状外面（形状中心不被压暗）；深色不画投影', () {
      ui.Image paint(bool dark) {
        final rec = ui.PictureRecorder();
        final canvas = Canvas(rec);
        final outline = Path()..addRRect(RRect.fromLTRBR(40, 40, 160, 120, const Radius.circular(16)));
        musePaintFloatShadow(canvas, outline, dark);
        return rec.endRecording().toImageSync(200, 200);
      }

      Future<int> alphaAt(ui.Image img, int x, int y) async {
        final data = (await img.toByteData())!;
        return data.getUint8((y * img.width + x) * 4 + 3);
      }

      return Future(() async {
        final light = paint(false);
        expect(await alphaAt(light, 100, 80), 0, reason: '玻璃里面不压暗');
        expect(await alphaAt(light, 100, 126), greaterThan(0), reason: '下沿外有投影');
        final dark = paint(true);
        expect(await alphaAt(dark, 100, 126), 0);
      });
    });

    for (final b in Brightness.values) {
      testWidgets('菜单、底部弹层带浮层投影与边（$b）；弹窗形状带浮层的边、着色底是警告一档', (t) async {
        await _pumpFloats(t, b);
        final dark = b == Brightness.dark;
        await t.tap(find.text('菜单'));
        await t.pumpAndSettle();
        final elev = find.descendant(of: find.byKey(const ValueKey('muse_glass_menu')), matching: find.byKey(const ValueKey('muse_float_elevation')));
        expect(elev, findsOneWidget);
        final cp = t.widget<CustomPaint>(elev);
        expect((cp.painter! as MuseFloatShadowPainter).dark, dark);
        expect((cp.foregroundPainter! as MuseFloatEdgePainter).dark, dark);
        await t.tapAt(const Offset(380, 590));
        await t.pumpAndSettle();
        expect(find.byKey(const ValueKey('muse_glass_menu')), findsNothing);

        await t.tap(find.text('弹层'));
        await t.pumpAndSettle();
        expect(find.descendant(of: find.byKey(const ValueKey('muse_glass_sheet')), matching: find.byKey(const ValueKey('muse_float_elevation'))), findsOneWidget);
        await t.tapAt(const Offset(10, 10));
        await t.pumpAndSettle();

        await t.tap(find.text('弹窗'));
        await t.pumpAndSettle();
        final s = museSeededScheme(brightness: b);
        final material = t.widget<Material>(find.descendant(of: find.byType(AlertDialog), matching: find.byType(Material)).first);
        expect(material.elevation, 0);
        expect(material.color?.a, closeTo(museGlassFloatAlpha(s, MuseGlassFloat.alert), 0.01));
        final shape = material.shape! as OutlinedBorder;
        expect(shape.side, MuseElevation.floatSide(dark));
        expect(t.takeException(), isNull);
      });
    }
  });
}
