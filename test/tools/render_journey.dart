// A walk through the whole app as a Korean user in Tottori would see it on a
// phone (390 x 844): the platform tab and its scroll, the route map, MY, and
// the settings. For a look over everything at once.
//
//   flutter test test/tools/render_journey.dart
//   -> docs/captures/journey/*.png
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tsugiwa_metro/app.dart';
import 'package:tsugiwa_metro/core/services.dart';
import 'package:tsugiwa_metro/data/my_catalog.dart';
import 'package:tsugiwa_metro/data/my_store.dart';
import 'package:tsugiwa_metro/data/route_store.dart';
import 'package:tsugiwa_metro/data/weather/weather_source.dart';
import 'package:tsugiwa_metro/features/onboarding/onboarding_screen.dart';
import 'package:tsugiwa_metro/features/settings/app_city.dart';
import 'package:tsugiwa_metro/features/settings/app_language.dart';
import 'package:tsugiwa_metro/features/trip/location_source.dart';
import 'package:tsugiwa_metro/platform/home_widget_bridge.dart';
import 'package:tsugiwa_metro/platform/live_status_bridge.dart';

class _FakeWeather implements WeatherSource {
  @override
  Future<WeatherNow> fetch(WeatherArea area) async =>
      const WeatherNow(kind: WeatherKind.cloudy, tempC: 9.5, humidity: 70, rainChance: 40);
}

void main() {
  final out = Directory('docs/captures/journey')..createSync(recursive: true);
  final shot = GlobalKey();

  testWidgets('journey', (tester) async {
    SharedPreferences.setMockInitialValues({
      OnboardingFlag.key: true,
      AppCity.key: 'tottori',
      AppCity.receivedKey: ['tokyo', 'tottori'],
      AppLanguage.key: 'ko',
    });
    Services.routes = RouteStore();
    rootBundle.clear();
    MyCatalog.resetCache();
    Services.my = MyStore();
    Services.homeWidget = const NoHomeWidget();
    Services.weather = _FakeWeather();
    Services.live = const NoopLiveStatusBridge();
    Services.location = const NoLocationSource();
    AppLanguage.override.value = 'ko';
    AppCity.current.value = 'tottori';
    AppCity.received.value = {'tokyo', 'tottori'};

    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    await tester.runAsync(() async {
      Future<void> font(String family, String file) async {
        final l = FontLoader(family)..addFont(rootBundle.load('assets/fonts/$file'));
        await l.load();
      }

      // The phone's own font, for the small text: one with Hangul.
      await font('Roboto', 'Galmuri11.ttf');
      await font('DotGothic16', 'DotGothic16-Regular.ttf');
      await font('Galmuri11', 'Galmuri11.ttf');
      final icons = FontLoader('MaterialIcons')
        ..addFont(
          Future.value(
            ByteData.sublistView(
              File('C:/dev/flutter/bin/cache/artifacts/material_fonts/materialicons-regular.otf').readAsBytesSync(),
            ),
          ),
        );
      await icons.load();
    });

    Future<void> settle([int n = 60]) async {
      for (var i = 0; i < n; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 40));
      }
    }

    Future<void> save(String name) => tester.runAsync(() async {
      final b = shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final img = await b.toImage(pixelRatio: 2);
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      File('${out.path}/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    });

    Future<void> scrollShots(String name, int pages) async {
      final states = tester
          .stateList<ScrollableState>(find.byType(Scrollable))
          .where((s) => s.position.axis == Axis.vertical)
          .toList();
      if (states.isEmpty) return;
      final pos = states.first.position;
      for (var p = 1; p <= pages; p++) {
        pos.jumpTo((pos.pixels + 560).clamp(0.0, pos.maxScrollExtent));
        await settle(25);
        await save('${name}_$p');
      }
    }

    Future<bool> tapText(String text) async {
      final f = find.text(text);
      if (f.evaluate().isEmpty) return false;
      await tester.tap(f.last, warnIfMissed: false);
      await settle();
      return true;
    }

    await tester.pumpWidget(RepaintBoundary(key: shot, child: const TsugiwaApp()));
    await settle(150);
    await save('1_platform');
    await scrollShots('1_platform', 3);

    if (await tapText('노선도')) {
      await settle(120);
      await save('2_map');
    }
    if (await tapText('MY')) {
      await save('3_my');
      await scrollShots('3_my', 1);
      if (await tapText('전철')) {
        await save('3_my_2');
      }
    }
  });
}
