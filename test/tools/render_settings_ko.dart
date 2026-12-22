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
import 'package:tsugiwa_metro/data/my_catalog.dart';
import 'package:tsugiwa_metro/data/my_store.dart';
import 'package:tsugiwa_metro/data/weather/weather_source.dart';
import 'package:tsugiwa_metro/features/my_room/station_slot_sheet.dart';
import 'package:tsugiwa_metro/features/platform/platform_screen.dart';
import 'package:tsugiwa_metro/features/settings/settings_screen.dart';
import 'package:tsugiwa_metro/l10n/app_localizations.dart';
import 'package:tsugiwa_metro/platform/home_widget_bridge.dart';

class _Weather implements WeatherSource {
  @override
  Future<WeatherNow> fetch(WeatherArea area) async =>
      const WeatherNow(kind: WeatherKind.sunny, tempC: 6.1, humidity: 56, rainChance: 0);
}

void main() {
  testWidgets('Korean settings and service hours, iPhone layout', (tester) async {
    SharedPreferences.setMockInitialValues({'my.coins': 600});
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final out = Directory('docs/captures/settings_ko')..createSync(recursive: true);
    await tester.runAsync(() async {
      for (final name in ['DotGothic16', 'Galmuri11']) {
        final f = FontLoader(name)
          ..addFont(
            rootBundle.load(
              name == 'Galmuri11' ? 'assets/fonts/Galmuri11.ttf' : 'assets/fonts/DotGothic16-Regular.ttf',
            ),
          );
        if (name == 'Galmuri11') f.addFont(rootBundle.load('assets/fonts/Galmuri11-Bold.ttf'));
        await f.load();
      }
      var dir = File(Platform.resolvedExecutable).parent;
      while (dir.parent.path != dir.path && !dir.path.endsWith('artifacts')) {
        dir = dir.parent;
      }
      for (final (family, path) in [
        ('MaterialIcons', '${dir.path}/material_fonts/materialicons-regular.otf'),
        ('Korean', 'C:/Windows/Fonts/malgun.ttf'),
      ]) {
        final file = File(path);
        if (file.existsSync())
          await (FontLoader(family)..addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())))).load();
      }
    });
    final city = (await tester.runAsync(() => CityRepository().loadCity('tokyo')))!;
    Services.homeWidget = const NoHomeWidget();
    Services.weather = _Weather();
    Services.my = MyStore();
    final catalog = (await tester.runAsync(MyCatalog.load))!;
    await tester.runAsync(() => Services.my.load(catalog: catalog));
    await Services.routes.load();
    final key = GlobalKey();
    final platform = GlobalKey<PlatformScreenState>();
    final theme = buildTheme();
    Widget app(Widget home) => MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: const Locale('ko'),
      theme: theme.copyWith(
        platform: TargetPlatform.iOS,
        textTheme: theme.textTheme.apply(fontFamily: 'Korean', fontFamilyFallback: ['Galmuri11']),
      ),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
      builder: (ctx, child) => RepaintBoundary(key: key, child: child),
      home: home,
    );
    Future<void> wait([int frames = 6]) async {
      for (var i = 0; i < frames; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 70)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> shot(String name) async {
      await wait();
      await tester.runAsync(() async {
        final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        for (final scale in [1, 3]) {
          final image = await boundary.toImage(pixelRatio: scale.toDouble());
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          File('${scale == 3 ? out.path : Directory.systemTemp.path}/$name.png')
              .writeAsBytesSync(bytes!.buffer.asUint8List());
          image.dispose();
        }
      });
    }

    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      japanClock = () => DateTime.utc(2026, 12, 15, 3);
      await tester.pumpWidget(app(const SettingsScreen()));
      await shot('01_settings');
      final scroll = tester.state<ScrollableState>(find.byType(Scrollable).first).position;
      final section = tester.getTopLeft(find.byKey(const ValueKey('settings.permissions'))).dy;
      scroll.jumpTo((section - 98).clamp(0.0, scroll.maxScrollExtent));
      await shot('02_settings');
      scroll.jumpTo(scroll.maxScrollExtent);
      await tester.pump();
      for (final name in ['fare', 'stats', 'diagnostics']) {
        final row = find.byKey(ValueKey('settings.$name'));
        await tester.ensureVisible(row);
        await tester.pumpAndSettle();
        await tester.tap(row);
        await wait();
        await shot('detail_$name');
        tester.state<NavigatorState>(find.byType(Navigator)).pop();
        await wait();
      }
      await tester.pumpWidget(
        app(
          Scaffold(
            body: PlatformScreen(key: platform, city: city),
          ),
        ),
      );
      await wait();
      platform.currentState!.setStation('tokyo.shibuya', from: true);
      platform.currentState!.setStation('tokyo.asakusa', from: false);
      await wait(12);
      await shot('03_running');
      japanClock = () => DateTime.utc(2026, 12, 15, 17);
      platform.currentState!.setStation('tokyo.asakusa', from: false);
      await wait(10);
      await shot('04_closed');
      openStationSlot(platform.currentContext!);
      await wait(12);
      await shot('05_slot');
      await tester.tapAt(const Offset(190, 210));
      await shot('06_spin');
    } finally {
      debugDefaultTargetPlatformOverride = null;
      japanClock = DateTime.now;
      await tester.pumpWidget(const SizedBox());
    }
  });
}

