import 'dart:async';
import 'dart:math' as math;

import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';

import '../../core/services.dart';
import '../../data/models/city.dart';
import '../../data/my_store.dart';
import '../../platform/live_status_bridge.dart';
import '../album/postcard_book.dart';
import 'location_source.dart';
import 'trip_estimator.dart';
import 'trip_plan.dart';

enum GpsState { waiting, corrected, underground, off }

/// [transfer]: one stop before a change (see [TripController.transferAt]).
enum TripEvent { approaching, transfer, arrived, endedFromNotification }

/// Runs one trip: ticks every second, applies GPS corrections, raises
/// "next stop is yours" / "arrived" events, and feeds the native live views.
class TripController extends ChangeNotifier {
  TripController({
    required this.city,
    required this.plan,
    required this.lang,
    LocationSource? location,
    LiveStatusBridge? bridge,
    DateTime Function()? clock,
  }) : _location = location ?? Services.location,
       _bridge = bridge ?? Services.live,
       _clock = clock ?? DateTime.now;

  final CityData city;
  final TripPlan plan;
  final String lang;
  final LocationSource _location;
  final LiveStatusBridge _bridge;
  final DateTime Function() _clock;

  final _events = StreamController<TripEvent>.broadcast();
  Stream<TripEvent> get events => _events.stream;

  Timer? _timer;
  StreamSubscription<void>? _endSub;
  StreamSubscription<GpsFix>? _gpsSub;
  DateTime? _lastTick;
  DateTime? _lastGoodFix;
  bool _gpsPermissionGiven = false;
  double _elapsedMs = 0;
  int _correctionSec = 0;
  bool _approachingSent = false;

  /// The changes already announced (stop indices).
  final _transfersSent = <int>{};

  /// The stop of the change last announced (for the screen's message).
  int? transferAt;
  bool _arrivedSent = false;

  /// Started away from the first station: the trip waits there (no train
  /// leaves without the user) until the phone is seen at it or on board.
  bool _approaching = false;

  /// The phone's last good fix, for the distance to the station or the next stop.
  GpsFix? lastFix;

  /// When tracking started (the plan's second 0).
  DateTime? _startedAt;

  // What the phone's location showed of this ride, for stamps and coins:
  // only fixes near the planned route count, so walking at home in another
  // city never confirms a simulated ride.
  bool _seenAnyFix = false;
  GpsFix? _firstRouteFix;
  double _movedM = 0;
  bool _nearEnd = false;

  // A mock-location app fed this ride a position (Android): the ride still
  // follows it on screen, but it is never a confirmed ride.
  bool _mocked = false;

  /// The location showed a real ride along this route: the phone moved a good
  /// way near the route, or was seen at the destination after another stop.
  bool get rideConfirmed => !_mocked && (_movedM >= 600 || (_nearEnd && _movedM >= 200));

  bool _isNearRoute(GpsFix fix) {
    for (final stop in plan.stops) {
      final s = city.station(stop.stationId);
      if (distanceMeters(fix.lat, fix.lng, s.lat, s.lng) <= 600) return true;
    }
    return false;
  }

  /// Coins earned by this trip, once arrived.
  TripReward? reward;

  /// Test speed (debug builds only): 1 = real time.
  double speed = 1;

  late TripSnapshot snapshot = estimateTrip(plan, 0, _clock());

  GpsState get gpsState {
    final stop = plan.stops[snapshot.currentIndex];
    if (stop.underground) return GpsState.underground;
    if (!_gpsPermissionGiven) return GpsState.off;
    final last = _lastGoodFix;
    if (last != null && _clock().difference(last).inSeconds < 90) {
      return GpsState.corrected;
    }
    return GpsState.waiting;
  }

  /// Walking to the first station: how far it is (m) as the crow flies.
  double? get toStationM {
    final f = lastFix;
    if (!_approaching || f == null) return null;
    final s = city.station(plan.stops.first.stationId);
    return distanceMeters(f.lat, f.lng, s.lat, s.lng);
  }

  /// Farther than this from the first station nobody walks there: only the
  /// distance is shown then, without walking minutes.
  static const walkableM = 3000.0;

  /// Walking minutes to the first station (streets wind: a little more than
  /// the straight line, at 80 m a minute). Null beyond [walkableM].
  int? get walkMin {
    final d = toStationM;
    return d == null || d > walkableM ? null : (d * 1.3 / 80).ceil();
  }

  /// When the first train leaves the first station (phone time).
  DateTime get departAt => (_startedAt ?? _clock()).add(Duration(seconds: plan.stops.first.departSec));

  /// On board above ground with a fresh fix: metres to the next stop.
  double? get toNextM {
    final f = lastFix;
    final s = snapshot;
    if (_approaching || f == null || s.nextIndex == null || gpsState != GpsState.corrected) return null;
    final st = city.station(plan.stops[s.nextIndex!].stationId);
    return distanceMeters(f.lat, f.lng, st.lat, st.lng);
  }

  /// Still on the way to the first station.
  bool get approaching => _approaching;

  /// The user says they are at the station (or on board) already.
  void reachedStation() {
    if (!_approaching) return;
    _approaching = false;
    _refresh();
  }

  int get _elapsedSec => _elapsedMs ~/ 1000 + _correctionSec - _delaySec;

  /// How late the real train being waited for / ridden runs (JR西日本's
  /// 走行位置 in Tottori, 都営・横浜市営's 列車ロケーション in Tokyo), while no
  /// GPS fix has put the trip right (underground there usually is none).
  int get _delaySec {
    if (_lastGoodFix != null && _clock().difference(_lastGoodFix!).inSeconds < 90) return 0;
    return delayMin * 60;
  }

  /// Minutes late of the train now waited for or ridden (0 = on time / unknown).
  int get delayMin {
    final i = snapshot.currentIndex;
    final train = plan.trainLeaving(i);
    if (train == null || i >= plan.stops.length) return 0;
    final stop = plan.stops[i];
    // Waiting at a change: the next line's train.
    final lineId = stop.transferToLineId != null && !stop.through ? stop.transferToLineId! : stop.lineId;
    return Services.liveTrains.delayOf(lineId, train.run.no);
  }

  void start() {
    _lastTick = _startedAt = _clock();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    // 終了 on the lock-screen notification ends the trip in the app too.
    _endSub = _bridge.endRequests.listen((_) {
      cancel();
      _events.add(TripEvent.endedFromNotification);
    });
    _checkEvents();
    _startGps();
  }

  /// Location first, the lock-screen notification after its answer: a phone
  /// shows one permission question at a time, and one asked meanwhile is
  /// dropped (the first trip then ran without GPS).
  Future<void> _startGps() async {
    _gpsPermissionGiven = await _location.ensurePermission();
    if (_timer == null) return;
    _bridge.start(_liveStatus());
    if (!_gpsPermissionGiven) return;
    notifyListeners();
    _watch(_powerNow);
  }

  /// How hard to look for the phone's place right now: closely for the last
  /// two stops, hardly at all in a tunnel, lightly in between. The battery
  /// lasts much longer than with the best fix all the way.
  GpsPower get _powerNow {
    final s = snapshot;
    if (s.arrived || s.currentIndex >= plan.lastIndex - 2) return GpsPower.precise;
    final here = plan.stops[s.currentIndex];
    final next = plan.stops[math.min(s.currentIndex + 1, plan.lastIndex)];
    if (here.underground && next.underground) return GpsPower.idle;
    return GpsPower.cruise;
  }

  GpsPower? _power;

  /// Listens at [power]; a change of power starts the stream afresh. The
  /// new one is opened before the old one is closed, so on an iPhone the
  /// trip never stands without a stream in the background.
  void _watch(GpsPower power) {
    if (_power == power && _gpsSub != null) return;
    _power = power;
    final old = _gpsSub;
    _gpsSub = _location.watch(power: power, background: true).listen(_onFix, onError: (_) {});
    old?.cancel();
  }

  void setSpeed(double value) {
    speed = value;
    notifyListeners();
  }

  void _tick() {
    final now = _clock();
    final step = now.difference(_lastTick ?? now).inMilliseconds * speed;
    _lastTick = now;
    // On the way to the station the trip waits there for the first train.
    _elapsedMs += step;
    if (_approaching) {
      // Held just before the departure: the train is still standing there.
      final over = _elapsedSec - (plan.stops.first.departSec - 1);
      if (over > 0) _elapsedMs = math.max(0, _elapsedMs - over * 1000);
    }
    // In an underground station the fixes stop: seen near it, then silence = there.
    final last = _lastFixAt;
    if (_approaching && last != null && now.difference(last).inSeconds > 90 && (toStationM ?? 1e9) <= 600) {
      _approaching = false;
    }
    _refresh();
  }

  DateTime? _lastFixAt;

  /// A fix the phone kept from earlier (the last known place) or one that
  /// jumps farther than a train can go since the last good one: not used.
  bool _untrusted(GpsFix fix) {
    if (_clock().difference(fix.time).inSeconds.abs() > 60) return true;
    final last = lastFix;
    if (last == null) return false;
    final sec = fix.time.difference(last.time).inMilliseconds / 1000;
    if (sec <= 0) return false;
    final metres = distanceMeters(last.lat, last.lng, fix.lat, fix.lng) - fix.accuracyM - last.accuracyM;
    return metres > maxSpeedMs * sec + 100;
  }

  /// Faster than any train the app knows (Tsukuba Express: 130 km/h).
  static const maxSpeedMs = 45.0;

  /// A GPS correction that moves the trip back by a minute or more is only
  /// made when a second fix agrees (one stray fix near the stop before must
  /// not turn the station on screen back).
  DateTime? _backSeenAt;

  void _onFix(GpsFix fix) {
    if (fix.mocked) _mocked = true;
    if (_untrusted(fix)) return;
    if (fix.accuracyM <= 150) {
      lastFix = fix;
      _lastFixAt = _clock();
      final origin = city.station(plan.stops.first.stationId);
      final toOrigin = distanceMeters(fix.lat, fix.lng, origin.lat, origin.lng);
      final onRoute = gpsElapsed(plan, city, fix, _elapsedSec);
      final pastFirst = plan.stops.length > 1 && onRoute != null && onRoute >= plan.stops[1].arriveSec;
      if (!_seenAnyFix && toOrigin > 300 && !pastFirst) _approaching = true;
      _seenAnyFix = true;
      if (_approaching && (toOrigin <= 250 || pastFirst)) _approaching = false;
      if (onRoute != null || _isNearRoute(fix)) {
        final first = _firstRouteFix ??= fix;
        final moved = distanceMeters(first.lat, first.lng, fix.lat, fix.lng);
        if (moved > _movedM) _movedM = moved;
      }
      final end = city.station(plan.stops.last.stationId);
      if (distanceMeters(fix.lat, fix.lng, end.lat, end.lng) <= 500) _nearEnd = true;
    }
    // Walking to the station: the streets there are not the route.
    var delta = _approaching ? null : gpsCorrection(plan, city, fix, _elapsedSec);
    if (delta != null && delta <= -60) {
      final seen = _backSeenAt;
      final now = _clock();
      if (seen == null || now.difference(seen).inSeconds > 120) {
        _backSeenAt = now;
        delta = null; // wait for a second fix
      } else {
        _backSeenAt = null;
      }
    } else if (delta != null) {
      _backSeenAt = null;
    }
    if (delta != null) {
      _lastGoodFix = _clock();
      _correctionSec += delta;
    }
    _refresh();
  }

  void _refresh() {
    snapshot = estimateTrip(plan, _elapsedSec, _clock(), walkingToOrigin: _approaching);
    if (_gpsSub != null && !_arrivedSent) _watch(_powerNow);
    _checkEvents();
    if (!_arrivedSent) _bridge.update(_liveStatus());
    notifyListeners();
  }

  void _checkEvents() {
    final last = plan.lastIndex;
    final running = !_approaching && !snapshot.atStation;
    if (!_approachingSent && !snapshot.arrived && running && snapshot.currentIndex >= last - 1) {
      _approachingSent = true;
      _events.add(TripEvent.approaching);
      _bridge.alert(LivePhase.last, _liveStatus());
    }
    // One stop before a change (not a through train): say where and to what.
    final next = snapshot.currentIndex + 1;
    if (!snapshot.arrived && running && next < last) {
      final stop = plan.stops[next];
      final to = stop.transferToLineId;
      if (to != null && !stop.through && _transfersSent.add(next)) {
        transferAt = next;
        _events.add(TripEvent.transfer);
        _bridge.alertTransfer(_name(next), city.line(to).name.of(lang), _liveStatus());
      }
    }
    if (!_arrivedSent && snapshot.arrived) {
      _arrivedSent = true;
      _giveCoins();
      _events.add(TripEvent.arrived);
      final status = _liveStatus();
      _bridge.alert(LivePhase.arrived, status);
      // One "arrived" notification (with its buzz) replaces the trip card.
      _bridge.end(status);
      _stopTimers();
    }
  }

  String _name(int index) => city.station(plan.stops[index].stationId).name.of(lang);

  late final List<double> _stopFractions = [
    for (final stop in plan.stops) plan.totalSec == 0 ? 0 : stop.arriveSec / plan.totalSec,
  ];

  late final List<Color> _segmentColors = [
    for (var i = 0; i + 1 < plan.stops.length; i++) city.line(plan.stops[i + 1].lineId).color,
  ];

  String _lineLabel(String lineId) {
    final line = city.line(lineId);
    final leg = plan.route.legs.where((l) => l.lineId == lineId).firstOrNull;
    final dir = leg == null ? '' : ' ${line.directionName(leg.forward).of(lang)}';
    return '${line.name.of(lang)}$dir';
  }

  LiveStatus _liveStatus() {
    final s = snapshot;
    final lineId = plan.lineAt(s.currentIndex);
    return LiveStatus(
      lineLabel: _lineLabel(lineId),
      lang: lang,
      currentIndex: s.currentIndex,
      stopFractions: _stopFractions,
      segmentColors: _segmentColors,
      currentStation: _name(s.currentIndex),
      nextStation: s.nextIndex == null ? null : _name(s.nextIndex!),
      destination: _name(plan.lastIndex),
      remainingStops: s.remainingStops,
      eta: s.eta,
      progress: s.progress,
      lineColor: city.line(lineId).color,
      atStation: s.atStation,
    );
  }

  Future<void> _giveCoins() async {
    final store = Services.my;
    if (!store.loaded) await store.load();
    reward = await store.rewardTrip(
      [for (final s in plan.stops) s.stationId],
      ridden: {for (final s in plan.stops) s.lineId}.toList(),
      confirmed: rideConfirmed,
    );
    // A picture postcard from where the user got off (旅のアルバム), only for
    // GPS-confirmed rides so home previews do not fill the travel album.
    if (rideConfirmed) {
      await PostcardBook.instance.add(
        my: store,
        station: plan.stops.last.stationId,
        from: plan.stops.first.stationId,
        line: plan.stops.last.lineId,
        weather: Services.weatherNow.value?.kind,
      );
    }
    notifyListeners();
  }

  /// User ended the trip early.
  void cancel() {
    if (!_arrivedSent) _bridge.end(_liveStatus());
    _stopTimers();
  }

  void _stopTimers() {
    _endSub?.cancel();
    _endSub = null;
    _timer?.cancel();
    _timer = null;
    _gpsSub?.cancel();
    _gpsSub = null;
  }

  @override
  void dispose() {
    _stopTimers();
    _events.close();
    super.dispose();
  }
}
