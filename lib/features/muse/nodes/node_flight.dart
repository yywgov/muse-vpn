// 穿云 1.39.0 主题「飞行仪表台」的节点列表（按 1.39 效果图）：舞台上眉标「节点 · N 个 · 已测 x / N」与四格统计
// （可用 / 超时 / 最快 / 当前），下面升起阅读面：筛选片（全部 / 收藏 / 各地区）+ 地区标题 + 两行条目
// 「地区 · 协议 · 近 7 天稳定度 · 当前节点 · 收藏」/「[亮点] 节点名 ······ 状态胶囊」。
// 搜索、测延迟、⋯ 菜单（筛选 / 排序 / 多选 / 定位 / 添加 / 节点设置）、模式栏、长按详情、多选、折叠都与经典主题同一套逻辑。
// Part of 穿云 (GPLv3).

part of 'node_list.dart';

/// 飞行仪表台节点页「地区」筛选片选中的地区（null = 全部）。只在本次运行里记住，不存盘。
final museFlightRegionProvider = StateProvider<String?>((ref) => null);

/// 一个节点的两行条目。
class _FlightNodeRow extends StatelessWidget {
  const _FlightNodeRow({
    super.key,
    required this.proxy,
    required this.since,
    required this.testStarted,
    required this.cachedDelay,
    required this.dimmed,
    required this.selected,
    required this.inUse,
    required this.favorite,
    required this.displayName,
    required this.region,
    required this.note,
    required this.historyText,
    required this.checked,
    required this.onTap,
    required this.onLongPress,
  });

  final OutboundInfo proxy;
  final DateTime? since;
  final DateTime? testStarted;
  final int? cachedDelay;
  final bool dimmed;
  final bool selected;
  final bool inUse;
  final bool favorite;
  final String displayName;
  final String? region;
  final String note;
  final String? historyText;
  final bool? checked;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  /// 「近 7 天成功 99% · 中位 120 ms」→「近 7 天 99%」
  static String? stableOf(String? history) {
    if (history == null || !history.startsWith('近 7 天成功 ')) return null;
    return '近 7 天 ${history.substring('近 7 天成功 '.length).split(' · ').first}';
  }

  @override
  Widget build(BuildContext context) {
    final f = MuseFlight.of(context) ?? MuseFlight.light;
    final name = museStripFlags(displayName);
    final own = region?.trim() ?? '';
    final code = own.isNotEmpty ? own : (museRegionCode(museNodeName(proxy)) ?? museRegionCode(displayName));
    final label = [
      ?code,
      museNodeProtocolShort(proxy).toUpperCase(),
      ?stableOf(historyText),
      if (selected) '当前节点',
      if (inUse) '自动在用',
      if (favorite) '收藏',
      if (note.isNotEmpty) note,
    ].join(' · ');
    final view = museDelayView(
      delay: proxy.urlTestDelay,
      testedAt: proxy.hasUrlTestTime() ? proxy.urlTestTime.toDateTime() : null,
      since: since,
      testStarted: testStarted,
      cached: cachedDelay,
      reason: proxy.urlTestError,
    );
    final box = checked;
    final Widget? leading = box != null
        ? Icon(box ? Icons.check_circle_outlined : Icons.radio_button_unchecked_outlined, size: MuseIconSize.small, color: box ? f.ink : f.tertiary)
        : (selected || inUse ? const MuseFlightLiveDot() : null);
    final row = MuseFlightRow(
      label: label,
      name: name,
      leading: leading,
      nameKey: ValueKey('flight_node_name_${proxy.tag}'),
      semantics: '$name，${view.kind == MuseDelayKind.live ? '延迟 ${view.delay} 毫秒' : (view.kind == MuseDelayKind.timeout ? '超时' : '未测')}${selected ? '，当前节点' : ''}',
      trailing: [museFlightDelayPill(view)],
      onTap: onTap,
      onLongPress: onLongPress,
    );
    return Semantics(selected: selected, child: dimmed ? Opacity(opacity: MuseFlightSize.dimmed, child: row) : row);
  }
}

/// 阅读面上的一段：面板标题（地区）+ 右侧「N 个节点」，下面是两行条目（不再套卡片）。按需构建。
class _FlightNodeSection extends StatelessWidget {
  const _FlightNodeSection({super.key, this.header, required this.margin, required this.count, required this.children, this.collapsed, this.onHeaderTap});

  /// 这一段的节点数（折叠时 children 为空，个数照写）
  final int count;

  final String? header;
  final double margin;
  final List<Widget> children;
  final bool? collapsed;
  final VoidCallback? onHeaderTap;

  /// 经典标题「🇯🇵 日本 · 6 · 42 ms」只取地区名
  static String titleOf(String header) => museStripFlags(header.split(' · ').first).trim();

  Widget buildSliver(BuildContext context) {
    final f = MuseFlight.of(context) ?? MuseFlight.light;
    final h = header;
    return SliverPadding(
      key: key,
      padding: EdgeInsets.symmetric(horizontal: margin),
      sliver: SliverMainAxisGroup(
        slivers: [
          if (h != null)
            SliverToBoxAdapter(
              child: InkWell(
                onTap: onHeaderTap,
                borderRadius: MuseRadius.smallAll,
                child: Row(
                  children: [
                    Expanded(child: MuseFlightHeading(title: titleOf(h), meta: '$count 个节点', top: MuseSpace.s12)),
                    if (collapsed != null) ...[
                      const SizedBox(width: MuseSpace.s4),
                      Icon(collapsed! ? Icons.expand_more_outlined : Icons.expand_less_outlined, size: MuseIconSize.tiny, color: f.tertiary),
                    ],
                  ],
                ),
              ),
            ),
          SliverList.builder(itemCount: children.length, itemBuilder: (context, i) => Material(type: MaterialType.transparency, child: children[i])),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => CustomScrollView(shrinkWrap: true, slivers: [buildSliver(context)]);
}

/// 舞台上的眉标与四格统计：可用 / 超时 / 最快 / 当前。
class _FlightNodeStats extends StatelessWidget {
  const _FlightNodeStats({required this.group, required this.since, required this.margin});

  final OutboundGroup group;
  final DateTime? since;
  final double margin;

  @override
  Widget build(BuildContext context) {
    final f = MuseFlight.of(context) ?? MuseFlight.light;
    final nodes = group.items.where((e) => !e.isGroup).toList();
    final delays = [for (final e in nodes) museFreshDelay(e, since)];
    final ok = delays.where((d) => d > 0 && ConnectionConst.isValidDelay(d)).toList();
    final total = nodes.length;
    final tested = delays.where((d) => d != 0).length;
    final timeout = delays.where((d) => d != 0 && !ConnectionConst.isValidDelay(d)).length;
    final fastest = ok.isEmpty ? 0 : ok.reduce(math.min);
    final cur = group.items.where((e) => e.tag == group.selected).firstOrNull;
    final curDelay = cur == null ? 0 : museFreshDelay(cur, since);
    String ms(int d) => d > 0 && ConnectionConst.isValidDelay(d) ? '$d ms' : '—';
    final cells = [('可用', '${ok.length}'), ('超时', '$timeout'), ('最快', ms(fastest)), ('当前', ms(curDelay))];
    return Padding(
      key: const ValueKey('flight_node_stats'),
      padding: EdgeInsets.fromLTRB(margin, 0, margin, MuseSpace.s8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('节点 · $total 个 · 已测 $tested / $total', key: const ValueKey('flight_node_eyebrow'), maxLines: 1, overflow: TextOverflow.ellipsis, style: MuseFlightType.eyebrow(f)),
          const SizedBox(height: MuseSpace.s8),
          DecoratedBox(
            decoration: ShapeDecoration(
              color: f.sheet,
              shape: MuseShape.of(MuseFlightSize.statRadius, side: BorderSide(color: f.hair, width: MuseSize.hairline)),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: MuseSpace.s12),
              child: IntrinsicHeight(
                child: Row(
                  children: [
                    for (final (i, (k, v)) in cells.indexed) ...[
                      if (i > 0) VerticalDivider(width: MuseSize.hairline, thickness: MuseSize.hairline, color: f.hair),
                      Expanded(
                        child: Semantics(
                          label: museZh('$k $v'),
                          excludeSemantics: true,
                          child: Column(
                            children: [
                              Text(k, maxLines: 1, style: MuseFlightType.eyebrow(f)),
                              const SizedBox(height: MuseSpace.s4),
                              // 1.40.0：最多缩到实际 14
                              MuseFloorFit(
                                smallest: MuseFlightSize.sheetTitle,
                                reflow: false,
                                alignment: Alignment.center,
                                child: Text(v, key: ValueKey('flight_stat_$i'), maxLines: 1, style: MuseFlightType.digits(MuseFlightSize.sheetTitle, FontWeight.w600, f.ink)),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 阅读面顶上的筛选片：全部 / 收藏（有收藏时）/ 出现最多的几个地区。收藏片就是 ⋯ › 筛选里的「只看收藏」。
class _FlightRegionChips extends ConsumerWidget {
  const _FlightRegionChips({required this.regions, required this.hasFavorites, required this.favoritesOn, required this.margin});

  /// 列表里每个节点的地区（可重复，用来按个数排序）
  final List<String?> regions;
  final bool hasFavorites;
  final bool favoritesOn;
  final double margin;

  static const maxRegions = 8;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final f = MuseFlight.of(context) ?? MuseFlight.light;
    final picked = ref.watch(museFlightRegionProvider);
    final counts = <String, int>{};
    for (final r in regions) {
      if (r != null) counts[r] = (counts[r] ?? 0) + 1;
    }
    final top = (counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).take(maxRegions).map((e) => e.key).toList();
    if (picked != null && !top.contains(picked)) top.add(picked);
    Future<void> setFav(bool on) => ref.read(MusePrefs.protocolFilter.notifier).update(on ? MuseNodeFilter.favorites.toRaw() : '');
    Widget chip(String key, String label, bool on, VoidCallback tap) => Padding(
      padding: const EdgeInsetsDirectional.only(end: MuseSpace.s8),
      child: Semantics(
        button: true,
        selected: on,
        label: museZh('只看 $label'),
        excludeSemantics: true,
        child: Material(
          color: on ? f.ink : f.press,
          shape: MuseShape.full.copyWith(side: on ? BorderSide.none : BorderSide(color: f.sheetHair, width: MuseSize.hairline)),
          child: InkWell(
            key: ValueKey('flight_chip_$key'),
            customBorder: MuseShape.full,
            onTap: tap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: MuseFlightSize.chip),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: MuseSpace.s12),
                child: Center(widthFactor: 1, child: Text(label, maxLines: 1, style: MuseFlightType.meta(f, color: on ? f.sheet : f.ink).copyWith(fontWeight: FontWeight.w600))),
              ),
            ),
          ),
        ),
      ),
    );
    return SingleChildScrollView(
      key: const ValueKey('flight_region_chips'),
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.fromLTRB(margin, MuseSpace.s12, margin, MuseSpace.s4),
      child: Row(
        children: [
          chip('all', '全部', picked == null && !favoritesOn, () {
            ref.read(museFlightRegionProvider.notifier).state = null;
            if (favoritesOn) setFav(false);
          }),
          if (hasFavorites) chip('fav', '收藏', favoritesOn, () => setFav(!favoritesOn)),
          for (final r in top) chip(r, museCountryLabel(r), picked == r, () => ref.read(museFlightRegionProvider.notifier).state = picked == r ? null : r),
        ],
      ),
    );
  }
}
