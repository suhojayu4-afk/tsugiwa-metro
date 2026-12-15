import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tsugiwa_metro/data/models/route_map.dart';

void main() {
  Map<String, dynamic> read(String path) => jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;
  final map = RouteMapData.fromJson(read('assets/cities/tokyo/map.json'), read('assets/cities/tokyo/tips.json'));
  final lines = (jsonDecode(File('assets/cities/tokyo/lines.json').readAsStringSync()) as List)
      .cast<Map<String, dynamic>>();

  for (final city in ['tokyo', 'osaka', 'tottori', 'fukuoka', 'sendai', 'sapporo']) {
    test('$city detail zoom ends at the last actual pixel, including partial tiles', () {
      final data = RouteMapData.fromJson(read('assets/cities/$city/map.json'), const {});
      for (final set in data.tileSets.where((s) => s.scale < 1)) {
        expect(data.layersAt(set.from), contains(set));
        expect(data.layersAt(set.from - 0.001), isNot(contains(set)));
        expect(data.hasDetailAt(set.area.center), isTrue);
        expect(data.hasDetailAt(set.area.bottomRight), isFalse);
        final width = (set.area.width / set.scale).round();
        final height = (set.area.height / set.scale).round();
        for (var y = 0; y * set.size < height; y++) {
          for (var x = 0; x * set.size < width; x++) {
            final file = File(set.asset(x, y)!);
            // PNG IHDR dimensions are big-endian, immediately after the chunk type.
            final header = ByteData.sublistView(file.readAsBytesSync());
            expect(header.getUint32(16), (width - x * set.size).clamp(1, set.size), reason: file.path);
            expect(header.getUint32(20), (height - y * set.size).clamp(1, set.size), reason: file.path);
          }
        }
      }
    });

    test('$city map stops match the service order and sit on the track', () {
      final base = 'assets/cities/$city';
      final data = RouteMapData.fromJson(read('$base/map.json'), const {});
      final routes = (jsonDecode(File('$base/lines.json').readAsStringSync()) as List).cast<Map<String, dynamic>>();
      final stations = (jsonDecode(File('$base/stations.json').readAsStringSync()) as List)
          .cast<Map<String, dynamic>>();
      expect(data.stations.keys, unorderedEquals(stations.map((s) => s['id'])));
      expect(data.lines, hasLength(routes.length));
      for (final route in routes) {
        final line = data.lines.singleWhere((l) => l.lineId == route['id']);
        expect(line.stops.keys, orderedEquals(route['stations'] as List), reason: line.lineId);
        expect(line.closed, route['loop']);
        final path = [...line.path, if (line.closed) line.path.first];
        for (final stop in line.stops.values) {
          final onLine = Iterable.generate(path.length - 1).any((i) {
            final d = path[i + 1] - path[i];
            if (d.distanceSquared == 0) return false;
            final p = stop.position - path[i];
            final t = ((p.dx * d.dx + p.dy * d.dy) / d.distanceSquared).clamp(0.0, 1.0);
            return (p - d * t).distance <= 0.02;
          });
          expect(onLine, isTrue, reason: '${line.lineId} at ${stop.position}');
        }
      }
    });
  }

  test('every station of every line has a place on the map', () {
    for (final line in lines) {
      final drawn = map.lines.firstWhere((l) => l.lineId == line['id']);
      for (final id in (line['stations'] as List).cast<String>()) {
        expect(drawn.stops[id], isNotNull, reason: '$id on ${line['id']}');
      }
    }
  });

  test('lines only use straight and 45° segments', () {
    for (final line in map.lines) {
      final pts = [...line.path, if (line.closed) line.path.first];
      for (var i = 0; i + 1 < pts.length; i++) {
        final d = pts[i + 1] - pts[i];
        final straight = d.dx.abs() < 0.5 || d.dy.abs() < 0.5;
        final diagonal = (d.dx.abs() - d.dy.abs()).abs() < 0.5;
        expect(straight || diagonal, isTrue, reason: '${line.lineId} segment $i: $d');
      }
    }
  });

  test('hanami spots change with the season in Japan; every decor picture exists', () {
    // 9 Nov 16:00 UTC is already 10 Nov 01:00 in Japan.
    expect(RouteMapData.seasonOf(DateTime.utc(2026, 11, 9, 16)), 'autumn');
    expect(RouteMapData.seasonOf(DateTime.utc(2026, 4, 1)), 'spring');
    expect(RouteMapData.seasonOf(DateTime.utc(2026, 7, 1)), 'other');
    Iterable<String> pics(DateTime t) =>
        RouteMapData.fromJson(read('assets/cities/tokyo/map.json'), const {}, now: t).decor.map((d) => d.image);
    final spring = pics(DateTime.utc(2026, 4, 1)), autumn = pics(DateTime.utc(2026, 11, 20));
    final summer = pics(DateTime.utc(2026, 7, 1));
    expect(spring.where((p) => p.contains('sakura_')), isNotEmpty);
    expect(autumn.where((p) => p.contains('momiji_')), isNotEmpty);
    expect(summer.where((p) => p.contains('sakura_') || p.contains('momiji_')), isEmpty);
    for (final p in {...spring, ...autumn, ...summer}) {
      expect(File(p).existsSync(), isTrue, reason: p);
    }
  });

  test('station card knows the neighbourhood and ward', () {
    expect(map.areaOf('tokyo.ginza', 'ja'), '銀座 · 中央区');
    expect(map.areaOf('tokyo.ginza', 'ko'), '긴자 · 주오구');
    expect(map.areaOf('tokyo.tokyo', 'en'), 'Marunouchi · Chiyoda');
    expect(map.areaOf('nowhere', 'ja'), isNull);
  });

  test('transfer stations are drawn on both lines; landmarks and tips are valid', () {
    for (final id in ['tokyo.ueno', 'tokyo.kanda', 'tokyo.shimbashi', 'tokyo.shibuya']) {
      expect(map.stopsOf(id).length, greaterThanOrEqualTo(2), reason: id);
    }
    for (final lm in map.landmarks) {
      expect(File(lm.image).existsSync(), isTrue, reason: lm.image);
    }
    expect(File(map.terrainImage).existsSync(), isTrue);
    final stationIds = {for (final l in lines) ...(l['stations'] as List).cast<String>()};
    expect(stationIds.containsAll(map.tips.keys), isTrue);
    expect(map.tips['tokyo.ueno'], isNotEmpty);
  });
}
