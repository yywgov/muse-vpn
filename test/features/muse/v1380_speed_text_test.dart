// 穿云 1.38.0：测网速失败只写中文标题，不把英文异常原文塞进行里；文字行最多 3 行。
// Part of 穿云 (GPLv3).

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/logic/error_text.dart';

void main() {
  test('测网速失败文字不含英文异常原文', () {
    final t = museErrorText(const SocketException('Connection refused: 127.0.0.1')).title;
    expect(museNeedsChinese(t), isFalse);
    expect(t, isNotEmpty);
  });

  test('测网速行源码：失败用中文标题、限 3 行', () {
    final s = File('lib/features/muse/nodes/node_dialogs.dart').readAsStringSync();
    expect(s.contains(r"测网速失败：$e"), isFalse);
    expect(s.contains('museErrorText(e).title'), isTrue);
    expect(s.contains('maxLines: 3'), isTrue);
  });
}
