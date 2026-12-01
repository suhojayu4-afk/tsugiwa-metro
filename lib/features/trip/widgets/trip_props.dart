import 'package:material_ui/material_ui.dart';

import '../../../core/pixel/pixel_scene.dart';

/// Which scenery set the trip view shows around stop [index] of a trip in
/// [cityId] on [lineId]: a few stops each, from the sets that suit the city.
String sceneryFor(String cityId, String lineId, int index) {
  final sets = _citySets[cityId] ?? const ['city', 'river', 'suburb', 'country'];
  final h = lineId.codeUnits.fold(7, (a, b) => (a * 31 + b) & 0x7fffffff);
  return sets[(h + index ~/ 3) % sets.length];
}

const _citySets = {
  'tokyo': ['city', 'river', 'suburb', 'oldtown'],
  'tottori': ['seaside', 'country', 'mountain', 'oldtown', 'river', 'flower'],
  'osaka': ['city', 'river', 'harbor', 'oldtown', 'suburb'],
  'fukuoka': ['city', 'harbor', 'seaside', 'river', 'suburb'],
  'sendai': ['city', 'country', 'seaside', 'mountain', 'snow'],
  'sapporo': ['city', 'snow', 'country', 'flower', 'mountain'],
};

/// Whether [lineId] runs under overhead wires; the rest have diesel
/// railcars (most of Tottori's lines: only the 伯備線 and its expresses are electric).
bool lineElectric(String lineId) => !_diesel.contains(lineId);

const _diesel = {
  'tottori.sanin',
  'tottori.sakai',
  'tottori.inbi',
  'tottori.wakasa',
  'tottori.chizukyu',
  'tottori.matsukaze',
  'tottori.hakuto',
};

/// Whether [lineId] is a limited express (the small train on the progress
/// rail is drawn as one).
bool lineExpress(String lineId) => _express.contains(lineId);

const _express = {'tottori.matsukaze', 'tottori.hakuto', 'tottori.yakumo'};

/// The light of [part] (or underground), multiplied into pictures drawn for every time of day.
Color tripTint(DayPart part, bool underground) => underground
    ? const Color(0xFFB4B9CC)
    : switch (part) {
        DayPart.day => const Color(0xFFFFFFFF),
        DayPart.evening => const Color(0xFFF6D3C0),
        DayPart.night => const Color(0xFF8E96B8),
      };
