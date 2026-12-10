import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;

import 'jrwest_live.dart' show JrWestLive, LiveTrain;
import 'train_status.dart' show odptKey;

/// 列車ロケーション from the ODPT Center (`odpt:Train`): where each train is
/// now and how late, for the operators that publish it under an open licence
/// (都営 and 横浜市営, checked 2026-12-10; 東京メトロ gives none with our key).
/// Train numbers match the timetable's (assets/cities/tokyo/trains.json), so
/// the timetable train is moved by its delay and shown where it really is.

/// ODPT railway → our lines its trains run on (大江戸線 trains go on both pieces).
const odptLiveRailways = {
  'odpt.Railway:Toei.Asakusa': ['tokyo.toei_asakusa'],
  'odpt.Railway:Toei.Mita': ['tokyo.toei_mita'],
  'odpt.Railway:Toei.Shinjuku': ['tokyo.toei_shinjuku'],
  'odpt.Railway:Toei.Oedo': ['tokyo.toei_oedo', 'tokyo.toei_oedo_branch'],
  'odpt.Railway:Toei.Arakawa': ['tokyo.toden_arakawa'],
  'odpt.Railway:Toei.NipporiToneri': ['tokyo.nippori_toneri'],
  'odpt.Railway:YokohamaMunicipal.Blue': ['tokyo.yokohama_blue'],
  'odpt.Railway:YokohamaMunicipal.Green': ['tokyo.yokohama_green'],
};

const odptLiveOperators = ['odpt.Operator:Toei', 'odpt.Operator:YokohamaMunicipal'];

/// Reads `odpt:Train` items into live trains keyed '$lineId|$trainNo'.
/// [stations]: ODPT station id → our station id; [names]: our station id →
/// its Japanese name (LiveTrain carries names, like JR西日本's). Items past
/// their `dct:valid` time (when given and [now] is given) are left out.
Map<String, LiveTrain> parseOdptTrains(
  List<dynamic> items, {
  required Map<String, String> stations,
  required String Function(String stationId) names,
  DateTime? now,
}) {
  final out = <String, LiveTrain>{};
  for (final t in items.whereType<Map<String, dynamic>>()) {
    final lines = odptLiveRailways[t['odpt:railway']];
    final no = t['odpt:trainNumber'] as String?;
    final from = stations[t['odpt:fromStation']];
    if (lines == null || no == null || from == null) continue;
    final valid = DateTime.tryParse(t['dct:valid'] as String? ?? '');
    if (now != null && valid != null && valid.isBefore(now)) continue;
    final to = stations[t['odpt:toStation']];
    final dest = (t['odpt:destinationStation'] as List?)?.whereType<String>().map((s) => stations[s]).nonNulls;
    final delaySec = (t['odpt:delay'] as num?)?.toInt() ?? 0;
    final train = LiveTrain(
      no: no,
      // Shown in whole minutes: under a minute is on time.
      delayMin: delaySec ~/ 60,
      dest: dest == null || dest.isEmpty ? '' : names(dest.last),
      at: names(from),
      next: to == null ? null : names(to),
    );
    for (final l in lines) {
      out['$l|$no'] = train;
    }
  }
  return out;
}

/// Polls `odpt:Train` while Tokyo is open (the data changes every 30 s or so).
class OdptLive extends ChangeNotifier {
  OdptLive({this.key = odptKey, http.Client? client, this.every = const Duration(seconds: 40)})
    : _client = client ?? http.Client();

  final String key;
  final http.Client _client;
  final Duration every;

  Timer? _timer;
  Map<String, String>? _stations;
  String Function(String)? _names;
  Map<String, LiveTrain> _trains = const {};
  DateTime? _updated;

  bool get enabled => key.isNotEmpty;
  DateTime? get updated => _updated;

  bool get _fresh => _updated != null && DateTime.now().difference(_updated!).inMinutes < 3;

  /// The live train [no] of [lineId], when seen in the last few minutes.
  LiveTrain? train(String lineId, String no) => _fresh ? _trains['$lineId|$no'] : null;

  /// Lines with live positions now.
  bool covers(String lineId) => _fresh && odptLiveRailways.values.any((l) => l.contains(lineId));

  /// [names]: our station id → Japanese name (from the city).
  void start(String Function(String stationId) names) {
    if (!enabled || _timer != null) return;
    _names = names;
    refresh();
    _timer = Timer.periodic(every, (_) => refresh());
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    _trains = const {};
    notifyListeners();
  }

  /// Test hook: data as if just fetched.
  @visibleForTesting
  void put(Map<String, LiveTrain> trains) {
    _trains = trains;
    _updated = DateTime.now();
    notifyListeners();
  }

  Future<void> refresh() async {
    if (!enabled || _names == null) return;
    try {
      _stations ??= (jsonDecode(await rootBundle.loadString('assets/cities/tokyo/odpt_stations.json')) as Map)
          .cast<String, String>();
    } catch (_) {
      return;
    }
    final next = <String, LiveTrain>{};
    var any = false;
    for (final op in odptLiveOperators) {
      try {
        final uri = Uri.https('api.odpt.org', '/api/v4/odpt:Train', {'odpt:operator': op, 'acl:consumerKey': key});
        final res = await _client.get(uri).timeout(const Duration(seconds: 12));
        if (res.statusCode != 200) continue;
        next.addAll(
          parseOdptTrains(
            jsonDecode(utf8.decode(res.bodyBytes)) as List<dynamic>,
            stations: _stations!,
            names: _names!,
            now: DateTime.now(),
          ),
        );
        any = true;
      } catch (_) {
        // No network, or the service is busy: keep what we had.
      }
    }
    if (!any) return;
    _trains = next;
    _updated = DateTime.now();
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _client.close();
    super.dispose();
  }
}

/// Every live train source the app has (JR西日本 for Tottori, ODPT for Tokyo),
/// asked by line and train number.
class LiveTrains extends ChangeNotifier {
  LiveTrains(this.jrwest, this.odpt) {
    jrwest.addListener(notifyListeners);
    odpt.addListener(notifyListeners);
  }

  final JrWestLive jrwest;
  final OdptLive odpt;

  LiveTrain? train(String lineId, String no) => odpt.train(lineId, no) ?? jrwest.trains[no];

  /// Minutes [no] of [lineId] runs late (0 when on time or not seen).
  int delayOf(String lineId, String no) => train(lineId, no)?.delayMin ?? 0;
}
