// 穿云 - node list: node rows (lazily built sections, row reuse by input, protocol tag, flag box). Split out of node_list.dart in 1.9.0 (same library, behaviour unchanged).
// Part of 穿云 (GPLv3).

part of 'node_list.dart';

/// 1.6.0 C11: the slot of one row in a lazily built section (found again after the order changes).
class _NodeSlotKey extends LocalKey {
  const _NodeSlotKey(this.row);
  final Key row;

  @override
  bool operator ==(Object other) => other is _NodeSlotKey && other.row == row;

  @override
  int get hashCode => Object.hash(_NodeSlotKey, row);
}

/// 1.6.0 C11: the rows built for one set of list-wide inputs, by node tag.
class _NodeRowMemo {
  _NodeRowMemo(this.scope);
  final Object? scope;
  final rows = <String, (Object, Widget)>{};
}

/// One card of node rows with an optional caption above.
class _NodeSection extends StatelessWidget {
  const _NodeSection({
    super.key,
    this.header,
    required this.margin,
    required this.children,
    this.collapsed,
    this.onHeaderTap,
    this.asList = false,
    this.selfDecorated = false,
  });

  /// 1.11.0: always one column of rows (groups that do not fit the mode bar)
  final bool asList;

  /// 1.11.0 (A): each child draws its own card (selected fill / outline), no card box around it
  final bool selfDecorated;

  final String? header;
  final double margin;
  final List<Widget> children;

  /// null = not foldable
  final bool? collapsed;
  final VoidCallback? onHeaderTap;

  Widget _header(BuildContext context) {
    final mt = MuseTheme.of(context);
    return InkWell(
      onTap: onHeaderTap,
      borderRadius: MuseRadius.smallAll,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(MuseSpace.s16, MuseSpace.s4, MuseSpace.s16, MuseSpace.s8),
        child: Row(
          children: [
            Expanded(child: Text(header!, style: MuseType.caption(context))),
            if (collapsed != null)
              Icon(
                collapsed! ? Icons.expand_more_outlined : Icons.expand_less_outlined,
                size: MuseIconSize.tiny,
                color: mt.text3,
              ),
          ],
        ),
      ),
    );
  }

  /// 1.5.0 #22: the same section as a sliver whose rows are built only when scrolled into view.
  Widget buildSliver(BuildContext context, {int columns = 1, double extent = 0}) {
    final mt = MuseTheme.of(context);
    final cols = asList ? 1 : columns;
    final last = children.length - 1;
    // 1.6.0 C11: when the order changes (a new delay under 按延迟), a row keeps its element and moves
    // instead of every row after it being rebuilt in its new slot
    final slots = <Key, int>{for (var i = 0; i < children.length; i++) ?children[i].key: i};
    // (a key seen twice would clash: then the rows stay in plain index slots)
    final unique = slots.length == children.where((c) => c.key != null).length;
    int? findSlot(Key key) => key is _NodeSlotKey ? slots[key.row] : null;
    Widget slot(int i, Widget child) {
      final k = children[i].key;
      return k == null || !unique ? child : KeyedSubtree(key: _NodeSlotKey(k), child: child);
    }
    if ((cols > 1 || selfDecorated) && children.isNotEmpty) {
      return SliverPadding(
        key: key,
        padding: EdgeInsets.fromLTRB(margin, MuseSpace.s8, margin, 0),
        sliver: SliverMainAxisGroup(
          slivers: [
            if (header != null) SliverToBoxAdapter(child: _header(context)),
            SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                mainAxisExtent: extent,
                crossAxisSpacing: MuseSpace.s8,
                mainAxisSpacing: MuseSpace.s8,
              ),
              itemCount: children.length,
              findChildIndexCallback: findSlot,
              itemBuilder: (context, i) => selfDecorated
                  ? slot(i, children[i])
                  : slot(
                i,
                DecoratedBox(
                  key: const ValueKey('node_card'),
                  decoration: mt.cardDecoration(),
                  child: ClipRSuperellipse(
                    borderRadius: MuseRadius.cardAll,
                    child: Material(type: MaterialType.transparency, child: Center(child: children[i])),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }
    const top = BorderRadius.vertical(top: Radius.circular(MuseRadius.card));
    const bottom = BorderRadius.vertical(bottom: Radius.circular(MuseRadius.card));
    return SliverPadding(
      key: key,
      padding: EdgeInsets.fromLTRB(margin, MuseSpace.s8, margin, 0),
      sliver: SliverMainAxisGroup(
        slivers: [
          if (header != null) SliverToBoxAdapter(child: _header(context)),
          if (children.isNotEmpty)
            DecoratedSliver(
              decoration: mt.cardDecoration(),
              sliver: SliverList.builder(
                itemCount: children.length,
                findChildIndexCallback: findSlot,
                itemBuilder: (context, i) {
                  Widget row = Material(
                    type: MaterialType.transparency,
                    child: i == last
                        ? children[i]
                        : Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              children[i],
                              Divider(height: MuseSize.hairline, thickness: MuseSize.hairline, indent: MuseSize.rowIndent, color: mt.hairline),
                            ],
                          ),
                  );
                  // the first / last row keeps the card's rounded corners (selected background, splash)
                  if (i == 0 || i == last) {
                    row = ClipRSuperellipse(borderRadius: i == 0 && i == last ? MuseRadius.cardAll : (i == 0 ? top : bottom), child: row);
                  }
                  return slot(i, row);
                },
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mt = MuseTheme.of(context);
    final items = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      items.add(children[i]);
      if (i != children.length - 1) items.add(Divider(height: MuseSize.hairline, thickness: MuseSize.hairline, indent: MuseSize.rowIndent, color: mt.hairline));
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(margin, MuseSpace.s8, margin, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (header != null)
            InkWell(
              onTap: onHeaderTap,
              borderRadius: MuseRadius.smallAll,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(MuseSpace.s16, MuseSpace.s4, MuseSpace.s16, MuseSpace.s8),
                child: Row(
                  children: [
                    Expanded(child: Text(header!, style: MuseType.caption(context))),
                    if (collapsed != null)
                      Icon(
                        collapsed! ? Icons.expand_more_outlined : Icons.expand_less_outlined,
                        size: MuseIconSize.tiny,
                        color: mt.text3,
                      ),
                  ],
                ),
              ),
            ),
          if (items.isNotEmpty)
          DecoratedBox(
            decoration: mt.cardDecoration(),
            child: ClipRSuperellipse(
              borderRadius: MuseRadius.cardAll,
              child: Material(type: MaterialType.transparency, child: Column(children: items)),
            ),
          ),
        ],
      ),
    );
  }
}

/// One node: flag | name + protocol | latency (right-aligned, tabular, coloured by speed; 1.10.0: no
/// status dot).
/// Selected = light-blue background with a 4 px blue bar on the left.
class MuseNodeRow extends StatelessWidget {
  const MuseNodeRow({
    super.key,
    required this.proxy,
    required this.since,
    required this.nodeCount,
    required this.selected,
    required this.onTap,
    this.onLongPress,
    this.testStarted,
    this.cachedDelay,
    this.dimmed = false,
    this.favorite = false,
    this.displayName,
    this.note = '',
    this.checked,
    this.shownPick,
    this.region,
    this.padV = MuseSpace.s12,
  });

  /// 1.6.0 C5: vertical padding (紧凑 / 标准 / 宽松)
  final double padV;

  /// 1.6.0 #32: region set by hand (ISO code; null / '' = from the name)
  final String? region;

  /// 1.5.3: a group's pick as its row shows it
  final String Function(String raw)? shownPick;

  /// 1.4.0: the user's own name (or the tidied one) instead of the subscription's
  final String? displayName;
  final String note;

  /// 1.4.1 多选: null = not selecting, else whether this row is picked
  final bool? checked;
  final OutboundInfo proxy;
  final DateTime? since;
  final DateTime? testStarted;
  final int? cachedDelay;
  final bool dimmed;
  final int nodeCount;
  final bool selected;
  final bool favorite;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  /// 1.6.0 C11: how many times a row was built (the rebuild-count test reads it).
  @visibleForTesting
  static int debugBuilds = 0;

  @override
  Widget build(BuildContext context) {
    debugBuilds++;
    final mt = MuseTheme.of(context);
    final view = museDelayView(
      delay: proxy.urlTestDelay,
      testedAt: proxy.hasUrlTestTime() ? proxy.urlTestTime.toDateTime() : null,
      since: since,
      testStarted: proxy.isGroup ? null : testStarted,
      cached: cachedDelay,
      reason: proxy.urlTestError,
    );
    final delayText = view.text;
    final rowDot = museNodeDelayStyle(context, view).dot;
    final Color delayColor = switch (view.kind) {
      MuseDelayKind.live => MuseColors.delayText(context, view.delay), // 1.21.0 V3：字色
      MuseDelayKind.timeout => Theme.of(context).colorScheme.errorText,
      // 1.5.0: untested / cached delays in the secondary grey (tertiary is for icons only)
      _ => mt.text2,
    };
    final fullName = displayName ?? museNodeName(proxy);
    final rawName = proxy.isGroup ? fullName.split(' → ').first.trim() : fullName;
    final type = proxy.type.toLowerCase();
    final name = proxy.isGroup || type == 'direct' || type == 'block' ? museGroupName(rawName) : rawName;
    final invalid = !proxy.isGroup && museIsInvalidNodeType(proxy.type);
    // 1.5.3: the protocol is a small tag after the name; the second line only says something new
    final protocolTag = proxy.isGroup || invalid || type == 'direct' || type == 'block' ? null : museProtocolShort(proxy.type);
    final subtitle = proxy.isGroup
        ? museGroupSubtitle(
            type: proxy.type,
            name: rawName,
            selectedDisplay: proxy.groupSelectedTagDisplay,
            nodeCount: nodeCount,
            shown: shownPick == null ? null : (raw) => museStripFlags(shownPick!(raw)),
          )
        : invalid
        ? museInvalidNodeSubtitle(proxy.type)
        : note;
    final groupIcon = proxy.isGroup
        ? switch (museGroupIconKind(type: proxy.type, name: rawName, selectedDisplay: proxy.groupSelectedTagDisplay)) {
            MuseGroupIcon.autoFastest => Icons.bolt_outlined,
            MuseGroupIcon.loadBalance => Icons.balance_outlined,
            MuseGroupIcon.manual => Icons.touch_app_outlined,
            MuseGroupIcon.fallback => Icons.alt_route_outlined,
            MuseGroupIcon.other => Icons.folder_outlined,
          }
        : Icons.public_outlined;
    final own = region ?? '';
    final flag = proxy.isGroup
        ? null
        : own.isNotEmpty
        ? museCountryFlag(own)
        : (museFlagEmoji(name) ?? museFlagEmoji(museNodeName(proxy)));

    final row = Material(
      color: selected ? mt.selected : MusePalette.transparent,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Stack(
          children: [
            Padding(
              padding: EdgeInsets.symmetric(horizontal: MuseSpace.s16, vertical: padV),
              child: Row(
                children: [
                  if (checked != null)
                    SizedBox(
                      key: ValueKey('node_check_${proxy.tag}'),
                      width: MuseSize.flagBox,
                      height: MuseSize.flagBox,
                      child: Icon(
                        checked! ? Icons.check_circle_outlined : Icons.radio_button_unchecked_outlined,
                        color: checked! ? museBrandOf(context) : mt.text3,
                      ),
                    )
                  else
                    MuseFlagBox(flag: flag, icon: groupIcon, neutral: !proxy.isGroup),
                  const SizedBox(width: MuseSpace.s12),
                  Expanded(
                    // 1.5.3: the tag only when the name keeps most of the row (narrow + large
                    // text: the protocol goes back to the second line)
                    child: LayoutBuilder(
                      builder: (context, box) {
                        final tagWidth = protocolTag == null ? 0.0 : MuseProtocolTag.widthOf(context, protocolTag);
                        final showTag = protocolTag != null && tagWidth <= box.maxWidth * MuseSize.protocolTagShare;
                        final line2 = protocolTag != null && !showTag
                            ? (subtitle.isEmpty ? protocolTag : '$protocolTag · $subtitle')
                            : subtitle;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              children: [
                                if (favorite)
                                  const Padding(
                                    padding: EdgeInsets.only(right: MuseSpace.s4),
                                    child: Icon(Icons.star_rounded, size: MuseIconSize.tiny, color: MusePalette.star, key: ValueKey('node_star')),
                                  ),
                                Flexible(
                                  child: Text(
                                    flag == null ? name : museStripFlags(name),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: MuseType.body(context).copyWith(fontWeight: selected ? FontWeight.w600 : FontWeight.w400, fontFamily: MuseFont.family, fontFamilyFallback: MuseFont.fallback),
                                  ),
                                ),
                                if (showTag) ...[
                                  const SizedBox(width: MuseSpace.s8),
                                  MuseProtocolTag(text: protocolTag),
                                ],
                              ],
                            ),
                            if (line2.isNotEmpty)
                              Text(line2, maxLines: 1, overflow: TextOverflow.ellipsis, style: MuseType.caption(context)),
                          ],
                        );
                      },
                    ),
                  ),
                  const SizedBox(width: MuseSpace.s8),
                  // 1.10.0: no status dot; the number itself is coloured by speed (超时 in red)
                  SizedBox(
                    width: MuseSize.latencyColumn,
                    child: AnimatedSwitcher(
                      duration: museMotion(context),
                      transitionBuilder: (child, animation) => FadeTransition(opacity: animation, child: child),
                      layoutBuilder: (current, previous) =>
                          Stack(alignment: Alignment.centerRight, children: [...previous, ?current]),
                      // 1.26.0：与卡片一致，数字前一颗灯色圆点（窄 / 大字号时整体缩小，不挤掉数字）
                      child: FittedBox(
                        key: ValueKey(delayText),
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (rowDot != null) museNodeDelayDot(rowDot),
                            Text(
                              delayText,
                              textAlign: TextAlign.right,
                              style: MuseType.body(context).copyWith(color: delayColor, fontFeatures: MuseType.tabular, fontFamily: MuseFont.family, fontFamilyFallback: MuseFont.fallback),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            // 1.6.1: a short rounded accent mark (the row itself is filled with the tonal
            // selected colour) instead of a full-height bar
            if (selected)
              Positioned(
                left: 0,
                top: 0,
                bottom: 0,
                child: Center(
                  child: SizedBox(
                    width: MuseSize.selectedBar,
                    height: MuseSize.selectedMark,
                    child: DecoratedBox(
                      key: const ValueKey('node_selected_bar'),
                      decoration: ShapeDecoration(color: museBrandOf(context), shape: MuseShape.full),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    return dimmed ? Opacity(opacity: 0.55, child: row) : row;
  }
}

/// 1.5.3: the protocol as a small grey tag (instead of a whole second line). 1.10.0: plain tertiary text.
class MuseProtocolTag extends StatelessWidget {
  const MuseProtocolTag({super.key, required this.text});

  final String text;

  /// laid-out width at the current text scale
  static double widthOf(BuildContext context, String text) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: MuseType.caption(context)),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final w = tp.width + MuseSpace.s4 * 2 + MuseSpace.s8;
    tp.dispose();
    return w;
  }

  @override
  Widget build(BuildContext context) {
    final mt = MuseTheme.of(context);
    // 1.10.0: weaker — plain small text in the secondary grey, no filled box (the tertiary grey is
    // for icons only: too little contrast for text, #83)
    return Padding(
      key: const ValueKey('node_protocol_tag'),
      padding: const EdgeInsets.symmetric(horizontal: MuseSpace.s4),
      child: Text(text, maxLines: 1, softWrap: false, style: MuseType.caption(context).copyWith(color: mt.text2)),
    );
  }
}

/// 32 dp rounded square with a flag emoji (or an icon for groups).
class MuseFlagBox extends StatelessWidget {
  const MuseFlagBox({
    super.key,
    this.flag,
    this.icon = Icons.public_outlined,
    this.onBrand = false,
    this.neutral = false,
    this.circle = false,
  });

  /// 1.20.0 首页连接卡：36 圆框（[MuseHomeA.flagBox]）
  final bool circle;

  final String? flag;
  final IconData icon;

  /// 1.5.3: a node without a known region: grey icon (the brand colour is for groups)
  final bool neutral;

  /// on the blue hero card
  final bool onBrand;

  @override
  Widget build(BuildContext context) {
    final mt = MuseTheme.of(context);
    final side = circle ? MuseHomeA.flagBox : MuseSize.flagBox;
    return Container(
      width: side,
      height: side,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: onBrand ? mt.onHero.withValues(alpha: 0.1) : mt.inner,
        borderRadius: circle ? MuseRadius.fullAll : MuseRadius.smallAll,
      ),
      child: flag != null
          ? Text(flag!, style: TextStyle(fontSize: circle ? MuseHomeA.flag : MuseIconSize.flag, height: 1.1))
          : Icon(
              icon,
              key: neutral ? const ValueKey('flag_box_neutral') : null,
              size: MuseIconSize.small,
              color: onBrand ? mt.onHero : (neutral ? mt.text3 : museBrandOf(context)),
            ),
    );
  }
}

// ======================================================================= 1.11.0 节点 A 双列卡片

/// 1.11.0: height of a [MuseNodeCard] at [scale] (padding + region line + name + bottom row; the
/// text parts grow with the system font size).
double museNodeCardExtentA(double Function(double) scale) => MuseSpace.s12 * 2 + MuseSpace.s4 * 2 + scale(16 + 20 + 18);

/// 1.11.0: columns of cards for a list [width] wide (two on a phone; one only when very narrow).
int museNodeColumnsA(double width, {double textScale = 1}) {
  final min = MuseSize.nodeCardMinWidth * textScale.clamp(1.0, 1.6);
  final n = ((width + MuseSpace.s8) / (min + MuseSpace.s8)).floor();
  return n.clamp(1, 6);
}

/// 1.11.0: a delay split for the card: the number (coloured) and its unit, or a word (测速中 / 超时 / —).
({String number, String unit}) museDelayParts(MuseDelayView view) => switch (view.kind) {
  MuseDelayKind.live || MuseDelayKind.cached => (number: '${view.delay}', unit: 'ms'),
  _ => (number: view.text, unit: ''),
};

/// 1.11.0 (A): one node as a card — flag + region (small), the name (bold), the protocol as a
/// small tag and the delay bottom right (number coloured by speed, small grey 「ms」). Selected =
/// tonal accent fill + accent outline + a round tick top right. [inUse] = the node a group (自动最快 /
/// 负载均衡) is using right now: outline only.
class MuseNodeCard extends StatelessWidget {
  const MuseNodeCard({
    super.key,
    required this.proxy,
    required this.since,
    required this.selected,
    required this.onTap,
    this.onLongPress,
    this.testStarted,
    this.cachedDelay,
    this.dimmed = false,
    this.favorite = false,
    this.inUse = false,
    this.displayName,
    this.note = '',
    this.checked,
    this.region,
  });

  final OutboundInfo proxy;
  final DateTime? since;
  final DateTime? testStarted;
  final int? cachedDelay;
  final bool selected;
  final bool inUse;
  final bool dimmed;
  final bool favorite;
  final String? displayName;
  final String note;
  final String? region;

  /// 多选: null = not selecting, else whether this card is picked
  final bool? checked;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    MuseNodeRow.debugBuilds++;
    final mt = MuseTheme.of(context);
    final brand = museBrandOf(context);
    final view = museDelayView(
      delay: proxy.urlTestDelay,
      testedAt: proxy.hasUrlTestTime() ? proxy.urlTestTime.toDateTime() : null,
      since: since,
      testStarted: testStarted,
      cached: cachedDelay,
      reason: proxy.urlTestError,
    );
    // 1.23.0 P11：数字正文色 600，状态在 6dp 圆点上；慢 / 超时才给数字着色
    final delayStyle = museNodeDelayStyle(context, view);
    final delayColor = delayStyle.text;
    final parts = museDelayParts(view);
    final name = displayName ?? museNodeName(proxy);
    final invalid = museIsInvalidNodeType(proxy.type);
    final type = proxy.type.toLowerCase();
    final protocol = invalid || type == 'direct' || type == 'block' ? '' : museProtocolShort(proxy.type);
    final own = region ?? '';
    final code = own.isNotEmpty ? own : museRegionCode(name) ?? museRegionCode(museNodeName(proxy));
    final flag = own.isNotEmpty ? museCountryFlag(own) : (museFlagEmoji(name) ?? museFlagEmoji(museNodeName(proxy)));
    final regionText = invalid ? museInvalidNodeSubtitle(proxy.type) : (note.isNotEmpty ? note : (code == null ? '' : museCountryLabel(code)));
    final highlighted = selected || (checked ?? false);
    final meter = view.kind == MuseDelayKind.live || view.kind == MuseDelayKind.cached ? museLatencyMeter(view.delay) : 0.0;

    final Widget corner = checked != null
        ? Icon(
            checked! ? Icons.check_circle_outlined : Icons.radio_button_unchecked_outlined,
            key: ValueKey('node_check_${proxy.tag}'),
            size: MuseSize.nodeCardCheck,
            color: checked! ? brand : mt.text3,
          )
        : selected
        ? Container(
            key: const ValueKey('node_card_tick'),
            width: MuseSize.nodeCardCheck,
            height: MuseSize.nodeCardCheck,
            decoration: BoxDecoration(color: brand, shape: BoxShape.circle),
            child: Icon(Icons.check_outlined, size: MuseIconSize.tiny, color: museOnColor(brand)),
          )
        : favorite
        ? const Icon(Icons.star_rounded, size: MuseIconSize.tiny, color: MusePalette.star, key: ValueKey('node_star'))
        : const SizedBox.shrink();

    // 1.31.0 细边仪表：未选中 = 卡片色 + 1 px 细边；选中 = 主题色 10% 淡底 + 主题色描边；正在用 = 主题色描边
    final cardShape = RoundedSuperellipseBorder(
      borderRadius: MuseRadius.cardAll,
      side: highlighted || inUse ? BorderSide(color: brand, width: MuseSize.nodeCardBorder) : BorderSide(color: mt.hairline),
    );
    final card = Material(
      key: ValueKey(highlighted ? 'node_card_selected' : 'node_card'),
      color: highlighted ? Color.alphaBlend(brand.withValues(alpha: MuseDSBorder.selectedFill), mt.card) : mt.card,
      shape: cardShape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Stack(
          children: [
            Padding(
          padding: const EdgeInsets.symmetric(horizontal: MuseSpace.s12, vertical: MuseSpace.s12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  if (flag != null) ...[
                    Text(flag, style: const TextStyle(fontSize: MuseIconSize.flag, height: 1)),
                    const SizedBox(width: MuseSpace.s8),
                  ],
                  Expanded(
                    child: Text(regionText, maxLines: 1, overflow: TextOverflow.ellipsis, style: MuseType.caption(context)),
                  ),
                  corner,
                ],
              ),
              Text(
                flag == null ? name : museStripFlags(name),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: MuseTextLevel.secondary.style(context, color: mt.text1, weight: FontWeight.w600).copyWith(fontFamily: MuseFont.family, fontFamilyFallback: MuseFont.fallback),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  if (protocol.isNotEmpty)
                    Flexible(
                      child: Container(
                        key: const ValueKey('node_protocol_tag'),
                        padding: const EdgeInsets.symmetric(horizontal: MuseSpace.s4),
                        // 1.31.0：协议标签改成细边小标签（shadcn 的 outline badge），选中卡上描边用主题色
                        decoration: ShapeDecoration(
                          shape: MuseShape.of(MuseDSRadius.xs, side: BorderSide(color: highlighted ? brand.withValues(alpha: MuseDSBorder.selectedAlpha) : mt.hairline)),
                        ),
                        child: Text(
                          protocol,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                          // 1.19.2: on the selected card the tag text is the card's own text colour (the accent on its
                          // 16 % tint read about 1.5:1 on the dark theme)
                          style: MuseTextLevel.tag.style(context, color: highlighted ? mt.text1 : mt.text2),
                        ),
                      ),
                    )
                  else
                    const SizedBox.shrink(),
                  const SizedBox(width: MuseSpace.s4),
                  AnimatedSwitcher(
                    duration: museMotion(context),
                    transitionBuilder: (child, animation) => FadeTransition(opacity: animation, child: child),
                    child: Row(
                      key: ValueKey(view.text),
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (delayStyle.dot != null) museNodeDelayDot(delayStyle.dot!),
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: parts.number,
                                style: MuseTextLevel.secondary.style(context, color: delayColor, weight: parts.unit.isEmpty ? FontWeight.w400 : FontWeight.w600).copyWith(fontFamily: MuseFont.family, fontFamilyFallback: MuseFont.fallback, fontFeatures: MuseType.tabular),
                              ),
                              if (parts.unit.isNotEmpty)
                                TextSpan(text: ' ${parts.unit}', style: MuseTextLevel.tag.style(context, color: mt.text2)),
                            ],
                          ),
                          maxLines: 1,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
            // 1.26.0：卡片底边的延迟刻度条——越快越长，一眼看出哪几个节点快；未测 / 超时不画
            if (meter > 0)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: MuseSize.nodeMeter,
                child: ColoredBox(
                  key: const ValueKey('node_meter_track'),
                  color: highlighted ? brand.withValues(alpha: 0.12) : mt.inner,
                  child: AnimatedFractionallySizedBox(
                    duration: museMotion(context),
                    curve: MuseMotion.curve,
                    alignment: Alignment.centerLeft,
                    widthFactor: meter,
                    child: ColoredBox(key: const ValueKey('node_meter_fill'), color: delayStyle.dot ?? mt.text3),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    // 1.16.0 B11: 读屏读「节点 名称，延迟」，并说明点按的作用
    return Semantics(
      button: true,
      selected: selected,
      label: museNodeSemanticsLabel(museStripFlags(name), view.text, selected: selected),
      hint: selected ? null : '点按切换到这个节点',
      // 1.31.0：按下像实体按键一样下沉（缩 0.97、下移 1、顶边内阴影），松开弹回，可打断
      child: MuseTactile(
        key: ValueKey('node_tactile_${proxy.tag}'),
        shape: cardShape,
        dark: mt.dark,
        child: dimmed ? Opacity(opacity: 0.55, child: card) : card,
      ),
    );
  }
}

/// 1.11.0 (A): one mode of the 节点 page's top bar — 手动选择, or a group of the main selector.
class MuseNodeMode {
  const MuseNodeMode({required this.key, required this.label, this.groupTag});

  /// 'manual' or the group's tag
  final String key;
  final String label;

  /// null = 手动选择
  final String? groupTag;
}

/// 1.11.0: the modes for the bar: 手动选择 first, then each group of [groups] (自动最快, 负载均衡, …).
/// Empty when there is no group to choose (the bar is hidden then).
/// 1.20.1：「自动最快」后面不再带延迟数字（用户觉得多余；节点卡片上已有各节点延迟）。[delayOf] 保留给调用方，不再用于文字。
List<MuseNodeMode> museNodeModes(List<OutboundInfo> groups, {required int Function(OutboundInfo) delayOf}) {
  if (groups.isEmpty) return const [];
  return [
    const MuseNodeMode(key: 'manual', label: '手动选择'),
    for (final g in groups)
      MuseNodeMode(
        key: g.tag,
        groupTag: g.tag,
        label: switch (museGroupIconKind(type: g.type, name: museNodeName(g).split(' → ').first.trim(), selectedDisplay: g.groupSelectedTagDisplay)) {
          MuseGroupIcon.autoFastest => '自动最快',
          MuseGroupIcon.loadBalance => '负载均衡',
          _ => museGroupName(museNodeName(g).split(' → ').first.trim()),
        },
      ),
  ];
}

/// 1.11.0: which mode the main group is in ([selected] = its pick).
String museNodeModeOf(List<MuseNodeMode> modes, String selected) =>
    modes.where((m) => m.groupTag != null && m.groupTag == selected).firstOrNull?.key ?? 'manual';

/// 1.11.0: the node 「手动选择」 switches to from a group: the most recent node still in the list,
/// else the fastest one that passed its test, else the first node; null when there is none.
String? museManualPick({required List<String> recent, required List<OutboundInfo> nodes, required int Function(OutboundInfo) delayOf}) {
  final present = {for (final n in nodes) n.tag};
  for (final r in recent) {
    if (present.contains(r)) return r;
  }
  final tested = [for (final n in nodes) if (museIsValidDelayMs(delayOf(n))) n]..sort((a, b) => delayOf(a).compareTo(delayOf(b)));
  return tested.firstOrNull?.tag ?? nodes.firstOrNull?.tag;
}

/// 1.11.0 (A): 手动选择 / 自动最快 / 负载均衡（1.20.1 起不带延迟数字）。
/// 1.23.0 P14 / P15：改用 [MuseSegmented]（同一种「抬起」式选中、可拖的滑块），不再用强调色实底。
class MuseNodeModeBar extends StatelessWidget {
  const MuseNodeModeBar({super.key, required this.modes, required this.selected, required this.onChanged});

  final List<MuseNodeMode> modes;
  final String selected;
  final ValueChanged<MuseNodeMode> onChanged;

  @override
  Widget build(BuildContext context) => KeyedSubtree(
    key: const ValueKey('node_mode_bar'),
    child: MuseSegmented<MuseNodeMode>(
      values: modes,
      selected: modes.where((m) => m.key == selected).firstOrNull ?? modes.first,
      label: (m) => m.label,
      onChanged: onChanged,
      height: MuseSize.nodeModeBar,
      large: true,
    ),
  );
}

/// 1.16.0 B11: what the screen reader says for a node card (Chinese, the latency text included).
String museNodeSemanticsLabel(String name, String latency, {required bool selected}) {
  final l = latency.trim();
  return [if (selected) '当前节点', '节点 $name', if (l.isNotEmpty) '延迟 $l'].join('，');
}

/// 1.23.0 P11：延迟的样式。数字平时用正文色（只有慢、超时才着色），状态放在数字前一颗 6dp 的灯色圆点上；
/// 未测、测速中、旧结果不放圆点、用次要色。颜色不是唯一的信息：读屏文字里带着延迟值。
({Color text, Color? dot}) museNodeDelayStyle(BuildContext context, MuseDelayView view) {
  final s = Theme.of(context).colorScheme;
  final mt = MuseTheme.of(context);
  return switch (view.kind) {
    MuseDelayKind.live => switch (museLatencyLevel(view.delay)) {
      MuseLatencyLevel.good => (text: mt.text1, dot: MuseColors.delay(context, view.delay)),
      MuseLatencyLevel.fair || MuseLatencyLevel.bad => (text: MuseColors.delayText(context, view.delay), dot: MuseColors.delay(context, view.delay)),
      MuseLatencyLevel.unknown => (text: mt.text2, dot: null),
    },
    MuseDelayKind.timeout => (text: s.errorText, dot: MusePalette.red),
    _ => (text: mt.text2, dot: null),
  };
}

/// 1.23.0 P11：延迟数字前的状态圆点（6dp，后面空 6dp）。
Widget museNodeDelayDot(Color color) => Padding(
  padding: const EdgeInsets.only(right: MuseHomeA.delayDot),
  child: Container(
    key: const ValueKey('node_delay_dot'),
    width: MuseHomeA.delayDot,
    height: MuseHomeA.delayDot,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  ),
);
