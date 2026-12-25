// 穿云 1.40.0：全局去小字（用户 12-26「全局去小字」）的源码 lint 与字号令牌检查。
// lib 里不许出现小于 14 的字号：
//   · `fontSize:` / `fontSize =` / `labelSize =` 后面的数字字面量，或指向一个小于 14 的 static const 令牌；
//   · 字阶 MuseTextLevel 每一档、首页两种风格（航图 / 细线）的数值 / 单位 / 状态 / 时长 / 延迟、翻牌、飞行仪表台
//     （含画在画布上的刻度数字与延迟）、连接卡地图地名，都 ≥ 14；
//   · Material 主题（经典 / 飞行仪表台 × 浅 / 深）的整套 textTheme、列表行、tooltip、底栏 / 侧栏标签 ≥ 14；
//   · 不许用会把字缩小的写法：ListTile 的 `dense: true`（标题缩到 13、副标题 12）、`FittedBox`（放不下时把字
//     缩成小字；改用有底的 MuseFloorFit，最多缩到实际 14）、`TextScaler.linear(0.x)`。
// 例外（都不是文字）：
//   · MuseDesk.captionGlyph = 10：Windows 标题栏最小化 / 最大化 / 关闭按钮的系统图标字形（Segoe 图标字体，
//     与系统原生标题栏按钮同大），是图标不是字；
//   · museTypesetSpan 里 `fontSize * 0.5` 的半宽空格：只排空格（分隔点两边的间距），不显示字；
//   · SignalArrow（首页上下行箭头）是画出来的图标，没有字。
// 实际渲染的检查（两主题 × 浅深 × 简繁、手机 / 桌面、320 宽 × 1.0 / 1.3 / 2.0）在 v1400_min_text_test。
// Part of 穿云 (GPLv3).

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/theme/app_theme.dart';
import 'package:hiddify/core/theme/app_theme_mode.dart';
import 'package:hiddify/features/muse/home/route_map/muse_route_map.dart';
import 'package:hiddify/features/muse/widget/muse_floor_fit.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_board.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_flight.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_home.dart';

const _min = 14.0;

/// 允许小于 14 的令牌（不是文字，见文件头）
const _allowTokens = {'MuseDesk.captionGlyph'};

/// 允许的 FittedBox：飞行仪表台连接钮里「图标 + 断开」按圆钮大小等比放大（contain，1.0 时字比 14 大），不是缩小小字
const _allowFitted = {'lib/features/muse/home/flight_home.dart': 1};

List<File> _libFiles() => Directory('lib')
    .listSync(recursive: true)
    .whereType<File>()
    .where((f) {
      final p = f.path.replaceAll(r'\', '/');
      return p.endsWith('.dart') && !p.endsWith('.g.dart') && !p.endsWith('.freezed.dart') && !p.contains('/generated/') && !p.startsWith('lib/gen/');
    })
    .toList();

/// 去掉 // 注释（含 ///）；引号数为奇数时那一段在字符串里，不算注释
String _code(String src) => src.split('\n').map((l) {
  final i = l.indexOf('//');
  if (i < 0) return l;
  final before = l.substring(0, i);
  if ("'".allMatches(before).length.isOdd || '"'.allMatches(before).length.isOdd) return l;
  return before;
}).join('\n');

/// lib 里所有 `static const name = 数字;`：「类名.name」→ 数值（同名取各类自己的）
Map<String, double> _constTable(List<File> files) {
  final out = <String, double>{};
  final cls = RegExp(r'(?:class|enum)\s+(\w+)');
  final c = RegExp(r'static const (?:double )?(\w+)\s*=\s*(-?\d+(?:\.\d+)?)\s*;');
  for (final f in files) {
    String? current;
    for (final line in _code(f.readAsStringSync()).split('\n')) {
      final m = cls.firstMatch(line);
      if (m != null && !line.trimLeft().startsWith('//')) current = m.group(1);
      final k = c.firstMatch(line);
      if (k != null && current != null) out['$current.${k.group(1)}'] = double.parse(k.group(2)!);
    }
  }
  return out;
}

void main() {
  final files = _libFiles();

  test('扫描范围没有落空', () {
    expect(files.length, greaterThan(300));
  });

  test('lib 里没有小于 14 的字号字面量（fontSize: / fontSize = / labelSize =）', () {
    final bad = <String>[];
    final re = RegExp(r'\b(?:fontSize|labelSize)\s*[:=]\s*(\d+(?:\.\d+)?)\b(?!\s*[*/])');
    for (final f in files) {
      final lines = _code(f.readAsStringSync()).split('\n');
      for (var i = 0; i < lines.length; i++) {
        for (final m in re.allMatches(lines[i])) {
          if (double.parse(m.group(1)!) < _min) bad.add('${f.path}:${i + 1}  ${lines[i].trim()}');
        }
      }
    }
    expect(bad, isEmpty, reason: bad.join('\n'));
  });

  test('lib 里 fontSize 指向的令牌都 ≥ 14（例外：Windows 标题栏图标字形）', () {
    final table = _constTable(files);
    final bad = <String>[];
    final re = RegExp(r'\b(?:fontSize|labelSize)\s*[:=]\s*(?:const\s+)?(Muse\w+)\.(\w+)\b(?!\.)');
    var seen = 0;
    for (final f in files) {
      final lines = _code(f.readAsStringSync()).split('\n');
      for (var i = 0; i < lines.length; i++) {
        for (final m in re.allMatches(lines[i])) {
          final key = '${m.group(1)}.${m.group(2)}';
          final v = table[key];
          if (v == null) continue;
          seen++;
          if (v < _min && !_allowTokens.contains(key)) bad.add('${f.path}:${i + 1}  $key = $v');
        }
      }
    }
    expect(seen, greaterThan(8), reason: '令牌引用没有扫到');
    expect(bad, isEmpty, reason: bad.join('\n'));
  });

  test('不许用会把字缩小的写法：dense: true、FittedBox（白名单外）、TextScaler.linear(0.x)', () {
    final bad = <String>[];
    for (final f in files) {
      final p = f.path.replaceAll(r'\', '/');
      final code = _code(f.readAsStringSync());
      if (RegExp(r'\bdense:\s*true\b').hasMatch(code)) bad.add('$p：dense: true');
      if (RegExp(r'TextScaler\.linear\(\s*0\.').hasMatch(code)) bad.add('$p：TextScaler.linear(0.x)');
      final fitted = RegExp(r'\bFittedBox\(').allMatches(code).length;
      if (fitted > (_allowFitted[p] ?? 0)) bad.add('$p：FittedBox × $fitted（改用 MuseFloorFit）');
    }
    expect(bad, isEmpty, reason: bad.join('\n'));
  });

  test('字阶、首页两种风格、翻牌、飞行仪表台（含画布上的字）、地图地名的字号令牌都 ≥ 14', () {
    for (final l in MuseTextLevel.values) {
      expect(l.size, greaterThanOrEqualTo(_min), reason: 'MuseTextLevel.${l.name}');
    }
    expect(MuseTextLevel.min, _min);
    for (final look in [MuseHomeLook.deck, MuseHomeLook.line]) {
      for (final (n, v) in [('value', look.value), ('unit', look.unit), ('status', look.status), ('uptime', look.uptime), ('delay', look.delay)]) {
        expect(v, greaterThanOrEqualTo(_min), reason: '${look.kind.name}.$n');
      }
    }
    final tokens = <String, double>{
      'MuseHomeA.value': MuseHomeA.value,
      'MuseHomeA.unit': MuseHomeA.unit,
      'MuseHomeA.delay': MuseHomeA.delay,
      'MuseHomeA.mapLabel': MuseHomeA.mapLabel,
      'MuseBoard.cityFont': MuseBoard.cityFont,
      'MuseBoard.delayFont': MuseBoard.delayFont,
      'MuseBoard.smallFont': MuseBoard.smallFont,
      'MuseBoard.timeFont': MuseBoard.timeFont,
      'MuseBoard.cardDelayFont': MuseBoard.cardDelayFont,
      'MuseFlightSize.dialLabelSize': MuseFlightSize.dialLabelSize,
      'MuseFlightSize.dialValueSize': MuseFlightSize.dialValueSize,
      'MuseFlightSize.eyebrow': MuseFlightSize.eyebrow,
      'MuseFlightSize.pillText': MuseFlightSize.pillText,
      'MuseFlightSize.rowValue': MuseFlightSize.rowValue,
      'MuseFlightSize.sheetTitle': MuseFlightSize.sheetTitle,
      'MuseFlightSize.countdownUnit': MuseFlightSize.countdownUnit,
      'MuseFlightSize.figureUnit': MuseFlightSize.figureUnit,
      'MuseDialogType.titleSize': MuseDialogType.titleSize,
      'MuseMapLook.card.labelSize': MuseMapLook.card.labelSize,
      'MuseMapLook().labelSize': const MuseMapLook().labelSize,
    };
    for (final e in tokens.entries) {
      expect(e.value, greaterThanOrEqualTo(_min), reason: e.key);
    }
  });

  for (final ui in MuseUiTheme.values) {
    for (final dark in [false, true]) {
      test('主题 ${ui.name} ${dark ? '深' : '浅'}：textTheme 每一档、列表行、tooltip、底栏 / 侧栏标签 ≥ 14', () {
        final t = AppTheme(dark ? AppThemeMode.dark : AppThemeMode.light, '', ui: ui);
        final raw = dark ? t.darkTheme(null) : t.lightTheme(null);
        // 实际生效的主题：Theme.of 会把 Material 字阶几何（中文用 dense）合进来
        final th = ThemeData.localize(raw, raw.typography.geometryThemeFor(ScriptCategory.dense));
        final tt = th.textTheme;
        final all = {
          'displayLarge': tt.displayLarge, 'displayMedium': tt.displayMedium, 'displaySmall': tt.displaySmall,
          'headlineLarge': tt.headlineLarge, 'headlineMedium': tt.headlineMedium, 'headlineSmall': tt.headlineSmall,
          'titleLarge': tt.titleLarge, 'titleMedium': tt.titleMedium, 'titleSmall': tt.titleSmall,
          'bodyLarge': tt.bodyLarge, 'bodyMedium': tt.bodyMedium, 'bodySmall': tt.bodySmall,
          'labelLarge': tt.labelLarge, 'labelMedium': tt.labelMedium, 'labelSmall': tt.labelSmall,
          'primary.labelSmall': th.primaryTextTheme.labelSmall, 'primary.bodySmall': th.primaryTextTheme.bodySmall,
          'listTile.title': th.listTileTheme.titleTextStyle, 'listTile.subtitle': th.listTileTheme.subtitleTextStyle,
          'tooltip': th.tooltipTheme.textStyle,
          'navigationRail.selected': th.navigationRailTheme.selectedLabelTextStyle,
          'navigationRail.unselected': th.navigationRailTheme.unselectedLabelTextStyle,
          'navigationBar': th.navigationBarTheme.labelTextStyle?.resolve({}),
          'navigationBar.selected': th.navigationBarTheme.labelTextStyle?.resolve({WidgetState.selected}),
          'dialog.title': th.dialogTheme.titleTextStyle,
        };
        for (final e in all.entries) {
          expect(e.value, isNotNull, reason: e.key);
          expect(e.value!.fontSize, greaterThanOrEqualTo(_min), reason: e.key);
        }
      });
    }
  }

  testWidgets('MuseFloorFit：放不下时缩小，但最小的字实际不小于 14；缩到底仍放不下时换行（不缩成小字）', (t) async {
    Future<RenderMuseFloorFit> pump(double width, String text, {double size = 20, double scale = 1}) async {
      await t.pumpWidget(
        MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Center(
              child: SizedBox(
                width: width,
                child: MuseFloorFit(smallest: size, child: Text(text, maxLines: 3, style: TextStyle(fontSize: size))),
              ),
            ),
          ),
        ),
      );
      return t.renderObject<RenderMuseFloorFit>(find.byType(MuseFloorFit));
    }

    // 放得下：不缩
    expect((await pump(400, 'abc')).scale, 1);
    // 略放不下：缩小，20 号字最多缩到 14（0.7）
    final r = await pump(100, 'abcdefghij');
    expect(r.scale, greaterThanOrEqualTo(_min / 20 - 1e-6));
    expect(r.scale, lessThan(1));
    // 远放不下：缩到 0.7 后换行，不裁
    final r2 = await pump(60, 'abc defg hijk lmno pqrs');
    expect(r2.scale, closeTo(_min / 20, 1e-6));
    expect(r2.clipped, isFalse);
    // 14 号字：不缩
    final r3 = await pump(40, 'abc defg', size: 14);
    expect(r3.scale, 1);
    // 系统字号 2.0：14 号字实际 28，可以缩到实际 14（0.5）
    final r4 = await pump(60, 'abcdefghijklmn', size: 14, scale: 2);
    expect(r4.scale, greaterThanOrEqualTo(0.5 - 1e-6));
    expect(t.takeException(), isNull);
  });
}
