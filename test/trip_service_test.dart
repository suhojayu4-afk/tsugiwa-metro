import 'package:flutter_test/flutter_test.dart';
import 'package:tsugiwa_metro/core/localized_text.dart';
import 'package:tsugiwa_metro/data/models/city.dart';
import 'package:tsugiwa_metro/data/models/train_run.dart';
import 'package:tsugiwa_metro/data/realtime/train_status.dart';
import 'package:tsugiwa_metro/features/trip/route_finder.dart';
import 'package:tsugiwa_metro/features/trip/trip_service.dart';
import 'package:tsugiwa_metro/features/trip/trip_controller.dart';
import 'package:tsugiwa_metro/features/trip/location_source.dart';
import 'package:tsugiwa_metro/platform/live_status_bridge.dart';

import 'tools/region_fixture.dart';
import 'trip_logic_test.dart' show loadTokyo;

void main() {
  final city = loadTokyo();
  DateTime at(int minute) => DateTime.utc(2026, 12, 15, 0, minute);
  for (final id in ['tokyo', 'osaka', 'fukuoka', 'sapporo', 'sendai', 'tottori']) {
    test('$id blocks out-of-service tracking, including the boarded shortcut', () {
      final data = loadRegion(id);
      final line = data.lines.first;
      final route = RouteResult([RouteLeg(lineId: line.id, forward: true, stationIds: line.stations.take(2).toList())]);
      if (id == 'tottori') {
        expect(checkTripStart(data, route, at(720)).block, ServiceBlock.unverified);
        expect(checkTripStart(data, route, at(720), boarded: true).plan, isNotNull);
        return;
      }
      final tt = data.timetables[line.id]!;
      for (final boarded in [true, false]) {
        for (final minute in [tt.firstTrainMin - 1, tt.lastTrainMin + 1, 180]) {
          expect(checkTripStart(data, route, at(minute), boarded: boarded).plan, isNull);
        }
        for (final minute in [tt.firstTrainMin, tt.lastTrainMin, 720]) {
          expect(checkTripStart(data, route, at(minute), boarded: boarded).plan, isNotNull);
        }
      }
    });
  }
  const leg = RouteLeg(lineId: 'tokyo.ginza', forward: true, stationIds: ['tokyo.shibuya', 'tokyo.omote_sando']);
  final ids = city.line(leg.lineId).stations;
  final route = RouteResult([RouteLeg(lineId: leg.lineId, forward: true, stationIds: ids.take(2).toList())]);
  TrainRun run(int minute) => TrainRun(
    no: '$minute',
    kind: '',
    name: '',
    to: ids[1],
    stops: [TrainStop(ids.first, minute, minute), TrainStop(ids[1], minute + 4, minute + 4)],
  );
  final runs = [run(330), run(1450)];
  final exact = CityData(
    id: city.id,
    name: city.name,
    lines: city.lines,
    stations: city.stations,
    timetables: city.timetables,
    trains: {
      leg.lineId: LineTrains(weekday: runs, holiday: [run(380)]),
    },
  );
  test('directional first train, overnight last train and tomorrow', () {
    expect(checkTripStart(exact, route, at(329)).block, ServiceBlock.beforeFirst);
    expect(checkTripStart(exact, route, at(330)).plan, isNotNull);
    expect(checkTripStart(exact, route, at(1450)).plan, isNotNull);
    expect(checkTripStart(exact, route, at(1451)).block, ServiceBlock.ended);
    expect(checkTripStart(exact, route, at(720), chosen: TrainDeparture(runs.first, 0, 1440)).plan, isNull);
    expect(checkTripStart(exact, route, at(720), chosen: TrainDeparture(runs.first, 0, 0)).plan, isNull);
    expect(checkTripStart(exact, route, DateTime.utc(2026, 12, 19, 6)).first, 380);
  });
  testWidgets('boarding early preserves the departure and arrival clock', (tester) async {
    final now = at(1447);
    final plan = checkTripStart(exact, route, now).plan!;
    final c = TripController(
      city: exact,
      plan: plan,
      lang: 'ko',
      bridge: const NoopLiveStatusBridge(),
      location: const NoLocationSource(),
      clock: () => now.subtract(const Duration(hours: 9)),
      waitingToBoard: true,
    );
    c.start();
    await tester.pump();
    c.boardNow();
    expect(c.snapshot.elapsedSec, 0);
    expect(c.plan.stops.first.departSec, 180);
    expect(c.snapshot.atStation, true);
    c.dispose();
  });

  test('the second leg cannot fall through to tomorrow after the last connection', () {
    final next = RouteLeg(lineId: leg.lineId, forward: true, stationIds: ids.sublist(1, 3));
    final transfer = RouteResult([...route.legs, next]);
    final second = TrainRun(
      no: 'transfer',
      kind: '',
      name: '',
      to: ids[2],
      stops: [TrainStop(ids[1], 350, 350), TrainStop(ids[2], 354, 354)],
    );
    final services = [...runs, second];
    final mixed = CityData(
      id: city.id,
      name: city.name,
      lines: city.lines,
      stations: city.stations,
      timetables: city.timetables,
      trains: {leg.lineId: LineTrains(weekday: services, holiday: services)},
    );
    expect(checkTripStart(mixed, transfer, at(330)).plan, isNotNull);
    expect(checkTripStart(mixed, transfer, at(1450)).block, ServiceBlock.ended);
  });

  testWidgets('waiting ends after the last train, but a moving ride is not stopped', (tester) async {
    for (final waiting in [true, false]) {
      var now = at(1450);
      final c = TripController(
        city: exact,
        plan: checkTripStart(exact, route, now).plan!,
        lang: 'ko',
        clock: () => now.subtract(const Duration(hours: 9)),
        location: const NoLocationSource(),
        bridge: const NoopLiveStatusBridge(),
        waitingToBoard: waiting,
      );
      final events = <TripEvent>[];
      c.events.listen(events.add);
      c.start();
      await tester.pump();
      now = at(1451);
      await tester.pump(const Duration(seconds: 1));
      expect(events.contains(TripEvent.serviceEnded), waiting);
      c.dispose();
    }
  });
  test('confirmed suspension blocks tracking, a delay or warning does not', () {
    final source = TrainStatusSource();
    addTearDown(source.dispose);
    for (final name in ['全線運休', '遅延', '運転見合わせの可能性あり']) {
      final status = LocalizedText({'ja': name});
      source.putExtra({leg.lineId: LineStatus(lineId: leg.lineId, normal: false, text: status, status: status)});
      expect(
        checkTripStart(city, route, at(720), status: source).block,
        name == '全線運休' ? ServiceBlock.suspended : null,
      );
    }
  });
}
