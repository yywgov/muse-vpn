// 穿云 1.44.0「环球航线地球」的几何（globe_geo.dart）：大圆距离、太阳直射点、夏令时与当地时间、本机城市估算、
// 正交投影的可见半球裁剪与晨昏球冠。
// Part of 穿云 (GPLv3).

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/muse/home/muse_home_page.dart' show museThousands;
import 'package:hiddify/features/muse/home/route_map/globe_geo.dart';
import 'package:hiddify/features/muse/home/route_map/route_geo.dart';

const _la = MuseCity('洛杉矶', 'US', 34.05, -118.24);
const _sydney = MuseCity('悉尼', 'AU', -33.87, 151.21);
const _london = MuseCity('伦敦', 'GB', 51.51, -0.13);

void main() {
  group('距离', () {
    test('上海 → 洛杉矶约 10,4xx km；同一点 0；对跖点约 20,015 km', () {
      final km = museGreatCircleKm(museHomeCity.point, _la.point);
      expect(km, inInclusiveRange(10380, 10500));
      expect(museGreatCircleKm(_la.point, _la.point), 0);
      expect(museGreatCircleKm(const MuseGeoPoint(0, 0), const MuseGeoPoint(0, 180)), closeTo(20015, 2));
      expect(museThousands(10435), '10,435');
      expect(museThousands(980), '980');
      expect(museThousands(1000000), '1,000,000');
    });
    test('球面插值：两端是端点，中点到两端距离相等', () {
      final mid = museSlerp(museHomeCity.point, _la.point, 0.5);
      expect(museGreatCircleKm(mid, museHomeCity.point), closeTo(museGreatCircleKm(mid, _la.point), 2));
      expect(museGreatCircleKm(museSlerp(museHomeCity.point, _la.point, 0), museHomeCity.point), 0);
    });
  });

  group('太阳', () {
    test('夏至正午（UTC）直射点约北纬 23.4°、经度约 0°；春分约在赤道', () {
      final s = museSubsolarPoint(DateTime.utc(2026, 6, 21, 12));
      expect(s.lat, closeTo(23.44, 0.3));
      expect(s.lon, closeTo(0, 2));
      final e = museSubsolarPoint(DateTime.utc(2026, 3, 20, 12));
      expect(e.lat.abs(), lessThan(1));
      final w = museSubsolarPoint(DateTime.utc(2026, 12, 21, 0));
      expect(w.lat, closeTo(-23.44, 0.3));
      expect(w.lon, closeTo(180, 2.5).or(closeTo(-180, 2.5)));
    });
    test('北京时间 2026-12-31 01:46：上海是夜里，洛杉矶是白天', () {
      final now = DateTime.utc(2026, 12, 30, 17, 46);
      expect(museIsDaytime(museHomeCity.point, now), isFalse);
      expect(museIsDaytime(_la.point, now), isTrue);
      final anti = museAntisolar(museSubsolarPoint(now));
      expect(museGreatCircleKm(anti, museSubsolarPoint(now)), closeTo(20015, 2));
    });
  });

  group('当地时间', () {
    test('夏令时：洛杉矶冬 −8 夏 −7；伦敦冬 0 夏 +1；悉尼一月 +11 七月 +10；上海全年 +8', () {
      expect(museUtcOffsetOf(_la, DateTime.utc(2026, 12, 30)), const Duration(hours: -8));
      expect(museUtcOffsetOf(_la, DateTime.utc(2026, 7, 1)), const Duration(hours: -7));
      expect(museUtcOffsetOf(_london, DateTime.utc(2026, 1, 15)), Duration.zero);
      expect(museUtcOffsetOf(_london, DateTime.utc(2026, 7, 1)), const Duration(hours: 1));
      expect(museUtcOffsetOf(_sydney, DateTime.utc(2026, 1, 15)), const Duration(hours: 11));
      expect(museUtcOffsetOf(_sydney, DateTime.utc(2026, 7, 1)), const Duration(hours: 10));
      expect(museUtcOffsetOf(museHomeCity, DateTime.utc(2026, 7, 1)), const Duration(hours: 8));
    });
    test('切换时刻：美国 2026-03-08 10:00 UTC 起夏令时，2026-11-01 09:00 UTC 起回到标准时', () {
      expect(museUtcOffsetOf(_la, DateTime.utc(2026, 3, 8, 9, 59)), const Duration(hours: -8));
      expect(museUtcOffsetOf(_la, DateTime.utc(2026, 3, 8, 10)), const Duration(hours: -7));
      expect(museUtcOffsetOf(_la, DateTime.utc(2026, 11, 1, 8, 59)), const Duration(hours: -7));
      expect(museUtcOffsetOf(_la, DateTime.utc(2026, 11, 1, 9)), const Duration(hours: -8));
      // 欧盟：3 月最后一个周日 01:00 UTC
      expect(museUtcOffsetOf(_london, DateTime.utc(2026, 3, 29, 0, 59)), Duration.zero);
      expect(museUtcOffsetOf(_london, DateTime.utc(2026, 3, 29, 1)), const Duration(hours: 1));
    });
    test('出口当地时间「09:46 周三」、时差「晚 16 小时」；半小时时区', () {
      final now = DateTime.utc(2026, 12, 30, 17, 46);
      expect(museClockLabel(museLocalTimeOf(_la, now)), '09:46 周三');
      expect(museTimeDiffLabel(museUtcOffsetOf(_la, now), museUtcOffsetOf(museHomeCity, now)), '晚 16 小时');
      const delhi = MuseCity('孟买', 'IN', 19.08, 72.88);
      expect(museTimeDiffLabel(museUtcOffsetOf(delhi, now), museUtcOffsetOf(museHomeCity, now)), '晚 2 小时 30 分');
      expect(museTimeDiffLabel(museUtcOffsetOf(_sydney, now), museUtcOffsetOf(museHomeCity, now)), '早 3 小时');
      expect(museTimeDiffLabel(Duration.zero, Duration.zero), '同一时间');
    });
    test('每个代表城市都有时区（不靠经度粗估）', () {
      for (final c in museRegionCities.values) {
        expect(museRegionZones.containsKey(c.region), isTrue, reason: c.region);
      }
    });
  });

  group('本机城市估算（不读定位、不联网）', () {
    final now = DateTime.utc(2026, 12, 30, 17, 46);
    test('东八区：系统地区是中国或认不出 → 上海；香港 / 台湾 → 当地', () {
      expect(museGuessHomeCity(offset: const Duration(hours: 8), country: 'CN', utc: now).name, '上海');
      expect(museGuessHomeCity(offset: const Duration(hours: 8), country: 'US', utc: now).name, '上海');
      expect(museGuessHomeCity(offset: const Duration(hours: 8), country: null, utc: now).name, '上海');
      expect(museGuessHomeCity(offset: const Duration(hours: 8), country: 'HK', utc: now).name, '香港');
      expect(museGuessHomeCity(offset: const Duration(hours: 8), country: 'TW', utc: now).name, '台北');
    });
    test('别的时区：地区对得上用地区，对不上按偏移找第一个', () {
      expect(museGuessHomeCity(offset: const Duration(hours: 9), country: 'KR', utc: now).name, '首尔');
      expect(museGuessHomeCity(offset: const Duration(hours: 9), country: null, utc: now).name, '东京');
      expect(museGuessHomeCity(offset: const Duration(hours: -8), country: 'US', utc: now).name, '洛杉矶');
      expect(museGuessHomeCity(offset: const Duration(minutes: 17), country: null, utc: now).name, '上海');
    });
  });

  group('正交投影与裁剪', () {
    const c = Offset(100, 100);
    const r = 80.0;
    test('视点正中的点在圆心、z = 1；背面的点 z < 0', () {
      final v = MuseGlobeView(const MuseGeoPoint(30, 120));
      final o = v.localOf(30, 120);
      expect(o.z, closeTo(1, 1e-9));
      expect(MuseGlobeView.screen(o, c, r), offsetMoreOrLessEquals(c));
      expect(v.localOf(-30, -60).z, lessThan(0));
      // 北在上：同经度更北的点在屏幕上方
      expect(MuseGlobeView.screen(v.localOf(50, 120), c, r).dy, lessThan(c.dy));
      // 东在右
      expect(MuseGlobeView.screen(v.localOf(30, 140), c, r).dx, greaterThan(c.dx));
    });
    test('环：整环在背面什么都不画；跨地平线的环裁到圆盘内并闭合', () {
      final v = MuseGlobeView(const MuseGeoPoint(0, 0));
      Float32List ring(double lon0, double lon1, double lat0, double lat1) => Float32List.fromList([lon0, lat0, lon1, lat0, lon1, lat1, lon0, lat1]);
      final back = Path();
      museGlobeAddRing(back, museGlobeRing(ring(150, 170, -10, 10), v), c, r);
      expect(back.getBounds().isEmpty, isTrue);
      final across = Path();
      museGlobeAddRing(across, museGlobeRing(ring(60, 120, -20, 20), v), c, r);
      final b = across.getBounds();
      expect(b.isEmpty, isFalse);
      // 没有超出球缘（圆弧的控制点可能在外，用命中判断）
      expect(across.contains(Offset(c.dx + r + 3, c.dy)), isFalse);
      expect(b.left, greaterThan(c.dx));
      expect(across.contains(Offset(c.dx + r * 0.95, c.dy)), isTrue, reason: '靠球缘的一块是陆地');
    });
    test('晨昏球冠：中心对着视点时盖住整个圆盘，在背面时一点不盖；斜着时恰好一半左右', () {
      final v = MuseGlobeView(const MuseGeoPoint(0, 0));
      final front = museGlobeCap(const MuseGeoPoint(0, 0), 90, v, c, r);
      final back = museGlobeCap(const MuseGeoPoint(0, 180), 90, v, c, r);
      final side = museGlobeCap(const MuseGeoPoint(0, 90), 90, v, c, r);
      var inFront = 0, inBack = 0, inSide = 0, total = 0;
      for (var x = -0.95; x <= 0.95; x += 0.05) {
        for (var y = -0.95; y <= 0.95; y += 0.05) {
          if (x * x + y * y > 0.9) continue;
          total++;
          final p = Offset(c.dx + x * r, c.dy + y * r);
          if (front.contains(p)) inFront++;
          if (back.contains(p)) inBack++;
          if (side.contains(p)) inSide++;
        }
      }
      expect(inFront, total);
      expect(inBack, 0);
      expect(inSide / total, closeTo(0.5, 0.08));
      // 东边一半（经度 90 那侧）在冠里
      expect(side.contains(Offset(c.dx + r * 0.5, c.dy)), isTrue);
      expect(side.contains(Offset(c.dx - r * 0.5, c.dy)), isFalse);
    });
    test('航线：两端落在城市上；中段抬升；视角从航线中点往南偏 18°', () {
      final aim = museGlobeAim(museHomeCity.point, _la.point);
      final mid = museSlerp(museHomeCity.point, _la.point, 0.5);
      expect(aim.lat, closeTo(math.min(45, mid.lat - museGlobeTilt), 1e-9));
      final v = MuseGlobeView(aim);
      final arc = museGlobeArc(museHomeCity.point, _la.point, v);
      final a = v.localOf(museHomeCity.lat, museHomeCity.lon);
      expect((arc.first - a).length, lessThan(1e-9));
      expect(arc[arc.length ~/ 2].length, greaterThan(1.05));
      expect(arc.every(museGlobeVisible), isTrue, reason: '上海 → 洛杉矶整条航线都在正面');
      // 屏幕上向上拱起
      final s0 = MuseGlobeView.screen(arc.first, c, r), s1 = MuseGlobeView.screen(arc.last, c, r), sm = MuseGlobeView.screen(arc[arc.length ~/ 2], c, r);
      expect(sm.dy, lessThan((s0.dy + s1.dy) / 2));
    });
  });

  test('几何文件纯 Dart（不引 Flutter 组件、不联网、不读定位），单文件 ≤ 1000 行', () {
    final geo = File('lib/features/muse/home/route_map/globe_geo.dart').readAsStringSync();
    expect(geo, isNot(contains('package:flutter/')));
    expect(geo, isNot(contains('HttpClient')));
    expect(geo, isNot(contains('geolocator')));
    for (final f in [
      'lib/features/muse/home/route_map/globe_geo.dart',
      'lib/features/muse/home/route_map/muse_globe.dart',
      'lib/features/muse/home/globe_card.dart',
      'lib/features/muse/home/muse_home_page.dart',
      'lib/features/muse/home/flight_home.dart',
    ]) {
      expect(File(f).readAsLinesSync().length, lessThanOrEqualTo(1000), reason: f);
    }
  });
}

extension on Matcher {
  Matcher or(Matcher other) => anyOf(this, other);
}
