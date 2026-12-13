// 穿云 1.28.0 - 文字居中全修：字体行度量 + 均分行距 + 容器内文字中心偏差 ≤1 逻辑像素。
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart';

int _i16(Uint8List b, int o) => ByteData.sublistView(b).getInt16(o);
int _u32(Uint8List b, int o) => ByteData.sublistView(b).getUint32(o);

/// (ascent, descent, unitsPerEm) from hhea / head
(int, int, int) _metrics(String path) {
  final b = File(path).readAsBytesSync();
  final n = ByteData.sublistView(b).getUint16(4);
  int? hhea, head;
  for (var i = 0; i < n; i++) {
    final o = 12 + i * 16;
    final tag = String.fromCharCodes(b.sublist(o, o + 4));
    if (tag == 'hhea') hhea = _u32(b, o + 8);
    if (tag == 'head') head = _u32(b, o + 8);
  }
  return (_i16(b, hhea! + 4), -_i16(b, hhea + 6), ByteData.sublistView(b).getUint16(head! + 18));
}

void main() {
  test('MuseHei 行度量 = 汉字字面框（上 0.88 / 下 0.12），行框中心即字面中心', () {
    for (final w in ['Regular', 'SemiBold']) {
      final (a, d, u) = _metrics('assets/fonts/MuseHei-$w.ttf');
      expect(a / u, closeTo(0.88, 0.001));
      expect(d / u, closeTo(0.12, 0.001));
    }
  });
  test('Inter 与 MuseHei 的行框中心相差 ≤0.03em（中英混排不错位）', () {
    final (a, d, u) = _metrics('assets/fonts/MuseSans-Regular.ttf');
    final inter = (a - d) / 2 / u;
    expect((inter - 0.38).abs(), lessThan(0.03));
  });
  test('字阶、主题、全局都用 even 行距分配', () {
    final tokens = File('lib/features/muse/widget/muse_tokens.dart').readAsStringSync();
    expect(tokens, contains('leadingDistribution: TextLeadingDistribution.even'));
    expect(File('lib/core/theme/app_theme.dart').readAsStringSync(), contains('leadingDistribution: TextLeadingDistribution.even'));
    expect(File('lib/features/app/widget/app.dart').readAsStringSync(), contains('DefaultTextHeightBehavior(textHeightBehavior: museTextHeightBehavior'));
    expect(museTextHeightBehavior.leadingDistribution, TextLeadingDistribution.even);
  });
  testWidgets('7 档字阶放进固定高度容器，文字框中心与容器中心偏差 ≤1 逻辑像素', (tester) async {
    for (final f in [('MuseHei', 'assets/fonts/MuseHei-Regular.ttf'), ('MuseSans', 'assets/fonts/MuseSans-Regular.ttf')]) {
      final l = FontLoader(f.$1)..addFont(Future.value(ByteData.sublistView(File(f.$2).readAsBytesSync())));
      await l.load();
    }
    for (final level in MuseTextLevel.values) {
      for (final h in [40.0, 48.0, 64.0]) {
        final key = GlobalKey();
        await tester.pumpWidget(
          MaterialApp(
            home: DefaultTextHeightBehavior(
              textHeightBehavior: museTextHeightBehavior,
              child: Builder(
                builder: (c) => Center(
                  child: SizedBox(
                    key: const ValueKey('box'),
                    height: h,
                    width: 400,
                    child: Center(
                      child: Text('确定 OK 12', key: key, style: level.style(c).copyWith(fontFamily: 'MuseHei', fontFamilyFallback: const ['MuseSans'])),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        final box = tester.getRect(find.byKey(const ValueKey('box')));
        final text = tester.getRect(find.byKey(key));
        expect((text.center.dy - box.center.dy).abs(), lessThanOrEqualTo(1.0), reason: '$level h=$h');
        final p = tester.renderObject<RenderParagraph>(find.byKey(key));
        expect(p.size.height, closeTo(level.lineHeight, 1.0));
      }
    }
  });
}
