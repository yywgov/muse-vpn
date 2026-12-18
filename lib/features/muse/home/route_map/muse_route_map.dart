// 穿云 1.19.0 P1 - 首页「路由弧线图」：点阵世界底图 + 本机到出口城市的大圆弧。
// 连接成功时弧线 1100ms 画出，光点沿弧跑 1 趟后停（1.19.1 起，原 2 趟）；切节点终点 450ms 滑到新城市（原 700ms）。
// 分类线与终点在弧线最后 15% 淡入（1.19.1）。
// 动效档位：标准=完整；精简=弧线直接淡入、无光点；关闭=静态。所有动画一次性，结束后不再出帧；
// 页面不可见（TickerMode 关）时 Ticker 静音即停；无循环、无轮询。底图只在尺寸/颜色变化时预渲染一次成 ui.Image。
// 1.19.2：地图铺满卡片宽度（按宽高比裁纬度取景）；终点名与弧线同一坐标、夹在地图内靠边翻转；已连接时起点、终点、
// 弧线用「已连接色」（主色，对比度不足时向前景色调到 ≥ 3:1），未连接 / 连接中起点为中性色，颜色切换一次性 200ms。
// 1.20.0（首页方向 A）：地图做连接卡的底——未连接整幅世界、全灰、无弧线；已连接按本机 + 节点所在国家自动取景，
// 只把节点所在国家的点阵换成已连接色（略放大），换节点 / 连上 / 断开时取景一次性平移缩放 280ms（关闭档直接到位）。
// 国家归属查 route_countries.dart（Natural Earth 1:110m，公有领域），香港、新加坡这类底图上没有独立国土的地区
// 改为高亮出口城市附近的陆地点。
// 1.20.1：高亮永不抽稀、终点底色圈画在高亮下层、小国按 Natural Earth 1:50m 真实轮廓取点并保证屏幕上最小高亮面积；
// 过渡期间新旧两档点阵交叉淡化（不再整幅密度跳变）；取景 / 高亮 / 终点滑动统一 300ms、同一条对称缓动，中心与缩放
// 按「绕不动点缩放」协同；断开时弧线随取景淡出；首页不在前台（TickerMode 关）时状态变化直接到位，回来首帧即新状态。
// 只借鉴公开思路，不含任何第三方代码或素材。
// Part of 穿云 (GPLv3).

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart' hide Text;
import 'package:hiddify/core/localization/zh_text.dart';
import 'package:flutter/services.dart';
import 'package:hiddify/features/muse/home/route_map/route_countries.dart';
import 'package:hiddify/features/muse/home/route_map/route_geo.dart';
import 'package:hiddify/features/muse/home/route_map/route_share.dart';
import 'package:hiddify/features/muse/home/route_map/world_map.dart';
import 'package:hiddify/features/muse/widget/muse_haptics.dart';
import 'package:hiddify/features/muse/widget/muse_tokens.dart';
import 'package:hiddify/features/muse/widget/muse_tokens_color.dart';

part 'route_motion.dart';
part 'route_painters.dart';
part 'route_layers.dart';

/// 首页路由弧线图。
class MuseRouteMap extends StatefulWidget {
  const MuseRouteMap({
    super.key,
    required this.connected,
    required this.exit,
    this.home = museHomeCity,
    this.dots,
    this.aspectRatio = 2.2,
    this.connecting = false,
    this.shares = const [],
    this.maxHeight,
    this.delayMs,
    this.height,
    this.showCaption = true,
    this.showLabels = true,
    this.dotColor,
    this.surface,
    this.labelColor,
    this.baseMask,
    this.centerLon,
    this.fit = false,
    this.highlightRegion,
    this.look,
  });

  /// 1.20.0：连接卡上的细节取值（点、弧线、端点、本机名）；null = 1.19 路由卡原样
  final MuseMapLook? look;

  /// 1.20.0：中央经线（null = [museMapCenterLon]，东经 110°）
  final double? centerLon;

  /// 1.20.0：已连接时按本机 + 节点所在国家取景（[museFitView]）；国家未知 / 未连接时用 [centerLon] 的整幅世界
  final bool fit;

  /// 1.20.0：已连接时高亮的国家（ISO 3166-1 alpha-2，点阵按 route_countries.dart 查表）；null = 不高亮
  final String? highlightRegion;

  /// 1.20.0：只作用于底图点阵的透明度渐变（弧线、端点、本机名不受影响）
  final Gradient? baseMask;

  /// 1.20.0：固定高度（null = 按宽高比，1.19 路由卡）
  final double? height;

  /// 1.20.0：是否显示地图下方的说明行（连接卡上不显示：节点行已写着节点与延迟）
  final bool showCaption;

  /// 是否显示城市名
  final bool showLabels;

  /// 1.20.0：底图点阵颜色（null = [museDotColor]）
  final Color? dotColor;

  /// 1.20.0：地图所在的底色（城市名描边、已连接色对比度按它算；null = 外层卡片色）
  final Color? surface;

  /// 1.20.0：本机名颜色（null = onSurface）
  final Color? labelColor;

  /// 1.19.1 A1: the map's height cap (null = as wide as it is, the phone)
  final double? maxHeight;

  /// 1.19.1 A3: the current node's delay, shown in the caption (null / ≤ 0 = none)
  final int? delayMs;

  /// 连接中（未连接时说明文字显示「连接中…」）
  final bool connecting;

  /// 1.19.0 分类线：各类占全部流量的比例；为空时只画主弧线
  final List<(MuseRouteKind, double)> shares;

  /// 是否已连接（未连接只显示底图与本机）
  final bool connected;

  /// 出口位置（未知时不画弧线，显示「出口位置未知」）
  final MuseExitPlace exit;

  /// 本机位置（默认固定中国大陆·上海）
  final MuseCity home;

  /// 底图点阵；为 null 时从 [museWorldDotsAsset] 读
  final MuseWorldDots? dots;

  final double aspectRatio;

  @override
  State<MuseRouteMap> createState() => MuseRouteMapState();
}

class MuseRouteMapState extends State<MuseRouteMap> with TickerProviderStateMixin {
  late final AnimationController _arc = AnimationController(vsync: this, duration: MuseRouteMotion.draw);

  /// 1.23.0 N22：[_arc] 时间里前面这一段是「等起笔」（只有刚连上的首次画出有，换节点重画为 0）
  double _arcLead = 0;

  /// 弧线自己的时间进度（去掉起笔前的等待）：0 = 还没起笔，1 = 画完
  double get _arcT {
    final v = _arc.value;
    if (_arcLead <= 0 || v >= 1) return v;
    return ((v - _arcLead) / (1 - _arcLead)).clamp(0.0, 1.0);
  }

  /// 按当前起终点设好画弧的时长（[redraw] = 换节点重画，不等起笔），然后从 0 画。
  void _drawArc({bool redraw = false}) {
    final end = _to;
    final km = end == null ? 0.0 : museGeoDistanceKm(widget.home.point, end);
    final draw = museArcDrawDuration(km, redraw: redraw);
    final lead = redraw ? Duration.zero : MuseRouteMotion.drawLead;
    _arcLead = lead.inMicroseconds / (lead + draw).inMicroseconds;
    _arc.duration = lead + draw;
    _arc.forward(from: 0);
  }
  /// 1.21.0：到达涟漪 + 定位环落定（一次性，只在标准档）
  late final AnimationController _land = AnimationController(vsync: this, duration: MuseRouteMotion.land);

  /// 1.21.0：换节点时旧弧（画到 [_from]）变暗淡出，完了再从 0 重画到 [_to]
  late final AnimationController _swap = AnimationController(vsync: this, duration: MuseRouteMotion.swapOut);
  late final AnimationController _slide = AnimationController(vsync: this, duration: MuseRouteMotion.slide);

  /// 1.20.1 M5：断开时弧线随取景一起淡出（原来一下子消失）；淡完再清零
  late final AnimationController _out = AnimationController(vsync: this, duration: MuseRouteMotion.sync);

  /// 1.19.2：中性色 (0) ↔ 已连接色 (1)，连接状态变化时一次性过渡
  late final AnimationController _tint = AnimationController(
    vsync: this,
    duration: MuseMotion.fast,
    value: widget.connected ? 1 : 0,
  );

  /// 1.20.0：国家高亮的一次性过渡（[_hlFrom] 淡出、[_hlTo] 淡入）
  late final AnimationController _hl = AnimationController(vsync: this, duration: MuseRouteMotion.highlight, value: 1);

  /// 1.20.0：取景过渡（[_viewFrom] → [_viewTo]，一次性平移 + 缩放）；[_viewSize] 是上次排版的地图尺寸
  late final AnimationController _view = AnimationController(vsync: this, duration: MuseRouteMotion.view, value: 1);
  MuseMapView? _viewFrom;
  MuseMapView? _viewTo;
  Size? _viewSize;

  /// 测试用：当前（过渡中为插值后的）取景。
  MuseMapView? get view => _viewNow();

  MuseMapView? _viewNow() {
    final a = _viewFrom;
    final b = _viewTo;
    final v = a == null || b == null || _view.value >= 1 ? b : museViewLerp(a, b, MuseRouteMotion.curve.transform(_view.value));
    // 1.35.0：用户拖动平移的经度偏移（换节点 / 换取景时归零）
    return v == null || _pan == 0 ? v : v.centered(v.center + _pan);
  }

  /// 1.35.0 拖动平移：经度偏移（度）与是否正在拖
  double _pan = 0;
  bool _dragging = false;

  /// 测试用：当前平移量（度）。
  double get pan => _pan;

  /// 1.35.0 国家轮廓（实心底图）；为 null 时退回点阵
  MuseWorldShapes? _shapes;

  /// 1.20.1：过渡起止两个取景的底图抽稀档位（交叉淡化用；静止时两者相等）
  int? _kFrom;
  int? _kTo;

  /// 1.20.1：状态变化是否直接到位——关闭档，或首页不在前台（TickerMode 关：Ticker 静音，动画会停在第 0 帧，
  /// 回到首页的第一帧还是旧画面、下一帧才跳到新画面）。
  bool get _instant => _level == MuseMotionLevel.off || !TickerMode.valuesOf(context).enabled;

  int _strideFor(MuseMapView v, Size size) =>
      _dots == null ? 1 : museDotStride(size.width / v.span * _dots!.step, widget.look?.dotShare ?? MuseDesk.dotRadiusShare);

  /// [size] 下该用的取景：未连接 / 不取景 = [centerLon] 的整幅世界；已连接 = 本机 + 节点所在国家 + 整条弧。
  MuseMapView _targetView(Size size) {
    final v0 = museMapView(size);
    final base = widget.centerLon == null ? v0 : v0.centered(widget.centerLon!);
    final dots = _dots;
    final region = widget.highlightRegion;
    if (!widget.fit || dots == null || !widget.connected || region == null || size.isEmpty) return base;
    final city = widget.exit.city?.point;
    final pts = [
      ...museRegionPoints(dots, region, near: museCityForRegion(region)?.point ?? city),
      // 弧线也要整条在框内（去欧洲的大圆弧会先往北拱）
      if (city != null) ...museGreatCircle(widget.home.point, city, n: 24),
    ];
    if (pts.isEmpty) return base;
    final look = widget.look ?? MuseMapLook.card;
    return museFitView(size, widget.home.point, pts, topShare: look.fitTop, fill: look.fitFill, minSpan: look.fitMinSpan);
  }

  /// 连接状态 / 节点 / 国家变了：从当前取景一次性过渡到新取景（尺寸未知时等 build 直接定）。
  void _reframe() {
    final size = _viewSize;
    if (size == null || _viewTo == null) return;
    final target = _targetView(size);
    if (target == _viewTo) return;
    _pan = 0;
    if (_instant) {
      _viewFrom = _viewTo = target;
      _kFrom = _kTo = _strideFor(target, size);
      _view.value = 1;
      return;
    }
    _viewFrom = _viewNow();
    _viewTo = target;
    _kFrom = _strideFor(_viewFrom!, size);
    _kTo = _strideFor(target, size);
    _view.duration = museScaleDuration(_level, MuseRouteMotion.view);
    _view.forward(from: 0);
  }
  String? _hlFrom;
  String? _hlTo;

  /// 1.20.1 M8：淡出的旧国家从它被打断时的透明度开始淡出（原来总从 1 开始，会先跳亮一下）
  double _hlFromAlpha = 1;

  String? get _hlTarget => widget.connected ? widget.highlightRegion : null;

  void _retarget() {
    final target = _hlTarget;
    if (target == _hlTo) return;
    _hlFromAlpha = _hl.isAnimating ? MuseRouteMotion.curve.transform(_hl.value) : 1.0;
    _hlFrom = _hlTo;
    _hlTo = target;
    if (_instant) {
      _hl.value = 1;
    } else {
      _hl.duration = museScaleDuration(_level, MuseRouteMotion.highlight);
      _hl.forward(from: 0);
    }
  }

  MuseWorldDots? _dots;
  MuseMotionLevel _level = MuseMotionLevel.standard;
  bool _started = false;

  /// 终点滑动的起止（未滑动时 from == to）
  MuseGeoPoint? _from;
  MuseGeoPoint? _to;

  /// 测试用：当前是否有动画在跑。
  bool get animating =>
      _out.isAnimating ||
      _arc.isAnimating ||
      _land.isAnimating ||
      _swap.isAnimating ||
      _slide.isAnimating ||
      _tint.isAnimating ||
      _hl.isAnimating ||
      _view.isAnimating;

  /// 测试用：已连接色的混合程度（0 = 中性，1 = 已连接）。
  double get tint => _tint.value;

  /// 测试用（1.20.1）：弧线终点（1.21.0 换节点不再滑动：旧弧淡出期间已是新终点）。
  MuseGeoPoint? get endPoint => _to;

  /// 测试用（1.21.0）：终点（实心点 + 定位环）此刻是否画出（新弧画到尾段之后）。
  bool get endShown => _swap.value <= 0 && museRouteTailAlpha(_arcT) > 0;

  /// 测试用（1.23.0 N22）：弧线自己的进度（0 = 还没起笔）。
  double get arcProgress => _arcT;

  /// 测试用（1.23.0 N22）：取景是否在动（第二拍）。
  bool get reframing => _view.isAnimating;

  /// 测试用（1.21.0）：是否正在淡出旧弧 / 播到达涟漪。
  bool get swapping => _swap.isAnimating;
  bool get landing => _land.isAnimating;

  /// 测试用（1.20.1）：弧线此刻的整体透明度（断开淡出中 < 1，没有弧线为 0）。
  double get arcOpacity => _arc.value <= 0 ? 0 : 1 - MuseRouteMotion.curve.transform(_out.value);

  /// 测试用（1.20.1）：此刻画的底图点阵层（过渡中为交叉淡化的两档；静止时一层）。
  List<MuseDotLayer> dotLayersNow() {
    final size = _viewSize;
    final v = _viewNow();
    final dots = _dots;
    if (size == null || v == null || dots == null) return const [];
    final share = widget.look?.dotShare ?? MuseDesk.dotRadiusShare;
    return _view.isAnimating
        ? museDotLayers(dots, v, size, share, kFrom: _kFrom, kTo: _kTo, t: MuseRouteMotion.curve.transform(_view.value))
        : museDotLayers(dots, v, size, share);
  }

  @override
  void initState() {
    super.initState();
    _shapes = museWorldShapesLoaded;
    if (_shapes == null) {
      museLoadWorldShapes().then((d) {
        if (mounted && d != null) setState(() => _shapes = d);
      });
    }
    _dots = widget.dots ?? _dotsLoaded;
    if (_dots == null) {
      museLoadWorldDots().then((d) {
        if (mounted && d != null) {
          setState(() {
            _dots = d;
            // the first frame had no dots to frame on: take the right view at once (no transition)
            _viewTo = null;
          });
        }
      });
    }
    _out.addStatusListener((s) {
      if (s == AnimationStatus.completed) {
        _arc.value = 0;
        _out.value = 0;
      }
    });
    _arc.addStatusListener((s) {
      if (s == AnimationStatus.completed && _level == MuseMotionLevel.standard && widget.connected && !_instant) {
        _land.forward(from: 0);
        // 1.23.0 N6：连接成功的触感落在落地涟漪开始的这一帧（换节点重画不振）
        if (_hapticOnLand) museHaptic(MuseHaptic.connected);
      }
      if (s == AnimationStatus.completed || s == AnimationStatus.dismissed) _hapticOnLand = false;
    });
    _swap.addStatusListener((s) {
      if (s == AnimationStatus.completed) {
        _swap.value = 0;
        _from = _to;
        if (!widget.connected) return;
        _drawArc(redraw: true);
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _level = museMotionLevel(context);
    if (!_started) {
      _started = true;
      _to = _from = widget.exit.city?.point;
      if (widget.connected && widget.exit.known) _reveal();
      _retarget();
    } else if (_instant) {
      _finishAll();
    }
  }

  @override
  void didUpdateWidget(MuseRouteMap old) {
    super.didUpdateWidget(old);
    if (widget.dots != null && widget.dots != old.dots) _dots = widget.dots;
    _retarget();
    if (widget.connected != old.connected ||
        widget.highlightRegion != old.highlightRegion ||
        widget.exit.city?.point != old.exit.city?.point ||
        widget.fit != old.fit ||
        widget.centerLon != old.centerLon) {
      _reframe();
    }
    if (widget.connected != old.connected) {
      final target = widget.connected ? 1.0 : 0.0;
      if (_instant) {
        _tint.value = target;
      } else {
        _tint.duration = museScaleDuration(_level, MuseMotion.fast);
        _tint.animateTo(target, curve: MuseMotion.curve);
      }
    }
    final city = widget.exit.city?.point;
    if (!widget.connected || city == null) {
      _land.stop();
      _land.value = 0;
      if (_swap.isAnimating) {
        _swap.stop();
        _swap.value = 0;
        _from = _to;
      }
      final wasShown = old.connected && old.exit.known && _arc.value > 0;
      if (wasShown && !_instant && !widget.connected) {
        // 1.20.1 M5: the arc fades out with the reframe; the end stays where it was meanwhile
        _slide.stop();
        _from = _to = _current();
        _out.duration = museScaleDuration(_level, MuseRouteMotion.sync);
        _out.forward(from: 0);
        return;
      }
      if (_out.isAnimating) return;
      _arc.value = 0;
      _slide.stop();
      _from = _to = city;
      return;
    }
    if (_out.isAnimating || _out.value > 0) {
      _out.stop();
      _out.value = 0;
      _arc.value = 0;
    }
    final wasShown = old.connected && old.exit.known;
    if (!wasShown) {
      _from = _to = city;
      _reveal(connecting: old.connected != widget.connected);
    } else if (city != _to) {
      // 1.21.0 方向 B：不再把终点横跨地图滑过去——旧弧变暗淡出 150ms，新弧 450ms 重画，再落地一次。
      // 同一城市（只换了节点名）坐标不变，走不到这里：只换文字不重画。精简 / 关闭档直接画终态。
      _land.stop();
      _land.value = 0;
      _slide.value = 1;
      if (_instant || _level != MuseMotionLevel.standard) {
        _swap.stop();
        _swap.value = 0;
        _arc.stop();
        _from = _to = city;
        _arc.value = 1;
      } else if (_swap.isAnimating) {
        _to = city; // 旧弧照常淡完，新弧画到最新的终点
      } else if (_arc.value <= 0) {
        _from = _to = city;
        _drawArc(redraw: true);
      } else {
        _arc.stop();
        _from = _to;
        _to = city;
        _swap.forward(from: 0);
      }
    }
  }

  /// 1.23.0 N6：这次画弧是不是「刚连上」（落地时振一下）
  bool _hapticOnLand = false;

  /// [connecting]：刚从未连接变成已连接（不是打开首页时已经连着）——落地那一帧振一下。
  void _reveal({bool connecting = false}) {
    _land.value = 0;
    _swap.value = 0;
    _slide.value = 1;
    // 1.21.0：精简档 / 关闭档直接画终态（不画彗星头、不画涟漪）
    if (_instant || _level != MuseMotionLevel.standard) {
      _arc.value = 1;
      // 触感不是动效：精简 / 关闭档也振（首页不在前台时不振）
      if (connecting && TickerMode.valuesOf(context).enabled) museHaptic(MuseHaptic.connected);
      return;
    }
    _drawArc();
    // 放在 forward(from: 0) 之后：归零那一下的 dismissed 会清掉标记
    _hapticOnLand = connecting;
  }

  void _finishAll() {
    _land.stop();
    _land.value = 0;
    if (_swap.isAnimating) {
      _swap.stop();
      _swap.value = 0;
      _from = _to;
      _arc.value = widget.connected ? 1 : 0;
    }
    if (_arc.isAnimating) _arc.value = 1;
    if (_slide.isAnimating) _slide.value = 1;
    if (_tint.isAnimating) _tint.value = widget.connected ? 1 : 0;
    if (_hl.isAnimating) _hl.value = 1;
    if (_view.isAnimating) _view.value = 1;
    if (_out.isAnimating) _out.value = 1;
  }

  /// 此刻画弧线的终点：旧弧淡出期间是旧终点 [_from]，其余是 [_to]（1.21.0 起不再滑动）。
  MuseGeoPoint? _current() {
    if (_swap.value > 0 && _from != null) return _from;
    return _to;
  }

  @override
  void dispose() {
    _out.dispose();
    _arc.dispose();
    _land.dispose();
    _swap.dispose();
    _slide.dispose();
    _tint.dispose();
    _hl.dispose();
    _view.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final exit = widget.exit;
    final shown = widget.connected && exit.known;
    final delay = widget.delayMs ?? 0;
    final caption = !widget.connected
        ? (widget.connecting ? '连接中…' : '未连接')
        : exit.known
        ? '${widget.home.name} → ${exit.city!.name} · ${exit.source.label}${delay > 0 ? ' · $delay ms' : ''}'
        : '出口位置未知';
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0;
    return Semantics(
      // 1.35.2 第二批 #6：读屏先说这是「线路地图」，延迟念「毫秒」
      label: museZh(widget.connected && exit.known
          ? '线路地图：${widget.home.name} 到 ${exit.city!.name}（${exit.source.label}）${delay > 0 ? '，延迟 $delay 毫秒' : ''}'
          : '线路地图：$caption'),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1.19.2: as wide as the card (was centred at its aspect ratio under the height cap, which left
          // wide blank margins on a computer window); a flatter map shows less latitude instead
          LayoutBuilder(
            builder: (context, c) {
              final w = c.maxWidth.isFinite ? c.maxWidth : 0.0;
              final h = widget.height ?? museRouteMapHeight(w, widget.aspectRatio, widget.maxHeight);
              // 1.35.0：横向拖动平移（只在拖动时逐帧重画路径，松手后回到预渲染图）
              return GestureDetector(
                key: const ValueKey('muse_route_map_pan'),
                behavior: HitTestBehavior.opaque,
                onHorizontalDragStart: _shapes == null ? null : (_) => setState(() => _dragging = true),
                onHorizontalDragUpdate: _shapes == null || w <= 0
                    ? null
                    : (d) => setState(() => _pan = museWrapLon(_pan - d.delta.dx / w * (_viewTo?.span ?? 360), center: 0)),
                onHorizontalDragEnd: _shapes == null ? null : (_) => setState(() => _dragging = false),
                onHorizontalDragCancel: _shapes == null ? null : () => setState(() => _dragging = false),
                child: SizedBox(
                key: const ValueKey('muse_route_map_box'),
                width: w,
                height: h,
                child: Builder(
                  builder: (context) {
                    final size = Size(w, h);
                    final dots = _dots;
                    // 1.20.0: a new size (window resized, first layout) takes its view at once; a new
                    // node / connection state moves to it in [_reframe]
                    if (_viewTo == null || _viewSize != size) {
                      _viewSize = size;
                      _viewFrom = _viewTo = _targetView(size);
                      _kFrom = _kTo = _strideFor(_viewTo!, size);
                      _view.value = 1;
                    }
                    final dotColor = widget.dotColor ?? museDotColor(scheme);
                    final share = widget.look?.dotShare ?? MuseDesk.dotRadiusShare;
                    final bg = widget.surface ?? MuseSurfaceScope.of(context).color(scheme);
                    return AnimatedBuilder(
                      animation: _view,
                      builder: (context, _) {
                        final view = _viewNow() ?? MuseMapView.full;
                        // during a reframe the dots are drawn straight (one draw call per frame); at rest
                        // they are the one pre-rendered image of the final view
                        final moving = _view.isAnimating;
                        // 1.35.0：有国家轮廓时画实心国家（静止一张图、拖动 / 取景过渡中直接画路径）
                        final shapes = _shapes;
                        final world = museWorldColors(scheme, bg, dotColor);
                        final img = shapes != null || dots == null || size.isEmpty || moving
                            ? null
                            : museDotMapImage(dots, size, dpr, dotColor, view: view, share: share);
                        final Widget? base = shapes != null && !size.isEmpty
                            ? (moving || _dragging
                                  ? CustomPaint(key: const ValueKey('muse_world_moving'), painter: MuseWorldPainter(shapes: shapes, view: view, colors: world))
                                  : CustomPaint(key: const ValueKey('muse_world_base'), painter: _ImagePainter(museWorldImage(shapes, size, dpr, world, view))))
                            : img != null
                            ? CustomPaint(key: const ValueKey('muse_route_base'), painter: _ImagePainter(img))
                            : dots != null && moving
                            ? CustomPaint(
                                key: const ValueKey('muse_route_base_moving'),
                                painter: _DotsPainter(
                                  dots: dots,
                                  view: view,
                                  color: dotColor,
                                  share: share,
                                  kFrom: _kFrom,
                                  kTo: _kTo,
                                  t: MuseRouteMotion.curve.transform(_view.value),
                                ),
                              )
                            : null;
                        return Stack(
                          fit: StackFit.expand,
                          children: [
                            if (base != null)
                              RepaintBoundary(
                                child: widget.baseMask == null
                                    ? base
                                    : ShaderMask(
                                        blendMode: BlendMode.dstIn,
                                        shaderCallback: widget.baseMask!.createShader,
                                        child: base,
                                      ),
                              ),
                            // 1.20.1 B: the end dots' card-colour rings only clear the grey base dots — drawn
                            // under the lit country (they used to wipe a small country's last dots)
                            if (widget.look != null && widget.look!.ring > 0)
                              CustomPaint(
                                key: const ValueKey('muse_route_end_ring'),
                                painter: _EndRingPainter(
                                  state: this,
                                  home: widget.home.point,
                                  shown: shown,
                                  view: view,
                                  look: widget.look!,
                                  bg: bg,
                                ),
                              ),
                            if ((dots != null || shapes != null) && widget.highlightRegion != null)
                              CustomPaint(
                                key: const ValueKey('muse_route_highlight'),
                                painter: _HighlightPainter(
                                  state: this,
                                  dots: dots,
                                  shapes: shapes,
                                  view: view,
                                  color: museLinkedColor(
                                    scheme,
                                    bg,
                                    ratio: widget.look == null ? 3 : MuseHomeA.highlightContrast,
                                  ),
                                  look: widget.look,
                                ),
                              ),
                            CustomPaint(
                              key: const ValueKey('muse_route_arc'),
                              painter: _ArcPainter(
                                state: this,
                                home: widget.home.point,
                                shown: shown,
                                view: view,
                                fade: _level == MuseMotionLevel.reduced,
                                color: museLinkedColor(scheme, bg),
                                homeColor: museRouteIdleColor(scheme),
                                shares: widget.shares,
                                shareColors: museRouteKindColors(scheme),
                                glow: !widget.fit,
                                look: widget.look,
                                bg: bg,
                              ),
                            ),
                            // 1.19.1 A3: the city names on the map (the exit fades in with the arc's tail)
                            if (!size.isEmpty && widget.showLabels) ..._labels(context, size, view, shown, bg),
                          ],
                        );
                      },
                    );
                  },
                ),
              ),
              );
            },
          ),
          if (widget.showCaption) ...[
          const SizedBox(height: 6),
          Text(
            caption,
            key: const ValueKey('muse_route_caption'),
            textAlign: TextAlign.center,
            // 1.19.1 A3: 13 on a computer window (was the 12 bodySmall, which a phone keeps so its
            // layout stays exactly as in 1.19.0)
            style: widget.maxHeight != null
                ? MuseTextLevel.footnote.style(context, color: scheme.onSurfaceVariant)
                : Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
          ],
        ],
      ),
    );
  }

  /// 1.19.1 A3: 本机 and exit names beside their dots — 13 / w600 with a halo in the card's colour
  /// so the dot grid never runs through the letters; the exit name in the 已连接 colour. The names sit
  /// on the far sides of the two dots (they are often close together).
  /// 1.19.2: the exit name sits where the arc ends (the wrapped longitude — 洛杉矶 used to land left of
  /// the map), measured and kept wholly inside the map: flipped inward at an edge, never wrapped.
  List<Widget> _labels(BuildContext context, Size size, MuseMapView view, bool shown, Color bg) {
    final scheme = Theme.of(context).colorScheme;
    final scaler = MediaQuery.textScalerOf(context);
    final h = museProject(widget.home.point.lat, widget.home.point.lon, size, view: view);
    final look = widget.look;
    final style = look == null
        ? MuseTextLevel.footnote.style(context, weight: FontWeight.w600)
        : TextStyle(fontSize: look.labelSize, height: 1.2, fontWeight: look.labelWeight, color: scheme.onSurface);
    Size measure(String text) {
      final tp = TextPainter(
        text: TextSpan(text: museZh(text), style: style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final s = Size(tp.width + MuseDesk.mapLabelHalo, tp.height);
      tp.dispose();
      return s;
    }

    Widget label(String text, Color color, Key key) {
      final st = style.copyWith(color: color);
      return Stack(
        key: key,
        children: [
          Text(
            text,
            maxLines: 1,
            softWrap: false,
            style: st.copyWith(
              foreground: Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = MuseDesk.mapLabelHalo
                ..strokeJoin = StrokeJoin.round
                ..color = bg,
            ),
          ),
          Text(text, maxLines: 1, softWrap: false, style: st),
        ],
      );
    }

    Widget place(Offset p, Size box, {required bool before, required bool above, required Widget child}) {
      final o = museLabelOffset(p, box, size, before: before, above: above);
      return Positioned(
        left: o.dx,
        top: o.dy,
        width: box.width,
        height: box.height,
        child: IgnorePointer(child: child),
      );
    }

    final exitName = widget.exit.city?.name;
    final homeBox = measure(widget.home.name);
    final exitBox = exitName == null ? Size.zero : measure(exitName);
    final exitColor = museLinkedColor(scheme, bg, ratio: 4.5);
    return [
      AnimatedBuilder(
        animation: Listenable.merge([_arc, _slide]),
        builder: (context, _) {
          final end = shown ? _current() : null;
          final e = end == null ? null : museProject(end.lat, end.lon, size, view: view);
          // the home name on the side away from the exit
          final before = e == null ? h.dx > size.width * 0.25 : e.dx >= h.dx;
          return Stack(
            fit: StackFit.expand,
            children: [
              place(
                h,
                homeBox,
                before: before,
                // 1.20.0 (连接卡): the home name above its dot, clear of the node row under the map
                above: widget.fit,
                child: label(
                  widget.home.name,
                  widget.labelColor ?? scheme.onSurface,
                  const ValueKey('muse_route_label_home'),
                ),
              ),
              // 1.20.0 (连接卡): no exit city name — the country is lit and the node row names it; the
              // name would sit on the country's outline
              if (e != null && exitName != null && _arcT > 0 && !widget.fit)
                place(
                  e,
                  exitBox,
                  before: e.dx < h.dx,
                  above: true,
                  child: Opacity(
                    opacity: _level == MuseMotionLevel.reduced ? _arcT : museRouteTailAlpha(_arcT),
                    child: label(exitName, exitColor, const ValueKey('muse_route_label_exit')),
                  ),
                ),
            ],
          );
        },
      ),
    ];
  }
}

/// 1.35.0 实心世界地图的颜色：陆地 = 点阵色（正文色淡）；国界 = 地图底色（细缝）；出口国 = 绿。
MuseWorldColors museWorldColors(ColorScheme s, Color bg, Color dot) =>
    MuseWorldColors(land: Color.alphaBlend(dot, bg), border: bg, lit: MusePalette.green);

/// 1.19.2: the map's height for a card [width] wide — width / [aspectRatio], no more than [maxHeight]
/// (computer windows); the map always spans the full width.
double museRouteMapHeight(double width, double aspectRatio, double? maxHeight) {
  final h = width / aspectRatio;
  return maxHeight == null ? h : math.min(h, maxHeight);
}

/// 1.19.2 「已连接色」：主色；与底色 [bg] 的对比度不足 [ratio]（图形 3:1，文字 4.5:1）时向前景色（onSurface）
/// 逐步混合直到够（如藤黄、松花这类浅主色在浅色卡片上）。
Color museLinkedColor(ColorScheme s, Color bg, {double ratio = 3}) {
  var c = s.primary;
  for (var k = 1; k <= 10 && museContrast(c, bg) < ratio; k++) {
    c = Color.lerp(s.primary, s.onSurface, k / 10)!;
  }
  return c;
}

/// 1.19.2: 未连接 / 连接中时起点的中性色。
Color museRouteIdleColor(ColorScheme s) => s.onSurfaceVariant;


/// 1.19.1 A1: [child] no taller than [maxHeight] (centred, keeping its aspect ratio); null = as is.
Widget museCapHeight(double? maxHeight, Widget child) => maxHeight == null
    ? child
    : Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: child,
        ),
      );

/// 1.19.1 A2: the dot grid's colour — onSurface at 32 % on a light card, 24 % on a dark one (16 %
/// before, which nearly vanished on a light screen).
Color museDotColor(ColorScheme s) =>
    s.onSurface.withValues(alpha: s.brightness == Brightness.dark ? MuseDesk.dotAlphaDark : MuseDesk.dotAlphaLight);

/// 1.19.1 A1: the map's height cap on a window of [window] — ≤ 260 and ≤ 32 % of the window's
/// height, never under 160; null on a phone-sized window (unchanged there).
double? museRouteMapMaxHeight(Size window) {
  if (window.width <= MuseBreak.mobile) return null;
  return math.max(MuseDesk.mapMinHeight, math.min(MuseDesk.mapMaxHeight, window.height * MuseDesk.mapWindowShare));
}
