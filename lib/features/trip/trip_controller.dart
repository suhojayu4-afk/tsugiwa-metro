import 'dart:async';
import 'dart:math' as math;

import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';

import '../../core/services.dart';
import '../../data/models/city.dart';
import '../../data/models/train_run.dart';
import '../../data/my_store.dart';
import '../../platform/live_status_bridge.dart';
import '../album/postcard_book.dart';
import 'location_source.dart';
import 'trip_estimator.dart';
import 'trip_plan.dart';
import 'trip_service.dart';

enum GpsState { waiting, corrected, underground, off }

/// [transfer]: one stop before a change (see [TripController.transferAt]).
enum TripEvent {
  approaching,
  transfer,
  arrived,
  endedFromNotification,
  serviceEnded,

  /// The chosen train's departure time came: the ride started by itself.
  departedOnTime,

  /// GPS still saw the user at the first station after the chosen train
  /// left: the trip moved on to the next train.
  missedChosenTrain,
}

/// Runs one trip: ticks every second, applies GPS corrections, raises
/// "next stop is yours" / "arrived" events, and feeds the native live views.
class TripController extends ChangeNotifier {
  TripController({
    required this.city,
    required TripPlan plan,
    required this.lang,
    LocationSource? location,
    LiveStatusBridge? bridge,
    DateTime Function()? clock,
    bool trainLocked = false,
    bool waitingToBoard = false,
    this.demo = false,
    this.speed = 1,
  }) : _plan = plan,
       _location = location ?? Services.location,
       _bridge = bridge ?? Services.live,
       _clock = clock ?? DateTime.now,
       startedOnBoard = !waitingToBoard,
       _waitingToBoard = waitingToBoard && plan.initialElapsedSec == 0,
       _elapsedMs = plan.initialElapsedSec * 1000.0 {
    _trainLocked = trainLocked;
    _rebuildPlanCache();
    // A chosen service may still be at the platform past its printed departure.
    if (waitingToBoard && trainChosen) _waitingToBoard = _stillAtPlatform(plan);
    snapshot = estimateTrip(
      _plan,
      _waitingToBoard ? 0 : _plan.initialElapsedSec,
      _clock(),
      walkingToOrigin: _waitingToBoard,
    );
  }

  /// 体験乗車: a short sped-up ride without GPS, coins or stamps.
  final bool demo;

  final CityData city;
  TripPlan _plan;
  TripPlan get plan => _plan;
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
  double _elapsedMs;
  int _correctionSec = 0;
  bool _approachingSent = false;
  bool _trainLocked = false;
  bool _autoMatchedTrain = false;
  bool _liveListening = false;
  bool _waitingToBoard;

  /// The user started with "already on board". Unlike [waitingToBoard], which
  /// is also false on the walk to the station, this never changes.
  final bool startedOnBoard;

  /// Waiting on the origin platform before getting on the train: countdown is
  /// paused until the user taps "Boarded" or GPS detects departure.
  bool get waitingToBoard => _waitingToBoard && !_approaching;

  /// Whether GPS automatically matched the user to an already-departed real train.
  bool get autoMatchedTrain => _autoMatchedTrain;

  /// The user said which train they take (at the start or with 変更): the
  /// trip follows its timetable and starts by itself when it leaves.
  bool get trainChosen => _trainLocked && _plan.trains.isNotEmpty && _plan.trains.first != null;

  /// Current clock time (phone timezone).
  DateTime get now => _clock();

  /// Current Japan Standard Time derived from [_clock].
  DateTime get japanTime => _clock().toUtc().add(const Duration(hours: 9));

  /// The real train currently waited for or ridden, if known from timetable data.
  TrainDeparture? get currentTrain => _plan.trainLeaving(snapshot.currentIndex);

  /// Whether the first leg has real timetable trains that the user can switch between.
  bool get canSwitchTrain =>
      !demo &&
      !snapshot.arrived &&
      _plan.legIndexAt(snapshot.currentIndex) == 0 &&
      city.trains[_plan.route.legs.first.lineId] != null;

  /// Whether live operator telemetry (ODPT / JR West) is currently tracking [currentTrain].
  bool get hasLiveTrainData {
    final train = currentTrain;
    if (train == null) return false;
    final i = snapshot.currentIndex;
    final stop = _plan.stops[i];
    final lineId = stop.transferToLineId != null && !stop.through ? stop.transferToLineId! : stop.lineId;
    return Services.liveTrains.train(lineId, train.run.no) != null;
  }

  /// Candidate real trains for leg 0 around [japanTime] (recently departed + upcoming).
  List<TrainDeparture> candidateTrains({int recentMin = 20, int maxRecent = 2, int upcoming = 4}) {
    final leg = _plan.route.legs.first;
    final real = city.trains[leg.lineId];
    if (real == null) return const [];
    return real
        .candidates(
          leg.stationIds.first,
          leg.stationIds.last,
          japanTime,
          recentMin: recentMin,
          maxRecent: maxRecent,
          upcoming: upcoming,
          allowedStations: leg.stationIds.toSet(),
        )
        .where((d) => d.dayOffsetMin == 0)
        .toList();
  }

  /// The changes already announced (stop indices).
  final _transfersSent = <int>{};

  /// The stop of the change last announced (for the screen's message).
  int? transferAt;
  bool _arrivedSent = false;

  /// Started away from the first station: the trip waits there (no train
  /// leaves without the user) until the phone is seen at it or on board.
  bool _approaching = false;

  /// Nobody is on the way to the first station from farther than this: the
  /// phone is in another region or country (trying the app before a journey).
  static const outOfReachM = 300000.0;

  /// The phone is [outOfReachM] or more from the line: its place says nothing
  /// about this ride, which then follows the timetable alone.
  bool farAway = false;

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

  /// 1 = real time. Faster in 体験乗車 and with the debug builds' test speed.
  double speed;

  late TripSnapshot snapshot;
  late List<double> _stopFractions;
  late List<Color> _segmentColors;

  void _rebuildPlanCache() {
    _stopFractions = [for (final stop in _plan.stops) _plan.totalSec == 0 ? 0.0 : stop.arriveSec / _plan.totalSec];
    _segmentColors = [for (var i = 0; i + 1 < _plan.stops.length; i++) city.line(_plan.stops[i + 1].lineId).color];
  }

  /// Replaces the active plan (e.g. when the user switches to a different train
  /// or GPS auto-identifies the already-departed train they boarded).
  void _applyPlan(TripPlan nextPlan, {required bool locked, bool autoMatched = false}) {
    _plan = nextPlan;
    _clockDepartedAt = null;
    _trainLocked = locked;
    _autoMatchedTrain = autoMatched;
    _elapsedMs = nextPlan.initialElapsedSec * 1000.0;
    _correctionSec = 0;
    _backSeenAt = null;
    _lastTick = _startedAt = _clock();
    _approachingSent = false;
    _transfersSent.clear();
    transferAt = null;
    _rebuildPlanCache();
  }

  int? _checkedMinute;
  bool _serviceEnded = false;

  // Only a passenger still waiting can miss the last train. A trip that
  // already departed may legitimately finish after the end of service.
  bool _canStillBoard({bool force = false}) {
    if (_serviceEnded) return false;
    if (!_waitingToBoard) return true;
    final minute = japanTime.millisecondsSinceEpoch ~/ 60000;
    if (!force && minute == _checkedMinute) return true;
    _checkedMinute = minute;
    final check = checkTripStart(city, plan.route, japanTime, boarded: true, status: Services.status);
    if (check.plan != null) return true;
    // The next scheduled service can be tomorrow while the last one is delayed.
    if (check.block == ServiceBlock.ended && trainChosen && delayMin > 0) {
      final chosen = checkTripStart(
        city,
        plan.route,
        japanTime,
        chosen: plan.trains.first,
        boarded: true,
        status: Services.status,
      );
      if (chosen.plan != null) return true;
    }
    _serviceEnded = true;
    cancel();
    _events.add(TripEvent.serviceEnded);
    return false;
  }

  bool _stillAtPlatform(TripPlan trip) {
    if (trip.initialElapsedSec == 0) return true;
    final first = trip.trains.first;
    if (first == null) return false;
    final delay = Services.liveTrains.delayOf(trip.route.legs.first.lineId, first.run.no);
    return trip.initialElapsedSec < delay * 60;
  }

  /// Switches leg 0 to [train] (for example, an express or an already-departed train).
  void selectTrain(TrainDeparture train) {
    if (_arrivedSent || _serviceEnded || train.dayOffsetMin != 0) return;
    final rebuilt = checkTripStart(
      city,
      plan.route,
      japanTime,
      chosen: train,
      boarded: true,
      status: Services.status,
    ).plan;
    if (rebuilt == null) return;
    _approaching = false;
    if (_waitingToBoard) _waitingToBoard = _stillAtPlatform(rebuilt);
    _applyPlan(rebuilt, locked: true);
    _refresh();
  }

  /// Boarding is separate from departure. An early tap must not advance
  /// a timetabled train or move its arrival before the scheduled time.
  void boardNow({bool fromGps = false}) {
    if (_arrivedSent || !_canStillBoard(force: true)) return;
    _approaching = false;
    _waitingToBoard = false;
    if (!fromGps) {
      final chosen = _plan.trains.isEmpty ? null : _plan.trains.first;
      final check = checkTripStart(city, plan.route, japanTime, chosen: chosen, boarded: true, status: Services.status);
      final next =
          check.plan ?? checkTripStart(city, plan.route, japanTime, boarded: true, status: Services.status).plan;
      if (next == null) {
        _waitingToBoard = true;
        _canStillBoard(force: true);
        return;
      }
      _applyPlan(next, locked: _trainLocked && check.plan != null);
    }
    _refresh();
  }

  /// Manually syncs the trip's current position to [stopIndex] — useful underground
  /// or on lines without published timetables when the user boarded earlier or
  /// rode an express.
  void syncToStation(int stopIndex, {bool atStation = true}) {
    if (_arrivedSent) return;
    final i = stopIndex.clamp(0, _plan.lastIndex);
    final stop = _plan.stops[i];
    final target = i == _plan.lastIndex
        ? stop.arriveSec
        : atStation
        ? stop.arriveSec
        : stop.departSec + 1;
    _approaching = false;
    _waitingToBoard = i == 0 && atStation;
    _clockDepartedAt = null;
    _backSeenAt = null;
    _correctionSec = target - (_elapsedMs ~/ 1000) + _delaySec;
    _refresh();
  }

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
  DateTime get departAt =>
      (_startedAt ?? _clock()).add(Duration(seconds: plan.stops.first.departSec - plan.initialElapsedSec));

  /// The current operator estimate for the initial departure.
  DateTime get expectedDeparture => departAt.add(Duration(minutes: delayMin));

  /// On board above ground with a fresh fix: metres to the next stop.
  double? get toNextM {
    final f = lastFix;
    final s = snapshot;
    if (_approaching || _waitingToBoard || f == null || s.nextIndex == null || gpsState != GpsState.corrected) {
      return null;
    }
    final st = city.station(plan.stops[s.nextIndex!].stationId);
    return distanceMeters(f.lat, f.lng, st.lat, st.lng);
  }

  /// Still on the way to the first station.
  bool get approaching => _approaching;

  /// The user says they are at the station (or on board) already.
  void reachedStation() {
    if (!_approaching) return;
    _finishApproaching();
    _refresh();
  }

  /// Ends the walk-to-station state; if the planned first train already left
  /// while the user was walking, automatically catches the next real train.
  /// A chosen train is kept when GPS shows the user already riding
  /// ([onTrain]); reaching the station after it left means the next one.
  void _finishApproaching({bool onTrain = false}) {
    _approaching = false;
    if (_plan.trains.isEmpty || _plan.trains.first == null) return;
    if (_trainLocked && onTrain) return;
    if (_clock().difference(expectedDeparture).inSeconds > 60) {
      final rebuilt = TripPlan.build(city, _plan.route, japanTime);
      _applyPlan(rebuilt, locked: _trainLocked);
    }
  }

  /// On timetabled lines, if GPS shows the user is already moving along leg 0
  /// past the first station while the plan is still on an upcoming train, match
  /// the real already-departed train whose schedule best fits [fix].
  bool _maybeMatchTrainByGps(GpsFix fix) {
    if (_trainLocked || _autoMatchedTrain || _approaching) return false;
    if (_plan.trains.isEmpty || _plan.trains.first == null) return false;
    if (fix.accuracyM > 100) return false;
    final leg0 = _plan.route.legs.first;
    final real = city.trains[leg0.lineId];
    if (real == null) return false;
    final cands = real.candidates(
      leg0.stationIds.first,
      leg0.stationIds.last,
      japanTime,
      recentMin: 35,
      maxRecent: 5,
      upcoming: 1,
      allowedStations: leg0.stationIds.toSet(),
    );
    if (cands.length <= 1) return false;

    final curGps = gpsElapsed(_plan, city, fix, _elapsedSec);
    if (curGps == null) return false;
    final curErr = (curGps - _elapsedSec).abs();
    if (curErr < 90) return false;

    TripPlan? bestPlan;
    var bestErr = curErr - 60; // must be at least 1 minute closer to switch
    for (final cand in cands) {
      if (cand.key == _plan.trains.first!.key) continue;
      final candidatePlan = TripPlan.build(city, _plan.route, japanTime, firstTrain: cand);
      final e = gpsElapsed(candidatePlan, city, fix, candidatePlan.initialElapsedSec);
      if (e == null) continue;
      final err = (e - candidatePlan.initialElapsedSec).abs();
      if (err < bestErr) {
        bestErr = err;
        bestPlan = candidatePlan;
      }
    }
    if (bestPlan == null) return false;
    _applyPlan(bestPlan, locked: false, autoMatched: true);
    return true;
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

  void _onLiveTrains() {
    if (_timer != null && !_arrivedSent) _refresh();
  }

  void start() {
    _lastTick = _startedAt = _clock();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    if (!_liveListening) {
      _liveListening = true;
      Services.liveTrains.addListener(_onLiveTrains);
    }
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
    if (!_canStillBoard()) return;
    final now = _clock();
    final step = now.difference(_lastTick ?? now).inMilliseconds * speed;
    _lastTick = now;
    if (_waitingToBoard && !_approaching) {
      // Waiting on the platform before boarding: do not count down ride time.
      _elapsedMs = 0;
      _correctionSec = 0;
      if (trainChosen) {
        if (_waitForChosenTrain(now)) return;
      } else if (_plan.trains.isNotEmpty && _plan.trains.first != null && now.difference(expectedDeparture).inSeconds > 60) {
        // If the user did not board the scheduled train, roll forward to the next one.
        final rebuilt = TripPlan.build(city, _plan.route, japanTime);
        _applyPlan(rebuilt, locked: false);
      }
      _refresh();
      return;
    }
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
      _finishApproaching();
    }
    _refresh();
  }

  /// A fix this close to the first station a minute or more after the
  /// chosen train left (by the clock) means the user is still there.
  static const missedNearM = 250.0;

  /// When the ride last started by the clock alone (the chosen train's
  /// departure), until a fix or a tap confirms or overrides it.
  DateTime? _clockDepartedAt;

  /// Waiting for the train the user chose: when it leaves (with its live
  /// delay) the ride starts on its timetable, also where GPS cannot see it
  /// go, as in a subway station. True when the trip changed.
  bool _waitForChosenTrain(DateTime now) {
    if (now.isBefore(expectedDeparture)) return false;
    final train = _plan.trains.first!;
    final rebuilt = checkTripStart(
      city,
      _plan.route,
      japanTime,
      chosen: train,
      boarded: true,
      status: Services.status,
    ).plan;
    if (rebuilt == null) return false;
    _waitingToBoard = false;
    _applyPlan(rebuilt, locked: true);
    _clockDepartedAt = now;
    _events.add(TripEvent.departedOnTime);
    _refresh();
    return true;
  }

  /// Started by the clock alone, but a later fix still at the first station
  /// (the phone only reports after moving, so this is real news): the train
  /// left without the user. Wait for the next one instead.
  void _checkStillAtOrigin(GpsFix fix, double toOrigin, bool departedOrigin) {
    final left = _clockDepartedAt;
    if (left == null) return;
    final sinceSec = fix.time.difference(left).inSeconds;
    if (departedOrigin || sinceSec > 600) {
      _clockDepartedAt = null;
      return;
    }
    if (sinceSec < 60 || fix.accuracyM > 100 || toOrigin > missedNearM) return;
    final next = TripPlan.build(city, _plan.route, japanTime);
    if (next.trains.isEmpty || next.trains.first == null) return;
    _waitingToBoard = true;
    _applyPlan(next, locked: true);
    _events.add(TripEvent.missedChosenTrain);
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
    if (!_canStillBoard()) return;
    if (fix.mocked) _mocked = true;
    if (_untrusted(fix)) return;
    final origin = city.station(plan.stops.first.stationId);
    final toOrigin = distanceMeters(fix.lat, fix.lng, origin.lat, origin.lng);
    // Before any fix near the line only: a ride under way is never this far.
    if (!_seenAnyFix && toOrigin > outOfReachM) {
      farAway = true;
      _refresh();
      return;
    }
    farAway = false;
    if (fix.accuracyM <= 150) {
      lastFix = fix;
      _lastFixAt = _clock();
      final onRoute = gpsElapsed(plan, city, fix, _elapsedSec);
      final pastFirst = plan.stops.length > 1 && onRoute != null && onRoute >= plan.stops[1].arriveSec;
      final departedOrigin =
          pastFirst || (toOrigin > 250 && onRoute != null && onRoute > plan.stops.first.departSec + 15);
      if (!_seenAnyFix && toOrigin > 300 && !departedOrigin) _approaching = true;
      _seenAnyFix = true;
      if (_approaching && (toOrigin <= 250 || departedOrigin)) _finishApproaching(onTrain: departedOrigin);
      if (_waitingToBoard && !_approaching && departedOrigin) _waitingToBoard = false;
      _checkStillAtOrigin(fix, toOrigin, departedOrigin);
      if (pastFirst) _maybeMatchTrainByGps(fix);
      if (onRoute != null || _isNearRoute(fix)) {
        final first = _firstRouteFix ??= fix;
        final moved = distanceMeters(first.lat, first.lng, fix.lat, fix.lng);
        if (moved > _movedM) _movedM = moved;
      }
      final end = city.station(plan.stops.last.stationId);
      if (distanceMeters(fix.lat, fix.lng, end.lat, end.lng) <= 500) _nearEnd = true;
    }
    // Walking to or waiting at the first station: keep the trip paused there.
    var delta = (_approaching || _waitingToBoard) ? null : gpsCorrection(plan, city, fix, _elapsedSec);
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
    snapshot = estimateTrip(plan, _elapsedSec, _clock(), walkingToOrigin: _approaching || _waitingToBoard);
    if (_gpsSub != null && !_arrivedSent) _watch(_powerNow);
    _checkEvents();
    if (!_arrivedSent) _bridge.update(_liveStatus());
    notifyListeners();
  }

  void _checkEvents() {
    final last = plan.lastIndex;
    final running = !_approaching && !_waitingToBoard && !snapshot.atStation;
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
    if (demo) return;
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
    if (_timer != null && !_arrivedSent) _bridge.end(_liveStatus());
    _stopTimers();
  }

  void _stopTimers() {
    if (_liveListening) {
      _liveListening = false;
      Services.liveTrains.removeListener(_onLiveTrains);
    }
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
