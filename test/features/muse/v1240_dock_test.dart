// 穿云 1.24.0 首页：手机首页 = 更高的航图 + 底部连接条（连接钮与当前节点搬到底栏上方）。
// Part of 穿云 (GPLv3).

import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/data/changelog.dart';
import 'package:hiddify/features/muse/home/muse_home_page.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_home.dart';

import '../../support/library_source.dart';

String _src(String p) => museLibrarySource(p); // 1.35.2 #8：大文件拆成 part，按整库读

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

    // 1.35.0（规格 §3.1 / §5 去重）：底部「当前节点」浮条删去（与出发板「节点」行重复、压住下方卡片），
    // 连接键回到出发板状态行；当前节点在出发板「节点」行（⇅ 就地切换）。检查不删，改断言新位置。
    test('源码契约：1.35.0 浮条删去，连接键在出发板，节点行就地切换；连接逻辑共用，无定时器 / 常驻动画', () {
      final s = _src('lib/features/muse/home/muse_home_page.dart');
      expect(s, contains('const dock = false;'));
      expect(s, isNot(contains('class MuseConnectDock')));
      expect(s, isNot(contains("ValueKey('home_connect_dock')")));
      expect(s, isNot(contains('_HeroNodeRow(')));
      // 连接键：出发板状态行右侧的实体按键，与原来的浮条共用同一段连接逻辑
      expect(s, contains("key: const ValueKey('home_connect_switch')"));
      expect(s, contains('_museToggleConnect(ref, action)'));
      expect(s, contains('onTap: switchEnabled ? toggle : null,'));
      expect(s, contains('RepaintBoundary(child: MuseDepartureBoard(pad: pad, board: board))'));
      // 节点行 / 订阅行：⇅ 就地切换
      final board = _src('lib/features/muse/home/departure_board.dart');
      expect(board, contains("tapKey: const ValueKey('home_board_node_pick')"));
      expect(board, contains("tapKey: const ValueKey('home_board_sub_pick')"));
      // 出发板本身无定时器、无循环动画（唯一例外 SignalArrow 在自己的文件里；首页计时器另有测试守住）
      expect(board, isNot(contains('Timer')));
      expect(board, isNot(contains('repeat(')));
      expect(s, isNot(contains('repeat(')));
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
