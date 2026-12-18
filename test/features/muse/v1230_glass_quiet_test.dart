// 穿云 1.23.0 第 3 段：N26 玻璃掉帧预算——启动后空闲时预热着色器；跟手拖动中的弹层玻璃先降为静态，停稳后恢复。
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/glass/muse_glass.dart';
import 'package:hiddify/features/muse/widget/muse_motion.dart';

import '../../support/library_source.dart';

void main() {
  tearDown(MuseGlassEngine.debugReset);

  testWidgets('预热：不支持着色器的平台什么都不做；支持时第一帧后空闲时只安排一次', (t) async {
    MuseGlassEngine.debugShaderSupported = false;
    MuseGlassEngine.prewarm();
    expect(MuseGlassEngine.debugPrewarmScheduled, isFalse);
    MuseGlassEngine.debugShaderSupported = true;
    MuseGlassEngine.prewarm();
    MuseGlassEngine.prewarm();
    expect(MuseGlassEngine.debugPrewarmScheduled, isTrue);
    // 测试里没有 Impeller：到点时不真的加载
    MuseGlassEngine.debugShaderSupported = false;
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(milliseconds: 1)); // 空闲任务在下一轮事件循环跑
    expect(MuseGlassEngine.program.value, isNull);
    expect(t.binding.hasScheduledFrame, isFalse);
  });

  test('应用入口调用预热；玻璃按「转场或被拖动」降级', () {
    expect(File('lib/features/app/widget/app.dart').readAsStringSync(), contains('MuseGlassEngine.prewarm();'));
    expect(
      museLibrarySource('lib/features/muse/glass/muse_glass.dart'),
      contains('transitioning: _transitioning || MuseGlassQuiet.of(context)'),
    );
    // 被拖动 = 转场一样处理：标准档也只画静态毛玻璃
    expect(
      museResolveGlassMode(shaderSupported: true, shaderReady: true, level: MuseMotionLevel.standard, powerSave: false, transitioning: true),
      MuseGlassMode.frost,
    );
  });

  testWidgets('弹层：拖动与弹回途中玻璃安静，停稳后恢复；静止时不安静', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: MuseMotionScope(
          level: MuseMotionLevel.standard,
          child: Scaffold(
            body: Builder(
              builder: (ctx) => Center(
                child: TextButton(
                  onPressed: () => showMuseBottomSheet<void>(
                    context: ctx,
                    builder: (_) => const SizedBox(height: 300, child: Center(child: Text('弹层内容'))),
                  ),
                  child: const Text('打开'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('打开'));
    await t.pumpAndSettle();
    bool quiet() => MuseGlassQuiet.of(t.element(find.text('弹层内容')));
    expect(quiet(), isFalse);
    final g = await t.startGesture(t.getCenter(find.text('弹层内容')));
    await g.moveBy(const Offset(0, 20));
    await g.moveBy(const Offset(0, 40));
    await t.pump();
    expect(quiet(), isTrue);
    await t.pump(const Duration(milliseconds: 400));
    await g.up();
    await t.pump();
    await t.pump(const Duration(milliseconds: 30));
    expect(quiet(), isTrue, reason: '弹回途中');
    await t.pumpAndSettle();
    expect(quiet(), isFalse);
    expect(t.binding.hasScheduledFrame, isFalse);
  });
}
