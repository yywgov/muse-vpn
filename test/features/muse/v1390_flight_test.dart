// 穿云 1.39.0 主题「飞行仪表台」三屏（首页、节点列表、订阅弹层）：
//   · 简繁 × 浅深 × 系统字号 1.0 / 1.5（手机）与桌面窄窗：不溢出、字不被截断（用户自己起的超长名字除外）、
//     标点不避头尾、中文不小于 14；
//   · golden（容差比较）：每屏 简浅 / 简深 / 繁浅 / 繁深 1.0 + 简浅 1.5；
//   · 按效果图的结构都在：刻度盘 + 连接钮 + 状态胶囊 + 时长、当前节点 / 换乘；四格统计 + 筛选片 + 两行条目；
//     订阅大卡 + 24 格流量块 + 其他订阅；
//   · 交互：点眉标换模式、地区片只看该地区、收藏片就是「只看收藏」；没有常驻动画。
// 更新 golden：flutter test --update-goldens test/features/muse/v1390_flight_test.dart（有意改样子时）。
// Part of 穿云 (GPLv3).

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/data/muse_prefs.dart';
import 'package:hiddify/features/muse/home/muse_home_page.dart';
import 'package:hiddify/features/muse/model/route_mode.dart';
import 'package:hiddify/features/muse/nodes/muse_nodes_page.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_flight.dart';
import 'package:hiddify/features/settings/data/config_option_repository.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'flight_harness.dart';
import 'type_harness.dart';

/// 三屏：名字、golden 名、外壳里选中的一级页、页面、是否用四个订阅的测试数据
final _screens = <(String, String, int, Widget, bool)>[
  ('首页', 'home', 0, const MuseHomePage(), false),
  ('节点', 'nodes', 1, const MuseNodesPage(), false),
  ('订阅弹层', 'subs', 1, const MuseFlightSubsShot(), true),
];

/// 用户自己起的超长名字（测试数据故意超长）：一行放不下时省略是预期的
const _allowTruncate = {'一个名字非常长', '一個名字非常長', 'DediRock', '家宽 AI', '家寬 AI'};

List<MuseTypeEnv> get _envs => [
  for (final hant in [false, true])
    for (final dark in [false, true])
      for (final scale in [1.0, 1.5]) MuseTypeEnv(hant: hant, dark: dark, scale: scale, desktop: false),
  const MuseTypeEnv(hant: false, dark: true, scale: 1.0, desktop: true),
  const MuseTypeEnv(hant: true, dark: false, scale: 1.5, desktop: true),
];

bool _golden(MuseTypeEnv e) => !e.desktop && (e.scale == 1.0 || (!e.hant && !e.dark));

final _cjk = RegExp(r'[\u3400-\u9fff]');

/// 屏幕上中文小于 14 的字（全应用规则）。
List<String> _smallCjk(WidgetTester t) {
  final bad = <String>[];
  final screen = Offset.zero & t.view.physicalSize / t.view.devicePixelRatio;
  void walk(InlineSpan span, double? size) {
    final s = span.style?.fontSize ?? size;
    if (span is TextSpan) {
      final text = span.text ?? '';
      if (text.trim().isNotEmpty && s != null && _cjk.hasMatch(text) && s < MuseTextLevel.cjkMin) bad.add('$s 「$text」');
      for (final c in span.children ?? const <InlineSpan>[]) {
        walk(c, s);
      }
    }
  }

  for (final e in find.byType(RichText).evaluate()) {
    final ro = e.renderObject;
    if (ro is! RenderParagraph || !ro.attached || !ro.hasSize) continue;
    final r = MatrixUtils.transformRect(ro.getTransformTo(null), Offset.zero & ro.size);
    if (r.overlaps(screen)) walk(ro.text, null);
  }
  return bad;
}

Future<void> _pump(WidgetTester t, MuseTypeEnv env, (String, String, int, Widget, bool) s) =>
    museTypePump(t, env, s.$3, s.$4, ui: MuseUiTheme.flight, profiles: s.$5 ? museFlightProfiles() : null);

void main() {
  final base = (goldenFileComparator as LocalFileComparator).basedir;
  goldenFileComparator = MuseTolerantComparator(base.resolve('v1390_flight_test.dart'));

  group('三屏排版扫描 + golden', () {
    for (final s in _screens) {
      for (final env in _envs) {
        testWidgets('飞行仪表台 ${s.$1} ${env.name}：不溢出、不截断、中文不小于 14${_golden(env) ? '、golden' : ''}', (t) async {
          final errors = <String>[];
          final old = FlutterError.onError;
          FlutterError.onError = (d) => errors.add(d.exceptionAsString());
          try {
            await _pump(t, env, s);
            final problems = museTypeScan(t, allowTruncate: _allowTruncate)..addAll(_smallCjk(t));
            if (_golden(env)) {
              await expectLater(find.byKey(const ValueKey('type_shot')), matchesGoldenFile('goldens/v1390/${s.$2}_${env.slug}.png'));
            }
            final scroll = find.byType(Scrollable);
            if (scroll.evaluate().isNotEmpty) {
              await t.drag(scroll.first, const Offset(0, -4000), warnIfMissed: false);
              await t.pump(const Duration(milliseconds: 600));
              problems.addAll([...museTypeScan(t, allowTruncate: _allowTruncate), ..._smallCjk(t)].where((e) => !problems.contains(e)));
            }
            expect(errors, isEmpty, reason: '${s.$1} ${env.name}');
            expect(problems, isEmpty, reason: '${s.$1} ${env.name}');
          } finally {
            FlutterError.onError = old;
          }
          await museTypeDone(t);
        });
      }
    }
  });

  group('按效果图的结构', () {
    const env = MuseTypeEnv(hant: false, dark: false, scale: 1, desktop: false);

    testWidgets('首页：眉标、当前节点大标题、刻度盘、圆心连接钮「断开」、可用胶囊、时长、当前节点行（流量 + 延迟胶囊）、换乘三行', (t) async {
      await _pump(t, env, _screens[0]);
      for (final k in ['flight_home', 'flight_eyebrow', 'flight_node_title', 'flight_dial', 'flight_connect_switch', 'flight_state_pill', 'home_timer', 'flight_current_node', 'flight_traffic', 'flight_edit_button']) {
        expect(find.byKey(ValueKey(k)), findsOneWidget, reason: k);
      }
      expect(find.text('穿云 · 规则模式 · 出口 洛杉矶'), findsOneWidget);
      expect(find.text('断开'), findsOneWidget);
      expect(find.text('可用'), findsOneWidget);
      expect(find.text('当前节点'), findsOneWidget);
      expect(find.text('换乘'), findsOneWidget);
      expect(find.text('173 ms'), findsOneWidget); // 当前节点的延迟胶囊
      for (var i = 0; i < 3; i++) {
        expect(find.byKey(ValueKey('flight_transfer_$i')), findsOneWidget);
      }
      expect(find.text('42 ms'), findsOneWidget); // 换乘第一行：同组延迟最低
      // 刻度盘只用描边与线性渐变（禁径向 / 扫描渐变）
      final deco = t.widget<DecoratedBox>(find.byKey(const ValueKey('flight_home'))).decoration as BoxDecoration;
      expect(deco.gradient, isA<LinearGradient>());
      await museTypeDone(t);
    });

    testWidgets('首页：点眉标在规则 / 全局之间切换', (t) async {
      await _pump(t, env, _screens[0]);
      final c = ProviderScope.containerOf(t.element(find.byType(MuseHomePage)));
      expect(c.read(ConfigOptions.museRouteMode), MuseRouteMode.rule);
      await t.tap(find.byKey(const ValueKey('flight_mode_toggle')));
      await t.pump(const Duration(milliseconds: 300));
      expect(c.read(ConfigOptions.museRouteMode), MuseRouteMode.global);
      expect(find.text('穿云 · 全局模式 · 出口 洛杉矶'), findsOneWidget);
      await museTypeDone(t);
    });

    testWidgets('节点：眉标「节点 · 7 个 · 已测 7 / 7」、四格统计、筛选片；点「日本」只看日本，再点「全部」回来', (t) async {
      await _pump(t, env, _screens[1]);
      expect(find.text('节点 · 7 个 · 已测 7 / 7'), findsOneWidget);
      expect(find.byKey(const ValueKey('flight_node_stats')), findsOneWidget);
      expect(find.text('可用'), findsOneWidget);
      expect(find.text('超时'), findsWidgets);
      expect(t.widget<Text>(find.byKey(const ValueKey('flight_stat_0'))).data, '6');
      expect(t.widget<Text>(find.byKey(const ValueKey('flight_stat_1'))).data, '1');
      expect(t.widget<Text>(find.byKey(const ValueKey('flight_stat_2'))).data, '42 ms');
      expect(t.widget<Text>(find.byKey(const ValueKey('flight_stat_3'))).data, '173 ms');
      expect(find.byKey(const ValueKey('flight_chip_all')), findsOneWidget);
      expect(find.byKey(const ValueKey('flight_node_name_🇭🇰 香港 01 IPLC 专线')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('flight_chip_JP')));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const ValueKey('flight_node_name_🇯🇵 东京 02')), findsOneWidget);
      expect(find.byKey(const ValueKey('flight_node_name_🇭🇰 香港 01 IPLC 专线')), findsNothing);
      // 正在用的节点不被地区片藏掉（与筛选的规则相同）
      expect(find.byKey(const ValueKey('flight_node_name_🇺🇸 美国 · DediRock-LosAngeles-01')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('flight_chip_all')));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const ValueKey('flight_node_name_🇭🇰 香港 01 IPLC 专线')), findsOneWidget);
      // 没有常驻动画
      await t.pump(const Duration(seconds: 2));
      expect(SchedulerBinding.instance.transientCallbackCount, 0);
      await museTypeDone(t);
    });

    testWidgets('节点：「收藏」片就是 ⋯ › 筛选里的「只看收藏」', (t) async {
      await museTypePump(t, env, 1, const MuseNodesPage(), ui: MuseUiTheme.flight, prefs: {'muse_favorite_nodes': '🇯🇵 东京 02'});
      final c = ProviderScope.containerOf(t.element(find.byType(MuseNodesPage)));
      expect(find.byKey(const ValueKey('flight_chip_fav')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('flight_chip_fav')));
      await t.pump(const Duration(milliseconds: 300));
      expect(c.read(MusePrefs.protocolFilter), 'f:收藏');
      expect(find.byKey(const ValueKey('flight_node_name_🇭🇰 香港 01 IPLC 专线')), findsNothing);
      await museTypeDone(t);
    });

    testWidgets('订阅弹层：标题「订阅 4 个」、全部更新 / 更多 / 添加；正在用的大卡（到期胶囊、剩余大数、24 格流量块、已用、立即更新）；其他订阅三行', (t) async {
      await _pump(t, env, _screens[2]);
      for (final k in ['subs_panel', 'subs_count', 'subs_update_all', 'subs_more', 'subs_add', 'subs_current_card', 'subs_current_expiry', 'subs_current_left', 'subs_blocks', 'subs_current_update', 'subs_others_caption']) {
        expect(find.byKey(ValueKey(k)), findsOneWidget, reason: k);
      }
      expect(find.text('4 个'), findsOneWidget);
      expect(find.text('30 天后到期'), findsOneWidget);
      expect(find.text('VPS主力 · 正在使用 · 剩余'), findsOneWidget);
      expect(find.text('已用 32.4 GB · 27% · 3 小时前更新'), findsOneWidget);
      expect(find.text('立即更新'), findsOneWidget);
      expect(find.text('其他订阅'), findsOneWidget);
      final blocks = find.descendant(of: find.byKey(const ValueKey('subs_blocks')), matching: find.byType(Container));
      expect(blocks, findsNWidgets(MuseFlightSize.blocks));
      for (final id in ['p0', 'p1', 'p2', 'p3']) {
        expect(find.byKey(ValueKey('subs_row_menu_$id')), findsOneWidget, reason: id);
      }
      expect(find.text('剩 210 GB / 300 GB'), findsOneWidget);
      expect(find.text('本地配置'), findsOneWidget);
      await t.pump(const Duration(seconds: 2));
      expect(SchedulerBinding.instance.transientCallbackCount, 0);
      await museTypeDone(t);
    });
  });
}
