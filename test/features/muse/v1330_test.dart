// 穿云 1.33.0：设置首页图标块 + 错峰入场（源码契约）。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final src = File('lib/features/settings/overview/settings_page.dart').readAsStringSync();
  test('行图标用主题色淡底图标块', () {
    expect(src, contains('class MuseIconBadge'));
    expect(RegExp('leading: const MuseIconBadge').allMatches(src).length, greaterThanOrEqualTo(10));
    expect(src, isNot(contains('leading: const Icon(')));
  });
  test('搜索框与四个分组错峰入场', () {
    expect(src, contains(RegExp(r'MuseStagger\(\s*index: 0,'))); 
    for (final i in [1, 2, 3, 4]) {
      expect(src, contains('index: $i,'));
    }
  });
  test('无循环动画', () {
    expect(src, isNot(contains('.repeat(')));
  });
}
