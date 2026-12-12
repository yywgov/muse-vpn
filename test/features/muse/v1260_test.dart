// 穿云 1.26.0：节点页卡片底边「延迟刻度条」、节点行延迟圆点；版本号、更新说明、CHANGELOG.md。
// Part of 穿云 (GPLv3).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/data/changelog.dart';
import 'package:hiddify/features/muse/logic/latency.dart';
import 'package:hiddify/features/muse/nodes/node_list.dart';
import 'package:hiddify/hiddifycore/generated/google/protobuf/timestamp.pb.dart';
import 'package:hiddify/hiddifycore/generated/v2/hcore/hcore.pb.dart';

String _src(String p) => File(p).readAsStringSync();

OutboundInfo _node(int delay) => OutboundInfo(
  tag: 'x$delay',
  tagDisplay: '🇺🇸 节点$delay',
  type: 'hysteria2',
  urlTestDelay: delay,
  urlTestTime: delay == 0 ? null : Timestamp.fromDateTime(DateTime.now()),
);

Widget _card(OutboundInfo n, {bool selected = false}) => MaterialApp(
  home: Scaffold(
    body: SizedBox(width: 170, height: museNodeCardExtentA((v) => v), child: MuseNodeCard(proxy: n, since: null, selected: selected, onTap: () {})),
  ),
);

Widget _row(OutboundInfo n) => MaterialApp(
  home: Scaffold(body: MuseNodeRow(proxy: n, since: null, nodeCount: 1, selected: false, onTap: () {})),
);

void main() {
  test('museLatencyMeter：越快越长，下限 0.08，未测 / 超时 = 0', () {
    expect(museLatencyMeter(0), 0);
    expect(museLatencyMeter(65535), 0);
    expect(museLatencyMeter(-1), 0);
    expect(museLatencyMeter(90), closeTo(0.9, 1e-9));
    expect(museLatencyMeter(450), closeTo(0.5, 1e-9));
    expect(museLatencyMeter(2000), 0.08);
    expect(museLatencyMeter(30), greaterThan(museLatencyMeter(300)));
  });

  testWidgets('卡片：测过的节点底边有刻度条，宽度因子随延迟；未测 / 超时没有', (t) async {
    await t.pumpWidget(_card(_node(180)));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('node_meter_track')), findsOneWidget);
    final box = t.widget<FractionallySizedBox>(find.descendant(of: find.byKey(const ValueKey('node_meter_track')), matching: find.byType(FractionallySizedBox)));
    expect(box.widthFactor, closeTo(0.8, 1e-9));
    await t.pumpWidget(_card(_node(0)));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('node_meter_track')), findsNothing);
    await t.pumpWidget(_card(OutboundInfo(tag: 't', tagDisplay: '超时节点', type: 'vless', urlTestDelay: 65535, urlTestTime: Timestamp.fromDateTime(DateTime.now()))));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('node_meter_track')), findsNothing);
  });

  testWidgets('节点行：有延迟时数字前有灯色圆点，未测没有；大字号不溢出', (t) async {
    await t.pumpWidget(_row(_node(120)));
    expect(find.byKey(const ValueKey('node_delay_dot')), findsOneWidget);
    await t.pumpWidget(_row(_node(0)));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('node_delay_dot')), findsNothing);
    await t.pumpWidget(MediaQuery(data: const MediaQueryData(textScaler: TextScaler.linear(2)), child: _row(_node(1234))));
    expect(t.takeException(), isNull);
  });

  test('版本 1.26.0+235：更新说明最新一条写延迟刻度条；CHANGELOG.md 2026-12-12', () {
    expect(_src('pubspec.yaml'), contains('version: 1.26.0+235'));
    final keys = museChangelog.keys.toList();
    expect(keys.first, '1.26.0');
    expect(keys[1], '1.25.2');
    final all = museChangelog['1.26.0']!.join();
    expect(all, contains('延迟刻度条'));
    for (final w in ['Clash', 'FlClash', 'Hiddify', 'hiddify', 'mihomo', 'sing-box', 'v2ray']) {
      expect(all.contains(w), isFalse, reason: w);
    }
    final md = _src('CHANGELOG.md');
    expect(md, contains('### 1.26.0 - 2026-12-12'));
    expect(md.indexOf('### 1.26.0'), lessThan(md.indexOf('### 1.25.2')));
  });
}
