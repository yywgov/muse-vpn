// 穿云 1.44.0「环球航线地球」的几何部分（纯 Dart，不依赖界面，便于测试）：
// 正交投影（视点 = 球心正上方）、把国家轮廓 / 晨昏半球裁到可见半球（越过地平线的一段沿球缘补圆弧）、
// 抬升的大圆航线、大圆距离（km）、太阳直射点（近似天文公式，误差 < 1°）、出口城市的当地时间（按地区标准时 +
// 常见夏令时规则，近似）、按系统时区 / 地区估算本机城市（不读定位、不联网）。
// 底图沿用 assets/map/world_countries.bin（Natural Earth 1:110m，公有领域），不新增资源。
// Part of 穿云 (GPLv3).

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset, Path, PathOperation, Rect;

import 'package:hiddify/features/muse/home/route_map/route_geo.dart';

const _rad = math.pi / 180;
const _deg = 180 / math.pi;

/// 地球平均半径（km）。
const museEarthRadiusKm = 6371.0;

/// 单位球面上的点。
class MuseVec3 {
  const MuseVec3(this.x, this.y, this.z);

  factory MuseVec3.of(double lat, double lon) {
    final la = lat * _rad, lo = lon * _rad;
    return MuseVec3(math.cos(la) * math.cos(lo), math.cos(la) * math.sin(lo), math.sin(la));
  }

  final double x, y, z;

  double dot(MuseVec3 o) => x * o.x + y * o.y + z * o.z;
  MuseVec3 operator +(MuseVec3 o) => MuseVec3(x + o.x, y + o.y, z + o.z);
  MuseVec3 operator -(MuseVec3 o) => MuseVec3(x - o.x, y - o.y, z - o.z);
  MuseVec3 operator *(double k) => MuseVec3(x * k, y * k, z * k);
  double get length => math.sqrt(x * x + y * y + z * z);
  MuseVec3 get unit {
    final l = length;
    return l < 1e-12 ? this : this * (1 / l);
  }

  MuseGeoPoint get geo => MuseGeoPoint(math.atan2(z, math.sqrt(x * x + y * y)) * _deg, math.atan2(y, x) * _deg);
}

/// 两点间的大圆角距（弧度）。
double museAngularDistance(MuseGeoPoint a, MuseGeoPoint b) {
  final pa = MuseVec3.of(a.lat, a.lon), pb = MuseVec3.of(b.lat, b.lon);
  // atan2 形式在很近 / 很远时都稳定
  final cross = MuseVec3(pa.y * pb.z - pa.z * pb.y, pa.z * pb.x - pa.x * pb.z, pa.x * pb.y - pa.y * pb.x);
  return math.atan2(cross.length, pa.dot(pb));
}

/// 大圆距离（km，取整）。
int museGreatCircleKm(MuseGeoPoint a, MuseGeoPoint b) => (museAngularDistance(a, b) * museEarthRadiusKm).round();

/// 大圆上 t（0–1）处的点（球面线性插值）。
MuseGeoPoint museSlerp(MuseGeoPoint a, MuseGeoPoint b, double t) {
  final pa = MuseVec3.of(a.lat, a.lon), pb = MuseVec3.of(b.lat, b.lon);
  final omega = math.acos(pa.dot(pb).clamp(-1.0, 1.0));
  if (omega < 1e-9) return a;
  final s = math.sin(omega);
  return (pa * (math.sin((1 - t) * omega) / s) + pb * (math.sin(t * omega) / s)).geo;
}

/// 地球的视角：屏幕中心对着的经纬度（北朝上）。
class MuseGlobeView {
  MuseGlobeView(this.center)
    : _v = MuseVec3.of(center.lat, center.lon),
      _e = MuseVec3(-math.sin(center.lon * _rad), math.cos(center.lon * _rad), 0),
      _n = MuseVec3(
        -math.sin(center.lat * _rad) * math.cos(center.lon * _rad),
        -math.sin(center.lat * _rad) * math.sin(center.lon * _rad),
        math.cos(center.lat * _rad),
      );

  final MuseGeoPoint center;
  final MuseVec3 _v, _e, _n;

  /// 视角坐标：x 向东、y 向北、z 朝观察者（z ≥ 0 在可见半球）。
  MuseVec3 local(MuseVec3 p) => MuseVec3(p.dot(_e), p.dot(_n), p.dot(_v));

  MuseVec3 localOf(double lat, double lon) => local(MuseVec3.of(lat, lon));

  /// 视角坐标 → 屏幕（圆心 [c]、半径 [r]）。
  static Offset screen(MuseVec3 l, Offset c, double r) => Offset(c.dx + l.x * r, c.dy - l.y * r);
}

/// 视点比航线中点低多少纬度：从斜下方看，抬升的航线在屏幕上向上拱起（正对着看时抬升朝向观察者、看不出弧度）。
const museGlobeTilt = 18.0;

/// 航线该把地球转到哪：弧线中点往南 [museGlobeTilt]°，纬度收在 ±45°（两极朝外时地球看着歪）。
MuseGeoPoint museGlobeAim(MuseGeoPoint home, MuseGeoPoint? exit) {
  if (exit == null) return MuseGeoPoint((home.lat - museGlobeTilt).clamp(-45.0, 45.0), home.lon);
  final mid = museSlerp(home, exit, 0.5);
  return MuseGeoPoint((mid.lat - museGlobeTilt).clamp(-45.0, 45.0), mid.lon);
}

/// 两个视角之间：沿大圆转过去（t 已缓动）。
MuseGeoPoint museGlobeTurn(MuseGeoPoint from, MuseGeoPoint to, double t) => t <= 0 ? from : (t >= 1 ? to : museSlerp(from, to, t));

/// 把一个经纬度环（[lon0, lat0, lon1, lat1, …]）裁到可见半球后加进 [path]：越过地平线的部分沿球缘画圆弧。
/// [inside]（可选）判断球缘上某点是否在环内（晨昏帽这类大面积区域要用它选对圆弧方向）；没有时走较短的一侧。
void museGlobeAddRing(Path path, List<MuseVec3> local, Offset c, double r, {bool Function(MuseVec3 limb)? inside}) {
  final n = local.length;
  if (n < 3) return;
  var start = -1;
  for (var i = 0; i < n; i++) {
    if (local[i].z >= 0) {
      start = i;
      break;
    }
  }
  if (start < 0) return; // 整环在背面
  final rect = Rect.fromCircle(center: c, radius: r);
  double? exitAngle;
  var first = true;
  void lineTo(Offset o) {
    if (first) {
      path.moveTo(o.dx, o.dy);
      first = false;
    } else {
      path.lineTo(o.dx, o.dy);
    }
  }

  double angleOf(MuseVec3 a, MuseVec3 b) {
    // a、b 一前一后：取 z = 0 处，投到球缘，返回屏幕角度（y 向下）
    final t = a.z / (a.z - b.z);
    final q = a + (b - a) * t;
    return math.atan2(-q.y, q.x);
  }

  void arc(double from, double to) {
    var sweep = to - from;
    while (sweep > math.pi) {
      sweep -= 2 * math.pi;
    }
    while (sweep < -math.pi) {
      sweep += 2 * math.pi;
    }
    if (inside != null) {
      final mid = from + sweep / 2;
      final limb = MuseVec3(math.cos(mid), -math.sin(mid), 0);
      if (!inside(limb)) sweep = sweep > 0 ? sweep - 2 * math.pi : sweep + 2 * math.pi;
    }
    path.arcTo(rect, from, sweep, false);
  }

  for (var k = 0; k <= n; k++) {
    final i = (start + k) % n;
    final p = local[i];
    final prev = local[(start + k - 1 + n) % n];
    if (k == 0) {
      lineTo(MuseGlobeView.screen(p, c, r));
      continue;
    }
    if (p.z >= 0 && prev.z >= 0) {
      lineTo(MuseGlobeView.screen(p, c, r));
    } else if (p.z >= 0 && prev.z < 0) {
      final enter = angleOf(p, prev);
      if (exitAngle != null) arc(exitAngle, enter);
      exitAngle = null;
      lineTo(MuseGlobeView.screen(p, c, r));
    } else if (p.z < 0 && prev.z >= 0) {
      exitAngle = angleOf(prev, p);
      final e = Offset(c.dx + math.cos(exitAngle) * r, c.dy + math.sin(exitAngle) * r);
      lineTo(e);
    }
  }
  path.close();
}

/// 一个经纬度环在视角下的点。
List<MuseVec3> museGlobeRing(Float32List lonLat, MuseGlobeView view) => [
  for (var i = 0; i + 1 < lonLat.length; i += 2) view.localOf(lonLat[i + 1].toDouble(), lonLat[i].toDouble()),
];

/// 以 [center] 为中心、角半径 [radiusDeg] 的球冠（晨昏线用：夜半球 = 以太阳对点为中心、半径 90° 的冠）。
Path museGlobeCap(MuseGeoPoint center, double radiusDeg, MuseGlobeView view, Offset c, double r, {int steps = 120}) {
  final axis = MuseVec3.of(center.lat, center.lon);
  // 与 axis 垂直的两个方向
  final ref = axis.z.abs() < 0.9 ? const MuseVec3(0, 0, 1) : const MuseVec3(1, 0, 0);
  final u = MuseVec3(axis.y * ref.z - axis.z * ref.y, axis.z * ref.x - axis.x * ref.z, axis.x * ref.y - axis.y * ref.x).unit;
  final w = MuseVec3(axis.y * u.z - axis.z * u.y, axis.z * u.x - axis.x * u.z, axis.x * u.y - axis.y * u.x);
  final cr = math.cos(radiusDeg * _rad), sr = math.sin(radiusDeg * _rad);
  final ring = <MuseVec3>[
    for (var i = 0; i < steps; i++) view.local(axis * cr + u * (sr * math.cos(2 * math.pi * i / steps)) + w * (sr * math.sin(2 * math.pi * i / steps))),
  ];
  final path = Path();
  final axisLocal = view.local(axis);
  if (ring.every((p) => p.z >= 0)) {
    // 整圈都在正面：冠在圈内（中心在正面）或圈外（中心在背面，冠 = 圆盘减去圈内）
    final inner = Path();
    museGlobeAddRing(inner, ring, c, r);
    if (axisLocal.z >= 0) return inner;
    return Path.combine(PathOperation.difference, Path()..addOval(Rect.fromCircle(center: c, radius: r)), inner);
  }
  if (ring.every((p) => p.z < 0)) {
    // 整圈在背面：冠要么盖住整个可见面，要么完全看不见
    // 整圈在背面而中心在正面：冠（半径 > 90°）盖住整个可见面；中心也在背面：看不见
    if (axisLocal.z >= 0) path.addOval(Rect.fromCircle(center: c, radius: r));
    return path;
  }
  museGlobeAddRing(path, ring, c, r, inside: (limb) => limb.dot(axisLocal) >= cr - 1e-9);
  return path;
}

/// 抬升的大圆航线：从 [a] 到 [b] 的 [n]+1 个视角坐标点，中段离地 [lift]（球半径的比例）。
List<MuseVec3> museGlobeArc(MuseGeoPoint a, MuseGeoPoint b, MuseGlobeView view, {int n = 96, double? lift}) {
  final ang = museAngularDistance(a, b);
  final h = lift ?? (0.04 + 0.12 * ang / math.pi);
  final out = <MuseVec3>[];
  for (var i = 0; i <= n; i++) {
    final g = museSlerp(a, b, i / n);
    out.add(view.local(MuseVec3.of(g.lat, g.lon) * (1 + h * math.sin(math.pi * i / n))));
  }
  return out;
}

/// 抬升后的点能不能看见：在正面，或虽在背面但已露出球缘之外。
bool museGlobeVisible(MuseVec3 l) => l.z >= 0 || l.x * l.x + l.y * l.y > 1;

// ------------------------------------------------------------------ 太阳

/// 太阳直射点（UTC 时刻 [utc]）。近似公式（低精度太阳星历 + 格林尼治恒星时），误差约 0.5°，晨昏线够用。
MuseGeoPoint museSubsolarPoint(DateTime utc) {
  final ms = utc.toUtc().millisecondsSinceEpoch;
  final n = ms / 86400000.0 - 10957.5; // 距 J2000.0（2000-01-01 12:00 UTC）的天数
  final l = (280.460 + 0.9856474 * n) % 360;
  final g = ((357.528 + 0.9856003 * n) % 360) * _rad;
  final lambda = (l + 1.915 * math.sin(g) + 0.020 * math.sin(2 * g)) * _rad;
  final eps = (23.439 - 0.0000004 * n) * _rad;
  final decl = math.asin(math.sin(eps) * math.sin(lambda));
  final ra = math.atan2(math.cos(eps) * math.sin(lambda), math.cos(lambda));
  final gmst = (280.46061837 + 360.98564736629 * n) % 360;
  var lon = ra * _deg - gmst;
  lon = (lon + 540) % 360 - 180;
  return MuseGeoPoint(decl * _deg, lon);
}

/// 太阳高度角（度）。
double museSunElevation(MuseGeoPoint p, DateTime utc) => 90 - museAngularDistance(p, museSubsolarPoint(utc)) * _deg;

/// 当地是白天（太阳高度 > −0.833°，含大气折射与日面半径）。
bool museIsDaytime(MuseGeoPoint p, DateTime utc) => museSunElevation(p, utc) > -0.833;

/// 太阳对点（夜半球中心）。
MuseGeoPoint museAntisolar(MuseGeoPoint sub) => MuseGeoPoint(-sub.lat, sub.lon > 0 ? sub.lon - 180 : sub.lon + 180);

// ------------------------------------------------------------------ 当地时间

/// 夏令时规则（近似，按各地现行规则；没有夏令时的为 none）。
enum MuseDst { none, us, eu, au, nz, cl }

/// 时区：标准时（分钟）+ 夏令时规则。
class MuseZone {
  const MuseZone(this.minutes, [this.dst = MuseDst.none]);

  final int minutes;
  final MuseDst dst;
}

/// 地区代码 → 代表城市所在的时区（与 [museRegionCities] 的代表城市一致）。
const museRegionZones = <String, MuseZone>{
  'CN': MuseZone(480), 'HK': MuseZone(480), 'MO': MuseZone(480), 'TW': MuseZone(480), 'JP': MuseZone(540), 'KR': MuseZone(540),
  'SG': MuseZone(480), 'MY': MuseZone(480), 'TH': MuseZone(420), 'VN': MuseZone(420), 'PH': MuseZone(480), 'ID': MuseZone(420),
  'KH': MuseZone(420), 'MN': MuseZone(480), 'IN': MuseZone(330), 'PK': MuseZone(300), 'BD': MuseZone(360), 'KZ': MuseZone(300),
  'AE': MuseZone(240), 'SA': MuseZone(180), 'IL': MuseZone(120, MuseDst.eu), 'TR': MuseZone(180), 'RU': MuseZone(180),
  'UA': MuseZone(120, MuseDst.eu), 'GB': MuseZone(0, MuseDst.eu), 'IE': MuseZone(0, MuseDst.eu), 'FR': MuseZone(60, MuseDst.eu),
  'DE': MuseZone(60, MuseDst.eu), 'NL': MuseZone(60, MuseDst.eu), 'BE': MuseZone(60, MuseDst.eu), 'LU': MuseZone(60, MuseDst.eu),
  'CH': MuseZone(60, MuseDst.eu), 'AT': MuseZone(60, MuseDst.eu), 'IT': MuseZone(60, MuseDst.eu), 'ES': MuseZone(60, MuseDst.eu),
  'PT': MuseZone(0, MuseDst.eu), 'SE': MuseZone(60, MuseDst.eu), 'NO': MuseZone(60, MuseDst.eu), 'FI': MuseZone(120, MuseDst.eu),
  'DK': MuseZone(60, MuseDst.eu), 'PL': MuseZone(60, MuseDst.eu), 'CZ': MuseZone(60, MuseDst.eu), 'HU': MuseZone(60, MuseDst.eu),
  'RO': MuseZone(120, MuseDst.eu), 'IS': MuseZone(0), 'US': MuseZone(-480, MuseDst.us), 'CA': MuseZone(-300, MuseDst.us),
  'MX': MuseZone(-360), 'BR': MuseZone(-180), 'AR': MuseZone(-180), 'CL': MuseZone(-240, MuseDst.cl), 'CO': MuseZone(-300),
  'AU': MuseZone(600, MuseDst.au), 'NZ': MuseZone(720, MuseDst.nz), 'ZA': MuseZone(120), 'EG': MuseZone(120), 'NG': MuseZone(60),
  'QA': MuseZone(180), 'BH': MuseZone(180), 'KW': MuseZone(180), 'OM': MuseZone(240), 'JO': MuseZone(180), 'LB': MuseZone(120, MuseDst.eu),
  'CY': MuseZone(120, MuseDst.eu), 'IR': MuseZone(210), 'IQ': MuseZone(180), 'GE': MuseZone(240), 'AM': MuseZone(240), 'AZ': MuseZone(240),
  'UZ': MuseZone(300), 'KG': MuseZone(360), 'LK': MuseZone(330), 'NP': MuseZone(345), 'MM': MuseZone(390), 'LA': MuseZone(420),
  'BN': MuseZone(480), 'BY': MuseZone(180), 'MD': MuseZone(120, MuseDst.eu), 'EE': MuseZone(120, MuseDst.eu), 'LV': MuseZone(120, MuseDst.eu),
  'LT': MuseZone(120, MuseDst.eu), 'SK': MuseZone(60, MuseDst.eu), 'SI': MuseZone(60, MuseDst.eu), 'HR': MuseZone(60, MuseDst.eu),
  'RS': MuseZone(60, MuseDst.eu), 'BA': MuseZone(60, MuseDst.eu), 'ME': MuseZone(60, MuseDst.eu), 'MK': MuseZone(60, MuseDst.eu),
  'AL': MuseZone(60, MuseDst.eu), 'GR': MuseZone(120, MuseDst.eu), 'BG': MuseZone(120, MuseDst.eu), 'MT': MuseZone(60, MuseDst.eu),
  'LI': MuseZone(60, MuseDst.eu), 'MC': MuseZone(60, MuseDst.eu), 'PA': MuseZone(-300), 'CR': MuseZone(-360), 'GT': MuseZone(-360),
  'PE': MuseZone(-300), 'EC': MuseZone(-300), 'UY': MuseZone(-180), 'VE': MuseZone(-240), 'KE': MuseZone(180), 'MA': MuseZone(60),
  'TN': MuseZone(60),
};

/// 同一地区里时区不同的城市（按城市名）。
const _cityZones = <String, MuseZone>{
  '洛杉矶': MuseZone(-480, MuseDst.us), '圣何塞': MuseZone(-480, MuseDst.us), '旧金山': MuseZone(-480, MuseDst.us),
  '西雅图': MuseZone(-480, MuseDst.us), '温哥华': MuseZone(-480, MuseDst.us), '凤凰城': MuseZone(-420),
  '达拉斯': MuseZone(-360, MuseDst.us), '芝加哥': MuseZone(-360, MuseDst.us), '纽约': MuseZone(-300, MuseDst.us),
  '阿什本': MuseZone(-300, MuseDst.us), '迈阿密': MuseZone(-300, MuseDst.us), '多伦多': MuseZone(-300, MuseDst.us),
  '悉尼': MuseZone(600, MuseDst.au), '墨尔本': MuseZone(600, MuseDst.au),
};

/// 城市的时区；不认识时按经度粗估（每 15° 一小时）。
MuseZone museZoneOf(MuseCity city) => _cityZones[city.name] ?? museRegionZones[city.region] ?? MuseZone((city.lon / 15).round() * 60);

DateTime _nthSunday(int year, int month, int nth) {
  final first = DateTime.utc(year, month);
  final toSun = (DateTime.sunday - first.weekday) % 7;
  return DateTime.utc(year, month, 1 + toSun + 7 * (nth - 1));
}

DateTime _lastSunday(int year, int month) {
  final last = DateTime.utc(year, month + 1, 0);
  return DateTime.utc(year, month, last.day - (last.weekday % 7));
}

/// [utc] 时刻是否在夏令时里（[std] 是标准时分钟数）。
bool museInDst(MuseDst rule, int std, DateTime utc) {
  final u = utc.toUtc();
  final y = u.year;
  Duration local(int h) => Duration(hours: h) - Duration(minutes: std);
  switch (rule) {
    case MuseDst.none:
      return false;
    case MuseDst.us: // 3 月第二个周日 2:00 – 11 月第一个周日 2:00（夏令时）
      final s = _nthSunday(y, 3, 2).add(local(2));
      final e = _nthSunday(y, 11, 1).add(local(1));
      return !u.isBefore(s) && u.isBefore(e);
    case MuseDst.eu: // 3 月最后一个周日 01:00 UTC – 10 月最后一个周日 01:00 UTC
      final s = _lastSunday(y, 3).add(const Duration(hours: 1));
      final e = _lastSunday(y, 10).add(const Duration(hours: 1));
      return !u.isBefore(s) && u.isBefore(e);
    case MuseDst.au: // 10 月第一个周日 2:00 – 4 月第一个周日 3:00（夏令时）（南半球跨年）
      final e = _nthSunday(y, 4, 1).add(local(2));
      final s = _nthSunday(y, 10, 1).add(local(2));
      return u.isBefore(e) || !u.isBefore(s);
    case MuseDst.nz: // 9 月最后一个周日 2:00 – 4 月第一个周日 3:00（夏令时）
      final e = _nthSunday(y, 4, 1).add(local(2));
      final s = _lastSunday(y, 9).add(local(2));
      return u.isBefore(e) || !u.isBefore(s);
    case MuseDst.cl: // 9 月第一个周日 – 4 月第一个周日（04:00 / 03:00 UTC，近似）
      final e = _nthSunday(y, 4, 1).add(const Duration(hours: 3));
      final s = _nthSunday(y, 9, 1).add(const Duration(hours: 4));
      return u.isBefore(e) || !u.isBefore(s);
  }
}

/// 城市在 [utc] 时刻的 UTC 偏移。
Duration museUtcOffsetOf(MuseCity city, DateTime utc) {
  final z = museZoneOf(city);
  return Duration(minutes: z.minutes + (museInDst(z.dst, z.minutes, utc) ? 60 : 0));
}

/// 城市在 [utc] 时刻的当地钟面时间（返回的 DateTime 按 UTC 存，只读年月日时分）。
DateTime museLocalTimeOf(MuseCity city, DateTime utc) => utc.toUtc().add(museUtcOffsetOf(city, utc));

/// 「周三」这类星期名。
const museWeekdayNames = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

/// 当地时间的显示：「09:46 周三」。
String museClockLabel(DateTime local) => '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')} ${museWeekdayNames[local.weekday - 1]}';

/// 出口比本机早 / 晚多少：「晚 16 小时」「早 1 小时 30 分」「同一时间」。
String museTimeDiffLabel(Duration exitOffset, Duration homeOffset) {
  final d = exitOffset - homeOffset;
  if (d == Duration.zero) return '同一时间';
  final m = d.inMinutes.abs();
  final h = m ~/ 60, r = m % 60;
  final amount = [if (h > 0) '$h 小时', if (r > 0) '$r 分'].join(' ');
  // 先取出「晚 / 早」再拼：字面量单独成串，繁体生成器与字体子集才收得到这两个字
  final word = d.isNegative ? '晚' : '早';
  return '$word $amount';
}

/// 估算本机所在城市：系统地区（如 CN、JP）的代表城市且时区对得上 → 它；否则第一个当前偏移一致的地区
/// （东八区先取上海）；都没有 → 上海。不读定位权限、不联网。
MuseCity museGuessHomeCity({required Duration offset, String? country, DateTime? utc}) {
  final now = utc ?? DateTime.now().toUtc();
  bool fits(MuseCity c) => museUtcOffsetOf(c, now) == offset;
  final code = country?.trim().toUpperCase();
  final byCountry = code == null ? null : museRegionCities[code];
  if (byCountry != null && fits(byCountry)) return byCountry;
  if (fits(museHomeCity)) return museHomeCity;
  for (final c in museRegionCities.values) {
    if (fits(c)) return c;
  }
  return museHomeCity;
}
