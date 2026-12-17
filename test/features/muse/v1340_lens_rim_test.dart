// 穿云 1.34.0 e2e 模拟器停摆修复：Glass Tabs 透镜的内圈主题色环改用向内描边，不再用 RadialGradient。
// 证据：1.33（无径向渐变）+ 新 e2e 脚本 #69 / #70 全绿；1.34（MuseSegmented 透镜里是全 App 唯一的 RadialGradient，
// lite 对照构建也没关掉它）在模拟器上 11 次停摆 8 次（#58–#73，含 lite #68、6144M #67、模拟器 37.4.2 #73），
// 每次都是 logcat 戛然而止、约 80 s 后 qemu 无声退出——Impeller GLES 在 SwiftShader 上跑多段渐变着色器的已知崩溃
// （flutter/flutter#192736）。真机不受影响；这里守住「不用径向 / 扫描渐变」与细环本身。
// Part of 穿云 (GPLv3).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/widget/muse_segmented.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_board.dart';

Future<void> _pump(WidgetTester t, {Brightness brightness = Brightness.light}) async {
  var v = 0;
  await t.pumpWidget(
    MaterialApp(
      theme: ThemeData(brightness: brightness),
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 300,
            child: StatefulBuilder(
              builder: (context, set) => MuseSegmented<int>(values: const [0, 1, 2], selected: v, label: (i) => const ['规则', '全局', '直连'][i], onChanged: (i) => set(() => v = i)),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  test('lib 里没有 RadialGradient / SweepGradient（e2e 模拟器上会让整机卡死）', () {
    final hits = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final code = lines[i].split('//').first;
        if (code.contains('RadialGradient(') || code.contains('SweepGradient(')) hits.add('${f.path}:${i + 1}');
      }
    }
    expect(hits, isEmpty);
  });

  testWidgets('透镜：顶边高光还在，内圈主题色环是向内的描边、不是渐变', (t) async {
    await _pump(t);
    expect(find.byKey(const ValueKey('muse_seg_lens')), findsOneWidget);
    final rim = t.widget<DecoratedBox>(find.byKey(const ValueKey('muse_seg_rim')));
    final deco = rim.decoration as ShapeDecoration;
    expect(deco.gradient, isNull);
    final side = (deco.shape as OutlinedBorder).side;
    expect(side.width, MuseGlassTabs.rimWidth);
    expect(side.strokeAlign, BorderSide.strokeAlignInside);
    final primary = Theme.of(t.element(find.byKey(const ValueKey('muse_seg_rim')))).colorScheme.primary;
    expect(side.color, primary.withValues(alpha: MuseGlassTabs.rimLight));
    // 环和滑块一样大（贴着滑块内沿）
    expect(t.getSize(find.byKey(const ValueKey('muse_seg_rim'))), t.getSize(find.byKey(museSegmentThumbKey)));
    // 透镜里只剩顶边高光一个 LinearGradient
    final lens = t.widget<DecoratedBox>(find.byKey(const ValueKey('muse_seg_lens')));
    expect((lens.decoration as ShapeDecoration).gradient, isA<LinearGradient>());
  });

  testWidgets('深色：环用深色档透明度', (t) async {
    await _pump(t, brightness: Brightness.dark);
    final side = ((t.widget<DecoratedBox>(find.byKey(const ValueKey('muse_seg_rim'))).decoration as ShapeDecoration).shape as OutlinedBorder).side;
    final primary = Theme.of(t.element(find.byKey(const ValueKey('muse_seg_rim')))).colorScheme.primary;
    expect(side.color, primary.withValues(alpha: MuseGlassTabs.rimDark));
  });

  testWidgets('静止时不要帧（细环不引入动画）', (t) async {
    await _pump(t);
    await t.pumpAndSettle();
    expect(t.binding.hasScheduledFrame, isFalse);
  });
}
