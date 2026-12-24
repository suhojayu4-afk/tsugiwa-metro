import '../settings/app_look.dart';
import '../../core/localized_text.dart';
import '../my_room/sticker_mark_sheet.dart';

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../platform/jr_west_link.dart';
import '../../core/japan_time.dart';
import '../../core/pixel/pixel_ui.dart';
import '../../core/services.dart';
import '../../data/models/city.dart';
import '../../data/models/timetable.dart';
import '../../data/models/train_run.dart';
import '../../data/my_store.dart';
import '../../data/stamp_extras.dart';
import '../../l10n/app_localizations.dart';
import '../common/station_name.dart';
import '../guide/guide_data.dart';
import 'train_sheet.dart';
import 'train_text.dart';
import 'trip_controller.dart';
import 'widgets/trip_scene_view.dart';
import 'demo_ride.dart';
import 'widgets/fare_line.dart';
import 'widgets/progress_track.dart';
import 'widgets/trip_props.dart';
import 'widgets/side_train_view.dart';
import 'widgets/first_visit_welcome.dart';
import 'widgets/stamp_slam.dart';
import 'widgets/train_picker_sheet.dart';

class TripScreen extends StatefulWidget {
  const TripScreen({super.key, required this.controller});
  final TripController controller;

  @override
  State<TripScreen> createState() => _TripScreenState();
}

class _TripScreenState extends State<TripScreen> {
  StreamSubscription<TripEvent>? _sub;

  TripController get c => widget.controller;

  /// The first-visit welcome has been shown (once a trip).
  bool _welcomed = false;

  /// The opening shots of this tracking, kept while the picture is scrolled away.
  late final _shots = TrackingShotLog(onBoard: c.startedOnBoard);

  bool get _stopped => c.snapshot.atStation || c.snapshot.arrived;

  void _followShots() => _shots.follow(atStation: _stopped);

  @override
  void initState() {
    super.initState();
    _sub = c.events.listen(_onEvent);
    c.addListener(_maybeWelcome);
    c.addListener(_followShots);
    c.start();
    // The phone turning dark at dusk must not rebuild the app in mid-ride.
    AppLook.hold();
  }

  /// Arrived at a station never reached before: its welcome, once the coins
  /// and stamps (and the postcard) are in.
  void _maybeWelcome() {
    final reward = c.reward;
    if (_welcomed || reward == null || !mounted) return;
    final dest = c.plan.stops.last.stationId;
    if (!reward.stamped.contains(dest)) return;
    _welcomed = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      showFirstVisitWelcome(context, city: c.city, stationId: dest, lineId: c.plan.stops.last.lineId);
    });
  }

  @override
  void dispose() {
    AppLook.release();
    c.removeListener(_maybeWelcome);
    c.removeListener(_followShots);
    _sub?.cancel();
    c.cancel();
    c.dispose();
    super.dispose();
  }

  Future<void> _buzz() async {
    for (var i = 0; i < 3; i++) {
      await HapticFeedback.heavyImpact();
      await Future<void>.delayed(const Duration(milliseconds: 180));
    }
  }

  void _onEvent(TripEvent event) {
    if (!mounted) return;
    if (event == TripEvent.serviceEnded) {
      final navigator = Navigator.of(context);
      final screen = ModalRoute.of(context);
      final messenger = ScaffoldMessenger.of(context);
      final message = AppLocalizations.of(context).serviceEndedShort;
      if (screen != null) navigator.popUntil((route) => route == screen || route.isFirst);
      if (navigator.canPop()) navigator.pop();
      messenger.showSnackBar(SnackBar(content: Text(message)));
      return;
    }
    if (event == TripEvent.endedFromNotification) {
      Navigator.of(context).maybePop();
      return;
    }
    if (event == TripEvent.departedOnTime || event == TripEvent.missedChosenTrain) {
      final t = AppLocalizations.of(context);
      final train = c.currentTrain;
      final note = event == TripEvent.departedOnTime
          ? t.autoStartTimetable
          : t.missedChosenTrainNote(train == null ? '' : LineTimetable.clock(train.departMin));
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(duration: const Duration(seconds: 4), content: Text(note)));
      return;
    }
    final t = AppLocalizations.of(context);
    final dest = c.city.station(c.plan.stops.last.stationId).name.of(langOf(context));
    _buzz();
    // A message shown in the background keeps its full time until the app is
    // opened again: the older one must not stand under this news.
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..removeCurrentSnackBar();
    Services.melody.alert(arrived: event == TripEvent.arrived);
    if (event == TripEvent.transfer && c.transferAt != null) {
      final stop = c.plan.stops[c.transferAt!];
      final lang = langOf(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 6),
          content: Text(
            '${t.alertTransferTitle(c.city.station(stop.stationId).name.of(lang))}\n'
            '${t.alertTransferBody(c.city.line(stop.transferToLineId!).name.of(lang))}',
          ),
        ),
      );
    }
    if (event == TripEvent.approaching) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 6),
          content: Text('${t.approachingTitle(dest)}\n${t.approachingBody}'),
        ),
      );
    }
  }

  Future<void> _openTrainPicker() async {
    final cands = c.candidateTrains();
    if (cands.isEmpty) return;
    final picked = await showTrainPickerSheet(
      context,
      city: c.city,
      leg: c.plan.route.legs.first,
      jst: c.japanTime,
      candidates: cands,
      selected: c.currentTrain,
    );
    if (picked != null && mounted) c.selectTrain(picked);
  }

  Future<void> _openSyncStation() async {
    final picked = await showSyncStationSheet(
      context,
      city: c.city,
      plan: c.plan,
      currentIndex: c.snapshot.currentIndex,
    );
    if (picked != null && mounted) {
      c.syncToStation(picked.index, atStation: picked.atStation);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final lang = langOf(context);
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final s = c.snapshot;
        final plan = c.plan;
        final city = c.city;
        final cur = city.station(plan.stops[s.currentIndex].stationId);
        final next = s.nextIndex == null ? null : city.station(plan.stops[s.nextIndex!].stationId);
        final line = city.line(plan.lineAt(s.currentIndex));
        final forward = plan.route.legs.firstWhere((l) => l.lineId == line.id).forward;
        final onRoute = PixelColors.onRoute(line.color);
        final hm = DateFormat.Hm();

        return Scaffold(
          body: PixelBackground(
            child: SafeArea(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                children: [
                  Row(
                    children: [
                      PixelButton(
                        color: PixelColors.card,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        onPressed: () => Navigator.pop(context),
                        child: PixelText('×', size: 22),
                      ),
                      const SizedBox(width: 12),
                      // The line, and which way: two lines, so a long name is not cut.
                      Expanded(
                        child: PixelBox(
                          color: line.color,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              PixelText(line.name.of(lang), size: 17, color: onRoute, maxLines: 1),
                              PixelText(line.directionName(forward).of(lang), size: 13, color: onRoute, maxLines: 1),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  // At a station its のりば scene; on the way, the view from the cab.
                  // The GPS state sits on the picture.
                  TripSceneView(
                    city: city,
                    status: _GpsChip(state: c.gpsState, demo: c.demo),
                    destination: city.station(plan.stops.last.stationId).name.ja,
                    stationId: plan.stops[s.currentIndex].stationId,
                    lineId: line.id,
                    atStation: _stopped,
                    shotLog: _shots,
                    theme: sceneryFor(city.id, line.id, s.currentIndex),
                    electric: lineElectric(line.id),
                    underground: sideTrainUnderground(plan, s),
                    lineColor: line.color,
                  ),
                  const SizedBox(height: 12),
                  if (c.demo) ...[
                    PixelText(demoRideNote.of(lang), size: 13, color: PixelColors.caption),
                    const SizedBox(height: 12),
                  ],
                  if (s.arrived)
                    _ArrivedCard(
                      stationName: cur.name.of(langOf(context)),
                      reward: c.reward,
                      city: city,
                      fromId: c.plan.stops.first.stationId,
                      toId: c.plan.stops.last.stationId,
                      demo: c.demo,
                    )
                  else if (c.waitingToBoard)
                    _WaitingPlatformCard(
                      controller: c,
                      lineColor: line.color,
                      onBoard: c.boardNow,
                      onShowStops: (train) => showTrainSheet(context, city, plan.lineAt(s.currentIndex), train.run),
                      onSwitchTrain: c.canSwitchTrain ? _openTrainPicker : null,
                      onSyncStation: _openSyncStation,
                    )
                  else ...[
                    // Started away from the station: how far, and whether the train can be caught.
                    if (c.approaching) ...[_ToStationCard(controller: c), const SizedBox(height: 12)],
                    // Everything about the ride at a glance: where the train is, the next
                    // stop and how soon, then the stops left, the arrival and how long.
                    PixelBox(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (!c.approaching) ...[
                            Row(
                              children: [
                                PixelText(t.nowLabel, size: 13, color: PixelColors.caption),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: PixelText(
                                    s.atStation
                                        ? cur.name.of(lang)
                                        : t.betweenStations(cur.name.of(lang), next!.name.of(lang)),
                                    size: 17,
                                    maxLines: 1,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                          ],
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    PixelText(t.nextLabel, size: 14, color: line.color),
                                    StationName(station: next!, size: 40),
                                    if (c.toNextM case final m?)
                                      Row(
                                        children: [
                                          Icon(Icons.near_me_rounded, size: 14, color: line.color),
                                          const SizedBox(width: 4),
                                          PixelText(distanceText(m), size: 14, color: PixelColors.caption),
                                        ],
                                      ),
                                  ],
                                ),
                              ),
                              // How soon the next stop comes.
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  PixelText(t.toNextLabel, size: 12, color: PixelColors.caption),
                                  PixelText(
                                    _minutesText(t, plan.stops[s.nextIndex!].arriveSec - s.elapsedSec),
                                    size: 32,
                                    color: line.color,
                                  ),
                                ],
                              ),
                            ],
                          ),
                          // Always-visible train & tracking mode bar (both waiting and running).
                          if (!c.approaching) ...[
                            const SizedBox(height: 10),
                            _TrainStatusStrip(
                              controller: c,
                              lineColor: line.color,
                              onShowStops: (train) =>
                                  showTrainSheet(context, city, plan.lineAt(s.currentIndex), train.run),
                              onSwitchTrain: c.canSwitchTrain ? _openTrainPicker : null,
                              onSyncStation: _openSyncStation,
                            ),
                          ],
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Container(height: 2, color: PixelColors.soft),
                          ),
                          Row(
                            children: [
                              Expanded(
                                child: _Mini(label: t.remainingLabel, value: t.stopCount(s.remainingStops)),
                              ),
                              Expanded(
                                child: _Mini(label: t.etaLabel, value: hm.format(_japanClock(s.eta))),
                              ),
                              Expanded(
                                child: _Mini(
                                  label: t.arriveInLabel,
                                  value: _minutesText(t, plan.totalSec - s.elapsedSec),
                                  color: line.color,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          ProgressTrack(
                            plan: plan,
                            progress: s.progress,
                            moving: !s.atStation && !s.arrived,
                            lineColorOf: (id) => city.line(id).color,
                            nameOf: (i) => city.station(plan.stops[i].stationId).name.of(lang),
                            electric: lineElectric(line.id),
                            express: lineExpress(line.id),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  // The fare to the destination, when the city has fare tables.
                  FareLine(city: city, route: plan.route, size: 13, boxed: true),
                  const SizedBox(height: 16),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      PixelText(t.stopsTitle, size: 15),
                      const SizedBox(width: 8),
                      Expanded(
                        child: PixelText(
                          c.waitingToBoard
                              ? t.countdownPausedNote
                              : plan.timetabled
                              ? t.realTimesNote
                              : t.estimateNote,
                          size: 11,
                          color: PixelColors.caption,
                          maxLines: 2,
                        ),
                      ),
                      if (!s.arrived) ...[
                        const SizedBox(width: 8),
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _openSyncStation,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                            decoration: BoxDecoration(
                              color: PixelColors.card,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: PixelColors.line, width: 1.5),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.my_location_rounded, size: 13, color: line.color),
                                const SizedBox(width: 4),
                                PixelText(t.syncStationButton, size: 12, color: PixelColors.ink),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 8),
                  PixelBox(
                    child: Column(
                      children: [
                        for (var i = s.currentIndex; i < plan.stops.length; i++) ...[
                          if (i > s.currentIndex && plan.stops[i].skippedBefore > 0)
                            _SkippedStopsRow(
                              count: plan.stops[i].skippedBefore,
                              color: city.line(plan.stops[i].lineId).color,
                            ),
                          _StopRow(
                            time: hm.format(
                              _japanClock(
                                c.now.add(
                                  Duration(
                                    // Waiting here: when the train leaves.
                                    seconds:
                                        (i == s.currentIndex && s.atStation
                                            ? plan.stops[i].departSec
                                            : plan.stops[i].arriveSec) -
                                        s.elapsedSec,
                                  ),
                                ),
                              ),
                            ),
                            name: city.station(plan.stops[i].stationId).name.ja,
                            sub: lang == 'ja' ? '' : city.station(plan.stops[i].stationId).name.of(lang),
                            color: city.line(plan.stops[i].lineId).color,
                            nextColor: i < plan.lastIndex ? city.line(plan.lineAt(i)).color : null,
                            isCurrent: i == s.currentIndex,
                            isLast: i == plan.lastIndex,
                            transferNote: plan.stops[i].transferToLineId == null
                                ? null
                                : plan.stops[i].through
                                ? t.throughHere(city.line(plan.stops[i].transferToLineId!).name.of(lang))
                                : plan.stops[i].walkToStationId != null
                                ? t.transferWalkTo(
                                    city.station(plan.stops[i].walkToStationId!).name.of(lang),
                                    city.line(plan.stops[i].transferToLineId!).name.of(lang),
                                  )
                                : t.transferHere(city.line(plan.stops[i].transferToLineId!).name.of(lang)),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (kDebugMode) ...[
                    const SizedBox(height: 20),
                    PixelText(t.testSpeed, size: 14, color: PixelColors.caption),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        for (final v in const [1.0, 10.0, 60.0])
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: PixelButton(
                                expand: true,
                                color: c.speed == v ? PixelColors.accent : PixelColors.card,
                                padding: const EdgeInsets.symmetric(vertical: 6),
                                onPressed: () => c.setSpeed(v),
                                child: PixelText('×${v.toInt()}', size: 16),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 16),
                  PixelButton(
                    expand: true,
                    color: s.arrived ? PixelColors.accent : PixelColors.card,
                    onPressed: () => Navigator.pop(context),
                    child: PixelText(s.arrived ? t.backHome : t.endTrip, size: 20),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// 350m, 1.2km.
/// 850m, 5.2km, and far away just whole kilometres (8,124km).
String distanceText(double m) {
  if (m < 1000) return '${(m / 10).round() * 10}m';
  if (m < 100000) return '${(m / 1000).toStringAsFixed(1)}km';
  final km = (m / 1000).round().toString();
  return '${km.replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',')}km';
}

/// On the way to the first station, in three bands: how far (and the walk),
/// when the train leaves (and whether there is time), where to board.
class _ToStationCard extends StatelessWidget {
  const _ToStationCard({required this.controller});
  final TripController controller;

  static const _good = Color(0xFF3FA66B);

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final t = AppLocalizations.of(context);
    final lang = langOf(context);
    final plan = c.plan;
    final city = c.city;
    final first = plan.stops.first;
    final line = city.line(plan.lineAt(0));
    final forward = plan.route.legs.first.forward;
    final train = plan.trainLeaving(0);
    final timed = train != null || first.departSec > 0;
    final walk = c.walkMin;
    final left = (c.expectedDeparture.difference(c.now).inSeconds / 60).floor();
    final spare = walk == null ? null : left - walk;
    final divider = Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Container(height: 2, color: PixelColors.soft),
    );

    final Widget when;
    if (city.externalTimetable) {
      when = const JrWestLink();
    } else if (!timed) {
      when = PixelText(t.trainsEvery(city.timetables[line.id]?.headwayMinAt(japanNow()) ?? 5), size: 18);
    } else if (left < 0) {
      when = PixelText(t.toStationMissed, size: 15, color: PixelColors.danger);
    } else {
      final clock = DateFormat.Hm().format(_japanClock(c.expectedDeparture));
      when = Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PixelText(t.departLabel, size: 13, color: PixelColors.caption),
              PixelText(clock, size: 30, color: line.color),
            ],
          ),
          const SizedBox(width: 14),
          Padding(padding: const EdgeInsets.only(bottom: 4), child: PixelText(t.minutesLater(left), size: 18)),
          const Spacer(),
          if (spare != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: _Pill(
                text: spare >= 0 ? t.toStationSpare(spare) : t.toStationHurry,
                color: spare >= 2 ? _good : PixelColors.danger,
              ),
            ),
        ],
      );
    }

    return PixelBox(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // How far.
          Row(
            children: [
              Icon(Icons.directions_walk_rounded, color: line.color, size: 24),
              const SizedBox(width: 6),
              Expanded(
                child: PixelText(t.toStationTitle(city.station(first.stationId).name.of(lang)), size: 20, maxLines: 1),
              ),
              if (c.toStationM case final m?) PixelText(distanceText(m), size: 24),
            ],
          ),
          if (walk != null)
            Padding(
              padding: const EdgeInsets.only(left: 30, top: 2),
              child: PixelText(t.walkAbout(walk), size: 14, color: PixelColors.caption),
            ),
          divider,
          // When.
          when,
          divider,
          // Where to board, and which train.
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 64, child: PixelText(t.boardLabel, size: 13, color: PixelColors.caption)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        PixelSquare(color: line.color, size: 12),
                        const SizedBox(width: 6),
                        Expanded(child: PixelText(line.name.of(lang), size: 15, maxLines: 1)),
                      ],
                    ),
                    PixelText(line.directionName(forward).of(lang), size: 13, color: PixelColors.caption, maxLines: 1),
                    if (train != null)
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => showTrainSheet(context, city, line.id, train.run),
                        child: Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Row(
                            children: [
                              Flexible(
                                child: PixelText(
                                  trainText(t, city, train, lang),
                                  size: 13,
                                  color: line.color,
                                  maxLines: 1,
                                ),
                              ),
                              Icon(Icons.chevron_right_rounded, size: 18, color: line.color),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          PixelButton(
            expand: true,
            color: PixelColors.soft,
            padding: const EdgeInsets.symmetric(vertical: 8),
            onPressed: c.reachedStation,
            child: PixelText(t.toStationHere, size: 16),
          ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.text, required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(10)),
    child: PixelText(text, size: 13, color: PixelColors.card),
  );
}

class _GpsChip extends StatelessWidget {
  const _GpsChip({required this.state, this.demo = false});
  final GpsState state;
  final bool demo;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final (icon, text) = switch (state) {
      _ when demo => (Icons.play_circle_outline_rounded, demoRideTitle.of(langOf(context))),
      GpsState.corrected => (Icons.gps_fixed, t.gpsCorrected),
      GpsState.underground => (Icons.subway_outlined, t.gpsUnderground),
      GpsState.waiting => (Icons.schedule, t.gpsWaiting),
      GpsState.off => (Icons.location_off_outlined, t.gpsOff),
    };
    return PixelBox(
      color: PixelColors.soft,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: PixelColors.ink),
          const SizedBox(width: 6),
          PixelText(text, size: 14),
        ],
      ),
    );
  }
}

/// "N min" for [sec] seconds from now, or "arriving" when under half a minute.
String _minutesText(AppLocalizations t, int sec) =>
    sec < 30 ? t.arrivingSoon : t.minutesShort(math.max(1, (sec / 60).ceil()));

/// One of the three small figures in the ride card: a label over a value.
class _Mini extends StatelessWidget {
  const _Mini({required this.label, required this.value, this.color});
  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      PixelText(label, size: 12, color: PixelColors.caption, maxLines: 1),
      const SizedBox(height: 2),
      PixelText(value, size: 20, color: color, maxLines: 1),
    ],
  );
}

/// Waiting on the departure platform before boarding: arrival countdown is
/// paused until the user taps "I'm on board" or GPS detects departure.
class _WaitingPlatformCard extends StatelessWidget {
  const _WaitingPlatformCard({
    required this.controller,
    required this.lineColor,
    required this.onBoard,
    required this.onShowStops,
    required this.onSwitchTrain,
    required this.onSyncStation,
  });

  final TripController controller;
  final Color lineColor;
  final VoidCallback onBoard;
  final ValueChanged<TrainDeparture> onShowStops;
  final VoidCallback? onSwitchTrain;
  final VoidCallback onSyncStation;

  static const _amber = Color(0xFFD9821E);

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final t = AppLocalizations.of(context);
    final lang = langOf(context);
    final plan = c.plan;
    final city = c.city;
    final origin = city.station(plan.stops.first.stationId);
    final dest = city.station(plan.stops.last.stationId);
    final line = city.line(plan.lineAt(0));
    final hm = DateFormat.Hm();
    final onRoute = PixelColors.onRoute(lineColor);
    final rideMin = math.max(1, (plan.rideSec / 60).ceil());
    // An early boarding tap cannot move a chosen departure forward.
    final start = c.trainChosen ? c.expectedDeparture : c.now;
    final arrival = hm.format(_japanClock(start.add(Duration(seconds: plan.rideSec))));
    final autoDetect = !c.farAway && (c.gpsState == GpsState.corrected || c.gpsState == GpsState.waiting);
    final headway = c.currentTrain == null && !city.externalTimetable
        ? city.timetables[line.id]?.headwayMinAt(c.japanTime)
        : null;

    return PixelBox(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: _amber.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: _amber.withValues(alpha: 0.5)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.hourglass_top_rounded, size: 13, color: _amber),
                    const SizedBox(width: 4),
                    PixelText(t.waitingAtPlatformBadge, size: 12, color: _amber, bold: true),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: PixelText(
                  c.trainChosen
                      ? t.waitingChosenTrainHint
                      : autoDetect
                      ? t.waitingAutoDetectHint
                      : t.waitingManualHint,
                  size: 11,
                  color: PixelColors.caption,
                  maxLines: 2,
                  align: TextAlign.right,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    PixelText(t.from, size: 12, color: lineColor),
                    StationName(station: origin, size: 34),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    PixelText(t.destinationLabel, size: 11, color: PixelColors.caption),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.arrow_forward_rounded, size: 14, color: lineColor),
                        const SizedBox(width: 3),
                        Flexible(child: PixelText(dest.name.of(lang), size: 17, bold: true, align: TextAlign.end)),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (c.currentTrain != null)
            _TrainStatusStrip(
              controller: c,
              lineColor: lineColor,
              onShowStops: onShowStops,
              onSwitchTrain: onSwitchTrain,
              onSyncStation: onSyncStation,
            )
          else
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: PixelColors.background,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: PixelColors.line, width: 1.2),
              ),
              child: Row(
                children: [
                  Icon(Icons.pause_circle_outline_rounded, size: 16, color: _amber),
                  const SizedBox(width: 7),
                  Expanded(
                    child: PixelText(
                      headway != null ? '${t.trainsEvery(headway)} · ${t.countdownPausedNote}' : t.countdownPausedNote,
                      size: 12,
                      color: PixelColors.caption,
                      maxLines: 2,
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          // Primary CTA: tap the moment you step onto the train to start the
          // departure animation and live arrival countdown.
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onBoard,
            child: Container(
              height: 50,
              decoration: BoxDecoration(
                color: lineColor,
                borderRadius: BorderRadius.circular(14),
                boxShadow: [
                  BoxShadow(color: lineColor.withValues(alpha: 0.32), blurRadius: 10, offset: const Offset(0, 3)),
                ],
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.train_rounded, size: 21, color: onRoute),
                  const SizedBox(width: 8),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: PixelText(t.boardNowButton, size: 19, color: onRoute, bold: true),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Container(height: 2, color: PixelColors.soft),
          ),
          Row(
            children: [
              Expanded(
                child: _Mini(label: t.rideTimeLabel, value: t.minutesShort(rideMin), color: lineColor),
              ),
              Expanded(
                child: _Mini(label: t.remainingLabel, value: t.stopCount(plan.lastIndex)),
              ),
              Expanded(
                child: _Mini(label: c.trainChosen ? t.etaLabel : t.ifDepartNowLabel, value: arrival),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ProgressTrack(
            plan: plan,
            progress: 0,
            moving: false,
            lineColorOf: (id) => city.line(id).color,
            nameOf: (i) => city.station(plan.stops[i].stationId).name.of(lang),
            electric: lineElectric(line.id),
            express: lineExpress(line.id),
          ),
        ],
      ),
    );
  }
}

/// Always-visible strip inside the ride card showing the ridden train (kind
/// badge, destination, departure time, live delay / GPS-matched status) and
/// quick buttons to switch trains or resync the current stop.
class _TrainStatusStrip extends StatelessWidget {
  const _TrainStatusStrip({
    required this.controller,
    required this.lineColor,
    required this.onShowStops,
    required this.onSwitchTrain,
    required this.onSyncStation,
  });

  final TripController controller;
  final Color lineColor;
  final ValueChanged<TrainDeparture> onShowStops;
  final VoidCallback? onSwitchTrain;
  final VoidCallback onSyncStation;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final s = c.snapshot;
    final t = AppLocalizations.of(context);
    final lang = langOf(context);
    final train = c.currentTrain;

    if (train == null) {
      final modeText = c.gpsState == GpsState.corrected ? t.gpsCorrected : t.estimateModeChip;
      return Container(
        padding: const EdgeInsets.fromLTRB(10, 7, 8, 7),
        decoration: BoxDecoration(
          color: PixelColors.background,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: PixelColors.line, width: 1.2),
        ),
        child: Row(
          children: [
            Icon(
              c.gpsState == GpsState.corrected ? Icons.gps_fixed_rounded : Icons.schedule_rounded,
              size: 15,
              color: c.gpsState == GpsState.corrected ? const Color(0xFF3FA66B) : PixelColors.muted,
            ),
            const SizedBox(width: 7),
            Expanded(child: PixelText(modeText, size: 13, color: PixelColors.caption, maxLines: 1)),
            const SizedBox(width: 6),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onSyncStation,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: PixelColors.card,
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(color: lineColor.withValues(alpha: 0.5)),
                ),
                child: PixelText(t.syncStationButton, size: 12, color: lineColor),
              ),
            ),
          ],
        ),
      );
    }

    final departLeft = c.waitingToBoard
        ? c.expectedDeparture.difference(c.now).inSeconds
        : c.plan.stops[s.currentIndex].departSec - s.elapsedSec;
    final waitingHere = (c.waitingToBoard || s.atStation) && departLeft >= 30;
    final depClock = LineTimetable.clock(train.departMin + c.delayMin);
    final subLine = waitingHere ? t.departsIn(depClock, (departLeft / 60).ceil()) : '${t.departLabel} $depClock';

    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
      decoration: BoxDecoration(
        color: lineColor.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: lineColor.withValues(alpha: 0.35), width: 1.5),
      ),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onShowStops(train),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      TrainKindBadge(run: train.run, lineColor: lineColor),
                      const SizedBox(width: 6),
                      Expanded(
                        child: PixelText(
                          t.boardBound(trainToText(c.city, train.run, lang)),
                          size: 15,
                          bold: true,
                          maxLines: 1,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      PixelText(subLine, size: 12, color: PixelColors.caption),
                      if (c.delayMin > 0)
                        _TinyBadge(text: t.delayMin(c.delayMin), color: PixelColors.danger)
                      else if (c.hasLiveTrainData)
                        _TinyBadge(text: t.onTime, color: const Color(0xFF3FA66B)),
                      if (c.autoMatchedTrain) _TinyBadge(text: t.gpsMatchedTrain, color: const Color(0xFF2874C8)),
                      if (c.plan.skippedStopCount > 0)
                        _TinyBadge(text: t.passingStopsNote(c.plan.skippedStopCount), color: PixelColors.muted),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (onSwitchTrain != null) ...[
            const SizedBox(width: 8),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onSwitchTrain,
              child: Container(
                constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: PixelColors.card,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: lineColor.withValues(alpha: 0.55)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    PixelText(t.switchTrainButton, size: 12, color: PixelColors.ink, bold: true),
                    const SizedBox(width: 3),
                    Icon(Icons.swap_horiz_rounded, size: 14, color: lineColor),
                  ],
                ),
              ),
            ),
          ] else
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onShowStops(train),
              child: Icon(Icons.chevron_right_rounded, size: 20, color: PixelColors.muted),
            ),
        ],
      ),
    );
  }
}

class _TinyBadge extends StatelessWidget {
  const _TinyBadge({required this.text, required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(4)),
    child: PixelText(text, size: 10, color: PixelColors.card),
  );
}

/// Compact indicator between two express stops showing how many stations are passed through.
class _SkippedStopsRow extends StatelessWidget {
  const _SkippedStopsRow({required this.count, required this.color});
  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    const railX = _StopRow._timeW + _StopRow._railW / 2 - 1.5;
    return SizedBox(
      height: 22,
      child: Stack(
        children: [
          Positioned(
            left: railX,
            top: 0,
            bottom: 0,
            width: 3,
            child: ColoredBox(color: color.withValues(alpha: 0.45)),
          ),
          Positioned(
            left: _StopRow._timeW + _StopRow._railW + 10,
            top: 2,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
              decoration: BoxDecoration(
                color: PixelColors.background,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: PixelColors.line),
              ),
              child: PixelText(t.passingStopsNote(count), size: 11, color: PixelColors.caption),
            ),
          ),
        ],
      ),
    );
  }
}

class _StopRow extends StatelessWidget {
  const _StopRow({
    required this.time,
    required this.name,
    required this.sub,
    required this.color,
    required this.isCurrent,
    required this.isLast,
    this.nextColor,
    this.transferNote,
  });

  final String time;
  final String name;
  final String sub;

  /// Line arriving here, and the one leaving (null at the last stop).
  final Color color;
  final Color? nextColor;
  final bool isCurrent;
  final bool isLast;
  final String? transferNote;

  static const _head = 34.0;
  static const _timeW = 52.0;
  static const _railW = 28.0;

  @override
  Widget build(BuildContext context) {
    final strong = isCurrent || isLast;
    final dot = strong ? 14.0 : 11.0;
    final railX = _timeW + _railW / 2 - 1.5;
    return Stack(
      children: [
        // The line through the stops: in from above, out below.
        if (!isCurrent)
          Positioned(
            left: railX,
            top: 0,
            height: _head / 2,
            width: 3,
            child: ColoredBox(color: color),
          ),
        if (nextColor != null)
          Positioned(
            left: railX,
            top: _head / 2,
            bottom: 0,
            width: 3,
            child: ColoredBox(color: nextColor!),
          ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: _head,
              child: Row(
                children: [
                  SizedBox(
                    width: _timeW,
                    child: PixelText(time, size: 15, color: strong ? PixelColors.ink : PixelColors.caption),
                  ),
                  SizedBox(
                    width: _railW,
                    child: Center(
                      child: Container(
                        width: dot,
                        height: dot,
                        decoration: BoxDecoration(
                          color: isCurrent ? color : PixelColors.card,
                          border: Border.all(color: isLast ? (nextColor ?? color) : color, width: 3),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Flexible(child: PixelText(name, size: strong ? 19 : 16, maxLines: 1)),
                        if (sub.isNotEmpty && sub != name) ...[
                          const SizedBox(width: 8),
                          Flexible(child: PixelText(sub, size: 13, color: PixelColors.caption, maxLines: 1)),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (transferNote != null)
              Padding(
                padding: const EdgeInsets.only(left: _timeW + _railW + 10, bottom: 8),
                child: PixelText(transferNote!, size: 13, color: nextColor ?? color),
              ),
          ],
        ),
      ],
    );
  }
}

const _stickerLabel = LocalizedText({
  'ja': '乗った駅・降りた駅にステッカー',
  'ko': '탄 역·내린 역에 스티커 붙이기',
  'en': 'Sticker where you got on and off',
});

class _ArrivedCard extends StatelessWidget {
  const _ArrivedCard({
    required this.stationName,
    required this.city,
    required this.fromId,
    required this.toId,
    this.reward,
    this.demo = false,
  });

  /// 体験乗車: nothing to keep, so no sticker to stick.
  final bool demo;
  final String stationName;
  final String fromId;
  final String toId;
  final CityData city;
  final TripReward? reward;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return PixelBox(
      color: PixelColors.celebrate,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PixelText(t.arrivedTitle, size: 32),
          const SizedBox(height: 8),
          PixelText(t.arrivedBody(stationName), size: 17),
          if (reward != null && reward!.total > 0) ...[
            const SizedBox(height: 10),
            PixelText(t.myCoinsEarned(reward!.total), size: 22, bold: true, color: const Color(0xFFB7791F)),
            if (reward!.starter > 0)
              PixelText(t.myStarterBonus(reward!.starter), size: 13, color: const Color(0xFFB7791F)),
            if (reward!.limited) PixelText(t.myCoinsLimited, size: 12, color: PixelColors.caption),
          ],
          if (reward != null && !reward!.confirmed) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: PixelColors.card,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: PixelColors.line),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.gps_off_rounded, size: 16, color: PixelColors.muted),
                  const SizedBox(width: 8),
                  Expanded(child: PixelText(t.stampUnconfirmedNote, size: 12, color: PixelColors.caption, maxLines: 3)),
                ],
              ),
            ),
          ],
          if (reward != null && reward!.stamped.isNotEmpty) ...[
            PixelText(t.arrivedStamps(reward!.stamped.length), size: 17, color: const Color(0xFFB7791F)),
            const SizedBox(height: 10),
            StampSlam(
              stamps: [
                for (final id in reward!.stamped)
                  (name: city.station(id).name.of('ja'), color: city.line(city.station(id).lines.first).color),
              ],
            ),
          ],
          // 季節スタンプ on stations already in the book.
          if (reward != null && reward!.seasonStamped.isNotEmpty && reward!.season != null) ...[
            const SizedBox(height: 8),
            PixelText(
              '${reward!.season!.emoji} ${_arrivedSeason.of(langOf(context)).replaceAll('{s}', reward!.season!.name.of(langOf(context))).replaceAll('{n}', '${reward!.seasonStamped.length}')}'
              '${reward!.seasonCoins > 0 ? '  +${reward!.seasonCoins}' : ''}',
              size: 15,
              color: reward!.season!.color,
              maxLines: 2,
            ),
          ],
          // 常連: a new level at the station got on or off at.
          if (reward != null)
            for (final up in reward!.regularUps)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: PixelText(
                  '◆ ${_arrivedRegular.of(langOf(context)).replaceAll('{st}', city.station(up.station).name.of(langOf(context))).replaceAll('{lv}', Regulars.names[up.level - 1].of(langOf(context)))}  +${up.coins}',
                  size: 16,
                  bold: true,
                  color: Regulars.colors[up.level - 1],
                  maxLines: 2,
                ),
              ),
          if (reward != null && reward!.completedCourses.isNotEmpty)
            FutureBuilder<GuideData>(
              future: GuideData.load(city.id),
              builder: (context, snap) {
                final courses = snap.data?.courses ?? const <GuideCourse>[];
                final lang = langOf(context);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final key in reward!.completedCourses)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: PixelText(
                          t.arrivedCourseDone(
                            courses.where((c) => '${city.id}.${c.id}' == key).firstOrNull?.name.of(lang) ?? key,
                            MyStore.courseCoins,
                          ),
                          size: 17,
                          color: const Color(0xFFB7791F),
                        ),
                      ),
                  ],
                );
              },
            ),
          for (final id in reward?.completedLines ?? const <String>[])
            if (Services.my.rewardFor(id) case final item?)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: PixelText(
                  t.arrivedLineDone(city.line(id).name.of(langOf(context)), item.name.of(langOf(context))),
                  size: 17,
                  color: const Color(0xFFB7791F),
                ),
              ),
          if (!demo) ...[
            const SizedBox(height: 12),
            // Stick a sticker on where you got on and off: it shows on the route map.
            GestureDetector(
              onTap: () => showModalBottomSheet<void>(
                context: context,
                showDragHandle: true,
                backgroundColor: PixelColors.card,
                builder: (_) => StickerMarkSheet(city: city, stationIds: [fromId, toId]),
              ),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                decoration: BoxDecoration(color: PixelColors.card, borderRadius: BorderRadius.circular(12)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Image.asset(
                      'assets/art/stickers/sakura.png',
                      width: 22,
                      height: 22,
                      filterQuality: FilterQuality.none,
                    ),
                    const SizedBox(width: 8),
                    PixelText(_stickerLabel.of(langOf(context)), size: 15),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Clock times are shown in Japan time, whatever time zone the phone is in.
DateTime _japanClock(DateTime t) => t.toUtc().add(const Duration(hours: 9));

const _arrivedSeason = LocalizedText({
  'ja': '{s}のスタンプ {n}駅',
  'ko': '{s} 스탬프 {n}개 역',
  'en': '{s} stamps at {n} stations',
});
const _arrivedRegular = LocalizedText({
  'ja': '{st}の「{lv}」になりました！',
  'ko': '{st}의 「{lv}」이(가) 되었어요!',
  'en': 'You are now a “{lv}” at {st}!',
});
