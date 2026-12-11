// 穿云 1.25.2 发布：发布 1.25.1 的安卓图标黑底修复；Windows CI 补 unzip；版本号、更新说明、CHANGELOG.md。
// Part of 穿云 (GPLv3).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/data/changelog.dart';

String _src(String p) => File(p).readAsStringSync();

void main() {
  test('版本 1.25.2+234：更新说明最新一条写图标黑底修复（含 1.25.1）；CHANGELOG.md 2026-12-12', () {
    expect(_src('pubspec.yaml'), contains('version: 1.25.2+234'));
    final keys = museChangelog.keys.toList();
    expect(keys.first, '1.25.2');
    expect(keys[1], '1.25.0');
    final all = museChangelog['1.25.2']!.join();
    expect(all, contains('修复安卓桌面图标出现黑色底板'));
    expect(all, contains('仍会自己加一层底'));
    for (final w in ['Clash', 'FlClash', 'Hiddify', 'hiddify', 'mihomo', 'sing-box', 'v2ray', 'unzip', 'CI']) {
      expect(all.contains(w), isFalse, reason: w);
    }
    final md = _src('CHANGELOG.md');
    expect(md, contains('### 1.25.2 - 2026-12-12'));
    expect(md.indexOf('### 1.25.2'), lessThan(md.indexOf('### 1.25.1')));
    expect(md.indexOf('### 1.25.1'), lessThan(md.indexOf('### 1.25.0')));
    expect(md.substring(md.indexOf('### 1.25.2'), md.indexOf('### 1.25.1')), contains('未发布'));
  });

  test('Windows 工作流：flutter-action 之前保证 unzip 可用，且用回 SDK 缓存', () {
    final wf = _src('.github/workflows/muse-windows.yml');
    final lines = wf.split('\n');
    final win = wf.indexOf('\n  windows:\n');
    expect(win, greaterThan(0));
    final body = wf.substring(win);
    final ensure = body.indexOf('name: Ensure unzip');
    final action = body.indexOf('subosito/flutter-action');
    expect(ensure, greaterThan(0));
    expect(ensure, lessThan(action));
    final step = body.substring(ensure, action);
    expect(step, contains(r'C:\Program Files\Git\usr\bin'));
    expect(step, contains(r'$env:GITHUB_PATH'));
    expect(step, contains('choco install unzip'));
    expect(step, contains('unzip -v'));
    expect(step, contains('command -v unzip'));
    // 每处 flutter-action 都开着缓存（强制不走缓存只在分支验证时临时用过）
    final caches = lines.where((l) => l.trim().startsWith('cache:')).map((l) => l.trim()).toList();
    expect(caches, isNotEmpty);
    expect(caches.every((c) => c == 'cache: true'), isTrue, reason: '$caches');
  });
}
