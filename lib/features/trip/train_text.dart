import 'dart:ui' show Color;

import '../../data/models/city.dart';
import '../../data/models/train_run.dart';
import '../../l10n/app_localizations.dart';

/// 普通 / 快速 / 特急 in the reader's language; express names stay as printed.
String trainKindText(TrainRun run, String lang) {
  final kind = switch (lang) {
    'ko' => _kindKo[run.kind] ?? run.kind,
    'en' => _kindEn[run.kind] ?? run.kind,
    _ => run.kind,
  };
  return run.name.isEmpty ? kind : '$kind ${run.name}';
}

/// Colour of a train-kind badge (express / rapid / local), in Japanese station-board style.
Color trainKindColor(TrainRun run, Color lineColor) => switch (run.kind) {
  '特急' || '通勤特急' || 'THライナー' || 'S-TRAIN' || '特急ロマンスカー' || 'ライナー' => const Color(0xFFC9343B),
  '急行' || '通勤急行' || '快速急行' || '快特' || 'エアポート快特' || 'アクセス特急' || 'Fライナー' || '区間急行' =>
    const Color(0xFFE06424),
  '快速' || '通勤快速' || '区間快速' => const Color(0xFF2874C8),
  '準急' || '通勤準急' || '区間準急' => const Color(0xFF2E8B57),
  _ => lineColor,
};

/// Whether [run] is an express / rapid / limited-express train rather than a local.
bool isExpressKind(TrainRun run) => run.kind.isNotEmpty && run.kind != '普通' && run.kind != '各停';

const _kindKo = {
  '普通': '보통', '各停': '각역정차', '快速': '쾌속', '特急': '특급', '急行': '급행', '準急': '준급행',
  '区間快速': '구간쾌속', '通勤快速': '통근쾌속', '通勤急行': '통근급행', '快速急行': '쾌속급행', '通勤特急': '통근특급',
  '快特': '쾌특', 'エアポート快特': '에어포트 쾌특', 'アクセス特急': '액세스 특급', 'Fライナー': 'F라이너',
  '区間急行': '구간급행', '区間準急': '구간준급', '通勤準急': '통근준급', 'THライナー': 'TH라이너',
  'S-TRAIN': 'S-TRAIN', '特急ロマンスカー': '특급 로망스카', 'ライナー': '라이너',
};
const _kindEn = {
  '普通': 'Local', '各停': 'Local', '快速': 'Rapid', '特急': 'Ltd. Exp.', '急行': 'Express', '準急': 'Semi Exp.',
  '区間快速': 'Sec. Rapid', '通勤快速': 'Comm. Rapid', '通勤急行': 'Comm. Exp.', '快速急行': 'Rapid Exp.',
  '通勤特急': 'Comm. Ltd. Exp.', '快特': 'Rapid Ltd. Exp.', 'エアポート快特': 'Airport Rapid Ltd. Exp.',
  'アクセス特急': 'Access Exp.', 'Fライナー': 'F Liner',
  '区間急行': 'Sec. Exp.', '区間準急': 'Sec. Semi Exp.', '通勤準急': 'Comm. Semi Exp.', 'THライナー': 'TH Liner',
  'S-TRAIN': 'S-TRAIN', '特急ロマンスカー': 'Romancecar', 'ライナー': 'Liner',
};

/// Where the train ends, in the reader's language when it is a station of the city.
String trainToText(CityData city, TrainRun run, String lang) {
  for (final s in city.stations.values) {
    if (s.name.ja == run.to) return s.name.of(lang);
  }
  return run.to;
}

/// 「普通 境港行き」.
String trainText(AppLocalizations t, CityData city, TrainDeparture d, String lang) =>
    t.trainAt(trainKindText(d.run, lang), trainToText(city, d.run, lang));

/// The next real trains of [lineId] from [from] that get to [to], or empty
/// when the line has no published timetable.
List<TrainDeparture> realDepartures(
  CityData city,
  String lineId,
  String from,
  String to,
  DateTime jst, {
  int count = 2,
}) => city.trains[lineId]?.next(from, to, jst, count: count) ?? const [];
