// 穿云 - node list: node rows (lazily built sections, row reuse by input, protocol tag, flag box). Split out of node_list.dart in 1.9.0 (same library, behaviour unchanged).
// Part of 穿云 (GPLv3).

part of 'node_list.dart';

/// 1.6.0 C11: the slot of one row in a lazily built section (found again after the order changes).
/// 1.35.0：节点卡的排法。平时是固定高度的网格（每张卡一个槽位：排序变化时卡整体挪位、不重建，1.6.0 C11）；
/// 有卡翻到详情面时改按行排（那张变高、同行其他卡拉齐，设计规格 §3.2）。每张卡挂一个本段专属的 GlobalKey，
/// 两种排法之间切换时卡的元素（连同翻面状态）整体搬过去。
class _NodeCardRows extends StatefulWidget {
  const _NodeCardRows({required this.rows, required this.cols, required this.cards, required this.unique, required this.rowSlots, required this.slots, required this.extent});

  final int rows;
  final int cols;
  final List<Widget> cards;
  final bool unique;
  final Map<Key, int> rowSlots;
  final Map<Key, int> slots;
  final double extent;

  @override
  State<_NodeCardRows> createState() => _NodeCardRowsState();
}

class _NodeCardRowsState extends State<_NodeCardRows> {
  final _keys = <Key, GlobalKey>{};
  late bool _rows = MuseNodeCardFlip.openDetails.value > 0;

  @override
  void initState() {
    super.initState();
    MuseNodeCardFlip.openDetails.addListener(_onDetails);
  }

  @override
  void dispose() {
    MuseNodeCardFlip.openDetails.removeListener(_onDetails);
    super.dispose();
  }

  void _onDetails() {
    final rows = MuseNodeCardFlip.openDetails.value > 0;
    if (rows == _rows || !mounted) return;
    // 点按翻面时（空闲阶段）当帧就换排法；卡被回收（树收尾阶段）时放到帧后
    if (SchedulerBinding.instance.schedulerPhase == SchedulerPhase.idle) {
      setState(() => _rows = rows);
    } else {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted && (MuseNodeCardFlip.openDetails.value > 0) != _rows) setState(() => _rows = MuseNodeCardFlip.openDetails.value > 0);
      });
      SchedulerBinding.instance.ensureVisualUpdate();
    }
  }

  Widget _card(Widget c) {
    final k = c.key;
    if (k == null || !widget.unique) return c;
    return KeyedSubtree(key: _keys.putIfAbsent(k, GlobalKey.new), child: c);
  }

  Widget _slot(Key? k, Widget child) => k == null || !widget.unique ? child : KeyedSubtree(key: _NodeSlotKey(k), child: child);

  @override
  void didUpdateWidget(_NodeCardRows old) {
    super.didUpdateWidget(old);
    // 节点没了就丢掉它的 key（订阅换了 / 节点删了）
    if (_keys.length > widget.cards.length * 2) {
      final live = {for (final c in widget.cards) ?c.key};
      _keys.removeWhere((k, _) => !live.contains(k));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cols = widget.cols;
    final children = widget.cards;
    if (!_rows) {
      return SliverGrid.builder(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: cols,
          mainAxisExtent: widget.extent,
          crossAxisSpacing: MuseSpace.s8,
          mainAxisSpacing: MuseSpace.s8,
        ),
        itemCount: children.length,
        findChildIndexCallback: widget.unique ? (k) => k is _NodeSlotKey ? widget.slots[k.row] : null : null,
        itemBuilder: (context, i) => _slot(children[i].key, _card(children[i])),
      );
    }
    return SliverList.builder(
      itemCount: widget.rows,
      findChildIndexCallback: widget.unique ? (k) => k is _NodeSlotKey ? widget.rowSlots[k.row] : null : null,
      itemBuilder: (context, r) {
        final cards = [for (var i = r * cols; i < math.min(children.length, (r + 1) * cols); i++) children[i]];
        final row = Padding(
          padding: EdgeInsets.only(top: r == 0 ? 0 : MuseSpace.s8),
          child: ConstrainedBox(
            // 没翻面的行与网格同高，翻面的那行按详情面长高
            constraints: BoxConstraints(minHeight: widget.extent),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < cols; i++) ...[
                    if (i > 0) const SizedBox(width: MuseSpace.s8),
                    Expanded(child: i < cards.length ? _card(cards[i]) : const SizedBox.shrink()),
                  ],
                ],
              ),
            ),
          ),
        );
        return _slot(cards.first.key, row);
      },
    );
  }
}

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
    // 1.35.0：节点卡（自己画卡片的）按行排：一行 [cols] 张，翻到详情面的那张变高、同行其他卡拉齐（设计规格 §3.2）
    if (selfDecorated && children.isNotEmpty) {
      final rows = (children.length + cols - 1) ~/ cols;
      final rowSlots = <Key, int>{
        for (var r = 0; r < rows; r++)
          if (children[r * cols].key != null) children[r * cols].key!: r,
      };
      return SliverPadding(
        key: key,
        padding: EdgeInsets.fromLTRB(margin, MuseSpace.s8, margin, 0),
        sliver: SliverMainAxisGroup(
          slivers: [
            if (header != null) SliverToBoxAdapter(child: _header(context)),
            _NodeCardRows(rows: rows, cols: cols, cards: children, unique: unique, rowSlots: rowSlots, slots: slots, extent: extent),
          ],
        ),
      );
    }
    if (cols > 1 && children.isNotEmpty) {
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
    this.insecure = false,
  });

  /// 1.35.2：跳过证书校验的节点：第二行小字标注风险（不拦使用）
  final bool insecure;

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
        : insecure
        ? (note.isEmpty ? museInsecureNote : '$note · $museInsecureNote')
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
                        // 1.40.0：名字（缩小一级、最多两行）在标签旁放不下时，协议回到第二行，名字不省略
                        final nameW = box.maxWidth - tagWidth - MuseSpace.s8 - (favorite ? MuseIconSize.tiny + MuseSpace.s4 : 0);
                        final smallName = MuseTextLevel.secondary.style(context).copyWith(fontFamily: MuseFont.family, fontFamilyFallback: MuseFont.fallback);
                        final showTag = protocolTag != null && tagWidth <= box.maxWidth * MuseSize.protocolTagShare && museFitsLines(context, flag == null ? name : museStripFlags(name), smallName, nameW);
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
                                  // 1.37.0 排版：放不下时先缩小一级字号，再换行（最多两行，行高随内容），不截断
                                  child: MuseFitText(
                                    flag == null ? name : museStripFlags(name),
                                    // 1.40.0：延迟列与协议标签变宽（字不再缩小），窄的行里长名字最多三行，不省略
                                    maxLines: 3,
                                    style: MuseType.body(context).copyWith(fontWeight: selected ? FontWeight.w600 : FontWeight.w400, fontFamily: MuseFont.family, fontFamilyFallback: MuseFont.fallback),
                                    extraLineWhenLarge: true,
                                    smaller: MuseTextLevel.secondary.style(context, color: MuseTheme.of(context).text1, weight: selected ? FontWeight.w600 : FontWeight.w400).copyWith(fontFamily: MuseFont.family, fontFamilyFallback: MuseFont.fallback),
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
                      // 1.40.0：最多缩到实际 14（不再缩成小字）
                      child: MuseFloorFit(
                        key: ValueKey(delayText),
                        smallest: MuseTextLevel.body.size,
                        reflow: false,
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

/// 1.11.0 (A) / 1.35.0 翻牌节点卡：正面只有 国旗 + 国家、节点名、实时延迟（彩色小点 + 翻牌数字 + ms）；
/// 单击 = 选中（卡片绕横轴翻到反色面，只翻一次）；长按或卡角 ⓘ = 翻到详情面（地址打码、端口、传输、流量，
/// 卡片变高、同行的卡拉齐），详情面上「更多」打开原来的节点详情。系统「移除动画」时直接换面。
/// [inUse] = 分组（自动最快 / 负载均衡）此刻正在用的节点：主题色描边。
class MuseNodeCard extends ConsumerStatefulWidget {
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
    this.insecure = false,
    this.historyText,
    this.ttfbText,
  });

  /// 1.35.2：跳过证书校验：正面小字标注风险（不拦使用），详情面写明
  final bool insecure;

  /// 1.35.2：详情面「近 7 天」（成功率 · 中位延迟）与「首字节」
  final String? historyText;
  final String? ttfbText;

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

  /// 1.35.0：详情面上的「更多」（原来长按打开的节点详情）
  final VoidCallback? onLongPress;

  /// 测试用：翻面动画启动次数。
  @visibleForTesting
  static int debugFlips = 0;

  @override
  ConsumerState<MuseNodeCard> createState() => MuseNodeCardState();
}

class MuseNodeCardState extends ConsumerState<MuseNodeCard> with SingleTickerProviderStateMixin {
  late final AnimationController _flip = AnimationController(vsync: this, duration: MuseNodeCardFlip.duration, value: 1);
  bool _details = false;
  late MuseNodeFace _from = _faceNow;
  late MuseNodeFace _to = _faceNow;

  /// 测试用：现在显示（或正翻向）的面。
  MuseNodeFace get face => _to;

  /// 测试用：是否正在翻。
  bool get flipping => _flip.isAnimating;

  MuseNodeFace get _faceNow => _details ? MuseNodeFace.back : ((widget.selected || (widget.checked ?? false)) ? MuseNodeFace.inverse : MuseNodeFace.front);

  void _turnTo(MuseNodeFace next) {
    if (next == _to) return;
    final level = museMotionLevel(context);
    if (level == MuseMotionLevel.off || MuseE2eFlags.lite) {
      _from = _to = next;
      _flip.value = 1;
      return;
    }
    _from = _flip.isAnimating && _flip.value < 0.5 ? _from : _to;
    _to = next;
    MuseNodeCard.debugFlips++;
    _flip.duration = museScaleDuration(level, MuseNodeCardFlip.duration);
    _flip.forward(from: 0);
  }

  @override
  void didUpdateWidget(MuseNodeCard old) {
    super.didUpdateWidget(old);
    if (widget.checked != null && _details) {
      _details = false;
      MuseNodeCardFlip.openDetails.value--;
    }
    final next = _faceNow;
    if (next != _to) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? setState(() => _turnTo(_faceNow)) : null);
  }

  /// 1.35.0：从详情面翻回时，前半程画的还是高的详情面——列表要等翻完再回到固定行高的网格（否则那一下溢出）。
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _flip.addStatusListener(_onFlipStatus);
    MuseNodeCardFlip.openTag.addListener(_onOtherOpened);
  }

  /// 1.35.2：同时只翻开一张——别的卡翻到背面时，这张自动翻回。
  void _onOtherOpened() {
    final t = MuseNodeCardFlip.openTag.value;
    if (_details && t != null && t != widget.proxy.tag && mounted) _toggleDetails();
  }

  void _onFlipStatus(AnimationStatus s) {
    if (s == AnimationStatus.completed) _releaseClose();
  }

  void _releaseClose() {
    if (!_closing) return;
    _closing = false;
    MuseNodeCardFlip.openDetails.value--;
  }

  @override
  void dispose() {
    MuseNodeCardFlip.openTag.removeListener(_onOtherOpened);
    if (_details && MuseNodeCardFlip.openTag.value == widget.proxy.tag) MuseNodeCardFlip.openTag.value = null;
    if (_details) MuseNodeCardFlip.openDetails.value--;
    _releaseClose();
    _flip.dispose();
    super.dispose();
  }

  void _toggleDetails() {
    if (widget.checked != null) return;
    setState(() {
      _details = !_details;
      _turnTo(_faceNow);
    });
    if (_details) {
      MuseNodeCardFlip.openDetails.value++;
      MuseNodeCardFlip.openTag.value = widget.proxy.tag;
    } else if (_flip.isAnimating) {
      _closing = true;
    } else {
      MuseNodeCardFlip.openDetails.value--;
    }
  }

  @override
  Widget build(BuildContext context) {
    MuseNodeRow.debugBuilds++;
    final mt = MuseTheme.of(context);
    final scheme = Theme.of(context).colorScheme;
    final brand = museBrandOf(context);
    final proxy = widget.proxy;
    final view = museDelayView(
      delay: proxy.urlTestDelay,
      testedAt: proxy.hasUrlTestTime() ? proxy.urlTestTime.toDateTime() : null,
      since: widget.since,
      testStarted: widget.testStarted,
      cached: widget.cachedDelay,
      reason: proxy.urlTestError,
    );
    final name = widget.displayName ?? museNodeName(proxy);
    final invalid = museIsInvalidNodeType(proxy.type);
    final own = widget.region ?? '';
    final code = own.isNotEmpty ? own : museRegionCode(name) ?? museRegionCode(museNodeName(proxy));
    final flag = own.isNotEmpty ? museCountryFlag(own) : (museFlagEmoji(name) ?? museFlagEmoji(museNodeName(proxy)));
    final regionText = invalid ? museInvalidNodeSubtitle(proxy.type) : (widget.note.isNotEmpty ? widget.note : (code == null ? '' : museCountryLabel(code)));
    final shownName = flag == null ? name : museStripFlags(name);
    final sub = ref.watch(museSubInfoProvider);
    final remaining = sub == null || sub.total <= 0 ? null : museBytes(math.max(0, sub.total - sub.upload - sub.download).toInt());
    // 1.35.2：地址、端口从保存的订阅配置读（内核节点信息不带这两项，原先永远是「—」）；只在背面时读
    final ep = _details && !proxy.isGroup ? museFindEndpoint(ref.watch(museNodeEndpointsProvider).valueOrNull ?? const {}, proxy.tag) : null;
    final shape = RoundedSuperellipseBorder(
      borderRadius: MuseRadius.cardAll,
      side: widget.inUse ? BorderSide(color: brand, width: MuseSize.nodeCardBorder) : BorderSide(color: mt.hairline),
    );

    Widget faceOf(MuseNodeFace f) {
      final inverse = f == MuseNodeFace.inverse;
      // 1.35.1：选中面跟随配色——浅色 = 浅底深字（翻牌格浅格深字），深色 = 原反色面（MuseSelectedFace）
      final bg = inverse ? MuseSelectedFace.bg(scheme, mt.card) : mt.card;
      final ink = inverse ? MuseSelectedFace.ink(scheme) : mt.text1;
      final ink2 = inverse ? MuseSelectedFace.ink2(scheme) : mt.text2;
      final flaps = inverse ? MuseFlapColors.selected(scheme, bg) : MuseFlapColors.of(scheme, bg);
      final parts = museDelayParts(view);
      final dot = museNodeDelayStyle(context, view).dot;
      final Widget corner = widget.checked != null
          ? Icon(
              widget.checked! ? Icons.check_circle_outlined : Icons.radio_button_unchecked_outlined,
              key: ValueKey('node_check_${proxy.tag}'),
              size: MuseSize.nodeCardCheck,
              color: widget.checked! ? (inverse ? ink : brand) : mt.text3,
            )
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.favorite) const Icon(Icons.star_rounded, size: MuseIconSize.tiny, color: MusePalette.star, key: ValueKey('node_star')),
                Semantics(
                  button: true,
                  label: museZh(f == MuseNodeFace.back ? '收起详情' : '节点详情'),
                  child: InkResponse(
                    key: ValueKey('node_card_info_${proxy.tag}'),
                    onTap: _toggleDetails,
                    radius: MuseIconSize.small,
                    child: Padding(
                      padding: const EdgeInsets.all(MuseSpace.s4),
                      child: Icon(f == MuseNodeFace.back ? Icons.close_outlined : Icons.info_outlined, size: MuseIconSize.tiny, color: ink2),
                    ),
                  ),
                ),
              ],
            );
      final head = Row(
        children: [
          if (flag != null) ...[
            Text(flag, style: const TextStyle(fontSize: MuseIconSize.flag, height: 1)),
            const SizedBox(width: MuseSpace.s8),
          ],
          Expanded(child: Text(regionText, maxLines: 1, overflow: TextOverflow.ellipsis, style: MuseTextLevel.secondary.style(context, color: ink2))),
          corner,
        ],
      );
      final nameStyle = MuseTextLevel.body.style(context, color: ink, weight: FontWeight.w600).copyWith(fontFamily: MuseFont.family, fontFamilyFallback: MuseFont.fallback);
      // 1.37.0 排版：正面长名字先缩小一级、再在 - _ 等处换行（最多两行），不硬截断成「DediRock-…」
      final Widget title = f == MuseNodeFace.back
          ? Text(shownName, key: const ValueKey('node_card_name'), maxLines: 2, overflow: TextOverflow.ellipsis, style: nameStyle)
          : MuseFitText(shownName, textKey: const ValueKey('node_card_name'), style: nameStyle, smaller: MuseTextLevel.secondary.style(context, color: ink, weight: FontWeight.w600).copyWith(fontFamily: MuseFont.family, fontFamilyFallback: MuseFont.fallback));
      final delay = Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          if (widget.insecure)
            Expanded(
              child: Text(
                '跳过证书校验',
                key: const ValueKey('node_card_insecure'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: MuseTextLevel.footnote.style(context, color: inverse ? ink2 : MusePalette.orange),
              ),
            ),
          if (dot != null) ...[
            Container(key: const ValueKey('node_card_dot'), width: MuseSize.dot, height: MuseSize.dot, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
            const SizedBox(width: MuseSpace.s8),
          ],
          if (parts.unit.isEmpty)
            Text(parts.number, maxLines: 1, style: MuseTextLevel.secondary.style(context, color: ink2))
          else ...[
            MuseFlipCell(
              key: const ValueKey('node_card_delay'),
              text: parts.number,
              colors: flaps,
              cellWidth: MuseBoard.cardDelayW,
              height: MuseBoard.cardDelayH,
              fontSize: MuseBoard.cardDelayFont,
              gap: MuseBoard.smallGap,
              semanticsLabel: '${parts.number} 毫秒',
            ),
            const SizedBox(width: MuseSpace.s4),
            Text(parts.unit, style: MuseTextLevel.tag.style(context, color: ink2)),
          ],
        ],
      );
      final List<Widget> body;
      if (f == MuseNodeFace.back) {
        Widget kv(String k, String v, String key) => Padding(
          padding: const EdgeInsets.only(top: MuseSpace.s4),
          child: Row(
            key: ValueKey(key),
            children: [
              SizedBox(width: MuseNodeCardFlip.keyW, child: Text(k, style: MuseTextLevel.secondary.style(context, color: ink2))),
              Expanded(child: Text(v, maxLines: 1, overflow: TextOverflow.ellipsis, style: MuseTextLevel.secondary.style(context, color: ink).copyWith(fontFamily: MuseFont.family, fontFamilyFallback: MuseFont.fallback))),
            ],
          ),
        );
        body = [
          head,
          const SizedBox(height: MuseSpace.s8),
          title,
          const SizedBox(height: MuseSpace.s8),
          Divider(height: MuseSize.hairline, thickness: MuseSize.hairline, color: mt.hairline),
          const SizedBox(height: MuseSpace.s4),
          kv('地址', proxy.isGroup ? '分组' : museEndpointHostText(ep, museMaskHost), 'node_card_addr'),
          kv('端口', proxy.isGroup ? '分组' : museEndpointPortText(ep), 'node_card_port'),
          kv('传输', proxy.isGroup ? '分组' : museNodeTransport(proxy.type), 'node_card_transport'),
          kv('流量', museNodeTrafficText(proxy.upload.toInt(), proxy.download.toInt()), 'node_card_traffic'),
          if (remaining != null) kv('剩余', remaining, 'node_card_remaining'),
          kv('延迟', view.text, 'node_card_delay_text'),
          kv('近 7 天', widget.historyText?.replaceFirst('近 7 天', '').trim() ?? '暂无', 'node_card_history'),
          kv('首字节', widget.ttfbText ?? '未测', 'node_card_ttfb'),
          if (!proxy.isGroup) MuseNodeAvailSection(tag: proxy.tag, inUse: widget.inUse, ink: ink, ink2: ink2, keyWidth: MuseNodeCardFlip.keyW), // 1.37.0
          if (widget.insecure) kv('证书', museInsecureNote, 'node_card_insecure_detail'),
          if (widget.onLongPress != null)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(key: const ValueKey('node_card_more'), onPressed: widget.onLongPress, child: const Text('更多')),
            ),
        ];
      } else {
        body = [head, const SizedBox(height: MuseSpace.s8), title, const SizedBox(height: MuseSpace.s8), const Spacer(), delay];
      }
      return Material(
        key: ValueKey(f == MuseNodeFace.inverse ? 'node_card_selected' : (f == MuseNodeFace.back ? 'node_card_back' : 'node_card')),
        color: bg,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: f == MuseNodeFace.back ? _toggleDetails : widget.onTap,
          onLongPress: widget.checked == null ? _toggleDetails : null,
          child: Padding(
            padding: const EdgeInsets.all(MuseNodeCardFlip.pad),
            child: f == MuseNodeFace.back
                ? Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: body)
                : ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: MuseNodeCardFlip.frontMin),
                    child: IntrinsicHeight(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: body)),
                  ),
          ),
        ),
      );
    }

    final card = AnimatedBuilder(
      animation: _flip,
      builder: (context, _) {
        final v = _flip.value;
        if (v >= 1 || _from == _to) return faceOf(_to);
        // 前半程旧面绕横轴翻走（0 → 90°），后半程新面从 -90° 翻回 0°（rotateX，带一点透视）
        final first = v < 0.5;
        final angle = first ? v * math.pi : (v - 1) * math.pi;
        return Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..setEntry(3, 2, MuseNodeCardFlip.perspective)
            ..rotateX(angle),
          child: faceOf(first ? _from : _to),
        );
      },
    );
    // 1.16.0 B11: 读屏读「节点 名称，延迟」，并说明点按的作用
    return Semantics(
      button: true,
      selected: widget.selected,
      label: museZh(museNodeSemanticsLabel(museStripFlags(name), view.text, selected: widget.selected)),
      hint: museZh(widget.selected ? null : '点按切换到这个节点'),
      child: MuseTactile(
        key: ValueKey('node_tactile_${proxy.tag}'),
        shape: shape,
        dark: mt.dark,
        child: RepaintBoundary(child: widget.dimmed ? Opacity(opacity: 0.55, child: card) : card),
      ),
    );
  }
}

/// 1.35.0 翻牌节点卡的尺寸与动效。
abstract final class MuseNodeCardFlip {
  /// 现在翻在详情面的卡有几张（节点列表据此在「网格」与「按行排」之间切换）
  static final openDetails = ValueNotifier<int>(0);

  /// 1.35.2：现在翻在背面的那张卡（节点名）；同时只许一张
  static final openTag = ValueNotifier<String?>(null);

  /// 翻一次（两个半程）
  static const duration = Duration(milliseconds: 420);

  /// 透视强度（Matrix4 第 3 行第 2 列）
  static const perspective = 0.0015;

  /// 卡片内边距、正面最小高度、详情面左列宽
  static const pad = 14.0;
  static const frontMin = 92.0;
  static const keyW = 40.0;

  /// 反色面上次要文字的透明度
  static const inverseSecondary = 0.72;
}

/// 1.16.0 B11: what the screen reader says for a node card (Chinese, the latency text included).
String museNodeSemanticsLabel(String name, String latency, {required bool selected}) {
  // 1.35.2 第二批 #6：读屏念「毫秒」，不念 ms
  final l = latency.trim().replaceAllMapped(RegExp(r'(\d)\s*ms\b'), (m) => '${m[1]} 毫秒');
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
