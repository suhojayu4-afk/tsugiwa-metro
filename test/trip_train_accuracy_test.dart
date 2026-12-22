import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsugiwa_metro/data/models/city.dart';
import 'package:tsugiwa_metro/data/models/train_run.dart';
import 'package:tsugiwa_metro/features/trip/location_source.dart';
import 'package:tsugiwa_metro/features/trip/route_finder.dart';
import 'package:tsugiwa_metro/features/trip/trip_controller.dart';
import 'package:tsugiwa_metro/features/trip/trip_estimator.dart';
import 'package:tsugiwa_metro/features/trip/trip_plan.dart';
import 'package:tsugiwa_metro/features/trip/trip_screen.dart';
import 'package:tsugiwa_metro/features/trip/widgets/train_picker_sheet.dart';
import 'package:tsugiwa_metro/l10n/app_localizations.dart';
import 'package:tsugiwa_metro/platform/live_status_bridge.dart';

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

CityData _loadTokyoWithTrains() {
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
  final tokyo = _loadTokyoWithTrains();

  group('express stops and already-departed train planning', () {
    test('express train skips non-stopping stations and preserves exact timetable ETA', () {
      // Tozai Line Nakano -> Nishi-funabashi has Rapid (快速) trains that skip several stops.
      final line = tokyo.line('tokyo.tozai');
      final trains = tokyo.trains['tokyo.tozai']!;
      final rapidRun = trains.weekday.firstWhere(
        (r) =>
            r.kind == '快速' &&
            r.indexFrom('tokyo.nakano') != null &&
            r.indexFrom('tokyo.nishi_funabashi', r.indexFrom('tokyo.nakano')! + 1) != null,
      );
      final fromIdx = rapidRun.indexFrom('tokyo.nakano')!;
      final toIdx = rapidRun.indexFrom('tokyo.nishi_funabashi', fromIdx + 1)!;
      final dep = TrainDeparture(rapidRun, fromIdx, 0);

      final allStations = line.stations.sublist(
        line.stations.indexOf('tokyo.nakano'),
        line.stations.indexOf('tokyo.nishi_funabashi') + 1,
      );
      final route = RouteResult([RouteLeg(lineId: 'tokyo.tozai', forward: true, stationIds: allStations)]);
      final depTime = DateTime(2026, 11, 17, dep.departMin ~/ 60, dep.departMin % 60);
      final plan = TripPlan.build(tokyo, route, depTime, firstTrain: dep);

      expect(plan.stops.length, toIdx - fromIdx + 1);
      expect(plan.stops.length, lessThan(allStations.length));
      expect(plan.skippedStopCount, allStations.length - plan.stops.length);
      expect(plan.skippedStopCount, greaterThan(0));
      // Arrival time matches the printed timetable exactly (not inflated by skipped local stations).
      final printedRideSec = (dep.arriveMinAt('tokyo.nishi_funabashi')! - dep.departMin) * 60;
      expect(plan.totalSec, printedRideSec);
    });

    test('candidates returns recently-departed running trains plus upcoming trains', () {
      final trains = tokyo.trains['tokyo.ginza']!;
      final jst = DateTime(2026, 11, 17, 12, 10); // Tuesday 12:10 JST
      final cands = trains.candidates('tokyo.shibuya', 'tokyo.asakusa', jst, recentMin: 15, maxRecent: 2, upcoming: 3);
      final nowMin = 12 * 60 + 10;
      final recent = cands.where((d) => d.departMin < nowMin).toList();
      final upcoming = cands.where((d) => d.departMin >= nowMin).toList();

      expect(recent, isNotEmpty);
      expect(recent.length, lessThanOrEqualTo(2));
      expect(upcoming.length, 3);
      for (var i = 1; i < cands.length; i++) {
        expect(cands[i].departMin, greaterThanOrEqualTo(cands[i - 1].departMin));
      }

      // Building a plan with an already-departed train starts mid-ride with accurate remaining time.
      final route = RouteFinder(tokyo).find('tokyo.shibuya', 'tokyo.asakusa', at: jst)!;
      final departed = recent.last;
      final plan = TripPlan.build(tokyo, route, jst, firstTrain: departed);
      expect(plan.initialElapsedSec, (nowMin - departed.departMin) * 60);
      final snap = estimateTrip(plan, plan.initialElapsedSec, jst);
      expect(snap.progress, greaterThan(0));
      expect(snap.eta, jst.add(Duration(seconds: plan.remainingFromStartSec)));
    });
  });

  group('TripController live switching, manual sync, and GPS auto-matching', () {
    testWidgets('selectTrain and syncToStation immediately update ETA and current stop', (tester) async {
      final jst = DateTime(2026, 11, 17, 12, 10);
      final phoneNow = DateTime.utc(2026, 11, 17, 3, 10); // 12:10 JST
      final route = RouteFinder(tokyo).find('tokyo.shibuya', 'tokyo.asakusa', at: jst)!;
      final plan = TripPlan.build(tokyo, route, jst);
      final c = TripController(
        city: tokyo,
        plan: plan,
        lang: 'ko',
        location: _FakeLocation(),
        bridge: const NoopLiveStatusBridge(),
        clock: () => phoneNow,
      );
      c.start();
      await tester.pump();

      final cands = c.candidateTrains();
      final departed = cands.firstWhere((d) => d.departMin < 12 * 60 + 10);
      c.selectTrain(departed);
      expect(c.currentTrain?.key, departed.key);
      expect(c.plan.initialElapsedSec, greaterThan(0));
      expect(c.snapshot.progress, greaterThan(0));

      // Manual sync to stop 5 (at station vs just left).
      c.syncToStation(5, atStation: true);
      expect(c.snapshot.currentIndex, 5);
      expect(c.snapshot.atStation, isTrue);

      c.syncToStation(5, atStation: false);
      expect(c.snapshot.currentIndex, 5);
      expect(c.snapshot.atStation, isFalse);
      expect(c.snapshot.nextIndex, 6);

      c.cancel();
      c.dispose();
    });

    testWidgets('GPS auto-matches an already-departed real train when user starts mid-ride', (tester) async {
      // Yurikamome (above ground, real ODPT timetable): Shimbashi -> Toyosu.
      final line = tokyo.line('tokyo.yurikamome');
      final route = RouteResult([RouteLeg(lineId: 'tokyo.yurikamome', forward: true, stationIds: line.stations)]);
      final jst = DateTime(2026, 11, 17, 12, 15);
      final phoneNow = DateTime.utc(2026, 11, 17, 3, 15); // 12:15 JST
      final cands = tokyo.trains['tokyo.yurikamome']!.candidates(
        line.stations.first,
        line.stations.last,
        jst,
        recentMin: 20,
        maxRecent: 4,
        upcoming: 1,
      );
      // Pick a train that departed ~8-12 minutes ago so it's several stops down the line.
      final actualTrain = cands.firstWhere((d) => d.departMin <= 12 * 60 + 9 && d.departMin >= 12 * 60 + 2);
      final actualPlan = TripPlan.build(tokyo, route, jst, firstTrain: actualTrain);
      final actualSnap = estimateTrip(actualPlan, actualPlan.initialElapsedSec, phoneNow);
      final actualStation = tokyo.station(actualPlan.stops[actualSnap.currentIndex].stationId);

      // User starts tracking without choosing a train (defaults to upcoming train).
      final defaultPlan = TripPlan.build(tokyo, route, jst);
      expect(defaultPlan.trains.first!.key, isNot(actualTrain.key));

      final loc = _FakeLocation();
      final c = TripController(
        city: tokyo,
        plan: defaultPlan,
        lang: 'ko',
        location: loc,
        bridge: const NoopLiveStatusBridge(),
        clock: () => phoneNow,
      );
      c.start();
      await tester.pump();

      loc.fixes.add(GpsFix(lat: actualStation.lat, lng: actualStation.lng, accuracyM: 15, time: phoneNow));
      await tester.pump();

      expect(c.autoMatchedTrain, isTrue);
      expect(c.currentTrain?.key, isNot(defaultPlan.trains.first!.key));
      expect(c.snapshot.currentIndex, closeTo(actualSnap.currentIndex, 1));

      c.cancel();
      c.dispose();
    });

    testWidgets('arriving late at origin station automatically catches the next real train', (tester) async {
      final line = tokyo.line('tokyo.yurikamome');
      final route = RouteResult([RouteLeg(lineId: 'tokyo.yurikamome', forward: true, stationIds: line.stations)]);
      var phoneNow = DateTime.utc(2026, 11, 17, 3, 0); // 12:00 JST
      final initialPlan = TripPlan.build(tokyo, route, phoneNow.add(const Duration(hours: 9)));
      final firstTrainKey = initialPlan.trains.first!.key;

      final loc = _FakeLocation();
      final c = TripController(
        city: tokyo,
        plan: initialPlan,
        lang: 'ko',
        location: loc,
        bridge: const NoopLiveStatusBridge(),
        clock: () => phoneNow,
      );
      c.start();
      await tester.pump();

      // Started 1 km north of Shimbashi (away from the Yurikamome route, which runs south).
      final origin = tokyo.station(line.stations.first);
      loc.fixes.add(GpsFix(lat: origin.lat + 0.009, lng: origin.lng, accuracyM: 20, time: phoneNow));
      await tester.pump();
      expect(c.approaching, isTrue);

      // 15 minutes pass (well past the original train's departure), then user taps "역에 도착했어요".
      phoneNow = phoneNow.add(const Duration(minutes: 15));
      c.reachedStation();
      await tester.pump();

      expect(c.approaching, isFalse);
      expect(c.currentTrain, isNotNull);
      expect(c.currentTrain!.key, isNot(firstTrainKey));

      c.cancel();
      c.dispose();
    });
  });

  group('TripScreen train status strip and sheets', () {
    testWidgets('timetabled ride always shows train badge and opens train picker', (tester) async {
      tester.view.physicalSize = const Size(420, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final jst = DateTime(2026, 11, 17, 12, 10);
      final phoneNow = DateTime.utc(2026, 11, 17, 3, 10);
      final route = RouteFinder(tokyo).find('tokyo.shibuya', 'tokyo.asakusa', at: jst)!;
      final plan = TripPlan.build(tokyo, route, jst);
      final c = TripController(
        city: tokyo,
        plan: plan,
        lang: 'ko',
        location: _FakeLocation(),
        bridge: const NoopLiveStatusBridge(),
        clock: () => phoneNow,
      );

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ko'),
          localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
          supportedLocales: AppLocalizations.supportedLocales,
          home: TripScreen(controller: c),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byType(TrainKindBadge), findsOneWidget);
      expect(find.text('변경'), findsOneWidget);
      expect(find.text('현재 역 맞추기'), findsOneWidget);

      await tester.tap(find.text('변경'));
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.text('탈 열차 고르기'), findsOneWidget);
      expect(find.text('이미 타고 있을 열차'), findsOneWidget);
      expect(find.text('곧 출발하는 열차'), findsOneWidget);
    });

    testWidgets('estimate-only line shows estimate status and sync-stop sheet', (tester) async {
      tester.view.physicalSize = const Size(420, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final jst = DateTime(2026, 11, 17, 12, 10);
      final phoneNow = DateTime.utc(2026, 11, 17, 3, 10);
      const yamanote = RouteResult([
        RouteLeg(
          lineId: 'tokyo.yamanote',
          forward: true,
          stationIds: ['tokyo.shinjuku', 'tokyo.yoyogi', 'tokyo.harajuku', 'tokyo.shibuya'],
        ),
      ]);
      final plan = TripPlan.build(tokyo, yamanote, jst);
      final c = TripController(
        city: tokyo,
        plan: plan,
        lang: 'ko',
        location: _FakeLocation(),
        bridge: const NoopLiveStatusBridge(),
        clock: () => phoneNow,
      );

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ko'),
          localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
          supportedLocales: AppLocalizations.supportedLocales,
          home: TripScreen(controller: c),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('출발 기준 추정 중'), findsOneWidget);
      await tester.tap(find.text('현재 역 맞추기').first);
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.text('지금 어느 역인가요?'), findsOneWidget);
    });

    testWidgets('waitingToBoard pauses arrival countdown until boarded or GPS departs', (tester) async {
      tester.view.physicalSize = const Size(420, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var phoneNow = DateTime.utc(2026, 11, 17, 3, 10); // 12:10 JST
      const yamanote = RouteResult([
        RouteLeg(
          lineId: 'tokyo.yamanote',
          forward: true,
          stationIds: ['tokyo.shinjuku', 'tokyo.yoyogi', 'tokyo.harajuku', 'tokyo.shibuya'],
        ),
      ]);
      final plan = TripPlan.build(tokyo, yamanote, phoneNow.add(const Duration(hours: 9)));
      final loc = _FakeLocation();
      final c = TripController(
        city: tokyo,
        plan: plan,
        lang: 'ko',
        location: loc,
        bridge: const NoopLiveStatusBridge(),
        clock: () => phoneNow,
        waitingToBoard: true,
      );

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ko'),
          localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
          supportedLocales: AppLocalizations.supportedLocales,
          home: TripScreen(controller: c),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));

      // Waiting at platform: countdown is paused and boarding button is shown.
      expect(c.waitingToBoard, isTrue);
      expect(find.text('승강장 대기 중'), findsOneWidget);
      expect(find.text('탔어요 · 출발하기'), findsOneWidget);
      expect(find.text('도착까지'), findsNothing);

      // Even after 3 minutes pass while standing at the station, ride progress stays 0.
      phoneNow = phoneNow.add(const Duration(minutes: 3));
      await tester.pump(const Duration(seconds: 1));
      expect(c.waitingToBoard, isTrue);
      expect(c.snapshot.elapsedSec, 0);
      expect(c.snapshot.progress, 0);
      expect(c.snapshot.atStation, isTrue);

      // Tapping "탔어요 · 출발하기" immediately starts live riding & countdown.
      await tester.tap(find.text('탔어요 · 출발하기'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(c.waitingToBoard, isFalse);
      expect(c.snapshot.atStation, isFalse);
      expect(find.text('도착까지'), findsOneWidget);
      expect(find.text('다음 역까지'), findsOneWidget);
    });

    testWidgets('waitingToBoard rolls to next train if missed and auto-starts on GPS departure', (tester) async {
      final line = tokyo.line('tokyo.yurikamome');
      final route = RouteResult([RouteLeg(lineId: 'tokyo.yurikamome', forward: true, stationIds: line.stations)]);
      var phoneNow = DateTime.utc(2026, 11, 17, 3, 0); // 12:00 JST
      final initialPlan = TripPlan.build(tokyo, route, phoneNow.add(const Duration(hours: 9)));
      final firstKey = initialPlan.trains.first!.key;

      final loc = _FakeLocation();
      final c = TripController(
        city: tokyo,
        plan: initialPlan,
        lang: 'ko',
        location: loc,
        bridge: const NoopLiveStatusBridge(),
        clock: () => phoneNow,
        waitingToBoard: true,
      );
      c.start();
      await tester.pump();
      expect(c.waitingToBoard, isTrue);

      // Standing at Shimbashi for 12 minutes without boarding: rolls forward to next train, stays waiting.
      phoneNow = phoneNow.add(const Duration(minutes: 12));
      await tester.pump(const Duration(seconds: 1));
      expect(c.waitingToBoard, isTrue);
      expect(c.snapshot.elapsedSec, 0);
      expect(c.currentTrain!.key, isNot(firstKey));

      // Train departs: GPS shows user moved past the first station along the route -> auto-boards!
      final stop2 = tokyo.station(line.stations[2]);
      loc.fixes.add(GpsFix(lat: stop2.lat, lng: stop2.lng, accuracyM: 15, time: phoneNow));
      await tester.pump();
      expect(c.waitingToBoard, isFalse);
      expect(c.snapshot.currentIndex, greaterThanOrEqualTo(1));

      c.cancel();
      c.dispose();
    });
  });
}
