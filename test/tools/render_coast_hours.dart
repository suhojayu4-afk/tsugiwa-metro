import 'dart:io';
import 'dart:ui';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('three coastal departures', (tester) async {
    await tester.runAsync(() async {
      const root = 'docs/captures/coast_hours';
      final tmp = Directory.systemTemp.createTempSync('coast');
      try {
        for (int v = 0; v < 3; v++) {
          final name = ['morning', 'noon', 'evening'][v];
          final codec = await instantiateImageCodec(
            File('$root/$name.png').readAsBytesSync(),
          );
          final cel = (await codec.getNextFrame()).image;
          final raw = File('${tmp.path}/frames');
          final sink = raw.openSync(mode: FileMode.write);
          final path = Path();
          for (final x in [166.0, 881.0]) {
            path.addRRect(
              RRect.fromRectAndRadius(
                Rect.fromLTWH(x, 250, 628, 296),
                const Radius.circular(29),
              ),
            );
          }
          int pick(int a, int b, int d) => [a, b, d][v] | 0xff000000;
          final ink = pick(0x424562, 0x243651, 0x201d3a),
              light = pick(0xffd899, 0xfffee0, 0xffad72);
          final leaf = pick(0x567777, 0x2b7066, 0x33355b),
              tip = pick(0x93ab86, 0x78b863, 0x554467);
          final steel = pick(0x898798, 0x7793a3, 0x5c5074);
          for (int f = 0; f < 60; f++) {
            final rec = PictureRecorder(), c = Canvas(rec);
            c.scale(.5);
            final p = Paint()
              ..isAntiAlias = false
              ..filterQuality = FilterQuality.low;
            c.drawImageRect(
              cel,
              Rect.fromLTWH(0, 0, cel.width.toDouble(), cel.height.toDouble()),
              const Rect.fromLTWH(0, 0, 1672, 940),
              p,
            );
            c.clipPath(path, doAntiAlias: false);
            void box(int x, int y, int w, int h, int color) {
              c.drawRect(
                Rect.fromLTWH(
                  x.toDouble(),
                  y.toDouble(),
                  w.toDouble(),
                  h.toDouble(),
                ),
                p..color = Color(color),
              );
            }

            for (int j = 0; j < 140; j++) {
              final a = math.sin(f * math.pi / 15 + j * 73);
              box(
                (j * 647 - f * 3) % 1680,
                458 + (j * 17) % 81,
                5 + j % 17,
                3,
                ((85 + 79 * a).round() << 24) | (v == 2 ? 0xffb3a1 : 0xfffbdc),
              );
            }
            // Low waterfront houses and wind-pruned pines behind the elevated line.
            for (int j = 0; j < 3; j++) {
              int x = (j * 800 + 560 - f * 40) % 2400 - 260;
              for (int i = 0; i < 3; i++) {
                final u = x + i * 57, y = 508 - (i * 19 + j * 8) % 22;
                box(u, y, 52, 64, steel);
                for (int k = 0; k < 5; k++)
                  box(u - 5 + k * 4, y - 3 * k, 62 - 8 * k, 4, ink);
                box(u + 10, y - 16, 34, 3, leaf);
                for (int k = 0; k < 3; k++) {
                  box(u + 6 + k * 14, y + 6, 10, 14, ink);
                  box(u + 7 + k * 14, y + 7, 7, 9, v == 2 ? light : tip);
                }
              }
              for (int m = 0; m < 2; m++) {
                final a = x + 180 + 52 * m, h = 471 - 24 * m + 9 * j;
                for (int i = 0; i < 12; i++) box(a - i, h + 8 * i, 10, 9, ink);
                for (int k = 0; k < 3; k++) {
                  final b = a - 28 + k * 16 - 17 * (k % 2), y = h + k * 17;
                  box(b, y, 54, 11, ink);
                  box(b + 4, y - 6, 44, 12, leaf);
                  box(b + 14, y - 10, 25, 7, leaf);
                  box(b + 16, y - 10, 18, 3, tip);
                }
              }
            }
            for (int j = 0; j < 12; j++) {
              int x = (300 * j - 60 * f) % 3600 - 80;
              box(x, 503, 10, 50, ink);
              box(x + 1, 503, 3, 50, steel);
              if (j % 6 == 3) {
                box(x, 235, 24, 330, ink);
                box(x + 3, 235, 6, 330, steel);
                box(x + 2, 235, 2, 330, light);
                box(x - 6, 332, 37, 33, ink);
                box(x - 6, 337, 37, 4, steel);
                box(x - 22, 271, 70, 8, ink);
                for (int i = 0; i < 3; i++)
                  box(x + 2, 387 + i * 10, 19, 5, light);
              }
            }
            box(0, 507, 1680, 7, ink);
            box(0, 504, 1680, 3, steel);
            box(0, 503, 1680, 2, light);
            box(0, 531, 1680, 4, ink);
            final pic = rec.endRecording();
            final img = await pic.toImage(836, 470);
            sink.writeFromSync((await img.toByteData())!.buffer.asUint8List());
            img.dispose();
            pic.dispose();
          }
          sink.closeSync();
          cel.dispose();
          codec.dispose();
          final res = Process.runSync(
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
              '836x470',
              '-r',
              '20',
              '-i',
              raw.path,
              '-filter_complex',
              'split[a][b];[a]palettegen[p];[b][p]paletteuse=dither=bayer:bayer_scale=4',
              '-loop',
              '0',
              '$root/$name.gif',
            ],
          );
          expect(res.exitCode, 0, reason: res.stderr.toString());
        }
      } finally {
        tmp.deleteSync(recursive: true);
      }
    });
  });
}
