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
    final subName = ref.watch(museActiveProfileNameProvider)?.trim() ?? '';
    // 1.40.0：放不下时缩小，但翻牌字最多缩到实际 14（MuseFloorFit），不再缩成小字
    Widget fit(Widget child, double font, {AlignmentGeometry align = AlignmentDirectional.centerStart}) =>
        MuseFloorFit(smallest: font, maxTextScale: MuseBoard.maxScale, reflow: false, alignment: align, child: child);
    final summary = ['出口 $city', if (delayText.isNotEmpty) '延迟 $delayText 毫秒', if (subName.isNotEmpty) '订阅 $subName', '节点 ${label.text}', if (protocol.isNotEmpty) '协议 $protocol'].join('，');
    return Padding(
      padding: EdgeInsets.fromLTRB(pad, MuseBoard.padTop, pad, MuseBoard.padBottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            key: const ValueKey('home_board'),
            container: true,
            label: museZh(summary),
            excludeSemantics: true,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: fit(
                    MuseFlipCell(
                      key: const ValueKey('home_board_city'),
                      text: cityShown,
                      colors: colors,
                      cellWidth: MuseBoard.cityW,
                      height: MuseBoard.cityH,
                      fontSize: MuseBoard.cityFont,
                      gap: MuseBoard.cityGap,
                      minCells: MuseBoard.cityMin,
                      semanticsLabel: '出口 $city',
                    ),
                    MuseBoard.cityFont,
                  ),
                ),
                const SizedBox(width: MuseSpace.s12),
                // 延迟：彩色小点 + 三位翻牌 + ms（不再有「延迟 ms」小标题）
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      key: const ValueKey('home_board_delay_dot'),
                      width: MuseHomeA.delayDot,
                      height: MuseHomeA.delayDot,
                      decoration: BoxDecoration(color: delayText.isEmpty ? mt.text3 : MuseColors.delay(context, delay), shape: BoxShape.circle),
                    ),
                    const SizedBox(width: MuseSpace.s8),
                    fit(
                      MuseFlipCell(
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
                      MuseBoard.delayFont,
                      align: AlignmentDirectional.centerEnd,
                    ),
                    const SizedBox(width: MuseSpace.s4),
                    Text('ms', style: MuseTextLevel.tag.style(context, color: mt.text2)),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: MuseBoard.sectionGap),
          Divider(height: MuseSize.hairline, thickness: MuseSize.hairline, color: mt.hairline),
          const SizedBox(height: MuseBoard.sectionGap),
          // 1.35.0 出发板「订阅」「节点」两行：⇅ 就地弹出列表切换，不跳页（设计规格 §3.1）
          if (subName.isNotEmpty) ...[
            const MuseBoardSubRow(),
            const SizedBox(height: MuseBoard.rowGap),
          ],
          MuseBoardNodeRow(text: label.text, flag: label.flag),
          if (protocol.isNotEmpty) ...[
            const SizedBox(height: MuseBoard.rowGap),
            MuseBoardLabelled(
              label: '协议',
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: fit(MuseFlipCell(key: const ValueKey('home_board_protocol'), text: protocol, colors: colors, semanticsLabel: '协议 $protocol'), MuseBoard.smallFont),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 出发板一行：左边固定宽的行名（订阅 / 节点 / 协议），右边内容。
class MuseBoardLabelled extends StatelessWidget {
  const MuseBoardLabelled({super.key, required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      SizedBox(
        width: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: MuseBoard.maxScale).scale(MuseBoard.labelW),
        child: Text(label, maxLines: 1, style: MuseTextLevel.secondary.style(context, color: MuseTheme.of(context).text2)),
      ),
      Expanded(child: child),
    ],
  );
}

/// 出发板的值框：凹槽底（比板面低一级）+ 值（headline）+ 右侧信号箭头 ⇅；点按弹出 [items]。
class MuseBoardPickBox extends StatelessWidget {
  const MuseBoardPickBox({super.key, required this.tapKey, required this.text, required this.items, required this.semantics, this.flag, this.busy = false});

  final Key tapKey;

  /// 正在切换（节点热切换等内核回话）：值上走一道扫光（等待态，超时即停，不转圈）
  final bool busy;
  final String text;
  final String? flag;
  final String semantics;
  final List<MuseMenuItem> items;

  @override
  Widget build(BuildContext context) {
    final mt = MuseTheme.of(context);
    final shape = MuseShape.of(MuseDSRadius.md);
    return MuseAnchorMenu(
      items: items,
      builder: (context, toggle) => Semantics(
        button: true,
        label: museZh(semantics),
        excludeSemantics: true,
        child: Material(
          color: mt.inner,
          shape: shape,
          child: InkWell(
            key: tapKey,
            customBorder: shape,
            onTap: items.isEmpty ? null : toggle,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: MuseBoard.pickH),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: MuseSpace.s12),
                child: Row(
                  children: [
                    if (flag != null) ...[
                      Text(flag!, style: const TextStyle(fontSize: MuseIconSize.flag, height: 1)),
                      const SizedBox(width: MuseSpace.s8),
                    ],
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: MuseBoard.pickNameBalance),
                        child: MuseSweep(
                          active: busy,
                          timeout: museSwitchSweepTimeout,
                          // 1.37.0 排版：长节点名先缩小一级，再在 - _ 等处换行（最多两行），不截成「DediRock-LosAng…」
                          child: MuseFitText(
                            text,
                            style: MuseTextLevel.headline.style(context, color: mt.text1).copyWith(fontFamily: MuseFont.family, fontFamilyFallback: MuseFont.fallback),
                            extraLineWhenLarge: true,
                            smaller: MuseTextLevel.body.style(context, color: mt.text1, weight: FontWeight.w600).copyWith(fontFamily: MuseFont.family, fontFamilyFallback: MuseFont.fallback),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: MuseSpace.s8),
                    const SignalArrow(kind: SignalArrowKind.swapVertical),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 出发板「订阅」行：点 ⇅ 就地列出全部订阅，点一项切过去。
class MuseBoardSubRow extends ConsumerWidget {
  const MuseBoardSubRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profiles = ref.watch(profilesNotifierProvider).valueOrNull ?? const <ProfileEntity>[];
    final byId = {for (final p in profiles) p.id: p};
    final ordered = [for (final id in museOrderIds(profiles.map((e) => e.id).toList(), ref.watch(MusePrefs.profileOrder))) ?byId[id]];
    final name = ref.watch(museActiveProfileNameProvider)?.trim() ?? '';
    return MuseBoardLabelled(
      label: '订阅',
      child: MuseBoardPickBox(
        key: const ValueKey('home_board_sub'),
        tapKey: const ValueKey('home_board_sub_pick'),
        text: name,
        semantics: '切换订阅，当前 $name',
        items: [
          for (final p in ordered)
            MuseMenuItem(
              label: p.name,
              checked: p.active,
              onTap: p.active ? () {} : () => unawaited(ref.read(profilesNotifierProvider.notifier).selectActiveProfile(p.id)),
            ),
        ],
      ),
    );
  }
}

/// 出发板「节点」行：点 ⇅ 就地列出当前分组的节点（带延迟），点一项切过去（内核 selector 热切换，不重连）。
class MuseBoardNodeRow extends ConsumerWidget {
  const MuseBoardNodeRow({super.key, required this.text, this.flag});

  final String text;
  final String? flag;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final group = ref.watch(museNodeGroupProvider).valueOrNull;
    final since = ref.watch(museConnectedSinceProvider).valueOrNull;
    final shown = ref.watch(museShownPickProvider);
    // 1.18.0 P3 等待态扫光：切节点时（卡内节点行删去后）在出发板「节点」行上扫光
    final switching = ref.watch(museNodeSwitchingProvider);
    final items = <MuseMenuItem>[
      if (group != null)
        for (final e in group.items)
          MuseMenuItem(
            label: museBoardPickLabel(museStripFlags(shown(museNodeName(e))), museFreshDelay(e, since), flag: museFlagEmoji(shown(museNodeName(e))) ?? museFlagEmoji(museNodeName(e))),
            checked: e.tag == group.selected,
            onTap: e.tag == group.selected ? () {} : () => unawaited(musePickNode(ref, group.tag, e.tag)),
          ),
    ];
    return MuseBoardLabelled(
      label: '节点',
      child: MuseBoardPickBox(
        key: const ValueKey('home_board_node'),
        tapKey: const ValueKey('home_board_node_pick'),
        text: text,
        flag: flag,
        semantics: '切换节点，当前 $text',
        items: items,
        busy: switching != null,
      ),
    );
  }
}

/// 节点列表里一项的文字：旗帜 名字 · 延迟（未测不写延迟）。
String museBoardPickLabel(String name, int delay, {String? flag}) {
  final d = museBoardDelay(delay);
  return [if (flag != null) flag, name, if (d.isNotEmpty) '· $d ms'].join(' ');
}

/// 「换乘」时刻表的行：同一分组里除当前节点外、测过速的节点，按延迟从低到高取前 [MuseBoard.transferMax] 个。
/// 1.35.2：[quality] 给出时按节点质量（近 7 天历史 + 首字节）排，不可靠的放最后。
List<OutboundInfo> museTransferNodes(OutboundGroup? group, DateTime? since, {MuseNodeQuality Function(OutboundInfo)? quality}) {
  if (group == null) return const [];
  final rows = [
    for (final e in group.items)
      if (e.tag != group.selected && !e.isGroup && museBoardDelay(museFreshDelay(e, since)).isNotEmpty) e,
  ];
  if (quality == null) {
    rows.sort((a, b) => museFreshDelay(a, since).compareTo(museFreshDelay(b, since)));
  } else {
    final q = {for (final e in rows) e.tag: quality(e)};
    rows.sort((a, b) {
      final qa = q[a.tag]!, qb = q[b.tag]!;
      if (qa.unreliable != qb.unreliable) return qa.unreliable ? 1 : -1;
      return qa.score.compareTo(qb.score);
    });
  }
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
    final history = ref.watch(museNodeHistoryProvider);
    final ttfb = ref.watch(museTtfbProvider);
    final rows = museTransferNodes(group, since, quality: (e) => museNodeQualityOf(e, delay: museFreshDelay(e, since), history: history, ttfb: ttfb));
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
      label: museZh('换到 $name，延迟 $delay 毫秒'),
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
                    // 1.37.0 排版：长名字先缩小一级，再换行（最多两行），不截断
                    child: MuseFitText(
                      name,
                      style: MuseTextLevel.body.style(context, color: mt.text1).merge(digits),
                      extraLineWhenLarge: true,
                      smaller: MuseTextLevel.secondary.style(context, color: mt.text1).merge(digits),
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
