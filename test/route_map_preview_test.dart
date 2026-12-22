import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tsugiwa_metro/data/models/city.dart';
import 'package:tsugiwa_metro/features/route_map/route_map_screen.dart';
import 'package:tsugiwa_metro/l10n/app_localizations.dart';

import 'new_cities_test.dart' show loadCity;
import 'tottori_city_test.dart' show loadTottori;
import 'trip_logic_test.dart' show loadTokyo;

// The small picture shown while 路線図 loads stays usable until the map takes
// its place, and is let go of only once.

Widget _app(Widget home) => MaterialApp(
  locale: const Locale('ja'),
  localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: home),
);

bool _preview() => find.byType(RawImage).evaluate().any((e) => (e.widget as RawImage).image != null);

bool _map() => find
    .byWidgetPredicate((w) => w is CustomPaint && w.painter.runtimeType.toString() == '_TerrainPainter')
    .evaluate()
    .isNotEmpty;

/// Real time passes (asset reads, decoding), then the screen is built anew,
/// as when something else on it changes while the map is still loading.
Future<void> _step(WidgetTester tester, CityData city) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1)));
  await tester.pumpWidget(_app(RouteMapScreen(city: city)));
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    // Loads begun in one test must not be waited for in the next.
    rootBundle.clear();
  });

  // Another city in each test: a city's map data is kept once loaded, and data
  // loaded in one test does not arrive in the next one's fake time.
  for (final (name, load) in [('Tottori', loadTottori), ('Osaka', () => loadCity('osaka'))]) {
    testWidgets('$name: the loading picture is drawn until the map is in', (tester) async {
      final city = load();
      await tester.pumpWidget(_app(RouteMapScreen(city: city)));
      var previews = 0;
      for (var i = 0; i < 3000 && !_map(); i++) {
        await _step(tester, city);
        expect(tester.takeException(), isNull);
        if (_preview()) previews++;
      }
      expect(previews, greaterThan(0));
      expect(_map(), isTrue);
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    });
  }

  // Tokyo's map goes on using the loading picture; the other cities' do not.
  for (final (name, load) in [('Tokyo', loadTokyo), ('Fukuoka', () => loadCity('fukuoka'))]) {
    testWidgets('$name: leaving while the map loads', (tester) async {
      final city = load();
      await tester.pumpWidget(_app(RouteMapScreen(city: city)));
      for (var i = 0; i < 3000 && !_preview(); i++) {
        await _step(tester, city);
      }
      expect(_preview(), isTrue);
      expect(_map(), isFalse);
      await tester.pumpWidget(const SizedBox());
      // The rest of the loading comes in after the screen is gone.
      for (var i = 0; i < 200; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
        await tester.pump();
      }
      expect(tester.takeException(), isNull);
    });
  }
}
