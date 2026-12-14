import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:tsugiwa_metro/data/models/route_map.dart';
import 'package:tsugiwa_metro/features/route_map/map_seasons.dart';

void main() {
  testWidgets('Landmark animations keep the building fixed and move only small details', (tester) async {
    await tester.runAsync(() async {
      final assets = <String, int>{};
      for (final city in ['tokyo', 'osaka', 'sapporo', 'fukuoka', 'sendai', 'tottori']) {
        final json = jsonDecode(File('assets/cities/$city/map.json').readAsStringSync()) as Map<String, dynamic>;
        final map = RouteMapData.fromJson(json, const {});
        for (final lm in map.landmarks) {
          expect(assets.containsKey(lm.image), isFalse, reason: lm.image);
          assets[lm.image] = lm.frames;
        }
      }
      expect(assets.length, 104);
      expect(assets.values.where((f) => f == 32).length, 6);
      expect(assets.values.where((f) => f == 16).length, 95);
      expect(assets.values.where((f) => f == 1).length, 3);
      for (final asset in MapSeasons.landmarkArt) {
        assets[asset] = 16;
      }
      for (final MapEntry(key: key, value: frames) in assets.entries) {
        final codec = await ui.instantiateImageCodec(File(key).readAsBytesSync());
        final image = (await codec.getNextFrame()).image;
        try {
          expect(image.width % frames, 0);
          final width = image.width ~/ frames;
          expect(width, inInclusiveRange(24, 121), reason: key);
          if (frames == 1) continue;
          final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
          final pixels = bytes!.buffer.asUint32List(bytes.offsetInBytes);
          var changed = 0;
          for (var y = 0; y < image.height; y++) {
            for (var x = 0; x < width; x++) {
              final pos = y * image.width + x;
              for (var frame = 1; frame < frames; frame++) {
                if (pixels[pos] != pixels[pos + frame * width]) {
                  changed++;
                  break;
                }
              }
            }
          }
          expect(changed, greaterThan(0), reason: key);
          expect(changed / (width * image.height), lessThan(0.10), reason: key);
        } finally {
          image.dispose();
          codec.dispose();
        }
      }
    });
  });
}
