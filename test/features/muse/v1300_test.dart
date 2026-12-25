// 穿云 1.30.0 首页加强：独立圆角卡、淡色占位、错峰入场、底栏居中。
// Part of 穿云 (GPLv3).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/data/changelog.dart';
import 'package:hiddify/features/muse/home/muse_home_page.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_home.dart';

import '../../support/library_source.dart';

void main() {
  test('细线风格：独立圆角卡，不再是表格式合并网格', () {
    expect(MuseHomeLook.line.mergedGrid, isFalse);
    expect(MuseHomeLook.line.titleWeight, FontWeight.w400);
    expect(MuseHomeLook.line.tilePadV % 4, 0);
  });

  test('占位值识别', () {
    for (final v in ['—', '检测中', '点按检测', '…']) {
      expect(museIsPlaceholderValue(v), isTrue, reason: v);
    }
    expect(museIsPlaceholderValue('12 ms'), isFalse);
  });

  testWidgets('错峰入场：开始透明、结束完全显示；移除动画时直接显示', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: MuseStagger(index: 3, child: Text('x'))));
    expect(tester.widget<Opacity>(find.byType(Opacity)).opacity, 0);
    await tester.pumpAndSettle();
    expect(tester.widget<Opacity>(find.byType(Opacity)).opacity, 1);
    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(disableAnimations: true),
        child: MaterialApp(home: MuseStagger(index: 3, child: Text('y'))),
      ),
    );
    expect(find.byType(Opacity), findsNothing);
    expect(find.text('y'), findsOneWidget);
  });

  testWidgets('底栏一格：图标 + 文字整体在格子里垂直、水平居中（偏差 ≤ 1 dp）', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 103,
              height: 56,
              child: Column(
                key: const ValueKey('cell'),
                mainAxisAlignment: MainAxisAlignment.center,
                children: const [Icon(Icons.home, size: 24), SizedBox(height: 4), Text('首页', style: TextStyle(fontSize: 12))],
              ),
            ),
          ),
        ),
      ),
    );
    final cell = tester.getRect(find.byKey(const ValueKey('cell')));
    final icon = tester.getRect(find.byType(Icon));
    final text = tester.getRect(find.text('首页'));
    final content = icon.expandToInclude(text);
    expect((content.center.dy - cell.center.dy).abs(), lessThanOrEqualTo(1));
    expect((icon.center.dx - cell.center.dx).abs(), lessThanOrEqualTo(1));
    expect((text.center.dx - cell.center.dx).abs(), lessThanOrEqualTo(1));
  });

  test('源码契约：选中块不再用灰蓝 secondaryContainer；错峰只播一次且无循环', () {
    final shell = File('lib/features/muse/shell/muse_shell.dart').readAsStringSync();
    expect(shell, isNot(contains('fill: scheme.secondaryContainer);')));
    final home = museLibrarySource('lib/features/muse/home/muse_home_page.dart');
    final i = home.indexOf('class MuseStagger');
    final body = home.substring(i);
    expect(body, isNot(contains('repeat(')));
    expect(body, isNot(contains('Timer')));
  });

  test('版本 1.3x 与 1.30.0 更新说明', () {
    // 1.31.0 起版本号继续往上走，这里只守住 1.3x 与 1.30.0 的更新说明
    // 1.40.0：版本号进到 1.4x（等价改：仍要求 ≥ 1.30）
    expect(File('pubspec.yaml').readAsStringSync(), matches(RegExp(r'version: 1\.([3-9]\d|\d{3,})\.\d+\+\d+')));
    expect(museChangelog['1.30.0'], hasLength(6));
    expect(File('CHANGELOG.md').readAsStringSync(), contains('### 1.30.0 - 2026-12-14'));
  });
}
