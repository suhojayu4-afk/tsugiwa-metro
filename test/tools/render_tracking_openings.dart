import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsugiwa_metro/core/pixel/pixel_scene.dart';
import 'package:tsugiwa_metro/features/trip/widgets/cabin_scene.dart';
import 'package:tsugiwa_metro/features/trip/widgets/side_train_view.dart';
import 'package:tsugiwa_metro/features/trip/widgets/tracking_intro.dart';
import 'package:tsugiwa_metro/features/trip/widgets/trip_scene_view.dart';

import 'region_fixture.dart';

/// Set FFMPEG to the encoder executable. SHOTS optionally filters by enum name.
void main() {
  testWidgets('all tracking openings play, dissolve and release the trip view', (tester) async {
    final out = Directory(Platform.environment['OPENINGS_OUT'] ?? 'docs/captures/tracking_openings')
      ..createSync(recursive: true);
    final tmp = Directory.systemTemp.createTempSync('opening');
    addTearDown(() => tmp.deleteSync(recursive: true));
    tester.view.physicalSize = const Size(1008, 420);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final city = loadRegion('tokyo');
    await tester.runAsync(() async {
      await (FontLoader('DotGothic16')..addFont(rootBundle.load('assets/fonts/DotGothic16-Regular.ttf'))).load();
      await (FontLoader('Galmuri11')..addFont(rootBundle.load('assets/fonts/Galmuri11-Bold.ttf'))).load();
    });
    for (final shot in TrackingShot.values) {
      final filter = Platform.environment['SHOTS'];
      if (filter != null && !filter.split(',').contains(shot.name)) continue;
      final i = shot.index;
      final now = DateTime(2026, 12, 20, [11, 17, 21, 7, 16, 12, 17, 21, 10, 17, 21, 16, 13, 9][i], 26);
      final underground = [1, 7, 10].contains(i);
      final theme = [
        'city',
        'city',
        'river',
        'city',
        'city',
        'city',
        'city',
        'city',
        'flower',
        'river',
        'city',
        'seaside',
        'oldtown',
        'snow',
      ][i];
      final station =
          Platform.environment['OPENING_STATION'] ??
          ['shibuya', 'asakusa', 'shinjuku', 'ueno', 'shibuya', 'tokyo'][i % 6];
      final stationId = 'tokyo.$station';
      final destination =
          Platform.environment['OPENING_DESTINATION'] ?? (station == 'asakusa' ? 'tokyo.shibuya' : 'tokyo.asakusa');
      final color = Color([0xffff8b14, 0xff12ae92, 0xff5bad47, 0xff4e8bfa, 0xffe74146, 0xff188bcc][i % 6]);
      final base = '${out.path}/${(i + 1).toString().padLeft(2, "0")}_${shot.name}';
      await tester.runAsync(() async {
        await CabinArt.load(cabinScene(city, stationId, now.hour, underground)!);
        if (shot.fromInside) {
          await WindowArt.load(dayPartOf(now), theme, underground, shot);
        }
        if (!shot.waiting && !shot.fromInside) {
          await SideTrainArt.loadWith(dayPartOf(now), SceneArt.load, theme: theme);
        }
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
                stationId: stationId,
                lineId: 'tokyo.ginza',
                destination: city.station(destination).name.ja,
                introShot: shot,
                atStation: shot.waiting,
                underground: underground,
                lineColor: color,
                theme: theme,
                now: now,
              ),
            ),
          ),
        ),
      );
      for (int k = 0; k < 7; k++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 45)));
        await tester.pump();
      }
      expect(find.byType(TripOpening), findsOneWidget);
      final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final raw = File('${tmp.path}/clip.rgba');
      final sink = raw.openSync(mode: FileMode.write);
      try {
        for (int f = 0; f < (shot.fromInside ? 93 : 68); f++) {
          if (f > 0) await tester.pump(const Duration(milliseconds: 40));
          if (f == 44) expect(find.byType(TripOpening), findsOneWidget);
          if (f == (shot.fromInside ? 88 : 63)) expect(find.byType(TripOpening), findsNothing);
          await tester.runAsync(() async {
            final image = await boundary.toImage(pixelRatio: 2);
            sink.writeFromSync((await image.toByteData())!.buffer.asUint8List());
            if (f == [32, 15, 37, 28, 38, 24, 17, 13, 31, 30, 22, 28, 17, 27][i]) {
              File('$base.png')
                  .writeAsBytesSync((await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List());
            }
            image.dispose();
          });
        }
      } finally {
        sink.closeSync();
      }
      await tester.pumpWidget(const SizedBox());
      final result = Process.runSync(Platform.environment['FFMPEG'] ?? 'ffmpeg', [
        '-loglevel',
        'error',
        '-y',
        '-f',
        'rawvideo',
        '-pix_fmt',
        'rgba',
        '-s',
        '672x280',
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
      ]);
      expect(result.exitCode, 0, reason: result.stderr.toString());
    }
  }, timeout: const Timeout(Duration(minutes: 10)));
}
