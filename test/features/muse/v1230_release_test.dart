// 穿云 1.23.0 发布：版本号、更新说明、CHANGELOG.md。
// Part of 穿云 (GPLv3).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/data/changelog.dart';

String _src(String p) => File(p).readAsStringSync();

void main() {
  test('版本 1.23.0+230：更新说明最新一条、5 条中文、CHANGELOG.md 2026-12-09', () {
    expect(_src('pubspec.yaml'), contains('version: 1.23.0+230'));
    final keys = museChangelog.keys.toList();
    expect(keys.first, '1.23.0');
    expect(keys.indexOf('1.23.0') + 1, keys.indexOf('1.22.0'));
    final lines = museChangelog['1.23.0']!;
    expect(lines, hasLength(5));
    final all = lines.join();
    for (final w in ['跟手', '打断', '触感', '三拍', '里程表', '7 档', '骨架']) {
      expect(all, contains(w), reason: w);
    }
    for (final w in ['Clash', 'FlClash', 'Hiddify', 'hiddify', 'mihomo', 'sing-box', 'ms']) {
      expect(all.contains(w), isFalse, reason: w);
    }
    final md = _src('CHANGELOG.md');
    expect(md, contains('### 1.23.0 - 2026-12-09'));
    expect(md.indexOf('### 1.23.0'), lessThan(md.indexOf('### 1.22.0')));
    expect(md, contains('版本 1.23.0+230'));
  });
}
