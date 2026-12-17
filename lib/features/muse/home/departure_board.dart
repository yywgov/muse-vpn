// 穿云 1.34.0 首页出发板（方向 A 玻璃液态 × D 车站翻牌）：航图下面一块翻牌区——出口城市（逐字翻牌）+ 延迟
// （逐位翻牌）、细线、节点名（整条翻牌）、协议（逐字翻牌）。换节点时一片片错峰落下，只播一次（见 MuseSplitFlap）。
// 出发板下方是「换乘」时刻表：同一分组里延迟最低的几个其他节点，点一行就换过去。
// Part of 穿云 (GPLv3).

part of 'muse_home_page.dart';

/// 当前节点在首页上的名字、旗帜与图标（分组显示「分组 → 选中的」）。首页节点行与出发板共用。
({String text, String? flag, IconData icon}) museCurrentNodeLabel(OutboundInfo? item, String Function(String) shown) {
  if (item == null) return (text: '选择节点', flag: null, icon: Icons.public_outlined);
  final full = museNodeName(item);
  if (item.isGroup) {
    final rawName = full.split(' → ').first.trim();
    final kind = museGroupKind(type: item.type, name: rawName, selectedDisplay: item.groupSelectedTagDisplay);
    final sel = item.groupSelectedTagDisplay.trim();
    final rawPick = kind == '负载均衡' || sel.toLowerCase() == 'lowest-delay' || museBalanceStrategyName(sel) != null ? '' : sel;
    // 1.5.3: the pick reads like its row on 节点 (renamed / tidied)
    final pick = rawPick.isEmpty || museKnownGroupName(rawPick) != null ? rawPick : shown(rawPick);
    final text = museCurrentNodeText(name: rawName, groupLabel: museGroupName(rawName), groupPick: museGroupName(pick));
    return (text: museStripFlags(text), flag: pick.isEmpty ? null : museFlagEmoji(pick), icon: Icons.bolt_outlined);
  }
  final name = shown(full);
  return (text: museStripFlags(name), flag: museFlagEmoji(name) ?? museFlagEmoji(full), icon: Icons.public_outlined);
}

/// 出发板翻牌区的板面色（翻牌片的中缝取它）：玻璃上下沿的中间。
Color museBoardSurface(ColorScheme s, Color card) => Color.lerp(MuseBoard.glassTop(s, card), MuseBoard.glassBottom(s, card), 0.5)!;

/// 出口城市的显示名：实测 / 按名称判断出的城市，没有时退到国家名，都没有是「未知」。最多 [MuseBoard.cityMax] 个字。
String museBoardCity(MuseExitPlace exit, String? nodeName) {
  final city = exit.city?.name;
  if (city != null && city.isNotEmpty) return city;
  final region = nodeName == null ? null : museRegionCode(nodeName);
  return region == null ? '未知' : museCountryLabel(region);
}

/// 延迟翻牌的字：有效延迟 → 数字；没有 → 空（空片）。
String museBoardDelay(int delay) => delay > 0 && ConnectionConst.isValidDelay(delay) ? '$delay' : '';

class MuseDepartureBoard extends ConsumerWidget {
  const MuseDepartureBoard({super.key, required this.pad, required this.board});

  /// 连接卡的左右内边距（和状态行对齐）
  final double pad;

  /// 板面色（翻牌片的中缝）
  final Color board;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mt = MuseTheme.of(context);
    final scheme = Theme.of(context).colorScheme;
    final group = ref.watch(museNodeGroupProvider).valueOrNull;
    final since = ref.watch(museConnectedSinceProvider).valueOrNull;
    final item = group?.items.where((e) => e.tag == group.selected).firstOrNull;
    final shown = ref.watch(museShownPickProvider);
    final nodeName = museRouteNodeName(group);
    final measured = ref.watch(museExitProvider.select((r) => museExitRegionFor(r, group?.selected)));
    final exit = museResolveExitPlace(nodeName: nodeName, measuredRegion: measured);
    final label = museCurrentNodeLabel(item, shown);
    final delay = item == null ? 0 : museFreshDelay(item, since);
    final delayText = museBoardDelay(delay);
    final city = museBoardCity(exit, nodeName);
    final cityShown = city.characters.take(MuseBoard.cityMax).toString();
    final protocol = item == null ? '' : (item.isGroup ? '自动' : museNodeProtocolShort(item));
    final colors = MuseFlapColors.of(scheme, board);
    final caption = MuseTextLevel.footnote.style(context, color: mt.text2);
    Widget fit(Widget child, {AlignmentGeometry align = AlignmentDirectional.centerStart}) => FittedBox(fit: BoxFit.scaleDown, alignment: align, child: child);
    Widget labelled(String text, Widget child) => Row(
      children: [
        SizedBox(
          width: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: MuseBoard.maxScale).scale(MuseBoard.labelW),
          child: Text(text, maxLines: 1, style: caption),
        ),
        Expanded(child: child),
      ],
    );
    final summary = ['出口 $city', if (delayText.isNotEmpty) '延迟 $delayText 毫秒', '节点 ${label.text}', if (protocol.isNotEmpty) '协议 $protocol'].join('，');
    return Semantics(
      key: const ValueKey('home_board'),
      container: true,
      label: summary,
      excludeSemantics: true,
      child: Padding(
        padding: EdgeInsets.fromLTRB(pad, MuseBoard.padTop, pad, MuseBoard.padBottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: fit(
                    MuseSplitFlap(
                      key: const ValueKey('home_board_city'),
                      text: cityShown,
                      colors: colors,
                      cellWidth: MuseBoard.cityW,
                      height: MuseBoard.cityH,
                      fontSize: MuseBoard.cityFont,
                      gap: MuseBoard.cityGap,
                      minCells: MuseBoard.cityMin,
                      semanticsLabel: city,
                    ),
                  ),
                ),
                const SizedBox(width: MuseSpace.s12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (delayText.isNotEmpty) ...[
                          Container(
                            key: const ValueKey('home_board_delay_dot'),
                            width: MuseHomeA.delayDot,
                            height: MuseHomeA.delayDot,
                            decoration: BoxDecoration(color: MuseColors.delay(context, delay), shape: BoxShape.circle),
                          ),
                          const SizedBox(width: MuseSpace.s4 + MuseSpace.s4 / 2),
                        ],
                        Text('延迟 ms', maxLines: 1, style: caption),
                      ],
                    ),
                    const SizedBox(height: MuseSpace.s4 + MuseSpace.s4 / 2),
                    fit(
                      MuseSplitFlap(
                        key: const ValueKey('home_board_delay'),
                        text: delayText,
                        colors: colors,
                        cellWidth: MuseBoard.delayW,
                        height: MuseBoard.delayH,
                        fontSize: MuseBoard.delayFont,
                        gap: MuseBoard.delayGap,
                        minCells: MuseBoard.delayDigits,
                        alignEnd: true,
                        semanticsLabel: delayText.isEmpty ? '无延迟' : '$delayText 毫秒',
                      ),
                      align: AlignmentDirectional.centerEnd,
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: MuseBoard.sectionGap),
            Divider(height: MuseSize.hairline, thickness: MuseSize.hairline, color: mt.hairline),
            const SizedBox(height: MuseBoard.sectionGap),
            labelled('节点', MuseSplitFlap(key: const ValueKey('home_board_node'), text: label.text, colors: colors, cells: false)),
            if (protocol.isNotEmpty) ...[
              const SizedBox(height: MuseBoard.rowGap),
              labelled(
                '协议',
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: fit(MuseSplitFlap(key: const ValueKey('home_board_protocol'), text: protocol, colors: colors)),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 「换乘」时刻表的行：同一分组里除当前节点外、测过速的节点，按延迟从低到高取前 [MuseBoard.transferMax] 个。
List<OutboundInfo> museTransferNodes(OutboundGroup? group, DateTime? since) {
  if (group == null) return const [];
  final rows = [
    for (final e in group.items)
      if (e.tag != group.selected && !e.isGroup && museBoardDelay(museFreshDelay(e, since)).isNotEmpty) e,
  ]..sort((a, b) => museFreshDelay(a, since).compareTo(museFreshDelay(b, since)));
  return rows.take(MuseBoard.transferMax).toList();
}

class MuseTransferRows extends ConsumerWidget {
  const MuseTransferRows({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mt = MuseTheme.of(context);
    final scheme = Theme.of(context).colorScheme;
    final group = ref.watch(museNodeGroupProvider).valueOrNull;
    final since = ref.watch(museConnectedSinceProvider).valueOrNull;
    final shown = ref.watch(museShownPickProvider);
    final rows = museTransferNodes(group, since);
    if (group == null || rows.isEmpty) return const SizedBox.shrink();
    final look = ref.watch(museHomeLookProvider);
    final digits = TextStyle(fontFamily: MuseFont.family, fontFamilyFallback: MuseFont.fallback);
    final pad = museDeskWide(context) ? look.padDesk : look.pad;
    return Column(
      key: const ValueKey('home_transfer'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(MuseSpace.s4, MuseSpace.s4, MuseSpace.s4, MuseSpace.s8),
          child: Wrap(
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: MuseSpace.s8,
            children: [
              Text(
                '换乘',
                style: MuseTextLevel.headline.style(context, color: mt.text1, weight: FontWeight.w600),
              ),
              Text('同一分组里延迟最低的几个', style: MuseTextLevel.footnote.style(context, color: mt.text2)),
            ],
          ),
        ),
        // 1.34.0 减负：投影单独一层（圆角矩形快路径）；板面与行在自己的重绘层里，行变化不连带重画投影
        DecoratedBox(
          key: const ValueKey('home_transfer_shadow'),
          decoration: look.boardShadow(mt.dark),
          child: RepaintBoundary(
          child: DecoratedBox(
          decoration: look.board(scheme: scheme, card: mt.card, line: mt.hairline, dark: mt.dark),
          child: ClipRSuperellipse(
            borderRadius: look.cardAll,
            child: Material(
              type: MaterialType.transparency,
              child: Column(
                children: [
                  for (var i = 0; i < rows.length; i++)
                    _TransferRow(
                      key: ValueKey('home_transfer_$i'),
                      first: i == 0,
                      pad: pad,
                      delay: museFreshDelay(rows[i], since),
                      name: museStripFlags(shown(museNodeName(rows[i]))),
                      flag: museFlagEmoji(shown(museNodeName(rows[i]))) ?? museFlagEmoji(museNodeName(rows[i])),
                      protocol: museNodeProtocolShort(rows[i]),
                      digits: digits,
                      onTap: () => musePickNode(ref, group.tag, rows[i].tag),
                    ),
                ],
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

class _TransferRow extends StatelessWidget {
  const _TransferRow({
    super.key,
    required this.first,
    required this.pad,
    required this.delay,
    required this.name,
    required this.flag,
    required this.protocol,
    required this.digits,
    required this.onTap,
  });

  final bool first;
  final double pad;
  final int delay;
  final String name;
  final String? flag;
  final String protocol;
  final TextStyle digits;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) => _row(context, c.maxWidth >= MediaQuery.textScalerOf(context).scale(MuseBoard.transferTagRoom)));

  /// [wide]：放得下协议小标签（窄屏 / 大字号时只留延迟、旗帜、名字）
  Widget _row(BuildContext context, bool wide) {
    final mt = MuseTheme.of(context);
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: MuseBoard.maxScale);
    return Semantics(
      button: true,
      label: '换到 $name，延迟 $delay 毫秒',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(top: first ? BorderSide.none : BorderSide(color: mt.hairline)),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: MuseBoard.transferRow),
            child: Padding(
              padding: EdgeInsetsDirectional.only(start: pad, end: pad - MuseHomeA.nodeRowEndTrim),
              child: Row(
                children: [
                  SizedBox(
                    width: scaler.scale(MuseBoard.transferDelayW),
                    child: Text(
                      '$delay',
                      maxLines: 1,
                      textScaler: scaler,
                      style: MuseTextLevel.headline.style(context, color: MuseColors.delayText(context, delay), weight: FontWeight.w600).merge(digits).copyWith(fontFeatures: MuseType.tabular),
                    ),
                  ),
                  MuseFlagBox(flag: flag),
                  const SizedBox(width: MuseSpace.s12),
                  Expanded(
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: MuseTextLevel.body.style(context, color: mt.text1).merge(digits),
                    ),
                  ),
                  if (protocol.isNotEmpty && wide) ...[
                    const SizedBox(width: MuseSpace.s8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: MuseHomeA.tagPadH),
                      decoration: ShapeDecoration(
                        shape: MuseShape.of(MuseRadiusScale.xs, side: BorderSide(color: mt.hairline)),
                      ),
                      child: Text(
                        protocol,
                        maxLines: 1,
                        style: MuseTextLevel.footnote.style(context, color: mt.text2, weight: FontWeight.w400).merge(digits),
                      ),
                    ),
                  ],
                  const SizedBox(width: MuseSpace.s4 / 2),
                  Icon(Icons.chevron_right_outlined, size: MuseIconSize.small, color: mt.text3),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
