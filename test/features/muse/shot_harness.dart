// 穿云 1.31.0：真字体渲染 + 墨迹测量工具（测试专用）。
// 加载 App 实际打包的字体（MuseHei = 思源黑体子集 OFL、MuseSans = Inter OFL、MaterialIcons），
// 按手机尺寸渲染整屏，再从像素里量出文字 / 图标的墨迹框（不是行框）。
// Part of 穿云 (GPLv3).
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:fixnum/fixnum.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/core/theme/app_theme.dart';
import 'package:hiddify/core/theme/app_theme_mode.dart';
import 'package:hiddify/features/connection/model/connection_status.dart';
import 'package:hiddify/features/connection/notifier/connection_notifier.dart';
import 'package:hiddify/features/muse/home/exit_card.dart';
import 'package:hiddify/features/muse/home/home_data.dart';
import 'package:hiddify/features/muse/home/reachability.dart';
import 'package:hiddify/features/muse/logic/exit_check.dart';
import 'package:hiddify/features/muse/widget/muse_common.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_theme.dart';
import 'package:hiddify/features/profile/model/profile_entity.dart';
import 'package:hiddify/hiddifycore/generated/v2/hcore/hcore.pb.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:hiddify/features/muse/home/muse_home_page.dart' show museGlobeClockProvider, museGlobeHomeProvider;
import 'package:hiddify/features/muse/home/route_map/route_geo.dart' show museHomeCity;
import 'package:shared_preferences/shared_preferences.dart';

/// 1.44.0：测试里地球与读数用的「现在」（北京时间 2026-12-31 01:46）。
DateTime museGlobeTestNow() => DateTime.utc(2026, 12, 30, 17, 46);

/// 手机基准：412×915 dp、2.2 倍（用户截图的机型约 413×909 dp）
const museShotSize = Size(412, 915);
const museShotDpr = 2.2;

bool _fontsLoaded = false;

/// 加载 App 打包的字体；[noto] 给一个完整 Noto Sans SC 静态字体目录时，额外以 'NotoSC' 族名加载（对照用）。
Future<void> museLoadRealFonts() async {
  if (_fontsLoaded) return;
  _fontsLoaded = true;
  for (final fam in ['MuseSans', 'MuseHei', 'MuseHeiTC']) {
    final l = FontLoader(fam);
    for (final f in Directory('assets/fonts').listSync().whereType<File>().where((f) => f.path.contains('$fam-') && f.path.endsWith('.ttf'))) {
      l.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
    }
    await l.load();
  }
  final emoji = File('assets/fonts/Emoji.ttf');
  if (emoji.existsSync()) await (FontLoader('Emoji')..addFont(Future.value(ByteData.sublistView(emoji.readAsBytesSync())))).load();
  final root = Platform.environment['FLUTTER_ROOT'] ?? '/workspace/tools/flutter-3.47.8';
  final icons = File('$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  if (icons.existsSync()) await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())))).load();
  final notoDir = Directory(Platform.environment['MUSE_NOTO_DIR'] ?? '/workspace/work/fonts/static');
  if (notoDir.existsSync()) {
    final l = FontLoader('NotoSC');
    for (final f in notoDir.listSync().whereType<File>().where((f) => f.path.endsWith('.ttf'))) {
      l.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
    }
    await l.load();
  }
}

ThemeData museShotTheme(MuseThemeStyle style, {String family = MuseFont.cjk}) {
  final t = AppTheme(style == MuseThemeStyle.black ? AppThemeMode.black : AppThemeMode.light, family, style: style, fontFallback: const ['Emoji']);
  return style == MuseThemeStyle.black ? t.darkTheme(null) : t.lightTheme(null);
}

OutboundInfo _node(String tag, String type, int delay) => OutboundInfo(tag: tag, tagDisplay: tag, type: type, urlTestDelay: delay);

OutboundGroup museShotGroup(String selected) => OutboundGroup(
  tag: 'select',
  type: 'selector',
  selected: selected,
  selectable: true,
  items: [
    _node('🇺🇸 美国 · DediRock-HY2', 'hysteria2', 173),
    _node('🇯🇵 东京 02', 'vless', 86),
    _node('🇭🇰 香港 01', 'vless', 42),
    _node('🇸🇬 新加坡 03', 'trojan', 61),
    _node('🇩🇪 法兰克福 01', 'shadowsocks', 238),
  ],
);

class _Exit extends MuseExitNotifier {
  _Exit(MuseExitResult? r) : super(() => 0) {
    state = r;
  }
}

class _Reach extends MuseReachNotifier {
  _Reach() : super(() => 0) {
    state = MuseReach.ok;
  }
}

/// A container with the providers a phone home screen reads, fed with fixed data.
Future<ProviderContainer> museShotContainer(WidgetTester tester, {bool connected = true, Map<String, Object> prefs = const {}, String node = '🇺🇸 美国 · DediRock-HY2', OutboundGroup? group, DateTime? since}) async {
  SharedPreferences.setMockInitialValues({...prefs});
  final sp = await SharedPreferences.getInstance();
  final container = ProviderContainer(
    overrides: [
      // 1.44.0 航线地球：固定「现在」（2026-12-31 01:46 北京时间）与本机城市（上海），截图与 golden 不随运行时刻变
      museGlobeClockProvider.overrideWithValue(museGlobeTestNow),
      museGlobeHomeProvider.overrideWithValue(museHomeCity),
      sharedPreferencesProvider.overrideWith((ref) => sp),
      museConnectionProvider.overrideWithValue(AsyncData(connected ? const Connected() : const Disconnected())),
      museConnectPreparingProvider.overrideWith((ref) => false),
      museRunningProvider.overrideWithValue(connected),
      museHasProfileProvider.overrideWithValue(true),
      museActiveProfileIdProvider.overrideWithValue('p1'),
      museActiveProfileNameProvider.overrideWithValue('vps'),
      museAppVersionProvider.overrideWithValue(null),
      museSubInfoProvider.overrideWithValue(SubscriptionInfo(upload: 1, download: 2, total: 120 << 30, expire: DateTime(2027))),
      museStatsProvider.overrideWithValue(SystemInfo(uplink: Int64(1024), downlink: Int64(20480), uplinkTotal: Int64(258048), downlinkTotal: Int64(1992294))),
      museNodeGroupProvider.overrideWithValue(AsyncData(group ?? museShotGroup(node))),
      museConnectedSinceProvider.overrideWith((ref) async => connected ? (since ?? DateTime.now()) : null),
      museExitProvider.overrideWith((ref) => _Exit(MuseExitResult(info: MuseExitInfo(ip: '45.76.112.9', country: 'US')))),
      museReachProvider.overrideWith((ref) => _Reach()),
    ],
  );
  addTearDown(container.dispose);
  await tester.runAsync(() => container.read(sharedPreferencesProvider.future));
  await tester.runAsync(() => container.read(translationsProvider.future));
  return container;
}

/// The phone screen size; resets after the test.
void museShotView(WidgetTester tester, {Size size = museShotSize, double dpr = museShotDpr}) {
  tester.view.physicalSize = size * dpr;
  tester.view.devicePixelRatio = dpr;
  addTearDown(tester.view.reset);
}

/// An RGBA capture of the RepaintBoundary at [key], in logical-pixel coordinates via [dpr].
class MuseShot {
  MuseShot(this.width, this.height, this.rgba, this.dpr, this.origin);
  final int width;
  final int height;
  final Uint8List rgba;
  final double dpr;
  final Offset origin;

  int _px(int x, int y) {
    final i = (y * width + x) * 4;
    return (rgba[i] << 16) | (rgba[i + 1] << 8) | rgba[i + 2];
  }

  static double _dist(int a, int b) {
    final dr = ((a >> 16) & 255) - ((b >> 16) & 255);
    final dg = ((a >> 8) & 255) - ((b >> 8) & 255);
    final db = (a & 255) - (b & 255);
    return math.sqrt((dr * dr + dg * dg + db * db).toDouble());
  }

  /// Ink bounds (logical) of everything in [rect] that differs from the colour most common along
  /// [rect]'s border by more than [threshold]; null when nothing.
  Rect? ink(Rect rect, {double threshold = 60}) {
    final r = rect.shift(-origin);
    final x0 = math.max(0, (r.left * dpr).floor()), x1 = math.min(width - 1, (r.right * dpr).ceil());
    final y0 = math.max(0, (r.top * dpr).floor()), y1 = math.min(height - 1, (r.bottom * dpr).ceil());
    final counts = <int, int>{};
    for (var x = x0; x <= x1; x++) {
      counts.update(_px(x, y0), (v) => v + 1, ifAbsent: () => 1);
      counts.update(_px(x, y1), (v) => v + 1, ifAbsent: () => 1);
    }
    for (var y = y0; y <= y1; y++) {
      counts.update(_px(x0, y), (v) => v + 1, ifAbsent: () => 1);
      counts.update(_px(x1, y), (v) => v + 1, ifAbsent: () => 1);
    }
    final bg = counts.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
    // weighted ink: anti-aliased edge pixels count by how far they are from the background
    int? minX, maxX, minY, maxY;
    for (var y = y0; y <= y1; y++) {
      for (var x = x0; x <= x1; x++) {
        if (_dist(_px(x, y), bg) > threshold) {
          minX = minX == null ? x : math.min(minX, x);
          maxX = maxX == null ? x : math.max(maxX, x);
          minY = minY == null ? y : math.min(minY, y);
          maxY = maxY == null ? y : math.max(maxY, y);
        }
      }
    }
    if (minX == null) return null;
    return Rect.fromLTRB(minX / dpr, minY! / dpr, (maxX! + 1) / dpr, (maxY! + 1) / dpr).shift(origin);
  }

  void save(String path) {
    // png via dart:ui is async; callers use [museSavePng]
  }
}

Future<MuseShot> museCapture(WidgetTester tester, Finder boundary, {String? savePath}) async {
  late MuseShot shot;
  await tester.runAsync(() async {
    final ro = tester.renderObject<RenderRepaintBoundary>(boundary);
    final image = await ro.toImage(pixelRatio: museShotDpr);
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    shot = MuseShot(image.width, image.height, data!.buffer.asUint8List(), museShotDpr, ro.localToGlobal(Offset.zero));
    if (savePath != null) {
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File(savePath).parent.createSync(recursive: true);
      File(savePath).writeAsBytesSync(png!.buffer.asUint8List());
    }
  });
  return shot;
}

/// Where shots go when MUSE_SHOT_DIR is set (local review); null in CI.
String? museShotPath(String name) {
  final dir = Platform.environment['MUSE_SHOT_DIR'];
  return dir == null ? null : '$dir/$name.png';
}
