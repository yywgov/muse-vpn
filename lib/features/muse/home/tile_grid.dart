// 穿云 1.35.2 #8 - 首页小块网格与网速 / 流量小块（自 muse_home_page.dart 拆出，行为不变）。
// Part of 穿云 (GPLv3).

part of 'muse_home_page.dart';

// ---------------------------------------------------------------- tiles

/// The tile grid: every tile the same height, 2 columns on a phone, 3–4 on the desktop.
/// 1.4.0: the column count follows the number of tiles so no row is left with a lone tile (the
/// last row's tiles stretch); on Windows 网速 + 本次流量 are one 「流量」 tile.
class MuseTileGrid extends ConsumerWidget {
  const MuseTileGrid({super.key, this.mergeFlow});

  /// null = Windows only.
  final bool? mergeFlow;

  static const tileHeight = MuseHomeA.tile;
  static const tileHeightDesktop = MuseHomeA.tileDesk;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(museSubInfoProvider);
    final look = ref.watch(museHomeLookProvider);
    final windows = PlatformUtils.isWindows;
    final order = museParseTileOrder(ref.watch(Preferences.museHomeTileOrder));
    final hidden = museParseHiddenTiles(ref.watch(Preferences.museHomeTilesHidden));
    var tiles = museVisibleTiles(
      order,
      hidden,
      hasData: (t) => switch (t) {
        MuseHomeTile.remaining => museHasTrafficCap(info),
        MuseHomeTile.expiry => museHasExpiry(info),
        MuseHomeTile.takeover => windows,
        _ => true,
      },
    );
    if (mergeFlow ?? PlatformUtils.isWindows) tiles = museMergeFlowTiles(tiles);
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = museTileColumnsFor(
          constraints.maxWidth,
          tiles.length,
          textScale: MediaQuery.textScalerOf(context).scale(MuseType.numberSize) / MuseType.numberSize,
        );
        final base = constraints.maxWidth >= 600 ? look.tileDesk : look.tile;
        // 1.4.1: large text grows the row instead of overflowing the fixed tile height
        // 1.5.1: the 去广告 tile's segmented control needs a taller bottom slot
        final bottom = tiles.contains(MuseHomeTile.adBlock) || tiles.contains(MuseHomeTile.takeover) ? MuseSize.segmented : MuseSize.tileBottom;
        final scaler = MediaQuery.textScalerOf(context);
        // 1.40.0 全局去小字：卡片太窄、「↑ … ↓ …」一行放不下 14 号字时，底部说明改两行（卡片同排一起加高一行）
        final tileW = (constraints.maxWidth - (look.mergedGrid ? 1 : look.gap) * (columns - 1)) / columns - look.tilePadH * 2;
        final captionLines = tileW < museTileCaptionWidth(context) ? 2 : 1;
        final height = math.max(base, museTileHeightFor(scaler, bottom: bottom, look: look)) + (captionLines - 1) * scaler.scale(MuseSize.tileBottom);
        // 1.20.1 细线：所有卡片合成一块分格面板，格与格之间一条 1 px 细线（没有卡片间距）
        final merged = look.mergedGrid;
        final line = MuseTheme.of(context).hairline;
        final rows = <Widget>[];
        for (final idx in museTileRows(tiles.length, columns)) {
          if (rows.isNotEmpty) {
            rows.add(merged ? Container(key: ValueKey('home_tiles_rule_${rows.length}'), height: 1, color: line) : SizedBox(height: look.gap));
          }
          rows.add(
            SizedBox(
              height: height,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var j = 0; j < idx.length; j++) ...[
                    if (j > 0) merged ? Container(width: 1, color: line) : SizedBox(width: look.gap),
                    Expanded(child: MuseStagger(index: idx[j], child: RepaintBoundary(child: MuseTileCaptionLines(lines: captionLines, child: _tile(tiles[idx[j]]))))),
                  ],
                ],
              ),
            ),
          );
        }
        final mt = MuseTheme.of(context);
        if (merged) {
          return DecoratedBox(
            key: const ValueKey('home_tiles'),
            decoration: look.card(color: mt.card, line: mt.hairline, dark: mt.dark),
            child: ClipRSuperellipse(
              borderRadius: look.cardAll,
              child: Column(children: rows),
            ),
          );
        }
        return Column(key: const ValueKey('home_tiles'), children: rows);
      },
    );
  }

  static Widget _tile(MuseHomeTile t) => switch (t) {
    MuseHomeTile.speed => const _SpeedTile(key: ValueKey('tile_speed')),
    MuseHomeTile.traffic => const _TrafficTile(key: ValueKey('tile_traffic')),
    MuseHomeTile.remaining => const _RemainingTile(key: ValueKey('tile_remaining')),
    MuseHomeTile.expiry => const _ExpiryTile(key: ValueKey('tile_expiry')),
    MuseHomeTile.exit => const _ExitTile(key: ValueKey('tile_exit')),
    MuseHomeTile.adBlock => const _AdBlockTile(key: ValueKey('tile_adblock')),
    MuseHomeTile.flow => const _FlowTile(key: ValueKey('tile_flow')),
    MuseHomeTile.services => const _ServicesTile(key: ValueKey('tile_services')),
    MuseHomeTile.groups => const _GroupsTile(key: ValueKey('tile_groups')),
    MuseHomeTile.connections => const _ConnectionsTile(key: ValueKey('tile_connections')),
    MuseHomeTile.lanIp => const _LanIpTile(key: ValueKey('tile_lanip')),
    MuseHomeTile.memory => const _MemoryTile(key: ValueKey('tile_memory')),
    MuseHomeTile.takeover => const _TakeoverTile(key: ValueKey('tile_takeover')),
  };
}

/// 1.4.1: height a tile needs at [scaler]: padding + title caption + big number + bottom element
/// (all scaled with the text) + a little slack.
/// 1.5.1: [bottom] is the tallest bottom element in the grid ([MuseSize.segmented] with 去广告).
/// 1.6.1: the title is a subheadline (15 / 20) now, not a caption.
/// 1.20.0 方向 A: padding 20, the title a footnote (13 / 18), the number 26 / 1.15 — the row grows with
/// the system font size (1.3×, 2×) instead of a fixed height.
/// 1.20.1: per 首页风格 (padding and number size of [look]).
double museTileHeightFor(TextScaler scaler, {double bottom = MuseSize.tileBottom, MuseHomeLook look = MuseHomeLook.deck}) =>
    look.tilePadV * 2 + scaler.scale(MuseHomeA.titleBox + look.valueBox + bottom) + MuseSpace.s8;

/// 1.20.0 方向 A: 「↓ 2.0 KB/s」 → (lead 「↓」, number 「2.0」, unit 「KB/s」); 「28 天」 → (null, 「28」, 「天」);
/// anything else (「已用完」「检测中」「—」「🇯🇵 东京 02」) is one value. The last space splits the unit off.
(String?, String, String?) museSplitValue(String value) {
  var v = value.trim();
  String? lead;
  for (final a in const ['↓', '↑']) {
    if (v.startsWith(a)) {
      lead = a;
      v = v.substring(a.length).trimLeft();
      break;
    }
  }
  // only 「number unit」 splits (「🇯🇵 东京 02」 or 「192.168.1.23」 stay whole)
  final i = v.lastIndexOf(' ');
  if (i > 0) {
    final n = v.substring(0, i);
    final u = v.substring(i + 1);
    if (RegExp(r'^[-+]?[\d.,]+$').hasMatch(n) && u.isNotEmpty && !RegExp('[0-9]').hasMatch(u)) return (lead, n, u);
  }
  return (lead, v, null);
}

/// 1.30.0: values that are no number yet.
bool museIsPlaceholderValue(String v) => const {'—', '…', '检测中', '点按检测'}.contains(v);

/// 1.20.0 方向 A: a tile's number — digits 26 / w600 tabular, the unit 14 in the secondary colour
/// after a no-break space, an arrow lead in the secondary colour; text values (「已用完」) 21 / w600.
/// 1.40.0 全局去小字：卡片数值在 [maxWidth] 里放不下时，只把大数字（含箭头）缩小（最小 14），单位保持 14 不缩。
/// 返回大数字该用的字号（放得下时就是原字号）。
double museTileValueSize(BuildContext context, String value, MuseHomeLook look, double maxWidth) {
  final (lead, number, unit) = museSplitValue(value);
  final digits = RegExp('[0-9]').hasMatch(number);
  final full = digits ? look.value : (look.kind == MuseHomeLookKind.deck ? MuseTextLevel.title.size : look.value * 0.8);
  if (!maxWidth.isFinite || museIsPlaceholderValue(value)) return full;
  final scaler = MediaQuery.textScalerOf(context);
  double width(String t, double size, FontWeight w) {
    if (t.isEmpty) return 0;
    final tp = TextPainter(
      text: TextSpan(text: t, style: TextStyle(fontFamily: MuseFont.family, fontFamilyFallback: MuseFont.fallback, fontSize: size, fontWeight: w, fontFeatures: MuseType.tabular, letterSpacing: digits && w == FontWeight.w600 ? look.valueTrack : 0)),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final r = tp.width;
    tp.dispose();
    return r;
  }

  final big = width(lead == null ? '' : '$lead\u00A0', full, FontWeight.w400) + width(number, full, FontWeight.w600);
  final small = unit == null ? 0.0 : width('\u00A0$unit', look.unit, FontWeight.w500);
  if (big + small <= maxWidth || big <= 0) return full;
  return (full * (maxWidth - small) / big).clamp(math.min(MuseTextLevel.min, full), full).toDouble();
}

Widget museTileValue(BuildContext context, String value, {Color? color, Key? key, MuseHomeLook look = MuseHomeLook.deck, String? rollFrom, VoidCallback? onRolled, double? valueSize}) {
  final mt = MuseTheme.of(context);
  final (lead, number, unit) = museSplitValue(value);
  final digits = RegExp('[0-9]').hasMatch(number);
  // 1.30.0：没有数值时（—、检测中、点按检测）用小一号的淡色字，不当大数字
  if (museIsPlaceholderValue(value)) {
    return Text(
      value,
      key: key,
      maxLines: 1,
      style: MuseTextLevel.body.style(context, color: mt.text2, weight: FontWeight.w400).copyWith(height: MuseHomeA.valueLine * look.value / MuseTextLevel.body.size),
    );
  }
  final base = TextStyle(fontFamily: MuseFont.family, fontFamilyFallback: MuseFont.fallback, height: MuseHomeA.valueLine, fontFeatures: MuseType.tabular);
  final big = base.copyWith(
    // text values (「已用完」) at 0.8 of the number size (留白: 21 → title3 20)
    fontSize: valueSize ?? (digits ? look.value : (look.kind == MuseHomeLookKind.deck ? MuseTextLevel.title.size : look.value * 0.8)),
    fontWeight: FontWeight.w600,
    letterSpacing: digits ? look.valueTrack : 0,
    color: color ?? mt.text1,
  );
  final small = base.copyWith(fontSize: look.unit, fontWeight: FontWeight.w500, color: mt.text2);
  return Text.rich(
    key: key,
    TextSpan(
      children: [
        if (lead != null)
          TextSpan(
            text: '$lead\u00A0',
            style: big.copyWith(color: mt.text2, fontWeight: FontWeight.w400),
          ),
        if (rollFrom != null)
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: MuseRollingDigits(from: rollFrom, to: number, style: big, onDone: onRolled),
          )
        else
          TextSpan(text: number, style: big),
        if (unit != null) TextSpan(text: '\u00A0$unit', style: small),
      ],
    ),
    maxLines: 1,
  );
}

/// 1.20.0 方向 A: a tile's captions (title trailing, bottom line) — 13 secondary, tabular digits.
/// (The app's own face: an exit tile's flag emoji falls back glyph by glyph as before.)
TextStyle museTileCaption(BuildContext context) => MuseTextLevel.footnote.style(context, color: MuseTheme.of(context).text2);

/// Max share of a tile row a trailing caption may take before it ellipsizes.
const _trailingShare = 0.6;

bool museHasTrafficCap(SubscriptionInfo? info) => info != null && info.total > 0 && !info.total.isInfinitSize();

bool museHasExpiry(SubscriptionInfo? info) {
  if (info == null) return false;
  final year = info.expire.year;
  return year > 1971 && year < 2100;
}

/// 1.20.1: how many times a tile's shell (card, ink, title row) was built — the 网速 / 本次流量 numbers
/// update in their own small widgets, so a new speed reading does not rebuild the shell (tests read it).
@visibleForTesting
int museTileShellBuilds = 0;

/// One tile: small title (+ optional trailing) → big number → bottom element.
/// 1.20.1: per 首页风格 ([MuseHomeLook]) — 细线 draws no card of its own (the grid is one panel);
/// [valueChild] replaces [value] for a number that changes every second (only it rebuilds).
class _Tile extends ConsumerWidget {
  const _Tile({
    required this.title,
    this.titleTrailing,
    this.value = '',
    this.valueChild,
    this.valueColor,
    required this.bottom,
    this.bottomHeight = MuseSize.tileBottom,
    this.onTap,
  });

  final String title;
  final Widget? titleTrailing;
  final String value;
  final Widget? valueChild;
  final Color? valueColor;
  final Widget bottom;

  /// 1.5.1: height of the bottom slot before text scaling
  final double bottomHeight;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    museTileShellBuilds++;
    final mt = MuseTheme.of(context);
    final captionLines = MuseTileCaptionLines.of(context);
    final look = ref.watch(museHomeLookProvider);
    // 1.4.0: 隐私模式 blurs the numbers (设置 › 外观)
    final masked = ref.watch(MusePrefs.privacyMask);
    final merged = look.mergedGrid;
    final body = Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: merged ? null : look.cardAll,
        onTap: onTap,
        onLongPress: () => showMuseTileEditor(context),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: look.tilePadH, vertical: look.tilePadV),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // 1.4.1: the trailing caption ellipsizes in a narrow tile / at large text
              LayoutBuilder(
                builder: (context, c) {
                  final titleStyle = MuseTextLevel.footnote.style(context, color: mt.text2, weight: look.titleWeight);
                  // 1.20.0: a short title (「网速」) leaves the rest of the row to the trailing caption,
                  // so 「↑ 1.0 KB/s」 is not cut at 800 px; a long title still keeps its share
                  final tp = TextPainter(
                    text: TextSpan(text: museZh(title), style: titleStyle),
                    textDirection: TextDirection.ltr,
                    textScaler: MediaQuery.textScalerOf(context),
                    maxLines: 1,
                  )..layout();
                  final trailingMax = math.max(c.maxWidth * _trailingShare, c.maxWidth - tp.width - MuseSpace.s8);
                  tp.dispose();
                  return Row(
                    children: [
                      Expanded(
                        child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: titleStyle),
                      ),
                      if (titleTrailing != null)
                        ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: trailingMax),
                          child: DefaultTextStyle.merge(
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            style: museTileCaption(context),
                            // 1.37.0 排版：放不下时整体略缩小（数字完整），不再截成「↑ 1.0 KB…」
                            // 1.40.0：最多缩到实际 14（不再缩成小字）
                            child: MuseFloorFit(smallest: MuseTextLevel.footnote.size, reflow: false, alignment: AlignmentDirectional.centerEnd, child: museMaybeMask(masked, titleTrailing!)),
                          ),
                        ),
                    ],
                  );
                },
              ),
              valueChild ?? _TileValue(value: value, color: valueColor),
              SizedBox(
                // 只有文字说明给两行；底部是分段控件（去广告 / 接管方式）时控件高度不变
                height: MediaQuery.textScalerOf(context).scale(bottomHeight) + (bottomHeight == MuseSize.tileBottom ? captionLines - 1 : 0) * MediaQuery.textScalerOf(context).scale(MuseSize.tileBottom),
                // one line: a caption never wraps into a clipped second line
                // 1.40.0：窄卡片（[MuseTileCaptionLines] = 2）给两行，「↑ … ↓ …」在 ↓ 前换行，不缩成小字
                child: DefaultTextStyle.merge(
                  maxLines: captionLines,
                  softWrap: captionLines > 1,
                  overflow: TextOverflow.ellipsis,
                  style: museTileCaption(context),
                  child: museMaybeMask(masked, bottom),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (merged) return body;
    return DecoratedBox(
      decoration: look.card(color: mt.card, line: mt.hairline, dark: mt.dark),
      child: body,
    );
  }
}

/// A tile's big number: shrinks to fit instead of ending in 「…」 (1.5.0), blurred in 隐私模式.
/// 1.31.0：数字变了（单位不变）时变的那几位里程表滚动（[MuseRollingDigits]，360ms 一次性），滚完换回静态文字；
/// 单位 / 文字值变了仍淡入淡出；[roll] = false（每秒都变的网速）与关闭档直接换。
class _TileValue extends ConsumerStatefulWidget {
  const _TileValue({required this.value, this.color, this.roll = true});

  final String value;
  final Color? color;
  final bool roll;

  @override
  ConsumerState<_TileValue> createState() => _TileValueState();
}

class _TileValueState extends ConsumerState<_TileValue> {
  /// 正在滚动：从哪个值来（null = 静止）
  String? _from;

  @override
  void didUpdateWidget(_TileValue old) {
    super.didUpdateWidget(old);
    if (!widget.roll || old.value == widget.value || museMotionLevel(context) == MuseMotionLevel.off) return;
    final (l0, n0, u0) = museSplitValue(old.value);
    final (l1, n1, u1) = museSplitValue(widget.value);
    final numeric = RegExp(r'^[\d.,]+$');
    if (l0 == l1 && u0 == u1 && numeric.hasMatch(n0) && numeric.hasMatch(n1)) _from = n0;
  }

  @override
  Widget build(BuildContext context) {
    final masked = ref.watch(MusePrefs.privacyMask);
    final look = ref.watch(museHomeLookProvider);
    final from = _from;
    final unitKey = museSplitValue(widget.value).$3 ?? widget.value;
    // 1.40.0：放不下时只缩大数字（最小 14），单位不缩
    return LayoutBuilder(builder: (context, c) => _switcher(context, masked, look, unitKey, from, museTileValueSize(context, widget.value, look, c.maxWidth)));
  }

  Widget _switcher(BuildContext context, bool masked, MuseHomeLook look, String unitKey, String? from, double size) {
    final Widget content = from != null && !masked
        ? museTileValue(context, widget.value, color: widget.color, look: look, rollFrom: from, onRolled: () => setState(() => _from = null), valueSize: size)
        : museTileValue(context, widget.value, color: widget.color, look: look, valueSize: size);
    return AnimatedSwitcher(
      duration: museMotion(context),
      transitionBuilder: (child, a) => FadeTransition(opacity: a, child: child),
      layoutBuilder: (current, previous) => Stack(alignment: Alignment.centerLeft, children: [...previous, ?current]),
      child: museMaybeMask(
        masked,
        MuseFloorFit(
          // 同一单位的数字原地滚动，不整块淡入淡出
          key: ValueKey(widget.roll ? unitKey : widget.value),
          // 1.40.0：单位字最多缩到实际 14
          smallest: look.unit,
          reflow: false,
          alignment: Alignment.centerLeft,
          child: content,
        ),
      ),
    );
  }
}

/// 1.20.1: a value read from the core's per-second stats — only this small widget rebuilds on a new
/// reading (in its own repaint layer), not the tile around it.
class _LiveStat extends ConsumerWidget {
  const _LiveStat(this.pick, {this.big = true, this.style, this.textKey, this.align});

  final String Function(SystemInfo s) pick;

  /// true = the tile's big number; false = a caption [Text]
  final bool big;
  final TextStyle? style;
  final Key? textKey;
  final TextAlign? align;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = ref.watch(museStatsProvider.select(pick));
    return RepaintBoundary(
      // 1.40.0：说明行的行数跟卡片底部（窄卡片两行）
      child: big ? _TileValue(value: text, roll: false) : Text(text, key: textKey, overflow: TextOverflow.ellipsis, textAlign: align, style: style),
    );
  }
}

/// 1.11.0: the 网速 tile is idle (shows 今日流量 instead) while disconnected, or connected with the
/// last few samples all under 1 KB/s (a short pause in traffic does not flip it back and forth).
bool museSpeedIdle({required bool running, required List<int> history}) {
  if (!running) return true;
  if (history.length < 3) return false;
  return history.skip(history.length - 3).every((v) => v < 1024);
}

/// 1.40.0：「↑ 252 KB  ↓ 1.9 MB」——每一半里用窄的不换行空格（U+202F），换行只会落在 ↓ 前面；
/// 两半之间两个空格。这样最长的读数在 412 宽手机的卡片里 14 号字一行放得下（141 / 144）。
String museUpDown(int up, int down) {
  String part(String a, int v) => '$a\u202F${museBytes(v).replaceAll(' ', '\u202F')}';
  return '${part('↑', up)}  ${part('↓', down)}';
}

/// 最长的读数（四位数字），量卡片宽度用
const _longestBytes = 88 * 1024 * 1024 + 800 * 1024;

/// 1.40.0：卡片底部「↑ … ↓ …」一行至少要这么宽（14 号字、按系统字号；取最长的读数「↑ 88.8 MB  ↓ 88.8 MB」——museBytes 最多四位数字）。
double museTileCaptionWidth(BuildContext context) {
  final tp = TextPainter(
    text: TextSpan(text: museUpDown(_longestBytes, _longestBytes), style: DefaultTextStyle.of(context).style.merge(museTileCaption(context))),
    textDirection: TextDirection.ltr,
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final w = tp.width;
  tp.dispose();
  return w;
}

/// 1.40.0：卡片底部说明的行数（窄卡片 2，其余 1），由卡片网格按宽度给出。
class MuseTileCaptionLines extends InheritedWidget {
  const MuseTileCaptionLines({super.key, required this.lines, required super.child});

  final int lines;

  static int of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<MuseTileCaptionLines>()?.lines ?? 1;

  @override
  bool updateShouldNotify(MuseTileCaptionLines old) => old.lines != lines;
}

/// 1.11.0: today's ↑ / ↓ bytes from the traffic log.
(int, int) museTodayTraffic(String rawLog, DateTime now) => MuseTrafficLog.parse(rawLog).days[museDayKey(now)] ?? (0, 0);

/// 1.20.1: whether the 网速 tile is idle (the tile's shell rebuilds only when this flips, not on
/// every speed reading).
final museSpeedIdleProvider = Provider<bool>((ref) => museSpeedIdle(running: ref.watch(museRunningProvider), history: ref.watch(museSpeedHistoryProvider)));

class _SpeedTile extends ConsumerWidget {
  const _SpeedTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(museSpeedIdleProvider)) {
      final (up, down) = museTodayTraffic(ref.watch(MusePrefs.trafficLog), DateTime.now());
      return _Tile(
        title: '今日流量',
        value: museBytes(up + down),
        bottom: Align(
          alignment: Alignment.bottomLeft,
          // 1.37.0 排版：放不下时整体略缩小，不截断
          child: MuseFloorFit(smallest: MuseTextLevel.footnote.size, child: Text(museUpDown(up, down), key: const ValueKey('tile_speed_today'), style: museTileCaption(context))),
        ),
        onTap: () => _showSessionSheet(context),
      );
    }
    // 1.20.1: the numbers and the chart each rebuild / repaint on their own
    return _Tile(
      title: '网速',
      titleTrailing: _LiveStat((s) => '↑ ${museSpeedText(s.uplink.toInt())}', big: false, style: museTileCaption(context)),
      valueChild: _LiveStat((s) => '↓ ${museSpeedText(s.downlink.toInt())}'),
      bottom: const SizedBox.expand(child: _SpeedChart()),
      onTap: () => _showSessionSheet(context),
    );
  }
}

/// 1.20.1: the 网速 chart in its own repaint layer, rebuilt only by the speed history.
class _SpeedChart extends ConsumerWidget {
  const _SpeedChart();

  @override
  Widget build(BuildContext context, WidgetRef ref) => RepaintBoundary(child: museSpeedChart(context, ref, ref.watch(museSpeedHistoryProvider)));
}

/// 1.4.0 Windows: 网速 + 本次流量 — ↓ live speed (big) with the sparkline, ↑ speed and this
/// session's ↑ / ↓ totals as captions.
class _FlowTile extends ConsumerWidget {
  const _FlowTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _Tile(
      title: '流量',
      titleTrailing: _LiveStat((s) => '↑ ${museSpeedText(s.uplink.toInt())}', big: false, style: museTileCaption(context)),
      valueChild: _LiveStat((s) => '↓ ${museSpeedText(s.downlink.toInt())}'),
      bottom: Row(
        children: [
          const Expanded(flex: 2, child: SizedBox.expand(child: _SpeedChart())),
          const SizedBox(width: MuseSpace.s12),
          // 1.4.1: may shrink (ellipsis) in a narrow tile / large text instead of overflowing
          Flexible(
            flex: 3,
            child: _LiveStat(
              (s) => '本次 ↑ ${museBytes(s.uplinkTotal.toInt())}  ↓ ${museBytes(s.downlinkTotal.toInt())}',
              big: false,
              textKey: const ValueKey('flow_session'),
              align: TextAlign.end,
              style: museTileCaption(context).copyWith(fontFeatures: MuseType.tabular),
            ),
          ),
        ],
      ),
      onTap: () => _showSessionSheet(context),
    );
  }
}

/// 1.19.0 P4：新首页上网速图按路由颜色堆叠成柱（每根柱 = 一次网速读数，按本次连接各类占比分段，
/// 其余流量用主色）；经典首页或还没有分类数据时退回原来的单色折线。只随已有网速读数重画，不另开计时器。
Widget museSpeedChart(BuildContext context, WidgetRef ref, List<int> history) {
  final hairline = MuseTheme.of(context).hairline;
  final brand = museBrandOf(context);
  ref.watch(museRouteShareProvider.select((s) => s.signature));
  final shares = ref.read(museRouteShareProvider).shares();
  if (shares.isEmpty) {
    // 1.20.1 细线：没有分类数据时也画细柱（一根柱 = 一次读数）
    if (ref.watch(museHomeLookProvider).sparkBars) {
      return CustomPaint(key: const ValueKey('speed_bars'), painter: MuseStackedBarsPainter(history, const [], brand, hairline));
    }
    return CustomPaint(painter: _SparklinePainter(history, brand, hairline));
  }
  final colors = museRouteKindColors(Theme.of(context).colorScheme);
  return CustomPaint(
    key: const ValueKey('speed_stacked_bars'),
    painter: MuseStackedBarsPainter(history, [for (final (k, v) in shares) (colors[k]!, v)], brand, hairline),
  );
}

/// 堆叠速度柱：[segments] 为（颜色, 占比）从下往上，剩下的占比画成 [rest] 色。
class MuseStackedBarsPainter extends CustomPainter {
  MuseStackedBarsPainter(this.values, this.segments, this.rest, this.baseline);

  final List<int> values;
  final List<(Color, double)> segments;
  final Color rest;
  final Color baseline;

  /// 一根柱从下往上各段的高度（像素），总和 = [h]。
  static List<double> split(double h, List<double> shares) {
    final out = <double>[];
    var used = 0.0;
    for (final v in shares) {
      final seg = (h * v.clamp(0.0, 1.0)).clamp(0.0, h - used);
      out.add(seg);
      used += seg;
    }
    out.add(h - used);
    return out;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final y0 = size.height - 1;
    canvas.drawLine(
      Offset(0, y0),
      Offset(size.width, y0),
      Paint()
        ..color = baseline
        ..strokeWidth = 1,
    );
    if (values.isEmpty) return;
    final maxV = math.max(values.reduce(math.max), 1);
    final slot = size.width / MuseSpeedHistory.length;
    final w = math.max(slot - MuseSize.barGap, 1.0);
    final start = size.width - slot * values.length;
    final shares = [for (final s in segments) s.$2];
    final paint = Paint();
    for (var i = 0; i < values.length; i++) {
      final h = (values[i] / maxV) * (size.height - 2);
      if (h <= 0) continue;
      final x = start + slot * i + MuseSize.barGap / 2;
      var y = y0;
      final parts = split(h, shares);
      for (var j = 0; j < parts.length; j++) {
        if (parts[j] <= 0) continue;
        paint.color = j < segments.length ? segments[j].$1 : rest;
        canvas.drawRect(Rect.fromLTWH(x, y - parts[j], w, parts[j]), paint);
        y -= parts[j];
      }
    }
  }

  @override
  bool shouldRepaint(MuseStackedBarsPainter old) => old.values != values || old.rest != rest || old.segments.toString() != segments.toString();
}

/// 1.21.0 V14：网速迷你图至少要这么多个采样才画折线。
const museSparkMinSamples = 3;

class _SparklinePainter extends CustomPainter {
  _SparklinePainter(this.values, this.color, this.baseline);

  final List<int> values;
  final Color color;
  final Color baseline;

  @override
  void paint(Canvas canvas, Size size) {
    final y0 = size.height - 1;
    // 1.21.0 V14：不到 [museSparkMinSamples] 个采样只画基线（两个点只会画出一条没信息的斜线）
    if (values.length < museSparkMinSamples) {
      canvas.drawLine(
        Offset(0, y0),
        Offset(size.width, y0),
        Paint()
          ..color = baseline
          ..strokeWidth = 1,
      );
      return;
    }
    final maxV = math.max(values.reduce(math.max), 1);
    final step = size.width / (MuseSpeedHistory.length - 1);
    final start = size.width - step * (values.length - 1);
    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final x = start + step * i;
      final y = y0 - (values[i] / maxV) * (size.height - 2);
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_SparklinePainter old) => old.values != values || old.color != color;
}

class _TrafficTile extends ConsumerWidget {
  const _TrafficTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 1.20.1: the totals rebuild on their own (the shell does not watch the stats)
    return _Tile(
      title: '本次流量',
      valueChild: _LiveStat((s) => museBytes(s.uplinkTotal.toInt() + s.downlinkTotal.toInt())),
      bottom: Align(
        alignment: Alignment.bottomLeft,
        // 1.37.0 排版：窄磁贴里放不下时整体略缩小（上下行都完整），不截断
        child: MuseFloorFit(
          smallest: MuseTextLevel.footnote.size,
          child: _LiveStat((s) => museUpDown(s.uplinkTotal.toInt(), s.downlinkTotal.toInt()), big: false, style: museTileCaption(context)),
        ),
      ),
      onTap: () => _showSessionSheet(context),
    );
  }
}
