import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('1.41 关闭按钮带朗读/悬停文字', () {
    for (final p in [
      'lib/features/profile/add/add_profile_modal.dart',
      'lib/features/common/qr_code_scanner_screen.dart',
    ]) {
      final s = File(p).readAsStringSync();
      final i = s.indexOf('IconButton(\n', s.indexOf('class '));
      expect(s.contains("tooltip: museZh('关闭')"), isTrue, reason: p);
      expect(i, greaterThan(0));
    }
  });
}
