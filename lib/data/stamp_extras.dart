import 'package:flutter/painting.dart' show Color;

import '../core/localized_text.dart';

/// Stamps that keep coming after every station is stamped:
///  - 季節スタンプ: each station can be stamped once per season (spring,
///    summer, autumn, winter), so a finished stamp book can be done four
///    more times;
///  - 常連 (regulars): stations the user gets on or off at, counted once a
///    day; 10 / 30 / 100 / 300 days give a new level and coins.

/// Japanese seasons: 春 3–5, 夏 6–8, 秋 9–11, 冬 12–2.
enum StampSeason {
  spring('s'),
  summer('u'),
  autumn('a'),
  winter('w');

  const StampSeason(this.code);

  /// One letter, as saved.
  final String code;

  static StampSeason of(DateTime jst) => switch (jst.month) {
    3 || 4 || 5 => spring,
    6 || 7 || 8 => summer,
    9 || 10 || 11 => autumn,
    _ => winter,
  };

  /// "yyyy-mm-dd" → its season, or null when it is not a date.
  static StampSeason? ofDay(String day) {
    final m = day.length >= 7 ? int.tryParse(day.substring(5, 7)) : null;
    return m == null ? null : of(DateTime(2000, m));
  }

  static Set<StampSeason> decode(String? codes) => {
    for (final s in values)
      if (codes?.contains(s.code) ?? false) s,
  };

  static String encode(Set<StampSeason> seasons) => [
    for (final s in values)
      if (seasons.contains(s)) s.code,
  ].join();

  Color get color => switch (this) {
    spring => const Color(0xFFF28FB0),
    summer => const Color(0xFF2FA3D6),
    autumn => const Color(0xFFE07B2A),
    winter => const Color(0xFF8AA8D8),
  };

  LocalizedText get name => switch (this) {
    spring => const LocalizedText({'ja': '春', 'ko': '봄', 'en': 'Spring'}),
    summer => const LocalizedText({'ja': '夏', 'ko': '여름', 'en': 'Summer'}),
    autumn => const LocalizedText({'ja': '秋', 'ko': '가을', 'en': 'Autumn'}),
    winter => const LocalizedText({'ja': '冬', 'ko': '겨울', 'en': 'Winter'}),
  };

  String get emoji => switch (this) {
    spring => '🌸',
    summer => '🎐',
    autumn => '🍁',
    winter => '❄️',
  };
}

/// 常連 levels: days needed and the coins each level gives.
class Regulars {
  static const days = [10, 30, 100, 300];
  static const coins = [50, 150, 500, 1500];

  /// 0 (not yet) to 4 for [count] days.
  static int level(int count) => days.where((d) => count >= d).length;

  /// Days still needed for the next level, or null at the top.
  static int? toNext(int count) {
    final l = level(count);
    return l >= days.length ? null : days[l] - count;
  }

  static const names = [
    LocalizedText({'ja': '顔なじみ', 'ko': '낯익은 손님', 'en': 'Familiar face'}),
    LocalizedText({'ja': '常連', 'ko': '단골', 'en': 'Regular'}),
    LocalizedText({'ja': '大常連', 'ko': '왕단골', 'en': 'Big regular'}),
    LocalizedText({'ja': '駅の主', 'ko': '역의 주인', 'en': 'Station master'}),
  ];

  static const colors = [Color(0xFF6B8E5A), Color(0xFF3F7FD0), Color(0xFF8A4FC8), Color(0xFFD9A21B)];
}

/// A station that reached a new 常連 level on a trip.
typedef RegularUp = ({String station, int level, int coins});
