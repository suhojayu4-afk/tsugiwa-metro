import 'dart:io';
import 'dart:ui';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:tsugiwa_metro/core/pixel/pixel_scene.dart';

void main() {
  testWidgets('passenger seat studies', (tester) async {
    await tester.runAsync(() async {
      final out = Directory('docs/captures/three_methods')
        ..createSync(recursive: true);
      final tmp = Directory.systemTemp.createTempSync();
      {
        final v = 1;
        final k = ['', 'seaside_', ''][v],
            part = ['day', 'evening', 'night'][v];
        final far = await SceneArt.load('assets/art/side_${k}far_$part.webp');
        final mid = await SceneArt.load('assets/art/side_${k}mid_$part.webp');
        final file = File('${tmp.path}/raw');
        final sink = file.openSync(mode: FileMode.write);
        for (int f = 0; f < 72; f++) {
          final rec = PictureRecorder(),
              p = Paint()
                ..isAntiAlias = false
                ..filterQuality = FilterQuality.none;
          final c = Canvas(rec);
          c.translate(0, 18);
          void r(int x, int y, int w, int h, int col, [int a = 255]) {
            c.drawRect(
              Rect.fromLTWH(
                x.toDouble(),
                y.toDouble(),
                w.toDouble(),
                h.toDouble(),
              ),
              p..color = Color(col | a << 24),
            );
          }

          const ink = 0x252437, metal = 0x818899, shine = 0xf9f5e7;
          final wall = [0xe3e5dc, 0xf2d4ae, 0x9696b1][v],
              trim = [0x218d85, 0xdf653b, 0x6a5dad][v],
              seat = [0x328985, 0x146467, 0x894572][v],
              lit = [0x5fb4a3, 0x4a9592, 0xb36b94][v];
          void pole(int x, int y, int h) {
            r(x, y, 4, h, ink);
            r(x + 1, y, 2, h, metal);
            r(x + 1, y, 1, h, shine);
          }

          void pane(int x, int y, int w, int h) {
            for (int a = 0; a < 4; a++) {
              final i = 3 - a;
              final col = [metal, shine, ink, 0x393943][a];
              r(x - i, y - i + 2, w + i * 2, h + i * 2 - 4, col);
              r(x - i + 2, y - i, w + i * 2 - 4, h + i * 2, col);
            }
            c.save();
            c.clipRect(
              Rect.fromLTWH(
                x.toDouble(),
                y.toDouble(),
                w.toDouble(),
                h.toDouble(),
              ),
            );
            r(x, y, w, h, 0x99cafa);
            void tile(Image img, int speed, int bottom) {
              for (
                int j = -(f * speed) % img.width - img.width;
                j < 320;
                j += img.width
              ) {
                c.drawImage(
                  img,
                  Offset(j.toDouble(), (bottom - img.height).toDouble()),
                  p..color = const Color(0xffffffff),
                );
              }
            }

            tile(far, 1, 108);
            tile(mid, 4, 131);
            if (v != 1)
              tile(mid, 4, 126);
            else {
              for (int j = 0; j < 40; j++) {
                r(
                  (j * 71 - f * 2) % 336 - 8,
                  71 + j % 9,
                  2 + j % 7,
                  1,
                  0xffe5aa,
                  150,
                );
              }
            }
            for (int a = 0; a < 2; a++) r(0, 84 + a * 6, 320, 2, 0x413649, 200);
            for (int j = -(f * 9) % 126 - 126; j < 320; j += 126) {
              r(j, 84, 3, 50, ink);
              if ((j + f * 9) % 504 == 0) {
                r(j, 0, 7, 105, 0x393342);
                r(j + 1, 0, 2, 105, metal);
                r(j - 4, 43, 15, 5, ink);
              }
            }
            for (int j = 0; j < h; j++) {
              r(x + w ~/ 2 - j ~/ 2, y + j, 10, 1, shine, 28);
              r(x + w ~/ 2 - j ~/ 2 + 13, y + j, 2, 1, shine, 43);
            }
            r(x, y, w, 3, ink, 70);
            r(x, y, 2, h, ink, 70);
            r(x, y + h - 1, w, 1, shine, 100);
            c.restore();
          }

          void bench(int x, int w) {
            r(x, 102, w, 34, ink);
            r(x + 3, 121, w - 6, 12, 0x626071);
            r(x + 4, 125, w - 8, 2, metal);
            r(x, 98, w, 22, ink);
            r(x + 1, 99, w - 2, 18, seat);
            for (int j = x + 3; j < x + w - 2; j += 3) {
              r(j, 101, 1, 14, lit, 100);
              r(j, 110, 1, 2, shine, 42);
            }
            r(x + 1, 99, w - 2, 2, lit);
            r(x - 2, 115, w + 4, 10, ink);
            r(x - 1, 116, w + 2, 7, seat);
            r(x, 116, w, 3, lit);
            for (int j = x + 26; j < x + w - 3; j += 27) {
              r(j, 100, 1, 15, ink, 100);
              r(j, 117, 1, 6, ink, 115);
              r(j + 1, 101, 1, 13, shine, 55);
            }
            for (int j in [x - 3, x + w - 1]) {
              r(j - 2, 98, 8, 28, metal);
              r(j, 99, 4, 24, wall);
              pole(j, 19, 83);
            }
          }

          void door(int x) {
            r(x, 21, 96, 114, ink);
            for (int j in [x + 2, x + 49]) {
              r(j, 23, 45, 109, metal);
              r(j + 1, 23, 42, 108, wall);
              r(j + 2, 24, 1, 106, shine);
              pane(j + 7, 37, 31, 57);
              r(j + 10, 101, 25, 5, trim);
              r(j + 13, 103, 18, 1, shine);
              r(j + 14, 29, 16, 2, metal);
            }
            r(x, 132, 96, 2, shine);
          }

          r(0, -18, 320, 180, 0x433849);
          r(0, -18, 320, 18, 0xc5a384);
          r(0, -12, 320, 6, 0xffebbc);
          r(0, -14, 320, 2, 0x715255);
          for (int x = 0; x < 320; x += 40) r(x, -12, 2, 6, 0x705757);
          r(0, 0, 320, 144, wall);
          r(0, 132, 320, 12, 0x504e62);
          for (int j = 0; j < 320; j += 17) r(j, 135, 1, 9, ink, 110);
          r(0, 23, 320, 3, trim);
          r(0, 27, 320, 1, shine);
          if (v == 0) {
            door(-33);
            pane(76, 33, 103, 57);
            pane(186, 33, 103, 57);
            bench(71, 223);
            door(304);
          }
          if (v == 1) {
            pane(18, 29, 138, 62);
            pane(164, 29, 138, 62);
            bench(13, 294);
            r(15, 94, 290, 2, 0x995442);
          }
          if (v == 2) {
            door(112);
            for (final j in [-14, 220]) {
              pane(j, 33, 114, 57);
              bench(j - 4, 123);
            }
          }
          r(0, 0, 320, 6, ink);
          r(0, 1, 320, 3, metal);
          for (int j = 0; j < 320; j += 80) {
            r(j + 2, 5, 76, 16, metal);
            r(j + 3, 6, 74, 14, wall);
            for (int h = 0; h < 3; h++) {
              r(j + 6 + h * 23, 7, 21, 12, [trim, 0xf4b766, 0x6083a0][h]);
              r(j + 8 + h * 23, 9, 13, 2, shine);
              r(j + 8 + h * 23, 13, 8, 1, shine);
              r(j + 8 + h * 23, 15, 10, 1, shine);
            }
          }
          if (v != 1) {
            final j = v == 0 ? 0 : 114;
            r(j, 5, 92, 16, ink);
            r(j + 3, 7, 86, 12, 0xf2edda);
            r(j + 7, 13, 78, 2, trim);
            for (int a = 0; a < 10; a++) {
              r(j + 8 + 8 * a, 12, 3, 4, ink);
              r(j + 9 + 8 * a, 13, 1, 2, shine);
              r(j + 7 + 8 * a, 9, 5, 1, metal);
            }
          }
          r(0, 1, 320, 2, shine);
          for (int j = v == 1 ? 24 : 8; j < 320; j += v == 1 ? 68 : 38) {
            int d = (2 * math.sin(f * math.pi / 18 + j * .008)).round();
            for (int a = 0; a < 22; a++) {
              int xx = j + (d * a / 22).round();
              r(xx, 2 + a, 4, 1, ink);
              r(xx + 1, 2 + a, 2, 1, 0xbab19d);
            }
            int xx = j + d;
            for (int a = 0; a < 10; a++) {
              int u = a < 2 || a > 7 ? 3 : 5;
              r(xx + 2 - u, 23 + a, 2 * u, 1, ink);
              r(xx + 3 - u, 23 + a, 2 * u - 2, 1, shine);
              if (a > 1 && a < 8) r(xx, 23 + a, 4, 1, 0x666276);
            }
          }
          if (v == 1) {
            r(0, 0, 320, 144, 0xff813f, 27);
            for (int x = 0; x < 320; x += 17) r(x, 144, 1, 18, ink, 120);
            for (int x = 0; x < 320; x += 54) {
              r(x + 8, 133, 29, 3, ink);
              r(x + 9, 134, 25, 1, metal);
            }
            for (int y = 99; y < 162; y++) {
              if (y > 122 && y < 144) continue;
              for (int x = 0; x < 320; x += 142) {
                final start = x + 13 + (y - 99) ~/ 2 - f ~/ 4;
                r(start, y, 67, 1, 0xffad57, 51);
                r(start + 3, y, 3, 1, 0xffde8f, 75);
              }
            }
            for (int j = 0; j < 3; j++) {
              final x = (j * 252 - f * 9) % 756;
              for (int y = 98; y < 162; y++)
                r(x - (y - 98) ~/ 2, y, 11, 1, 0x33203a, 68);
            }
          }
          if (v == 2) r(0, 0, 320, 144, 0x191441, 38);
          for (int j = 0; j < 12; j++) {
            r(j, 0, 1, 144, ink, 65 - j * 5);
            r(319 - j, 0, 1, 144, ink, 65 - j * 5);
          }
          final pic = rec.endRecording();
          final img = await pic.toImage(320, 180);
          final data = await img.toByteData();
          sink.writeFromSync(data!.buffer.asUint8List());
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
          '320x180',
          '-r',
          '24',
          '-i',
          file.path,
          '-vf',
          'scale=960:540:flags=neighbor',
          '-c:v',
          'libx264',
          '-crf',
          '14',
          '-pix_fmt',
          'yuv420p',
          '-movflags',
          '+faststart',
          '${out.path}/03.mp4',
        ]);
        expect(res.exitCode, 0, reason: res.stderr.toString());
      }
      tmp.deleteSync(recursive: true);
    });
  });
}
