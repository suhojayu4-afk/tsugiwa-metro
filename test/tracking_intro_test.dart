import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tsugiwa_metro/core/pixel/pixel_scene.dart';
import 'package:tsugiwa_metro/features/trip/widgets/side_train_view.dart';
import 'package:tsugiwa_metro/features/trip/widgets/tracking_intro.dart';
import 'package:tsugiwa_metro/features/trip/widgets/trip_scene_view.dart';

import 'tools/region_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const windowShots = [TrackingShot.orbit, TrackingShot.signal, TrackingShot.platform, TrackingShot.express];
  setUpAll(() async {
    // A random shot can otherwise cache an unfinished decode on a widget test's fake clock.
    for (final shot in windowShots) {
      for (final underground in [false, true]) {
        await WindowArt.load(DayPart.day, 'city', underground, shot);
      }
    }
  });

  test('each deck runs through every shot before repeating, even on a reshuffle', () {
    for (final waiting in [true, false]) {
      final shots = TrackingShot.values.where((s) => s.waiting == waiting).toSet();
      expect(shots.length, greaterThanOrEqualTo(6));
      TrackingShot? last;
      for (int round = 0; round < 6; round++) {
        final used = <TrackingShot>{};
        for (int i = 0; i < shots.length; i++) {
          final shot = TrackingDeck.next(waiting: waiting);
          expect(shot, isNot(last));
          last = shot;
          used.add(shot);
        }
        expect(used, shots);
      }
    }
  });

  testWidgets('a passenger trip opens on the platform and once at departure, never at later stops', (tester) async {
    final city = loadRegion('tokyo');
    Widget scene(bool stopped, {bool reduced = false}) => MediaQuery(
      data: MediaQueryData(disableAnimations: reduced),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: TripSceneView(
            city: city,
            stationId: 'tokyo.shibuya',
            lineId: 'tokyo.ginza',
            atStation: stopped,
            underground: true,
            lineColor: const Color(0xffff9900),
            destination: 'Asakusa',
            now: DateTime(2026, 12, 20, 12),
          ),
        ),
      ),
    );
    final opening = find.byType(TripOpening);
    await tester.pumpWidget(scene(true));
    expect(tester.widget<TripOpening>(opening).shot.waiting, isTrue);
    await tester.pump(const Duration(milliseconds: 2200));
    expect(opening, findsNothing);
    await tester.pumpWidget(scene(false));
    expect(tester.widget<TripOpening>(opening).shot.waiting, isFalse);
    await tester.pumpWidget(scene(true));
    expect(opening, findsNothing);
    await tester.pumpWidget(scene(false));
    expect(opening, findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(scene(true, reduced: true));
    expect(opening, findsNothing);
    await tester.pumpWidget(scene(false, reduced: true));
    expect(opening, findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  for (final shot in windowShots) {
    testWidgets('the ${shot.name} shot plays through once and ends', (tester) async {
      var ends = 0;
      final underground = shot == TrackingShot.platform;
      Widget scene() => Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(
            width: 384,
            height: 160,
            child: TripOpening(
              shot: shot,
              part: DayPart.day,
              theme: 'city',
              underground: underground,
              electric: true,
              line: const Color(0xFF80C241),
              origin: '渋谷',
              roman: 'Shibuya',
              destination: '浅草',
              now: DateTime(2026, 12, 20, 12),
              onEnd: () => ends++,
            ),
          ),
        ),
      );
      await tester.runAsync(() => WindowArt.load(DayPart.day, 'city', underground, shot));
      await tester.pumpWidget(scene());
      // The cached layers arrive on the real event loop.
      for (int i = 0; i < 20 && find.byType(CustomPaint).evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
        await tester.pump();
      }
      expect(find.byType(CustomPaint), findsOneWidget);
      for (int i = 0; i < 11; i++) {
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull);
      }
      expect(ends, 0);
      await tester.pumpWidget(scene());
      await tester.pump(const Duration(milliseconds: 200));
      expect(ends, 1);
      await tester.pumpWidget(scene());
      await tester.pump(const Duration(seconds: 4));
      expect(ends, 1);
    });
  }

  // Last: it pushes the shots' pictures out of the cache.
  test('every scenery has its view out of the window, by day, at dusk and at night', () async {
    for (final theme in SideTrainArt.themes) {
      for (final part in DayPart.values) {
        final art = await WindowArt.load(part, theme, false, TrackingShot.platform);
        expect((art.inside.width, art.inside.height), (384, 160));
        expect((art.far!.width, art.far!.height), (384, 151), reason: '$theme ${part.name}');
        expect(art.mid, isNotNull);
        expect(art.platform, isNotNull);
        expect(art.tunnel, isNull);
      }
    }
    final under = await WindowArt.load(DayPart.day, 'city', true, TrackingShot.express);
    expect(under.tunnel, isNotNull);
    expect(under.far, isNull);
    expect(under.express, isNotNull);
  });
}
