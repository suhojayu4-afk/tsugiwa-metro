import '../../core/localized_text.dart';
import '../../data/models/city.dart';

/// Only use links in this city's data. An adjacent station indicates a
/// direction, not a promise that every express train stops there.
LocalizedText travelTip(CityData city, String id) {
  final station = city.station(id);
  final walks = city.walksFrom(id);
  if (walks.isNotEmpty) {
    final walk = walks.reduce((a, b) => a.minutes <= b.minutes ? a : b);
    final name = city.station(walk.stationId).name;
    final min = walk.minutes;
    return LocalizedText({
      'ja': '${name.ja}駅まで歩いて約$min分。歩いて乗り換えもできますよ',
      'ko': "${name.of('ko')}역까지 걸어서 약 $min분이에요. 걸어서 환승할 수도 있어요.",
      'en': "${name.of('en')} Station is about a $min-minute walk away if you’re changing trains.",
    });
  }
  for (final change in station.transfers) {
    final lines = change.lines.where(station.lines.contains).toList();
    if (lines.length < 2) continue;
    final a = city.line(lines.first).name, b = city.line(lines.last).name;
    final min = change.walkMin;
    return LocalizedText({
      'ja': '${a.ja}から${b.ja}への乗り換えは約$min分みておきましょう',
      'ko': "${a.of('ko')} ↔ ${b.of('ko')} 환승에는 약 $min분 여유를 두세요.",
      'en': "Allow about $min minutes to change from ${a.of('en')} to ${b.of('en')}.",
    });
  }
  final line = city.line(station.lines.first);
  final i = line.stations.indexOf(id);
  final next = city.station(line.stations[i + 1 < line.stations.length ? i + 1 : i - 1]).name;
  return LocalizedText({
    'ja': '${line.name.ja}で隣の${next.ja}駅を目印に、乗る方向を確かめてくださいね',
    'ko': "${line.name.of('ko')}에서 방향을 확인할 때 옆 역인 ${next.of('ko')}역을 찾아보세요.",
    'en': "On ${line.name.of('en')}, look for the adjacent station, ${next.of('en')}, to check your direction.",
  });
}
