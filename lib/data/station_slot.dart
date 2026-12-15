import 'dart:math' as math;

import 'my_catalog.dart';

/// 駅スロット: pay coins earned from riding, win a small item at random.
///
/// Only small goods (decor, melodies, stickers…) that are sold for coins and
/// never for money come out of it. Graded items (station scenes & special
/// trains, also sold with in-app purchase) are never slot prizes: they are
/// bought outright with saved coins or money.
/// Coins are earned by riding and are never sold, so nothing here can be paid
/// for with money. Rules, all shown in the app:
///  - one spin costs [cost] coins;
///  - the chances below, per spin (0.1% steps, sum 100.0%);
///  - never something already owned (the draw then gives coins back);
///  - [pity] spins without an item make the next one an item.
class StationSlot {
  static const cost = 100;
  static const pity = 10;

  /// Chances in percent (0.1% precision, sum 100.0).
  static const odds = <SlotPrize, double>{
    SlotPrize.small: 20.0,
    SlotPrize.points: 80.0,
  };

  /// The coins a points prize gives back, with each amount's chance in
  /// percent of all spins (they add up to [odds] for points). On average a
  /// spin gives about 23 back.
  static const pointOdds = <int, double>{
    10: 38.0,
    20: 20.0,
    40: 12.0,
    60: 6.0,
    100: 3.0,
    300: 0.8,
    500: 0.2,
  };

  /// Formats a percentage cleanly (`0.2%`, `2.5%`, `11%`, `85%`).
  static String formatPercent(double pct) =>
      pct == pct.roundToDouble() ? '${pct.round()}%' : '${pct.toStringAsFixed(1)}%';

  static int _weight(double pct) => (pct * 10).round();

  /// Small goods the slot can give on [jst]: sold for coins only (no money
  /// price, no grade, not an achievement reward) and not owned yet.
  static List<MyItem> prizePool(MyCatalog catalog, bool Function(String id) owns, DateTime jst) => [
    for (final i in catalog.items)
      if (i.tier == null && i.priceYen == null && i.price > 0 && i.unlock == null && !owns(i.id) && i.onSale(jst)) i,
  ];

  /// One spin. [sinceItem] is how many spins in a row gave no item.
  static SlotResult draw({
    required MyCatalog catalog,
    required bool Function(String id) owns,
    required DateTime jst,
    required int sinceItem,
    math.Random? random,
  }) {
    final r = random ?? math.Random();
    final guaranteed = sinceItem + 1 >= pity;
    final itemWeight = _weight(odds[SlotPrize.small]!);
    final total = itemWeight + _weight(odds[SlotPrize.points]!);
    if (guaranteed || r.nextInt(total) < itemWeight) {
      final small = prizePool(catalog, owns, jst);
      if (small.isNotEmpty) return SlotResult(prize: SlotPrize.small, item: small[r.nextInt(small.length)]);
    }
    var x = r.nextInt(_weight(odds[SlotPrize.points]!));
    for (final e in pointOdds.entries) {
      final w = _weight(e.value);
      if (x < w) return SlotResult(prize: SlotPrize.points, points: e.key);
      x -= w;
    }
    return SlotResult(prize: SlotPrize.points, points: pointOdds.keys.first);
  }
}

/// Reel symbols. The four graded ones only decorate the reels: they are
/// never a prize (see [StationSlot]).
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
