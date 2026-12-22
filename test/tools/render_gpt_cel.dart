import 'dart:io';
import 'dart:ui';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('animated cel', (t) async {
    await t.runAsync(() async {
      const root = 'docs/captures/three_methods';
      final codec = await instantiateImageCodec(
        File('$root/cel.png').readAsBytesSync(),
      );
      final cel = (await codec.getNextFrame()).image;
      final raw = File('$root/pass.rgba');
      final sink = raw.openSync(mode: FileMode.write);
      for (int f = 0; f < 60; f++) {
        final rec = PictureRecorder(), c = Canvas(rec);
        c.scale(.5);
        final p = Paint()
          ..isAntiAlias = false
          ..filterQuality = FilterQuality.low;
        c.drawImage(cel, Offset.zero, p);
        final path = Path();
        for (final x in [166.0, 881.0])
          path.addRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(x, 250, x < 500 ? 627 : 630, 297),
              const Radius.circular(29),
            ),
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

        for (int j = 0; j < 95; j++) {
          int y = 454 + (j * 17) % 86;
          box(
            (j * 631 - f * 7) % 1680,
            y,
            5 + j % 17,
            3,
            ((80 + 60 * math.sin(.105 * f + j)).round() << 24) | 0xffdc80,
          );
        }
        for (int i = 0; i < 3; i++) {
          int x = (i * 800 + 347 - 40 * f) % 2400 - 230;
          box(x, 523, 204, 44, 0xff47355b);
          for (int j = 0; j < 9; j++) {
            int a = x + j * 23, y = 497 + (j * 13) % 25;
            box(a, y, 24, 40, 0xff49345b);
            box(a + 3, y - 5, 19, 6, 0xff5d4068);
            box(a + 7, y - 10, 10, 6, 0xff553563);
            box(a + 12, y + 4, 5, 4, 0xffffb261);
          }
        }
        for (int j = 0; j < 12; j++) {
          int x = (300 * j - 60 * f) % 3600 - 80;
          box(x, 495, 10, 55, 0xff322742);
          box(x + 1, 495, 3, 55, 0xff99625b);
          if (j % 6 == 3) {
            box(x, 240, 25, 340, 0xff30253c);
            box(x + 2, 240, 4, 340, 0xffa36155);
            box(x - 6, 332, 37, 34, 0xff4b3857);
            box(x - 6, 337, 37, 4, 0xffb77664);
            box(x - 22, 271, 70, 8, 0xff372741);
          }
        }
        box(0, 497, 1680, 8, 0xff352439);
        box(0, 495, 1680, 2, 0xffffbb70);
        box(0, 528, 1680, 4, 0xff493552);
        final pic = rec.endRecording();
        final img = await pic.toImage(836, 470);
        sink.writeFromSync((await img.toByteData())!.buffer.asUint8List());
        img.dispose();
        pic.dispose();
      }
      sink.closeSync();
      final res = Process.runSync(Platform.environment['FFMPEG']!, [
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
        '$root/02.gif',
      ]);
      expect(res.exitCode, 0, reason: res.stderr.toString());
      raw.deleteSync();
    });
  });
}
