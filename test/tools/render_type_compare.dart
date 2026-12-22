// The same screens in each text look (TypeMode), for choosing the type.
//   flutter test --no-pub test/tools/render_type_compare.dart
// Writes docs/captures/type_compare/<screen>_<look>.png (iPhone size).
// Preview fonts: Malgun Gothic (Korean) and Yu Gothic (Japanese) stand in
// for the iPhone's Apple SD Gothic Neo and Hiragino.
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tsugiwa_metro/app.dart';
import 'package:tsugiwa_metro/core/japan_time.dart';
import 'package:tsugiwa_metro/core/pixel/pixel_ui.dart';
import 'package:tsugiwa_metro/core/services.dart';
import 'package:tsugiwa_metro/data/city_repository.dart';
import 'package:tsugiwa_metro/data/models/timetable.dart';
import 'package:tsugiwa_metro/data/my_catalog.dart';
import 'package:tsugiwa_metro/data/my_store.dart';
import 'package:tsugiwa_metro/data/weather/weather_source.dart';
import 'package:tsugiwa_metro/features/my_room/my_room_screen.dart';
import 'package:tsugiwa_metro/features/platform/platform_screen.dart';
import 'package:tsugiwa_metro/features/settings/settings_screen.dart';
import 'package:tsugiwa_metro/features/trip/location_source.dart';
import 'package:tsugiwa_metro/features/trip/route_finder.dart';
import 'package:tsugiwa_metro/features/trip/trip_controller.dart';
import 'package:tsugiwa_metro/features/trip/trip_estimator.dart';
import 'package:tsugiwa_metro/features/trip/trip_screen.dart';
import 'package:tsugiwa_metro/features/trip/trip_service.dart';
import 'package:tsugiwa_metro/l10n/app_localizations.dart';
import 'package:tsugiwa_metro/platform/home_widget_bridge.dart';
import 'package:tsugiwa_metro/platform/live_status_bridge.dart';

class _Weather implements WeatherSource {
  @override
  Future<WeatherNow> fetch(WeatherArea area) async =>
      const WeatherNow(kind: WeatherKind.sunny, tempC: 6.1, humidity: 56, rainChance: 0);
}

class _NoGps implements LocationSource {
  @override
  Future<bool> ensurePermission() async => false;
  @override
  Future<bool> hasPermission() async => false;
  @override
  Future<GpsFix?> currentFix() async => null;
  @override
  Stream<GpsFix> watch({GpsPower power = GpsPower.precise, bool background = false}) => const Stream.empty();
  @override
  Stream<double> heading() => const Stream.empty();
}

void main() {
  testWidgets('type looks side by side', (tester) async {
    SharedPreferences.setMockInitialValues({'my.coins': 600});
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final out = Directory('docs/captures/type_compare')..createSync(recursive: true);
    await tester.runAsync(() async {
      final galmuri = FontLoader('Galmuri11')
        ..addFont(rootBundle.load('assets/fonts/Galmuri11.ttf'))
        ..addFont(rootBundle.load('assets/fonts/Galmuri11-Bold.ttf'));
      await galmuri.load();
      await (FontLoader('DotGothic16')..addFont(rootBundle.load('assets/fonts/DotGothic16-Regular.ttf'))).load();
      var dir = File(Platform.resolvedExecutable).parent;
      while (dir.parent.path != dir.path && !dir.path.endsWith('artifacts')) {
        dir = dir.parent;
      }
      Future<ByteData> file(String path) async => ByteData.sublistView(File(path).readAsBytesSync());
      await (FontLoader('MaterialIcons')..addFont(file('${dir.path}/material_fonts/materialicons-regular.otf'))).load();
      await (FontLoader('Korean')
            ..addFont(file('C:/Windows/Fonts/malgun.ttf'))
            ..addFont(file('C:/Windows/Fonts/malgunbd.ttf')))
          .load();
      await (FontLoader('Japanese')
            ..addFont(file('C:/Windows/Fonts/YuGothR.ttc'))
            ..addFont(file('C:/Windows/Fonts/YuGothB.ttc')))
          .load();
    });
    final city = (await tester.runAsync(() => CityRepository().loadCity('tokyo')))!;
    Services.homeWidget = const NoHomeWidget();
    Services.weather = _Weather();
    Services.my = MyStore();
    final catalog = (await tester.runAsync(MyCatalog.load))!;
    await tester.runAsync(() => Services.my.load(catalog: catalog));
    await Services.routes.load();
    final theme = buildTheme();

    Future<void> wait([int frames = 6]) async {
      for (var i = 0; i < frames; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 70)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    // Tuesday 12:08 in Tokyo.
    final phoneNow = DateTime.utc(2026, 12, 15, 3, 8);
    japanClock = () => phoneNow;
    final jst = japanNow();
    final route = RouteFinder(city).find('tokyo.shibuya', 'tokyo.asakusa', at: jst)!;
    final leg = route.legs.first;
    final ridden = city.trains[leg.lineId]!
        .candidates(leg.stationIds.first, leg.stationIds.last, jst, allowedStations: leg.stationIds.toSet())
        .firstWhere((d) => d.departMin < LineTimetable.serviceMinute(jst) - 3);

    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      for (final (look, lang) in [
        (TypeMode.classic, 'ko'),
        (TypeMode.pixel, 'ko'),
        (TypeMode.classic, 'ja'),
        (TypeMode.pixel, 'ja'),
      ]) {
        typeMode = look;
        final name = lang == 'ko' ? look.name : '${look.name}_ja';
        final key = GlobalKey();
        Widget app(Widget home) => MaterialApp(
          debugShowCheckedModeBanner: false,
          locale: Locale(lang),
          theme: theme.copyWith(
            platform: TargetPlatform.iOS,
            textTheme: theme.textTheme.apply(
              fontFamily: lang == 'ja' ? 'Japanese' : 'Korean',
              fontFamilyFallback: [lang == 'ja' ? 'Korean' : 'Japanese', 'Galmuri11'],
            ),
          ),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
          builder: (ctx, child) => DefaultTextStyle.merge(
            style: TextStyle(
              fontFamily: lang == 'ja' ? 'Japanese' : 'Korean',
              fontFamilyFallback: [lang == 'ja' ? 'Korean' : 'Japanese', 'Galmuri11'],
            ),
            child: RepaintBoundary(key: key, child: child),
          ),
          home: home,
        );

        Future<void> shot(String screen) async {
          await wait();
          await tester.runAsync(() async {
            final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
            final image = await boundary.toImage(pixelRatio: 3);
            final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
            File('${out.path}/${screen}_$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
            image.dispose();
          });
        }

        final platform = GlobalKey<PlatformScreenState>();
        await tester.pumpWidget(app(Scaffold(body: PlatformScreen(key: platform, city: city))));
        await wait();
        platform.currentState!.setStation('tokyo.shibuya', from: true);
        platform.currentState!.setStation('tokyo.asakusa', from: false);
        await wait(12);
        await shot('home');

        await tester.tap(find.text(lang == 'ja' ? '案内スタート' : '안내 시작').first);
        await wait(8);
        await shot('sheet');
        tester.state<NavigatorState>(find.byType(Navigator)).pop();
        await wait();

        final plan = checkTripStart(city, route, jst, chosen: ridden, boarded: true).plan!;
        final c = TripController(
          city: city,
          plan: plan,
          lang: lang,
          location: _NoGps(),
          bridge: const NoopLiveStatusBridge(),
          clock: () => phoneNow,
          trainLocked: true,
        );
        await tester.pumpWidget(app(TripScreen(controller: c)));
        await wait(10);
        await shot('trip');

        if (lang == 'ko') {
          await tester.pumpWidget(app(Scaffold(body: MyRoomScreen(city: city))));
          await wait(10);
          await shot('my');
          await tester.pumpWidget(app(const SettingsScreen()));
          await wait(8);
          await shot('settings');
        }
        await tester.pumpWidget(const SizedBox.shrink());
        await wait(2);
      }
    } finally {
      debugDefaultTargetPlatformOverride = null;
      typeMode = TypeMode.pixel;
    }
  });
}
