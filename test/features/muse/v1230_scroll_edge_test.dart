// 穿云 1.23.0 第 2 段：P2 共享滚动边缘渐隐 MuseScrollEdge（顶 16、底 24），首页 / 节点 / 设置类页面用上。
// Part of 穿云 (GPLv3).

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/widget/grouped_list.dart';
import 'package:hiddify/features/muse/widget/muse_common.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_color.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_theme.dart';

ThemeData _theme(Brightness b) => ThemeData(colorScheme: museSeededScheme(brightness: b));

Future<void> _pumpList(WidgetTester t, {Brightness b = Brightness.light}) async {
  t.view.physicalSize = const Size(390, 600);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MaterialApp(
      theme: _theme(b),
      home: Scaffold(
        body: MuseScrollEdge(
          key: const ValueKey('edge'),
          child: ListView(
            children: [
              for (var i = 0; i < 40; i++)
                SizedBox(
                  height: 48,
                  child: Row(
                    children: [
                      Text('行 $i'),
                      // 内层横向滚动不影响边缘
                      Expanded(child: ListView(scrollDirection: Axis.horizontal, children: [for (var j = 0; j < 20; j++) SizedBox(width: 60, child: Text('$i-$j'))])),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

void main() {
  test('令牌：顶 16、底 24', () {
    expect(MuseScrollEdge.topExtent, 16);
    expect(MuseScrollEdge.bottomExtent, 24);
  });

  testWidgets('在顶上时只有底部渐隐；滚离顶部后顶部渐隐跟着距离出现（无动画、停手无帧）；到底时底部消失', (t) async {
    await _pumpList(t);
    final edge = t.state<MuseScrollEdgeState>(find.byKey(const ValueKey('edge')));
    final top = find.byKey(const ValueKey('muse_scroll_edge_top'));
    final bottom = find.byKey(const ValueKey('muse_scroll_edge_bottom'));
    // 初始：底部有内容 → 底部渐隐；顶部没有
    await t.pump();
    expect(edge.topOpacity, 0);
    expect(top, findsNothing);
    await t.drag(find.text('行 3'), const Offset(0, -8));
    await t.pump();
    expect(edge.topOpacity, closeTo(0.5, 0.15), reason: '离顶 8 像素 → 半透明');
    await t.drag(find.text('行 5'), const Offset(0, -200));
    await t.pumpAndSettle();
    expect(edge.topOpacity, 1);
    expect(t.binding.hasScheduledFrame, isFalse);
    expect(t.getSize(top).height, 16);
    expect(t.getRect(top).top, 0);
    expect(bottom, findsOneWidget);
    expect(t.getSize(bottom).height, 24);
    expect(t.getRect(bottom).bottom, 600);
    // 渐变：页面底色，边上不透明、里面透明
    final deco = t.widget<DecoratedBox>(top).decoration as BoxDecoration;
    final g = deco.gradient! as LinearGradient;
    final page = MuseSurface.page.color(_theme(Brightness.light).colorScheme);
    expect(g.colors.first, page);
    expect(g.colors.last.a, 0);
    // 内层横向滚动不改变边缘
    final before = edge.topOpacity;
    await t.drag(find.text('8-1'), const Offset(-100, 0));
    await t.pumpAndSettle();
    expect(edge.topOpacity, before);
    // 到底
    await t.fling(find.text('行 10'), const Offset(0, -4000), 4000);
    await t.pumpAndSettle();
    expect(edge.bottomOpacity, 0);
    expect(bottom, findsNothing);
  });

  testWidgets('渐隐层不挡点按', (t) async {
    var taps = 0;
    t.view.physicalSize = const Size(390, 600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        home: MuseScrollEdge(
          child: ListView(children: [for (var i = 0; i < 40; i++) SizedBox(height: 48, child: TextButton(onPressed: () => taps++, child: Text('按钮 $i')))]),
        ),
      ),
    );
    await t.drag(find.text('按钮 3'), const Offset(0, -20));
    await t.pumpAndSettle();
    // 顶部 16 像素里那一行仍能点
    await t.tapAt(const Offset(195, 6));
    expect(taps, 1);
  });

  testWidgets('分组页（设置类）：只有底部 24，顶部交给玻璃顶部栏', (t) async {
    t.view.physicalSize = const Size(390, 600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        theme: _theme(Brightness.dark),
        home: MuseScaffold(title: '外观', body: MuseGroupedBody(children: [for (var i = 0; i < 40; i++) SizedBox(height: 48, child: Text('设置 $i'))])),
      ),
    );
    await t.drag(find.text('设置 3'), const Offset(0, -200));
    await t.pumpAndSettle();
    final edge = t.state<MuseScrollEdgeState>(find.byKey(const ValueKey('grouped_scroll_edge')));
    expect(edge.widget.top, 0);
    expect(edge.topOpacity, 0);
    expect(find.byKey(const ValueKey('muse_scroll_edge_top')), findsNothing);
    expect(edge.bottomOpacity, 1);
  });

  test('首页与节点页都套上了', () {
    expect(File('lib/features/muse/home/muse_home_page.dart').readAsStringSync(), contains("ValueKey('home_scroll_edge')"));
    expect(File('lib/features/muse/nodes/node_list.dart').readAsStringSync(), contains("ValueKey('node_scroll_edge')"));
  });
}
