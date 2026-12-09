// 穿云 1.23.0 第 2 段：P24 弹窗——标题 20/26、600；删除等危险操作危险色实底、「取消」中性；浅色遮罩 0x33。文案不动。
// Part of 穿云 (GPLv3).

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/core/router/dialog/widgets/confirmation_dialog.dart';
import 'package:hiddify/core/theme/app_theme.dart';
import 'package:hiddify/core/theme/app_theme_mode.dart';
import 'package:hiddify/features/muse/settings/more_settings.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_color.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

ThemeData _theme(Brightness b) {
  final t = AppTheme(b == Brightness.dark ? AppThemeMode.dark : AppThemeMode.light, '');
  return b == Brightness.dark ? t.darkTheme(null) : t.lightTheme(null);
}

void main() {
  test('浅色遮罩 0x52 → 0x33（弹窗与底部弹层）；深色仍默认', () {
    expect(museLightScrim, const Color(0x33000000));
    final light = _theme(Brightness.light);
    expect(light.dialogTheme.barrierColor, const Color(0x33000000));
    expect(light.bottomSheetTheme.modalBarrierColor, const Color(0x33000000));
    expect(_theme(Brightness.dark).dialogTheme.barrierColor, isNull);
  });

  for (final b in Brightness.values) {
    test('弹窗标题 20/26、字重 600、正文色（$b）', () {
      final th = _theme(b);
      final style = th.dialogTheme.titleTextStyle!;
      expect(style.fontSize, 20);
      expect(style.fontSize! * style.height!, closeTo(26, 0.01));
      expect(style.fontWeight, FontWeight.w600);
      expect(style.color, th.colorScheme.onSurface);
      expect(MuseDialogType.titleSize, 20);
      expect(MuseDialogType.titleHeight, 26);
    });
  }

  test('危险实底白字 ≥ 4.5:1（深浅色同一色）', () {
    expect(museContrast(const Color(0xFFFFFFFF), museDangerFill), greaterThanOrEqualTo(4.5));
    for (final b in Brightness.values) {
      expect(_theme(b).colorScheme.dangerFill, museDangerFill);
    }
  });

  for (final b in Brightness.values) {
    testWidgets('museConfirm(destructive)：确认按钮危险色实底白字、「取消」正文色；默认仍是普通实底（$b）', (t) async {
      final results = <bool>[];
      await t.pumpWidget(
        MaterialApp(
          theme: _theme(b),
          home: Builder(
            builder: (ctx) => Column(
              children: [
                TextButton(
                  onPressed: () async => results.add(await museConfirm(ctx, title: '删除订阅', message: '确定删除？', okText: '删除', destructive: true)),
                  child: const Text('危险'),
                ),
                TextButton(
                  onPressed: () async => results.add(await museConfirm(ctx, title: '写入', message: '写入？')),
                  child: const Text('普通'),
                ),
              ],
            ),
          ),
        ),
      );
      await t.tap(find.text('危险'));
      await t.pumpAndSettle();
      final ctx = t.element(find.byKey(const ValueKey('confirm_danger')));
      final ok = t.widget<FilledButton>(find.byKey(const ValueKey('confirm_danger')));
      expect(ok.style!.backgroundColor!.resolve({}), museDangerFill);
      expect(ok.style!.foregroundColor!.resolve({}), const Color(0xFFFFFFFF));
      final cancel = t.widget<TextButton>(find.byKey(const ValueKey('confirm_cancel')));
      expect(cancel.style!.foregroundColor!.resolve({}), Theme.of(ctx).colorScheme.onSurface);
      // 标题用主题的 20/26、600
      final title = t.widget<RichText>(find.descendant(of: find.byType(AlertDialog), matching: find.byType(RichText)).first);
      expect(title.text.style?.fontSize, 20);
      expect(title.text.style?.fontWeight, FontWeight.w600);
      expect(find.text('删除'), findsOneWidget, reason: '文案不动');
      await t.tap(find.byKey(const ValueKey('confirm_danger')));
      await t.pumpAndSettle();
      expect(results, [true]);

      await t.tap(find.text('普通'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('confirm_danger')), findsNothing);
      expect(t.widget<FilledButton>(find.byKey(const ValueKey('confirm_ok'))).style, isNull);
      await t.tap(find.byKey(const ValueKey('confirm_cancel')));
      await t.pumpAndSettle();
      expect(results, [true, false]);
    });
  }

  testWidgets('通用确认弹窗 ConfirmationDialog(destructive)：危险实底 + 中性取消；不传时两个文字按钮', (t) async {
    SharedPreferences.setMockInitialValues({});
    final sp = await SharedPreferences.getInstance();
    final c = ProviderContainer(overrides: [sharedPreferencesProvider.overrideWith((ref) async => sp)]);
    addTearDown(c.dispose);
    await t.runAsync(() => c.read(sharedPreferencesProvider.future));
    await t.runAsync(() => c.read(translationsProvider.future));
    Future<void> pump(bool destructive) => t.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: _theme(Brightness.light),
          home: Scaffold(body: ConfirmationDialog(title: '删除订阅', message: '确定删除？', destructive: destructive)),
        ),
      ),
    );
    await pump(true);
    expect(t.widget<FilledButton>(find.byKey(const ValueKey('confirm_danger'))).style!.backgroundColor!.resolve({}), museDangerFill);
    expect(find.byKey(const ValueKey('confirm_ok')), findsNothing);
    await pump(false);
    expect(find.byKey(const ValueKey('confirm_danger')), findsNothing);
    expect(find.byKey(const ValueKey('confirm_ok')), findsOneWidget);
  });

  test('删除订阅、删除规则、关闭全部连接、屏蔽主机都走危险样式', () {
    expect(File('lib/features/profile/widget/profile_tile.dart').readAsStringSync(), contains('destructive: true'));
    expect(File('lib/features/route_rules/widget/rule_tile.dart').readAsStringSync(), contains('destructive: true'));
    final conn = File('lib/features/muse/connections/connections_page.dart').readAsStringSync();
    expect('museDangerFilledStyle()'.allMatches(conn).length, 2);
    expect(conn, isNot(contains('backgroundColor: scheme.destructive')));
  });
}
