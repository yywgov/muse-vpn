// 穿云 1.35.1：二级、三级页面按 1.35 设计语言统一（用户 12-18）——源码扫描 + 分组卡凸起。
// 二、三级页面（设置下各子页、订阅 / 规则 / 覆写、分流与活动、连接、日志、关于、旧规则编辑页…）的源码里
// 不许硬编码颜色、阴影、径向 / 扫描渐变，不许用 Material 旧小字阶（bodySmall / labelSmall / labelMedium，
// 中文会小于 14），分组卡不许再用平卡细边框（cardDecoration），页面骨架统一 MuseScaffold。
// 渲染检查（320 宽、字号 1.3、浅深两色）在 v1351_pages_test。
// Part of 穿云 (GPLv3).

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/theme/app_theme.dart';
import 'package:hiddify/core/theme/app_theme_mode.dart';
import 'package:hiddify/features/muse/widget/grouped_list.dart';
import 'package:hiddify/features/muse/widget/muse_card.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_ds.dart';

/// 二、三级页面所在的目录 / 文件（一级页 首页 / 节点 / 设置 与令牌、外壳之外）
const _dirs = [
  'lib/features/muse/settings',
  'lib/features/muse/config',
  'lib/features/muse/traffic',
  'lib/features/muse/activity',
  'lib/features/muse/connections',
  'lib/features/muse/logs',
  'lib/features/about',
  'lib/features/profile',
  'lib/features/route_rules',
  'lib/features/app_based_routing',
  'lib/features/settings/overview/sections',
];

/// 带搜索态顶部栏（搜索框与标题栏互换）的两页保留自己的 Scaffold，其余统一 MuseScaffold
const _ownScaffold = {
  'lib/features/app_based_routing/overview/app_list_page.dart',
  'lib/features/route_rules/overview/package_names_page.dart',
};

final _rules = <String, RegExp>{
  '硬编码颜色 Color(0x…)': RegExp(r'\bColor\(0x'),
  '硬编码颜色 Color.fromARGB / fromRGBO': RegExp(r'Color\.from(ARGB|RGBO)\('),
  'Material 色板 Colors.xxx（透明除外）': RegExp(r'\bColors\.(?!transparent\b)[a-z]'),
  '手写阴影 BoxShadow(': RegExp(r'\bBoxShadow\('),
  '径向渐变 RadialGradient': RegExp(r'\bRadialGradient\b'),
  '扫描渐变 SweepGradient': RegExp(r'\bSweepGradient\b'),
  '平卡细边框 cardDecoration(（改 raisedDecoration）': RegExp(r'\.cardDecoration\('),
  '旧小字阶 bodySmall / labelSmall / labelMedium': RegExp(r'textTheme\.(bodySmall|labelSmall|labelMedium)\b'),
  '手写小字号 fontSize: 1x（< 14）': RegExp(r'fontSize:\s*1[0-3](\.\d+)?\b'),
};

List<File> _files() => [
  for (final d in _dirs)
    ...Directory(d).listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart') && !f.path.endsWith('.g.dart') && !f.path.endsWith('.freezed.dart')),
];

/// 去掉 // 注释（含 /// 文档），字符串里的 // 少见，按行处理足够
String _code(String src) => src.split('\n').map((l) {
  final i = l.indexOf('//');
  if (i < 0) return l;
  final before = l.substring(0, i);
  // 「https://」之类在字符串里：引号数为奇数时不算注释
  if (("'".allMatches(before).length.isOdd) || ('"'.allMatches(before).length.isOdd)) return l;
  return before;
}).join('\n');

void main() {
  test('二、三级页面目录都在（扫描范围没有落空）', () {
    for (final d in _dirs) {
      expect(Directory(d).existsSync(), isTrue, reason: d);
    }
    expect(_files().length, greaterThan(40));
  });

  for (final rule in _rules.entries) {
    test('二、三级页面不许：${rule.key}', () {
      final bad = <String>[];
      for (final f in _files()) {
        final lines = _code(f.readAsStringSync()).split('\n');
        for (var i = 0; i < lines.length; i++) {
          if (rule.value.hasMatch(lines[i])) bad.add('${f.path}:${i + 1}  ${lines[i].trim()}');
        }
      }
      expect(bad, isEmpty);
    });
  }

  test('二、三级页面骨架统一 MuseScaffold（不再自己搭 Scaffold + AppBar）', () {
    final bad = <String>[];
    for (final f in _files()) {
      final p = f.path.replaceAll(r'\', '/');
      if (_ownScaffold.contains(p)) continue;
      final code = _code(f.readAsStringSync());
      if (RegExp(r'(?<![A-Za-z])Scaffold\(').hasMatch(code) || RegExp(r'(?<![A-Za-z])AppBar\(').hasMatch(code)) bad.add(p);
    }
    expect(bad, isEmpty);
  });

  test('令牌：MuseRelief.raised 浅 / 深两套，raisedDecoration 用它且不带细边框', () {
    expect(MuseRelief.raised(false), MuseRelief.raisedLight);
    expect(MuseRelief.raised(true), MuseRelief.raisedDark);
    final src = File('lib/features/muse/widget/muse_tokens.dart').readAsStringSync();
    final i = src.indexOf('BoxDecoration raisedDecoration(');
    expect(i, greaterThan(0));
    final body = src.substring(i, src.indexOf(';', i));
    expect(body, contains('MuseRelief.raised(dark)'));
    expect(body, isNot(contains('border:')));
  });

  for (final dark in [false, true]) {
    testWidgets('分组卡（MuseSection）与页面卡片（MuseCard）是凸起卡：${dark ? '深色' : '浅色'}', (t) async {
      final theme = AppTheme(dark ? AppThemeMode.dark : AppThemeMode.light, '');
      await t.pumpWidget(
        MaterialApp(
          theme: dark ? theme.darkTheme(null) : theme.lightTheme(null),
          home: const Scaffold(
            body: Column(
              children: [
                MuseSection(key: ValueKey('sec'), header: '分组', children: [ListTile(title: Text('一行'))]),
                MuseCard(key: ValueKey('card'), child: Text('卡片')),
              ],
            ),
          ),
        ),
      );
      final boxes = t.widgetList<DecoratedBox>(find.descendant(of: find.byKey(const ValueKey('sec')), matching: find.byType(DecoratedBox)));
      final group = boxes.map((b) => b.decoration).whereType<BoxDecoration>().where((d) => d.boxShadow != null).toList();
      expect(group, isNotEmpty);
      expect(group.first.boxShadow, MuseRelief.raised(dark));
      expect(group.first.border, isNull, reason: '不再是平卡细边框');
      final cardBoxes = t.widgetList<DecoratedBox>(find.descendant(of: find.byKey(const ValueKey('card')), matching: find.byType(DecoratedBox)));
      final card = cardBoxes.map((b) => b.decoration).whereType<ShapeDecoration>().where((d) => d.shadows != null).toList();
      expect(card, isNotEmpty);
      expect(card.first.shadows, MuseRelief.raised(dark));
      expect(t.takeException(), isNull);
    });
  }
}
