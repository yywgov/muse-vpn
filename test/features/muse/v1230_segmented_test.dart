// 穿云 1.23.0 第 1 段：分段控件（N13 可拖的滑块 + P14 统一「抬起」式选中）。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/widget/muse_haptics.dart';
import 'package:hiddify/features/muse/widget/muse_segmented.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_ds.dart';

class _Host extends StatefulWidget {
  const _Host({required this.changes});
  final List<int> changes;
  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  int v = 0;
  @override
  Widget build(BuildContext context) => MuseSegmented<int>(
    values: const [0, 1, 2],
    selected: v,
    label: (i) => const ['日', '周', '月'][i],
    onChanged: (i) => setState(() {
      v = i;
      widget.changes.add(i);
    }),
  );
}

Future<List<int>> _pump(WidgetTester t, {MuseMotionLevel level = MuseMotionLevel.standard, Brightness b = Brightness.light}) async {
  final changes = <int>[];
  await t.pumpWidget(
    MaterialApp(
      theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2775B6), brightness: b)),
      home: MuseMotionScope(
        level: level,
        child: Scaffold(
          body: Center(child: SizedBox(width: 308, child: _Host(changes: changes))),
        ),
      ),
    ),
  );
  return changes;
}

MuseSegmentedState<int> _st(WidgetTester t) => t.state<MuseSegmentedState<int>>(find.byType(MuseSegmented<int>));

double _thumbLeft(WidgetTester t) => t.getTopLeft(find.byKey(museSegmentThumbKey)).dx;

void main() {
  setUp(museHapticLog.clear);

  test('位置换算：落段与标签强调', () {
    expect(museSegmentIndexAt(0.49, 3), 0);
    expect(museSegmentIndexAt(0.51, 3), 1);
    expect(museSegmentIndexAt(-1, 3), 0);
    expect(museSegmentIndexAt(5, 3), 2);
    expect(museSegmentEmphasis(1, 1), 1);
    expect(museSegmentEmphasis(1.5, 1), 0.5);
    expect(museSegmentEmphasis(2.5, 1), 0);
  });

  testWidgets('点按：一块滑块滑过去（不回弹），咔哒一下；收住后无帧', (t) async {
    final changes = await _pump(t);
    final seg0 = t.getRect(find.byKey(museSegmentKey(0)));
    final seg2 = t.getRect(find.byKey(museSegmentKey(2)));
    expect(_thumbLeft(t), closeTo(seg0.left, 0.5));
    await t.tap(find.text('月'));
    await t.pump();
    expect(changes, [2]);
    expect(museHapticLog, [MuseHaptic.selection]);
    var maxLeft = 0.0;
    final mids = <double>[];
    for (var i = 0; i < 30; i++) {
      await t.pump(const Duration(milliseconds: 16));
      maxLeft = _thumbLeft(t) > maxLeft ? _thumbLeft(t) : maxLeft;
      mids.add(_thumbLeft(t));
    }
    expect(mids.any((x) => x > seg0.left + 5 && x < seg2.left - 5), isTrue, reason: '中途经过中间一段：是滑过去，不是淡出淡入');
    expect(maxLeft, lessThanOrEqualTo(seg2.left + 0.5), reason: 'snap 弹簧不回弹');
    await t.pumpAndSettle();
    expect(_thumbLeft(t), closeTo(seg2.left, 0.5));
    expect(t.binding.hasScheduledFrame, isFalse);
    // 点当前段：不振、不回调
    await t.tap(find.text('月'));
    await t.pumpAndSettle();
    expect(changes, [2]);
    expect(museHapticLog, [MuseHaptic.selection]);
  });

  testWidgets('按住滑块拖：1:1 跟手、放大 1.04，拖过段边界咔哒一下，松手吸附最近段', (t) async {
    final changes = await _pump(t);
    final seg0 = t.getRect(find.byKey(museSegmentKey(0)));
    final seg1 = t.getRect(find.byKey(museSegmentKey(1)));
    final w = seg1.left - seg0.left;
    final g = await t.startGesture(seg0.center);
    await g.moveBy(const Offset(20, 0));
    await g.moveBy(Offset(w * 0.6, 0));
    await t.pump();
    expect(_st(t).dragging, isTrue);
    expect(changes, isEmpty, reason: '拖动途中不切');
    await t.pump(const Duration(milliseconds: 200));
    final scale = t.widget<Transform>(find.ancestor(of: find.byKey(museSegmentThumbKey), matching: find.byType(Transform)).first);
    expect(scale.transform.getMaxScaleOnAxis(), closeTo(museSegmentPressScale, 0.01));
    // 拖动的位置（去掉触摸阈值）约等于手指走过的距离
    expect(_st(t).position, inExclusiveRange(0.5, 0.75));
    expect(museHapticLog, [MuseHaptic.selection], reason: '越过 0 / 1 的中线');
    await g.moveBy(Offset(w * 0.1, 0));
    await g.up();
    await t.pumpAndSettle();
    expect(changes, [1]);
    expect(_st(t).position, 1);
    expect(_thumbLeft(t), closeTo(seg1.left, 0.5));
    expect(t.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('不在滑块上开始的横拖不动滑块（留给外面）', (t) async {
    final changes = await _pump(t);
    final seg2 = t.getRect(find.byKey(museSegmentKey(2)));
    final g = await t.startGesture(seg2.center);
    await g.moveBy(const Offset(-60, 0));
    await g.up();
    await t.pumpAndSettle();
    expect(_st(t).position, 0);
    expect(changes, isEmpty);
  });

  testWidgets('关闭档：点按直接到位，不出帧；触感照常', (t) async {
    final changes = await _pump(t, level: MuseMotionLevel.off);
    await t.tap(find.text('周'));
    await t.pump();
    expect(changes, [1]);
    expect(_st(t).position, 1);
    expect(museHapticLog, [MuseHaptic.selection]);
    await t.pump();
    expect(t.binding.hasScheduledFrame, isFalse);
  });

  for (final b in Brightness.values) {
    testWidgets('P14 $b：同一种抬起式选中——底轨 inner，选中字正文色 600', (t) async {
      await _pump(t, b: b);
      final ctx = t.element(find.byType(MuseSegmented<int>));
      final mt = MuseTheme.of(ctx);
      final scheme = Theme.of(ctx).colorScheme;
      // 1.31.0 实体槽：滑块 = 抬起的键帽（浅色白、深色最高层块面）+ 1 px 细边 + 底边硬影；槽 = inner 凹槽 + 细边
      final thumb = t.widget<DecoratedBox>(find.byKey(museSegmentThumbKey)).decoration as ShapeDecoration;
      if (b == Brightness.light) {
        expect(thumb.color, MusePalette.white);
      } else {
        expect(thumb.color, scheme.surfaceContainerHighest);
      }
      expect(thumb.shadows, MuseDSShadow.key(mt.dark));
      expect((thumb.shape as RoundedSuperellipseBorder).side.color, mt.hairline);
      final track = t.widget<Container>(find.byKey(const ValueKey('muse_segment_tray')));
      expect((track.decoration! as ShapeDecoration).color, mt.inner);
      expect(track.foregroundDecoration, isNotNull, reason: '槽顶边内阴影');
      final sel = t.widget<Text>(find.text('日'));
      expect(sel.style!.color, mt.text1);
      expect(sel.style!.fontWeight, FontWeight.w600);
      final other = t.widget<Text>(find.text('周'));
      expect(other.style!.color, mt.text2);
      expect(other.style!.fontWeight, FontWeight.w400);
    });
  }

  testWidgets('放在弹窗里（AlertDialog 按固有宽度量尺寸）不报错；滑块宽 = 一段，跟着选中平移', (t) async {
    var v = 0;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => TextButton(
              onPressed: () => showDialog<void>(
                context: ctx,
                builder: (_) => StatefulBuilder(
                  builder: (c, set) => AlertDialog(
                    content: MuseSegmented<int>(values: const [0, 1, 2], selected: v, label: (i) => const ['日', '周', '月'][i], onChanged: (i) => set(() => v = i)),
                  ),
                ),
              ),
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('打开'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    final thumb = find.byKey(museSegmentThumbKey);
    final seg0 = t.getRect(find.byKey(museSegmentKey(0)));
    expect(t.getRect(thumb).width, closeTo(seg0.width, 0.5));
    await t.tap(find.text('月'));
    await t.pumpAndSettle();
    expect(t.getRect(thumb).center.dx, closeTo(t.getRect(find.byKey(museSegmentKey(2))).center.dx, 0.5));
    expect(t.takeException(), isNull);
  });
}
