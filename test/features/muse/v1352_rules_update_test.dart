// 穿云 1.35.2 #1：规则集可更新——「更新规则」只在点按或启动时（每天最多一次）检查；逐个下载、逐个校验，
// 失败就退回内置版；已更新的规则集在交给内核的地址后加 ?v=<日期>，内核据此换用新文件；没有轮询。
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/data/rule_set_updater.dart';
import 'package:hiddify/features/muse/logic/rule_set_update.dart';
import 'package:hiddify/hiddifycore/generated/v2/config/route_rule.pb.dart';
import 'package:shared_preferences/shared_preferences.dart';

Uint8List _asset(String name) => File('assets/rule-sets/$name.srs').readAsBytesSync();

/// 一个合法的新版本：同样的 SRS 头，内容是内置版解开后再加一点、重新压缩。
Uint8List _newer(String name) {
  final old = _asset(name);
  final body = ZLibDecoder().convert(old.sublist(4));
  return Uint8List.fromList([...old.sublist(0, 4), ...ZLibEncoder().convert([...body, 0, 1, 2, 3])]);
}

class _DirBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    final f = File(key);
    if (!f.existsSync()) throw StateError('missing $key');
    return ByteData.sublistView(f.readAsBytesSync());
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('校验', () {
    test('内置版与合法新版通过；截断、错误页、别的文件、比内置版小太多都不过', () {
      final cn = _asset('geosite-cn');
      expect(museValidateRuleSet(cn, bundledSize: cn.length), isNull);
      expect(museValidateRuleSet(_newer('geosite-cn'), bundledSize: cn.length), isNull);
      expect(museValidateRuleSet(cn.sublist(0, cn.length ~/ 2), bundledSize: cn.length), isNotNull);
      expect(museValidateRuleSet(Uint8List.fromList('<html>rate limited</html>'.codeUnits)), '不是规则集文件');
      expect(museValidateRuleSet(Uint8List(4)), '文件太小');
      final tiny = Uint8List.fromList([0x53, 0x52, 0x53, 1, ...ZLibEncoder().convert([1, 2, 3])]);
      expect(museValidateRuleSet(tiny, bundledSize: cn.length), contains('小太多'));
    });

    test('随应用提供的每个规则集都能通过校验（与内核读的同一格式）', () {
      for (final f in Directory('assets/rule-sets').listSync().whereType<File>().where((f) => f.path.endsWith('.srs'))) {
        expect(museValidateRuleSet(f.readAsBytesSync()), isNull, reason: f.path);
      }
    });

    test('每天最多一次：没查过 / 昨天查过要查，今天查过不查', () {
      final now = DateTime(2026, 12, 18, 9);
      expect(museRuleSetCheckDue(null, now), isTrue);
      expect(museRuleSetCheckDue('', now), isTrue);
      expect(museRuleSetCheckDue(DateTime(2026, 12, 18, 0, 1).toIso8601String(), now), isFalse);
      expect(museRuleSetCheckDue(DateTime(2026, 12, 17, 23, 59).toIso8601String(), now), isTrue);
    });
  });

  group('更新器', () {
    late Directory dir;
    late SharedPreferences prefs;
    setUp(() async {
      dir = Directory.systemTemp.createTempSync('muse_rs_update');
      Directory('${dir.path}/rule-sets').createSync();
      for (final n in ['geosite-cn', 'geoip-cn', 'geosite-netflix']) {
        File('${dir.path}/rule-sets/$n.srs').writeAsBytesSync(_asset(n));
      }
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
    });
    tearDown(() => dir.deleteSync(recursive: true));

    test('成功的换新版，下载失败 / 校验失败的退回内置版；记录版本与检查时间', () async {
      final asked = <String>[];
      final newCn = _newer('geosite-cn');
      // 先把 geoip-cn 的本机副本弄坏：更新失败时要恢复成内置版
      File('${dir.path}/rule-sets/geoip-cn.srs').writeAsBytesSync([1, 2, 3]);
      final r = await MuseRuleSetUpdater.run(
        baseDir: dir.path,
        prefs: prefs,
        bundle: _DirBundle(),
        now: DateTime(2026, 12, 18, 10),
        names: ['geosite-cn', 'geoip-cn', 'geosite-netflix'],
        fetch: (url, {etag}) async {
          asked.add(url);
          if (url.endsWith('geosite-cn.srs')) return (status: 200, bytes: newCn, etag: '"e1"');
          if (url.endsWith('geoip-cn.srs')) return (status: 404, bytes: Uint8List(0), etag: '');
          return (status: 200, bytes: Uint8List.fromList('<html>blocked</html>'.codeUnits), etag: '');
        },
      );
      expect(asked, [
        '$museHiddifyGeoBase/country/geosite-cn.srs',
        '$museHiddifyGeoBase/country/geoip-cn.srs',
        '${museSingGeositeBase}geosite-netflix.srs',
      ]);
      expect(r.updated, ['geosite-cn']);
      expect(r.reverted.keys, ['geoip-cn', 'geosite-netflix']);
      expect(r.reverted['geoip-cn'], contains('HTTP 404'));
      expect(r.reverted['geosite-netflix'], '不是规则集文件');
      expect(r.summary, '已更新 1 个，2 个更新失败，已用内置版');
      expect(File('${dir.path}/rule-sets/geosite-cn.srs').readAsBytesSync(), newCn);
      expect(File('${dir.path}/rule-sets/geoip-cn.srs').readAsBytesSync(), _asset('geoip-cn'));
      expect(File('${dir.path}/rule-sets/geosite-netflix.srs').readAsBytesSync(), _asset('geosite-netflix'));
      expect(File('${dir.path}/rule-sets/geosite-cn.srs.tmp').existsSync(), isFalse);
      final u = MuseRuleSetUpdates.parse(prefs.getString(museRuleSetUpdatesKey)!);
      expect(u.versionOf('geosite-cn'), '20261218');
      expect(u.entries['geosite-cn']!.etag, '"e1"');
      expect(u.versionOf('geoip-cn'), isNull);
      expect(prefs.getString(museRuleSetLastCheckKey), startsWith('2026-12-18'));

      // 启动检查：今天已查过 → 不下载
      var calls = 0;
      final again = await MuseRuleSetUpdater.runIfDue(
        baseDir: dir.path,
        prefs: prefs,
        bundle: _DirBundle(),
        now: DateTime(2026, 12, 18, 20),
        fetch: (url, {etag}) async {
          calls++;
          return (status: 304, bytes: Uint8List(0), etag: etag ?? '');
        },
      );
      expect(again, isNull);
      expect(calls, 0);

      // 第二天：带着 ETag 问，304 = 没变，版本保留
      final etags = <String?>[];
      final next = await MuseRuleSetUpdater.run(
        baseDir: dir.path,
        prefs: prefs,
        bundle: _DirBundle(),
        now: DateTime(2026, 12, 19, 9),
        names: ['geosite-cn'],
        fetch: (url, {etag}) async {
          etags.add(etag);
          return (status: 304, bytes: Uint8List(0), etag: etag ?? '');
        },
      );
      expect(etags, ['"e1"']);
      expect(next.unchanged, ['geosite-cn']);
      expect(MuseRuleSetUpdates.parse(prefs.getString(museRuleSetUpdatesKey)!).versionOf('geosite-cn'), '20261218');
    });

    test('网络异常（抛错）也退回内置版，不抛到界面', () async {
      File('${dir.path}/rule-sets/geosite-cn.srs').writeAsBytesSync(_newer('geosite-cn'));
      await prefs.setString(museRuleSetUpdatesKey, const MuseRuleSetUpdates({'geosite-cn': (v: '20261201', etag: 'x')}).encode());
      final r = await MuseRuleSetUpdater.run(
        baseDir: dir.path,
        prefs: prefs,
        bundle: _DirBundle(),
        names: ['geosite-cn'],
        fetch: (url, {etag}) async => throw const SocketException('timeout'),
      );
      expect(r.reverted.keys, ['geosite-cn']);
      expect(File('${dir.path}/rule-sets/geosite-cn.srs').readAsBytesSync(), _asset('geosite-cn'));
      expect(MuseRuleSetUpdates.parse(prefs.getString(museRuleSetUpdatesKey)!).entries, isEmpty);
    });
  });

  group('交给内核的地址', () {
    const updates = MuseRuleSetUpdates({'geosite-cn': (v: '20261218', etag: ''), 'geosite-category-ads-all': (v: '20261217', etag: '')});

    test('只给本机更新过的规则集加版本；{region} 按地区查名字；用户自己带查询参数的地址不动', () {
      expect(museVersionedRuleSetUrl('$museHiddifyGeoBase/country/geosite-{region}.srs', updates, region: 'cn'),
          '$museHiddifyGeoBase/country/geosite-{region}.srs?v=20261218');
      expect(museVersionedRuleSetUrl('$museHiddifyGeoBase/country/geoip-{region}.srs', updates, region: 'cn'), '$museHiddifyGeoBase/country/geoip-{region}.srs');
      expect(museVersionedRuleSetUrl('$museHiddifyGeoBase/country/geosite-{region}.srs', updates, region: 'other'),
          '$museHiddifyGeoBase/country/geosite-{region}.srs');
      expect(museVersionedRuleSetUrl('$museHiddifyGeoBase/block/geosite-category-ads-all.srs?v=20261101', updates),
          '$museHiddifyGeoBase/block/geosite-category-ads-all.srs?v=20261217');
      expect(museVersionedRuleSetUrl('https://r.example/geosite-cn.srs?token=1', updates), 'https://r.example/geosite-cn.srs?token=1');
      expect(museStripRuleSetVersion('https://a/geosite-cn.srs?v=20261218'), 'https://a/geosite-cn.srs');
    });

    test('整份规则：没有更新时原样返回；有更新时只改地址、不动原对象', () {
      final rules = [
        Rule(name: 'ads', ruleSets: ['$museHiddifyGeoBase/block/geosite-category-ads-all.srs', '$museHiddifyGeoBase/block/geoip-malware.srs']),
        Rule(name: 'lan', ipCidrs: ['10.0.0.0/8']),
      ];
      expect(identical(museApplyRuleSetVersions(rules, MuseRuleSetUpdates.empty), rules), isTrue);
      final out = museApplyRuleSetVersions(rules, updates);
      expect(out.first.ruleSets, ['$museHiddifyGeoBase/block/geosite-category-ads-all.srs?v=20261217', '$museHiddifyGeoBase/block/geoip-malware.srs']);
      expect(rules.first.ruleSets.first, isNot(contains('?v=')));
      expect(identical(out.last, rules.last), isTrue);
    });
  });

  test('接入点：配置统一加版本；「更新规则」入口；启动时一次性检查、无计时器 / 轮询', () {
    final repo = File('lib/features/settings/data/config_option_repository.dart').readAsStringSync();
    expect(repo, contains('rules: museApplyRuleSetVersions('));
    expect(repo, contains('MuseRuleSetUpdates.parse(ref.watch(MusePrefs.ruleSetUpdates))'));
    final page = File('lib/features/muse/settings/resources_page.dart').readAsStringSync();
    expect(page, contains("ValueKey('res_update_rules')"));
    expect(page, contains("title: '更新规则'"));
    final boot = File('lib/bootstrap.dart').readAsStringSync();
    expect(boot, contains('MuseRuleSetUpdater.runIfDue('));
    expect(boot, contains('Future<void>.delayed(const Duration(seconds: 30)'));
    for (final f in ['lib/features/muse/data/rule_set_updater.dart', 'lib/features/muse/logic/rule_set_update.dart']) {
      final s = File(f).readAsStringSync();
      for (final bad in ['Timer.periodic', 'Stream.periodic', 'Timer(']) {
        expect(s, isNot(contains(bad)), reason: '$f $bad');
      }
    }
    expect(File('test_driver/muse_e2e.dart').readAsStringSync(), contains('MuseRuleSetUpdater.autoCheck = false;'));
  });
}
