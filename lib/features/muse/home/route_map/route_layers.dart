// 穿云 1.35.2 #8 - 弧线图高亮与点阵分层（自 muse_route_map.dart 拆出，行为不变）。
// Part of 穿云 (GPLv3).

part of 'muse_route_map.dart';

/// 1.20.1：一层高亮点（屏幕坐标）与它们的半径。
class MuseHighlightLayer {
  const MuseHighlightLayer(this.points, this.radius);

  final List<Offset> points;
  final double radius;
}

bool _inMap(Offset o, Size size, double r) => o.dx >= -r && o.dx <= size.width + r && o.dy >= -r && o.dy <= size.height + r;

/// 1.20.1：节点所在国家 [region] 在 [view] / [size] 下要点亮的点——
/// 1. 永不抽稀：国家的每个底图格都画（原来跟底图一起隔点画，荷兰 4 个点只剩 1 个）；
/// 2. 底图格看得见的不到 [MuseHomeA.hlMinDots] 个时，改用 1:50m 细网格里点数够的最粗一级（真实轮廓，点更细）；
/// 3. 屏幕上仍不到 [MuseHomeA.hlMinDots] 个点或外接框小于 [MuseHomeA.hlMinPx] 像素（新加坡、香港、澳门）时，
///    再点亮出口城市（该地区自己的代表城市 [city]）[MuseHomeA.hlNearPx] 像素内的底图陆地格。
/// 半径随格距连续变化（不再随抽稀档位跳）。
List<MuseHighlightLayer> museHighlightLayers(
  MuseWorldDots dots,
  String region,
  MuseMapView view,
  Size size, {
  MuseMapLook? look,
  MuseGeoPoint? city,
}) {
  if (size.isEmpty) return const [];
  final code = region.toUpperCase();
  final share = look?.dotShare ?? MuseDesk.dotRadiusShare;
  final cell = size.width / view.span * dots.step;
  final r = math.max(
    museDotRadius(cell, 1, share) * (look?.highlightScale ?? MuseHomeA.highlightScale),
    look == null ? 0.0 : cell * MuseHomeA.highlightShare,
  );
  Offset proj(MuseGeoPoint p) => museProject(p.lat, p.lon, size, view: view);
  final cells = museDotCountryCells[code] ?? const <int>[];
  final coarse = <Offset>[];
  final taken = <int>{};
  for (final i in cells) {
    final o = proj(dots.cellCenter(i ~/ dots.width, i % dots.width));
    if (_inMap(o, size, r)) {
      coarse.add(o);
      taken.add(i);
    }
  }
  final layers = <MuseHighlightLayer>[];
  var shown = coarse;
  var shownR = r;
  if (coarse.length < MuseHomeA.hlMinDots) {
    final fine = museDotCountryFine[code];
    if (fine != null) {
      List<Offset>? best;
      var bestR = r;
      for (var lv = 0; lv < fine.length && lv < museFineSteps.length; lv++) {
        final pts = [for (final v in fine[lv]) proj(museUnpackFine(v))].where((o) => _inMap(o, size, r)).toList();
        if (pts.isEmpty) continue;
        final fr = (size.width / view.span * museFineSteps[lv] * MuseHomeA.fineShare).clamp(MuseHomeA.dotMinRadius, r);
        if (best == null || pts.length > best.length) {
          best = pts;
          bestR = fr;
        }
        if (pts.length >= MuseHomeA.hlMinDots) break;
      }
      if (best != null && best.length > coarse.length) {
        shown = best;
        shownR = bestR;
      }
    }
  }
  if (shown.isNotEmpty) layers.add(MuseHighlightLayer(shown, shownR));
  // 屏幕上的外接框
  var small = shown.length < MuseHomeA.hlMinDots;
  if (!small) {
    var l = double.infinity;
    var t = double.infinity;
    var rr = -double.infinity;
    var b = -double.infinity;
    for (final o in shown) {
      l = math.min(l, o.dx);
      t = math.min(t, o.dy);
      rr = math.max(rr, o.dx);
      b = math.max(b, o.dy);
    }
    small = math.max(rr - l, b - t) < MuseHomeA.hlMinPx;
  }
  if (small && city != null) {
    final c = proj(city);
    // 至少 [MuseHomeA.hlNearPx]，放大到格距很大时（香港、卡塔尔取景）至少够到相邻一圈格；终点实心点 [clear] 下面的点
    // 不算，看得见的仍不够 [MuseHomeA.hlMinDots] 个就再放大一点（最多到 3 格）
    var near = math.max(MuseHomeA.hlNearPx, cell * 1.5);
    final clear = look?.endR ?? 0;
    final seen = shown.where((o) => (o - c).distance > clear && _inMap(o, size, 0)).length;
    final reach = ((MuseHomeA.hlNearPx + cell * 3) / math.max(cell, 0.1)).ceil() + 1;
    final row0 = ((dots.north - city.lat) / dots.step).floor();
    final col0 = ((museWrapLon(city.lon, center: 0) + 180) / dots.step).floor();
    final ring = <(double, Offset)>[];
    for (var dr = -reach; dr <= reach; dr++) {
      final row = row0 + dr;
      if (row < 0 || row >= dots.height) continue;
      for (var dc = -reach; dc <= reach; dc++) {
        final col = (col0 + dc) % dots.width;
        if (!dots.isLand(row, col) || taken.contains(row * dots.width + col)) continue;
        final o = proj(dots.cellCenter(row, col));
        if (_inMap(o, size, 0)) ring.add(((o - c).distance, o));
      }
    }
    ring.sort((a, b) => a.$1.compareTo(b.$1));
    final limit = MuseHomeA.hlNearPx + cell * 3;
    double extent(double within) {
      final all = [...shown, for (final e in ring) if (e.$1 <= within) e.$2];
      if (all.isEmpty) return 0;
      final xs = all.map((o) => o.dx);
      final ys = all.map((o) => o.dy);
      return math.max(xs.reduce(math.max) - xs.reduce(math.min), ys.reduce(math.max) - ys.reduce(math.min));
    }

    while (near < limit &&
        (seen + ring.where((e) => e.$1 <= near && e.$1 > clear).length < MuseHomeA.hlMinDots ||
            extent(near) < MuseHomeA.hlMinPx)) {
      near += cell * 0.5;
    }
    final extra = [for (final e in ring) if (e.$1 <= near) e.$2];
    if (extra.isNotEmpty) layers.add(MuseHighlightLayer(extra, r));
  }
  return layers;
}

/// 1.20.1：一层底图点（屏幕坐标交错存 x, y）、半径与透明度。
class MuseDotLayer {
  const MuseDotLayer(this.points, this.radius, this.alpha);

  final Float32List points;
  final double radius;
  final double alpha;

  int get count => points.length ~/ 2;
}

/// 1.20.1 M1：取景过渡中的底图点阵。起止两个取景的抽稀档位 [kFrom] / [kTo] 不同时不再在某一帧整幅切换，
/// 而是交叉淡化：两档共有的点一直满不透明度（半径从起点档渐变到终点档），只属于起点档的点按 1 − [t] 淡出，
/// 只属于终点档的点按 [t] 淡入。[t] = 0 与起点取景的静止图一致，[t] = 1 与终点取景的静止图一致。
List<MuseDotLayer> museDotLayers(
  MuseWorldDots dots,
  MuseMapView view,
  Size size,
  double share, {
  int? kFrom,
  int? kTo,
  double t = 1,
}) {
  final cell = size.width / view.span * dots.step;
  final k = museDotStride(cell, share);
  final a = kFrom ?? k;
  final b = kTo ?? k;
  final ra = museDotRadius(cell, a, share);
  final rb = museDotRadius(cell, b, share);
  final both = <double>[];
  final onlyA = <double>[];
  final onlyB = <double>[];
  final rmax = math.max(ra, rb);
  for (var row = 0; row < dots.height; row++) {
    final inA = row % a == 0;
    final inB = row % b == 0;
    if (!inA && !inB) continue;
    for (var col = 0; col < dots.width; col++) {
      final ca = inA && col % a == 0;
      final cb = inB && col % b == 0;
      if (!ca && !cb) continue;
      if (!dots.isLand(row, col)) continue;
      final p = dots.cellCenter(row, col);
      if (p.lat > view.north || p.lat < view.south) continue;
      final o = museProject(p.lat, p.lon, size, view: view);
      if (o.dx < -rmax || o.dx > size.width + rmax) continue;
      final list = ca && cb ? both : (ca ? onlyA : onlyB);
      list
        ..add(o.dx)
        ..add(o.dy);
    }
  }
  final tt = t.clamp(0.0, 1.0);
  return [
    if (both.isNotEmpty) MuseDotLayer(Float32List.fromList(both), ra + (rb - ra) * tt, 1),
    if (onlyA.isNotEmpty && tt < 1) MuseDotLayer(Float32List.fromList(onlyA), ra, 1 - tt),
    if (onlyB.isNotEmpty && tt > 0) MuseDotLayer(Float32List.fromList(onlyB), rb, tt),
  ];
}

/// 1.20.0：取景过渡中直接画点阵（drawRawPoints），停下后换回预渲染的图。1.20.1：新旧两档交叉淡化（[museDotLayers]）。
class _DotsPainter extends CustomPainter {
  _DotsPainter({
    required this.dots,
    required this.view,
    required this.color,
    required this.share,
    this.kFrom,
    this.kTo,
    this.t = 1,
  });

  final MuseWorldDots dots;
  final MuseMapView view;
  final Color color;
  final double share;
  final int? kFrom;
  final int? kTo;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    for (final l in museDotLayers(dots, view, size, share, kFrom: kFrom, kTo: kTo, t: t)) {
      canvas.drawRawPoints(
        ui.PointMode.points,
        l.points,
        Paint()
          ..color = color.withValues(alpha: color.a * l.alpha)
          ..strokeWidth = l.radius * 2
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(_DotsPainter old) =>
      old.view != view ||
      old.color != color ||
      old.dots != dots ||
      old.share != share ||
      old.kFrom != kFrom ||
      old.kTo != kTo ||
      old.t != t;
}

/// 1.20.1 B：两端点外一圈卡片底色——画在底图之上、国家高亮之下，只擦掉灰色底图点，不再盖住小国仅有的高亮点。
class _EndRingPainter extends CustomPainter {
  _EndRingPainter({
    required this.state,
    required this.home,
    required this.shown,
    required this.view,
    required this.look,
    required this.bg,
  }) : super(repaint: Listenable.merge([state._arc, state._swap, state._slide, state._out]));

  final MuseRouteMapState state;
  final MuseGeoPoint home;
  final bool shown;
  final MuseMapView view;
  final MuseMapLook look;
  final Color bg;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final h = museProject(home.lat, home.lon, size, view: view);
    canvas.drawCircle(h, look.homeR + look.ring, Paint()..color = bg);
    final end = state._current();
    final fading = state._out.value > 0;
    if ((shown || fading) && end != null && state._arcT > 0) {
      final tail = (state._level == MuseMotionLevel.reduced ? state._arcT : museRouteTailAlpha(state._arcT)) *
          (1 - MuseRouteMotion.curve.transform(state._out.value));
      if (tail > 0) {
        final e = museProject(end.lat, end.lon, size, view: view);
        canvas.drawCircle(e, look.endR + look.ring, Paint()..color = bg.withValues(alpha: bg.a * tail));
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_EndRingPainter old) => old.view != view || old.bg != bg || old.shown != shown || old.home != home;
}

class _HighlightPainter extends CustomPainter {
  _HighlightPainter({required this.state, required this.dots, required this.view, required this.color, this.look, this.shapes})
    : super(repaint: state._hl);

  final MuseMapLook? look;

  final MuseRouteMapState state;
  final MuseWorldDots? dots;

  /// 1.35.0：有国家轮廓时整块着色
  final MuseWorldShapes? shapes;
  final MuseMapView view;
  final Color color;

  void _region(Canvas canvas, Size size, String region, double alpha) {
    if (alpha <= 0) return;
    final sh = shapes;
    if (sh != null && sh.byCode(region) != null) {
      museDrawLitCountry(canvas, size, sh, region, view, MusePalette.green, alpha);
      return;
    }
    final dots = this.dots;
    if (dots == null) return;
    final paint = Paint()..color = color.withValues(alpha: color.a * alpha);
    // 1.20.1 M9: a region's own city (the fading-out old country used the new node's city)
    final own = museCityForRegion(region)?.point ??
        (state.widget.highlightRegion?.toUpperCase() == region.toUpperCase() ? state.widget.exit.city?.point : null);
    for (final l in museHighlightLayers(dots, region, view, size, look: look, city: own)) {
      for (final o in l.points) {
        canvas.drawCircle(o, l.radius, paint);
      }
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final t = MuseRouteMotion.curve.transform(state._hl.value);
    final from = state._hlFrom;
    final to = state._hlTo;
    if (from != null && from != to) _region(canvas, size, from, state._hlFromAlpha * (1 - t));
    if (to != null) _region(canvas, size, to, t);
  }

  @override
  bool shouldRepaint(_HighlightPainter old) => old.color != color || old.view != view || old.dots != dots || old.shapes != shapes;
}
