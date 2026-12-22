import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:tsugiwa_metro/features/trip/widgets/cabin_scene.dart';

import 'region_fixture.dart';

void main() {
  testWidgets('render all regional cabin views', (tester) async {
    await tester.runAsync(() async {
      final out = Directory('docs/captures/regional')
        ..createSync(recursive: true);
      final tmp = Directory.systemTemp.createTempSync('cabin');
      try {
        for (final id in regionalWindows.keys) {
          final city = loadRegion(id);
          final raw = File('${tmp.path}/raw');
          final sink = raw.openSync(mode: FileMode.write);
          for (final hour in [7, 12, 17, 21]) {
            final arts = <CabinArt>[];
            for (final anchor in regionalWindows[id]!.keys) {
              final scene = cabinScene(city, '$id.$anchor', hour, false)!;
              expect(scene.view, regionalWindows[id]![anchor]);
              arts.add(await CabinArt.load(scene));
            }
            for (int f = 0; f < 60; f++) {
              final rec = ui.PictureRecorder(), c = ui.Canvas(rec);
              for (int i = 0; i < 4; i++) {
                c.save();
                c.translate((i % 2) * 576.0, (i ~/ 2) * 240.0);
                CabinPainter(
                  arts[i],
                  f * 1.1,
                  null,
                ).paint(c, const ui.Size(576, 240));
                c.restore();
              }
              final pic = rec.endRecording();
              final img = await pic.toImage(1152, 480);
              sink.writeFromSync(
                (await img.toByteData())!.buffer.asUint8List(),
              );
              if (f == 0) {
                File('${out.path}/${id}_$hour.png').writeAsBytesSync(
                  (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer
                      .asUint8List(),
                );
              }
              img.dispose();
              pic.dispose();
            }
          }
          sink.closeSync();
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
              '1152x480',
              '-r',
              '20',
              '-i',
              raw.path,
              '-c:v',
              'libx264',
              '-threads',
              '4',
              '-preset',
              'veryfast',
              '-crf',
              '15',
              '-pix_fmt',
              'yuv420p',
              '-movflags',
              '+faststart',
              '${out.path}/$id.mp4',
            ],
          );
          expect(result.exitCode, 0, reason: result.stderr.toString());
        }
      } finally {
        tmp.deleteSync(recursive: true);
      }
    });
  }, timeout: const Timeout(Duration(minutes: 6)));
}

