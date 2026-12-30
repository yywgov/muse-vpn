// 穿云 1.44.0「环球航线地球」放进连接页（首页）：
// · 飞行仪表台：阅读面「当前节点」下的「航线」一节——大地球（带城市名）+ 距离 / 出口当地时间 / 时差三格读数；
//   宽窗口（≥ 520）地球在左、读数在右。
// · 经典：简洁版「航线」卡片（小地球 + 三行读数），右上 × 可关；设置 › 外观 › 首页卡片 里再打开。
// 本机位置：按系统时区与地区估算（不请求定位权限、不联网）；出口位置沿用路由图的判断（出口 IP 实测优先，否则按节点名）。
// 读数随动画一次性滚动（里程），之后静止；当地时间、晨昏线在重建时算一次，不定时刷新。
// Part of 穿云 (GPLv3).

part of 'muse_home_page.dart';

/// 地球与读数用的「现在」（测试替换成固定时刻）。
final museGlobeClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// 本机城市：按系统时区偏移与系统地区估算（测试替换成固定城市）。
final museGlobeHomeProvider = Provider<MuseCity>((ref) {
  final now = ref.watch(museGlobeClockProvider)();
  return museGuessHomeCity(offset: now.timeZoneOffset, country: PlatformDispatcher.instance.locale.countryCode, utc: now.toUtc());
});

/// 地球卡要的数据。
class MuseGlobeInfo {
  const MuseGlobeInfo({required this.home, required this.exit, required this.connected, required this.now});

  final MuseCity home;
  final MuseExitPlace exit;
  final bool connected;
  final DateTime now;

  MuseCity? get city => exit.city;

  int? get km => city == null ? null : museGreatCircleKm(home.point, city!.point);

  /// 「10,457 km」（[roll] = 里程滚动进度）
  String distance(double roll) => km == null ? '—' : '${museThousands((km! * roll).round())} km';

  /// 「09:46 周三」
  String get localClock => city == null ? '—' : museClockLabel(museLocalTimeOf(city!, now));

  /// 「白天」「夜间」
  String get dayNight => city == null ? '' : (museIsDaytime(city!.point, now) ? '白天' : '夜间');

  /// 「晚 16 小时」
  String get timeDiff => city == null ? '—' : museTimeDiffLabel(museUtcOffsetOf(city!, now), museUtcOffsetOf(home, now));

  /// 「上海 → 洛杉矶 · 实测」
  String get route => city == null ? '${home.name} → 出口位置未知' : '${home.name} → ${city!.name} · ${exit.source.label}';

  /// 读屏一句话
  String get semantics => city == null
      ? '航线：本机${home.name}，出口位置未知'
      : '航线：${home.name}到${city!.name}，距离约 ${distance(1)}，出口当地时间 $localClock，$dayNight，$timeDiff';
}

/// 「10457」→「10,457」
String museThousands(int n) {
  final s = n.abs().toString();
  final b = StringBuffer(n < 0 ? '-' : '');
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

MuseGlobeInfo museGlobeInfoOf(WidgetRef ref) {
  final group = ref.watch(museNodeGroupProvider).valueOrNull;
  final nodeName = museRouteNodeName(group);
  final measured = ref.watch(museExitProvider.select((r) => museExitRegionFor(r, group?.selected)));
  final exit = museResolveExitPlace(nodeName: nodeName, measuredRegion: measured);
  final connected = ref.watch(museConnectionProvider).valueOrNull is Connected;
  return MuseGlobeInfo(home: ref.watch(museGlobeHomeProvider), exit: exit, connected: connected, now: ref.watch(museGlobeClockProvider)());
}

/// 地球上城市名的字（不小于 14；跟系统字号放大，最多 20）。
TextStyle _globeLabelStyle(BuildContext context) => TextStyle(
  fontSize: MediaQuery.textScalerOf(context).scale(14).clamp(14.0, 20.0),
  fontWeight: FontWeight.w600,
  height: 1.2,
  fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily,
  fontFamilyFallback: Theme.of(context).textTheme.bodyMedium?.fontFamilyFallback,
);

// ------------------------------------------------------------------ 飞行仪表台

/// 飞行仪表台阅读面里的「航线」一节。
class MuseFlightGlobe extends ConsumerWidget {
  const MuseFlightGlobe({super.key});

  /// 地球最大直径；宽窗口时地球在左、读数在右
  static const maxDiameter = 300.0;
  static const sideBySide = 520.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final f = MuseFlight.of(context) ?? MuseFlight.light;
    final info = museGlobeInfoOf(ref);
    final palette = f.dark ? MuseGlobePalette.dark(accent: MuseFlight.ok, ink: f.ink) : MuseGlobePalette.light(accent: MuseFlight.ok, ink: f.ink);
    return Semantics(
      key: const ValueKey('flight_globe'),
      container: true,
      label: museZh(info.semantics),
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MuseFlightHeading(title: '航线', meta: info.route, metaKey: const ValueKey('flight_globe_route')),
          LayoutBuilder(
            builder: (context, c) {
              final wide = c.maxWidth >= sideBySide;
              final d = math.min(maxDiameter, wide ? c.maxWidth * 0.5 : c.maxWidth);
              return MuseGlobeScene(
                home: info.home,
                exit: info.city,
                connected: info.connected,
                now: info.now,
                palette: palette,
                diameter: d,
                labelStyle: _globeLabelStyle(context),
                builder: (context, globe, phase) {
                  final stats = [
                    _FlightGlobeStat(key: const ValueKey('globe_distance'), label: '距离', value: info.distance(phase.roll)),
                    _FlightGlobeStat(key: const ValueKey('globe_local_time'), label: '出口当地时间', value: info.localClock, note: info.dayNight),
                    _FlightGlobeStat(key: const ValueKey('globe_time_diff'), label: '时差', value: info.timeDiff),
                  ];
                  if (wide) {
                    return Row(
                      children: [
                        globe,
                        const SizedBox(width: MuseSpace.s16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [for (final (i, s) in stats.indexed) ...[if (i > 0) const SizedBox(height: MuseSpace.s16), s]],
                          ),
                        ),
                      ],
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(child: globe),
                      const SizedBox(height: MuseSpace.s8),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final (i, s) in stats.indexed) ...[if (i > 0) const SizedBox(width: MuseSpace.s12), Expanded(child: s)],
                        ],
                      ),
                    ],
                  );
                },
              );
            },
          ),
        ],
      ),
    );
  }
}

class _FlightGlobeStat extends StatelessWidget {
  const _FlightGlobeStat({super.key, required this.label, required this.value, this.note});

  final String label;
  final String value;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final f = MuseFlight.of(context) ?? MuseFlight.light;
    final n = note;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: MuseFlightType.eyebrow(f)),
        const SizedBox(height: MuseSpace.s4),
        Text(value, style: MuseFlightType.digits(18, FontWeight.w600, f.ink).copyWith(height: 1.25)),
        if (n != null && n.isNotEmpty) Text(n, style: MuseFlightType.meta(f)),
      ],
    );
  }
}

// ------------------------------------------------------------------ 经典

/// 经典首页的「航线」卡片（简洁版：小地球不带城市名，读数三行）；右上 × 关掉。
class MuseGlobeCard extends ConsumerWidget {
  const MuseGlobeCard({super.key});

  static const diameter = 132.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(MusePrefs.globeCard)) return const SizedBox.shrink();
    final mt = MuseTheme.of(context);
    final scheme = Theme.of(context).colorScheme;
    final look = ref.watch(museHomeLookProvider);
    final pad = museDeskWide(context) ? look.padDesk : look.pad;
    final info = museGlobeInfoOf(ref);
    final accent = museBrandOf(context);
    final palette = mt.dark ? MuseGlobePalette.dark(accent: accent, ink: mt.text1) : MuseGlobePalette.light(accent: accent, ink: mt.text1);
    final label = MuseTextLevel.secondary.style(context, color: mt.text2);
    final value = MuseTextLevel.body.style(context, color: mt.text1, weight: FontWeight.w600);
    Widget line(Key key, String l, String v) => Padding(
      key: key,
      padding: const EdgeInsets.symmetric(vertical: museGlobeLineGap),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(l, style: label),
          const SizedBox(width: MuseSpace.s8),
          Expanded(child: Text(v, style: value)),
        ],
      ),
    );
    return Column(
      key: const ValueKey('home_globe'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(MuseSpace.s4, MuseSpace.s4, 0, MuseSpace.s4),
          child: Row(
            children: [
              Expanded(child: Text('航线', style: MuseTextLevel.headline.style(context, color: mt.text1, weight: FontWeight.w600))),
              IconButton(
                key: const ValueKey('home_globe_close'),
                tooltip: museZh('关闭航线卡片（设置 › 外观 里可再打开）'),
                icon: Icon(Icons.close_outlined, color: mt.text2),
                onPressed: () => ref.read(MusePrefs.globeCard.notifier).update(false),
              ),
            ],
          ),
        ),
        DecoratedBox(
          decoration: look.boardShadow(mt.dark),
          child: RepaintBoundary(
            child: DecoratedBox(
              decoration: look.board(scheme: scheme, card: mt.card, line: mt.hairline, dark: mt.dark),
              child: Semantics(
                container: true,
                label: museZh(info.semantics),
                excludeSemantics: true,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(pad - MuseSpace.s8, MuseSpace.s8, pad, MuseSpace.s8),
                  child: MuseGlobeScene(
                    home: info.home,
                    exit: info.city,
                    connected: info.connected,
                    now: info.now,
                    palette: palette,
                    diameter: diameter,
                    showLabels: false,
                    labelStyle: _globeLabelStyle(context),
                    builder: (context, globe, phase) => Row(
                      children: [
                        globe,
                        const SizedBox(width: MuseSpace.s8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(info.route, key: const ValueKey('home_globe_route'), style: value),
                              const SizedBox(height: MuseSpace.s4),
                              line(const ValueKey('globe_distance'), '距离', info.distance(phase.roll)),
                              line(const ValueKey('globe_local_time'), '当地', [info.localClock, if (info.dayNight.isNotEmpty) info.dayNight].join(' · ')),
                              line(const ValueKey('globe_time_diff'), '时差', info.timeDiff),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
