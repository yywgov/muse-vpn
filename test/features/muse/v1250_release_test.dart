// 穿云 1.25.0 发布：版本号、更新说明、CHANGELOG.md。
// Part of 穿云 (GPLv3).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/data/changelog.dart';

String _src(String p) => File(p).readAsStringSync();

void main() {
  test('版本 1.25.0+232：更新说明最新一条、7 条中文、写看得见的变化；CHANGELOG.md 2026-12-11', () {
    expect(_src('pubspec.yaml'), contains('version: 1.25.0+232'));
    final keys = museChangelog.keys.toList();
    expect(keys.first, '1.25.0');
    expect(keys[1], '1.24.0');
    final lines = museChangelog['1.25.0']!;
    expect(lines, hasLength(7));
    final all = lines.join();
    for (final w in ['浅色', '纯黑', '暖纸', '细线', '航图', '动效', '备份与恢复', '四组', '测网速', '首包', '安卓图标恢复上一版样式，并改为透明无底板']) {
      expect(all, contains(w), reason: w);
    }
    for (final w in ['Clash', 'FlClash', 'Hiddify', 'hiddify', 'mihomo', 'sing-box', 'v2ray', 'ms']) {
      expect(all.contains(w), isFalse, reason: w);
    }
    final md = _src('CHANGELOG.md');
    expect(md, contains('### 1.25.0 - 2026-12-11'));
    expect(md.indexOf('### 1.25.0'), lessThan(md.indexOf('### 1.24.0')));
  });
}
