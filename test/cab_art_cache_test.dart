import 'package:flutter_test/flutter_test.dart';
import 'package:tsugiwa_metro/core/pixel/pixel_scene.dart';
import 'package:tsugiwa_metro/features/trip/widgets/trip_scene_view.dart';

void main() {
  testWidgets('CabArt keeps only the surroundings seen last', (tester) async {
    await tester.runAsync(() async {
      String asset(String set) => 'assets/art/train3d/cab3_$set.webp';
      final city = await CabArt.load('city', DayPart.day);
      await CabArt.load('town', DayPart.day);
      expect(identical(await CabArt.load('city', DayPart.day), city), isTrue);
      await CabArt.load('seaside', DayPart.day);
      await Future<void>.delayed(Duration.zero);
      expect(CabArt.cachedCount, CabArt.keep);
      expect(SceneArt.isCached(asset('town_day')), isFalse);
      expect(SceneArt.isCached(asset('city_day')), isTrue);

      await CabArt.load('mountain', DayPart.day);
      await Future<void>.delayed(Duration.zero);
      expect(SceneArt.isCached(asset('city_day')), isFalse);
      // A view still showing the dropped one can go on drawing it.
      expect(city.frames.debugDisposed, isFalse);
    });
  });
}
