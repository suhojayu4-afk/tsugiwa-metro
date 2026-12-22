import 'timetable.dart';

/// One stop of a real train: minutes after midnight of the service day
/// (00:30 = 1470), as on the published timetable.
class TrainStop {
  const TrainStop(this.stationId, this.arriveMin, this.departMin);
  final String stationId;
  final int arriveMin;
  final int departMin;
}

/// One real train on one line (from `trains.json`): 「1631D 普通 境港行き」.
class TrainRun {
  TrainRun({required this.no, required this.kind, required this.name, required this.to, required this.stops});

  factory TrainRun.fromJson(Map<String, dynamic> j) => TrainRun(
    no: j['no'] as String? ?? '',
    kind: j['kind'] as String? ?? '',
    name: j['name'] as String? ?? '',
    to: j['to'] as String? ?? '',
    stops: [
      for (final s in (j['stops'] as List).cast<List<dynamic>>())
        TrainStop(s[0] as String, (s[1] as num).toInt(), (s[2] as num).toInt()),
    ],
  );

  /// Train number (1631D).
  final String no;

  /// 普通 / 快速 / 特急.
  final String kind;

  /// Express name (スーパーまつかぜ), empty for ordinary trains.
  final String name;

  /// Where the train ends (it may run on past the map): 「境港」.
  final String to;
  final List<TrainStop> stops;

  late final Map<String, int> _index = {for (final (i, s) in stops.indexed) s.stationId: i};

  /// Position of [stationId] among the stops, or null when the train does not stop there.
  int? indexOf(String stationId) => _index[stationId];

  /// First occurrence of [stationId] at or after [start], or null.
  /// Handles loop runs that start and end at the same station.
  int? indexFrom(String stationId, [int start = 0]) {
    for (var i = start; i < stops.length; i++) {
      if (stops[i].stationId == stationId) return i;
    }
    return null;
  }

  /// Whether this run visits only stations in [allowed] between [fromIndex] and [toIndex].
  bool staysWithin(int fromIndex, int toIndex, Set<String> allowed) {
    for (var i = fromIndex; i <= toIndex; i++) {
      if (!allowed.contains(stops[i].stationId)) return false;
    }
    return true;
  }

  /// 「特急スーパーまつかぜ」 / 「普通」.
  String get label => name.isEmpty ? kind : '$kind$name';
}

/// A train leaving a station, found in the timetable.
class TrainDeparture {
  const TrainDeparture(this.run, this.fromIndex, this.dayOffsetMin);
  final TrainRun run;
  final int fromIndex;

  /// 0 today, 1440 for a train of the next service day.
  final int dayOffsetMin;

  TrainStop get from => run.stops[fromIndex];

  /// Leaving time in minutes of today's service day (may pass 24:00 and more).
  int get departMin => from.departMin + dayOffsetMin;

  /// Arrival at [stationId] in minutes of today's service day, or null.
  int? arriveMinAt(String stationId) {
    final i = run.indexFrom(stationId, fromIndex + 1);
    return i == null ? null : run.stops[i].arriveMin + dayOffsetMin;
  }

  /// Stable key for comparing departures in train pickers.
  String get key => '$dayOffsetMin|${run.no}|$fromIndex|${from.departMin}|${run.kind}|${run.to}';
}

/// Every real train of one line on weekdays and on 土休日.
class LineTrains {
  LineTrains({required this.weekday, required this.holiday});

  /// Two forms: Tottori's `{"stops": [[station, arr, dep], ...]}` runs, and
  /// the compact Tokyo form (tools/build_odpt_trains.py): `"st"` = the line's
  /// stations, each run `[no, kind, to, [i0, dep0, di, dt, dw, ...]]`.
  factory LineTrains.fromJson(Map<String, dynamic> j) {
    final st = (j['st'] as List?)?.cast<String>();
    TrainRun read(Object r) => st == null ? TrainRun.fromJson(r as Map<String, dynamic>) : _compact(r as List, st);
    return LineTrains(
      weekday: [for (final r in (j['weekday'] as List? ?? const [])) read(r as Object)],
      holiday: [for (final r in (j['holiday'] as List? ?? const [])) read(r as Object)],
    );
  }

  static TrainRun _compact(List r, List<String> st) {
    final s = (r[3] as List).cast<num>();
    var i = s[0].toInt(), dep = s[1].toInt();
    final stops = [TrainStop(st[i], dep, dep)];
    for (var k = 2; k + 2 < s.length; k += 3) {
      i += s[k].toInt();
      final arr = dep + s[k + 1].toInt();
      dep = arr + s[k + 2].toInt();
      stops.add(TrainStop(st[i], arr, dep));
    }
    return TrainRun(no: r[0] as String, kind: r[1] as String, name: '', to: r[2] as String, stops: stops);
  }

  final List<TrainRun> weekday;
  final List<TrainRun> holiday;

  bool get isEmpty => weekday.isEmpty && holiday.isEmpty;

  List<TrainRun> runsOn(DateTime jst) => LineTimetable.isHolidayService(jst) ? holiday : weekday;

  /// The next trains leaving [from] at or after [jst] (Japan time) that stop
  /// later at [to] (so they go the right way and get there), soonest first.
  /// When [allowedStations] is given, trains going the wrong way round a loop
  /// are skipped. Looks into the next service day when today's trains are over.
  List<TrainDeparture> next(
    String from,
    String to,
    DateTime jst, {
    int count = 1,
    Set<String>? allowedStations,
  }) => _next(jst, count, (r) => _boardIndex(r, from, to, allowedStations));

  /// Real trains going [from] → [to] around [jst]: up to [maxRecent] trains
  /// that already left within [recentMin] minutes and have not reached [to]
  /// yet (possibly already on board), followed by up to [upcoming] next trains.
  List<TrainDeparture> candidates(
    String from,
    String to,
    DateTime jst, {
    int recentMin = 20,
    int maxRecent = 2,
    int upcoming = 4,
    Set<String>? allowedStations,
  }) {
    final now = LineTimetable.serviceMinute(jst);
    final recent = <TrainDeparture>[];
    for (final r in runsOn(jst)) {
      final a = _boardIndex(r, from, to, allowedStations);
      if (a == null) continue;
      final d = TrainDeparture(r, a, 0);
      if (d.departMin < now && d.departMin >= now - recentMin) {
        final arr = d.arriveMinAt(to);
        if (arr != null && arr > now) recent.add(d);
      }
    }
    recent.sort((a, b) => a.departMin - b.departMin);
    final pickedRecent = recent.length <= maxRecent ? recent : recent.sublist(recent.length - maxRecent);
    final nextRuns = next(from, to, jst, count: upcoming, allowedStations: allowedStations);
    return [...pickedRecent, ...nextRuns];
  }

  int? _boardIndex(TrainRun r, String from, String to, Set<String>? allowedStations) {
    final a = r.indexFrom(from);
    if (a == null) return null;
    final b = r.indexFrom(to, a + 1);
    if (b == null) return null;
    if (allowedStations != null && !r.staysWithin(a, b, allowedStations)) return null;
    return a;
  }

  /// The next trains leaving [from] towards the end of the line in [forward]
  /// direction ([order] = the line's stations), soonest first.
  List<TrainDeparture> nextWay(String from, List<String> order, bool forward, DateTime jst, {int count = 2}) {
    final at = order.indexOf(from);
    return _next(jst, count, (r) {
      final i = r.indexOf(from);
      if (i == null || i == r.stops.length - 1) return null;
      final nextAt = order.indexOf(r.stops[i + 1].stationId);
      return (nextAt > at) == forward ? i : null;
    });
  }

  List<TrainDeparture> _next(DateTime jst, int count, int? Function(TrainRun) boardAt) {
    final now = LineTimetable.serviceMinute(jst);
    final out = <TrainDeparture>[];
    for (final day in const [0, 1]) {
      final when = jst.add(Duration(days: day));
      final found = <TrainDeparture>[];
      for (final r in runsOn(when)) {
        final i = boardAt(r);
        if (i == null) continue;
        final d = TrainDeparture(r, i, day * 1440);
        if (d.departMin >= now) found.add(d);
      }
      found.sort((a, b) => a.departMin - b.departMin);
      out.addAll(found);
      if (out.length >= count) break;
    }
    return out.take(count).toList();
  }
}
