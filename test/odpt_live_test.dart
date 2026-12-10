import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tsugiwa_metro/data/realtime/jrwest_live.dart';
import 'package:tsugiwa_metro/data/realtime/odpt_live.dart';

/// 都営・横浜市営 列車ロケーション (odpt:Train) → live trains by line + number.
void main() {
  final stations = (jsonDecode(File('assets/cities/tokyo/odpt_stations.json').readAsStringSync()) as Map)
      .cast<String, String>();
  final names = {
    for (final s in jsonDecode(File('assets/cities/tokyo/stations.json').readAsStringSync()) as List)
      (s as Map)['id'] as String: (s['name'] as Map)['ja'] as String,
  };
  String name(String id) => names[id] ?? id;

  Map<String, dynamic> item(String railway, String no, String from, {String? to, int? delay, String? valid}) => {
    'odpt:railway': railway,
    'odpt:trainNumber': no,
    'odpt:fromStation': from,
    'odpt:toStation': ?to,
    'odpt:delay': ?delay,
    'odpt:destinationStation': ['odpt.Station:Toei.Asakusa.Oshiage'],
    'dct:valid': ?valid,
  };

  test('every ODPT station of the live lines maps to one of ours', () {
    for (final s in ['Toei.Asakusa.Magome', 'Toei.Oedo.Tochomae', 'Toei.Arakawa.Omokagebashi', 'YokohamaMunicipal.Blue.Kamiooka']) {
      expect(stations['odpt.Station:$s'], isNotNull, reason: s);
    }
  });

  test('a train between two stations, two minutes late', () {
    final out = parseOdptTrains(
      [item('odpt.Railway:Toei.Asakusa', '2127T', 'odpt.Station:Toei.Asakusa.Magome', to: 'odpt.Station:Toei.Asakusa.NishiMagome', delay: 130)],
      stations: stations,
      names: name,
    );
    final t = out['tokyo.toei_asakusa|2127T']!;
    expect(t.delayMin, 2);
    expect(t.at, '馬込');
    expect(t.next, '西馬込');
    expect(t.dest, '押上');
  });

  test('大江戸線 trains are found on both pieces; unknown or expired items are left out', () {
    final now = DateTime.parse('2026-12-10T21:12:00+09:00');
    final out = parseOdptTrains(
      [
        item('odpt.Railway:Toei.Oedo', '1901A', 'odpt.Station:Toei.Oedo.Tochomae', delay: 0),
        item('odpt.Railway:Toei.Mita', '2044T', 'odpt.Station:Toei.Mita.Sengoku', valid: '2026-12-10T21:10:00+09:00'),
        item('odpt.Railway:Keio.Keio', '1', 'odpt.Station:Toei.Mita.Sengoku'),
      ],
      stations: stations,
      names: name,
      now: now,
    );
    expect(out.keys, unorderedEquals(['tokyo.toei_oedo|1901A', 'tokyo.toei_oedo_branch|1901A']));
    expect(out['tokyo.toei_oedo|1901A']!.next, isNull, reason: 'standing at 都庁前');
  });

  test('the same number on two lines is two trains', () {
    final odpt = OdptLive(key: 'k')..put({'tokyo.toei_mita|530T': const LiveTrain(no: '530T', delayMin: 3, dest: '', at: 'x')});
    final live = LiveTrains(JrWestLive(enabled: false), odpt);
    expect(live.delayOf('tokyo.toei_mita', '530T'), 3);
    expect(live.delayOf('tokyo.toei_shinjuku', '530T'), 0);
    expect(odpt.covers('tokyo.toei_oedo_branch'), isTrue);
    expect(odpt.covers('tokyo.ginza'), isFalse);
  });

  test('without a key nothing is asked', () async {
    final odpt = OdptLive(key: '');
    odpt.start(name);
    await odpt.refresh();
    expect(odpt.updated, isNull);
  });
}
