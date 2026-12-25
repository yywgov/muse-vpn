// 穿云 1.35.2 #8 - 首页连接卡（状态、时长、模式、开关按钮）（自 muse_home_page.dart 拆出，行为不变）。
// Part of 穿云 (GPLv3).

part of 'muse_home_page.dart';

class MuseHeroCard extends HookConsumerWidget {
  const MuseHeroCard({super.key, this.dock = false});

  /// 1.24.0：手机首页的连接钮和当前节点搬到底部连接条（[MuseConnectDock]），卡里只留状态与更大的航图
  final bool dock;

  /// 1.6.0 C11: how many times the card was built (the perf test reads it).
  @visibleForTesting
  static int debugBuilds = 0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    debugBuilds++;
    final mt = MuseTheme.of(context);
    final connection = ref.watch(museConnectionProvider);
    // first time connected: one-time 「允许后台运行」 hint (1.10.0: the only background prompt left)
    ref.listen(museConnectionProvider, (prev, next) {
      if (prev?.valueOrNull is! Connected && next.valueOrNull is Connected) museMaybeShowKeepAliveGuide(context, ref);
    });
    // 1.4.1 Android: killed by the system in the background since the last start → recorded only
    // (1.10.0: no dialog)
    useEffect(() {
      if (!PlatformUtils.isAndroid) return null;
      unawaited(museCheckBackgroundKill(ref));
      return null;
    }, const []);
    final since = ref.watch(museConnectedSinceProvider).valueOrNull;
    final recovering = ref.watch(museWatchdogRecoveringProvider);
    final failoverFrom = ref.watch(museFailoverFromProvider);
    final mode = ref.watch(ConfigOptions.museRouteMode);

    // 1.6.0 C11: the timer ticks in its own small widget (the card no longer rebuilds every second)

    final status = connection.valueOrNull;
    final connected = status is Connected;
    // 1.5.0: 准备配置 (the core not asked yet) already counts as connecting
    final preparing = ref.watch(museConnectPreparingProvider) && !(status?.isConnected ?? false) && !(status?.isSwitching ?? false);
    final link = museLinkStateOf(status, preparing: preparing);
    final busy = link == MuseLinkState.connecting || link == MuseLinkState.disconnecting;
    final recoveringNow = PlatformUtils.isWindows && recovering && status is Connecting;
    final failed = connection.hasError && !connected && !busy;
    final state = connected ? _HeroState.connected : (busy ? _HeroState.connecting : _HeroState.idle);
    final reach = ref.watch(museReachProvider);
    final stage = museConnectStageFor(link, preparing: preparing, reachChecking: reach == MuseReach.checking || reach == MuseReach.unknown);
    final label = switch (link) {
      MuseLinkState.connected => '已连接',
      MuseLinkState.connecting when recoveringNow => '正在恢复',
      MuseLinkState.connecting => '连接中',
      MuseLinkState.disconnecting => '断开中',
      _ when failed => '连接失败',
      _ => '未连接',
    };
    // 1.5.0: the button as a state machine — 连接中 cancels, 断开中 ignores taps
    final action = museConnectActionFor(link);

    Future<void> toggle() => _museToggleConnect(ref, action);

    // 1.20.0 方向 A: the card stays neutral in every state — colour lives on the map only (the
    // node's country), the ▶ glyph and the status lights
    final fg = mt.text1;
    final fg2 = mt.text2;
    final switchEnabled = action != MuseConnectAction.ignore;
    final desk = museDeskWide(context);
    // 1.20.1 首页风格（1.25.0：细线 / 航图）：同一张卡、同样的内容，按 [MuseHomeLook] 换表面、圆角、字阶与连接钮
    final look = ref.watch(museHomeLookProvider);
    final kind = look.kind;
    final pad = desk ? look.padDesk : look.pad;
    final linked = museLinkedColor(Theme.of(context).colorScheme, mt.card);
    // 1.34.0 出发板：卡片是伪玻璃，板面色（翻牌片中缝、航图描边、渐隐）取玻璃上下沿的中间
    final scheme = Theme.of(context).colorScheme;
    final board = museBoardSurface(scheme, mt.card);
    final flaps = MuseFlapColors.of(scheme, board);

    Widget labelText(TextStyle style) => AnimatedSwitcher(
      duration: museMotion(context),
      switchInCurve: museCurve(context),
      child: MuseSweep(
        key: ValueKey(label),
        active: link == MuseLinkState.connecting,
        // 1.31.0：「已连接」出现时逐字淡入上浮（一次性，≤ 320ms）；其余状态字照旧
        child: link == MuseLinkState.connected
            ? MuseTextReveal(label, textKey: ValueKey(label), style: style)
            : Text(
                label,
                key: ValueKey(label),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style.copyWith(color: failed ? MusePalette.red : style.color),
              ),
      ),
    );
    final statusIcons = <Widget>[
      if (connected && recovering)
        Padding(
          padding: const EdgeInsets.only(left: MuseSpace.s8),
          child: Icon(Icons.autorenew_outlined, key: const ValueKey('watchdog_icon'), size: MuseIconSize.small, color: fg2),
        ),
      if (connected && failoverFrom != null)
        Padding(
          padding: const EdgeInsets.only(left: MuseSpace.s8),
          child: Icon(Icons.swap_horiz_outlined, key: const ValueKey('failover_icon'), size: MuseIconSize.small, color: fg2),
        ),
    ];
    // 细线 / 数字：状态前一个小圆点（已连接 = 已连接色，其余 = 弱色；失败 = 红）
    final statusDot = look.statusDot <= 0
        ? null
        : Container(
            key: const ValueKey('home_status_dot'),
            width: look.statusDot,
            height: look.statusDot,
            decoration: BoxDecoration(color: failed ? MusePalette.red : (connected ? linked : mt.text3), shape: BoxShape.circle),
          );
    final deck = kind == MuseHomeLookKind.deck;
    final statusStyle = deck
        ? MuseTextLevel.pageTitle.style(context, color: fg, weight: look.statusWeight)
        : TextStyle(fontSize: look.status, height: MuseHomeA.statusLine, fontWeight: look.statusWeight, color: fg);
    final statusRow = Row(
      mainAxisSize: deck ? MainAxisSize.max : MainAxisSize.min,
      children: [
        if (statusDot != null) ...[statusDot, const SizedBox(width: MuseSpace.s8)],
        Flexible(child: labelText(statusStyle)),
        ...statusIcons,
      ],
    );
    final second = MuseTextLevel.secondary.style(context, color: fg2);
    final numberFace = TextStyle(fontFamily: MuseFont.family, fontFamilyFallback: MuseFont.fallback);
    final stageText = stage != null && !connected
        ? AnimatedSwitcher(
            duration: museMotion(context),
            child: Text('${stage.title}…', key: ValueKey('home_stage_${stage.name}'), maxLines: 1, overflow: TextOverflow.ellipsis, style: second),
          )
        : null;
    final uptimeStyle = second
        .merge(numberFace)
        .copyWith(
          fontSize: look.uptime,
          height: second.height,
          fontWeight: look.uptimeWeight,
          letterSpacing: look.uptimeTrack,
          color: deck ? fg : fg2,
        );
    // 1.34.0：时长是一排翻牌字（每秒只换字、不翻动）
    final uptime = since == null ? null : MuseUptimeText(since: since, style: uptimeStyle, flaps: flaps);
    final modePill = stage == null || connected ? _ModePill(mode: mode, look: look) : null;
    final Widget startButton = dock
        ? const SizedBox.shrink()
        : MuseStartButton(
            key: const ValueKey('home_connect_switch'),
            on: connected || busy,
            look: look,
            semanticLabel: switch (action) {
              MuseConnectAction.cancel => '取消连接',
              MuseConnectAction.disconnect => '断开',
              _ => '连接',
            },
            onTap: switchEnabled ? toggle : null,
          );

    final Widget headBody;
    switch (kind) {
      case MuseHomeLookKind.deck:
        // 1.25.0 航图：状态（28 号）+ 时长 / 模式在左，56 圆钮在右，整块压在航图下沿的渐隐上
        headBody = Row(
          children: [
            Expanded(
              child: Column(
                key: const ValueKey('home_status_block'),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  statusRow,
                  const SizedBox(height: MuseSpace.s8),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: MuseSpace.s12,
                    runSpacing: MuseSpace.s4,
                    children: [?modePill, ?stageText ?? uptime],
                  ),
                ],
              ),
            ),
            const SizedBox(width: MuseSpace.s12),
            startButton,
          ],
        );
      case MuseHomeLookKind.line:
        // 一行：● 已连接 00:00:29 [规则模式 ⇄] …… [❚❚]；窄屏 / 大字号时左边自动换行，不溢出
        headBody = Row(
          children: [
            Expanded(
              child: Wrap(
                key: const ValueKey('home_status_block'),
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: MuseSpace.s8,
                runSpacing: MuseSpace.s4,
                children: [statusRow, ?modePill, ?stageText ?? uptime],
              ),
            ),
            const SizedBox(width: MuseSpace.s8),
            startButton,
          ],
        );
    }

    final header = Material(
      type: MaterialType.transparency,
      child: InkWell(
        // the whole top connects while disconnected
        onTap: state == _HeroState.idle && action == MuseConnectAction.connect ? toggle : null,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            pad,
            deck ? MuseSpace.s8 : look.headTop,
            pad - MuseHomeA.padEndTrim,
            deck ? MuseSpace.s12 : MuseSpace.s4,
          ),
          child: headBody,
        ),
      ),
    );

    // 1.34.0 减负（e2e #58/#59）：投影单独一层（圆角矩形快路径）垫在下面；板面、航图、翻牌区各自一个重绘层——
    // 航图连上 / 换节点的动画与翻牌只重画自己，不再连带重录投影、渐变和整张卡
    final card = DecoratedBox(
      key: const ValueKey('home_hero_shadow'),
      decoration: look.boardShadow(mt.dark),
      child: RepaintBoundary(
      child: DecoratedBox(
      key: const ValueKey('home_hero_card'),
      // e2e 对照构建（[MuseE2eFlags.lite]）：不画伪玻璃底，回到 1.33 的卡片底
      decoration: MuseE2eFlags.lite ? look.card(color: mt.card, line: mt.hairline, dark: mt.dark) : look.board(scheme: scheme, card: mt.card, line: mt.hairline, dark: mt.dark),
      child: ClipRSuperellipse(
        borderRadius: look.cardAll,
        child: Stack(
          children: [
            Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1.25.0 航图：航图打头，状态区压在它下沿——背后一段卡片底色的渐隐（0 → 0.94），字永远落在近乎实色上
            if (deck)
              Stack(
                key: const ValueKey('home_deck_hero'),
                children: [
                  RepaintBoundary(child: MuseHeroMap(surface: board, dock: dock, deck: true)),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: DecoratedBox(
                      key: const ValueKey('home_deck_scrim'),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [board.withValues(alpha: 0), board.withValues(alpha: MuseHomeA.deckScrimAlpha), board.withValues(alpha: MuseHomeA.deckScrimAlpha)],
                          stops: const [0, 0.42, 1],
                        ),
                      ),
                      child: Padding(padding: const EdgeInsets.only(top: MuseHomeA.deckScrimLead), child: header),
                    ),
                  ),
                ],
              )
            else ...[header, RepaintBoundary(child: MuseHeroMap(surface: board, dock: dock))],
            MuseHeroRouteNotes(padding: pad),
            // 1.34.0：航图下面的翻牌区（出口城市、延迟、节点、协议）
            RepaintBoundary(child: MuseDepartureBoard(pad: pad, board: board)),
          ],
        ),
            // 1.34.0 玻璃：顶边一道高光带（画在最上面，不挡点按）；e2e 对照构建不画
            if (!MuseE2eFlags.lite)
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: MuseBoard.highlightH,
              child: IgnorePointer(
                child: DecoratedBox(key: const ValueKey('home_board_sheen'), decoration: BoxDecoration(gradient: MuseBoard.highlight(scheme))),
              ),
            ),
          ],
        ),
      ),
    ),
      ),
    );
    return Semantics(
      container: true,
      label: museZh('连接'),
      child: KeyedSubtree(key: const ValueKey('home_connect_section'), child: card),
    );
  }
}


/// 「规则模式」 / 「全局模式」: tap to switch.
/// 1.6.0 C11: 已连接 time, ticking once a second on its own (only this text rebuilds).
class MuseUptimeText extends HookWidget {
  const MuseUptimeText({super.key, required this.since, this.style, this.flaps});

  final DateTime since;
  final TextStyle? style;

  /// 1.34.0：给了颜色就画成一排翻牌字（每秒只换字、不翻动），否则是普通文字
  final MuseFlapColors? flaps;

  @visibleForTesting
  static int debugBuilds = 0;

  /// 1.6.1: timers currently running (tests: none while hidden or in the background).
  @visibleForTesting
  static int debugActiveTimers = 0;

  @override
  Widget build(BuildContext context) {
    debugBuilds++;
    _useMuseUptimeTick(context, since);
    // 1.20.1: its own repaint layer — a tick repaints this text only, not the card around it
    final text = museFormatDuration(DateTime.now().difference(since));
    final f = flaps;
    return RepaintBoundary(
      child: f == null
          ? Text(text, key: const ValueKey('home_timer'), maxLines: 1, style: style)
          : MuseSplitFlap(
              key: const ValueKey('home_timer'),
              text: text,
              colors: f,
              cellWidth: MuseBoard.timeW,
              height: MuseBoard.timeH,
              fontSize: MuseBoard.timeFont,
              gap: MuseBoard.timeGap,
              animate: false,
              semanticsLabel: '已连接 $text',
            ),
    );
  }
}

class _ModePill extends ConsumerWidget {
  const _ModePill({required this.mode, this.look = MuseHomeLook.deck});

  final MuseRouteMode mode;

  /// 1.20.1：细线 = 透明底 + 1 px 细线框、圆角 [MuseHomeLook.radiusControl]、常规字重；其余 = 中性底胶囊
  final MuseHomeLook look;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mt = MuseTheme.of(context);
    final outlined = look.kind == MuseHomeLookKind.line;
    final shape = outlined ? MuseShape.of(look.radiusControl, side: BorderSide(color: mt.hairline)) : MuseShape.full;
    final byWifi = museRouteModeByWifi(applied: ref.watch(MusePrefs.wifiModeApplied), current: mode);
    return Material(
      color: outlined ? MusePalette.transparent : mt.inner,
      shape: shape,
      child: InkWell(
        key: const ValueKey('home_mode_pill'),
        customBorder: shape,
        onTap: () => ref.read(ConfigOptions.museRouteMode.notifier).update(mode == MuseRouteMode.rule ? MuseRouteMode.global : MuseRouteMode.rule),
        // 1.20.0: 28 high at 1×, grows with the text (never clips at 2×)
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: look.pill),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: outlined ? MuseSpace.s8 : MuseSpace.s12, vertical: MuseSpace.s4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedSwitcher(
                  duration: museMotion(context),
                  child: Text(
                    '${mode.title}模式',
                    key: ValueKey(mode),
                    style: MuseTextLevel.footnote.style(context, color: mt.text1, weight: outlined ? FontWeight.w400 : FontWeight.w600),
                  ),
                ),
                // 1.20.3：模式是「按 Wi‑Fi 切换模式」改的时，静态写一句（不加动画）
                if (byWifi) ...[
                  const SizedBox(width: MuseSpace.s4),
                  Text(
                    '由 Wi‑Fi 设定',
                    key: const ValueKey('home_mode_wifi_hint'),
                    style: MuseTextLevel.footnote.style(context, color: mt.text2),
                  ),
                ],
                const SizedBox(width: MuseSpace.s4),
                const SignalArrow(kind: SignalArrowKind.swapHorizontal, size: MuseHomeA.pillIcon),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The hero card's start button.
/// 1.20.0 方向 A: a 56 neutral circle (the card's inner tone) — ▶ in the 已连接 colour (the one accent
/// while disconnected), ❚❚ in the text colour; the glyph cross-fades.
/// 1.21.0 M3：恢复同一形状的形变——留白风格未连接是圆、已连接变圆角方形（[MuseStartButton.morph]），
/// 底色 / 字色随同一进度过渡（数字风格药丸「连接」实心主色 ↔ 「断开」中性底不再瞬切）；
/// 一次性，精简档 ×0.6、关闭档直接终态。
class MuseStartButton extends StatefulWidget {
  const MuseStartButton({super.key, required this.on, required this.onTap, required this.semanticLabel, this.size, this.look = MuseHomeLook.deck});

  /// null = [MuseHomeLook.buttonSize]
  final double? size;

  /// 1.20.1：留白 56 圆形、细线 40 方钮（细线框）、数字 44 高药丸（图标 + [semanticLabel] 文字）
  final MuseHomeLook look;

  final bool on;
  final VoidCallback? onTap;
  final String semanticLabel;

  /// 1.21.0 M3：圆 ↔ 圆角方形形变时长。
  static const morph = Duration(milliseconds: 300);

  /// 1.23.0 N20：水滴松开回弹的弹簧（0.28s / ζ 0.6，只回弹一次）。
  static const dropSpring = MuseSpring(0.28, 0.6);

  /// 已连接时圆角方形的圆角（按钮边长的比例）。
  static const squareRadius = 0.3;

  /// 1.31.0：方钮（实体按键）按下时的凹陷深度（已连接常陷为 1）
  static const pressDepth = 0.8;

  @override
  State<MuseStartButton> createState() => MuseStartButtonState();
}

/// 1.19.1：按压反馈——按下缩到 [MuseMotion.pressScale]（100ms），松开/取消 160ms 回 1.0；
/// 禁用（onTap == null）与关闭档不缩；精简档时长 ×0.6、平稳曲线。隐式动画，可从当前值重定向。
class MuseStartButtonState extends State<MuseStartButton> {
  bool _pressed = false;

  /// 测试用：当前是否处于按下状态。
  bool get pressed => _pressed;

  void _press(bool v) {
    if (_pressed == v) return;
    setState(() => _pressed = v);
  }

  @override
  void didUpdateWidget(MuseStartButton old) {
    super.didUpdateWidget(old);
    if (widget.onTap == null) _pressed = false;
  }

  @override
  Widget build(BuildContext context) {
    final on = widget.on;
    final onTap = widget.onTap;
    final mt = MuseTheme.of(context);
    final level = museMotionLevel(context);
    final canPress = onTap != null && level != MuseMotionLevel.off;
    final scale = canPress && _pressed ? MuseMotion.pressScale : 1.0;
    return Semantics(
      button: true,
      toggled: on,
      enabled: onTap != null,
      label: museZh(widget.semanticLabel),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        onTapDown: canPress ? (_) => _press(true) : null,
        onTapUp: canPress ? (_) => _press(false) : null,
        onTapCancel: canPress ? () => _press(false) : null,
        child: AnimatedScale(
          key: const ValueKey('home_connect_press'),
          scale: scale,
          duration: museScaleDuration(level, _pressed ? MuseMotion.pressIn : MuseMotion.pressOut),
          curve: museCurve(context),
          child: museMinTapTarget(
            // 1.22.0 第 2 段：按下时像一滴水被按扁（横向略宽、纵向略矮），松开轻弹回原样；只在标准档。
            // 套在圆 ↔ 圆角方形形变外面：形变改圆角，水滴只改外形比例，两者互不覆盖。
            // 1.23.0 N20：固定曲线（easeOutBack）换成弹簧——快速连点时从当前形状接着弹，不从头重播；
            // 松开只回弹一次（约 9%，主按钮、低频，允许一点俏皮）。
            MuseSpringBuilder(
              key: const ValueKey('home_connect_drop'),
              value: canPress && _pressed && level == MuseMotionLevel.standard ? 1.0 : 0.0,
              spring: _pressed ? MuseSpring.snap : MuseStartButton.dropSpring,
              // 始终是同一个 Transform（静止时为单位矩阵），按下前后子树不重建
              builder: (context, d, child) => Transform(
                alignment: Alignment.center,
                transform: Matrix4.diagonal3Values(1 + MuseGlassLens.dropStretch * d, 1 - MuseGlassLens.dropStretch * d, 1),
                child: child,
              ),
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: on ? 1.0 : 0.0),
                duration: museScaleDuration(level, MuseStartButton.morph),
                curve: museCurve(context),
                builder: (context, t, _) => _face(context, mt, t, on, onTap),
              ),
            ),
            widget.look.button == MuseHomeButton.pill ? MuseSize.minTap : (widget.size ?? widget.look.buttonSize),
          ),
        ),
      ),
    );
  }

  /// [t]：0 = 未连接，1 = 已连接（形变 / 颜色过渡的进度）；端点取精确值，不留插值误差。
  Widget _face(BuildContext context, MuseTheme mt, double t, bool on, VoidCallback? onTap) {
    final look = widget.look;
    final size = widget.size ?? look.buttonSize;
    final scheme = Theme.of(context).colorScheme;
    final pill = look.button == MuseHomeButton.pill;
    Color mix(Color off, Color onC) => t <= 0 ? off : (t >= 1 ? onC : Color.lerp(off, onC, t)!);
    final glyph = mix(museLinkedColor(scheme, mt.inner), mt.text1);
    // 数字：未连接时「连接」是唯一的实心主色按钮；已连接 / 连接中是中性底的次按钮
    final fill = pill ? mix(scheme.primary, mt.inner) : mt.inner;
    final fg = pill ? mix(scheme.onPrimary, glyph) : glyph;
    // 圆角从半边长（≈ 圆）收到 30%；t = 0 时就是圆
    final ShapeBorder shape = switch (look.button) {
      MuseHomeButton.circle => t <= 0 ? const CircleBorder() : MuseShape.of(lerpDouble(size / 2, size * MuseStartButton.squareRadius, t.clamp(0.0, 1.0))!),
      MuseHomeButton.square => MuseShape.of(MuseDSRadius.md, side: BorderSide(color: t >= 1 ? mt.borderStrong : Color.lerp(MusePalette.transparent, mt.borderStrong, t)!)),
      MuseHomeButton.pill => MuseShape.full,
    };
    final square = look.button == MuseHomeButton.square;
    // 1.31.0 细边仪表 · 实体按键（Tactile）：方钮未连接 = 主题色键帽，抬起（底边硬影 + 顶边高光）；
    // 已连接 = 键陷在凹槽里（凹槽底色 + 细边 + 顶边内阴影），按下时同样下沉加深。颜色按形变进度过渡。
    final background = square ? mix(scheme.primary, mt.inner) : fill;
    final squareFg = mix(scheme.onPrimary, mt.text1);
    final icon = AnimatedSwitcher(
      duration: museDuration(context, MuseMotion.fast),
      switchInCurve: MuseMotion.curve,
      switchOutCurve: MuseMotion.exitCurve,
      transitionBuilder: (child, a) => FadeTransition(
        opacity: a,
        child: ScaleTransition(scale: Tween(begin: 0.9, end: 1.0).animate(a), child: child),
      ),
      child: Icon(
        on ? Icons.pause_outlined : Icons.play_arrow_outlined,
        key: ValueKey(on),
        size: look.buttonGlyph,
        color: onTap == null ? (square ? squareFg : fg).withValues(alpha: 0.5) : (square ? squareFg : fg),
      ),
    );
    final face = DecoratedBox(
      key: const ValueKey('home_connect_shape'),
      decoration: ShapeDecoration(
        color: onTap == null && background.a > 0 ? background.withValues(alpha: 0.5) : background,
        shape: shape,
        shadows: square && t < 1 && onTap != null ? MuseDSShadow.key(mt.dark) : null,
      ),
      child: pill
          ? ConstrainedBox(
              constraints: BoxConstraints(minHeight: size, minWidth: size),
              child: Padding(
                padding: const EdgeInsetsDirectional.only(start: MuseSpace.s12, end: MuseSpace.s16),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    icon,
                    const SizedBox(width: MuseSpace.s4),
                    // the button's Semantics already says it
                    ExcludeSemantics(
                      child: Text(
                        widget.semanticLabel,
                        key: const ValueKey('home_connect_label'),
                        maxLines: 1,
                        style: MuseTextLevel.secondary.style(context, color: onTap == null ? fg.withValues(alpha: 0.5) : fg, weight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
            )
          : SizedBox.square(
              dimension: size,
              child: Center(child: icon),
            ),
    );
    if (!square) return face;
    // 凹陷深度：已连接常陷（1），未连接按下时陷（0.8）
    final depth = math.max(t, _pressed ? MuseStartButton.pressDepth : 0.0);
    return DecoratedBox(
      key: const ValueKey('home_connect_inset'),
      position: DecorationPosition.foreground,
      decoration: ShapeDecoration(
        shape: MuseShape.of(MuseDSRadius.md),
        gradient: depth > 0 ? MuseDSShadow.inset(mt.dark, depth) : null,
      ),
      child: face,
    );
  }
}

/// 1.20.1：细线风格的 40 方钮点击区域仍是 48 × 48（Android 触控下限）
Widget museMinTapTarget(Widget child, double size) => size >= MuseSize.minTap
    ? child
    : SizedBox.square(
        dimension: MuseSize.minTap,
        child: Center(child: child),
      );

/// 1.19.1: [child] with a hover tooltip of [message] (none when null).
Widget museMaybeTooltip(String? message, Widget child) => message == null ? child : Tooltip(message: museZh(message), child: child);

/// 1.18.0 P3: the node-name sweep stops after this even if the core never answers.
const museSwitchSweepTimeout = Duration(seconds: 10);

/// 已连接时长的每秒计时（1.39.0 起经典与飞行仪表台首页共用这一个计时器，两者不会同时在屏上）。
/// 1.6.1 省电: tick only while the page is on screen (another tab mutes its tickers) and the
/// app is in the foreground; coming back shows the right time at once.
void _useMuseUptimeTick(BuildContext context, DateTime since) {
  final tick = useState(0);
  final visible = TickerMode.of(context);
  final life = useAppLifecycleState();
  final active = visible && (life == null || life == AppLifecycleState.resumed);
  useEffect(() {
    if (!active) return null;
    MuseUptimeText.debugActiveTimers++;
    final timer = Timer.periodic(const Duration(seconds: 1), (_) => tick.value++);
    return () {
      timer.cancel();
      MuseUptimeText.debugActiveTimers--;
    };
  }, [since, active]);
}
