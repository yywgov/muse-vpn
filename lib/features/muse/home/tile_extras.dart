// 穿云 1.35.2 #8 - 首页剩余流量 / 到期 / 出口 / 去广告小块、编辑与空状态（自 muse_home_page.dart 拆出，行为不变）。
// Part of 穿云 (GPLv3).

part of 'muse_home_page.dart';

class _RemainingTile extends ConsumerWidget {
  const _RemainingTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mt = MuseTheme.of(context);
    final info = ref.watch(museSubInfoProvider);
    if (info == null) return const SizedBox.shrink();
    final remaining = info.remainingBW < 0 ? 0 : info.remainingBW;
    final share = info.total <= 0 ? 0.0 : (remaining / info.total).clamp(0.0, 1.0);
    final low = share < 0.1;
    return _Tile(
      title: '剩余流量',
      // 与「共 …」同单位、同小数位（「87 GB」配「共 120 GB」）
      value: remaining <= 0 ? '已用完' : museBytesOf(remaining, info.total).split(' / ').first,
      valueColor: remaining <= 0 ? MusePalette.red : null,
      bottom: LayoutBuilder(
        builder: (context, c) => Row(
          children: [
            Expanded(
              child: ClipRSuperellipse(
                borderRadius: MuseRadius.fullAll,
                // 1.31.0（ola 数值平滑）：首次出现从 0 涨到剩余比例，之后每次变化都从当前值平滑补间过去
                child: TweenAnimationBuilder<double>(
                  key: const ValueKey('tile_remaining_bar'),
                  tween: Tween(begin: 0, end: share),
                  duration: museDuration(context, MuseMotion.tick),
                  curve: MuseMotion.curve,
                  builder: (_, v, _) => LinearProgressIndicator(
                    value: v,
                    minHeight: MuseSize.progressBar,
                    backgroundColor: mt.inner,
                    color: low ? MusePalette.orange : museBrandOf(context),
                  ),
                ),
              ),
            ),
            const SizedBox(width: MuseSpace.s8),
            // 1.4.1: ellipsizes instead of overflowing in a narrow tile / at large text
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: c.maxWidth * _trailingShare),
              child: Text(
                '共 ${museBytesOf(remaining, info.total).split(' / ').last}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: museTileCaption(context),
              ),
            ),
          ],
        ),
      ),
      onTap: () => museOpenSubscriptions(context, ref),
    );
  }
}

class _ExpiryTile extends ConsumerWidget {
  const _ExpiryTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(museSubInfoProvider);
    if (info == null) return const SizedBox.shrink();
    final days = museDaysLeft(info.expire);
    final expired = info.isExpired || days < 0;
    final e = info.expire;
    return _Tile(
      title: '到期',
      // 天数与订阅弹层「N 天后到期」同一算法（不满一天算一天）
      value: expired ? '已到期' : '${museDaysShown(info.expire)} 天',
      valueColor: expired ? MusePalette.red : (days < 7 ? MusePalette.orange : null),
      bottom: Align(
        alignment: Alignment.bottomLeft,
        child: Text('${e.year}-${_two(e.month)}-${_two(e.day)}', style: museTileCaption(context)),
      ),
      onTap: () => museOpenSubscriptions(context, ref),
    );
  }

  static String _two(int n) => n.toString().padLeft(2, '0');
}

class _ExitTile extends ConsumerWidget {
  const _ExitTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mt = MuseTheme.of(context);
    final running = ref.watch(museRunningProvider);
    final result = ref.watch(museExitProvider);
    final reach = ref.watch(museReachProvider);
    final info = result?.info;
    final lowPower = ref.watch(museLowPowerProvider).valueOrNull ?? false;
    final String value;
    Widget bottom;
    // 1.35.2：失败 / 未更新 / 省电时点按就重新检测（其他时候点开出口详情）
    var tapRetries = false;
    if (!running || (result?.offline ?? false)) {
      // 1.35.2：内核端口不通不直连去查，照实说未连接
      value = '—';
      bottom = Text('未连接', key: const ValueKey('exit_offline'), style: museTileCaption(context));
    } else if (info != null) {
      value = museMaskIp(info.ip);
      final flag = museCountryFlag(info.country);
      bottom = Row(
        children: [
          Expanded(
            child: Text(
              (result?.stale ?? false) && !(result?.refreshing ?? false)
                  ? '未更新·点按重试'
                  : reach == MuseReach.failed
                  ? '无法访问外网'
                  : '${flag ?? ''} ${museCountryLabel(info.country)}'.trim(),
              key: (result?.stale ?? false) ? const ValueKey('exit_stale') : null,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: museTileCaption(context).copyWith(color: reach == MuseReach.failed ? MusePalette.orange : null),
            ),
          ),
          // 1.5.3: re-checking in the background; the last result stays
          if (result?.refreshing ?? false) ...[
            SizedBox(
              key: const ValueKey('exit_refreshing'),
              width: MuseSpace.s12,
              height: MuseSpace.s12,
              child: CircularProgressIndicator(strokeWidth: MuseSize.spinnerStroke, color: mt.text2),
            ),
            const SizedBox(width: MuseSpace.s8),
          ],
          InkResponse(
            key: const ValueKey('exit_copy'),
            radius: 16,
            onTap: () async {
              await Clipboard.setData(ClipboardData(text: info.ip));
              try {
                ref.read(inAppNotificationControllerProvider).showSuccessToast('已复制 IP');
              } catch (_) {}
            },
            child: Icon(Icons.copy_outlined, size: MuseIconSize.tiny, color: mt.text3),
          ),
        ],
      );
    } else if (result?.infoFailed ?? false) {
      value = '—';
      tapRetries = true;
      bottom = Text('暂时没查到，点按重试', style: museTileCaption(context).copyWith(color: mt.text2));
    } else if (result == null && lowPower) {
      // 1.35.2：低电量 / 省电模式不自动检测
      value = '—';
      tapRetries = true;
      bottom = Text('省电中·点按检测', key: const ValueKey('exit_power_save'), style: museTileCaption(context).copyWith(color: mt.text2));
    } else {
      value = '检测中';
      bottom = Text(reach == MuseReach.failed ? '无法访问外网' : '…', style: museTileCaption(context));
    }
    return _Tile(
      title: '出口 IP',
      value: value,
      bottom: Align(alignment: Alignment.bottomLeft, child: bottom),
      // 1.12.0: 点开看出口详情（运营商 / ASN / IP 类型），诊断在详情里
      onTap: running && (tapRetries || ((result?.stale ?? false) && !(result?.refreshing ?? false)))
          ? () => unawaited(ref.read(museExitProvider.notifier).check().catchError((_) {}))
          : () => showMuseExitDetailSheet(context),
    );
  }
}

class _AdBlockTile extends ConsumerWidget {
  const _AdBlockTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final level = MuseAdBlockLevel.fromKey(ref.watch(Preferences.museAdBlockLevel));
    return _Tile(
      title: '去广告',
      value: level.title,
      bottomHeight: MuseSize.segmented,
      bottom: MuseSegmented<MuseAdBlockLevel>(
        key: const ValueKey('adblock_segmented'),
        values: MuseAdBlockLevel.values,
        selected: level,
        label: (l) => l.title,
        onChanged: (l) => ref.read(Preferences.museAdBlockLevel.notifier).update(l.key),
      ),
    );
  }
}

/// 网速 / 本次流量 details: this session's numbers (the traffic chart comes later).
Future<void> _showSessionSheet(BuildContext context) =>
    showMuseBottomSheet<void>(context: context, showDragHandle: true, backgroundColor: MuseTheme.of(context).card, builder: (_) => const _SessionSheet());

class _SessionSheet extends ConsumerWidget {
  const _SessionSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mt = MuseTheme.of(context);
    final s = ref.watch(museStatsProvider);
    final since = ref.watch(museConnectedSinceProvider).valueOrNull;
    final rows = <(String, String)>[
      ('下载速度', museSpeedText(s.downlink.toInt())),
      ('上传速度', museSpeedText(s.uplink.toInt())),
      ('本次下载', museBytes(s.downlinkTotal.toInt())),
      ('本次上传', museBytes(s.uplinkTotal.toInt())),
      if (since != null) ('已连接', museFormatDuration(DateTime.now().difference(since))),
    ];
    return SafeArea(
      child: Padding(
        key: const ValueKey('session_sheet'),
        padding: const EdgeInsets.fromLTRB(MuseSpace.s24, 0, MuseSpace.s24, MuseSpace.s24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('本次连接', style: MuseType.title(context)),
            const SizedBox(height: MuseSpace.s12),
            for (final (k, v) in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: MuseSpace.s8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(k, style: MuseType.body(context).copyWith(color: mt.text2)),
                    ),
                    Text(v, style: MuseType.body(context).copyWith(fontFeatures: MuseType.tabular)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 编辑首页 (top bar / end of the tiles) or long-press a tile: drag to reorder, switch to show / hide.
Future<void> showMuseTileEditor(BuildContext context) => showMuseBottomSheet<void>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  backgroundColor: MuseTheme.of(context).card,
  builder: (_) => const _TileEditor(),
);

class _TileEditor extends ConsumerWidget {
  const _TileEditor();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mt = MuseTheme.of(context);
    final order = museParseTileOrder(ref.watch(Preferences.museHomeTileOrder));
    final hidden = museParseHiddenTiles(ref.watch(Preferences.museHomeTilesHidden));
    final windows = PlatformUtils.isWindows;
    final shown = [
      for (final t in order)
        if (museTileOnPlatform(t, windows: windows)) t,
    ];
    return SafeArea(
      child: Column(
        key: const ValueKey('tile_editor'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(MuseSpace.s24, 0, MuseSpace.s24, MuseSpace.s8),
            child: Text('首页卡片', style: MuseType.title(context)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(MuseSpace.s24, 0, MuseSpace.s24, MuseSpace.s8),
            child: Text(
              '打开开关显示卡片，关闭隐藏；按住左侧把手拖动排序',
              key: const ValueKey('tile_editor_hint'),
              style: MuseType.caption(context).copyWith(color: mt.text2),
            ),
          ),
          Flexible(
            child: ReorderableListView(
              shrinkWrap: true,
              // 1.23.0 N6：长按拖起振一下（中），放下咔哒一下
              onReorderStart: (_) => museHaptic(MuseHaptic.lift),
              onReorderEnd: (_) => museHaptic(MuseHaptic.drop),
              buildDefaultDragHandles: false,
              onReorder: (from, to) {
                final next = museReorderShownTiles(order, shown, from, to);
                ref.read(Preferences.museHomeTileOrder.notifier).update(museTileOrderToRaw(next));
              },
              children: [
                for (final (i, t) in shown.indexed)
                  ListTile(
                    key: ValueKey('tile_edit_${t.key}'),
                    contentPadding: const EdgeInsets.symmetric(horizontal: MuseSpace.s16),
                    leading: ReorderableDragStartListener(
                      index: i,
                      child: Icon(Icons.drag_indicator_outlined, size: MuseIconSize.small, color: mt.text3),
                    ),
                    title: Text(t.title, style: MuseType.body(context)),
                    trailing: Switch.adaptive(
                      value: !hidden.contains(t),
                      activeTrackColor: museBrandOf(context),
                      onChanged: (_) async {
                        final next = museToggleHiddenTile(hidden, t);
                        await ref.read(Preferences.museHomeTilesHidden.notifier).update(museHiddenTilesToRaw(next));
                        // 出口检测 runs only while its tile is shown
                        if (t == MuseHomeTile.exit) {
                          await ref.read(Preferences.museExitCheck.notifier).update(!next.contains(t));
                        }
                      },
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: MuseSpace.s8),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- empty state

/// 1.9.0 #18: the first-run choices (key, icon, label, action); 扫码 only where there is a camera
/// scanner (phones).
List<(String, IconData, String, MuseAddAction)> museFirstRunActions({required bool qr}) => [
  ('first_run_paste', Icons.content_paste_outlined, '粘贴链接', MuseAddAction.paste),
  if (qr) ('first_run_qr', Icons.qr_code_scanner_outlined, '扫码', MuseAddAction.qr),
  ('first_run_file', Icons.insert_drive_file_outlined, '从文件导入', MuseAddAction.file),
];

bool museFirstRunQr() => !PlatformUtils.isDesktop;

class _EmptyState extends ConsumerWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mt = MuseTheme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.symmetric(horizontal: MuseSpace.page(context), vertical: MuseSpace.s32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Container(
            key: const ValueKey('home_empty_guide'),
            padding: const EdgeInsets.all(MuseSpace.s24),
            // 1.35.0：空态引导是一张凸起卡（MuseRelief.raised）
            decoration: mt.cardDecoration().copyWith(boxShadow: MuseRelief.raised(mt.dark)),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: MuseSize.emptyArt,
                  height: MuseSize.emptyArt,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: museBrandOf(context).withValues(alpha: 0.1), shape: BoxShape.circle),
                  child: Assets.images.glyph.svg(
                    width: MuseSize.emptyIcon,
                    height: MuseSize.emptyIcon,
                    colorFilter: ColorFilter.mode(museBrandOf(context), BlendMode.srcIn),
                  ),
                ),
                const SizedBox(height: MuseSpace.s16),
                Text('还没有订阅', style: MuseType.title(context)),
                const SizedBox(height: MuseSpace.s8),
                // 1.9.0 #18: first run — three ways to add, the same import the add sheet uses
                Text('选一种方式导入订阅', style: MuseType.caption(context).copyWith(color: mt.text2)),
                const SizedBox(height: MuseSpace.s24),
                for (final (key, icon, label, action) in museFirstRunActions(qr: museFirstRunQr()))
                  Padding(
                    padding: const EdgeInsets.only(bottom: MuseSpace.s8),
                    child: SizedBox(
                      width: double.infinity,
                      height: MuseSize.button,
                      child: action == MuseAddAction.paste
                          ? FilledButton.icon(
                              key: ValueKey(key),
                              style: FilledButton.styleFrom(backgroundColor: museBrandOf(context), shape: MuseShape.full),
                              onPressed: () => museEmptyStateAdd(ref, action),
                              icon: Icon(icon),
                              label: Text(label),
                            )
                          : OutlinedButton.icon(
                              key: ValueKey(key),
                              style: OutlinedButton.styleFrom(shape: MuseShape.full),
                              onPressed: () => museEmptyStateAdd(ref, action),
                              icon: Icon(icon),
                              label: Text(label),
                            ),
                    ),
                  ),
                TextButton(
                  key: const ValueKey('empty_add_button'),
                  onPressed: () => ref.read(bottomSheetsNotifierProvider.notifier).showAddProfile(),
                  child: Text('更多方式（手动输入等）', style: TextStyle(color: museBrandOf(context))),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// [child] blurred when [masked] (隐私模式).
Widget museMaybeMask(bool masked, Widget child) => masked
    ? ImageFiltered(
        key: const ValueKey('privacy_mask'),
        imageFilter: ImageFilter.blur(sigmaX: MuseSize.privacyBlur, sigmaY: MuseSize.privacyBlur),
        child: child,
      )
    : child;

/// 1.30.0 错峰入场：首次出现时淡入并上移 8，每格晚 40 ms（最多前 8 格，总长 ≤ 400 ms），只播一次；
/// 系统「移除动画」或省电时直接到位。
class MuseStagger extends StatefulWidget {
  const MuseStagger({super.key, required this.index, required this.child});

  final int index;
  final Widget child;

  static const step = Duration(milliseconds: 40);
  /// 1.31.0：240 → 360ms、上移 8 → 16 dp（明显档，用户 2026-12-14 要求）
  static const base = Duration(milliseconds: 360);
  static const rise = 16.0;
  static const maxIndex = 8;

  @override
  State<MuseStagger> createState() => _MuseStaggerState();
}

class _MuseStaggerState extends State<MuseStagger> with SingleTickerProviderStateMixin {
  AnimationController? _c;
  Animation<double>? _a;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_c != null) return;
    if (museReduceMotion(context)) return;
    final n = widget.index.clamp(0, MuseStagger.maxIndex);
    final total = MuseStagger.base + MuseStagger.step * n;
    final c = AnimationController(vsync: this, duration: total)..forward();
    _c = c;
    _a = CurvedAnimation(
      parent: c,
      curve: Interval(MuseStagger.step.inMilliseconds * n / total.inMilliseconds, 1, curve: MuseMotion.curve),
    );
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final a = _a;
    if (a == null) return widget.child;
    return AnimatedBuilder(
      animation: a,
      child: widget.child,
      builder: (context, child) => Opacity(
        opacity: a.value,
        child: Transform.translate(offset: Offset(0, MuseStagger.rise * (1 - a.value)), child: child),
      ),
    );
  }
}

/// 1.35.2 第二批 #5：首页空状态（还没有订阅）导入后，和新用户引导一样弹「订阅已添加 · 测速并选最快」。
Future<void> museEmptyStateAdd(WidgetRef ref, MuseAddAction action) async {
  ref.read(museGuideAwaitConnectProvider.notifier).state = true;
  await ref.read(bottomSheetsNotifierProvider.notifier).showAddProfile(action: action);
}
