// The fine zoom tiles (tools/tottori/build_fine.py) on the route map as the
// app draws them: Yonago, Kaike and Sakaiminato at a few zooms, into
// docs/captures/map_fine/.
//   flutter test test/tools/render_fine_map.dart
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsugiwa_metro/data/models/route_map.dart';

import '../tottori_city_test.dart' show loadTottori;
import '../trip_logic_test.dart' show loadTokyo;
import 'render_map_polish.dart' show renderMap;

void main() {
  testWidgets('render', (tester) async {
    await tester.runAsync(() async {
      for (final (family, file) in [('DotGothic16', 'DotGothic16-Regular.ttf'), ('Galmuri11', 'Galmuri11.ttf')]) {
        final font = FontLoader(family)..addFont(rootBundle.load('assets/fonts/$file'));
        await font.load();
      }
      final city = loadTottori();
      final map = RouteMapData.fromJson(
        jsonDecode(File('assets/cities/tottori/map.json').readAsStringSync()) as Map<String, dynamic>,
        const {},
      );
      final out = Directory('docs/captures/map_fine')..createSync(recursive: true);
      Offset at(String id) => map.stopsOf(id).first.position;
      final shots = <(String, Offset, double)>[
        ('yonago_0.8', at('tottori.yonago'), 0.8),
        ('yonago_1.6', at('tottori.yonago'), 1.6),
        ('yonago_4', at('tottori.yonago'), 4),
        ('sakaiminato_2', at('tottori.sakaiminato'), 2),
        ('airport_2', at('tottori.yonago_kuko'), 2),
        // Round the edges of the detailed ground: past the tiles, the outer picture.
        ('outer_south_kurayoshi', at('tottori.kurayoshi') + const Offset(0, 900), 0.5),
        ('outer_east_tottori', at('tottori.tottori') + const Offset(900, 200), 0.5),
        ('outer_west_matsue', at('tottori.yonago') + const Offset(-900, 100), 0.5),
        ('outer_south_chizu', at('tottori.chizu') + const Offset(0, 500), 0.8),
        ('tottori_1.6', at('tottori.tottori'), 1.6),
        ('sakaiminato_3', at('tottori.sakaiminato'), 3),
        ('tottori_0.6', at('tottori.tottori'), 0.6),
        ('kurayoshi_1.6', at('tottori.kurayoshi'), 1.6),
      ];
      for (final (name, centre, scale) in shots) {
        final img = await renderMap(map: map, city: city, center: centre, scale: scale, size: const ui.Size(390, 520));
        final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
        File('${out.path}/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
      }

      // Central Tokyo.
      final tokyo = loadTokyo();
      final tmap = RouteMapData.fromJson(
        jsonDecode(File('assets/cities/tokyo/map.json').readAsStringSync()) as Map<String, dynamic>,
        const {},
      );
      Offset tat(String id) => tmap.stopsOf(id).first.position;
      for (final (name, centre, scale) in <(String, Offset, double)>[
        ('tokyo_1', tat('tokyo.tokyo'), 1),
        ('tokyo_2.5', tat('tokyo.tokyo'), 2.5),
        ('shinjuku_2', tat('tokyo.shinjuku'), 2),
        ('shibuya_4', tat('tokyo.shibuya'), 4),
        ('ueno_2', tat('tokyo.ueno'), 2),
        ('edge_0.9', tat('tokyo.ikebukuro'), 0.9),
        ('kudanshita_2', tat('tokyo.kudanshita'), 2),
        ('nagatacho_2', tat('tokyo.nagatacho'), 2),
      ]) {
        final img = await renderMap(map: tmap, city: tokyo, center: centre, scale: scale, size: const ui.Size(390, 520));
        final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
        File('${out.path}/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
      }
    });
  });
}
