// 穿云 1.44.0：「去广告」整项移除（用户 2026-12-31 要求，「不删功能」的明确例外）。守住：
// · 老用户升级后视为关闭、不留痕迹：档位偏好删掉、首页磁贴名单与场景里的残留去掉；
// · 交给内核的规则里没有任何广告列表（内置「拦截有害网站」只拦恶意 / 钓鱼 / 挖矿）；本机旧的广告列表文件删掉；
// · 设置、首页磁贴、诊断、场景、搜索里都不再出现去广告。
// Part of 穿云 (GPLv3).

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/preferences/general_preferences.dart';
import 'package:hiddify/core/preferences/preferences_migration.dart';
import 'package:hiddify/features/muse/data/bundled_compat_rule_sets.dart';
import 'package:hiddify/features/muse/data/bundled_rule_sets.dart';
import 'package:hiddify/features/muse/logic/home_tiles.dart';
import 'package:hiddify/features/muse/logic/scenes.dart';
import 'package:hiddify/features/muse/logic/settings_index.dart';
import 'package:hiddify/features/route_rules/notifier/rules_notifier.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

class _NoAssets extends AssetBundle {
  @override
  Future<ByteData> load(String key) async => throw StateError('no asset $key');

  @override
  Future<T> loadStructuredData<T>(String key, Future<T> Function(String value) parser) => throw UnimplementedError();
}

void main() {
  group('升级迁移：视为关闭、不留痕迹', () {
    test('删档位、磁贴名单去掉 adblock、场景去掉 ad_block；其他不动', () async {
      SharedPreferences.setMockInitialValues({
        'preferences_version': 5, // 1.43 及以前的最后一步
        'muse_ad_block_level': 'strong',
        'muse_home_tile_order': 'speed,adblock,exit',
        'muse_home_tiles_hidden': 'adblock,services',
        'muse_scenes': jsonEncode([
          {'name': '在家', 'route_mode': 'rule', 'ad_block': 'strong', 'gemini_route': true},
        ]),
        'muse_keep_alive': true,
      });
      final sp = await SharedPreferences.getInstance();
      await PreferencesMigration(sharedPreferences: sp).migrate();
      expect(sp.getInt('preferences_version'), 6);
      expect(sp.containsKey('muse_ad_block_level'), isFalse);
      expect(sp.getString('muse_home_tile_order'), 'speed,exit');
      expect(sp.getString('muse_home_tiles_hidden'), 'services');
      final scenes = jsonDecode(sp.getString('muse_scenes')!) as List;
      expect((scenes.single as Map).containsKey('ad_block'), isFalse);
      expect((scenes.single as Map)['route_mode'], 'rule');
      expect(sp.getBool('muse_keep_alive'), isTrue);
      expect(museParseScenes(sp.getString('muse_scenes')!).single.name, '在家');
    });
    test('读不懂的场景原样留着；没有残留时什么都不写', () async {
      expect(MuseRemovedAdBlockV144Migration.dropSceneField('坏'), '坏');
      expect(MuseRemovedAdBlockV144Migration.dropTile('adblock'), '');
      SharedPreferences.setMockInitialValues({'preferences_version': 5, 'muse_home_tile_order': 'speed,exit'});
      final sp = await SharedPreferences.getInstance();
      await PreferencesMigration(sharedPreferences: sp).migrate();
      expect(sp.getString('muse_home_tile_order'), 'speed,exit');
      expect(sp.containsKey('muse_scenes'), isFalse);
    });
    test('新装：一路迁到最后一步，也没有去广告的键', () async {
      SharedPreferences.setMockInitialValues({});
      final sp = await SharedPreferences.getInstance();
      await PreferencesMigration(sharedPreferences: sp).migrate();
      expect(sp.getKeys().where((k) => k.contains('ad_block')), isEmpty);
      expect(museDefaultHiddenTiles, isNot(contains('adblock')));
    });
  });

  group('规则：交给内核的没有广告列表', () {
    test('内置规则只拦恶意 / 钓鱼 / 挖矿；名称改为「拦截有害网站」', () {
      final r = BuiltinRule.blockAds.rule;
      expect(r.ruleSets.where((s) => s.contains('ads')), isEmpty);
      expect(r.ruleSets, hasLength(5));
      final zh = File('assets/translations/zh-CN.i18n.json').readAsStringSync();
      expect(zh, contains('"blockAds": "拦截有害网站"'));
      expect(zh, isNot(contains('拦截广告')));
    });
    test('随包规则集不含广告列表；资源也删了', () {
      expect(museBundledRuleSets, isNot(contains('geosite-category-ads-all')));
      expect(museCompatBundledRuleSets, isNot(contains('geosite-category-ads-all')));
      expect(File('assets/rule-sets/geosite-category-ads-all.srs').existsSync(), isFalse);
      expect(File('assets/rule-sets-compat/geosite-category-ads-all.mrs').existsSync(), isFalse);
      expect(museObsoleteRuleSets, contains('geosite-category-ads-all'));
    });
    test('本机旧的广告列表文件安装时删掉（两种内核）', () async {
      final base = Directory.systemTemp.createTempSync('cy_ads_');
      addTearDown(() => base.deleteSync(recursive: true));
      final old = File(p.join(base.path, 'rule-sets', 'geosite-category-ads-all.srs'))..createSync(recursive: true);
      final keep = File(p.join(base.path, 'rule-sets', 'geosite-malware.srs'))..createSync(recursive: true);
      await museInstallBundledRuleSets(base.path, bundle: _NoAssets());
      expect(old.existsSync(), isFalse);
      expect(keep.existsSync(), isTrue);
      final compat = File(museCompatRuleSetPath(base.path, 'geosite-category-ads-all'))..createSync(recursive: true);
      await museInstallBundledCompatRuleSets(base.path, bundle: _NoAssets());
      expect(compat.existsSync(), isFalse);
    });
    test('配置组装不再套去广告档；Gemini 规则不再单独拦广告域名', () {
      final cfg = File('lib/features/settings/data/config_option_repository.dart').readAsStringSync();
      expect(cfg, isNot(contains('museApplyAdBlockLevel')));
      expect(cfg, isNot(contains('museAdBlockLevel')));
      expect(cfg, isNot(contains('adDomains')));
      final gem = File('lib/features/muse/logic/gemini_route.dart').readAsStringSync();
      expect(gem, isNot(contains('muse:gemini:ads')));
    });
  });

  group('界面：哪里都不再有去广告', () {
    test('首页磁贴、设置页、诊断入口、场景、搜索', () {
      expect(MuseHomeTile.values.map((e) => e.key), isNot(contains('adblock')));
      expect(museParseTileOrder('adblock,speed').first, MuseHomeTile.speed);
      expect(museSettingEntries.where((e) => e.title.contains('广告')), isEmpty);
      final routing = File('lib/features/muse/settings/routing_pages.dart').readAsStringSync();
      expect(routing, isNot(contains("ValueKey('ad_block_level')")));
      expect(routing, isNot(contains("ValueKey('ad_block_test')")));
      expect(File('lib/features/muse/settings/ad_test_sheet.dart').existsSync(), isFalse);
      expect(File('lib/features/muse/logic/ad_test.dart').existsSync(), isFalse);
      final scenes = File('lib/features/muse/logic/scenes.dart').readAsStringSync();
      expect(scenes, isNot(contains("'ad_block':")));
      // lib 里还写「去广告」的只能是注释与更新说明
      for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
        if (f.path.endsWith('changelog.dart')) continue;
        for (final (i, line) in f.readAsLinesSync().indexed) {
          final code = line.split('//').first;
          expect(code.contains('去广告'), isFalse, reason: '${f.path}:${i + 1}');
        }
      }
    });
  });
}
