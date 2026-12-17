// 穿云 1.33.0：设置首页图标块 + 错峰入场（源码契约）。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final src = File('lib/features/settings/overview/settings_page.dart').readAsStringSync();
  // 1.35.0 清爽设置（规格 §3.3）：MuseIconBadge 搬到 grouped_list.dart；设置页仍传图标块（搜索结果、旧调用方照用），
  // 但 MuseTile 把装饰性前置图标与导航行（›）的副标题都不画，只留标题 + ›
  test('行图标用主题色淡底图标块（1.35.0：列表里不画，只留标题 + ›）', () {
    final list = File('lib/features/muse/widget/grouped_list.dart').readAsStringSync();
    expect(list, contains('class MuseIconBadge'));
    expect(list, contains('bool museDecorativeLeading(Widget leading) => leading is Icon || leading is MuseIconBadge'));
    expect(list, contains('leading: _leadingOf(leading),'));
    expect(list, contains('subtitle: subtitle == null || chevron'));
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
