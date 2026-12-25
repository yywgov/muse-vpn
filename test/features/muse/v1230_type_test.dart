// 穿云 1.23.0 第 3 段：P4 + P6 字阶合并成 7 档、中文只用 400 / 600、中文最小 13。
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/theme/app_theme.dart';
import 'package:hiddify/core/theme/app_theme_mode.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart';

void main() {
  test('7 档：字号 / 行高 / 字重与规格一致', () {
    final spec = {
      MuseTextLevel.pageTitle: (28.0, 34.0, FontWeight.w600),
      MuseTextLevel.title: (20.0, 26.0, FontWeight.w600),
      MuseTextLevel.headline: (17.0, 22.0, FontWeight.w600),
      MuseTextLevel.body: (16.0, 24.0, FontWeight.w400),
      MuseTextLevel.secondary: (14.0, 20.0, FontWeight.w400),
      // 1.35.0：最小字号上调（footnote 13/18 → 14/20，tag 11/14 → 12/16，设计规格 §1.1）
      MuseTextLevel.footnote: (14.0, 20.0, FontWeight.w400),
      // 1.40.0 全局去小字：tag 12/16 → 14/18（等价改：断言跟随新规格）
      MuseTextLevel.tag: (14.0, 18.0, FontWeight.w500),
    };
    expect(MuseTextLevel.values.toSet(), spec.keys.toSet());
    for (final e in spec.entries) {
      expect((e.key.size, e.key.lineHeight, e.key.weight), e.value, reason: e.key.name);
    }
  });

  test('中文档最小 14（1.35.0，原 13）、只用 400 / 600；只有 tag 小于 14，且是 Inter', () {
    for (final l in MuseTextLevel.values) {
      if (l == MuseTextLevel.tag) continue;
      expect(l.size, greaterThanOrEqualTo(MuseTextLevel.cjkMin), reason: l.name);
      expect([FontWeight.w400, FontWeight.w600], contains(l.weight), reason: l.name);
    }
  });

  testWidgets('tag 用 Inter；MuseType 旧样式转调到新字阶', (t) async {
    late BuildContext ctx;
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) {
      ctx = c;
      return const SizedBox();
    })));
    expect(MuseTextLevel.tag.style(ctx).fontFamily, MuseFont.family);
    expect(MuseTextLevel.body.style(ctx).fontFamily, isNull);
    // ignore: deprecated_member_use_from_same_package
    expect(MuseType.caption(ctx).fontSize, 14); // 1.35.0：13 → 14
    // ignore: deprecated_member_use_from_same_package
    expect(MuseType.body(ctx).fontSize, 16);
    // ignore: deprecated_member_use_from_same_package
    expect(MuseType.title(ctx).height, closeTo(26 / 20, 1e-9));
    // ignore: deprecated_member_use_from_same_package
    expect(MuseType.largeTitle(ctx).fontWeight, FontWeight.w600);
  });

  test('列表行与底栏引用令牌：标题 16/24、副文字与底栏标签 14（1.35.0）、未选中 400', () {
    final theme = AppTheme(AppThemeMode.light, 'MuseHei').lightTheme(null);
    expect(theme.listTileTheme.titleTextStyle!.fontSize, MuseTextLevel.body.size);
    expect(theme.listTileTheme.subtitleTextStyle!.fontSize, MuseTextLevel.footnote.size);
    final nav = theme.navigationBarTheme.labelTextStyle!;
    expect(nav.resolve({})!.fontSize, MuseTextLevel.footnote.size);
    expect(nav.resolve({})!.fontWeight, FontWeight.w400);
    expect(nav.resolve({WidgetState.selected})!.fontWeight, FontWeight.w600);
    expect(theme.navigationRailTheme.unselectedLabelTextStyle!.fontSize, MuseTextLevel.footnote.size);
  });

  test('代码里不再有中文用的 500 / 700（数字的 Inter 例外写在白名单）', () {
    const allowed = {
      'lib/features/muse/widget/muse_tokens.dart', // MuseType.number（Inter 数字 700）
      'lib/features/muse/home/tile_grid.dart', // 1.35.2 #8 自 muse_home_page.dart 拆出：协议标签、延迟数字、单位（Inter）
      'lib/features/muse/widget/muse_split_flap.dart', // 1.35.0 翻页钟数字（Inter 700 等宽，设计规格 §1.1）
    };
    final hits = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      if (allowed.contains(f.path)) continue;
      final src = f.readAsStringSync();
      if (src.contains('FontWeight.w500') || src.contains('FontWeight.w700')) hits.add(f.path);
    }
    expect(hits, isEmpty);
  });
}
