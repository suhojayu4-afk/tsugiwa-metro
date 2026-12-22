// App Store review screenshots for the 25 in-app purchases: the real MY buy
// sheet of each item, 1290×2796 (iPhone 6.9"), Japanese UI.
//   flutter test test/tools/render_iap_review.dart
// → docs/captures/iap_review/<productId>.png
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tsugiwa_metro/app.dart';
import 'package:tsugiwa_metro/core/services.dart';
import 'package:tsugiwa_metro/data/city_repository.dart';
import 'package:tsugiwa_metro/data/my_catalog.dart';
import 'package:tsugiwa_metro/data/my_store.dart';
import 'package:tsugiwa_metro/features/my_room/my_room_screen.dart';
import 'package:tsugiwa_metro/features/onboarding/onboarding_screen.dart';
import 'package:tsugiwa_metro/l10n/app_localizations.dart';
import 'package:tsugiwa_metro/platform/purchases.dart';

/// Store prices as the phone would show them (Japan storefront).
class _ShownPrices extends NotReadyPurchases {
  const _ShownPrices(this.prices);
  final Map<String, int> prices;
  @override
  bool get available => true;
  @override
  String? priceOf(String productId) => prices[productId] == null ? null : '¥${prices[productId]}';
  @override
  bool canBuy(String productId) => prices.containsKey(productId);
}

void main() {
  testWidgets('render', (tester) async {
    SharedPreferences.setMockInitialValues({OnboardingFlag.key: true});
    await tester.runAsync(() async {
      for (final family in ['Roboto', 'DotGothic16', 'Galmuri11']) {
        final font = FontLoader(family)
          ..addFont(
            rootBundle.load(
              family == 'Galmuri11' ? 'assets/fonts/Galmuri11.ttf' : 'assets/fonts/DotGothic16-Regular.ttf',
            ),
          );
        await font.load();
      }
      var dir = File(Platform.resolvedExecutable).parent;
      while (dir.parent.path != dir.path && !dir.path.endsWith('artifacts')) {
        dir = dir.parent;
      }
      final otf = File('${dir.path}/material_fonts/materialicons-regular.otf');
      if (otf.existsSync()) {
        final icons = FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(otf.readAsBytesSync())));
        await icons.load();
      }
    });
    final out = Directory('docs/captures/iap_review')..createSync(recursive: true);
    final only = Platform.environment['ONLY']?.split(',').toSet();

    final catalog = (await tester.runAsync(MyCatalog.load))!;
    final paid = [
      for (final i in catalog.items)
        if (i.priceYen != null && (only == null || only.contains(i.id))) i,
    ];
    Services.purchases = _ShownPrices({for (final i in paid) i.id: i.priceYen!});
    Services.my = MyStore();
    await tester.runAsync(() => Services.my.load(catalog: catalog));

    Future<void> settle([int n = 8]) async {
      for (var i = 0; i < n; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    tester.view.physicalSize = const Size(1290, 2796);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final cities = <String, dynamic>{};
    for (final item in paid) {
      final cityId = item.station?.split('.').first ?? 'tokyo';
      final city = cities[cityId] ??= (await tester.runAsync(() => CityRepository().loadCity(cityId)))!;
      final boundary = GlobalKey();
      final my = GlobalKey<MyRoomScreenState>();
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey(item.id),
          debugShowCheckedModeBanner: false,
          theme: buildTheme().copyWith(
            textTheme: buildTheme().textTheme.apply(fontFamily: 'DotGothic16', fontFamilyFallback: ['Galmuri11']),
          ),
          locale: const Locale('ja'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
          builder: (context, child) => RepaintBoundary(key: boundary, child: child),
          home: MyRoomScreen(key: my, city: city),
        ),
      );
      await settle(4);
      my.currentState!.openItem(item.id);
      await settle(14);
      await tester.runAsync(() async {
        final b = boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await b.toImage(pixelRatio: 3);
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        File('${out.path}/${item.id}.png').writeAsBytesSync(png!.buffer.asUint8List());
      });
      debugPrint('shot ${item.id} ${img(item)}');
    }
    expect(paid, isNotEmpty);
  });
}

String img(MyItem i) => '¥${i.priceYen}';
