// 穿云 1.44.0：golden 守护。
// · 截图比较器：深色底上多一张深色卡片（与底色差不到 64）以前逐像素比看不出来（v1370 桌面首页多了地球卡片仍「通过」），
//   现在按 8×8 块平均色再比一次，必须报不一致；一模一样的图照旧通过。
// · 到期天数用测试固定的「现在」（museDebugNow），golden 里「到期 N 天」不随运行日期变。
// · 「晚 / 早 N 小时」的「晚」「早」单独成字面量，繁体对照表与繁体字体子集都收得到（以前写在插值里，繁体显示成方块）。
// Part of 穿云 (GPLv3).

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/home/route_map/globe_geo.dart';
import 'package:hiddify/features/muse/logic/home_tiles.dart';

import 'type_harness.dart';

Future<Uint8List> _png({required bool card}) async {
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  c.drawRect(const Rect.fromLTWH(0, 0, 400, 300), Paint()..color = const Color(0xFF16181C));
  if (card) {
    c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(20, 20, 200, 120), const Radius.circular(16)), Paint()..color = const Color(0xFF2A2E35));
  }
  final img = await rec.endRecording().toImage(400, 300);
  final bd = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  return bd!.buffer.asUint8List();
}

void main() {
  testWidgets('比较器：深色底多一张深色卡片要报不一致，相同的图通过', (t) async {
    await t.runAsync(() async {
      final dir = Directory.systemTemp.createTempSync('golden_guard');
      try {
        final plain = await _png(card: false);
        final withCard = await _png(card: true);
        File('${dir.path}/g.png').writeAsBytesSync(plain);
        final cmp = MuseTolerantComparator(Uri.file('${dir.path}/x_test.dart'));
        expect(await cmp.compare(plain, Uri.parse('g.png')), isTrue);
        Object? err;
        try {
          await cmp.compare(withCard, Uri.parse('g.png'));
        } catch (e) {
          err = e;
        }
        expect(err, isA<FlutterError>());
        expect('$err', contains('8×8'));
      } finally {
        dir.deleteSync(recursive: true);
      }
    });
  });

  test('到期天数跟随 museDebugNow', () {
    final expire = DateTime.utc(2027, 1, 7, 12);
    museDebugNow = () => DateTime.utc(2026, 12, 30, 12);
    try {
      expect(museDaysLeft(expire), 8);
      expect(museDaysShown(expire), 8);
    } finally {
      museDebugNow = null;
    }
    expect(museDaysLeft(expire, now: DateTime.utc(2027, 1, 6, 12)), 1);
  });

  test('「晚」「早」进了繁体对照表，时差文字两种方向都对', () {
    final golden = (jsonDecode(File('test/fixtures/zh_hant_golden.json').readAsStringSync()) as Map).keys;
    expect(golden, containsAll(["'晚'", "'早'"]));
    expect(museTimeDiffLabel(const Duration(hours: -8), const Duration(hours: 8)), '晚 16 小时');
    expect(museTimeDiffLabel(const Duration(hours: 9), const Duration(hours: 8)), '早 1 小时');
  });
}
