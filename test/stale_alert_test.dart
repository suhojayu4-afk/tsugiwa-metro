import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsugiwa_metro/data/models/city.dart';
import 'package:tsugiwa_metro/features/trip/demo_ride.dart';
import 'package:tsugiwa_metro/features/trip/trip_controller.dart';
import 'package:tsugiwa_metro/features/trip/trip_screen.dart';
import 'package:tsugiwa_metro/l10n/app_localizations.dart';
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

void main() {
  // In the background no frame is drawn, so a message shown there keeps its
  // full time until the app is opened again.
  testWidgets('arriving in the background leaves no "arriving soon" message behind', (tester) async {
    var now = DateTime.utc(2026, 12, 22, 3);
    final c = demoRide(_tokyo(), 'ko', bridge: const NoopLiveStatusBridge(), clock: () => now);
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
    Future<void> until(bool Function() done) async {
      for (var i = 0; i < 120 && !done(); i++) {
        now = now.add(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
      }
      expect(done(), isTrue);
    }

    for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await until(() => events.contains(TripEvent.approaching));
    await until(() => c.snapshot.arrived);
    for (final s in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.textContaining('도착했어요'), findsWidgets);
    expect(find.byType(SnackBar), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });
}
