// 穿云 1.25.1 发布：修复安卓桌面图标黑底；版本号、更新说明、CHANGELOG.md。
// Part of 穿云 (GPLv3).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/data/changelog.dart';

String _src(String p) => File(p).readAsStringSync();

void main() {
  test('版本 1.25.1+233：更新说明最新一条写图标黑底修复；CHANGELOG.md 2026-12-12', () {
    expect(_src('pubspec.yaml'), contains('version: 1.25.1+233'));
    final keys = museChangelog.keys.toList();
    expect(keys.first, '1.25.1');
    expect(keys[1], '1.25.0');
    final all = museChangelog['1.25.1']!.join();
    expect(all, contains('修复安卓桌面图标出现黑色底板'));
    for (final w in ['Clash', 'FlClash', 'Hiddify', 'hiddify', 'mihomo', 'sing-box', 'v2ray']) {
      expect(all.contains(w), isFalse, reason: w);
    }
    final md = _src('CHANGELOG.md');
    expect(md, contains('### 1.25.1 - 2026-12-12'));
    expect(md.indexOf('### 1.25.1'), lessThan(md.indexOf('### 1.25.0')));
  });

  test('安卓启动图标不用自适应图标，清单指向透明 webp', () {
    const res = 'android/app/src/main/res';
    expect(Directory('$res/mipmap-anydpi-v26').existsSync() && Directory('$res/mipmap-anydpi-v26').listSync().isNotEmpty, isFalse);
    final m = _src('android/app/src/main/AndroidManifest.xml');
    expect(m, contains('android:icon="@mipmap/ic_launcher"'));
    expect(m, contains('android:roundIcon="@mipmap/ic_launcher_round"'));
    for (final dpi in ['mdpi', 'hdpi', 'xhdpi', 'xxhdpi', 'xxxhdpi']) {
      for (final f in ['ic_launcher.webp', 'ic_launcher_round.webp']) {
        expect(File('$res/mipmap-$dpi/$f').existsSync(), isTrue, reason: '$dpi/$f');
      }
    }
    expect(_src('pubspec.yaml').contains('adaptive_icon'), isFalse);
    expect(_src('tool/gen_icons.py'), contains('NO adaptive icon'));
  });
}
