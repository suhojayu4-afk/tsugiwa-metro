import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsugiwa_metro/features/trip/widgets/cabin_scene.dart';
import 'package:tsugiwa_metro/features/trip/widgets/trip_scene_view.dart';

import 'tools/region_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Japan time boundaries', () {
    expect([4, 5, 9, 10, 15, 16, 18, 19, 23].map(CabinLight.at), [
      CabinLight.evening,
      CabinLight.morning,
      CabinLight.morning,
      CabinLight.noon,
      CabinLight.noon,
      CabinLight.sunset,
      CabinLight.sunset,
      CabinLight.evening,
      CabinLight.evening,
    ]);
  });
  for (final id in regionalWindows.keys) {
    test('$id routes select four nearby views with a tunnel override', () {
      final city = loadRegion(id);
      final selected = <WindowView>{};
      for (final s in city.stations.keys) {
        selected.add(cabinScene(city, s, 13, false)!.view);
        expect(cabinScene(city, s, 13, true)!.view, WindowView.tunnel);
      }
      expect(selected, regionalWindows[id]!.values.toSet());
      for (final e in regionalWindows[id]!.entries) {
        expect(cabinScene(city, '$id.${e.key}', 7, false)!.view, e.value);
      }
      final pair = switch (id) {
        'osaka' => ('osaka.osaka', WindowView.umeda),
        'tokyo' => ('tokyo.asakusa', WindowView.skytree),
        _ => ('tottori.yonago', WindowView.daisen),
      };
      expect(cabinScene(city, pair.$1, 7, false)!.view, pair.$2);
    });
  }
  test('other cities retain the cab view', () {
    expect(
      cabinScene(loadRegion('sapporo'), 'sapporo.asabu', 12, false),
      isNull,
    );
  });
  testWidgets(
    'active trip follows station, time and tunnel, respects reduced motion',
    (t) async {
      final city = loadRegion('tottori');
      Future<CabinPainter> show(
        String station,
        int hour, {
        bool tube = false,
        bool reduced = false,
      }) async {
        final scene = cabinScene(city, station, hour, tube)!;
        await t.runAsync(() => CabinArt.load(scene));
        await t.pumpWidget(
          MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Center(
                child: TripSceneView(
                  city: city,
                  stationId: station,
                  lineId: 'tottori.sanin',
                  atStation: false,
                  underground: tube,
                  lineColor: const Color(0xff224488),
                  now: DateTime(2026, 12, 15, hour),
                ),
              ),
            ),
          ),
        );
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await t.pump();
        final painter = t
            .widgetList<CustomPaint>(find.byType(CustomPaint))
            .map((w) => w.painter)
            .whereType<CabinPainter>()
            .single;
        expect(painter.art.scene, scene);
        return painter;
      }

      await show('tottori.tottori', 7);
      await show('tottori.koyama', 12);
      await show('tottori.koyama', 17, tube: true);
      final before = await show('tottori.yonago', 21, reduced: true);
      await t.pump(const Duration(milliseconds: 200));
      final after = await show('tottori.yonago', 21, reduced: true);
      expect(after.metres, before.metres);
      await t.pumpWidget(const SizedBox());
    },
  );
}
