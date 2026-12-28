import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  appListTooltips();
  routeRuleTooltips();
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

void routeRuleTooltips() {
  test('1.41 路由规则页按钮带悬停文字', () {
    final g = File('lib/features/route_rules/overview/generic_list_page.dart').readAsStringSync();
    expect(g.contains("tooltip: museZh('清空列表')"), isTrue);
    expect(g.contains("tooltip: museZh('移除')"), isTrue);
    final r = File('lib/features/route_rules/overview/rule_page.dart').readAsStringSync();
    expect(r.contains("tooltip: museZh('保存')"), isTrue);
  });
}

void appListTooltips() {
  test('1.41 应用列表页菜单与回顶按钮带悬停文字', () {
    final s = File('lib/features/app_based_routing/overview/app_list_page.dart').readAsStringSync();
    expect(s.contains("tooltip: museZh('更多')"), isTrue);
    expect(s.contains("tooltip: museZh('回到顶部')"), isTrue);
  });
}
