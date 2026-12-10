import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tsugiwa_metro/data/my_catalog.dart';

/// Shop grades: 1 coin ≈ 1 won. ベーシック 3,000 / ノーマル 5,000 /
/// プレミア 7,000 / レア 10,000; coin packs sell at about the same rate.
void main() {
  final cat = MyCatalog.fromJson(jsonDecode(File('assets/my/catalog.json').readAsStringSync()) as Map<String, dynamic>);

  test('every graded item is priced at its grade exactly', () {
    const at = {ItemTier.basic: 3000, ItemTier.normal: 5000, ItemTier.premier: 7000, ItemTier.rare: 10000};
    for (final i in cat.items.where((i) => i.tier != null)) {
      expect(i.price, at[i.tier], reason: i.id);
    }
    expect(cat.item('scene.tokyo').tier, ItemTier.basic);
    expect(cat.item('scene.sakura').tier, ItemTier.normal);
    expect(cat.item('train.oni').tier, ItemTier.premier);
    expect(cat.item('train.ryusei').tier, ItemTier.rare);
    expect(cat.item('train.gold').tier, isNull);
  });

  test('graded items sell for about their grade in yen (¥1 ≈ ₩9.3)', () {
    for (final i in cat.items.where((i) => i.tier != null)) {
      expect(i.priceYen! * 9.3, closeTo(i.price, i.price * 0.1), reason: i.id);
    }
  });
}
