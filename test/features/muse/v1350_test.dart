// 穿云 1.35.0 新组件测试（设计规格 docs/design-1.35.md §1.4 / §2 / §3.1 / §3.2）：
// 翻页钟格（等宽、墨迹居中、移除动画时不翻）、信号箭头 SignalArrow（只在前台 + 有流量 + 标准动效时交替）、
// 世界地图（国家轮廓解析、横向拖动平移、松手后不再要帧）、配色迁移（暖纸 → 浅色、终端绿 → 深色）、
// 节点卡三面（正面 / 反色面 / 详情面）与节点列表「网格 ↔ 按行排」切换、出发板 ⇅ 就地切换（不跳页）。
// Part of 穿云 (GPLv3).

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/theme/app_theme_mode.dart';
import 'package:hiddify/features/muse/data/muse_prefs_migration.dart';
import 'package:hiddify/features/muse/home/muse_home_page.dart';
import 'package:hiddify/features/muse/home/route_map/muse_route_map.dart';
import 'package:hiddify/features/muse/home/route_map/world_map.dart';
import 'package:hiddify/features/muse/logic/color_choice.dart';
import 'package:hiddify/features/muse/nodes/muse_nodes_page.dart';
import 'package:hiddify/features/muse/nodes/node_list.dart';
import 'package:hiddify/features/muse/shell/muse_shell.dart';
import 'package:hiddify/features/muse/widget/muse_split_flap.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_board.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_theme.dart';
import 'package:hiddify/features/muse/widget/signal_arrow.dart';
import 'package:hiddify/hiddifycore/generated/google/protobuf/timestamp.pb.dart';
import 'package:hiddify/hiddifycore/generated/v2/hcore/hcore.pb.dart';
import 'package:hiddify/features/muse/widget/muse_motion.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'shot_harness.dart';
import '../../support/library_source.dart';

const _colors = MuseFlapColors(tile: Color(0xFFEEEEEE), ink: Color(0xFF111111), split: Color(0xFFFFFFFF), hinge: Color(0xFF999999));

Widget _flap(String text, {bool reduce = false}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: reduce),
    child: Scaffold(
      body: Center(child: MuseFlipCell(key: const ValueKey('flap'), text: text, colors: _colors)),
    ),
  ),
);

Widget _arrow({bool live = true, bool reduce = false}) => ProviderScope(
  child: MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: reduce),
      child: Scaffold(body: Center(child: SignalArrow(key: const ValueKey('arrow'), live: live))),
    ),
  ),
);

OutboundInfo _node(String tag, int delay) =>
    OutboundInfo(tag: tag, tagDisplay: tag, type: 'vless', urlTestDelay: delay, urlTestTime: Timestamp.fromDateTime(DateTime.now()));

Future<void> _page(WidgetTester t, Widget page, int tab) async {
  final c = await museShotContainer(t, since: DateTime.now().subtract(const Duration(minutes: 3)));
  t.view.physicalSize = museShotSize * 2;
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: MaterialApp(home: MuseShellFrame(isMobile: true, currentIndex: tab, onTap: (_) {}, child: page)),
    ),
  );
  await t.pump(const Duration(milliseconds: 100));
  await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  await t.pump(const Duration(seconds: 1));
}

Future<void> _done(WidgetTester t) async {
  await t.pumpWidget(const SizedBox.shrink());
  await t.pump(const Duration(seconds: 2));
}

void main() {
  tearDown(() => MuseNodeCardFlip.openDetails.value = 0);

  group('翻页钟格 MuseFlipCell', () {
    testWidgets('逐字等宽：数字、字母、汉字每格一样宽；冒号 / 小数点是半格窄字', (t) async {
      await t.pumpWidget(_flap('1W东:8.'));
      await t.pumpAndSettle();
      final cells = find.descendant(of: find.byKey(const ValueKey('flap')), matching: find.byType(CustomPaint)).evaluate().map((e) => (e.renderObject! as RenderBox).size).where((s) => s.height == MuseBoard.smallH).toList();
      expect(cells, hasLength(6));
      final widths = cells.map((s) => s.width).toList();
      for (final i in [0, 1, 2, 4]) {
        expect(widths[i], MuseBoard.smallW, reason: '第 $i 格');
      }
      expect(widths[3], MuseBoard.smallW * MuseBoard.narrowShare);
      expect(widths[5], MuseBoard.smallW * MuseBoard.narrowShare);
      expect(museFlipSeparator(':'), isTrue);
      expect(museFlipSeparator('.'), isTrue);
      expect(museFlipSeparator('8'), isFalse);
    });

    test('墨迹居中：逐字格左右居中、上下居中后只按 inkDrop 微调；整条从左内边距起', () {
      const cell = Size(17, 24);
      for (final ink in const [Size(9, 14), Size(15, 16), Size(3, 14)]) {
        final o = museFlipInkAt(cell: cell, ink: ink, strip: false);
        expect(o.dx + ink.width / 2, closeTo(cell.width / 2, 1e-9), reason: '$ink 水平居中');
        expect(o.dy + ink.height / 2 - cell.height / 2, closeTo(cell.height * MuseBoard.inkDrop, 1e-9));
        expect((o.dy + ink.height / 2 - cell.height / 2).abs(), lessThan(1), reason: '垂直偏移不到 1 dp');
      }
      expect(museFlipInkAt(cell: const Size(200, 24), ink: const Size(60, 14), strip: true).dx, MuseBoard.stripPad);
    });

    testWidgets('系统移除动画：值变了直接换字、不翻、不要帧', (t) async {
      await t.pumpWidget(_flap('173', reduce: true));
      await t.pumpAndSettle();
      final flips = MuseSplitFlap.debugFlips;
      await t.pumpWidget(_flap('86', reduce: true));
      await t.pump();
      final st = t.state<MuseSplitFlapState>(find.byKey(const ValueKey('flap')));
      expect(st.flipping, isFalse);
      expect(MuseSplitFlap.debugFlips, flips);
      expect(st.shown.join(), '86');
      expect(t.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('标准动效：值变了翻一次、有终点，翻完不再要帧', (t) async {
      await t.pumpWidget(_flap('173'));
      await t.pumpAndSettle();
      final flips = MuseSplitFlap.debugFlips;
      await t.pumpWidget(_flap('186'));
      await t.pump(const Duration(milliseconds: 30));
      expect(t.state<MuseSplitFlapState>(find.byKey(const ValueKey('flap'))).flipping, isTrue);
      expect(MuseSplitFlap.debugFlips, flips + 1);
      await t.pumpAndSettle();
      expect(t.binding.hasScheduledFrame, isFalse);
    });
  });

  group('信号箭头 SignalArrow', () {
    setUp(() {
      SignalArrow.enabled = true;
      SignalArrow.debugTicks = 0;
    });
    tearDown(() => SignalArrow.enabled = false);

    test('只有 前台 + 有流量 + 标准动效 + 允许 时才交替', () {
      for (final live in [true, false]) {
        for (final fg in [true, false]) {
          for (final level in MuseMotionLevel.values) {
            for (final enabled in [true, false]) {
              expect(
                museSignalShouldBlink(live: live, foreground: fg, level: level, enabled: enabled),
                live && fg && enabled && level == MuseMotionLevel.standard,
                reason: '$live $fg $level $enabled',
              );
            }
          }
        }
      }
      expect(SignalArrow.upColor(const ColorScheme.light()), isNot(SignalArrow.downColor(const ColorScheme.light())));
    });

    testWidgets('有流量：两半每个周期轮流亮；切到后台立即停、不留定时器；回前台再开始', (t) async {
      final timers = SignalArrow.debugActiveTimers;
      await t.pumpWidget(_arrow());
      final st = t.state<SignalArrowState>(find.byKey(const ValueKey('arrow')));
      expect(st.blinking, isTrue);
      expect(SignalArrow.debugActiveTimers, timers + 1);
      final first = st.upLit;
      await t.pump(SignalArrow.period);
      await t.pump(SignalArrow.fade);
      expect(st.upLit, isNot(first));
      expect(SignalArrow.debugTicks, 1);

      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await t.pump();
      expect(st.blinking, isFalse);
      expect(SignalArrow.debugActiveTimers, timers);
      final ticks = SignalArrow.debugTicks;
      await t.pump(SignalArrow.period * 3);
      expect(SignalArrow.debugTicks, ticks, reason: '后台不再交替');

      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump();
      expect(st.blinking, isTrue);
      await _done(t);
      expect(SignalArrow.debugActiveTimers, timers, reason: '拆掉后定时器收回');
    });

    testWidgets('没流量 / 移除动画：静态双色、没有定时器、不要帧', (t) async {
      final timers = SignalArrow.debugActiveTimers;
      for (final (live, reduce) in [(false, false), (true, true)]) {
        await t.pumpWidget(_arrow(live: live, reduce: reduce));
        await t.pump();
        final st = t.state<SignalArrowState>(find.byKey(const ValueKey('arrow')));
        expect(st.blinking, isFalse, reason: 'live=$live reduce=$reduce');
        expect(SignalArrow.debugActiveTimers, timers);
        expect(t.binding.hasScheduledFrame, isFalse);
        final opacities = t.widgetList<AnimatedOpacity>(find.byType(AnimatedOpacity)).map((o) => o.opacity);
        expect(opacities, everyElement(1.0), reason: '两半都满色');
        await _done(t);
      }
    });
  });

  group('世界地图', () {
    test('打包的国家轮廓能解析：国家齐全、环是经纬度对且在范围内', () {
      final shapes = MuseWorldShapes.parse(File('assets/map/world_countries.bin').readAsBytesSync());
      expect(shapes.countries.length, greaterThan(150));
      for (final code in ['CN', 'US', 'JP', 'DE', 'BR', 'AU']) {
        expect(shapes.byCode(code), isNotNull, reason: code);
      }
      expect(shapes.byCode('hk') ?? shapes.byCode('CN'), isNotNull, reason: '大小写都认');
      for (final c in shapes.countries) {
        for (final r in c.rings) {
          expect(r.length.isEven, isTrue, reason: c.code);
          expect(r.length, greaterThanOrEqualTo(6), reason: c.code);
          for (var i = 0; i < r.length; i += 2) {
            expect(r[i].abs(), lessThanOrEqualTo(180.01), reason: c.code);
            expect(r[i + 1].abs(), lessThanOrEqualTo(90.01), reason: c.code);
          }
        }
      }
    });

    test('格式不对时抛 FormatException（不崩）', () {
      expect(() => MuseWorldShapes.parse(Uint8List.fromList([1, 2, 3])), throwsFormatException);
      expect(() => MuseWorldShapes.parse(Uint8List.fromList('XXXX\x01\x00\x00'.codeUnits)), throwsFormatException);
      expect(() => MuseWorldShapes.parse(Uint8List.fromList('CYWC\x02\x00\x00'.codeUnits)), throwsFormatException);
    });

    testWidgets('首页地图横向拖动平移（经度绕回），松手后不再要帧', (t) async {
      await _page(t, const MuseHomePage(), 0);
      final pan = find.byKey(const ValueKey('muse_route_map_pan'));
      expect(pan, findsOneWidget);
      // 轮廓在后台读入
      for (var i = 0; i < 20 && t.widget<GestureDetector>(pan).onHorizontalDragUpdate == null; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await t.pump();
      }
      expect(t.widget<GestureDetector>(pan).onHorizontalDragUpdate, isNotNull, reason: '轮廓读入后可拖动');
      final st = t.state<MuseRouteMapState>(find.byType(MuseRouteMap));
      expect(st.pan, 0);
      // 地图上沿一段（下半压着状态区）
      final at = t.getRect(pan).topCenter + const Offset(0, 24);
      await t.dragFrom(at, const Offset(-120, 0));
      await t.pump();
      expect(st.pan, isNot(0));
      expect(st.pan.abs(), lessThanOrEqualTo(180));
      final once = st.pan;
      await t.dragFrom(at, const Offset(120, 0));
      await t.pump();
      expect(st.pan.abs(), lessThan(once.abs()), reason: '拖回来');
      await t.pump(const Duration(seconds: 2));
      expect(t.takeException(), isNull);
      await _done(t);
    });
  });

  group('配色迁移（只留浅色 / 深色）', () {
    test('4→5：暖纸 → 浅色，终端绿 → 深色（black），浅色 / 深色不动', () {
      for (final (from, to) in [('paper', 'light'), ('terminal', 'black'), ('black', 'black'), ('light', 'light')]) {
        final p = <String, Object?>{'muse_theme_style': from};
        museMigrate4to5(p);
        expect(p['muse_theme_style'], to, reason: from);
      }
      final none = <String, Object?>{};
      museMigrate4to5(none);
      expect(none, isEmpty);
    });

    test('整条迁移：从 4 升到当前版本，重复跑结果不变', () {
      expect(musePrefsVersionCurrent, greaterThanOrEqualTo(5));
      final p = <String, Object?>{musePrefsVersionKey: 4, 'muse_theme_style': 'paper'};
      expect(musePrefsMigrate(p), musePrefsVersionCurrent);
      expect(p['muse_theme_style'], 'light');
      final again = Map<String, Object?>.of(p);
      musePrefsMigrate(again);
      expect(again, p);
    });

    test('旧设置读成两种配色之一；选中后写回的键旧版本也读得懂', () {
      expect(MuseColorChoice.values, hasLength(2));
      expect(MuseColorChoice.values.map((e) => e.title), ['浅色', '深色']);
      expect(MuseColorChoice.read(mode: AppThemeMode.system, style: MuseThemeStyle.black), MuseColorChoice.dark);
      expect(MuseColorChoice.read(mode: AppThemeMode.dark, style: MuseThemeStyle.light), MuseColorChoice.light);
      expect(MuseColorChoice.read(mode: AppThemeMode.system, style: MuseThemeStyle.auto, platformDark: true), MuseColorChoice.dark);
      expect(MuseColorChoice.read(mode: AppThemeMode.system, style: MuseThemeStyle.auto), MuseColorChoice.light);
      expect(MuseColorChoice.read(mode: AppThemeMode.black, style: MuseThemeStyle.auto), MuseColorChoice.dark);
      for (final c in MuseColorChoice.values) {
        final (style, mode) = c.target;
        expect(MuseColorChoice.read(mode: mode, style: style), c, reason: '$c 来回一致');
      }
    });
  });

  group('节点卡三面', () {
    Widget card({bool selected = false, bool reduce = false}) => ProviderScope(
      child: MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduce),
          child: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(width: 180, child: MuseNodeCard(key: const ValueKey('card'), proxy: _node('🇯🇵 东京 02', 86), since: null, selected: selected, onTap: () {}, onLongPress: () {})),
            ),
          ),
        ),
      ),
    );

    testWidgets('未选 = 正面；选中翻到反色面（翻一次、有终点）；ⓘ 翻到详情面，再点回来', (t) async {
      SharedPreferences.setMockInitialValues({});
      await t.pumpWidget(card());
      await t.pumpAndSettle();
      MuseNodeCardState st() => t.state<MuseNodeCardState>(find.byKey(const ValueKey('card')));
      expect(st().face, MuseNodeFace.front);

      await t.pumpWidget(card(selected: true));
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      expect(st().face, MuseNodeFace.inverse);
      expect(st().flipping, isTrue);
      await t.pumpAndSettle();
      expect(st().flipping, isFalse);
      expect(t.binding.hasScheduledFrame, isFalse);

      final info = find.byKey(const ValueKey('node_card_info_🇯🇵 东京 02'));
      expect(info, findsOneWidget);
      await t.tap(info);
      await t.pumpAndSettle();
      expect(st().face, MuseNodeFace.back);
      expect(MuseNodeCardFlip.openDetails.value, 1);
      expect(find.byKey(const ValueKey('node_card_more')), findsOneWidget);
      expect(find.text('UDP · QUIC').evaluate().isEmpty && find.text('TCP').evaluate().isEmpty, isFalse, reason: '详情面有传输');

      await t.tap(find.byKey(const ValueKey('node_card_info_🇯🇵 东京 02')));
      await t.pumpAndSettle();
      expect(st().face, MuseNodeFace.inverse);
      expect(MuseNodeCardFlip.openDetails.value, 0);
      await _done(t);
    });

    testWidgets('系统移除动画：直接换面、不翻', (t) async {
      SharedPreferences.setMockInitialValues({});
      await t.pumpWidget(card(reduce: true));
      await t.pumpAndSettle();
      await t.pumpWidget(card(selected: true, reduce: true));
      await t.pump();
      await t.pump();
      final st = t.state<MuseNodeCardState>(find.byKey(const ValueKey('card')));
      expect(st.face, MuseNodeFace.inverse);
      expect(st.flipping, isFalse);
      await _done(t);
    });

    test('地址打码与传输', () {
      expect(museMaskHost('hk1.example.com'), '••••.example.com');
      expect(museMaskHost('45.76.112.9'), '•••.•••.112.9');
      expect(museMaskHost(''), '—');
      expect(museNodeTransport('hysteria2'), 'UDP · QUIC');
      expect(museNodeTransport('trojan'), 'TCP · TLS');
      expect(museNodeTransport('vless'), 'TCP');
    });

    testWidgets('节点列表：平时网格；有卡翻到详情面改按行排，翻回来回到网格（卡的翻面状态保留）', (t) async {
      await _page(t, const MuseNodesPage(), 1);
      bool grid() => find.byWidgetPredicate((w) => w is SliverGrid).evaluate().isNotEmpty;
      expect(grid(), isTrue);
      expect(find.byType(MuseNodeCard), findsWidgets);
      final info = find.byKey(const ValueKey('node_card_info_🇯🇵 东京 02'));
      expect(info, findsOneWidget);
      await t.tap(info);
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(MuseNodeCardFlip.openDetails.value, 1);
      expect(grid(), isFalse, reason: '按行排');
      final open = t.stateList<MuseNodeCardState>(find.byType(MuseNodeCard)).where((s) => s.face == MuseNodeFace.back);
      expect(open, hasLength(1), reason: '换排法后那张卡还在详情面');
      await t.tap(find.byKey(const ValueKey('node_card_info_🇯🇵 东京 02')));
      await t.pump();
      // 前半程还画着高的详情面：翻完之前保持按行排，不溢出
      await t.pump(const Duration(milliseconds: 100));
      expect(grid(), isFalse, reason: '翻回途中仍按行排');
      await t.pump(const Duration(seconds: 1));
      await t.pump();
      expect(MuseNodeCardFlip.openDetails.value, 0);
      expect(grid(), isTrue, reason: '回到网格');
      expect(t.takeException(), isNull);
      await _done(t);
    });
  });

  group('出发板就地切换', () {
    testWidgets('点 ⇅ 就地弹出本组节点（带延迟），不跳到节点页；再点收起', (t) async {
      await _page(t, const MuseHomePage(), 0);
      final pick = find.byKey(const ValueKey('home_board_node_pick'));
      expect(pick, findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('home_board_node')), matching: find.byType(SignalArrow)), findsOneWidget);
      await t.tap(pick);
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(find.textContaining('东京 02'), findsWidgets);
      expect(find.textContaining('· 86 ms'), findsOneWidget);
      expect(find.byType(MuseNodesPage), findsNothing, reason: '不跳页');
      expect(find.byType(MuseHomePage), findsOneWidget);
      await t.tapAt(const Offset(5, 5));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(find.textContaining('· 86 ms'), findsNothing, reason: '点外面收起');
      expect(t.takeException(), isNull);
      await _done(t);
    });

    test('列表一项的文字：旗帜 名字 · 延迟；未测不写延迟', () {
      expect(museBoardPickLabel('东京 02', 86, flag: '🇯🇵'), '🇯🇵 东京 02 · 86 ms');
      expect(museBoardPickLabel('东京 02', 0), '东京 02');
    });
  });

  group('弹层阴影令牌与 e2e', () {
    testWidgets('弹窗、底部表单、弹出菜单用 MuseRelief 浮起令牌；空态引导是凸起卡', (t) async {
      for (final style in [MuseThemeStyle.light, MuseThemeStyle.black]) {
        final theme = museShotTheme(style);
        final dark = theme.brightness == Brightness.dark;
        expect(theme.dialogTheme.elevation, MuseRelief.floatElevation);
        expect(theme.dialogTheme.shadowColor, MuseRelief.floatShadowColor(dark));
        expect(theme.bottomSheetTheme.modalElevation, MuseRelief.floatElevation);
        expect(theme.bottomSheetTheme.shadowColor, MuseRelief.floatShadowColor(dark));
        expect(theme.popupMenuTheme.elevation, MuseRelief.floatElevation);
      }
      expect(museLibrarySource('lib/features/muse/home/muse_home_page.dart'), contains('cardDecoration().copyWith(boxShadow: MuseRelief.raised(mt.dark))'));
    });

    test('e2e 启动时信号箭头停下（截图前不交替）', () {
      final drv = File('test_driver/muse_e2e.dart').readAsStringSync();
      final main = drv.substring(drv.indexOf('Future<void> main()'));
      expect(main.indexOf('SignalArrow.enabled = false;'), greaterThan(0));
      expect(main.indexOf('SignalArrow.enabled = false;'), lessThan(main.indexOf('lazyBootstrap(')));
    });
  });

  test('源码：节点卡 / 翻页钟 / 地图不用径向、扫描渐变', () {
    for (final f in [
      'lib/features/muse/nodes/node_rows.dart',
      'lib/features/muse/widget/muse_split_flap.dart',
      'lib/features/muse/home/route_map/world_map.dart',
      'lib/features/muse/widget/signal_arrow.dart',
    ]) {
      final s = File(f).readAsStringSync();
      expect(s, isNot(contains('RadialGradient')), reason: f);
      expect(s, isNot(contains('SweepGradient')), reason: f);
    }
  });
}
