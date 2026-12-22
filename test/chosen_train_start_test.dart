import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsugiwa_metro/core/services.dart';
import 'package:tsugiwa_metro/data/models/city.dart';
import 'package:tsugiwa_metro/data/realtime/jrwest_live.dart';
import 'package:tsugiwa_metro/data/models/timetable.dart';
import 'package:tsugiwa_metro/data/models/train_run.dart';
import 'package:tsugiwa_metro/features/trip/location_source.dart';
import 'package:tsugiwa_metro/features/trip/route_finder.dart';
import 'package:tsugiwa_metro/features/trip/train_sheet.dart';
import 'package:tsugiwa_metro/features/trip/trip_controller.dart';
import 'package:tsugiwa_metro/features/trip/trip_estimator.dart';
import 'package:tsugiwa_metro/features/trip/trip_screen.dart';
import 'package:tsugiwa_metro/features/trip/trip_service.dart';
import 'package:tsugiwa_metro/features/trip/widgets/train_picker_sheet.dart';
import 'package:tsugiwa_metro/l10n/app_localizations.dart';
import 'package:tsugiwa_metro/platform/live_status_bridge.dart';

// "Start tracking" asks which train (what time) the user takes. That train
// then leads the trip: it starts by itself at its departure, even in a
// subway station, and moves on to the next train only on real news that
// the user is still at the first station.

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

DateTime _jst(DateTime phone) => phone.toUtc().add(const Duration(hours: 9));

/// A train on leg 0 leaving at least [atLeastMin] minutes after [jst].
TrainDeparture _upcoming(RouteResult route, DateTime jst, {int atLeastMin = 5}) {
  final leg = route.legs.first;
  final nowMin = LineTimetable.serviceMinute(jst);
  return tokyo.trains[leg.lineId]!
      .candidates(leg.stationIds.first, leg.stationIds.last, jst, upcoming: 8, allowedStations: leg.stationIds.toSet())
      .firstWhere((d) => d.dayOffsetMin == 0 && d.departMin >= nowMin + atLeastMin);
}

/// Phone time when [d] leaves, on the day of [phoneStart] (a whole minute).
DateTime _departs(TrainDeparture d, DateTime phoneStart) =>
    phoneStart.add(Duration(minutes: d.departMin - LineTimetable.serviceMinute(_jst(phoneStart))));

TripController _chosenTrip(RouteResult route, TrainDeparture d, DateTime Function() clock, _FakeLocation loc) {
  final plan = checkTripStart(tokyo, route, _jst(clock()), chosen: d).plan!;
  return TripController(
    city: tokyo,
    plan: plan,
    lang: 'ko',
    location: loc,
    bridge: const NoopLiveStatusBridge(),
    clock: clock,
    trainLocked: true,
    waitingToBoard: true,
  );
}

RouteResult _yurikamome() {
  final line = tokyo.line('tokyo.yurikamome');
  return RouteResult([RouteLeg(lineId: 'tokyo.yurikamome', forward: true, stationIds: line.stations)]);
}

void main() {
  testWidgets('a chosen train starts the ride by itself at its departure, by its own timetable', (tester) async {
    tester.view.physicalSize = const Size(420, 960);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var phoneNow = DateTime.utc(2026, 11, 17, 3, 8); // 12:08 JST, a Tuesday
    final route = RouteFinder(tokyo).find('tokyo.shibuya', 'tokyo.asakusa', at: _jst(phoneNow))!;
    final chosen = _upcoming(route, _jst(phoneNow));
    final departs = _departs(chosen, phoneNow);
    final c = _chosenTrip(route, chosen, () => phoneNow, _FakeLocation());
    final events = <TripEvent>[];
    c.events.listen(events.add);

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ko'),
        localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
        supportedLocales: AppLocalizations.supportedLocales,
        home: TripScreen(controller: c),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    expect(c.waitingToBoard, isTrue);
    expect(c.trainChosen, isTrue);
    expect(find.text('고른 열차의 출발 시각에 자동으로 시작돼요'), findsOneWidget);

    final destination = route.legs.first.stationIds.last;
    expect(find.text(LineTimetable.clock(chosen.arriveMinAt(destination)!)), findsWidgets);
    expect(find.text(AppLocalizations.of(tester.element(find.byType(TripScreen))).etaLabel), findsOneWidget);

    // Five seconds before it leaves: still on the platform.
    phoneNow = departs.subtract(const Duration(seconds: 5));
    await tester.pump(const Duration(seconds: 1));
    expect(c.waitingToBoard, isTrue);

    // It leaves: no tap, no GPS (a subway station), the ride starts anyway.
    phoneNow = departs.add(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 50));
    expect(c.waitingToBoard, isFalse);
    expect(events, contains(TripEvent.departedOnTime));
    expect(c.currentTrain!.key, chosen.key);
    expect(find.text('출발 시각이 되어 자동으로 시작했어요'), findsOneWidget);

    // The arrival shown is the chosen train's printed arrival.
    final printed = chosen.arriveMinAt(route.legs.first.stationIds.last)! * 60;
    final eta = _jst(c.snapshot.eta);
    expect((eta.hour * 3600 + eta.minute * 60 + eta.second - printed).abs(), lessThanOrEqualTo(60));

    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a fix still at the first station after the clock start means the train was missed', (tester) async {
    var phoneNow = DateTime.utc(2026, 11, 17, 3, 0); // 12:00 JST
    final route = _yurikamome();
    final chosen = _upcoming(route, _jst(phoneNow));
    final departs = _departs(chosen, phoneNow);
    final loc = _FakeLocation();
    final c = _chosenTrip(route, chosen, () => phoneNow, loc);
    final events = <TripEvent>[];
    c.events.listen(events.add);
    c.start();
    await tester.pump();

    phoneNow = departs.add(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(c.waitingToBoard, isFalse);

    // Half a minute later the phone is still at Shimbashi: maybe the train
    // has just begun to move, so nothing changes yet.
    final origin = tokyo.station(route.legs.first.stationIds.first);
    phoneNow = departs.add(const Duration(seconds: 30));
    loc.fixes.add(GpsFix(lat: origin.lat, lng: origin.lng, accuracyM: 20, time: phoneNow));
    await tester.pump();
    expect(c.waitingToBoard, isFalse);
    expect(c.currentTrain!.key, chosen.key);

    // Ninety seconds after it left, still there: missed, wait for the next.
    phoneNow = departs.add(const Duration(seconds: 90));
    loc.fixes.add(GpsFix(lat: origin.lat + 0.0003, lng: origin.lng, accuracyM: 20, time: phoneNow));
    await tester.pump();
    expect(events, contains(TripEvent.missedChosenTrain));
    expect(c.waitingToBoard, isTrue);
    expect(c.trainChosen, isTrue);
    final next = c.currentTrain!;
    expect(next.key, isNot(chosen.key));
    expect(next.departMin, greaterThan(chosen.departMin));

    // The next one starts by itself too.
    phoneNow = _departs(next, DateTime.utc(2026, 11, 17, 3, 0)).add(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(c.waitingToBoard, isFalse);
    expect(c.currentTrain!.key, next.key);

    c.cancel();
    c.dispose();
  });

  testWidgets('a fix along the line after the clock start keeps the chosen train', (tester) async {
    var phoneNow = DateTime.utc(2026, 11, 17, 3, 0);
    final route = _yurikamome();
    final chosen = _upcoming(route, _jst(phoneNow));
    final departs = _departs(chosen, phoneNow);
    final loc = _FakeLocation();
    final c = _chosenTrip(route, chosen, () => phoneNow, loc);
    final events = <TripEvent>[];
    c.events.listen(events.add);
    c.start();
    await tester.pump();

    phoneNow = departs.add(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    final second = tokyo.station(route.legs.first.stationIds[1]);
    phoneNow = departs.add(const Duration(seconds: 120));
    loc.fixes.add(GpsFix(lat: second.lat, lng: second.lng, accuracyM: 20, time: phoneNow));
    await tester.pump();
    expect(events, isNot(contains(TripEvent.missedChosenTrain)));
    expect(c.waitingToBoard, isFalse);
    expect(c.currentTrain!.key, chosen.key);

    c.cancel();
    c.dispose();
  });

  testWidgets('walking in after the chosen train left moves on to the next train, still chosen', (tester) async {
    var phoneNow = DateTime.utc(2026, 11, 17, 3, 0);
    final route = _yurikamome();
    final chosen = _upcoming(route, _jst(phoneNow));
    final departs = _departs(chosen, phoneNow);
    final loc = _FakeLocation();
    final c = _chosenTrip(route, chosen, () => phoneNow, loc);
    c.start();
    await tester.pump();

    // First fix a kilometre north of Shimbashi: still walking there.
    final origin = tokyo.station(route.legs.first.stationIds.first);
    loc.fixes.add(GpsFix(lat: origin.lat + 0.009, lng: origin.lng, accuracyM: 20, time: phoneNow));
    await tester.pump();
    expect(c.approaching, isTrue);

    // Reaches the station two minutes after the chosen train left.
    phoneNow = departs.add(const Duration(minutes: 2));
    loc.fixes.add(GpsFix(lat: origin.lat, lng: origin.lng, accuracyM: 20, time: phoneNow));
    await tester.pump();
    expect(c.approaching, isFalse);
    expect(c.waitingToBoard, isTrue);
    expect(c.trainChosen, isTrue);
    expect(c.currentTrain!.departMin, greaterThan(chosen.departMin));

    c.cancel();
    c.dispose();
  });

  testWidgets('a delayed train chosen after printed departure waits for its live departure', (tester) async {
    var phoneNow = DateTime.utc(2026, 11, 17, 3, 8);
    final route = RouteFinder(tokyo).find('tokyo.shibuya', 'tokyo.asakusa', at: _jst(phoneNow))!;
    final train = _upcoming(route, _jst(phoneNow));
    final departure = _departs(train, phoneNow);
    final no = train.run.no;
    Services.odptLive.put({
      '${route.legs.first.lineId}|$no': LiveTrain(no: no, delayMin: 4, dest: '', at: 'x'),
    });
    addTearDown(() => Services.odptLive.put({}));
    phoneNow = departure.add(const Duration(minutes: 1));
    final c = _chosenTrip(route, train, () => phoneNow, _FakeLocation());
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ko'),
        localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
        supportedLocales: AppLocalizations.supportedLocales,
        home: TripScreen(controller: c),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    final t = AppLocalizations.of(tester.element(find.byType(TripScreen)));
    expect(find.text(t.departsIn(LineTimetable.clock(train.departMin + 4), 3)), findsOneWidget);
    expect(find.text(LineTimetable.clock(train.arriveMinAt(route.legs.first.stationIds.last)! + 4)), findsWidgets);
    expect(c.delayMin, 4);
    expect(c.waitingToBoard, isTrue);
    expect(c.snapshot.currentIndex, 0);
    phoneNow = departure.add(const Duration(minutes: 3, seconds: 59));
    await tester.pump(const Duration(seconds: 1));
    expect(c.waitingToBoard, isTrue);
    phoneNow = departure.add(const Duration(minutes: 4, seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(c.waitingToBoard, isFalse);
    expect(c.currentTrain?.key, train.key);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a delayed departure is kept on reaching the platform and reselecting it', (tester) async {
    var phoneNow = DateTime.utc(2026, 11, 17, 3, 8);
    final route = RouteFinder(tokyo).find('tokyo.shibuya', 'tokyo.asakusa', at: _jst(phoneNow))!;
    final chosen = _upcoming(route, _jst(phoneNow));
    final printed = _departs(chosen, phoneNow);
    Services.odptLive.put({
      '${route.legs.first.lineId}|${chosen.run.no}': LiveTrain(no: chosen.run.no, delayMin: 5, dest: '', at: 'x'),
    });
    addTearDown(() => Services.odptLive.put({}));
    final loc = _FakeLocation();
    final c = _chosenTrip(route, chosen, () => phoneNow, loc);
    c.start();
    await tester.pump();
    final origin = tokyo.station(route.legs.first.stationIds.first);
    loc.fixes.add(GpsFix(lat: origin.lat - 0.009, lng: origin.lng, accuracyM: 15, time: phoneNow));
    await tester.pump();
    expect(c.approaching, isTrue);
    phoneNow = printed.add(const Duration(minutes: 2));
    c.reachedStation();
    expect(c.currentTrain?.key, chosen.key);
    expect(c.waitingToBoard, isTrue);
    c.selectTrain(chosen);
    expect(c.waitingToBoard, isTrue);
    expect(c.expectedDeparture, printed.add(const Duration(minutes: 5)));
    phoneNow = c.expectedDeparture;
    await tester.pump(const Duration(seconds: 1));
    expect(c.waitingToBoard, isFalse);
    expect(c.currentTrain?.key, chosen.key);
    c.cancel();
    c.dispose();
  });

  testWidgets('the start sheet asks for the time and marks the first train within reach', (tester) async {
    tester.view.physicalSize = const Size(420, 960);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final jst = DateTime(2026, 11, 17, 12, 8);
    final route = RouteFinder(tokyo).find('tokyo.shibuya', 'tokyo.asakusa', at: jst)!;
    final leg = route.legs.first;
    final cands = tokyo.trains[leg.lineId]!.candidates(
      leg.stationIds.first,
      leg.stationIds.last,
      jst,
      upcoming: 5,
      allowedStations: leg.stationIds.toSet(),
    );
    final suggested = cands.firstWhere((d) => d.departMin >= LineTimetable.serviceMinute(jst) + 2);
    TrainDeparture? picked;

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ko'),
        localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                final t = AppLocalizations.of(context);
                picked = await showTrainPickerSheet(
                  context,
                  city: tokyo,
                  leg: leg,
                  jst: jst,
                  candidates: cands,
                  suggested: suggested,
                  title: t.pickTrainStartTitle,
                  hint: t.pickTrainStartHint,
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('몇 시 열차를 타나요?'), findsOneWidget);
    expect(find.text('고른 열차의 시간표대로 안내해서 더 정확해요'), findsOneWidget);
    expect(find.text('추천'), findsOneWidget);

    // The next train should be visible before scrolling past departed trains.
    expect(find.text('추천').hitTestable(), findsOneWidget);
    final t = AppLocalizations.of(tester.element(find.byType(ListView).first));
    final stopButton = find.text(t.viewStopsButton).first;
    // Tap near the lower edge of the touch target outside the text itself.
    await tester.tapAt(tester.getCenter(stopButton) + const Offset(0, 18));
    await tester.pumpAndSettle();
    expect(find.byType(TrainSheet), findsOneWidget);
    expect(picked, isNull);
    Navigator.of(tester.element(find.byType(TrainSheet))).pop();
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('추천'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('추천'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(picked?.key, suggested.key);
  });
}
