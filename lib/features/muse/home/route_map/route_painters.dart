// 穿云 1.35.2 #8 - 弧线图画笔与取景外观（自 muse_route_map.dart 拆出，行为不变）。
// Part of 穿云 (GPLv3).

part of 'muse_route_map.dart';

class _ImagePainter extends CustomPainter {
  _ImagePainter(this.image);

  final ui.Image image;

  @override
  void paint(Canvas canvas, Size size) {
    final src = Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble());
    canvas.drawImageRect(image, src, Offset.zero & size, Paint()..filterQuality = FilterQuality.medium);
  }

  @override
  bool shouldRepaint(_ImagePainter old) => old.image != image;
}

class _ArcPainter extends CustomPainter {
  _ArcPainter({
    required this.state,
    required this.home,
    required this.shown,
    required this.fade,
    required this.color,
    required this.homeColor,
    this.view = MuseMapView.full,
    this.shares = const [],
    this.shareColors = const {},
    this.glow = true,
    this.look,
    this.bg,
  }) : super(repaint: Listenable.merge([state._arc, state._land, state._swap, state._slide, state._tint, state._out]));

  /// 1.20.0: the card's finer look (null = the 1.19 route card)
  final MuseMapLook? look;
  final Color? bg;

  final MuseRouteMapState state;
  final MuseGeoPoint home;
  final bool shown;
  final bool fade;

  /// 1.19.2: the 已连接 colour (arc, both ends while connected)
  final Color color;

  /// 1.19.2: the 本机 dot while not connected (neutral)
  final Color homeColor;
  final MuseMapView view;
  final List<(MuseRouteKind, double)> shares;
  final Map<MuseRouteKind, Color> shareColors;

  /// 1.20.0：取景模式下终点不画光晕、端点缩小，不盖住高亮的国家
  final bool glow;

  Offset _p(MuseGeoPoint g, Size size, {bool wrap = false}) => museProject(g.lat, g.lon, size, wrap: wrap, view: view);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final h = _p(home, size, wrap: true);
    // 1.19.2: neutral → 已连接 colour in one short step when the connection comes up (and back)
    final t = state._tint.value;
    final homeC = Color.lerp(homeColor.withValues(alpha: 0.8), look?.arcFromNeutral ?? false ? homeColor : color, t)!;
    canvas.drawCircle(h, look?.homeR ?? 3.5, Paint()..color = homeC);
    final end = state._current();
    final fading = state._out.value > 0;
    if ((!shown && !fading) || end == null) {
      canvas.restore();
      return;
    }
    final arcV = state._arcT;
    if (arcV <= 0) {
      canvas.restore();
      return;
    }
    var pts = museGreatCircle(home, end);
    // 1.20.0：换了中央经线时把整条弧平移到视窗经度区间
    final shift = museWrapLon(pts.first.lon, center: view.center) - pts.first.lon;
    if (shift != 0) pts = [for (final p in pts) MuseGeoPoint(p.lat, p.lon + shift)];
    // 1.21.0 方向 B：弧高按距离 3 档——屏幕上把弧线中段沿弦线法向（朝上）再抬一点
    final screen = [for (final p in pts) _p(p, size)];
    final chord = screen.last - screen.first;
    final chordLen = chord.distance;
    if (chordLen > 0) {
      final tier = museArcLiftTier(museGeoDistanceKm(home, end));
      var n = Offset(-chord.dy / chordLen, chord.dx / chordLen);
      if (n.dy > 0) n = -n;
      final lift = math.min(museArcLiftShares[tier] * chordLen, size.height * 0.18);
      for (var i = 1; i < screen.length - 1; i++) {
        final t = i / (screen.length - 1);
        screen[i] = screen[i] + n * (lift * 4 * t * (1 - t));
      }
    }
    final path = Path();
    for (var i = 0; i < screen.length; i++) {
      final o = screen[i];
      i == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
    }
    final metric = path.computeMetrics().firstOrNull;
    if (metric == null) {
      canvas.restore();
      return;
    }
    final swapping = state._swap.value > 0;
    final progress = fade ? 1.0 : MuseRouteMotion.arcCurve.transform(arcV);
    // 换节点：旧弧先压暗到 55%，再随 [_swap] 淡出
    final swapAlpha = swapping ? 0.55 * (1 - state._swap.value) : 1.0;
    final alpha = (fade ? arcV : 1.0) * (1 - MuseRouteMotion.curve.transform(state._out.value)) * swapAlpha;
    final core = look?.arcWidth ?? 2.0;
    Paint layer(double width, double a) {
      final paint = Paint()
        ..color = color.withValues(alpha: a * alpha)
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round;
      if (look?.arcFromNeutral ?? false) {
        paint.shader = ui.Gradient.linear(screen.first, screen.last, [
          homeColor.withValues(alpha: 0.55 * a * alpha),
          color.withValues(alpha: a * alpha),
        ]);
      }
      return paint;
    }

    // 1.35.0：一条虚线（设计规格 §3.1，参考图的虚线弧线），不再三层柔光
    final layers = [layer(core * MuseRouteMotion.dashWidth, 0.95)];
    final drawnTo = metric.length * progress;
    final drawn = Path();
    for (var at = 0.0; at < drawnTo; at += MuseRouteMotion.dash + MuseRouteMotion.dashGap) {
      drawn.addPath(metric.extractPath(at, math.min(drawnTo, at + MuseRouteMotion.dash)), Offset.zero);
    }
    final shifts = [-size.width * 360 / view.span, 0.0, size.width * 360 / view.span];
    // 1.19.2: an arc that runs past the map's east / west edge comes back in on the other side
    for (final dx in shifts) {
      final p = dx == 0 ? drawn : drawn.shift(Offset(dx, 0));
      for (final l in layers) {
        canvas.drawPath(p, l);
      }
    }
    // 彗星头：画出过程中线头一段由透明到白芯，画完即消失（取代 1.20 的「光点再跑一趟」）
    if (!fade && !swapping && state._arc.isAnimating && progress > 0 && progress < 1) {
      final headAt = metric.length * progress;
      final tailAt = math.max(0.0, headAt - metric.length * MuseRouteMotion.comet);
      final head = metric.getTangentForOffset(headAt)?.position;
      final tailP = metric.getTangentForOffset(tailAt)?.position;
      if (head != null && tailP != null && head != tailP) {
        final comet = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = core * 1.6
          ..strokeCap = StrokeCap.round
          ..shader = ui.Gradient.linear(tailP, head, [
            color.withValues(alpha: 0),
            Color.lerp(color, MusePalette.white, 0.7)!.withValues(alpha: alpha),
          ]);
        final seg = metric.extractPath(tailAt, headAt);
        for (final dx in shifts) {
          canvas.drawPath(dx == 0 ? seg : seg.shift(Offset(dx, 0)), comet);
        }
      }
    }
    // 1.19.1：分类线与终点随弧线尾段淡入（精简档整体已在淡入，不再叠加）
    final tail = fade ? alpha : alpha * museRouteTailAlpha(arcV);
    if (tail > 0 && shares.isNotEmpty && !swapping) {
      for (final dx in shifts) {
        canvas.save();
        canvas.translate(dx, 0);
        _paintShares(canvas, size, pts, tail);
        canvas.restore();
      }
    }
    if (tail > 0) {
      final e = _p(pts.last, size, wrap: true);
      if (glow) canvas.drawCircle(e, 7, Paint()..color = color.withValues(alpha: 0.18 * tail));
      canvas.drawCircle(e, look?.endR ?? (glow ? 3.5 : 2.5), Paint()..color = color.withValues(alpha: tail));
      final landing = state._land.isAnimating && !swapping;
      final landT = landing ? state._land.value : 1.0;
      // 虚线定位环：静止时保持（静态，不转）；落地时从 1.3 倍缩回 1.0
      final settle = Curves.easeOutCubic.transform((landT / 0.4).clamp(0.0, 1.0));
      final ringR = MuseRouteMotion.ringRadius * (1 + 0.3 * (1 - settle));
      final ring = Paint()
        ..color = color.withValues(alpha: 0.9 * tail * (landing ? settle : 1.0))
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2;
      const step = 2 * math.pi / MuseRouteMotion.ringDashes;
      for (var i = 0; i < MuseRouteMotion.ringDashes; i++) {
        canvas.drawArc(Rect.fromCircle(center: e, radius: ringR), i * step - math.pi / 2, step * 0.6, false, ring);
      }
      // 到达涟漪：一次性扩散，透明度 0.55 → 0
      if (landing && landT > 0 && landT < 1) {
        final k = Curves.easeOutExpo.transform(landT);
        final r = ui.lerpDouble(MuseRouteMotion.rippleFrom, MuseRouteMotion.rippleTo, k)!;
        canvas.drawCircle(
          e,
          r,
          Paint()
            ..color = color.withValues(alpha: MuseRouteMotion.rippleAlpha * (1 - landT) * tail)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5,
        );
      }
    }
    canvas.restore();
  }

  /// 分类线：走代理的类别画成主弧线两侧微微鼓起的细弧，直连画成本机周围的一圈；线宽随占比。
  void _paintShares(Canvas canvas, Size size, List<MuseGeoPoint> pts, double alpha) {
    final screen = [for (final p in pts) _p(p, size)];
    final h = screen.first;
    var side = 0;
    for (final (kind, share) in shares) {
      final w = museRouteShareWidth(share);
      final c = (shareColors[kind] ?? color).withValues(alpha: 0.75 * alpha);
      final paint = Paint()
        ..color = c
        ..style = PaintingStyle.stroke
        ..strokeWidth = w
        ..strokeCap = StrokeCap.round;
      if (kind == MuseRouteKind.direct) {
        canvas.drawCircle(h, 6 + w / 2, paint);
        continue;
      }
      // 交替放在两侧，越往后离主弧越远
      side++;
      final offset = (side.isOdd ? 1 : -1) * (4.0 + 3.0 * ((side - 1) ~/ 2));
      final path = Path();
      for (var i = 0; i < screen.length; i++) {
        final t = i / (screen.length - 1);
        final a = screen[i == 0 ? 0 : i - 1];
        final b = screen[i == screen.length - 1 ? i : i + 1];
        final d = b - a;
        final len = d.distance;
        final n = len == 0 ? Offset.zero : Offset(-d.dy / len, d.dx / len);
        // 两端贴住起止点，中间离开主弧
        final o = screen[i] + n * (offset * 4 * t * (1 - t));
        i == 0 ? path.moveTo(o.dx, o.dy) : path.lineTo(o.dx, o.dy);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(_ArcPainter old) =>
      old.shares != shares ||
      old.shown != shown ||
      old.home != home ||
      old.fade != fade ||
      old.view != view ||
      old.color != color ||
      old.homeColor != homeColor;
}

/// 分类线线宽：占比 0–1 → 1–6 逻辑像素。
double museRouteShareWidth(double share) => 1.0 + 5.0 * share.clamp(0.0, 1.0);

/// 各类分类线的颜色（跟随当前配色）。
Map<MuseRouteKind, Color> museRouteKindColors(ColorScheme s) => {
  MuseRouteKind.ai: s.tertiary,
  MuseRouteKind.video: s.secondary,
  MuseRouteKind.dev: s.error.withValues(alpha: 0.9),
  MuseRouteKind.direct: s.onSurfaceVariant,
};


/// 1.20.0：连接卡上地图的细节取值——点更细更匀、弧线更细、端点带底色描边、本机名更轻；取景的留白比例。
class MuseMapLook {
  const MuseMapLook({
    this.dotShare = MuseDesk.dotRadiusShare,
    this.highlightScale = 1.0,
    this.arcWidth = 2,
    this.homeR = 3.5,
    this.endR = 2.5,
    this.ring = 0,
    this.labelSize = MuseHomeA.mapLabel, // 1.40.0 全局去小字：13 → 14
    this.labelWeight = FontWeight.w600,
    this.arcFromNeutral = false,
    this.fitTop = 0.24,
    this.fitFill = 0.48,
    this.fitMinSpan = 100,
  });

  /// 方向 A 连接卡（数值在 [MuseHomeA]）
  static const card = MuseMapLook(
    dotShare: MuseHomeA.dotShare,
    highlightScale: MuseHomeA.highlightScale,
    arcWidth: MuseHomeA.arcWidth,
    homeR: MuseHomeA.endDot,
    endR: MuseHomeA.endDot,
    ring: MuseHomeA.endRing,
    labelWeight: FontWeight.w400,
    arcFromNeutral: true,
    fitTop: MuseHomeA.fitTop,
    fitFill: MuseHomeA.fitFill,
    fitMinSpan: MuseHomeA.fitMinSpan,
  );

  /// 点半径 = 格距 × [dotShare]
  final double dotShare;

  /// 高亮国家点相对底图点的半径倍数
  final double highlightScale;
  final double arcWidth;
  final double homeR;
  final double endR;

  /// 端点外一圈卡片底色（把端点从高亮点阵里剥出来）
  final double ring;
  final double labelSize;
  final FontWeight labelWeight;

  /// 弧线从本机端的中性色渐变到目的地端的已连接色
  final bool arcFromNeutral;

  /// 取景：内容最北端放在地图高度的 [fitTop] 处，内容纬度跨度不超过地图高度的 [fitFill]，经度跨度至少 [fitMinSpan]°
  final double fitTop;
  final double fitFill;
  final double fitMinSpan;
}

final _regionCellsCache = <String, List<int>>{};

/// 1.20.0：国家 [region] 在点阵上的格序号；表里没有时取 [near] 附近 [MuseHomeA.nearCityDeg]° 内的陆地格
/// （结果按国家 + 城市缓存）。1.20.1 起表来自 1:50m，香港、新加坡、澳门、卡塔尔等也有格；[near] 应是该地区自己的
/// 代表城市（[museCityForRegion]），不能用当前节点的城市（淡出旧国家时曾用新节点的城市）。
List<int> museRegionCells(MuseWorldDots dots, String region, {MuseGeoPoint? near}) {
  final hit = museDotCountryCells[region.toUpperCase()];
  if (hit != null && hit.isNotEmpty) return hit;
  if (near == null) return const [];
  final key = '${identityHashCode(dots)}:${region.toUpperCase()}:${near.lat}:${near.lon}';
  final cached = _regionCellsCache[key];
  if (cached != null) return cached;
  const d = MuseHomeA.nearCityDeg;
  final out = <int>[];
  for (var r = 0; r < dots.height; r++) {
    for (var c = 0; c < dots.width; c++) {
      if (!dots.isLand(r, c)) continue;
      final p = dots.cellCenter(r, c);
      if ((p.lat - near.lat).abs() <= d && (museWrapLon(p.lon, center: near.lon) - near.lon).abs() <= d) {
        out.add(r * dots.width + c);
      }
    }
  }
  if (_regionCellsCache.length > 16) _regionCellsCache.clear();
  return _regionCellsCache[key] = out;
}

/// 1.20.1：细网格表里的一个点（打包格式见 route_countries.dart）。
MuseGeoPoint museUnpackFine(int v) => MuseGeoPoint((v ~/ 4096 - 720) / 8, (v % 4096 - 1440) / 8);

/// 1.20.1：细网格的格距（度），与 [museDotCountryFine] 的各级一一对应。
const museFineSteps = [0.5, 0.25];

/// 1.20.1：取景用的国家位置——底图格中心；底图格不到 [MuseHomeA.hlMinDots] 个的小国再加上 0.5° 细网格的点
/// （真实轮廓），都没有时是代表城市本身。
List<MuseGeoPoint> museRegionPoints(MuseWorldDots dots, String region, {MuseGeoPoint? near}) {
  final code = region.toUpperCase();
  final cells = museRegionCells(dots, code, near: near);
  final out = [for (final i in cells) dots.cellCenter(i ~/ dots.width, i % dots.width)];
  if (out.length < MuseHomeA.hlMinDots) {
    final fine = museDotCountryFine[code];
    if (fine != null) {
      for (final lv in fine) {
        if (lv.isEmpty) continue;
        out.addAll(lv.map(museUnpackFine));
        break;
      }
    }
  }
  if (out.isEmpty && near != null) out.add(near);
  return out;
}
