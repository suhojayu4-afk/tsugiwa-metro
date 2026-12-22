import '../../data/models/city.dart';
import '../../data/models/timetable.dart';
import '../../data/models/train_run.dart';
import '../../data/realtime/train_status.dart';
import 'route_finder.dart';
import 'trip_plan.dart';

enum ServiceBlock { beforeFirst, ended, suspended, unverified }

typedef StartCheck = ({ServiceBlock? block, int? first, TripPlan? plan});

/// Validate the actual boarding points on the current Japanese service day.
/// TripPlan can also preview tomorrow's trains, which cannot start a ride now.
StartCheck checkTripStart(
  CityData city,
  RouteResult route,
  DateTime now, {
  TrainDeparture? chosen,
  bool boarded = false,
  TrainStatusSource? status,
}) {
  StartCheck stop(ServiceBlock why, [int? first]) => (block: why, first: first, plan: null);
  final minute = LineTimetable.serviceMinute(now);
  final walk = boarded || chosen != null && chosen.departMin < minute ? 0 : route.headWalkMin(city);
  final ready = now.add(Duration(minutes: walk));
  const nextDay = (24 + 4) * 60;
  final firstLeg = route.legs.first;
  for (final leg in route.legs) {
    if (status?.suspended(leg.lineId) ?? false) return stop(ServiceBlock.suspended);
  }
  final real = city.trains[firstLeg.lineId];
  if (real != null) {
    if (chosen != null &&
        (!real.runsOn(now).contains(chosen.run) ||
            chosen.dayOffsetMin != 0 ||
            (walk > 0 && chosen.departMin < minute + walk))) {
      return stop(ServiceBlock.ended);
    }
    int? first;
    final allowed = firstLeg.stationIds.toSet();
    for (final run in real.runsOn(now)) {
      final a = run.indexFrom(firstLeg.stationIds.first);
      if (a == null) continue;
      final b = run.indexFrom(firstLeg.stationIds.last, a + 1);
      if (b == null || !run.staysWithin(a, b, allowed)) continue;
      final dep = run.stops[a].departMin;
      if (first == null || dep < first) first = dep;
    }
    if (first == null) return stop(ServiceBlock.ended);
    if (minute < first) return stop(ServiceBlock.beforeFirst, first);
  }
  if (minute + walk >= nextDay) return stop(ServiceBlock.ended);
  final plan = TripPlan.build(city, route, ready, firstTrain: chosen);
  final departures = [plan.stops.first, ...plan.stops.where((s) => s.transferToLineId != null)];
  var unverified = false;
  for (final (i, leg) in route.legs.indexed) {
    if (leg.through) continue;
    final train = plan.trains[i];
    if (train != null) {
      if (train.dayOffsetMin != 0 ||
          train.departMin >= nextDay ||
          (i > 0 && train.departMin < minute + walk) ||
          (i == 0 && (train.arriveMinAt(leg.stationIds.last) ?? minute) <= minute)) {
        return stop(ServiceBlock.ended);
      }
      continue;
    }
    if (city.trains.containsKey(leg.lineId)) return stop(ServiceBlock.ended);
    final tt = city.timetables[leg.lineId];
    if (tt == null) {
      unverified = true;
      continue;
    }
    final board = minute + walk + ((departures[i].departSec - plan.initialElapsedSec + now.second) / 60).floor();
    if (board > tt.lastTrainMin) return stop(ServiceBlock.ended);
    if ((i == 0 ? minute : board) < tt.firstTrainMin) return stop(ServiceBlock.beforeFirst, tt.firstTrainMin);
  }
  if (unverified && !boarded) return stop(ServiceBlock.unverified);
  // Keep the walk in the countdown to the chosen departure, not in the
  // train clock. The first departure was selected using the platform ETA.
  final timed = walk > 0 && plan.trains.first != null
      ? TripPlan.build(city, route, now, firstTrain: plan.trains.first)
      : plan;
  return (block: null, first: null, plan: timed);
}
