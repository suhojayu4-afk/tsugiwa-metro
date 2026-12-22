import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsugiwa_metro/core/pixel/pixel_scene.dart';
import 'package:tsugiwa_metro/features/trip/widgets/tracking_intro.dart';
import 'package:tsugiwa_metro/features/trip/widgets/trip_scene_view.dart';

import 'tools/region_fixture.dart';

void main() {
  testWidgets('under ground the ride is seen from inside the car, and the open line comes back after', (tester) async {
    final city = loadRegion('sapporo');
    final key = GlobalKey();
    Future<void> show(bool under) => tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: RepaintBoundary(
            key: key,
            child: SizedBox(
              width: 384,
              child: TripSceneView(
                city: city,
                stationId: 'sapporo.asabu',
                lineId: 'sapporo.namboku',
                theme: 'town',
                lineColor: const Color(0xff1e73be),
                atStation: false,
                underground: under,
                now: DateTime(2026, 11, 24, 11),
              ),
            ),
          ),
        ),
      ),
    );
    Future<void> settle() async {
      for (var i = 0; i < 100; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 40));
      }
    }

    CustomPainter? painter() => tester
        .widget<CustomPaint>(find.descendant(of: find.byKey(const ValueKey('cab')), matching: find.byType(CustomPaint)))
        .painter;

    await show(true);
    await settle();
    expect(painter(), isA<WindowRide>());
    final before = (painter()! as WindowRide).metres;
    await tester.pump(const Duration(milliseconds: 40));
    expect((painter()! as WindowRide).metres, greaterThan(before));
    // The open line's big pictures are not loaded for a tunnel.
    expect(SceneArt.isCached('assets/art/train3d/cab3_town_day.webp'), isFalse);

    // Coming up, the car stays until the open line is ready.
    await show(false);
    expect(painter(), isA<WindowRide>());
    await settle();
    expect(painter(), isNot(isA<WindowRide>()));

    await show(true);
    expect(painter(), isNot(isA<WindowRide>()));
    await settle();
    expect(painter(), isA<WindowRide>());
    await tester.pumpWidget(const SizedBox());
  });
}
