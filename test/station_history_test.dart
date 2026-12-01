// The stations' stories (history.json) in the attendant's tips: they come for
// the stations of the trip (or one station of the day), they fit the bubble,
// and the visitor's how-to lines are gone.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tsugiwa_metro/features/guide/guide_data.dart';
import 'package:tsugiwa_metro/features/guide/guide_tips.dart';
import 'package:tsugiwa_metro/features/trip/route_finder.dart';

import 'guide_tips_test.dart' show halfWidths, maxHalfWidths;
import 'tottori_city_test.dart' show loadTottori;

void main() {
  final city = loadTottori();
  Object? read(String f) {
    final file = File('assets/cities/tottori/$f');
    return file.existsSync() ? jsonDecode(file.readAsStringSync()) : null;
  }

  final data = GuideData.fromJson(
    tips: read('tips.json') as Map<String, dynamic>?,
    pool: read('attendant_tips.json') as List<dynamic>?,
    facts: read('facts.json') as Map<String, dynamic>?,
    history: read('history.json') as Map<String, dynamic>?,
  );
  final noon = DateTime.utc(2026, 12, 1, 3);

  List<GuideTip> tips({String? from, String? to}) => guideTips(
    city: city,
    data: data,
    now: noon,
    lang: 'ko',
    route: from != null && to != null ? RouteFinder(city).find(from, to) : null,
    fromId: from,
    toId: to,
    stamped: (_) => true,
    stayed: (_) => true,
  );

  test('every story is about a station of the city, in all three languages, and fits the bubble', () {
    expect(data.history, isNotEmpty);
    for (final e in data.history.entries) {
      expect(city.stations.containsKey(e.key), isTrue, reason: e.key);
      for (final line in e.value) {
        for (final lang in ['ja', 'ko', 'en']) {
          final text = '${city.station(e.key).name.of(lang)}: ${line.of(lang)}';
          expect(line.of(lang), isNotEmpty, reason: '${e.key} $lang');
          expect(halfWidths(text), lessThanOrEqualTo(maxHalfWidths[lang]!), reason: text);
        }
      }
    }
  });

  test('the trip\'s stations tell their story, with the year they opened', () {
    final ko = [for (final t in tips(from: 'tottori.yonago', to: 'tottori.sakaiminato')) t.text.of('ko')];
    expect(ko.where((s) => s.startsWith('요나고: 1902년')), isNotEmpty);
    expect(ko.where((s) => s.startsWith('사카이미나토: ') && s.contains('기타로')), isNotEmpty);
    expect(ko.where((s) => s.contains('년에 문을 열었어요')), isNotEmpty);
  });

  test('with no trip, a station of the day still tells its story', () {
    final ko = [for (final t in tips()) t.text.of('ko')];
    final told = {for (final id in data.history.keys) '${city.station(id).name.of('ko')}: '};
    expect(ko.where((s) => told.any(s.startsWith)), isNotEmpty);
  });

  test('no first-ride guide or how-to lines for visitors', () {
    final all = tips(from: 'tottori.yonago', to: 'tottori.sakaiminato');
    expect(all.where((t) => t.id == firstRideTipId), isEmpty);
    expect(all.whereType<PoolTip>().where((t) => t.cat == 'howto' || t.cat == 'manners'), isEmpty);
  });
}
