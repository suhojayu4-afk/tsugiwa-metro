import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tsugiwa_metro/data/models/route_map.dart';
import 'package:tsugiwa_metro/features/route_map/my_location.dart';

import 'tottori_city_test.dart' show loadTottori;

/// On the route map the user is shown anywhere on it, not only by a station:
/// from there they find their way to one.
void main() {
  final city = loadTottori();
  final map = RouteMapData.fromJson(
    jsonDecode(File('assets/cities/tottori/map.json').readAsStringSync()) as Map<String, dynamic>,
    const {},
  );

  test('in the hills south of Kurayoshi, far from any station, the user is still placed', () {
    // About 12 km south of 倉吉駅, in the mountains.
    const lat = 35.32, lng = 133.86;
    expect(placeOnMap(city, map, lat, lng), isNull); // the old 3 km limit
    final place = placeOnMap(city, map, lat, lng, maxMeters: 60000);
    expect(place, isNotNull);
    expect(place!.meters, greaterThan(5000));
    // South of the station on the drawing too.
    final kurayoshi = map.stopsOf('tottori.kurayoshi').first.position;
    expect(place.position.dy, greaterThan(kurayoshi.dy));
  });

  test('far outside the region the user is not on this map', () {
    expect(placeOnMap(city, map, 35.68, 139.76, maxMeters: 60000), isNull); // Tokyo
  });
}
