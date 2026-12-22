// The trip view from the cab, every surroundings by day, evening and night:
// docs/captures/layered_train/cab.png
//   flutter test test/tools/render_cab.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsugiwa_metro/core/pixel/pixel_scene.dart';
import 'package:tsugiwa_metro/features/trip/widgets/side_train_view.dart';
import 'package:tsugiwa_metro/features/trip/widgets/trip_scene_view.dart';

import 'region_fixture.dart';

void main() {
  testWidgets('cab', (tester) async {
    // Exercise the forward view in a region without passenger artwork.
    final city = loadRegion('sapporo');
    const themes = ['city', 'suburb', 'oldtown', 'country', 'seaside', 'mountain'];
    await tester.runAsync(() async {
      for (final env in SideTrainArt.themes) {
        for (final p in DayPart.values) {
          await CabArt.load(env, p);
        }
      }
      for (final t in themes) {
        for (final p in DayPart.values) {
          await SideTrainArt.loadWith(p, SceneArt.load, theme: t);
        }
      }
    });
    tester.view.physicalSize = Size(1800, 40.0 + themes.length * 300);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final shot = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: RepaintBoundary(
            key: shot,
            child: Container(
              color: const Color(0xFFF4F4F1),
              padding: const EdgeInsets.all(8),
              child: Column(
                children: [
                  for (final t in themes)
                    Row(
                      children: [
                        for (final h in [11, 17, 22])
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.all(4),
                              child: TripSceneView(
                                city: city,
                                stationId: 'sapporo.asabu',
                                lineId: 'sapporo.namboku',
                                atStation: false,
                                underground: false,
                                lineColor: const Color(0xFF1E73BE),
                                theme: t,
                                electric: t == 'city',
                                now: DateTime(2026, 11, 24, h),
                              ),
                            ),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 60));
    }
    await tester.runAsync(() async {
      final b = shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final img = await b.toImage(pixelRatio: 2);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      File('docs/captures/layered_train/cab.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
    await tester.pumpWidget(const SizedBox());
  });
}
