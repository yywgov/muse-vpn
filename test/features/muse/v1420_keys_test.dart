// 穿云 1.42.0 - 电脑版窗口内快捷键（desktop/page_keys.dart）：Ctrl/Command + 1–3 切页、Ctrl/Command + K 打开设置搜索。
// Part of 穿云 (GPLv3).

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/desktop/page_keys.dart';

void main() {
  test('Windows 用 Ctrl、Mac 用 Command；页数之外的数字不绑定', () {
    final tabs = <int>[];
    var search = 0;
    final win = museDesktopPageKeys(tabCount: 3, mac: false, onTab: tabs.add, onSearch: () => search++);
    expect(win.length, 4);
    for (final a in win.keys) {
      final s = a as SingleActivator;
      expect(s.control, isTrue);
      expect(s.meta, isFalse);
    }
    expect(win.keys.any((a) => (a as SingleActivator).trigger == LogicalKeyboardKey.digit4), isFalse);
    final mac = museDesktopPageKeys(tabCount: 3, mac: true, onTab: tabs.add, onSearch: () => search++);
    expect(mac.keys.every((a) => (a as SingleActivator).meta && !(a).control), isTrue);
    expect(museDesktopPageKeys(tabCount: 9, mac: false, onTab: tabs.add, onSearch: () {}).length, 7);
    expect(museDesktopPageKeysHint(tabCount: 3, mac: true), 'Command + 1–3 切换页面，Command + K 搜索设置');
  });

  testWidgets('按键真的触发：Ctrl+2 切到第 2 页，Ctrl+K 打开搜索', (t) async {
    final tabs = <int>[];
    var search = 0;
    await t.pumpWidget(
      MaterialApp(
        home: CallbackShortcuts(
          bindings: museDesktopPageKeys(tabCount: 3, mac: false, onTab: tabs.add, onSearch: () => search++),
          child: const Focus(autofocus: true, child: SizedBox()),
        ),
      ),
    );
    await t.pump();
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.digit2);
    await t.sendKeyEvent(LogicalKeyboardKey.keyK);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(tabs, [1]);
    expect(search, 1);
  });

  test('只在电脑版侧栏挂上；设置页接请求打开搜索', () {
    final shell = File('lib/features/muse/shell/muse_shell.dart').readAsStringSync();
    final dockAt = shell.indexOf('if (form == MuseNavForm.dock)');
    final keysAt = shell.indexOf('museDesktopPageKeys(');
    expect(keysAt, greaterThan(dockAt));
    expect(File('lib/features/settings/overview/settings_page.dart').readAsStringSync().contains('ref.listen(museSettingsSearchRequest'), isTrue);
  });
}
