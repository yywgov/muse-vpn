// 穿云 1.39.0 主题「飞行仪表台」的首页（按 1.39 效果图）：舞台（眉标 + 当前节点大标题 + 0–300 ms 半圆刻度盘，
// 圆心是连接钮 + 状态胶囊 + 本次时长大字）上升起一张阅读面：当前节点（本次流量 + 延迟胶囊）、换乘（同组延迟最低，
// 点一行就换过去）、读数（原首页磁贴，编辑照旧走右上角铅笔）。1.44.0：当前节点下加「航线」地球（globe_card.dart）。
// 不删功能：模式切换（点眉标）、订阅弹层（点订阅名）、节点页（点节点）、编辑首页、下拉刷新、健康提示都在。
// 没有常驻动画：时长每秒直接换字（只在页面可见且在前台时走），亮点是静态的三层渐淡圆。
// Part of 穿云 (GPLv3).

part of 'muse_home_page.dart';

class MuseFlightHome extends ConsumerWidget {
  const MuseFlightHome({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final f = MuseFlight.of(context) ?? MuseFlight.light;
    final top = MediaQuery.paddingOf(context).top;
    return DecoratedBox(
      key: const ValueKey('flight_home'),
      decoration: BoxDecoration(gradient: f.stage),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: MuseFlightSize.maxWidth),
          child: RefreshIndicator(
            key: const ValueKey('home_pull_refresh'),
            onRefresh: () => museNodePull(ref),
            color: f.ink,
            notificationPredicate: (n) => n.depth == 0,
            child: CustomScrollView(
              key: const ValueKey('home_dashboard'),
              physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(MuseSpace.s16, top + MuseSpace.s4, MuseSpace.s16, MuseSpace.s16),
                    child: const Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [MuseHealthBanner(), _FlightHeader(), SizedBox(height: MuseSpace.s12), _FlightDial(), SizedBox(height: MuseSpace.s12), _FlightFooter()],
                    ),
                  ),
                ),
                // 阅读面至少铺到屏幕底（内容少时也不露出舞台底）；不用 SliverFillRemaining（它要量子树的固有高度）
                SliverLayoutBuilder(
                  builder: (context, c) => SliverToBoxAdapter(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: (c.viewportMainAxisExtent - c.precedingScrollExtent).clamp(0.0, double.infinity)),
                      child: MuseFlightSheet(
                        child: Padding(
                          padding: EdgeInsets.only(bottom: museScrollEndGap(context, MuseSpace.s32)),
                          child: const _FlightSheetBody(),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 眉标「穿云 · 规则模式 · 出口 东京」（点一下换模式）+ 当前节点大标题（点开节点页）+ 编辑首页。
class _FlightHeader extends ConsumerWidget {
  const _FlightHeader();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final f = MuseFlight.of(context) ?? MuseFlight.light;
    final group = ref.watch(museNodeGroupProvider).valueOrNull;
    final shown = ref.watch(museShownPickProvider);
    final item = group?.items.where((e) => e.tag == group.selected).firstOrNull;
    final label = museCurrentNodeLabel(item, shown);
    final mode = ref.watch(ConfigOptions.museRouteMode);
    final byWifi = museRouteModeByWifi(applied: ref.watch(MusePrefs.wifiModeApplied), current: mode);
    final nodeName = museRouteNodeName(group);
    final measured = ref.watch(museExitProvider.select((r) => museExitRegionFor(r, group?.selected)));
    final city = museBoardCity(museResolveExitPlace(nodeName: nodeName, measuredRegion: measured), nodeName);
    final eyebrow = ['穿云', '${mode.title}模式${byWifi ? '（由 Wi‑Fi 设定）' : ''}', '出口 $city'].join(' · ');
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                button: true,
                label: museZh('切换模式，当前${mode.title}模式'),
                excludeSemantics: true,
                child: InkWell(
                  key: const ValueKey('flight_mode_toggle'),
                  borderRadius: MuseRadius.smallAll,
                  onTap: () => ref.read(ConfigOptions.museRouteMode.notifier).update(mode == MuseRouteMode.rule ? MuseRouteMode.global : MuseRouteMode.rule),
                  child: Text(eyebrow, key: const ValueKey('flight_eyebrow'), maxLines: 2, overflow: TextOverflow.ellipsis, style: MuseFlightType.eyebrow(f)),
                ),
              ),
              const SizedBox(height: MuseSpace.s4),
              Semantics(
                button: true,
                label: museZh('当前节点 ${label.text}，打开节点页'),
                excludeSemantics: true,
                child: InkWell(
                  key: const ValueKey('flight_node_title'),
                  borderRadius: MuseRadius.smallAll,
                  onTap: () => context.goNamed('nodes'),
                  child: Text(label.text, maxLines: 2, overflow: TextOverflow.ellipsis, style: MuseFlightType.title(f)),
                ),
              ),
            ],
          ),
        ),
        MuseFlightCircleButton(key: const ValueKey('flight_edit_button'), icon: Icons.edit_outlined, tooltip: '编辑首页', onPressed: () => showMuseTileEditor(context)),
      ],
    );
  }
}

/// 半圆刻度盘：0–300 ms，每 10 ms 一格，白（墨）弧指到当前延迟，弧端一个在线亮点；圆心是连接钮。
class _FlightDial extends ConsumerWidget {
  const _FlightDial();

  /// 效果图的比例（358 宽：圆心 170、外圈 150、值弧 134、两圈细线 120 / 92、连接钮中心在圆心上 53）
  static const _w = MuseFlightSize.dialMaxWidth;
  static const _cy = 170 / _w;
  static const _r = 150 / _w;
  static const _btnUp = 53 / _w;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final f = MuseFlight.of(context) ?? MuseFlight.light;
    final status = ref.watch(museConnectionProvider).valueOrNull;
    final since = ref.watch(museConnectedSinceProvider).valueOrNull;
    final group = ref.watch(museNodeGroupProvider).valueOrNull;
    final item = group?.items.where((e) => e.tag == group.selected).firstOrNull;
    final connected = status is Connected;
    final delay = connected && item != null ? museFreshDelay(item, since) : 0;
    final valid = delay > 0 && ConnectionConst.isValidDelay(delay);
    final preparing = ref.watch(museConnectPreparingProvider) && !(status?.isConnected ?? false) && !(status?.isSwitching ?? false);
    final link = museLinkStateOf(status, preparing: preparing);
    final action = museConnectActionFor(link);
    final label = switch (link) {
      MuseLinkState.connected => '断开',
      MuseLinkState.connecting => '取消',
      MuseLinkState.disconnecting => '断开中',
      _ => '连接',
    };
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: MuseBoard.maxScale);
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth < _w ? box.maxWidth : _w;
        final k = w / _w;
        final h = w * _cy + MuseSpace.s8;
        final btn = MuseFlightSize.powerOuter * k.clamp(0.8, 1.0);
        final center = Offset(box.maxWidth / 2, w * _cy - w * _btnUp);
        return SizedBox(
          height: h,
          child: Stack(
            children: [
              Positioned.fill(
                child: CustomPaint(
                  key: const ValueKey('flight_dial'),
                  painter: MuseFlightDialPainter(
                    f: f,
                    center: Offset(box.maxWidth / 2, w * _cy),
                    radius: w * _r,
                    delay: valid ? delay : null,
                    state: valid ? MuseColors.delay(context, delay) : null,
                    scaler: scaler,
                  ),
                ),
              ),
              Positioned(
                left: center.dx - btn / 2,
                top: center.dy - btn / 2,
                width: btn,
                height: btn,
                child: Semantics(
                  button: true,
                  label: museZh(label),
                  excludeSemantics: true,
                  child: Material(
                    type: MaterialType.transparency,
                    shape: CircleBorder(side: BorderSide(color: f.ink)),
                    child: InkWell(
                      key: const ValueKey('flight_connect_switch'),
                      customBorder: const CircleBorder(),
                      onTap: action == MuseConnectAction.ignore ? null : () => _museToggleConnect(ref, action),
                      child: Padding(
                        padding: EdgeInsets.all((MuseFlightSize.powerOuter - MuseFlightSize.powerInner) / 2 * k.clamp(0.8, 1.0)),
                        child: DecoratedBox(
                          decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: f.hair, width: MuseSize.hairline)),
                          child: Padding(
                            padding: const EdgeInsets.all(MuseSpace.s12),
                            child: FittedBox(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.power_settings_new_outlined, size: MuseFlightSize.powerGlyph, color: f.ink),
                                  const SizedBox(height: MuseSpace.s4),
                                  Text(label, key: const ValueKey('flight_connect_label'), maxLines: 1, style: MuseFlightType.rowValue(f).copyWith(fontSize: MuseFlightSize.pillText)),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 刻度盘画法（只在延迟 / 主题变化时重画）。
class MuseFlightDialPainter extends CustomPainter {
  MuseFlightDialPainter({required this.f, required this.center, required this.radius, required this.delay, required this.state, required this.scaler});

  final MuseFlight f;
  final Offset center;
  final double radius;

  /// 当前延迟（ms）；null = 未连接或没有有效延迟（不画值弧、不画亮点）
  final int? delay;
  final Color? state;
  final TextScaler scaler;

  /// 某个延迟在半圆上的角度（0 ms 在左端，300 ms 在右端）
  static double angleOf(int ms) => math.pi * (1 + (ms.clamp(0, MuseFlightSize.dialMaxMs) / MuseFlightSize.dialMaxMs));

  @override
  void paint(Canvas canvas, Size size) {
    final k = radius / 150;
    final thin = Paint()
      ..color = f.hair
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.6;
    // 两圈细线 + 底线
    for (final r in [radius - 30 * k, radius - 58 * k]) {
      canvas.drawArc(Rect.fromCircle(center: center, radius: r), math.pi, math.pi, false, thin);
    }
    canvas.drawLine(Offset(center.dx - radius - MuseFlightSize.dialLabelGap, center.dy), Offset(center.dx + radius + MuseFlightSize.dialLabelGap, center.dy), thin);
    // 刻度（每 10 ms），每 100 ms 一个长刻度和数字
    const steps = MuseFlightSize.dialMaxMs ~/ MuseFlightSize.dialStepMs;
    for (var i = 0; i <= steps; i++) {
      final major = i % 10 == 0;
      final a = angleOf(i * MuseFlightSize.dialStepMs);
      final dir = Offset(math.cos(a), math.sin(a));
      final len = (major ? MuseFlightSize.dialTickMajor : MuseFlightSize.dialTickMinor) * k;
      canvas.drawLine(
        center + dir * radius,
        center + dir * (radius - len),
        Paint()
          ..color = major ? f.ink : f.tertiary
          ..strokeWidth = major ? 1.2 : 0.8,
      );
      if (major) {
        _text(canvas, '${i * MuseFlightSize.dialStepMs}', center + dir * (radius + MuseFlightSize.dialLabelGap), MuseFlightSize.dialLabelSize, f.tertiary, MuseType.numberWeightMedium);
      }
    }
    final arcR = radius - 16 * k;
    final rect = Rect.fromCircle(center: center, radius: arcR);
    final d = delay;
    if (d == null) {
      _dotted(canvas, rect, math.pi, math.pi);
      return;
    }
    final end = angleOf(d);
    canvas.drawArc(
      rect,
      math.pi,
      end - math.pi,
      false,
      Paint()
        ..color = f.ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = MuseFlightSize.dialArc
        ..strokeCap = StrokeCap.round,
    );
    _dotted(canvas, rect, end, math.pi * 2 - end);
    final at = center + Offset(math.cos(end), math.sin(end)) * arcR;
    MuseFlightDotPainter.draw(canvas, at, state ?? MuseFlight.ok);
    // 值：照效果图放在亮点旁边、朝圆心一侧（左半边写在亮点右边，右半边写在左边），不压连接钮
    final right = end > math.pi * 1.5;
    _text(canvas, '$d ms', at + Offset(right ? -MuseFlightSize.dotGlow2 : MuseFlightSize.dotGlow2, MuseSpace.s12), MuseFlightSize.dialValueSize, f.ink, FontWeight.w600, align: right ? 1 : -1);
  }

  /// 剩下的一段：点状细弧
  void _dotted(Canvas canvas, Rect rect, double start, double sweep) {
    final p = Paint()
      ..color = f.tertiary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final r = rect.width / 2;
    final step = 6 / r;
    for (var a = start; a < start + sweep; a += step) {
      canvas.drawArc(rect, a, (2 / r).clamp(0, start + sweep - a), false, p);
    }
  }

  /// [align]：0 = 以 [at] 为中心，-1 = 从 [at] 往右写，1 = 写到 [at] 为止
  void _text(Canvas canvas, String s, Offset at, double size, Color color, FontWeight w, {int align = 0}) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: MuseFlightType.digits(size, w, color)),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout();
    tp.paint(canvas, at - Offset(tp.width * (align + 1) / 2, tp.height / 2));
    tp.dispose();
  }

  @override
  bool shouldRepaint(MuseFlightDialPainter old) =>
      old.f != f || old.center != center || old.radius != radius || old.delay != delay || old.state != state || old.scaler != scaler;
}

/// 刻度盘下面：左「已连接 · 本次时长」+ 状态胶囊，右边本次时长大字（每秒换字，不滚动）。
class _FlightFooter extends ConsumerWidget {
  const _FlightFooter();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final f = MuseFlight.of(context) ?? MuseFlight.light;
    final status = ref.watch(museConnectionProvider).valueOrNull;
    final connected = status is Connected;
    final since = ref.watch(museConnectedSinceProvider).valueOrNull;
    final reach = ref.watch(museReachProvider);
    final failed = ref.watch(museConnectionProvider).hasError && !connected;
    final (eyebrow, pill) = switch (status) {
      Connected() => (
        '已连接 · 本次时长',
        switch (reach) {
          MuseReach.ok => const MuseFlightPill(label: '可用', fill: MuseFlight.ok),
          MuseReach.failed => const MuseFlightPill(label: '不可用', fill: MuseFlight.alert),
          _ => const MuseFlightPill(label: '检测中'),
        },
      ),
      Connecting() => ('连接中', const MuseFlightPill(label: '连接中')),
      Disconnecting() => ('断开中', const MuseFlightPill(label: '断开中')),
      _ when failed => ('连接失败', const MuseFlightPill(label: '失败', fill: MuseFlight.alert)),
      _ => ('未连接', const MuseFlightPill(label: '未连接')),
    };
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(eyebrow, key: const ValueKey('flight_status'), maxLines: 1, style: MuseFlightType.eyebrow(f)),
            const SizedBox(height: MuseSpace.s4 + MuseSpace.s4 / 2),
            KeyedSubtree(key: const ValueKey('flight_state_pill'), child: pill),
          ],
        ),
        const SizedBox(width: MuseSpace.s12),
        Expanded(
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            // 1.40.0：放不下时缩小，但单位字最多缩到实际 14
            child: MuseFloorFit(
              smallest: MuseFlightSize.countdownUnit,
              alignment: AlignmentDirectional.centerEnd,
              child: connected && since != null ? MuseFlightUptime(since: since) : const MuseFlightDuration(duration: null),
            ),
          ),
        ),
      ],
    );
  }
}

/// 本次时长，每秒换一次字（只在页面可见、应用在前台时计时；不做翻滚动画）。
class MuseFlightUptime extends HookWidget {
  const MuseFlightUptime({super.key, required this.since});

  final DateTime since;

  @override
  Widget build(BuildContext context) {
    // 与经典首页共用同一个时长计时（hero_card.dart：只在页面可见、应用在前台时每秒一次）
    _useMuseUptimeTick(context, since);
    return RepaintBoundary(child: MuseFlightDuration(duration: DateTime.now().difference(since)));
  }
}

/// 「01h 24m 36s」：数字大、单位小（次要色）；null = 未连接（三级色的 00）。
class MuseFlightDuration extends StatelessWidget {
  const MuseFlightDuration({super.key, required this.duration});

  final Duration? duration;

  @override
  Widget build(BuildContext context) {
    final f = MuseFlight.of(context) ?? MuseFlight.light;
    final d = duration ?? Duration.zero;
    String two(int n) => n.toString().padLeft(2, '0');
    final ink = duration == null ? f.tertiary : f.ink;
    final big = MuseFlightType.digits(MuseFlightSize.countdown, MuseType.numberWeight, ink, tracking: MuseFlightSize.countdownTracking);
    final unit = MuseFlightType.digits(MuseFlightSize.countdownUnit, FontWeight.w600, f.secondary);
    final parts = [(two(d.inHours), 'h'), (two(d.inMinutes.remainder(60)), 'm'), (two(d.inSeconds.remainder(60)), 's')];
    final text = '${parts[0].$1}:${parts[1].$1}:${parts[2].$1}';
    return Semantics(
      label: museZh(duration == null ? '未连接' : '已连接 $text'),
      excludeSemantics: true,
      child: Text.rich(
        TextSpan(
          children: [
            for (final (i, (n, u)) in parts.indexed) ...[
              if (i > 0) TextSpan(text: ' ', style: unit),
              TextSpan(text: n, style: big),
              TextSpan(text: u, style: unit),
            ],
          ],
        ),
        key: const ValueKey('home_timer'),
        // 1.40.0：窄屏大字号缩到底仍放不下时折行（时 / 分 / 秒各自成段，不限行数），不再缩成小字、不省略
        textAlign: TextAlign.end,
      ),
    );
  }
}

/// 阅读面：当前节点、换乘、读数（磁贴）。
class _FlightSheetBody extends ConsumerWidget {
  const _FlightSheetBody();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final group = ref.watch(museNodeGroupProvider).valueOrNull;
    final since = ref.watch(museConnectedSinceProvider).valueOrNull;
    final shown = ref.watch(museShownPickProvider);
    final history = ref.watch(museNodeHistoryProvider);
    final ttfb = ref.watch(museTtfbProvider);
    final running = ref.watch(museRunningProvider);
    final item = group?.items.where((e) => e.tag == group.selected).firstOrNull;
    final label = museCurrentNodeLabel(item, shown);
    final subName = ref.watch(museActiveProfileNameProvider)?.trim() ?? '';
    final transfer = museTransferNodes(group, since, quality: (e) => museNodeQualityOf(e, delay: museFreshDelay(e, since), history: history, ttfb: ttfb));
    String code(OutboundInfo e) => museRegionCode(museNodeName(e)) ?? '—';
    final now = DateTime.now();
    String? stable(OutboundInfo e) {
      final s = history.stats(e.tag, now);
      return s == null || s.samples == 0 ? null : '近 7 天 ${(s.rate * 100).round()}%';
    }

    final cur = item;
    final curLabel = cur == null
        ? '还没有选节点'
        : [cur.isGroup ? '自动' : code(cur), if (!cur.isGroup) museNodeProtocolShort(cur).toUpperCase(), ?(cur.isGroup ? null : stable(cur))].join(' · ');
    final curView = cur == null
        ? const MuseDelayView(MuseDelayKind.none, 0)
        : museDelayView(delay: cur.urlTestDelay, testedAt: cur.hasUrlTestTime() ? cur.urlTestTime.toDateTime() : null, since: since);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MuseFlightHeading(
          title: '当前节点',
          meta: subName.isEmpty ? null : subName,
          metaKey: const ValueKey('flight_sub_meta'),
          onMetaTap: subName.isEmpty ? null : () => museShowSubsSheet(context),
          top: MuseSpace.s12,
        ),
        MuseFlightRow(
          key: const ValueKey('flight_current_node'),
          label: curLabel,
          name: label.text,
          semantics: '当前节点 ${label.text}，打开节点页',
          onTap: () => context.goNamed('nodes'),
          nameFlex: 3,
          trailing: [
            if (running) const Flexible(flex: 2, child: _FlightTraffic()),
            if (running) const SizedBox(width: MuseSpace.s8),
            museFlightDelayPill(curView),
          ],
        ),
        // 1.44.0：航线地球（本机 → 出口的大圆航线、距离、出口当地时间、晨昏线）
        const MuseFlightGlobe(),
        if (transfer.isNotEmpty && group != null) ...[
          const MuseFlightHeading(title: '换乘', meta: '同组延迟最低'),
          for (var i = 0; i < transfer.length; i++)
            MuseFlightRow(
              key: ValueKey('flight_transfer_$i'),
              label: '${code(transfer[i])} · 点按切换到这个节点',
              name: museStripFlags(shown(museNodeName(transfer[i]))),
              semantics: '换到 ${museStripFlags(shown(museNodeName(transfer[i])))}，延迟 ${museFreshDelay(transfer[i], since)} 毫秒',
              onTap: () => musePickNode(ref, group.tag, transfer[i].tag),
              trailing: [museFlightDelayPill(MuseDelayView(MuseDelayKind.live, museFreshDelay(transfer[i], since)))],
            ),
        ],
        MuseFlightHeading(title: '读数', meta: '长按卡片调整', top: MuseSpace.s24),
        const SizedBox(height: MuseSpace.s8),
        const MuseTileGrid(),
      ],
    );
  }
}

/// 当前节点行里的本次流量「↑ 12.4 MB  ↓ 386 MB」（随统计刷新，只重建这一段）。
class _FlightTraffic extends ConsumerWidget {
  const _FlightTraffic();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final f = MuseFlight.of(context) ?? MuseFlight.light;
    final s = ref.watch(museStatsProvider);
    // 1.40.0：放不下时最多缩到实际 14，再放不下就上下两行（↑ 一行、↓ 一行），不再缩成小字
    return MuseFloorFit(
      smallest: MuseFlightSize.rowValue,
      alignment: AlignmentDirectional.centerEnd,
      child: Text(
        museUpDown(s.uplinkTotal.toInt(), s.downlinkTotal.toInt()),
        key: const ValueKey('flight_traffic'),
        // 不限行数：系统字号 2.0 时 ↑ / ↓ 各自再折行也不省略
        textAlign: TextAlign.end,
        style: MuseFlightType.digits(MuseFlightSize.rowValue, FontWeight.w600, f.ink),
      ),
    );
  }
}
