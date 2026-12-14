import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tsugiwa_metro/core/pixel/pixel_scene.dart';
import 'package:tsugiwa_metro/data/my_catalog.dart';
import 'package:tsugiwa_metro/data/my_store.dart';

void main() {
  final catalog = MyCatalog.fromJson(
    jsonDecode(File('assets/my/catalog.json').readAsStringSync()) as Map<String, dynamic>,
  );

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('catalog: every picture exists and every slot has a free start item', () {
    for (final item in catalog.items) {
      for (final path in [...item.images.values, ?item.overlay]) {
        expect(File(path).existsSync(), isTrue, reason: '${item.id}: $path');
      }
    }
    for (final slot in MySlot.values) {
      expect(catalog.inSlot(slot).where((i) => i.free), isNotEmpty, reason: slot.name);
    }
    // Shibuya is the free station; the other four cost coins or money.
    expect(catalog.item('scene.shibuya').free, isTrue);
    for (final s in ['tokyo', 'shinjuku', 'asakusa', 'ginza']) {
      final item = catalog.item('scene.$s');
      expect(item.price, greaterThan(0));
      expect(item.priceYen, isNotNull);
      expect(item.images.keys, containsAll(DayPart.values));
    }
  });

  test('coins from trips: per trip, first visits, first trip of the day', () async {
    final store = MyStore();
    await store.load(catalog: catalog);
    final day = DateTime(2026, 11, 18, 9);
    final r1 = await store.rewardTrip(['a', 'b', 'c'], now: day, confirmed: true);
    // A newcomer's first trips also bring the starter bonus.
    expect(r1.starter, 50);
    // a, b passed (3 each), c got off at (20).
    expect(r1.total, 10 + 2 * 3 + 20 + 5 + 50);
    final r2 = await store.rewardTrip(['b', 'c', 'd'], now: day, confirmed: true);
    expect(r2.total, 10 + 20 + 50); // only d is new (got off), not the first trip today
    expect(store.coins, r1.total + r2.total);
  });

  test('the starter bonus: the first three paid trips only, and it is remembered', () async {
    final store = MyStore();
    await store.load(catalog: catalog);
    final day = DateTime(2026, 11, 18, 9);
    expect(store.starterLeft, 3);
    for (var i = 0; i < 3; i++) {
      expect((await store.rewardTrip(['s$i'], now: day, confirmed: true)).starter, 50, reason: 'trip $i');
    }
    expect(store.starterLeft, 0);
    expect((await store.rewardTrip(['s9'], now: day, confirmed: true)).starter, 0);
    final again = MyStore();
    await again.load(catalog: catalog);
    expect(again.starterLeft, 0);
  });

  test('coins from riding have a daily limit, smaller when the location did not confirm the ride', () async {
    final rules = catalog.rules;
    final day = DateTime(2026, 11, 24, 9);
    // Confirmed rides: ten a day pay, the eleventh does not; the next day pays again.
    final a = MyStore(unlimited: false);
    await a.load(catalog: catalog);
    for (var i = 0; i < MyStore.coinTripsPerDay; i++) {
      final r = await a.rewardTrip(['s$i', 't$i'], now: day, confirmed: true);
      expect(r.trip, rules.perTrip, reason: 'trip $i');
      expect(r.limited, isFalse);
    }
    final over = await a.rewardTrip(['x', 'y'], now: day, confirmed: true);
    expect(over.total, 0);
    expect(over.limited, isTrue);
    // ... but its stations are stamped all the same.
    expect(a.stamped('x'), isTrue);
    expect(
      (await a.rewardTrip(['x', 'z'], now: day.add(const Duration(days: 1)), confirmed: true)).trip,
      rules.perTrip,
    );

    // Unconfirmed rides (e.g. trying the app at home without GPS movement):
    // no stamps, no new-station coins, no line/course completions; only up to
    // three small base-ride payouts a day.
    SharedPreferences.setMockInitialValues({});
    final b = MyStore(unlimited: false)
      ..lines = {
        'tokyo.ginza': ['n0', 'n1'],
      }
      ..courses = {
        'tokyo.demo': ['n0', 'n1'],
      };
    await b.load(catalog: catalog);
    final first = await b.rewardTrip([for (var i = 0; i < 14; i++) 'n$i'], now: day, confirmed: false);
    expect(first.confirmed, isFalse);
    expect(first.newStations, 0);
    expect(first.stamped, isEmpty);
    expect(first.completedLines, isEmpty);
    expect(first.completedCourses, isEmpty);
    expect(first.trip, rules.perTrip);
    expect(b.stamped('n0'), isFalse);
    expect(b.trips, isEmpty);
    expect((await b.rewardTrip(['p', 'q'], now: day, confirmed: false)).newStations, 0);
    expect((await b.rewardTrip(['r', 's'], now: day, confirmed: false)).trip, rules.perTrip);
    expect((await b.rewardTrip(['t', 'u'], now: day, confirmed: false)).total, 0);
    // A confirmed ride the same day still pays in full and stamps its stations.
    final real = await b.rewardTrip(['v', 'w'], now: day, confirmed: true);
    expect(real.confirmed, isTrue);
    expect(real.trip, rules.perTrip);
    // Passed-through 'v' pays a little, 'w' (got off) pays the full new-station coins.
    expect(real.newStations, rules.passVisit + rules.firstVisit);
    expect(real.stamped, ['v', 'w']);
    // The count survives a restart.
    final again = MyStore(unlimited: false);
    await again.load(catalog: catalog);
    expect((await again.rewardTrip(['y1', 'y2'], now: day, confirmed: false)).total, 0);
  });

  test('mini stamp rally courses: +200 coins once per course via trip or stay, survives restart', () async {
    final store = MyStore(unlimited: false)
      ..courses = {
        'tokyo.asakusa': ['tokyo.ueno', 'tokyo.asakusa', 'tokyo.tokyo_skytree'],
        'tokyo.akiba': ['tokyo.akihabara', 'tokyo.suidobashi'],
      };
    await store.load(catalog: catalog);
    final day = DateTime(2026, 11, 25, 10);

    // Partial progress gives no course bonus yet.
    final r1 = await store.rewardTrip(['tokyo.ueno', 'tokyo.asakusa'], now: day, confirmed: true);
    expect(r1.completedCourses, isEmpty);
    expect(r1.courseBonus, 0);
    expect(store.courseProgress('tokyo.asakusa'), (done: 2, total: 3));

    // Finishing the last station via a confirmed ride awards +200 coins.
    final r2 = await store.rewardTrip(['tokyo.asakusa', 'tokyo.tokyo_skytree'], now: day, confirmed: true);
    expect(r2.completedCourses, ['tokyo.asakusa']);
    expect(r2.courseBonus, MyStore.courseCoins);
    expect(store.courseComplete('tokyo.asakusa'), isTrue);
    expect(store.courseClaimed('tokyo.asakusa'), isTrue);
    expect(store.completedCourseCount, 1);

    // Riding it again never double-claims.
    final r3 = await store.rewardTrip(
      ['tokyo.ueno', 'tokyo.asakusa', 'tokyo.tokyo_skytree'],
      now: day,
      confirmed: true,
    );
    expect(r3.completedCourses, isEmpty);
    expect(r3.courseBonus, 0);

    // Finishing the second course via a 5-min gold stay stamp also awards +200 coins.
    await store.rewardTrip(['tokyo.akihabara'], now: day, confirmed: true);
    final stayCoins = await store.stampStay('tokyo.suidobashi', now: day);
    expect(stayCoins, MyStore.stayCoins + catalog.rules.firstVisit + MyStore.courseCoins);
    expect(store.lastStayCompletedCourses, ['tokyo.akiba']);
    expect(store.completedCourseCount, 2);

    // Claimed courses survive a restart.
    final again = MyStore(unlimited: false)
      ..courses = {
        'tokyo.asakusa': ['tokyo.ueno', 'tokyo.asakusa', 'tokyo.tokyo_skytree'],
        'tokyo.akiba': ['tokyo.akihabara', 'tokyo.suidobashi'],
      };
    await again.load(catalog: catalog);
    expect(again.completedCourseCount, 2);
    expect(await again.claimPendingCourses(), isEmpty);
  });

  test('endless coins are a build switch that is off unless a test build asks for it', () {
    expect(unlimitedCoins, isFalse);
    expect(MyStore().unlimited, isFalse);
  });

  test('test builds: unlimited coins, buying costs nothing', () async {
    final store = MyStore(unlimited: true);
    await store.load(catalog: catalog);
    final item = catalog.items.firstWhere((i) => i.price > 0 && i.unlock == null && i.tier == null);
    expect(await store.buyWithCoins(item.id), BuyResult.ok);
    expect(store.owns(item.id), isTrue);
    expect(store.coins, unlimitedCoinsShown);
  });

  test('buying, equipping and the look survive a restart', () async {
    final a = MyStore();
    await a.load(catalog: catalog);
    // Graded scenes cost thousands of coins (or money, or luck in the slot).
    expect(await a.buyWithCoins('scene.tokyo'), BuyResult.notEnoughCoins);
    await a.grant('scene.tokyo');
    await a.equip('scene.tokyo');
    await a.addCoins(200);
    expect(await a.buyWithCoins('roof.lanterns'), BuyResult.ok);
    await a.equip('roof.lanterns');
    expect(a.coins, 200 - 150);

    final b = MyStore();
    await b.load(catalog: catalog);
    expect(b.equipped(MySlot.scene), 'scene.tokyo');
    expect(b.look.overlays, ['assets/art/decor/lanterns.webp']);
    expect(b.look.images[DayPart.night], 'assets/art/scenes/tokyo_night.webp');
    expect(b.coins, a.coins);
  });

  test('stamp book: first visit day is kept, finishing a line gives its reward', () async {
    final store = MyStore()
      ..lines = {
        'tokyo.ginza': ['a', 'b', 'c'],
        'other': ['c', 'd'],
      };
    await store.load(catalog: catalog);
    expect(store.owns('train.lemon'), isFalse);
    expect(await store.buyWithCoins('train.lemon'), BuyResult.notEnoughCoins); // not for sale

    final r1 = await store.rewardTrip(['a', 'b'], now: DateTime(2026, 11, 18, 9), confirmed: true);
    expect(r1.stamped, ['a', 'b']);
    expect(r1.completedLines, isEmpty);
    expect(store.lineProgress('tokyo.ginza'), (done: 2, total: 3));

    final r2 = await store.rewardTrip(['b', 'c'], now: DateTime(2026, 11, 19, 9), confirmed: true);
    expect(r2.stamped, ['c']);
    expect(r2.completedLines, ['tokyo.ginza']);
    expect(r2.unlocked, ['train.lemon']);
    expect(store.owns('train.lemon'), isTrue);
    expect(store.stamps['a'], '2026-11-18');
    expect(store.stamps['c'], '2026-11-19');

    // Already complete: not given again.
    final r3 = await store.rewardTrip(['a'], now: DateTime(2026, 11, 20, 9), confirmed: true);
    expect(r3.completedLines, isEmpty);
  });

  test('station sign is trimmed to its limits and survives a restart', () async {
    final a = MyStore();
    await a.load(catalog: catalog);
    await a.setPlate(const PlateText(name: ' さくらさくら駅前 ', kana: 'さくらさくらざかまえ'));
    final b = MyStore();
    await b.load(catalog: catalog);
    expect(b.plate.name, 'さくらさくら');
    expect(b.plate.kana, 'さくらさくらざか');
    expect(b.plateStyle.colors, PlateStyle.basic.colors);
    await b.addCoins(400);
    await b.buyWithCoins('plate.full');
    await b.equip('plate.full');
    expect(b.plateStyle.colors.length, 4);
  });

  test('scene of the departure station: shown only when owned', () async {
    final store = MyStore();
    await store.load(catalog: catalog);
    expect(store.sceneForStation('tokyo.shinjuku')?.id, 'scene.shinjuku');
    expect(store.sceneForStation('tokyo.kanda'), isNull);
    // Not owned yet: the equipped scene stays.
    expect(store.lookFor('tokyo.shinjuku').key, store.look.key);
    // Shibuya is free, so leaving from Shibuya shows Shibuya.
    expect(store.lookFor('tokyo.shibuya').images, catalog.item('scene.shibuya').images);
    await store.grant('scene.shinjuku');
    expect(store.lookFor('tokyo.shinjuku').images, catalog.item('scene.shinjuku').images);
  });

  test('setting the clock back does not open a new day of coins', () async {
    final store = MyStore();
    await store.load(catalog: catalog);
    final today = DateTime(2026, 11, 18, 9);
    for (var i = 0; i < MyStore.coinTripsPerDay; i++) {
      await store.rewardTrip(['s$i'], now: today, confirmed: true);
    }
    expect((await store.rewardTrip(['x'], now: today, confirmed: true)).limited, isTrue);
    final coins = store.coins;
    // Yesterday again (the phone's date moved back): nothing, stamped or not.
    final yesterday = today.subtract(const Duration(days: 1));
    final back = await store.rewardTrip(['y', 'z'], now: yesterday, confirmed: true);
    expect(back.total, 0);
    expect(back.limited, isTrue);
    expect((await store.rewardTrip(['p'], now: yesterday, confirmed: false)).total, 0);
    expect(store.coins, coins);
    // Remembered after a restart, and a real next day pays again.
    final again = MyStore();
    await again.load(catalog: catalog);
    expect((await again.rewardTrip(['q'], now: yesterday, confirmed: true)).total, 0);
    expect(
      (await again.rewardTrip(['r'], now: today.add(const Duration(days: 1)), confirmed: true)).trip,
      greaterThan(0),
    );
  });
}
