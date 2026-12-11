// 穿云 1.25.0 发布：版本号、更新说明、CHANGELOG.md。
// Part of 穿云 (GPLv3).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/data/changelog.dart';

String _src(String p) => File(p).readAsStringSync();

void main() {
  // 1.25.1 起放宽：版本号与最新一条交给更新的发布测试，这里只检查 1.25.0 那一条还在且在 1.24.0 之前
  test('1.25.0 的更新说明：7 条中文、写看得见的变化；CHANGELOG.md 2026-12-11', () {
    final keys = museChangelog.keys.toList();
    expect(keys.indexOf('1.25.0'), greaterThanOrEqualTo(0));
    expect(keys.indexOf('1.24.0'), keys.indexOf('1.25.0') + 1);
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
