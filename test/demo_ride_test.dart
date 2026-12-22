import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tsugiwa_metro/data/models/city.dart';
import 'package:tsugiwa_metro/features/trip/demo_ride.dart';
import 'package:tsugiwa_metro/features/trip/location_source.dart';
import 'package:tsugiwa_metro/features/trip/route_finder.dart';
import 'package:tsugiwa_metro/features/trip/trip_controller.dart';
import 'package:tsugiwa_metro/features/trip/trip_estimator.dart';
import 'package:tsugiwa_metro/features/trip/trip_plan.dart';
import 'package:tsugiwa_metro/platform/live_status_bridge.dart';

CityData _tokyo() {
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

class _FakeLocation implements LocationSource {
  final fixes = StreamController<GpsFix>.broadcast();
  @override
  Future<bool> ensurePermission() async => true;
  @override
  Future<bool> hasPermission() async => true;
  @override
  Future<GpsFix?> currentFix() async => null;
  @override
  Stream<GpsFix> watch({GpsPower power = GpsPower.precise, bool background = false}) => fixes.stream;
  @override
  Stream<double> heading() => const Stream.empty();
}

void main() {
  final tokyo = _tokyo();

  testWidgets('the demo ride reaches its get-off alert in about a minute, at 3 am too, and gives nothing', (
    tester,
  ) async {
    var now = DateTime.utc(2026, 12, 22, 18); // 03:00 in Japan
    final c = demoRide(tokyo, 'en', bridge: const NoopLiveStatusBridge(), clock: () => now);
    expect([for (final s in c.plan.stops) tokyo.station(s.stationId).name.ja], ['東京', '有楽町', '新橋', '浜松町']);
    final events = <TripEvent>[];
    c.events.listen(events.add);
    c.start();
    var sec = 0;
    while (!c.snapshot.arrived && sec < 120) {
      now = now.add(const Duration(seconds: 1));
      sec++;
      await tester.pump(const Duration(seconds: 1));
    }
    expect(events, [TripEvent.approaching, TripEvent.arrived]);
    expect(sec, inInclusiveRange(60, 80));
    expect(c.reward, isNull);
    expect(c.canSwitchTrain, isFalse);
    c.dispose();
  });

  testWidgets('a phone in another country does not hold the ride at the first station', (tester) async {
    var now = DateTime.utc(2026, 12, 22, 1); // 10:00 in Japan
    final loc = _FakeLocation();
    final line = tokyo.line('tokyo.yamanote');
    final route = RouteResult([RouteLeg(lineId: line.id, forward: true, stationIds: line.stations.sublist(0, 4))]);
    final c = TripController(
      city: tokyo,
      plan: TripPlan.build(tokyo, route, DateTime(2026, 12, 22, 10), realTrains: false),
      lang: 'en',
      location: loc,
      bridge: const NoopLiveStatusBridge(),
      clock: () => now,
    );
    final events = <TripEvent>[];
    c.events.listen(events.add);
    c.start();
    await tester.pump();
    while (!c.snapshot.arrived && now.isBefore(DateTime.utc(2026, 12, 22, 2))) {
      now = now.add(const Duration(seconds: 10));
      // Cupertino.
      loc.fixes.add(GpsFix(lat: 37.33, lng: -122.03, accuracyM: 10, time: now));
      await tester.pump(const Duration(seconds: 1));
      expect(c.approaching, isFalse);
    }
    expect(c.farAway, isTrue);
    expect(events, [TripEvent.approaching, TripEvent.arrived]);
    expect(c.rideConfirmed, isFalse);
    c.dispose();
  });
}
