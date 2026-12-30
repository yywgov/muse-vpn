// 穿云 1.37.0：排版检查用的页面装配与扫描（v1370_type_test 用）。
// 装配：真字体（MuseSans / MuseHei / MuseHeiTC / Emoji / MaterialIcons）、简繁、浅深、系统字号、手机 / 桌面布局。
// 扫描：溢出（FlutterError）、截断（文字被省略号截掉）、行首标点（避头）与行尾开括号（避尾）。
// Part of 穿云 (GPLv3).

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/app_info/app_info_provider.dart';
import 'package:hiddify/core/localization/locale_extensions.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/localization/zh_hant.dart';
import 'package:hiddify/core/model/app_info_entity.dart';
import 'package:hiddify/core/model/environment.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/core/theme/app_theme.dart';
import 'package:hiddify/core/theme/app_theme_mode.dart';
import 'package:hiddify/features/connection/model/connection_status.dart';
import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/muse/desktop/hotkeys.dart';
import 'package:hiddify/features/muse/desktop/on_demand.dart';
import 'package:hiddify/features/muse/home/exit_card.dart';
import 'package:hiddify/features/muse/home/home_data.dart';
import 'package:hiddify/features/muse/home/reachability.dart';
import 'package:hiddify/features/muse/local_api/local_api_client.dart';
import 'package:hiddify/features/muse/local_api/local_api_providers.dart';
import 'package:hiddify/features/muse/logic/core_kind.dart';
import 'package:hiddify/features/muse/logic/exit_check.dart';
import 'package:hiddify/features/muse/shell/muse_shell.dart';
import 'package:hiddify/features/muse/widget/muse_common.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_flight.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/features/profile/overview/profiles_notifier.dart';
import 'package:hiddify/gen/translations.g.dart';
import 'package:hiddify/hiddifycore/generated/google/protobuf/timestamp.pb.dart';
import 'package:hiddify/hiddifycore/generated/v2/hcore/hcore.pb.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:hiddify/features/muse/logic/home_tiles.dart' show museDebugNow;
import 'package:hiddify/features/muse/home/muse_home_page.dart' show museGlobeClockProvider, museGlobeHomeProvider;
import 'package:hiddify/features/muse/home/route_map/route_geo.dart' show museHomeCity;
import 'package:shared_preferences/shared_preferences.dart';

import 'shot_harness.dart' show museGlobeTestNow;

/// 一种排版环境：简繁 × 浅深 × 字号 × 布局。
class MuseTypeEnv {
  const MuseTypeEnv({required this.hant, required this.dark, required this.scale, required this.desktop});

  final bool hant;
  final bool dark;
  final double scale;

  /// 桌面布局（Windows / macOS 同一套：侧栏 + 宽窗口）；否则手机布局（Android）
  final bool desktop;

  Size get size => desktop ? const Size(1280, 800) : const Size(412, 915);

  String get name => '${hant ? '繁' : '简'}${dark ? '深' : '浅'}${scale == 1 ? '1.0' : scale.toStringAsFixed(1)}${desktop ? '桌面' : '手机'}';

  /// golden 文件名用的 ASCII 名
  String get slug => '${hant ? 'hant' : 'hans'}_${dark ? 'dark' : 'light'}_${(scale * 10).round()}_${desktop ? 'desk' : 'phone'}';

  static List<MuseTypeEnv> get all => [
    for (final desktop in [false, true])
      for (final hant in [false, true])
        for (final dark in [false, true])
          for (final scale in [1.0, 1.5]) MuseTypeEnv(hant: hant, dark: dark, scale: scale, desktop: desktop),
  ];
}

class _Info extends AppInfo {
  @override
  Future<AppInfoEntity> build() async => const AppInfoEntity(
    name: '穿云',
    version: '1.37.0',
    buildNumber: '249',
    release: Release.general,
    operatingSystem: 'android',
    operatingSystemVersion: '14',
    environment: Environment.prod,
  );
}

class _Exit extends MuseExitNotifier {
  _Exit() : super(() => 0) {
    state = const MuseExitResult(info: MuseExitInfo(ip: '45.76.112.9', country: 'US'));
  }
}

class _Reach extends MuseReachNotifier {
  _Reach() : super(() => 0) {
    state = MuseReach.ok;
  }
}

class _History extends MuseSpeedHistory {
  @override
  List<int> build() => [for (var i = 0; i < 30; i++) 1000 * i];
}

class _Profiles extends ProfilesNotifier {
  _Profiles([this.list]);

  /// 1.39.0：测试给的订阅列表；null = 下面的两个默认订阅
  final List<ProfileEntity>? list;

  @override
  Stream<List<ProfileEntity>> build() => Stream.value(list ?? [
    ProfileEntity.remote(id: 'p0', active: true, name: '一个名字非常长的机场订阅（备用线路 · 每月 200 GB）', url: 'https://sub.example.com/p0', lastUpdate: DateTime(2026, 10)),
    ProfileEntity.remote(id: 'p1', active: false, name: '订阅 1', url: 'https://sub.example.com/p1', lastUpdate: DateTime(2026, 10)),
  ]);
}

final _t0 = Timestamp.fromDateTime(DateTime(2026, 12, 20, 2));

OutboundInfo _node(String tag, String type, int delay, {bool group = false, String pick = ''}) =>
    OutboundInfo(tag: tag, tagDisplay: tag, type: type, isGroup: group, urlTestDelay: delay, urlTestTime: _t0, groupSelectedTagDisplay: pick);

/// 节点：有长名字（英文 + 数字 + 分隔点）、中英混排、纯中文
OutboundGroup museTypeGroup() => OutboundGroup(
  tag: 'select',
  type: 'selector',
  selected: '🇺🇸 美国 · DediRock-LosAngeles-01',
  selectable: true,
  items: [
    _node('自动选择', 'URLTest', 86, group: true, pick: '🇯🇵 东京 02'),
    _node('🇺🇸 美国 · DediRock-LosAngeles-01', 'hysteria2', 173),
    _node('🇯🇵 东京 02', 'vless', 86),
    _node('🇭🇰 香港 01 IPLC 专线', 'vless', 42),
    _node('🇸🇬 新加坡 03', 'trojan', 61),
    _node('🇩🇪 法兰克福 01', 'shadowsocks', 238),
    _node('🇹🇼 台北 HiNet 家宽 1.5x', 'vmess', 1052),
    _node('🇬🇧 伦敦 01', 'anytls', 65535),
  ],
);

MuseConn _conn(int i) => MuseConn(
  id: 'c$i',
  host: 'host$i.example.com',
  destination: '1.2.3.4:443',
  network: 'tcp',
  inbound: 'mixed',
  chains: const ['🇭🇰 香港 01 IPLC 专线'],
  rule: 'final',
  process: '',
  upload: i,
  download: i * 10,
  start: DateTime.now(),
);

bool _fontsLoaded = false;

/// 加载 App 打包的字体（含 1.37.0 的繁中 MuseHeiTC）和 Material 图标字体。
Future<void> museTypeLoadFonts() async {
  if (_fontsLoaded) return;
  _fontsLoaded = true;
  for (final fam in ['MuseSans', 'MuseHei', 'MuseHeiTC']) {
    final l = FontLoader(fam);
    for (final f in Directory('assets/fonts').listSync().whereType<File>().where((f) => f.uri.pathSegments.last.startsWith('$fam-') && f.path.endsWith('.ttf'))) {
      l.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
    }
    await l.load();
  }
  await (FontLoader('Emoji')..addFont(Future.value(ByteData.sublistView(File('assets/fonts/Emoji.ttf').readAsBytesSync())))).load();
  final root = Platform.environment['FLUTTER_ROOT'] ?? '';
  final icons = File('$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (icons.existsSync()) await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())))).load();
}

ProviderContainer? _live;

/// 装上 [page]（[tab] = 外壳里选中的一级页），按 [env] 设简繁、深浅、字号与窗口。
/// 1.39.0：[ui] = 主题风格（默认经典，原有调用不变）。
/// 1.40.0：[size] = 换一个窗口大小（如 320 宽的窄屏；默认按 [env]）。
Future<void> museTypePump(WidgetTester t, MuseTypeEnv env, int tab, Widget page, {MuseUiTheme ui = MuseUiTheme.classic, Map<String, Object> prefs = const {}, List<ProfileEntity>? profiles, Size? size}) async {
  await t.runAsync(museTypeLoadFonts);
  MuseZh.debugSet(hant: env.hant);
  // 1.44.0：到期天数按固定的「现在」算（与地球同一时刻），golden 不随运行日期变
  museDebugNow = museGlobeTestNow;
  SharedPreferences.setMockInitialValues({'muse_node_sort': 'delay', 'muse_motion': 'off', if (ui != MuseUiTheme.classic) museUiThemeKey: ui.key, ...prefs});
  final sp = await SharedPreferences.getInstance();
  final history = MuseRequestHistory();
  for (var i = 0; i < 12; i++) {
    history.add(_conn(1000 + i));
  }
  final c = ProviderContainer(
    overrides: [
      // 1.44.0 航线地球：固定「现在」（2026-12-31 01:46 北京时间）与本机城市（上海），截图与 golden 不随运行时刻变
      museGlobeClockProvider.overrideWithValue(museGlobeTestNow),
      museGlobeHomeProvider.overrideWithValue(museHomeCity),
      sharedPreferencesProvider.overrideWith((ref) async => sp),
      appInfoProvider.overrideWith(_Info.new),
      museConnectionProvider.overrideWithValue(const AsyncData(Connected())),
      museConnectPreparingProvider.overrideWith((ref) => false),
      museRunningProvider.overrideWithValue(true),
      serviceRunningProvider.overrideWithValue(false),
      museHasProfileProvider.overrideWithValue(true),
      museActiveProfileIdProvider.overrideWithValue('p0'),
      museActiveProfileNameProvider.overrideWithValue('一个名字非常长的机场订阅（备用线路 · 每月 200 GB）'),
      museAppVersionProvider.overrideWithValue(null),
      museStatsProvider.overrideWithValue(SystemInfo(uplink: Int64(1024), downlink: Int64(20480), uplinkTotal: Int64(258048), downlinkTotal: Int64(1992294))),
      museNodeGroupProvider.overrideWithValue(AsyncData(museTypeGroup())),
      museConnectedSinceProvider.overrideWith((ref) async => null),
      museEngineVersionProvider.overrideWith((ref) async => null),
      profilesNotifierProvider.overrideWith(() => _Profiles(profiles)),
      museSubInfoProvider.overrideWithValue(SubscriptionInfo(upload: 1, download: 2, total: 120 << 30, expire: DateTime(2027))),
      museSpeedHistoryProvider.overrideWith(_History.new),
      museExitProvider.overrideWith((ref) => _Exit()),
      museReachProvider.overrideWith((ref) => _Reach()),
      museLocalApiProvider.overrideWithValue(null),
      museRunningCoreKindProvider.overrideWithValue(MuseCoreKind.standard),
      museConnectionsProvider.overrideWith((ref) => Stream.value(MuseConnState(connections: [for (var i = 0; i < 12; i++) _conn(i)]))),
      museRequestHistoryProvider.overrideWithValue(history),
      museLogsProvider.overrideWith((ref) => Stream.value([for (var i = 0; i < 12; i++) MuseLogLine('info', 'line $i', DateTime(2026))])),
      museDnsQueriesProvider.overrideWith((ref) => Stream.value(const MuseDnsState())),
      museHotkeysForceProvider.overrideWithValue(true),
      museOnDemandForceProvider.overrideWithValue(true),
    ],
  );
  _live = c;
  await t.runAsync(() => c.read(sharedPreferencesProvider.future));
  await t.runAsync(() => c.read(translationsProvider.future));
  await t.runAsync(() => c.read(appInfoProvider.future));
  t.view.physicalSize = size ?? env.size;
  t.view.devicePixelRatio = 1;
  t.platformDispatcher.textScaleFactorTestValue = env.scale;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(() => MuseZh.debugSet(hant: false));
  final theme = AppTheme(env.dark ? AppThemeMode.dark : AppThemeMode.light, AppLocale.zhCn.preferredFontFamily, fontFallback: const ['Emoji'], ui: ui);
  await t.pumpWidget(
    UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme.lightTheme(null),
        darkTheme: theme.darkTheme(null),
        themeMode: env.dark ? ThemeMode.dark : ThemeMode.light,
        locale: MuseZh.appLocale,
        supportedLocales: MuseZh.supportedLocales,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: RepaintBoundary(
          key: const ValueKey('type_shot'),
          child: MuseShellFrame(isMobile: !env.desktop, currentIndex: tab, onTap: (_) {}, child: page),
        ),
      ),
    ),
  );
  for (var i = 0; i < 4; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await t.pump(const Duration(milliseconds: 300));
  }
}

Future<void> museTypeDone(WidgetTester t) async {
  await t.pumpWidget(const SizedBox.shrink());
  await t.pump(const Duration(minutes: 2));
  _live?.dispose();
  _live = null;
  await t.pump(const Duration(minutes: 2));
  museDebugNow = null;
}

/// 避头：不该出现在行首的标点。
const museNoLineStart = '，。、：；！？）」』》〉】〕〗’”…—·,.:;!?)]}%';

/// 避尾：不该出现在行尾的开括号 / 开引号。
const museNoLineEnd = '（「『《〈【〔〖‘“([{';

/// 一段已排好的字的问题：截断、行首标点、行尾开括号。
List<String> museParagraphProblems(RenderParagraph p, {Set<String> allowTruncate = const {}}) {
  final out = <String>[];
  final text = p.text.toPlainText(includeSemanticsLabels: false, includePlaceholders: false);
  if (text.trim().isEmpty || !p.attached || !p.hasSize) return out;
  if (p.didExceedMaxLines && !allowTruncate.any(text.contains)) out.add('截断：「$text」');
  final tp = TextPainter(
    text: p.text,
    textDirection: p.textDirection,
    textAlign: p.textAlign,
    textScaler: p.textScaler,
    maxLines: p.maxLines,
    locale: p.locale,
    strutStyle: p.strutStyle,
    textWidthBasis: p.textWidthBasis,
    textHeightBehavior: p.textHeightBehavior,
  )..layout(maxWidth: p.size.width + 0.01);
  final plain = tp.plainText;
  var pos = 0;
  var guard = 0;
  while (pos < plain.length && guard++ < 200) {
    final b = tp.getLineBoundary(TextPosition(offset: pos));
    if (b.start > 0 && b.start < plain.length) {
      final c = plain[b.start];
      final prev = plain[b.start - 1];
      if (museNoLineStart.contains(c) && prev != '\n') out.add('行首标点「$c」：「$text」');
    }
    if (b.end > b.start && b.end < plain.length) {
      final last = plain.substring(b.start, b.end).trimRight();
      if (last.isNotEmpty && museNoLineEnd.contains(last[last.length - 1]) && plain[b.end] != '\n') out.add('行尾开括号「${last[last.length - 1]}」：「$text」');
    }
    pos = b.end > pos ? b.end : pos + 1;
    while (pos < plain.length && (plain[pos] == '\n' || plain[pos] == ' ')) {
      pos++;
    }
  }
  tp.dispose();
  return out;
}

/// 整屏的排版问题（只看屏幕里看得见的段落）。
/// [skipUnder]：这些控件里的字不查截断（连接、日志这类数据密集的列表行：主机名、链路一行放不下时省略，点开看全文）。
List<String> museTypeScan(WidgetTester t, {Set<String> allowTruncate = const {}, Set<String> skipUnder = const {'MuseConnRow', 'MuseDnsRow'}}) {
  final out = <String>{};
  final screen = Offset.zero & t.view.physicalSize / t.view.devicePixelRatio;
  for (final e in find.byType(RichText, skipOffstage: true).evaluate()) {
    final ro = e.renderObject;
    if (ro is! RenderParagraph || !ro.attached || !ro.hasSize) continue;
    final r = MatrixUtils.transformRect(ro.getTransformTo(null), Offset.zero & ro.size);
    if (!r.overlaps(screen)) continue;
    var dense = false;
    e.visitAncestorElements((a) {
      if (skipUnder.contains(a.widget.runtimeType.toString())) dense = true;
      return !dense;
    });
    out.addAll(museParagraphProblems(ro, allowTruncate: allowTruncate).where((p) => !dense || !p.startsWith('截断')));
  }
  return out.toList();
}

/// 容差比较的 golden：逐像素比，RGB 任一通道差超过 [channel] 的像素占比不超过 [ratio] 即算一致
/// （不同 CPU 上字的抗锯齿边缘略有不同；排版变化——换行、移位、截断——远超这个比例）。
class MuseTolerantComparator extends LocalFileComparator {
  MuseTolerantComparator(super.testFile, {this.ratio = 0.006, this.channel = 64, this.blockRatio = 0.005, this.blockChannel = 8});

  final double ratio;
  final int channel;

  /// 1.44.0：块平均比较——平均色差超过 [blockChannel] 的 8×8 块占比不超过 [blockRatio]
  final double blockRatio;
  final int blockChannel;

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    final goldenBytes = await getGoldenBytes(golden);
    final a = await _decode(imageBytes);
    final b = await _decode(Uint8List.fromList(goldenBytes));
    if (a.$1 != b.$1 || a.$2 != b.$2) {
      throw FlutterError('golden $golden 尺寸不同：${a.$1}×${a.$2} ≠ ${b.$1}×${b.$2}');
    }
    var bad = 0;
    for (var i = 0; i < a.$3.length; i += 4) {
      final d = math.max((a.$3[i] - b.$3[i]).abs(), math.max((a.$3[i + 1] - b.$3[i + 1]).abs(), (a.$3[i + 2] - b.$3[i + 2]).abs()));
      if (d > channel) bad++;
    }
    final r = bad / (a.$1 * a.$2);
    if (r > ratio) {
      throw FlutterError('golden $golden 不一致：${(r * 100).toStringAsFixed(2)}% 像素不同（容差 ${(ratio * 100).toStringAsFixed(2)}%）');
    }
    // 1.44.0：再按 8×8 块的平均色比一次。逐像素只算差超过 [channel]（64）的点，深色主题里深色卡片、深色地球
    // 与底色差不到 64，整张卡片出现或消失都看不出来（v1370 桌面首页多了地球卡片仍「通过」）。块平均把字边缘
    // 抗锯齿的细小差别抹平，而成片的颜色变化（卡片、移位、换行）会让很多块的平均色明显不同。
    final bb = _blockDiff(a, b);
    if (bb > blockRatio) {
      throw FlutterError('golden $golden 不一致：${(bb * 100).toStringAsFixed(2)}% 的 8×8 块平均色差超过 $blockChannel（容差 ${(blockRatio * 100).toStringAsFixed(2)}%）');
    }
    return true;
  }

  /// 8×8 块平均色差超过 [blockChannel] 的块占比
  double _blockDiff((int, int, Uint8List) a, (int, int, Uint8List) b) {
    const k = 8;
    final w = a.$1, h = a.$2, bw = w ~/ k, bh = h ~/ k;
    if (bw == 0 || bh == 0) return 0;
    var bad = 0;
    for (var by = 0; by < bh; by++) {
      for (var bx = 0; bx < bw; bx++) {
        final sum = [0, 0, 0];
        for (var y = by * k; y < by * k + k; y++) {
          for (var x = bx * k; x < bx * k + k; x++) {
            final i = (y * w + x) * 4;
            for (var c = 0; c < 3; c++) {
              sum[c] += a.$3[i + c] - b.$3[i + c];
            }
          }
        }
        if (sum.any((v) => v.abs() > blockChannel * k * k)) bad++;
      }
    }
    return bad / (bw * bh);
  }

  static Future<(int, int, Uint8List)> _decode(Uint8List png) async {
    final codec = await ui.instantiateImageCodec(png);
    final frame = await codec.getNextFrame();
    final data = await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final out = (frame.image.width, frame.image.height, data!.buffer.asUint8List());
    frame.image.dispose();
    codec.dispose();
    return out;
  }
}
