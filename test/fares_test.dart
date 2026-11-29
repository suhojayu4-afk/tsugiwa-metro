import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tsugiwa_metro/data/fares.dart';
import 'package:tsugiwa_metro/features/trip/route_finder.dart';

import 'tottori_city_test.dart' show loadTottori;

void main() {
  final city = loadTottori();
  final fares = FareData.fromJson(
    jsonDecode(File('assets/cities/tottori/fares.json').readAsStringSync()) as Map<String, dynamic>,
  );
  RouteResult leg(String line, List<String> ids) => RouteResult([
    RouteLeg(lineId: 'tottori.$line', stationIds: [for (final s in ids) 'tottori.$s'], forward: true),
  ]);

  test('鳥取–米子 by limited express: fare 1,690 + unreserved fee 1,200 (checked in the research)', () {
    final f = fares.estimate(leg('matsukaze', ['tottori', 'kurayoshi', 'yonago']))!;
    expect(f.yen, 1690);
    expect(f.expressYen, 1200);
    expect(f.total, 2890);
  });

  test('the 境線 is a local line, ICOCA works on it', () {
    final route = RouteFinder(city).find('tottori.yonago', 'tottori.sakaiminato')!;
    final f = fares.estimate(route)!;
    expect(f.expressYen, 0);
    expect(f.ic, 'yes');
    expect(f.yen, greaterThan(200));
    expect(f.yen, lessThan(500));
  });

  test('若桜鉄道 from its own table', () {
    final f = fares.estimate(leg('wakasa', ['koge', 'wakasa']))!;
    expect(f.yen, greaterThan(400));
    expect(f.ic, 'no');
  });

  test('a stretch with no fare data gives no estimate', () {
    expect(fares.estimate(leg('chizukyu', ['koi_yamagata', 'yamasato'])), isNull);
  });
}
