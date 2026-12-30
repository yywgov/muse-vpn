// 穿云 1.42.0 - 场景一键切换（logic/scenes.dart、settings/scenes_page.dart）。
// Part of 穿云 (GPLv3).

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/logic/scenes.dart';

const _home = MuseScene(name: '在家', routeMode: 'rule', categoryExits: '{}', remoteDns: 'tcp://8.8.8.8', autoRegion: '', geminiRoute: true);
const _tv = MuseScene(
  name: '看剧',
  routeMode: 'global',
  categoryExits: '{"stream":{"region":"HK","node":"hk1"}}',
  remoteDns: 'https://1.1.1.1/dns-query',
  autoRegion: 'HK',
  geminiRoute: false,
);

void main() {
  test('JSON 往返；坏数据为空；同名只留第一个；无效字段回到默认', () {
    final list = museParseScenes(museScenesToRaw([_home, _tv]));
    expect(list.map((s) => s.name), ['在家', '看剧']);
    expect(list.last.sameSettings(_tv), isTrue);
    expect(museParseScenes('坏'), isEmpty);
    expect(museParseScenes('[{"name":"a"},{"name":"a","route_mode":"global"},{"name":""}]').single.routeMode, 'rule');
    // 1.44.0：旧场景里的 ad_block（去广告已移除）读时忽略、存时不再写
    final s = MuseScene.fromJson({'name': 'x', 'route_mode': '乱', 'ad_block': 'strong', 'category_exits': '乱'})!;
    expect((s.routeMode, s.categoryExits, s.geminiRoute), ('rule', '{}', true));
    expect(s.toJson().containsKey('ad_block'), isFalse);
  });

  test('存：同名覆盖不改位置；超过上限不存；删除', () {
    final a = museSaveScene([_home, _tv], _home.renamed('看剧'))!;
    expect(a.map((s) => s.name), ['在家', '看剧']);
    expect(a.last.routeMode, 'rule');
    final full = [for (var i = 0; i < museSceneMax; i++) _home.renamed('s$i')];
    expect(museSaveScene(full, _tv), isNull);
    expect(museSaveScene(full, _home.renamed('s3')), isNotNull);
    expect(museDeleteScene([_home, _tv], '在家').single.name, '看剧');
  });

  test('切换会改哪几项：中文列出；一样时为空；正在用的场景', () {
    final c = museSceneChanges(_home, _tv, regionLabel: (c) => c == 'HK' ? '香港' : c);
    expect(c, [
      '分流模式：规则 → 全局',
      '按类别选出口：都跟随规则 → 流媒体 香港',
      '远程 DNS：tcp://8.8.8.8 → https://1.1.1.1/dns-query',
      '自动最快范围：全部地区 → 香港',
      'Gemini 专用分流：开 → 关',
    ]);
    expect(museSceneChanges(_tv, _tv.renamed('别名')), isEmpty);
    expect(museActiveScene([_home, _tv], _tv.renamed('当前')), '看剧');
    expect(museActiveScene([_home], _tv), isNull);
  });

  test('概要', () {
    expect(museSceneSummary(_home), '规则');
    expect(museSceneSummary(_tv, regionLabel: (c) => '香港'), '全局 · 流媒体 香港 · 自动最快限 香港 · Gemini 专用分流关');
  });

  test('只手动切：不监听 Wi‑Fi、没有定时器；入口在分流规则页「工具」，设置搜索能搜到', () {
    final page = File('lib/features/muse/settings/scenes_page.dart').readAsStringSync();
    final logic = File('lib/features/muse/logic/scenes.dart').readAsStringSync();
    for (final s in [page, logic]) {
      expect(s.contains('Timer'), isFalse);
      expect(s.contains('wifi_ssid'), isFalse);
      expect(s.contains('Stream.periodic'), isFalse);
    }
    expect(page.contains("label: '撤销'"), isTrue);
    expect(File('lib/features/muse/settings/routing_pages.dart').readAsStringSync().contains('MuseScenesPage()'), isTrue);
    expect(File('lib/features/muse/logic/settings_index.dart').readAsStringSync().contains("MuseSettingEntry('场景'"), isTrue);
  });
}
