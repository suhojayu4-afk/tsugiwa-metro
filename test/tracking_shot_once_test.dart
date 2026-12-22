import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsugiwa_metro/data/models/city.dart';
import 'package:tsugiwa_metro/data/models/timetable.dart';
import 'package:tsugiwa_metro/data/models/train_run.dart';
import 'package:tsugiwa_metro/features/trip/location_source.dart';
import 'package:tsugiwa_metro/features/trip/route_finder.dart';
import 'package:tsugiwa_metro/features/trip/trip_controller.dart';
import 'package:tsugiwa_metro/features/trip/trip_estimator.dart';
import 'package:tsugiwa_metro/features/trip/trip_screen.dart';
import 'package:tsugiwa_metro/features/trip/trip_service.dart';
import 'package:tsugiwa_metro/features/trip/widgets/tracking_intro.dart';
import 'package:tsugiwa_metro/features/trip/widgets/trip_scene_view.dart';
import 'package:tsugiwa_metro/l10n/app_localizations.dart';
import 'package:tsugiwa_metro/platform/live_status_bridge.dart';

// One trip plays at most one platform shot and one departure shot, however
// often the picture is scrolled out of the list and back.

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

CityData _loadTokyo() {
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

final tokyo = _loadTokyo();

/// One tracking of a long route (Shibuya → Asakusa) on the real trip screen.
class _Trip {
  _Trip(this.tester, {required bool boarded, int startAfterDeparture = -300}) {
    final noon = DateTime.utc(2026, 11, 17, 3); // 12:00 JST, a Tuesday
    route = RouteFinder(tokyo).find('tokyo.shibuya', 'tokyo.asakusa', at: _jst(noon))!;
    final leg = route.legs.first;
    train = tokyo.trains[leg.lineId]!
        .candidates(leg.stationIds.first, leg.stationIds.last, _jst(noon),
            upcoming: 12, allowedStations: leg.stationIds.toSet())
        .firstWhere((d) => d.dayOffsetMin == 0 && d.departMin >= LineTimetable.serviceMinute(_jst(noon)) + 10);
    departs = noon.add(Duration(minutes: train.departMin - LineTimetable.serviceMinute(_jst(noon))));
    now = departs.add(Duration(seconds: startAfterDeparture));
    c = TripController(
      city: tokyo,
      plan: checkTripStart(tokyo, route, _jst(now), chosen: train, boarded: boarded).plan!,
      lang: 'ko',
      location: location,
      bridge: const NoopLiveStatusBridge(),
      clock: () => now,
      trainLocked: true,
      waitingToBoard: !boarded,
    );
  }

  final WidgetTester tester;
  final location = _FakeLocation();
  late final RouteResult route;
  late final TrainDeparture train;
  late final DateTime departs;
  late DateTime now;
  late final TripController c;

  /// Every shot that was on screen, in order (a shot still playing counts once).
  final played = <TrackingShot>[];
  Element? _playing;

  static DateTime _jst(DateTime phone) => phone.toUtc().add(const Duration(hours: 9));

  Future<void> open({bool reduced = false}) async {
    tester.view.physicalSize = const Size(420, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ko'),
        localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) =>
            MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: reduced), child: child!),
        home: TripScreen(key: ObjectKey(c), controller: c),
      ),
    );
    _look();
    await pass(1);
  }

  void _look() {
    final found = find.byType(TripOpening, skipOffstage: false).evaluate();
    final element = found.isEmpty ? null : found.single;
    if (element != null && element != _playing) played.add((element.widget as TripOpening).shot);
    _playing = element;
  }

  /// Phone time and the app's frames run on together.
  Future<void> pass(int seconds) async {
    for (var i = 0; i < seconds * 4; i++) {
      now = now.add(const Duration(milliseconds: 250));
      await tester.pump(const Duration(milliseconds: 250));
      _look();
    }
  }

  /// Phone time jumps to [seconds] after the departure.
  Future<void> jump(int seconds) async {
    now = departs.add(Duration(seconds: seconds));
    await pass(2);
  }

  Future<void> _scroll(double Function(ScrollPosition) to) async {
    final list = find.descendant(of: find.byType(ListView).first, matching: find.byType(Scrollable)).first;
    final position = tester.state<ScrollableState>(list).position;
    // The list learns its full length as it is built.
    for (var i = 0; i < 8; i++) {
      position.jumpTo(to(position));
      await tester.pump(const Duration(milliseconds: 16));
      _look();
    }
  }

  Future<void> scrollAway() async {
    await _scroll((p) => p.maxScrollExtent);
    expect(find.byType(TripSceneView, skipOffstage: false), findsNothing, reason: 'the picture must leave the list');
  }

  Future<void> scrollBack() async {
    await _scroll((p) => 0);
    expect(find.byType(TripSceneView), findsOneWidget);
  }

  List<bool> get waitingFlags => [for (final s in played) s.waiting];

  Future<void> close() => tester.pumpWidget(const SizedBox.shrink());
}

const platformShot = true, departureShot = false;

void main() {
  testWidgets('waiting: a finished platform shot does not come back after scrolling', (tester) async {
    final trip = _Trip(tester, boarded: false);
    await trip.open();
    await trip.pass(4);
    expect(find.byType(TripOpening), findsNothing);
    expect(trip.waitingFlags, [platformShot]);
    for (var i = 0; i < 2; i++) {
      await trip.scrollAway();
      await trip.scrollBack();
      await trip.pass(1);
    }
    expect(trip.waitingFlags, [platformShot]);
    // The departure, seen on screen, still has its own shot.
    await trip.jump(1);
    expect(trip.waitingFlags, [platformShot, departureShot]);
    await trip.close();
  });

  testWidgets('riding: the departure shot does not come back after scrolling', (tester) async {
    final trip = _Trip(tester, boarded: false);
    await trip.open();
    await trip.jump(1);
    await trip.pass(4);
    expect(trip.waitingFlags, [platformShot, departureShot]);
    await trip.scrollAway();
    await trip.scrollBack();
    await trip.pass(1);
    expect(trip.waitingFlags, [platformShot, departureShot]);
    await trip.close();
  });

  testWidgets('a shot scrolled away while it plays is not played again', (tester) async {
    final trip = _Trip(tester, boarded: false);
    await trip.open();
    expect(find.byType(TripOpening), findsOneWidget);
    await trip.scrollAway();
    await trip.scrollBack();
    await trip.pass(1);
    expect(trip.waitingFlags, [platformShot]);
    await trip.close();
  });

  testWidgets('a departure behind the scrolled list gets no late shot, nor does a later stop', (tester) async {
    final trip = _Trip(tester, boarded: false);
    await trip.open();
    await trip.pass(3);
    await trip.scrollAway();
    await trip.jump(1);
    expect(trip.c.snapshot.atStation, isFalse);
    await trip.scrollBack();
    await trip.pass(1);
    expect(trip.waitingFlags, [platformShot]);
    await trip.close();
  });

  testWidgets('departed out of sight, back in view at the next stop: leaving it has no shot', (tester) async {
    final trip = _Trip(tester, boarded: false);
    await trip.open();
    await trip.pass(3);
    await trip.scrollAway();
    await trip.jump(1);
    final stop = trip.c.plan.stops[1];
    await trip.jump(stop.arriveSec - trip.c.plan.stops.first.departSec);
    expect((trip.c.snapshot.currentIndex, trip.c.snapshot.atStation), (1, true));
    await trip.scrollBack();
    await trip.jump(stop.departSec - trip.c.plan.stops.first.departSec + 1);
    expect(trip.c.snapshot.atStation, isFalse);
    expect(trip.waitingFlags, [platformShot]);
    await trip.close();
  });

  testWidgets('stopping at and leaving a station on the way has no shot', (tester) async {
    final trip = _Trip(tester, boarded: false);
    await trip.open();
    await trip.jump(1);
    final stop = trip.c.plan.stops[1];
    await trip.jump(stop.arriveSec - trip.c.plan.stops.first.departSec);
    expect((trip.c.snapshot.currentIndex, trip.c.snapshot.atStation), (1, true));
    await trip.jump(stop.departSec - trip.c.plan.stops.first.departSec + 1);
    expect(trip.c.snapshot.atStation, isFalse);
    expect(trip.waitingFlags, [platformShot, departureShot]);
    await trip.close();
  });

  testWidgets('leaving in the middle of the platform shot cuts straight to the departure shot', (tester) async {
    final trip = _Trip(tester, boarded: false, startAfterDeparture: -2);
    await trip.open();
    expect(tester.widget<TripOpening>(find.byType(TripOpening)).shot.waiting, isTrue);
    await trip.pass(2);
    expect(trip.c.snapshot.atStation, isFalse);
    expect(trip.waitingFlags, [platformShot, departureShot]);
    await trip.close();
  });

  testWidgets('already on board at the platform: no platform shot, one departure shot', (tester) async {
    final trip = _Trip(tester, boarded: true, startAfterDeparture: -60);
    await trip.open();
    expect(trip.c.snapshot.atStation, isTrue);
    await trip.pass(3);
    await trip.scrollAway();
    await trip.scrollBack();
    expect(trip.played, isEmpty);
    await trip.jump(1);
    expect(trip.c.snapshot.atStation, isFalse);
    expect(trip.waitingFlags, [departureShot]);
    await trip.scrollAway();
    await trip.scrollBack();
    await trip.pass(1);
    expect(trip.waitingFlags, [departureShot]);
    await trip.close();
  });

  testWidgets('already on board a running train: the departure shot at once, once', (tester) async {
    final trip = _Trip(tester, boarded: true, startAfterDeparture: 20);
    await trip.open();
    expect(trip.c.snapshot.atStation, isFalse);
    expect(trip.waitingFlags, [departureShot]);
    await trip.scrollAway();
    await trip.scrollBack();
    await trip.pass(1);
    expect(trip.waitingFlags, [departureShot]);
    await trip.close();
  });

  testWidgets('walking to the station is not being on board: its platform shot stays', (tester) async {
    final trip = _Trip(tester, boarded: false);
    final origin = tokyo.station('tokyo.shibuya');
    await trip.open();
    trip.location.fixes.add(GpsFix(lat: origin.lat + .009, lng: origin.lng, accuracyM: 20, time: trip.now));
    await tester.pump();
    trip._look();
    expect(trip.c.approaching, isTrue);
    expect(trip.c.waitingToBoard, isFalse);
    expect(find.byType(TripOpening), findsOneWidget);
    await trip.pass(3);
    await trip.scrollAway();
    await trip.scrollBack();
    expect(trip.waitingFlags, [platformShot]);
    await trip.close();
  });

  testWidgets('a new tracking plays its own shots again', (tester) async {
    for (var i = 0; i < 2; i++) {
      final trip = _Trip(tester, boarded: false);
      await trip.open();
      await trip.jump(1);
      expect(trip.waitingFlags, [platformShot, departureShot]);
      await trip.close();
    }
  });

  testWidgets('reduced motion: no shot at all, also after scrolling', (tester) async {
    final trip = _Trip(tester, boarded: false);
    await trip.open(reduced: true);
    await trip.scrollAway();
    await trip.scrollBack();
    await trip.jump(1);
    await trip.scrollAway();
    await trip.scrollBack();
    expect(trip.played, isEmpty);
    await trip.close();
  });
}
