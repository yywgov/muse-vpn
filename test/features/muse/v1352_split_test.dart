// 穿云 1.35.2 #8：超过 1000 行的旧文件按卡片 / 职责拆成 part（行为不变），行数检查不留白名单。
// 生成代码（*.g.dart、*.freezed.dart、*.pb*.dart、lib/gen、内核绑定、drift 生成的 schema）不算手写文件。
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../support/library_source.dart';

bool _generated(String p) =>
    p.endsWith('.g.dart') ||
    p.endsWith('.freezed.dart') ||
    RegExp(r'\.pb[a-z]*\.dart$').hasMatch(p) ||
    p.startsWith('lib/gen/') ||
    p.contains('/generated/');

void main() {
  test('手写的 Dart 文件都不超过 1000 行（无白名单）', () {
    final over = <String>[];
    for (final root in ['lib', 'test', 'tool']) {
      for (final f in Directory(root).listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
        final p = f.path.replaceAll(r'\', '/');
        if (_generated(p)) continue;
        final n = f.readAsLinesSync().length;
        if (n > 1000) over.add('$p: $n');
      }
    }
    expect(over, isEmpty);
  });

  test('首页、弧线图、玻璃引擎拆成 part，类仍各只定义一次', () {
    const libs = {
      'lib/features/muse/home/muse_home_page.dart': ['hero_card.dart', 'tile_grid.dart', 'tile_extras.dart'],
      'lib/features/muse/home/route_map/muse_route_map.dart': ['route_motion.dart', 'route_painters.dart', 'route_layers.dart'],
      'lib/features/muse/glass/muse_glass.dart': ['glass_dialogs.dart', 'glass_menu.dart'],
    };
    libs.forEach((lib, parts) {
      final main = File(lib).readAsStringSync();
      for (final part in parts) {
        expect(main, contains("part '$part';"), reason: lib);
        final src = File('${File(lib).parent.path}/$part').readAsStringSync();
        expect(src, contains("part of '${lib.split('/').last}';"), reason: part);
        expect(src.contains(RegExp(r'^import ', multiLine: true)), isFalse, reason: part);
      }
    });
    final home = museLibrarySource('lib/features/muse/home/muse_home_page.dart');
    for (final c in ['MuseHomePage', 'MuseHeroCard', 'MuseStartButton', 'MuseTileGrid', '_ExitTile', '_EmptyState', 'MuseStagger']) {
      expect(RegExp('class $c ').allMatches(home).length, 1, reason: c);
    }
    final map = museLibrarySource('lib/features/muse/home/route_map/muse_route_map.dart');
    for (final c in ['MuseRouteMap', 'MuseRouteMapState', '_ArcPainter', 'MuseMapLook', 'MuseDotLayer', '_HighlightPainter']) {
      expect(RegExp('class $c ').allMatches(map).length, 1, reason: c);
    }
    final glass = museLibrarySource('lib/features/muse/glass/muse_glass.dart');
    for (final c in ['GlassSurface', 'RenderMuseGlass', 'MuseGlassDialogHost', 'MuseGlassSheet', 'MuseGlassMenuPanel', 'RenderMuseGrow']) {
      expect(RegExp('class $c ').allMatches(glass).length, 1, reason: c);
    }
  });
}
