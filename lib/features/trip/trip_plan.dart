import 'dart:math' as math;

import '../../data/models/city.dart';
import '../../data/models/timetable.dart';
import '../../data/models/train_run.dart';
import 'route_finder.dart';

/// One station on the trip, with the time (seconds after boarding) the train
/// should arrive and leave.
class TripStop {
  const TripStop({
    required this.stationId,
    required this.lineId,
    required this.arriveSec,
    required this.departSec,
    required this.underground,
    this.transferToLineId,
    this.walkToStationId,
    this.through = false,
    this.skippedBefore = 0,
  });

  final String stationId;

  /// Line the user is on when arriving here (for the first stop: the first line).
  final String lineId;
  final int arriveSec;
  final int departSec;

  /// GPS is ignored on underground stops; the timetable estimate is used instead.
  final bool underground;

  /// Set when the user changes trains here.
  final String? transferToLineId;

  /// Set when the change means walking to another station (上野 → 京成上野).
  final String? walkToStationId;

  /// The train runs on onto [transferToLineId]: stay on.
  final bool through;

  /// Number of line stations passed without stopping just before this stop
  /// (e.g. on a Rapid / Express / F-Liner train).
  final int skippedBefore;
}

/// A route turned into a timeline. Built once when tracking starts (or rebuilt
/// if the user switches to a different train).
class TripPlan {
  TripPlan._(
    this.route,
    this.stops, [
    this.trains = const [],
    this.initialElapsedSec = 0,
    DateTime? boardingTime,
  ]) : boardingTime = boardingTime ?? DateTime(2026);

  /// [boardingTime]: Japan time (see `japanNow`); waits at changes follow the
  /// timetable of that hour.
  /// [realTrains] false = intervals only, even where real trains are known
  /// (the last-train sums plan a typical night, not a given one).
  /// [firstTrain]: optional explicit real train for leg 0 (for example, an
  /// express or a train that already left a few minutes ago).
  factory TripPlan.build(
    CityData city,
    RouteResult route,
    DateTime boardingTime, {
    bool realTrains = true,
    TrainDeparture? firstTrain,
  }) {
    final stops = <TripStop>[];
    final trains = <TrainDeparture?>[];
    // Seconds into the service day at boarding: real trains leave at clock times.
    final startSec = LineTimetable.serviceMinute(boardingTime) * 60 + boardingTime.second;
    var planStartSec = startSec;
    var initialElapsedSec = 0;
    var t = 0;
    for (var li = 0; li < route.legs.length; li++) {
      final leg = route.legs[li];
      final line = city.line(leg.lineId);
      final legSet = leg.stationIds.toSet();
      // The real train for this leg: the explicit one on leg 0 if valid, else
      // the first one leaving after the user can be on the platform.
      TrainDeparture? train;
      int readyAt() => li == 0 ? 0 : stops.last.arriveSec + _walkSec(city, route, li);
      final real = leg.through || !realTrains ? null : city.trains[leg.lineId];
      if (li == 0 && firstTrain != null && realTrains) {
        final endAt = firstTrain.run.indexFrom(leg.stationIds.last, firstTrain.fromIndex + 1);
        if (firstTrain.from.stationId == leg.stationIds.first &&
            endAt != null &&
            firstTrain.run.staysWithin(firstTrain.fromIndex, endAt, legSet)) {
          train = firstTrain;
        }
      }
      if (train == null && real != null) {
        final planOrigin = boardingTime.subtract(Duration(seconds: initialElapsedSec));
        final ready = planOrigin.add(Duration(seconds: readyAt()));
        final found = real.next(
          leg.stationIds.first,
          leg.stationIds.last,
          ready,
          allowedStations: legSet,
        );
        if (found.isNotEmpty) train = found.first;
      }
      trains.add(train);
      if (li == 0) {
        final first = leg.stationIds.first;
        var departSec = 0;
        if (train != null) {
          final trainDepSec = train.departMin * 60;
          if (trainDepSec < startSec) {
            // Already departed: anchor t=0 to the train's departure so the
            // timeline starts mid-ride at [initialElapsedSec].
            planStartSec = trainDepSec;
            initialElapsedSec = startSec - planStartSec;
            departSec = 0;
          } else {
            departSec = trainDepSec - planStartSec;
          }
        }
        stops.add(
          TripStop(
            stationId: first,
            lineId: leg.lineId,
            arriveSec: 0,
            departSec: departSec,
            underground: city.station(first).isUndergroundOn(leg.lineId),
          ),
        );
        t = stops.first.departSec;
      } else if (train != null) {
        t = math.max(readyAt(), train.departMin * 60 - planStartSec);
        final arrived = stops.removeLast();
        stops.add(
          TripStop(
            stationId: arrived.stationId,
            lineId: arrived.lineId,
            arriveSec: arrived.arriveSec,
            departSec: t,
            underground: arrived.underground,
            transferToLineId: leg.lineId,
            walkToStationId: leg.stationIds.first == arrived.stationId ? null : leg.stationIds.first,
            skippedBefore: arrived.skippedBefore,
          ),
        );
      } else {
        // Change trains: walk, then wait about half the interval between trains.
        final from = route.legs[li - 1].stationIds.last;
        final to = leg.stationIds.first;
        final prevLine = route.legs[li - 1].lineId;
        final walkMin = from == to
            ? city.station(to).transferWalkMin(prevLine, leg.lineId)
            : city.walkMin(from, to) ?? 5;
        // A through train just stops there as usual; otherwise walk, then wait.
        final planOrigin = boardingTime.subtract(Duration(seconds: initialElapsedSec));
        final wait = leg.through
            ? line.dwellSec
            : walkMin * 60 + city.averageWaitSec(leg.lineId, planOrigin.add(Duration(seconds: t)));
        final arrived = stops.removeLast();
        t = arrived.arriveSec + wait;
        stops.add(
          TripStop(
            stationId: arrived.stationId,
            lineId: arrived.lineId,
            arriveSec: arrived.arriveSec,
            departSec: t,
            underground: arrived.underground,
            transferToLineId: leg.lineId,
            walkToStationId: from == to ? null : to,
            through: leg.through,
            skippedBefore: arrived.skippedBefore,
          ),
        );
      }
      final leaveSec = t;
      final endAt = train?.run.indexFrom(leg.stationIds.last, train.fromIndex + 1);
      if (train != null && endAt != null) {
        // Real train: follow only the stations this train actually stops at,
        // keeping its real timetable minutes and counting passed stations.
        final legIndex = {for (final (idx, id) in leg.stationIds.indexed) id: idx};
        var prevLegIdx = 0;
        var prevStopId = leg.stationIds.first;
        for (var k = train.fromIndex + 1; k <= endAt; k++) {
          final s = train.run.stops[k];
          final isLast = li == route.legs.length - 1 && k == endAt;
          final curLegIdx = legIndex[s.stationId];
          final skipped = curLegIdx != null && curLegIdx > prevLegIdx ? curLegIdx - prevLegIdx - 1 : 0;
          final int minRun;
          if (skipped == 0) {
            minRun = math.min(60, math.max(20, line.runSecBetween(prevStopId, s.stationId) ~/ 2));
          } else {
            minRun = 60;
          }
          final arrive = math.max(t + minRun, leaveSec + (s.arriveMin - train.from.departMin) * 60);
          final minDwell = !isLast && s.departMin == s.arriveMin ? math.min(20, line.dwellSec) : 0;
          t = isLast ? arrive : math.max(arrive + minDwell, leaveSec + (s.departMin - train.from.departMin) * 60);
          stops.add(
            TripStop(
              stationId: s.stationId,
              lineId: leg.lineId,
              arriveSec: arrive,
              departSec: t,
              underground: city.station(s.stationId).isUndergroundOn(leg.lineId),
              skippedBefore: skipped,
            ),
          );
          if (curLegIdx != null) prevLegIdx = curLegIdx;
          prevStopId = s.stationId;
        }
      } else {
        for (var i = 1; i < leg.stationIds.length; i++) {
          final isLast = li == route.legs.length - 1 && i == leg.stationIds.length - 1;
          t += line.runSecBetween(leg.stationIds[i - 1], leg.stationIds[i]);
          final arrive = t;
          if (!isLast) t += line.dwellSec;
          final id = leg.stationIds[i];
          stops.add(
            TripStop(
              stationId: id,
              lineId: leg.lineId,
              arriveSec: arrive,
              departSec: t,
              underground: city.station(id).isUndergroundOn(leg.lineId),
            ),
          );
        }
      }
    }
    return TripPlan._(route, stops, trains, initialElapsedSec, boardingTime);
  }

  /// Walk minutes (in seconds) at the change before leg [li].
  static int _walkSec(CityData city, RouteResult route, int li) {
    final from = route.legs[li - 1].stationIds.last;
    final to = route.legs[li].stationIds.first;
    final walkMin = from == to
        ? city.station(to).transferWalkMin(route.legs[li - 1].lineId, route.legs[li].lineId)
        : city.walkMin(from, to) ?? 5;
    return walkMin * 60;
  }

  final RouteResult route;
  final List<TripStop> stops;

  /// The real train of each leg (same order as `route.legs`), where the
  /// line has a published timetable; null where times are estimates.
  final List<TrainDeparture?> trains;

  /// Seconds already elapsed along this plan at [boardingTime] (non-zero when
  /// tracking starts on a train that already departed the first station).
  final int initialElapsedSec;

  /// Japan time when this plan was built.
  final DateTime boardingTime;

  /// Every leg rides a real, timetabled train.
  bool get timetabled => trains.isNotEmpty && trains.every((t) => t != null);

  /// At least one leg has a real, timetabled train.
  bool get hasAnyRealTrain => trains.any((t) => t != null);

  int get totalSec => stops.last.arriveSec;

  /// Seconds from [boardingTime] to destination arrival.
  int get remainingFromStartSec => math.max(0, totalSec - initialElapsedSec);

  /// On board and changing, without the wait for the first train.
  int get rideSec => totalSec - stops.first.departSec;
  int get lastIndex => stops.length - 1;

  /// Number of intermediate stations skipped by express / rapid trains on this plan.
  int get skippedStopCount => stops.fold(0, (sum, s) => sum + s.skippedBefore);

  /// Leg index in [route.legs] when leaving stop [index].
  int legIndexAt(int index) {
    var leg = 0;
    for (var i = 1; i <= index && i < stops.length; i++) {
      if (stops[i].transferToLineId != null) leg++;
    }
    return math.min(leg, route.legs.length - 1);
  }

  /// The real train the user takes when leaving stop [index], if known.
  TrainDeparture? trainLeaving(int index) {
    if (trains.isEmpty || index >= lastIndex) return null;
    final leg = legIndexAt(index);
    return leg < trains.length ? trains[leg] : null;
  }

  /// Line the user rides when leaving stop [index].
  String lineAt(int index) {
    final stop = stops[index];
    return stop.transferToLineId ?? (index < lastIndex ? stops[index + 1].lineId : stop.lineId);
  }
}
