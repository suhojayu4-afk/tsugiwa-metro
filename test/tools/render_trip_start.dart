// Set FFMPEG to the ffmpeg executable, then flutter test test/tools/render_trip_start.dart
import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsugiwa_metro/core/pixel/pixel_scene.dart';
import 'package:tsugiwa_metro/features/trip/widgets/side_train_view.dart';
import 'package:tsugiwa_metro/features/trip/widgets/tracking_intro.dart';
import 'package:tsugiwa_metro/features/trip/widgets/trip_scene_view.dart';

import 'region_fixture.dart';

void main() {
  testWidgets('trip start previews', (tester) async {
    // Exercise the forward view in a region without passenger artwork.
    final city = loadRegion('sapporo');
    final out = Directory('docs/captures/pixel_departure')
      ..createSync(recursive: true);
    final tmp = Directory.systemTemp.createTempSync('trip_start');
    addTearDown(() => tmp.deleteSync(recursive: true));
    tester.view.physicalSize = const Size(864, 360);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    for (final name in ['tunnel', ...SideTrainArt.themes]) {
      const filter = String.fromEnvironment('SCENE');
      if (filter.isNotEmpty && name != filter) continue;
      final tunnel = name == 'tunnel';
      final theme = tunnel ? 'city' : name;
      for (final hour in tunnel ? [22] : [11, 17, 22]) {
        final now = DateTime(2026, 11, 24, hour);
        final part = dayPartOf(now);
        final base = '${out.path}/${name}_${part.name}';
        await tester.runAsync(() async {
          await CabArt.load(theme, part);
          await WindowArt.load(part, theme, tunnel, TrackingShot.orbit);
        });
        final key = GlobalKey();
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            home: RepaintBoundary(
              key: key,
              child: ColoredBox(
                color: const Color(0xff101825),
                child: TripSceneView(
                  city: city,
                  introShot: TrackingShot.orbit,
                  stationId: 'sapporo.asabu',
                  lineId: 'sapporo.namboku',
                  atStation: false,
                  underground: tunnel,
                  lineColor: const Color(0xff1e73be),
                  theme: theme,
                  electric: !['country', 'mountain'].contains(theme),
                  now: now,
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
        expect(find.byType(TripOpening), findsOneWidget);
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final raw = File('${tmp.path}/clip.rgba');
        final sink = raw.openSync(mode: FileMode.write);
        try {
          for (var i = 0; i < 100; i++) {
            if (i > 0) await tester.pump(const Duration(milliseconds: 40));
            if (i == 88) expect(find.byType(TripOpening), findsNothing);
            await tester.runAsync(() async {
              final img = await boundary.toImage(pixelRatio: 2);
              final data = await img.toByteData();
              sink.writeFromSync(data!.buffer.asUint8List());
              img.dispose();
            });
          }
        } finally {
          sink.closeSync();
        }
        await tester.pumpWidget(const SizedBox());
        final result = Process.runSync(
          Platform.environment['FFMPEG'] ?? 'ffmpeg',
          [
            '-loglevel',
            'error',
            '-y',
            '-f',
            'rawvideo',
            '-pix_fmt',
            'rgba',
            '-s',
            '864x360',
            '-r',
            '25',
            '-i',
            raw.path,
            '-c:v',
            'libx264',
            '-threads',
            '4',
            '-preset',
            'veryfast',
            '-crf',
            '14',
            '-pix_fmt',
            'yuv420p',
            '-movflags',
            '+faststart',
            '$base.mp4',
          ],
        );
        expect(result.exitCode, 0, reason: result.stderr.toString());
      }
    }
  }, timeout: const Timeout(Duration(minutes: 10)));
}
