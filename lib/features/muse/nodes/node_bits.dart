// 穿云 - node list: protocol tag, flag box, card extent/columns, delay parts, address masking. Split out of node_rows.dart in 1.35.0 (same library, behaviour unchanged).
// Part of 穿云 (GPLv3).

part of 'node_list.dart';

/// 1.5.3: the protocol as a small grey tag (instead of a whole second line). 1.10.0: plain tertiary text.
class MuseProtocolTag extends StatelessWidget {
  const MuseProtocolTag({super.key, required this.text});

  final String text;

  /// laid-out width at the current text scale
  static double widthOf(BuildContext context, String text) {
    final tp = TextPainter(
      text: TextSpan(text: museZh(text), style: MuseType.caption(context)),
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
/// 1.35.0：翻牌节点卡正面的高度（网格固定行高）：内边距 + max(最小正面高, 地区行 + 节点名 + 翻牌延迟)。
double museNodeCardExtentA(double Function(double) scale) {
  final delay = math.max(math.min(scale(MuseBoard.cardDelayH), MuseBoard.cardDelayH * MuseBoard.maxScale), scale(MuseTextLevel.secondary.lineHeight));
  // 1.37.0：节点名留两行小一级字（长名字换行而不截断）的高度
  final name = math.max(scale(MuseTextLevel.body.lineHeight), scale(MuseTextLevel.secondary.lineHeight) * 2);
  // 1.37.0：地区行的实际高度 = max(小字行高, 右上角「详情」按钮 = 图标 + 上下各 s4)，按钮比字高时也算进去
  final head = math.max(scale(MuseTextLevel.secondary.lineHeight), MuseIconSize.tiny + MuseSpace.s4 * 2);
  final content = head + MuseSpace.s8 + name + MuseSpace.s8 + delay;
  return (MuseNodeCardFlip.pad * 2 + math.max(MuseNodeCardFlip.frontMin, content)).ceilToDouble();
}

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

/// 1.35.0 节点卡的三面（设计规格 §3.2）：正面、选中后的反色面、详情面。
enum MuseNodeFace { front, inverse, back }

/// 1.35.0：地址打码——域名只留最后两段（`••••.example.com`），IPv4 只留后两段（`•••.•••.12.34`），其余整段打码。
String museMaskHost(String host) {
  final h = host.trim();
  if (h.isEmpty) return '—';
  final v4 = RegExp(r'^\d{1,3}(\.\d{1,3}){3}$');
  if (v4.hasMatch(h)) {
    final p = h.split('.');
    return '•••.•••.${p[2]}.${p[3]}';
  }
  if (h.contains(':')) return '••••:${h.split(':').last}';
  final p = h.split('.');
  if (p.length <= 2) return '••••.${p.last}';
  return '••••.${p.sublist(p.length - 2).join('.')}';
}

/// 1.35.0：节点的传输（按协议判断：基于 QUIC 的是 UDP · QUIC，WireGuard 是 UDP，其余 TCP；有 TLS 的协议加 TLS）。
String museNodeTransport(String type) {
  final t = type.toLowerCase();
  if (t == 'hysteria' || t == 'hysteria2' || t == 'tuic') return 'UDP · QUIC';
  if (t == 'wireguard') return 'UDP';
  if (t == 'trojan' || t == 'anytls') return 'TCP · TLS';
  return 'TCP';
}

/// 多选时列表下面的批量操作栏（全选 / 测延迟 / 收藏 / 隐藏 / 复制）。1.39.0 自 node_list.dart 拆出，行为不变。
Widget _nodeBatchFrame(
  BuildContext context,
  WidgetRef ref, {
  required Widget framed,
  required ValueNotifier<Set<String>> picked,
  required ValueNotifier<bool> selecting,
  required OutboundGroup group,
  required bool running,
  required double margin,
}) {
  final mt = MuseTheme.of(context);
  final sel = picked.value;
  final allNodes = [for (final e in group.items) if (!e.isGroup) e.tag];
  void toast(String t) {
    try {
      ref.read(inAppNotificationControllerProvider).showSuccessToast(t);
    } catch (_) {}
  }

  Future<void> done(String msg) async {
    toast(msg);
    selecting.value = false;
    picked.value = const {};
  }

  Widget action(String key, IconData icon, String label, Future<void> Function()? onTap) => Expanded(
    child: TextButton.icon(
      key: ValueKey('node_batch_$key'),
      onPressed: sel.isEmpty || onTap == null ? null : onTap,
      icon: Icon(icon, size: MuseIconSize.small),
      label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
    ),
  );

  return Column(
    children: [
      Expanded(child: framed),
      Material(
        color: mt.card,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: margin, vertical: MuseSpace.s4),
            child: Row(
              key: const ValueKey('node_batch_bar'),
              children: [
                TextButton(
                  key: const ValueKey('node_batch_all'),
                  onPressed: () => picked.value = sel.length == allNodes.length ? const {} : allNodes.toSet(),
                  child: Text(sel.length == allNodes.length ? '全不选' : '全选'),
                ),
                action('test', Icons.speed_outlined, '测延迟', running ? () async {
                  await museTestNodes(ref, sel);
                  await done('已开始测延迟 ${sel.length} 个节点');
                } : null),
                action('favorite', Icons.star_outlined, '收藏', () async {
                  var raw = ref.read(Preferences.museFavoriteNodes);
                  for (final t in sel) {
                    if (!museParseFavorites(raw).contains(t)) raw = museToggleFavorite(raw, t);
                  }
                  await ref.read(Preferences.museFavoriteNodes.notifier).update(raw);
                  await done('已收藏 ${sel.length} 个');
                }),
                action('hide', Icons.visibility_off_outlined, '隐藏', () async {
                  final metas = MuseNodeMetas.parse(ref.read(MusePrefs.nodeMeta));
                  await ref.read(MusePrefs.nodeMeta.notifier).update(metas.setHidden(sel.where((t) => t != group.selected), true).toRaw());
                  await done(sel.contains(group.selected) ? '已隐藏（正在使用的节点除外）' : '已隐藏 ${sel.length} 个');
                }),
                action('copy', Icons.copy_outlined, '复制', () async {
                  final names = [for (final e in group.items) if (sel.contains(e.tag)) museNodeName(e)];
                  await Clipboard.setData(ClipboardData(text: names.join('\n')));
                  await done('已复制 ${names.length} 个名称');
                }),
              ],
            ),
          ),
        ),
      ),
    ],
  );
}
