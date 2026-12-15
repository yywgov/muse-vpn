// 穿云 1.32.0：流量页「实时」统计卡主次 + 错峰 + 滑块分段（源码契约）。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final src = File('lib/features/muse/connections/connections_page.dart').readAsStringSync();
  test('统计卡：下载大号，其余小一档', () {
    expect(src, contains("ValueKey('conn_summary_down')"));
    expect(src, contains('MuseTextLevel.title'));
    expect(src, contains('FontFeature.tabularFigures()'));
  });
  test('三块错峰入场，分段用 MuseSegmented', () {
    expect(src, contains('MuseStagger(index: 0'));
    expect(src, contains('MuseStagger(\n                  index: 1'));
    expect(src, contains('MuseSegmented<int>'));
    expect(src, isNot(contains('SegmentedButton<int>')));
  });
  test('无循环动画', () {
    expect(src, isNot(contains('.repeat(')));
  });
}
