// 穿云 1.42.0 - 按流量类别选出口（logic/category_exit.dart、nodes/category_exit_row.dart）。
// Part of 穿云 (GPLv3).

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/features/muse/data/muse_prefs.dart';
import 'package:hiddify/features/muse/logic/category_exit.dart';
import 'package:hiddify/features/muse/logic/rules_tools.dart';
import 'package:hiddify/features/muse/nodes/category_exit_row.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_color.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _nodes = <MuseExitCandidate>[
  (tag: 'us1', name: '🇺🇸 美国 01', region: 'US', delay: 320),
  (tag: 'us2', name: '🇺🇸 美国 02', region: 'US', delay: 180),
  (tag: 'us3', name: '🇺🇸 美国 03', region: 'US', delay: 0),
  (tag: 'hk1', name: '🇭🇰 香港 01', region: 'HK', delay: 0),
  (tag: 'hk2', name: '🇭🇰 香港 02', region: 'HK', delay: 0),
  (tag: 'x', name: '未知', region: null, delay: 50),
];

void main() {
  group('挑节点', () {
    test('地区里取延迟最低的；都没测过取第一个；没有该地区返回 null', () {
      expect(musePickCategoryNode(_nodes, 'US')!.tag, 'us2');
      expect(musePickCategoryNode(_nodes, 'HK')!.tag, 'hk1');
      expect(musePickCategoryNode(_nodes, 'JP'), isNull);
    });
    test('选择：跟随规则 / 直连 / 地区 / 地区没节点回到跟随规则', () {
      expect(museChooseCategoryExit(_nodes, '').follows, isTrue);
      expect(museChooseCategoryExit(_nodes, museCategoryDirect).isDirect, isTrue);
      expect(museChooseCategoryExit(_nodes, 'US'), const MuseCategoryChoice(region: 'US', node: 'us2'));
      expect(museChooseCategoryExit(_nodes, 'JP').follows, isTrue);
    });
  });

  group('存取', () {
    test('JSON 往返；坏数据为空；非国内的直连被丢弃', () {
      final m = {MuseTrafficCategory.ai: const MuseCategoryChoice(region: 'US', node: 'us2'), MuseTrafficCategory.cn: const MuseCategoryChoice(region: museCategoryDirect)};
      expect(museParseCategoryExits(museCategoryExitsToRaw(m)), m);
      expect(museParseCategoryExits('不是 JSON'), isEmpty);
      expect(museParseCategoryExits(jsonEncode({'game': {'region': 'direct'}})), isEmpty);
      expect(museCategoryExitsToRaw({MuseTrafficCategory.stream: const MuseCategoryChoice()}), '{}');
    });
  });

  group('发给内核的规则', () {
    test('跟随规则不发；地区发到挑中的节点；国内直连发到 direct；安卓带包名', () {
      final rules = museCategoryNodeRules({
        MuseTrafficCategory.ai: const MuseCategoryChoice(region: 'US', node: 'us2'),
        MuseTrafficCategory.stream: const MuseCategoryChoice(),
        MuseTrafficCategory.cn: const MuseCategoryChoice(region: museCategoryDirect),
      }, android: true);
      expect(rules.map((r) => r.node), ['us2', museCoreDirectTag]);
      expect(rules.first.domains, containsAll(['openai.com', 'claude.ai', 'google.com', 'googleapis.com']));
      expect(rules.first.packages, containsAll(['com.openai.chatgpt', 'com.google.android.apps.bard']));
      expect(rules.last.domains, contains('cn'));
      expect(museCategoryNodeRules({MuseTrafficCategory.ai: const MuseCategoryChoice(region: 'US', node: 'us2')}).first.packages, isEmpty);
    });
    test('用户手动指定的网站优先：类别规则不重复它，并排在后面', () {
      final user = [const MuseNodeRule(node: 'hk1', domains: ['openai.com'])];
      final all = museAllNodeRules(user, {MuseTrafficCategory.ai: const MuseCategoryChoice(region: 'US', node: 'us2')});
      expect(all.first['outbound'], 'hk1');
      expect(all.last['outbound'], 'us2');
      expect((all.last['domain_suffix'] as List), isNot(contains('openai.com')));
    });
    test('四类域名彼此不重叠、没有空项', () {
      final seen = <String>{};
      for (final c in MuseTrafficCategory.values) {
        for (final d in c.domains) {
          expect(d.trim(), isNotEmpty);
          expect(seen.add(d), isTrue, reason: '$d 重复');
        }
      }
    });
    test('没挑中节点的地区选择不发', () {
      expect(museCategoryNodeRules({MuseTrafficCategory.ai: const MuseCategoryChoice(region: 'US')}), isEmpty);
    });
  });

  group('文字', () {
    String label(String c) => {'US': '🇺🇸 美国', 'HK': '🇭🇰 香港'}[c] ?? c;
    test('概要与当前选择', () {
      expect(museCategorySummary(const {}, regionLabel: label), '都跟随规则');
      expect(
        museCategorySummary({
          MuseTrafficCategory.ai: const MuseCategoryChoice(region: 'US', node: 'us2'),
          MuseTrafficCategory.cn: const MuseCategoryChoice(region: museCategoryDirect),
        }, regionLabel: label),
        'AI 🇺🇸 美国 · 国内 直连',
      );
      expect(museCategoryChoiceLabel(const MuseCategoryChoice(region: 'US', node: 'us2'), regionLabel: label, nameOf: (t) => t == 'us2' ? '美国 02' : null), '🇺🇸 美国 · 美国 02');
      expect(museCategoryChoiceLabel(const MuseCategoryChoice(region: 'US', node: 'gone'), regionLabel: label, nameOf: (_) => null), contains('重挑'));
    });
    test('文案不出现其他代理 APP 名', () {
      for (final f in ['lib/features/muse/logic/category_exit.dart', 'lib/features/muse/nodes/category_exit_row.dart']) {
        final s = File(f).readAsStringSync();
        for (final bad in ['AirLane', 'Clash', 'Surge', 'Shadowrocket', 'Stash', 'Loon', 'Quantumult']) {
          expect(s.contains(bad), isFalse, reason: '$f 含 $bad');
        }
      }
    });
  });

  testWidgets('弹层：点 AI → 选美国 → 存下美国最快的节点；再点同一地区重挑', (t) async {
    SharedPreferences.setMockInitialValues({});
    final sp = await SharedPreferences.getInstance();
    final c = ProviderContainer(overrides: [sharedPreferencesProvider.overrideWith((ref) => sp)]);
    addTearDown(c.dispose);
    await t.runAsync(() => c.read(sharedPreferencesProvider.future));
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: ThemeData(colorScheme: museSeededScheme(brightness: Brightness.light)),
          home: const Scaffold(body: MuseCategoryExitSheet(candidates: _nodes)),
        ),
      ),
    );
    expect(find.text('跟随规则\nChatGPT、Claude、Gemini（含 Google 全家）等'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('category_exit_ai')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('category_exit_ai_direct')), findsNothing);
    await t.tap(find.byKey(const ValueKey('category_exit_ai_US')));
    await t.pumpAndSettle();
    expect(museParseCategoryExits(c.read(MusePrefs.categoryExits))[MuseTrafficCategory.ai], const MuseCategoryChoice(region: 'US', node: 'us2'));
    expect(find.textContaining('美国 02'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('category_exit_cn')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('category_exit_cn_direct')));
    await t.pumpAndSettle();
    expect(museParseCategoryExits(c.read(MusePrefs.categoryExits))[MuseTrafficCategory.cn]!.isDirect, isTrue);
  });

  test('节点页接上了这一行，内核附加项接上了类别规则', () {
    final list = File('lib/features/muse/nodes/node_list.dart').readAsStringSync();
    expect(list.contains('MuseCategoryExitRow('), isTrue);
    // 飞行仪表台不在列表顶部加行（会把地区筛选片挤到弹层下面），改放「⋯」菜单
    expect(list.contains('if (!embedded && !flight) {'), isTrue);
    expect(list.contains("('category', '按类别选出口'"), isTrue);
    expect(File('lib/features/muse/data/core_extras_provider.dart').readAsStringSync().contains('museAllNodeRules('), isTrue);
  });
}
