// 穿云 1.29.0 动效统一：令牌 + 源码守卫（界面里不再散落原始时长/系统曲线）。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/glass/muse_glass.dart';
import 'package:hiddify/features/muse/widget/muse_motion.dart';
import 'package:hiddify/features/muse/widget/muse_sheet_route.dart';

void main() {
  test('令牌：展开 300ms、玻璃淡回 120ms、滚动 360ms', () {
    expect(MuseMotion.expand, const Duration(milliseconds: 300));
    expect(MuseMotion.glassFade, const Duration(milliseconds: 120));
    expect(MuseMenuGrow.close, const Duration(milliseconds: 120));
    expect(MuseMotion.scroll, const Duration(milliseconds: 360));
  });

  test('弹层甩动阈值 400 dp/s', () {
    expect(MuseSheetDrag.closeVelocity, 400);
    expect(MuseSheetDrag.shouldClose(offset: 0, height: 600, velocity: 401), isTrue);
    expect(MuseSheetDrag.shouldClose(offset: 300, height: 600, velocity: -401), isFalse);
  });

  test('界面文件不再用系统曲线 / 原始时长做展开、切换、滚动', () {
    const files = [
      'lib/features/profile/widget/profile_tile.dart',
      'lib/features/profile/add/add_profile_modal.dart',
      'lib/features/profile/details/profile_details_page.dart',
      'lib/features/route_rules/widget/setting_detail_chips.dart',
      'lib/features/app_based_routing/overview/app_list_page.dart',
      'lib/features/muse/nodes/node_rows.dart',
      'lib/features/muse/nodes/node_bits.dart',
    ];
    for (final f in files) {
      final s = File(f).readAsStringSync();
      expect(RegExp(r'Curves\.ease\w*').hasMatch(s), isFalse, reason: f);
      expect(RegExp(r'duration: const Duration\(milliseconds').hasMatch(s), isFalse, reason: f);
    }
  });
}
