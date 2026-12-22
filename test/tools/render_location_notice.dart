// Renders the notice shown before the phone's location question (review).
//   flutter test test/tools/render_location_notice.dart --dart-define=OUT=<folder>
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsugiwa_metro/app.dart';
import 'package:tsugiwa_metro/features/trip/location_notice.dart';

void main() {
  testWidgets('render', (tester) async {
    await tester.runAsync(() async {
      for (final (family, file) in [
        ('DotGothic16', 'DotGothic16-Regular.ttf'),
        ('Galmuri11', 'Galmuri11.ttf'),
      ]) {
        await (FontLoader(family)..addFont(rootBundle.load('assets/fonts/$file'))).load();
      }
    });
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    for (final lang in ['ja', 'ko', 'en']) {
      final key = GlobalKey();
      late BuildContext context;
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            key: ValueKey(lang),
            debugShowCheckedModeBanner: false,
            theme: buildTheme(),
            locale: Locale(lang),
            supportedLocales: const [Locale('ja'), Locale('ko'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: Builder(
              builder: (c) {
                context = c;
                return const Scaffold();
              },
            ),
          ),
        ),
      );
      unawaited(showLocationNotice(context));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        final image = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage();
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        File('${const String.fromEnvironment('OUT')}/$lang.png').writeAsBytesSync(png!.buffer.asUint8List());
      });
    }
  });
}
