// The app screens inside the App Store screenshots, drawn by the real app at
// 1206x2622 (iPhone with Dynamic Island), in one language at a time:
//   flutter test test/tools/render_store_shots.dart --dart-define=SHOT_LANG=ko
// into docs/store/app_screens/<lang>/; then python tools/store_screenshots.py.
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
import 'package:tsugiwa_metro/core/services.dart';
import 'package:tsugiwa_metro/data/city_repository.dart';
import 'package:tsugiwa_metro/data/models/city.dart';
import 'package:tsugiwa_metro/data/my_catalog.dart';
import 'package:tsugiwa_metro/data/my_store.dart';
import 'package:tsugiwa_metro/data/weather/weather_source.dart';
import 'package:tsugiwa_metro/features/my_room/stamp_book_screen.dart';
import 'package:tsugiwa_metro/features/platform/platform_screen.dart';
import 'package:tsugiwa_metro/features/shell/main_shell.dart';
import 'package:tsugiwa_metro/features/trip/location_source.dart';
import 'package:tsugiwa_metro/features/trip/route_finder.dart';
import 'package:tsugiwa_metro/features/trip/trip_controller.dart';
import 'package:tsugiwa_metro/features/trip/trip_estimator.dart';
import 'package:tsugiwa_metro/features/trip/trip_plan.dart';
import 'package:tsugiwa_metro/features/trip/trip_screen.dart';
import 'package:tsugiwa_metro/l10n/app_localizations.dart';
import 'package:tsugiwa_metro/platform/home_widget_bridge.dart';
import 'package:tsugiwa_metro/platform/live_status_bridge.dart';

const lang = String.fromEnvironment('SHOT_LANG', defaultValue: 'ko');

class _Weather implements WeatherSource {
  @override
  Future<WeatherNow> fetch(WeatherArea area) async =>
      const WeatherNow(kind: WeatherKind.sunny, tempC: 14.2, humidity: 48, rainChance: 0);
}

/// GPS that follows the train.
class _Gps implements LocationSource {
  final fixes = StreamController<GpsFix>.broadcast();
  @override
  Future<bool> ensurePermission() async => true;
  @override
  Future<bool> hasPermission() async => true;
  @override
  Future<GpsFix?> currentFix() async => null;
  @override
  Stream<GpsFix> watch({GpsPower power = GpsPower.precise, bool background = false}) => fixes.stream;
  @override
  Stream<double> heading() => const Stream.empty();
}

(double, double) _trainAt(CityData city, TripPlan p, int sec) {
  for (var i = 0; i < p.lastIndex; i++) {
    final a = p.stops[i], b = p.stops[i + 1];
    if (sec < b.arriveSec) {
      final sa = city.station(a.stationId), sb = city.station(b.stationId);
      final run = b.arriveSec - a.departSec;
      final f = run <= 0 ? 0.0 : ((sec - a.departSec) / run).clamp(0.0, 1.0);
      return (sa.lat + (sb.lat - sa.lat) * f, sa.lng + (sb.lng - sa.lng) * f);
    }
  }
  final e = city.station(p.stops.last.stationId);
  return (e.lat, e.lng);
}

void main() {
  testWidgets('store screens', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1206, 2622);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final out = Directory('docs/store/app_screens/$lang')..createSync(recursive: true);
    await tester.runAsync(() async {
      for (final (family, file) in [
        ('DotGothic16', 'DotGothic16-Regular.ttf'),
        ('Galmuri11', 'Galmuri11.ttf'),
        ('Galmuri11', 'Galmuri11-Bold.ttf'),
      ]) {
        await (FontLoader(family)..addFont(rootBundle.load('assets/fonts/$file'))).load();
      }
      // The phone's own font, where a text asks for none of the app's.
      for (final family in ['Roboto', 'CupertinoSystemText', 'CupertinoSystemDisplay', 'FlutterTest']) {
        final font = FontLoader(family);
        for (final file in lang == 'ko' ? ['malgun.ttf', 'malgunbd.ttf'] : ['YuGothM.ttc', 'YuGothB.ttc']) {
          font.addFont(Future.value(ByteData.sublistView(File('C:/Windows/Fonts/$file').readAsBytesSync())));
        }
        await font.load();
      }
      await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    });
    final city = (await tester.runAsync(() => CityRepository().loadCity('tokyo')))!;
    Services.homeWidget = const NoHomeWidget();
    Services.weather = _Weather();
    Services.location = const NoLocationSource();
    final my = Services.my = MyStore()..lines = {for (final l in city.lines) l.id: l.stations};
    await tester.runAsync(() async => my.load(catalog: await MyCatalog.load()));
    await Services.routes.load();
    // A few weeks of rides: all of the Ginza line, part of the Yamanote.
    await tester.runAsync(() async {
      final ginza = city.line('tokyo.ginza').stations, yamanote = city.line('tokyo.yamanote').stations;
      for (final (day, line, ids) in [
        (2, 'tokyo.ginza', ginza.take(7).toList()),
        (6, 'tokyo.ginza', ginza.skip(6).take(7).toList()),
        (9, 'tokyo.ginza', ginza.skip(12).toList()),
        (12, 'tokyo.yamanote', yamanote.take(9).toList()),
      ]) {
        for (final id in ids) {
          await my.rewardTrip([ids.first, id], now: DateTime(2026, 12, day, 12), ridden: [line], confirmed: true);
        }
      }
    });
    await my.setPlate(PlateText(name: lang == 'ko' ? '벚꽃언덕' : '桜坂', kana: 'さくらざか'));
    final key = GlobalKey();
    Widget app(Widget home) => RepaintBoundary(
      key: key,
      child: MaterialApp(
        key: UniqueKey(),
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        locale: const Locale(lang),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
        home: home,
      ),
    );
    Future<void> settle([int n = 12, int ms = 80]) async {
      for (var i = 0; i < n; i++) {
        await tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
        await tester.pump(const Duration(milliseconds: 40));
      }
    }

    Future<void> shot(String name) => tester.runAsync(() async {
      final image = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage(pixelRatio: 3);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('${out.path}/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
      image.dispose();
    });

    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      // 1: riding, the get-off station next. Tue 15 Dec 2026, 13:00 in Japan.
      var now = DateTime.utc(2026, 12, 15, 4);
      japanClock = () => now;
      final at = DateTime(2026, 12, 15, 13);
      final route = RouteFinder(city).find('tokyo.ueno', 'tokyo.hamamatsucho', at: at)!;
      final gps = _Gps();
      final plan = TripPlan.build(city, route, at);
      final c = TripController(
        city: city,
        plan: plan,
        lang: lang,
        location: gps,
        bridge: const NoopLiveStatusBridge(),
        clock: () => now,
      );
      await tester.pumpWidget(app(TripScreen(controller: c)));
      for (var s = 0; s < 1800; s++) {
        now = now.add(const Duration(seconds: 1));
        final (lat, lng) = _trainAt(city, c.plan, c.snapshot.elapsedSec);
        gps.fixes.add(GpsFix(lat: lat, lng: lng, accuracyM: 12, time: now));
        await tester.pump(const Duration(seconds: 1));
        final last = c.plan.stops[c.plan.lastIndex];
        if (c.snapshot.elapsedSec >= last.arriveSec - 50) break;
      }
      await tester.pump(const Duration(seconds: 5));
      await settle();
      await shot('trip');
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 8));

      // 2, 3, 4, 6: the tabs.
      now = DateTime.utc(2026, 12, 15, 3, 0, 5);
      await tester.pumpWidget(app(MainShell(city: city)));
      await settle();
      final t = AppLocalizations.of(tester.element(find.byType(PlatformScreen)));
      // 3 and 4: the map with no route chosen, then closer to the landmarks.
      await tester.tap(find.text(t.tabMap).last);
      await settle(300, 4);
      await tester.tap(find.byIcon(Icons.add).last);
      await settle(200, 4);
      await shot('map');
      await tester.tap(find.byIcon(Icons.add).last);
      await settle(250, 4);
      await tester.dragFrom(const Offset(150, 550), const Offset(0, -160));
      await settle(250, 4);
      await shot('sights');
      await tester.tap(find.text(t.tabPlatform).last);
      await settle();
      final platform = tester.state<PlatformScreenState>(find.byType(PlatformScreen));
      platform.setStation('tokyo.shibuya', from: true);
      platform.setStation('tokyo.asakusa', from: false);
      await settle(20);
      // The train stands at the platform a little later.
      now = now.add(const Duration(seconds: 12));
      await tester.pump(const Duration(seconds: 12));
      await settle(25);
      await shot('home');
      await tester.tap(find.text(t.tabMy).last);
      await settle(20);
      await tester.ensureVisible(find.text(t.shareOpen));
      await settle(4);
      await tester.tap(find.text(t.shareOpen));
      await settle(20);
      await shot('share');
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 8));

      // 5: the stamp book, at the finished line.
      await tester.pumpWidget(app(StampBookScreen(city: city)));
      await settle();
      final line = find.text(city.line('tokyo.ginza').name.of(lang));
      final list = find.byType(Scrollable).first;
      for (var i = 0; i < 80 && line.evaluate().isEmpty; i++) {
        await tester.drag(list, const Offset(0, -300));
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.ensureVisible(line.first);
      await settle();
      await shot('stamps');
    } finally {
      debugDefaultTargetPlatformOverride = null;
      japanClock = DateTime.now;
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 8));
    }
  }, timeout: const Timeout(Duration(minutes: 8)));
}
