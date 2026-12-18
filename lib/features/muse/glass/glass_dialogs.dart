// 穿云 1.35.2 #8 - 玻璃弹窗与底部弹层（自 muse_glass.dart 拆出，行为不变）。
// Part of 穿云 (GPLv3).

part of 'muse_glass.dart';

/// 弹窗玻璃：包在 showDialog 的内容外面。它找到弹窗自己的 Material（第一个 RenderPhysicalShape），
/// 在它背后按同样的形状画一层玻璃；弹窗的 Material 换成半透明着色底（见 [museGlassDialogTheme]）。
class MuseGlassDialogHost extends StatefulWidget {
  const MuseGlassDialogHost({super.key, required this.child});

  final Widget child;

  @override
  State<MuseGlassDialogHost> createState() => _MuseGlassDialogHostState();
}

class _MuseGlassDialogHostState extends State<MuseGlassDialogHost> {
  @override
  void initState() {
    super.initState();
    MuseGlassEngine.ensureLoaded();
    MuseGlassEngine.program.addListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    MuseGlassEngine.program.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final mode = museGlassModeOf(context);
    return _MuseGlassBehind(
      mode: mode,
      program: mode == MuseGlassMode.refract ? MuseGlassEngine.program.value : null,
      tokens: MuseGlassTokens.floatOf(scheme.brightness, MuseGlassFloat.alert),
      dark: scheme.brightness == Brightness.dark,
      dpr: MediaQuery.devicePixelRatioOf(context),
      child: Theme(data: museGlassDialogTheme(theme), child: widget.child),
    );
  }
}

/// 弹窗在玻璃上的主题：底色换成按对比度算好的半透明着色底（1.23.0 P23：警告弹窗一档，≥ 0.86），
/// 去掉 Material 自带阴影（P13 的浮层投影由 [RenderMuseGlassBehind] 画在形状外面），加浮层的边。
ThemeData museGlassDialogTheme(ThemeData t) {
  final s = t.colorScheme;
  final tint = museGlassFloatTint(s).withValues(alpha: museGlassFloatAlpha(s, MuseGlassFloat.alert));
  return t.copyWith(
    dialogTheme: t.dialogTheme.copyWith(
      backgroundColor: tint,
      elevation: 0,
      shadowColor: MusePalette.transparent,
      shape: MuseShape.of(MuseRadiusScale.xxl, side: MuseElevation.floatSide(s.brightness == Brightness.dark)),
    ),
  );
}

class _MuseGlassBehind extends SingleChildRenderObjectWidget {
  const _MuseGlassBehind({required this.mode, required this.program, required this.tokens, required this.dark, required this.dpr, super.child});

  final MuseGlassMode mode;
  final ui.FragmentProgram? program;
  final MuseGlassTokens tokens;
  final bool dark;
  final double dpr;

  @override
  RenderMuseGlassBehind createRenderObject(BuildContext context) =>
      RenderMuseGlassBehind(MuseGlassPainter(mode: mode, program: program, tokens: tokens, dark: dark, dpr: dpr));

  @override
  void updateRenderObject(BuildContext context, RenderMuseGlassBehind r) => r.update(mode, program, tokens, dark, dpr);
}

/// 先在子树里第一个 Material（RenderPhysicalShape）的位置画玻璃，再画子树。
class RenderMuseGlassBehind extends RenderProxyBox {
  RenderMuseGlassBehind(this._p);

  final MuseGlassPainter _p;

  void update(MuseGlassMode mode, ui.FragmentProgram? program, MuseGlassTokens tokens, bool dark, double dpr) {
    if (_p.mode == mode && identical(_p.program, program) && _p.tokens == tokens && _p.dark == dark && _p.dpr == dpr) return;
    _p
      ..mode = mode
      ..program = program
      ..tokens = tokens
      ..dark = dark
      ..dpr = dpr;
    markNeedsPaint();
  }

  /// 测试用：上一次找到的弹窗面（相对本组件）。
  @visibleForTesting
  Rect? debugSurface;

  @override
  bool get alwaysNeedsCompositing => true;

  static RenderPhysicalShape? _find(RenderObject root) {
    RenderPhysicalShape? hit;
    void visit(RenderObject o) {
      if (hit != null) return;
      if (o is RenderPhysicalShape) {
        hit = o;
        return;
      }
      o.visitChildren(visit);
    }

    root.visitChildren(visit);
    return hit;
  }

  final _clip = LayerHandle<ClipPathLayer>();
  final _backdrop = LayerHandle<BackdropFilterLayer>();

  @override
  void dispose() {
    _clip.layer = null;
    _backdrop.layer = null;
    _p.dispose();
    super.dispose();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final target = child == null ? null : _find(this);
    if (target != null && target.hasSize && !target.size.isEmpty) {
      final m = target.getTransformTo(this);
      final local = MatrixUtils.transformRect(m, Offset.zero & target.size);
      debugSurface = local;
      RenderMuseGlass.debugPaintCount++;
      RenderMuseGlass.debugLastMode = _p.effective;
      final outline = (target.clipper?.getClip(target.size) ?? (Path()..addRect(Offset.zero & target.size))).transform(m.storage);
      final global = MatrixUtils.transformRect(getTransformTo(null), local);
      // 1.23.0 P13：浅色弹窗的浮层投影（画在形状外面，玻璃之下）
      musePaintFloatShadow(context.canvas, outline.shift(offset), _p.dark);
      _clip.layer = context.pushClipPath(needsCompositing, offset, Offset.zero & size, outline, (ctx, off) {
        final layer = _backdrop.layer ?? BackdropFilterLayer();
        layer.filter = _p.filter(global, _cornerOf(target))!;
        _backdrop.layer = layer;
        ctx.pushLayer(layer, (c, o) => _p.paintBorder(c.canvas, outline.shift(o), local.shift(o)), off);
      }, oldLayer: _clip.layer);
    } else {
      _clip.layer = null;
    }
    super.paint(context, offset);
  }

  static double _cornerOf(RenderPhysicalShape t) {
    final c = t.clipper;
    if (c is ShapeBorderClipper) {
      final s = c.shape;
      final BorderRadiusGeometry? r = s is RoundedSuperellipseBorder
          ? s.borderRadius
          : s is RoundedRectangleBorder
          ? s.borderRadius
          : s is ContinuousRectangleBorder
          ? s.borderRadius
          : null;
      if (r is BorderRadius) return r.topLeft.x;
    }
    return 0;
  }
}

/// 1.22.0：showDialog 的玻璃版（参数相同）。弹窗面换成玻璃；不支持着色器的平台、精简 / 关闭档、省电时是
/// 静态毛玻璃。
Future<T?> showMuseDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  Color? barrierColor,
  String? barrierLabel,
  bool useSafeArea = true,
  bool useRootNavigator = true,
  RouteSettings? routeSettings,
  Offset? anchorPoint,
  TraversalEdgeBehavior? traversalEdgeBehavior,
  bool fullscreenDialog = false,
  bool? requestFocus,
  AnimationStyle? animationStyle,
}) => showDialog<T>(
  context: context,
  builder: (ctx) => MuseGlassDialogHost(child: Builder(builder: builder)),
  barrierDismissible: barrierDismissible,
  barrierColor: barrierColor,
  barrierLabel: barrierLabel,
  useSafeArea: useSafeArea,
  useRootNavigator: useRootNavigator,
  routeSettings: routeSettings,
  anchorPoint: anchorPoint,
  traversalEdgeBehavior: traversalEdgeBehavior,
  fullscreenDialog: fullscreenDialog,
  requestFocus: requestFocus,
  animationStyle: animationStyle,
);

/// 1.22.0：showModalBottomSheet 的玻璃版（常用参数相同）。弹层面是玻璃（上方两个圆角），拖动条画在玻璃里；
/// [backgroundColor] 只为兼容旧调用保留，玻璃的着色底按配色算（见 museGlassTintAlpha）。
Future<T?> showMuseBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool showDragHandle = false,
  bool isScrollControlled = false,
  bool useSafeArea = false,
  bool useRootNavigator = false,
  bool isDismissible = true,
  bool enableDrag = true,
  Color? backgroundColor,
  Color? barrierColor,
  BoxConstraints? constraints,
  AnimationStyle? sheetAnimationStyle,
  RouteSettings? routeSettings,
}) => showMuseSheetRoute<T>(
  // 1.23.0 N11：自己的弹层路由——跟手拖、按速度关、往上拖递增阻尼、遮罩跟着拖动进度
  context: context,
  builder: (ctx) => MuseGlassSheet(
    handle: showDragHandle,
    child: Builder(builder: builder),
  ),
  scrollControlled: isScrollControlled,
  useSafeArea: useSafeArea,
  useRootNavigator: useRootNavigator,
  dismissible: isDismissible,
  enableDrag: enableDrag,
  scrimColor: barrierColor,
  constraints: constraints,
  settings: routeSettings,
);

/// 底部弹层的玻璃面：上方两个圆角，可带拖动条。
class MuseGlassSheet extends StatelessWidget {
  const MuseGlassSheet({super.key, required this.child, this.handle = false});

  final Widget child;
  final bool handle;

  @override
  Widget build(BuildContext context) => GlassSurface(
    key: const ValueKey('muse_glass_sheet'),
    radius: MuseRadiusScale.xxl,
    shape: MuseShape.sheet,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (handle) const MuseSheetHandle(tall: true),
        Flexible(child: child),
      ],
    ),
  );
}

/// 弹层顶上的拖动条。[tall] = 与系统拖动条同样占 48 高（原来用 showDragHandle 的弹层，内容位置不变）。
class MuseSheetHandle extends StatelessWidget {
  const MuseSheetHandle({super.key, this.tall = false});

  final bool tall;

  @override
  Widget build(BuildContext context) {
    final bar = Container(
      width: MuseSize.sheetHandle,
      height: MuseSize.sheetHandleThickness,
      decoration: ShapeDecoration(color: Theme.of(context).colorScheme.outlineVariant, shape: MuseShape.full),
    );
    if (tall)
      return SizedBox(
        height: kMinInteractiveDimension,
        child: Center(child: bar),
      );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: MuseSpace.s8),
      child: bar,
    );
  }
}

/// 1.22.0：玻璃菜单的 MenuStyle——菜单自己的底透明、无阴影、无内边距（由 [MuseGlassMenuPanel] 画玻璃）。
MenuStyle museGlassMenuStyle({double minWidth = 0}) => MenuStyle(
  backgroundColor: const WidgetStatePropertyAll(MusePalette.transparent),
  surfaceTintColor: const WidgetStatePropertyAll(MusePalette.transparent),
  shadowColor: const WidgetStatePropertyAll(MusePalette.transparent),
  elevation: const WidgetStatePropertyAll(0),
  padding: const WidgetStatePropertyAll(EdgeInsets.zero),
  shape: WidgetStatePropertyAll(MuseShape.md),
  minimumSize: WidgetStatePropertyAll(Size(minWidth, 0)),
);

/// 1.22.0：菜单项放在一块玻璃里（圆角同菜单）。
/// 1.22.0 第 2 段：打开时从触发它的按钮（[anchorKey]）那里长出来，[growKey] 可让菜单先收回再关。
/// 1.30.0（用户反馈「太透、看不清、文字贴边」）：菜单面改为几乎不透明的实底（[MuseMenuLook.fillAlpha]，
/// 后面的内容只剩轻微模糊、不可读），深浅色都投影；每项左右内边距 16、行高 ≥ 44、图标 / 文字 / 右侧淡色当前值。
class MuseGlassMenuPanel extends StatelessWidget {
  const MuseGlassMenuPanel({super.key, required this.children, this.anchorKey, this.growKey});

  final List<Widget> children;

  /// 触发菜单的按钮（菜单从它的位置长出来；null = 从菜单顶边中间）
  final GlobalKey? anchorKey;
  final GlobalKey<MuseMenuGrowState>? growKey;

  /// 菜单面的实底色（本主题「块」面，[MuseMenuLook.fillAlpha] 不透明度）。
  static Color fillOf(ColorScheme s) => MuseSurface.block.color(s).withValues(alpha: MuseMenuLook.fillAlpha);

  /// 菜单项按钮样式：左右 16、行高 ≥ 44、图标与文字间距 12。
  static ButtonStyle itemStyle(ColorScheme s) => ButtonStyle(
    padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: MuseMenuLook.padX)),
    minimumSize: const WidgetStatePropertyAll(Size(0, MuseMenuLook.rowHeight)),
    visualDensity: VisualDensity.standard,
    iconSize: const WidgetStatePropertyAll(MuseIconSize.small),
    iconColor: WidgetStateProperty.resolveWith((st) => st.contains(WidgetState.disabled) ? s.onSurface.withValues(alpha: 0.38) : s.onSurfaceVariant),
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final shape = MuseShape.md;
    return MuseMenuGrow(
      key: growKey,
      anchorKey: anchorKey,
      child: DecoratedBox(
        key: const ValueKey('muse_menu_shadow'),
        decoration: ShapeDecoration(shape: shape, shadows: MuseElevation.menu(dark)),
        child: GlassSurface(
          key: const ValueKey('muse_glass_menu'),
          radius: MuseRadiusScale.md,
          shape: shape,
          interactive: true,
          tint: false,
          child: DecoratedBox(
            key: const ValueKey('muse_menu_fill'),
            // 1.31.0 细边仪表：菜单面加 1 px 细边（浅 10% / 深 13% 正文色），和卡片、浮条同一套边
            decoration: ShapeDecoration(
              color: fillOf(scheme),
              shape: MuseShape.of(MuseRadiusScale.md, side: BorderSide(color: MuseDSBorder.hairline(scheme, fillOf(scheme)))),
            ),
            child: MenuButtonTheme(
              data: MenuButtonThemeData(style: itemStyle(scheme)),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: MuseSpace.s4),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: MuseMenuLook.minWidth),
                  child: IntrinsicWidth(
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
