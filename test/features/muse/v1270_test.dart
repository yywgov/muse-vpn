// 穿云 1.27.0 - 订阅页改版：正在使用的订阅为大卡，其余归入「其他订阅」。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final src = File('lib/features/muse/nodes/subs_sheet.dart').readAsStringSync();
  test('当前订阅大卡与其他订阅分组', () {
    expect(src, contains("ValueKey('subs_current_card')"));
    expect(src, contains("'其他订阅'"));
    expect(src, contains('featured: true'));
    expect(src, contains("ValueKey('subs_current_left')"));
    expect(src, contains('featured ? MuseSpace.s8 : MuseSpace.s4'));
  });
  test('每个订阅行仍保留 subs_row_ 键，且不加动画', () {
    expect(src, contains("ValueKey('subs_row_\${current.id}')"));
    expect(src, contains("ValueKey('subs_row_\${others[i].id}')"));
    expect(src, isNot(contains('repeat(')));
  });
  test('版本 1.27.0+236，更新说明与 CHANGELOG 同步', () {
    expect(File('pubspec.yaml').readAsStringSync(), contains('version: 1.27.0+236'));
    expect(File('lib/features/muse/data/changelog.dart').readAsStringSync(), contains("'1.27.0'"));
    expect(File('CHANGELOG.md').readAsStringSync(), contains('### 1.27.0 - 2026-12-13'));
  });
}
