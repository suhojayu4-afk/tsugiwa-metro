import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tsugiwa_metro/features/trip/location_notice.dart';
import 'package:tsugiwa_metro/features/trip/location_source.dart';

class _FakePhone extends GeolocatorPlatform {
  _FakePhone(this.permission, this.log);
  LocationPermission permission;
  final List<String> log;

  @override
  Future<bool> isLocationServiceEnabled() async => true;
  @override
  Future<LocationPermission> checkPermission() async => permission;
  @override
  Future<LocationPermission> requestPermission() async {
    log.add('ask');
    return permission = LocationPermission.whileInUse;
  }
}

void main() {
  const source = GeolocatorLocationSource();
  tearDown(() => GeolocatorLocationSource.explain = null);

  test('the notice comes before the phone asks, once for two callers', () async {
    final log = <String>[];
    GeolocatorPlatform.instance = _FakePhone(LocationPermission.denied, log);
    GeolocatorLocationSource.explain = () async => log.add('explain');
    expect(await Future.wait([source.ensurePermission(), source.ensurePermission()]), [true, true]);
    expect(log, ['explain', 'ask']);
    // Allowed now: nothing more is shown.
    expect(await source.ensurePermission(), isTrue);
    expect(log, ['explain', 'ask']);
  });

  test('refused for good: no notice, as the phone would not ask', () async {
    final log = <String>[];
    GeolocatorPlatform.instance = _FakePhone(LocationPermission.deniedForever, log);
    GeolocatorLocationSource.explain = () async => log.add('explain');
    expect(await source.ensurePermission(), isFalse);
    expect(log, isEmpty);
  });

  for (final lang in ['ja', 'ko', 'en']) {
    testWidgets('one way on, on a small phone ($lang)', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      late BuildContext context;
      await tester.pumpWidget(
        MaterialApp(
          locale: Locale(lang),
          supportedLocales: const [Locale('ja'), Locale('ko'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Builder(
            builder: (c) {
              context = c;
              return const SizedBox();
            },
          ),
        ),
      );
      var done = false;
      unawaited(showLocationNotice(context).then((_) => done = true));
      await tester.pumpAndSettle();
      expect(find.text(locationNoticeBody.of(lang)), findsOneWidget);
      await tester.tapAt(const Offset(2, 2));
      await tester.pumpAndSettle();
      expect(done, isFalse);
      await tester.tap(find.byKey(const ValueKey('locationNotice.next')));
      await tester.pumpAndSettle();
      expect(done, isTrue);
    });
  }
}
