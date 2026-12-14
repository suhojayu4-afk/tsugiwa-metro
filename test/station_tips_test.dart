import 'package:flutter_test/flutter_test.dart';
import 'package:tsugiwa_metro/features/guide/station_tips.dart';

import 'new_cities_test.dart' show loadCity;

void main() {
  for (final id in ['tokyo', 'tottori', 'fukuoka', 'sendai', 'osaka', 'sapporo']) {
    test('$id has a local travel hint for every station in every language', () {
      final city = loadCity(id);
      for (final station in city.stations.values) {
        final tip = travelTip(city, station.id);
        for (final lang in ['ja', 'ko', 'en']) {
          final text = tip.values[lang]!;
          expect(text, isNotEmpty, reason: station.id);
          expect(text, isNot(contains('{')));
          final destinations = [
            for (final walk in city.walksFrom(station.id)) city.station(walk.stationId).name.of(lang),
            for (final line in station.lines) city.line(line).name.of(lang),
          ];
          expect(destinations.any(text.contains), isTrue, reason: station.id);
        }
      }
    });
  }
}
