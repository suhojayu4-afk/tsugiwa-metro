import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tsugiwa_metro/data/my_catalog.dart';
import 'package:tsugiwa_metro/data/my_store.dart';
import 'package:tsugiwa_metro/data/stamp_extras.dart';

/// 季節スタンプ and 常連: what keeps coming after the stamp book is full.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final catalog = MyCatalog.fromJson(
    jsonDecode(File('assets/my/catalog.json').readAsStringSync()) as Map<String, dynamic>,
  );

  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<MyStore> fresh() async {
    final s = MyStore();
    await s.load(catalog: catalog);
    return s;
  }

  test('seasons follow the Japanese calendar', () {
    expect(StampSeason.of(DateTime(2026, 3, 1)), StampSeason.spring);
    expect(StampSeason.of(DateTime(2026, 8, 31)), StampSeason.summer);
    expect(StampSeason.of(DateTime(2026, 11, 30)), StampSeason.autumn);
    expect(StampSeason.of(DateTime(2026, 12, 1)), StampSeason.winter);
    expect(StampSeason.of(DateTime(2027, 2, 28)), StampSeason.winter);
  });

  test('a station already stamped is stamped again once in each new season', () async {
    final s = await fresh();
    const ride = ['tokyo.a', 'tokyo.b', 'tokyo.c'];
    final first = await s.rewardTrip(ride, now: DateTime(2026, 4, 1, 8), confirmed: true);
    expect(first.stamped.length, 3);
    expect(first.seasonStamped, isEmpty, reason: 'new stations are paid as new stations');
    expect(s.seasonsAt('tokyo.b'), {StampSeason.spring});

    final again = await s.rewardTrip(ride, now: DateTime(2026, 5, 1, 8), confirmed: true);
    expect(again.seasonStamped, isEmpty, reason: 'same season');

    final summer = await s.rewardTrip(ride, now: DateTime(2026, 7, 1, 8), confirmed: true);
    expect(summer.season, StampSeason.summer);
    expect(summer.seasonStamped.length, 3);
    expect(summer.seasonCoins, MyStore.seasonCoins, reason: 'only the station got off at pays');
    expect(s.seasonsAt('tokyo.c'), {StampSeason.spring, StampSeason.summer});
  });

  test('practice rides (GPS not confirmed) stamp no season', () async {
    final s = await fresh();
    final r = await s.rewardTrip(['tokyo.a', 'tokyo.b'], now: DateTime(2026, 7, 1, 8), confirmed: false);
    expect(r.seasonStamped, isEmpty);
    expect(s.seasonsAt('tokyo.a'), isEmpty);
  });

  test('常連: got on / off days counted once a day; levels at 10 and 30 pay', () async {
    final s = await fresh();
    final start = DateTime(2026, 4, 1, 8);
    var coins = 0;
    for (var d = 0; d < 30; d++) {
      final day = start.add(Duration(days: d));
      // Morning and evening: the same two stations, counted once that day.
      final am = await s.rewardTrip(['tokyo.home', 'tokyo.mid', 'tokyo.work'], now: day, confirmed: true);
      final pm = await s.rewardTrip(
        ['tokyo.work', 'tokyo.mid', 'tokyo.home'],
        now: day.add(const Duration(hours: 10)),
        confirmed: true,
      );
      expect(pm.regularUps, isEmpty);
      coins += am.regularCoins;
      if (d == 9) {
        expect({for (final u in am.regularUps) u.station: u.level}, {'tokyo.home': 1, 'tokyo.work': 1});
      }
    }
    expect(s.regularDays('tokyo.home'), 30);
    expect(s.regularDays('tokyo.mid'), 0, reason: 'only passed through');
    expect(s.regularLevel('tokyo.work'), 2);
    expect(coins, 2 * (Regulars.coins[0] + Regulars.coins[1]));
  });

  test('kept after a restart, and older saves get their seasons and days back', () async {
    final s = await fresh();
    await s.rewardTrip(['tokyo.a', 'tokyo.b'], now: DateTime(2026, 10, 3, 8), confirmed: true);
    final again = await fresh();
    expect(again.seasonsAt('tokyo.a'), {StampSeason.autumn});
    expect(again.regularDays('tokyo.b'), 1);

    // An older save: stamps and trips, no season / 常連 data.
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('my.seasons');
    await prefs.remove('my.regular');
    final old = await fresh();
    expect(old.seasonsAt('tokyo.a'), {StampSeason.autumn});
    expect(old.regularDays('tokyo.a'), 1);
  });

  test('levels', () {
    expect(Regulars.level(9), 0);
    expect(Regulars.level(10), 1);
    expect(Regulars.level(299), 3);
    expect(Regulars.level(300), 4);
    expect(Regulars.toNext(12), 18);
    expect(Regulars.toNext(400), isNull);
  });
}
