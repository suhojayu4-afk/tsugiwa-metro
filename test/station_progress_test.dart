import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:tsugiwa_metro/data/models/city.dart';
import 'package:tsugiwa_metro/features/trip/route_finder.dart';
import 'package:tsugiwa_metro/features/trip/trip_controller.dart';
import 'package:tsugiwa_metro/features/trip/trip_estimator.dart';
import 'package:tsugiwa_metro/features/trip/trip_plan.dart';
import 'package:tsugiwa_metro/platform/live_status_bridge.dart';

import 'trip_gps_test.dart' show FakeLocation;

/// Tokyo with the real trains from the ODPT Center (tools/build_odpt_trains.py).
CityData loadTokyoTrains() {
  dynamic read(String f) => jsonDecode(File('assets/cities/tokyo/$f').readAsStringSync());
  return CityData.fromJson(
    city: read('city.json') as Map<String, dynamic>,
    stations: read('stations.json') as List<dynamic>,
    lines: read('lines.json') as List<dynamic>,
    timetables: read('timetables.json') as Map<String, dynamic>,
    walks: read('walks.json') as List<dynamic>,
    throughs: read('through.json') as List<dynamic>,
    trains: read('trains.json') as Map<String, dynamic>,
  );
}

void main() {
  final city = loadTokyoTrains();
  final jst = DateTime(2026, 11, 24, 12, 0); // a Tuesday, noon (Japan time)
  final phone = jst.subtract(const Duration(hours: 9)); // the phone's clock (UTC)

  group('real timetables (ODPT)', () {
    test('subway, Toei, monorail lines have their trains, the rest keeps estimates', () {
      for (final id in ['tokyo.ginza', 'tokyo.toei_oedo', 'tokyo.yurikamome', 'tokyo.tsukuba_express']) {
        expect(city.trains[id], isNotNull, reason: id);
        expect(city.trains[id]!.weekday.length, greaterThan(200), reason: id);
        expect(city.trains[id]!.holiday.length, greaterThan(150), reason: id);
      }
      expect(city.trains['tokyo.yamanote'], isNull); // JR East: not on api.odpt.org
    });

    test('every real train runs forward in time and stops at stations of its line', () {
      for (final e in city.trains.entries) {
        final line = city.line(e.key);
        for (final r in [...e.value.weekday, ...e.value.holiday]) {
          expect(r.stops.length, greaterThanOrEqualTo(2));
          for (var k = 0; k < r.stops.length; k++) {
            final s = r.stops[k];
            expect(line.stations, contains(s.stationId));
            expect(s.departMin, greaterThanOrEqualTo(s.arriveMin));
            if (k > 0) expect(s.arriveMin, greaterThanOrEqualTo(r.stops[k - 1].departMin), reason: '${e.key} ${r.no}');
          }
        }
      }
    });

    test('Shibuya → Asakusa rides the real next Ginza train, about half an hour', () {
      final route = RouteFinder(city).find('tokyo.shibuya', 'tokyo.asakusa', at: jst)!;
      final plan = TripPlan.build(city, route, jst);
      expect(plan.timetabled, isTrue);
      final train = plan.trains.first!;
      expect(train.run.to, '浅草');
      // Leaves within a few minutes of noon (trains every 3 minutes).
      expect(plan.stops.first.departSec, inInclusiveRange(0, 5 * 60));
      expect(plan.rideSec / 60, inInclusiveRange(29, 36));
      for (var i = 1; i < plan.stops.length; i++) {
        expect(plan.stops[i].arriveSec, greaterThan(plan.stops[i - 1].departSec - 1));
      }
    });

    test('timetables.json says how often trains come from the same real trains', () {
      final tt = city.timetables['tokyo.ginza']!;
      expect(tt.headwayMinAt(DateTime(2026, 11, 24, 8, 30)), inInclusiveRange(2, 3)); // rush
      expect(tt.headwayMinAt(DateTime(2026, 11, 24, 23, 30)), inInclusiveRange(4, 8));
    });
  });

  group('the station on screen follows the ride', () {
    /// One ride on [lineId] from [from] to [to] (no route search: it would pick the subway).
    RouteResult on(String lineId, String from, String to) {
      final st = city.line(lineId).stations;
      final a = st.indexOf(from), b = st.indexOf(to);
      final ids = a < b ? st.sublist(a, b + 1) : st.sublist(b, a + 1).reversed.toList();
      return RouteResult([RouteLeg(lineId: lineId, forward: a < b, stationIds: ids)]);
    }

    // Stops of a tram are 300–500 m apart.
    test('half way between two close tram stops is between them, not at either', () {
      final plan = TripPlan.build(city, on('tokyo.toden_arakawa', 'tokyo.minowabashi', 'tokyo.waseda'), jst);
      for (var i = 2; i + 1 < math.min(plan.stops.length, 12); i++) {
        final a = city.station(plan.stops[i].stationId), b = city.station(plan.stops[i + 1].stationId);
        final mid = GpsFix(lat: (a.lat + b.lat) / 2, lng: (a.lng + b.lng) / 2, accuracyM: 20, time: phone);
        final e = gpsElapsed(plan, city, mid, plan.stops[i].arriveSec)!;
        final s = estimateTrip(plan, e, jst);
        expect(s.currentIndex, i, reason: 'stop $i');
        expect(s.atStation, isFalse, reason: 'stop $i');
      }
    });

    Future<void> ride(WidgetTester tester, String lineId, String from, String to, {required int lateSec}) async {
      final route = on(lineId, from, to);
      expect(TripPlan.build(city, route, jst).timetabled, isTrue);
      final plan = TripPlan.build(city, route, jst);
      final loc = FakeLocation();
      var now = phone;
      final c = TripController(
        city: city,
        plan: plan,
        lang: 'ja',
        location: loc,
        bridge: const NoopLiveStatusBridge(),
        clock: () => now,
      );
      var arrived = 0;
      c.events.listen((e) {
        if (e == TripEvent.arrived) arrived++;
      });
      c.start();
      await tester.pump();

      // Where the real train is [e] seconds into the plan (it runs [lateSec] late).
      (double, double, int) truth(int e) {
        final t = e - lateSec;
        final st = plan.stops;
        if (t <= st.first.departSec) {
          final s = city.station(st.first.stationId);
          return (s.lat, s.lng, 0);
        }
        for (var i = 0; i < plan.lastIndex; i++) {
          final a = st[i], b = st[i + 1];
          final sa = city.station(a.stationId), sb = city.station(b.stationId);
          if (t <= a.departSec) return (sa.lat, sa.lng, i);
          if (t < b.arriveSec) {
            final f = (t - a.departSec) / (b.arriveSec - a.departSec);
            return (sa.lat + (sb.lat - sa.lat) * f, sa.lng + (sb.lng - sa.lng) * f, i);
          }
        }
        final s = city.station(st.last.stationId);
        return (s.lat, s.lng, plan.lastIndex);
      }

      final rnd = math.Random(7);
      var shown = 0, exact = 0, samples = 0;
      final seen = <int>{};
      for (var e = 0; e <= plan.totalSec + lateSec + 120 && arrived == 0; e += 5) {
        now = phone.add(Duration(seconds: e));
        if (e % 15 == 0) {
          final (lat, lng, _) = truth(e);
          // ±40 m of GPS noise.
          final n = 40 / 111000;
          loc.fixes.add(
            GpsFix(
              lat: lat + (rnd.nextDouble() - 0.5) * 2 * n,
              lng: lng + (rnd.nextDouble() - 0.5) * 2 * n,
              accuracyM: 25,
              time: now,
            ),
          );
        }
        // Once, a stray fix back at the station before (it must not turn the screen back).
        if (e == plan.stops[plan.lastIndex ~/ 2].arriveSec + lateSec + 40) {
          final back = city.station(plan.stops[plan.lastIndex ~/ 2 - 1].stationId);
          loc.fixes.add(GpsFix(lat: back.lat, lng: back.lng, accuracyM: 20, time: now));
        }
        await tester.pump(const Duration(seconds: 5));
        final s = c.snapshot.currentIndex;
        expect(s, greaterThanOrEqualTo(shown), reason: 'went back at ${e}s: $shown → $s');
        shown = s;
        seen.add(s);
        if (e > 30) {
          final (lat, lng, want) = truth(e);
          samples++;
          // Right, or already at the next stop when the train is pulling in
          // (within a platform's length of it).
          final next = city.station(plan.stops[math.min(want + 1, plan.lastIndex)].stationId);
          final pullingIn = s == want + 1 && distanceMeters(lat, lng, next.lat, next.lng) <= 90;
          if (s == want || pullingIn) exact++;
          expect((s - want).abs(), lessThanOrEqualTo(1), reason: 'at ${e}s showed $s, the train is at $want');
        }
      }
      expect(arrived, 1);
      expect(seen, containsAll(List.generate(plan.lastIndex + 1, (i) => i)));
      expect(exact / samples, greaterThan(0.9), reason: '$exact / $samples exact');
      c.cancel();
      c.dispose();
    }

    testWidgets('Yurikamome (above ground), train 2 minutes late, GPS noise', (tester) async {
      await ride(tester, 'tokyo.yurikamome', 'tokyo.shimbashi', 'tokyo.toyosu', lateSec: 120);
    });

    testWidgets('Toden Arakawa (stops close together), on time', (tester) async {
      await ride(tester, 'tokyo.toden_arakawa', 'tokyo.minowabashi', 'tokyo.oji_ekimae', lateSec: 0);
    });

    testWidgets('Tsukuba Express (fast), a minute early', (tester) async {
      await ride(tester, 'tokyo.tsukuba_express', 'tokyo.akihabara', 'tokyo.moriya', lateSec: -60);
    });
  });
}
