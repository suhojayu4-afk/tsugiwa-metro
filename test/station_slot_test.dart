import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tsugiwa_metro/data/my_catalog.dart';
import 'package:tsugiwa_metro/data/my_store.dart';
import 'package:tsugiwa_metro/data/station_slot.dart';

/// 駅スロット: riding coins in, small goods money cannot buy out.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final catalog = MyCatalog.fromJson(
    jsonDecode(File('assets/my/catalog.json').readAsStringSync()) as Map<String, dynamic>,
  );
  final jst = DateTime(2026, 10, 1, 12);

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('the chances add up to 100 and coins cannot be bought', () {
    expect(StationSlot.odds.values.fold<double>(0, (a, b) => a + b), closeTo(100.0, 1e-9));
    expect(
      StationSlot.pointOdds.values.fold<double>(0, (a, b) => a + b),
      closeTo(StationSlot.odds[SlotPrize.points]!, 1e-9),
    );
    expect(catalog.packs, isEmpty);
    expect(StationSlot.formatPercent(0.2), '0.2%');
    expect(StationSlot.formatPercent(2.0), '2%');
    expect(StationSlot.formatPercent(85.0), '85%');
  });

  test('graded items: saved coins or money only, never a slot prize', () async {
    final s = MyStore();
    await s.load(catalog: catalog);
    await s.addCoins(20000);
    expect(StationSlot.cost, 100);
    expect(StationSlot.pity, 10);
    expect(await s.buyWithCoins('scene.tokyo'), BuyResult.ok);
    expect(s.coins, 20000 - catalog.item('scene.tokyo').price);
    expect(await s.buyWithCoins('roof.lanterns'), BuyResult.ok);
    for (final i in catalog.items.where((i) => i.tier != null && i.unlock == null)) {
      expect(i.priceYen, isNotNull, reason: '${i.id} must be sold for money');
    }
    final pool = StationSlot.prizePool(catalog, (_) => false, jst);
    expect(pool, isNotEmpty);
    for (final i in pool) {
      expect(i.priceYen, isNull, reason: '${i.id} is sold for money');
      expect(i.tier, isNull, reason: '${i.id} is a graded item');
      expect(i.unlock, isNull);
    }
  });

  test('over many spins the chances are about right; nothing for money comes out', () {
    final r = math.Random(1);
    final seen = <SlotPrize, int>{};
    const n = 50000;
    for (var k = 0; k < n; k++) {
      final res = StationSlot.draw(catalog: catalog, owns: (_) => false, jst: jst, sinceItem: 0, random: r);
      seen[res.prize] = (seen[res.prize] ?? 0) + 1;
      expect(res.prize.graded, isFalse);
      if (res.item != null) expect(res.item!.priceYen, isNull);
    }
    for (final e in StationSlot.odds.entries) {
      expect((seen[e.key] ?? 0) / n * 100, closeTo(e.value, 0.5), reason: e.key.name);
    }
  });

  test('coins back: each amount about as often as listed, about 23 a spin', () {
    final r = math.Random(4);
    final seen = <int, int>{};
    var back = 0;
    const n = 50000;
    for (var k = 0; k < n; k++) {
      final res = StationSlot.draw(catalog: catalog, owns: (_) => false, jst: jst, sinceItem: 0, random: r);
      back += res.points;
      if (res.prize == SlotPrize.points) seen[res.points] = (seen[res.points] ?? 0) + 1;
    }
    for (final e in StationSlot.pointOdds.entries) {
      expect((seen[e.key] ?? 0) / n * 100, closeTo(e.value, 0.9), reason: '${e.key} coins');
    }
    expect(back / n, closeTo(22.6, 2.0));
  });

  test('never something owned; everything owned gives coins back', () {
    final r = math.Random(2);
    final owned = {for (final i in StationSlot.prizePool(catalog, (_) => false, jst)) i.id};
    for (var k = 0; k < 500; k++) {
      final res = StationSlot.draw(catalog: catalog, owns: owned.contains, jst: jst, sinceItem: 9, random: r);
      expect(res.item, isNull);
      expect(res.prize, SlotPrize.points);
      expect(res.points, greaterThan(0));
    }
  });

  test('pity: the 10th spin without an item is an item', () async {
    final s = MyStore();
    await s.load(catalog: catalog);
    await s.addCoins(StationSlot.cost * 160);
    final r = math.Random(3);
    var since = 0;
    for (var k = 0; k < 160; k++) {
      final before = s.coins;
      final res = (await s.spinSlot(random: r, now: jst))!;
      expect(s.coins, before - StationSlot.cost + res.points);
      if (res.item != null) expect(s.owns(res.item!.id), isTrue);
      since = res.item != null ? 0 : since + 1;
      expect(since, lessThan(StationSlot.pity));
      expect(s.slotSinceItem, since);
    }
  });

  test('not enough coins: no spin', () async {
    final s = MyStore();
    await s.load(catalog: catalog);
    expect(await s.spinSlot(now: jst), isNull);
    expect(s.coins, 0);
  });
}
