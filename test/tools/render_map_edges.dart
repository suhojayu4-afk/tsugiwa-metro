import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:tsugiwa_metro/data/models/route_map.dart';

import 'region_fixture.dart';
import 'render_map_polish.dart' show renderMap;

void main() {
  testWidgets('review the edges of all detailed regions', (tester) async {
    await tester.runAsync(() async {
      final out = Directory(Platform.environment['MAP_EDGE_OUT'] ?? 'docs/captures/map_edges')
        ..createSync(recursive: true);
      for (final id in [
        'osaka',
        'tokyo',
        'sendai',
        'fukuoka',
        'sapporo',
        'tottori',
      ]) {
        final city = loadRegion(id);
        final map = RouteMapData.fromJson(
          jsonDecode(File('assets/cities/$id/map.json').readAsStringSync()),
          const {},
        );
        for (final set in map.tileSets.where((s) => s.scale < 1)) {
          final key = '${id}_${set.prefix}';
          final area = set.area;
          // Match the original northern captures, before Osaka gained its edge column.
          final oldColumns = id == 'osaka' ? 5 : (area.width / set.span).ceil();
          for (final (side, center, scale) in [
            (
              'north',
              set.origin + Offset(oldColumns * set.span * .46, 55),
              1.8,
            ),
            ('west', area.centerLeft, 1.5),
            ('south', area.bottomCenter, 1.8),
            ('east', area.centerRight, 2.0),
            ('outer', area.topCenter - const Offset(0, 300), 1.8),
            ('night', area.topCenter, 1.2),
          ]) {
            final img = await renderMap(
              map: map,
              city: city,
              center: center,
              scale: scale,
              size: const Size(530, 440),
              night: side == 'night',
              names: false,
            );
            final bytes = await img.toByteData(format: ImageByteFormat.png);
            File('${out.path}/$key$side.png')
                .writeAsBytesSync(bytes!.buffer.asUint8List());
            img.dispose();
          }
        }
      }
    });
  });
}
