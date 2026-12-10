import 'dart:math' as math;

import 'my_catalog.dart';

/// 駅スロット: pay coins, win something at random.
///
/// Items are bought outright, with money or with saved coins; the slot is the
/// random way: coins (earned by riding, never sold) go in, goods come out.
/// Rules, all shown in the app:
///  - one spin costs [cost] points;
///  - the chances below, per spin;
///  - never something already owned (the draw moves to another grade, then
///    to a small item, then to points);
///  - [pity] spins without a graded item make the next one a graded item.
class StationSlot {
  static const cost = 100;
  static const pity = 30;

  /// Chances in percent (sum 100).
  static const odds = <SlotPrize, int>{
    SlotPrize.rare: 1,
    SlotPrize.premier: 1,
    SlotPrize.normal: 2,
    SlotPrize.basic: 3,
    SlotPrize.small: 8,
    SlotPrize.points: 85,
  };

  /// The coins a points prize gives back, with each amount's chance in
  /// percent of all spins (they add up to [odds] for points). On average a
  /// spin gives about 48 back, so it costs about 52.
  static const pointOdds = <int, int>{10: 30, 20: 22, 50: 15, 80: 8, 100: 5, 300: 4, 1000: 1};

  static const _tierOf = {
    SlotPrize.rare: ItemTier.rare,
    SlotPrize.premier: ItemTier.premier,
    SlotPrize.normal: ItemTier.normal,
    SlotPrize.basic: ItemTier.basic,
  };

  /// One spin. [sinceGraded] is how many spins in a row gave no graded item.
  static SlotResult draw({
    required MyCatalog catalog,
    required bool Function(String id) owns,
    required DateTime jst,
    required int sinceGraded,
    math.Random? random,
  }) {
    final r = random ?? math.Random();
    final guaranteed = sinceGraded + 1 >= pity;
    var prize = _roll(r, guaranteed);

    List<MyItem> pool(ItemTier t) => [
      for (final i in catalog.items)
        if (i.tier == t && i.unlock == null && !owns(i.id) && i.onSale(jst)) i,
    ];

    if (_tierOf.containsKey(prize)) {
      // Nothing left in that grade: the nearest grade below, then above.
      final order = SlotPrize.values.where(_tierOf.containsKey).toList();
      final at = order.indexOf(prize);
      final tries = [
        for (var k = at; k < order.length; k++) order[k],
        for (var k = at - 1; k >= 0; k--) order[k],
      ];
      for (final p in tries) {
        final items = pool(_tierOf[p]!);
        if (items.isNotEmpty) {
          return SlotResult(prize: p, item: items[r.nextInt(items.length)]);
        }
      }
      prize = SlotPrize.small; // Every graded item owned.
    }
    if (prize == SlotPrize.small) {
      final small = [
        for (final i in catalog.items)
          if (i.tier == null && i.price > 0 && i.unlock == null && !owns(i.id) && i.onSale(jst)) i,
      ];
      if (small.isNotEmpty) return SlotResult(prize: SlotPrize.small, item: small[r.nextInt(small.length)]);
    }
    var x = r.nextInt(odds[SlotPrize.points]!);
    for (final e in pointOdds.entries) {
      if (x < e.value) return SlotResult(prize: SlotPrize.points, points: e.key);
      x -= e.value;
    }
    return SlotResult(prize: SlotPrize.points, points: pointOdds.keys.first);
  }

  static SlotPrize _roll(math.Random r, bool gradedOnly) {
    final entries = [
      for (final e in odds.entries)
        if (!gradedOnly || _tierOf.containsKey(e.key)) e,
    ];
    final total = entries.fold(0, (s, e) => s + e.value);
    var x = r.nextInt(total);
    for (final e in entries) {
      if (x < e.value) return e.key;
      x -= e.value;
    }
    return entries.last.key;
  }
}

enum SlotPrize {
  rare,
  premier,
  normal,
  basic,
  small,
  points;

  bool get graded => index <= SlotPrize.basic.index;
}

class SlotResult {
  const SlotResult({required this.prize, this.item, this.points = 0});
  final SlotPrize prize;

  /// The item won (now owned), or null for points.
  final MyItem? item;
  final int points;
}
