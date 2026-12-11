// 穿云 1.24.0 首页：手机首页 = 更高的航图 + 底部连接条（连接钮与当前节点搬到底栏上方）。
// Part of 穿云 (GPLv3).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/data/changelog.dart';
import 'package:hiddify/features/muse/home/muse_home_page.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_home.dart';

String _src(String p) => File(p).readAsStringSync();

void main() {
  group('1.24.0 底部连接条', () {
    test('带连接条的航图更高：卡宽 / 1.7，夹在 200–300；原来的 2.6 / 148–220 不变', () {
      expect(museHeroMapHeight(340, dock: true), MuseHomeA.dockMapMin);
      expect(museHeroMapHeight(450, dock: true), closeTo(450 / 1.7, 0.01));
      expect(museHeroMapHeight(900, dock: true), MuseHomeA.dockMapMax);
      expect(museHeroMapHeight(380), MuseHomeA.mapMin);
      expect(museHeroMapHeight(1200), MuseHomeA.mapMax);
      expect(MuseHomeA.dockMapMin, greaterThan(MuseHomeA.mapMax - 30));
    });

    test('源码契约：条只在手机 / 窄窗的新首页出现，连接逻辑共用，无定时器 / 常驻动画', () {
      final s = _src('lib/features/muse/home/muse_home_page.dart');
      // 1.25.0：经典首页已删，手机 / 窄窗首页都有连接条
      expect(s, contains('final dock = !desk && hasProfile == true && MediaQuery.sizeOf(context).width < museHomeSideListWidth;'));
      expect(s, contains('const MuseConnectDock()'));
      expect(s, contains('_museToggleConnect(ref, action)'));
      expect(s, contains('if (!dock) _HeroNodeRow('));
      expect(s, contains("ValueKey('home_connect_dock')"));
      final start = s.indexOf('class MuseConnectDock');
      final body = s.substring(start, s.indexOf('/// 「规则模式」', start));
      expect(body, isNot(contains('Timer')));
      expect(body, isNot(contains('repeat(')));
      expect(body, isNot(contains('AnimationController')));
    });
  });

  test('版本 1.24.0+231：更新说明最新一条、4 条中文、CHANGELOG.md 2026-12-11', () {
    expect(_src('pubspec.yaml'), matches(RegExp(r'version: 1\.(2[4-9]|[3-9]\d)\.\d+\+\d+')));
    final keys = museChangelog.keys.toList();
    expect(keys.indexOf('1.24.0') + 1, keys.indexOf('1.23.0'));
    expect(museChangelog['1.24.0'], hasLength(4));
    final all = museChangelog['1.24.0']!.join();
    for (final w in ['连接条', '航图', '节点']) {
      expect(all, contains(w), reason: w);
    }
    expect(_src('CHANGELOG.md'), contains('### 1.24.0 - 2026-12-11'));
  });
}
