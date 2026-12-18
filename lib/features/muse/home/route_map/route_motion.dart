// 穿云 1.35.2 #8 - 弧线图动效时长与底图点阵（自 muse_route_map.dart 拆出，行为不变）。
// Part of 穿云 (GPLv3).

part of 'muse_route_map.dart';

/// 弧线图动效时长。
abstract final class MuseRouteMotion {
  /// 1.35.0 虚线弧线：一段长、间隔（逻辑像素）与线宽倍数
  static const dash = 6.0;
  static const dashGap = 4.0;
  static const dashWidth = 0.75;

  /// 弧线画出的上限（1.21.0 方向 B：900ms；1.23.0 N22 三拍：720ms，实际时长按距离算，见 [museArcDrawDuration]）
  static const draw = Duration(milliseconds: 720);

  /// 1.23.0 N23：最短的弧（同城 / 近邻）画多久；每公里加 [drawPerKm] 毫秒，封顶 [draw]
  static const drawMin = Duration(milliseconds: 480);
  static const drawPerKm = 0.03;

  /// 1.23.0 N22：第三拍——弧线在按钮形变（第一拍）、取景与高亮（第二拍）开始后 120ms 才起笔
  static const drawLead = Duration(milliseconds: 120);

  /// 1.23.0 N22：弧线快起曲线——线头立刻离开起点，越接近终点越慢（原用主曲线）
  static const arcCurve = Cubic(0.23, 1, 0.32, 1);

  /// 1.21.0：到达终点一次性扩散涟漪 + 定位环落定（1.23.0 N22：480 → 400ms；连上总长 lead + draw + land ≤ 1.24s，之后零出帧）
  static const land = Duration(milliseconds: 400);

  /// 1.21.0：换节点时旧弧变暗后淡出
  static const swapOut = Duration(milliseconds: 150);

  /// 1.21.0：换节点时新弧重画的上限（1.23.0 N23：按距离算，同公式 ×0.6，见 [museArcDrawDuration]）
  static const redraw = Duration(milliseconds: 432);

  /// 1.23.0 N23：换节点重画是首次画出的多少倍
  static const redrawFactor = 0.6;

  /// 彗星头占弧长的比例
  static const comet = 0.18;

  /// 涟漪半径（起 → 止）与起始透明度
  static const rippleFrom = 4.0;
  static const rippleTo = 22.0;
  static const rippleAlpha = 0.55;

  /// 终点虚线定位环：半径、段数
  static const ringRadius = 7.0;
  static const ringDashes = 6;

  /// 1.20.1：终点滑动、取景、国家高亮共用的时长（三者同步；1.19.1 起终点滑动为 450ms，取景 280、高亮 250）
  static const sync = Duration(milliseconds: 300);

  /// 1.20.1：上面三者共用的对称缓动（原用的 MuseMotion.curve 前 20% 时间走完 57%，取景看起来先跳后动）
  static const curve = MuseEaseInOutCubic();

  /// 切节点时终点滑动（1.19.1：700 → 450ms；1.20.1：与取景同步 300ms）
  static const slide = sync;

  /// 分类线与终点在弧线最后这段（按时间）淡入，不在画完那一帧跳出（1.19.1）
  static const tailFade = 0.15;

  /// 1.20.0：节点所在国家的高亮淡入 / 淡出（一次性；1.20.1 与取景同步）
  static const highlight = sync;

  /// 1.20.0：取景（平移 + 缩放）过渡，≤ 300ms（1.20.1：300ms，与终点、高亮同步）
  static const view = sync;
}

/// 1.20.1：对称的 easeInOutCubic（4t³ / 1 − (−2t + 2)³ / 2）。Flutter 的 Curves.easeInOutCubic 是一条近似的
/// 三次贝塞尔、并不严格对称，这里用精确式，取景的加速段与减速段一样长。
class MuseEaseInOutCubic extends Curve {
  const MuseEaseInOutCubic();

  @override
  double transformInternal(double t) => t < 0.5 ? 4 * t * t * t : 1 - math.pow(-2 * t + 2, 3) / 2;
}

/// 分类线与终点的透明度：弧线时间进度 [arcV] 的最后 [MuseRouteMotion.tailFade] 线性从 0 到 1。
double museRouteTailAlpha(double arcV) {
  const start = 1 - MuseRouteMotion.tailFade;
  return ((arcV - start) / MuseRouteMotion.tailFade).clamp(0.0, 1.0);
}

/// 1.21.0：两点间大圆距离（公里）。
double museGeoDistanceKm(MuseGeoPoint a, MuseGeoPoint b) {
  const r = 6371.0;
  double rad(double d) => d * math.pi / 180;
  final dLat = rad(b.lat - a.lat);
  final dLon = rad(b.lon - a.lon);
  final h = math.pow(math.sin(dLat / 2), 2) + math.cos(rad(a.lat)) * math.cos(rad(b.lat)) * math.pow(math.sin(dLon / 2), 2);
  return 2 * r * math.asin(math.min(1.0, math.sqrt(h)));
}

/// 1.23.0 N23：弧线画多久按距离算——[MuseRouteMotion.drawMin] + 每公里 [MuseRouteMotion.drawPerKm] ms，
/// 封顶 [MuseRouteMotion.draw]（近处约 0.5s、跨洋 0.72s）；[redraw] = 换节点重画，×0.6。
Duration museArcDrawDuration(double km, {bool redraw = false}) {
  final lo = MuseRouteMotion.drawMin.inMilliseconds.toDouble();
  final hi = MuseRouteMotion.draw.inMilliseconds.toDouble();
  final ms = (lo + MuseRouteMotion.drawPerKm * km).clamp(lo, hi);
  return Duration(milliseconds: (ms * (redraw ? MuseRouteMotion.redrawFactor : 1)).round());
}

/// 1.21.0：弧高按距离分 3 档（近 < 2000 km、中 < 6000 km、远），返回 0 / 1 / 2。
int museArcLiftTier(double km) => km < 2000 ? 0 : (km < 6000 ? 1 : 2);

/// 各档弧高：弧中点离开弦线的距离 / 弦长。
const museArcLiftShares = [0.10, 0.16, 0.22];

const museWorldDotsAsset = 'assets/map/world_dots.bin';

Future<MuseWorldDots?>? _dotsFuture;

/// 1.20.0: the dots once read — a map built later (back to 首页, a rebuilt card) draws them on its
/// first frame instead of waiting a frame for the future.
MuseWorldDots? _dotsLoaded;

/// 读一次底图点阵（进程内缓存）。
Future<MuseWorldDots?> museLoadWorldDots([AssetBundle? bundle]) => _dotsFuture ??= () async {
  try {
    final data = await (bundle ?? rootBundle).load(museWorldDotsAsset);
    return _dotsLoaded = MuseWorldDots.parse(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
  } catch (_) {
    return null;
  }
}();

/// 预渲染的底图（最多留 3 张：1.20.0 起取景随节点变化，留住前后两个取景）。
final _imageCache = <String, ui.Image>{};

/// 把点阵画成一张图（同尺寸、同颜色只画一次）。测试可读 [museDotImageRenders] 确认没有重复渲染。
/// 1.20.0：[share] 是点半径占格距的比例（连接卡用更细的 [MuseHomeA.dotShare]）。
ui.Image museDotMapImage(
  MuseWorldDots dots,
  Size size,
  double dpr,
  Color color, {
  MuseMapView? view,
  double share = MuseDesk.dotRadiusShare,
}) {
  final v = view ?? museMapView(size);
  final w = (size.width * dpr).round().clamp(1, 4096);
  final h = (size.height * dpr).round().clamp(1, 4096);
  final key = '${identityHashCode(dots)}:$w:$h:${color.toARGB32()}:${v.north}:${v.south}:${v.center}:${v.span}:$share';
  final hit = _imageCache[key];
  if (hit != null) return hit;
  museDotImageRenders++;
  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec);
  final paint = Paint()..color = color;
  final px = Size(w.toDouble(), h.toDouble());
  // 1.19.1 A2: the dot size in logical pixels (at least [MuseDesk.dotMinRadius]), then × dpr — it
  // was clamped in physical pixels, so a 1.0 dpr window got ~1 px dots
  final dprX = w / math.max(size.width, 1);
  final cell = size.width / v.span * dots.step;
  // a small map keeps every k-th dot instead of letting the minimum size run them together
  final k = museDotStride(cell, share);
  final r = museDotRadius(cell, k, share) * dprX;
  for (var row = 0; row < dots.height; row += k) {
    for (var col = 0; col < dots.width; col += k) {
      if (!dots.isLand(row, col)) continue;
      final p = dots.cellCenter(row, col);
      if (p.lat > v.north || p.lat < v.south) continue;
      final o = museProject(p.lat, p.lon, px, view: v);
      if (o.dx < -r || o.dx > px.width + r) continue;
      canvas.drawCircle(o, r, paint);
    }
  }
  final img = rec.endRecording().toImageSync(w, h);
  if (_imageCache.length >= 3) _imageCache.remove(_imageCache.keys.first);
  _imageCache[key] = img;
  return img;
}

int museDotImageRenders = 0;

/// 1.19.1 A2: every how-many-th dot to draw for a grid [cell] logical pixels apart, so that a dot
/// of [MuseDesk.dotMinRadius] still has room around it (1 = all of them).
int museDotStride(double cell, [double share = MuseDesk.dotRadiusShare]) {
  var k = 1;
  final min = museDotMinRadius(share);
  while (k < 8 && cell * k * share < min) {
    k++;
  }
  return k;
}

/// 1.20.0：点半径下限——细点（[share] 小于默认）可以小到 [MuseHomeA.dotMinRadius]。
double museDotMinRadius(double share) => share < MuseDesk.dotRadiusShare ? MuseHomeA.dotMinRadius : MuseDesk.dotMinRadius;

/// 一个点的半径（逻辑像素）：格距 [cell] × 抽稀 [k] × [share]，夹在上下限之间。
double museDotRadius(double cell, int k, double share) =>
    (cell * k * share).clamp(museDotMinRadius(share), MuseDesk.dotMaxRadius);
