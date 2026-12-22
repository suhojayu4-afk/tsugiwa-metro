// Renders 体験乗車: the settings row, the ride and its arrival (review).
//   flutter test test/tools/render_demo_ride.dart --dart-define=OUT=<folder>
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tsugiwa_metro/app.dart';
import 'package:tsugiwa_metro/data/city_repository.dart';
import 'package:tsugiwa_metro/features/settings/settings_screen.dart';
import 'package:tsugiwa_metro/features/trip/demo_ride.dart';
import 'package:tsugiwa_metro/features/trip/trip_screen.dart';
import 'package:tsugiwa_metro/l10n/app_localizations.dart';
import 'package:tsugiwa_metro/platform/live_status_bridge.dart';

void main() {
  testWidgets('render', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final tokyo = (await tester.runAsync(() async {
      for (final (family, file) in [
        ('DotGothic16', 'DotGothic16-Regular.ttf'),
        ('Galmuri11', 'Galmuri11.ttf'),
        ('Galmuri11', 'Galmuri11-Bold.ttf'),
      ]) {
        await (FontLoader(family)..addFont(rootBundle.load('assets/fonts/$file'))).load();
      }
      await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
      return CityRepository().loadCity('tokyo');
    }))!;
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    Widget app(String lang, Widget home) => RepaintBoundary(
      key: key,
      child: MaterialApp(
        key: UniqueKey(),
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        locale: Locale(lang),
        supportedLocales: const [Locale('ja'), Locale('ko'), Locale('en')],
        localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
        home: home,
      ),
    );
    Future<void> shot(String name) async {
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 600));
      });
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(() async {
        final image = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage();
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        File('${const String.fromEnvironment('OUT')}/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
      });
    }

    await tester.pumpWidget(app('ko', const SettingsScreen()));
    await tester.pump(const Duration(seconds: 1));
    await shot('1_settings');
    var now = DateTime.utc(2026, 12, 22, 18);
    final c = demoRide(tokyo, 'ko', bridge: const NoopLiveStatusBridge(), clock: () => now);
    await tester.pumpWidget(app('ko', TripScreen(controller: c)));
    for (var s = 0; s < 80 && !c.snapshot.arrived; s++) {
      now = now.add(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      if (s == 25) await shot('2_ride');
    }
    await tester.pump(const Duration(seconds: 1));
    await shot('3_arrived');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });
}
