// 穿云 1.26.0：节点页卡片底边「延迟刻度条」、节点行延迟圆点；版本号、更新说明、CHANGELOG.md。
// Part of 穿云 (GPLv3).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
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

// 1.35.0：节点卡按内容定高（ConsumerStatefulWidget，需要 ProviderScope）
Widget _card(OutboundInfo n, {bool selected = false}) => ProviderScope(
  child: MaterialApp(
    home: Scaffold(
      body: Align(alignment: Alignment.topLeft, child: SizedBox(width: 170, child: MuseNodeCard(proxy: n, since: null, selected: selected, onTap: () {}))),
    ),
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

  // 1.35.0 需求 3：卡片正面去掉底部刻度条，只留 国旗+国家、节点名、实时延迟；延迟快慢改由翻牌格前的彩色圆点表达
  // （绿=低、橙=中、红=高），未测 / 超时没有翻牌格。等价断言：刻度条不在，测过的节点有圆点 + 翻牌延迟
  testWidgets('卡片：测过的节点底边有刻度条，宽度因子随延迟；未测 / 超时没有', (t) async {
    await t.pumpWidget(_card(_node(180)));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('node_meter_track')), findsNothing);
    expect(find.byKey(const ValueKey('node_card_dot')), findsOneWidget);
    expect(find.byKey(const ValueKey('node_card_delay')), findsOneWidget);
    await t.pumpWidget(_card(_node(0)));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('node_meter_track')), findsNothing);
    expect(find.byKey(const ValueKey('node_card_delay')), findsNothing);
    await t.pumpWidget(_card(OutboundInfo(tag: 't', tagDisplay: '超时节点', type: 'vless', urlTestDelay: 65535, urlTestTime: Timestamp.fromDateTime(DateTime.now()))));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('node_meter_track')), findsNothing);
    expect(find.byKey(const ValueKey('node_card_delay')), findsNothing);
    expect(find.text('超时'), findsOneWidget);
    expect(t.takeException(), isNull);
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

  test('1.26.0 更新说明仍在：更新说明最新一条写延迟刻度条；CHANGELOG.md 2026-12-12', () {
    final keys = museChangelog.keys.toList();
    expect(keys.indexOf('1.26.0'), keys.indexOf('1.25.2') - 1);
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
