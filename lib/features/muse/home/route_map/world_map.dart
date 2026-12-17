// 穿云 1.35.0 首页世界地图（设计规格 §2 MuseWorldMap）：实心国家轮廓 + 细描边，连接节点所在国家整块变绿。
// 数据：Natural Earth 1:110m Admin 0 – Countries（公有领域），tool/world_map/gen_world_countries.py 打包成
// assets/map/world_countries.bin（约 40 KB，量化到 0.01°）。本地 CustomPainter 绘制（抗锯齿、0.5 dp 描边），
// 静止时是一张预渲染图；只在拖动平移时逐帧画路径。不用任何渐变。
// Part of 穿云 (GPLv3).

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hiddify/features/muse/home/route_map/route_geo.dart';

const museWorldCountriesAsset = 'assets/map/world_countries.bin';

/// 一个国家：ISO 3166-1 alpha-2 与它的环（经纬度对，度）。
class MuseCountryShape {
  const MuseCountryShape(this.code, this.rings);

  final String code;

  /// 每个环：[lon0, lat0, lon1, lat1, …]
  final List<Float32List> rings;
}

/// 全部国家轮廓。
class MuseWorldShapes {
  MuseWorldShapes(this.countries) : _byCode = {for (final c in countries) c.code: c};

  final List<MuseCountryShape> countries;
  final Map<String, MuseCountryShape> _byCode;

  MuseCountryShape? byCode(String code) => _byCode[code.toUpperCase()];

  /// 解析 'CYWC' v1（格式见生成脚本）。格式不对时抛 FormatException。
  static MuseWorldShapes parse(Uint8List bytes) {
    final b = ByteData.sublistView(bytes);
    if (bytes.length < 7 || String.fromCharCodes(bytes.sublist(0, 4)) != 'CYWC' || bytes[4] != 1) {
      throw const FormatException('not a CYWC v1 file');
    }
    var o = 5;
    final n = b.getUint16(o, Endian.little);
    o += 2;
    final out = <MuseCountryShape>[];
    for (var i = 0; i < n; i++) {
      final code = String.fromCharCodes(bytes.sublist(o, o + 2));
      o += 2;
      final r = b.getUint16(o, Endian.little);
      o += 2;
      final rings = <Float32List>[];
      for (var k = 0; k < r; k++) {
        final p = b.getUint16(o, Endian.little);
        o += 2;
        final ring = Float32List(p * 2);
        for (var j = 0; j < p; j++) {
          ring[j * 2] = b.getInt16(o, Endian.little) / 100;
          ring[j * 2 + 1] = b.getInt16(o + 2, Endian.little) / 100;
          o += 4;
        }
        rings.add(ring);
      }
      out.add(MuseCountryShape(code, rings));
    }
    return MuseWorldShapes(out);
  }
}

Future<MuseWorldShapes?>? _shapesFuture;

/// 已读到的轮廓（后建的地图第一帧就能画）。
MuseWorldShapes? museWorldShapesLoaded;

/// 读一次国家轮廓（进程内缓存）；读不到时为 null，地图退回点阵。
Future<MuseWorldShapes?> museLoadWorldShapes([AssetBundle? bundle]) => _shapesFuture ??= () async {
  try {
    final data = await (bundle ?? rootBundle).load(museWorldCountriesAsset);
    return museWorldShapesLoaded = MuseWorldShapes.parse(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
  } catch (_) {
    return null;
  }
}();

/// 一个环在 [view] 里的路径：经度按前一点连续展开（跨中央经线对面的接缝不撕裂），整环再平移 ±360° 各画一份，
/// 落在画布外的那份由裁剪去掉。
void museAddRing(Path path, Float32List ring, Size size, MuseMapView view) {
  final n = ring.length ~/ 2;
  if (n < 3) return;
  final xs = Float64List(n);
  var prev = museWrapLon(ring[0], center: view.center);
  xs[0] = prev;
  for (var i = 1; i < n; i++) {
    var l = ring[i * 2].toDouble();
    while (l - prev > 180) {
      l -= 360;
    }
    while (prev - l > 180) {
      l += 360;
    }
    xs[i] = l;
    prev = l;
  }
  for (final shift in const [-360.0, 0.0, 360.0]) {
    var minX = double.infinity, maxX = -double.infinity;
    for (var i = 0; i < n; i++) {
      minX = math.min(minX, xs[i] + shift);
      maxX = math.max(maxX, xs[i] + shift);
    }
    final left = view.center - view.span / 2, right = view.center + view.span / 2;
    if (maxX < left || minX > right) continue;
    for (var i = 0; i < n; i++) {
      final o = museProject(ring[i * 2 + 1], xs[i] + shift, size, wrap: false, view: view);
      if (i == 0) {
        path.moveTo(o.dx, o.dy);
      } else {
        path.lineTo(o.dx, o.dy);
      }
    }
    path.close();
  }
}

/// 一个国家（或全部）的路径。
Path museCountryPath(Iterable<MuseCountryShape> countries, Size size, MuseMapView view) {
  final path = Path()..fillType = PathFillType.evenOdd;
  for (final c in countries) {
    for (final r in c.rings) {
      museAddRing(path, r, size, view);
    }
  }
  return path;
}

/// 地图的颜色：陆地、国界细线、高亮国家。
@immutable
class MuseWorldColors {
  const MuseWorldColors({required this.land, required this.border, required this.lit});

  final Color land;
  final Color border;
  final Color lit;

  @override
  bool operator ==(Object other) => other is MuseWorldColors && other.land == land && other.border == border && other.lit == lit;

  @override
  int get hashCode => Object.hash(land, border, lit);
}

/// 国界描边宽（逻辑像素）
const museWorldBorderWidth = 0.5;

/// 画全部国家（实心 + 细描边）。
void museDrawWorld(Canvas canvas, Size size, MuseWorldShapes shapes, MuseMapView view, MuseWorldColors colors) {
  final all = museCountryPath(shapes.countries, size, view);
  canvas.save();
  canvas.clipRect(Offset.zero & size);
  canvas.drawPath(all, Paint()..color = colors.land..isAntiAlias = true);
  canvas.drawPath(
    all,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = museWorldBorderWidth
      ..strokeJoin = StrokeJoin.round
      ..color = colors.border
      ..isAntiAlias = true,
  );
  canvas.restore();
}

final _worldImages = <String, ui.Image>{};

/// 测试用：底图实际渲染了几次（同尺寸、同取景、同颜色只渲染一次）。
int museWorldImageRenders = 0;

/// 静止时的底图：预渲染成一张图（最多留 3 张）。
ui.Image museWorldImage(MuseWorldShapes shapes, Size size, double dpr, MuseWorldColors colors, MuseMapView view) {
  final w = (size.width * dpr).round().clamp(1, 4096);
  final h = (size.height * dpr).round().clamp(1, 4096);
  final key = '${identityHashCode(shapes)}:$w:$h:${colors.hashCode}:${view.hashCode}';
  final hit = _worldImages[key];
  if (hit != null) return hit;
  museWorldImageRenders++;
  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec);
  canvas.scale(w / math.max(size.width, 1), h / math.max(size.height, 1));
  museDrawWorld(canvas, size, shapes, view, colors);
  final img = rec.endRecording().toImageSync(w, h);
  if (_worldImages.length >= 3) _worldImages.remove(_worldImages.keys.first)?.dispose();
  return _worldImages[key] = img;
}

/// 拖动平移中：直接画路径（每帧一次）。
class MuseWorldPainter extends CustomPainter {
  MuseWorldPainter({required this.shapes, required this.view, required this.colors});

  final MuseWorldShapes shapes;
  final MuseMapView view;
  final MuseWorldColors colors;

  @override
  void paint(Canvas canvas, Size size) => museDrawWorld(canvas, size, shapes, view, colors);

  @override
  bool shouldRepaint(MuseWorldPainter old) => old.view != view || old.colors != colors || old.shapes != shapes;
}

/// 出口国家整块着色（[alpha] 是淡入淡出进度）。
void museDrawLitCountry(Canvas canvas, Size size, MuseWorldShapes shapes, String region, MuseMapView view, Color color, double alpha) {
  if (alpha <= 0) return;
  final c = shapes.byCode(region);
  if (c == null) return;
  final path = museCountryPath([c], size, view);
  canvas.save();
  canvas.clipRect(Offset.zero & size);
  canvas.drawPath(path, Paint()..color = color.withValues(alpha: color.a * alpha)..isAntiAlias = true);
  canvas.restore();
}
