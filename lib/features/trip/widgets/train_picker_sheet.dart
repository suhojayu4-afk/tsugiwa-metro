import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../app.dart';
import '../../../core/pixel/pixel_ui.dart';
import '../../../core/services.dart';
import '../../../data/models/city.dart';
import '../../../data/models/timetable.dart';
import '../../../data/models/train_run.dart';
import '../../../l10n/app_localizations.dart';
import '../route_finder.dart';
import '../train_sheet.dart';
import '../train_text.dart';
import '../trip_plan.dart';

/// Compact Japanese station-board style badge for train kind (각역정차 / 급행 / 쾌속 / 특급).
class TrainKindBadge extends StatelessWidget {
  const TrainKindBadge({super.key, required this.run, required this.lineColor, this.size = 12});

  final TrainRun run;
  final Color lineColor;
  final double size;

  @override
  Widget build(BuildContext context) {
    final lang = langOf(context);
    final label = trainKindText(run, lang);
    if (label.isEmpty) return const SizedBox.shrink();
    final bg = trainKindColor(run, lineColor);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(5)),
      child: PixelText(
        label,
        size: size,
        color: PixelColors.onRoute(bg),
        bold: true,
        maxLines: 1,
      ),
    );
  }
}

/// Modal bottom sheet letting the user pick a real train (already departed or upcoming).
Future<TrainDeparture?> showTrainPickerSheet(
  BuildContext context, {
  required CityData city,
  required RouteLeg leg,
  required DateTime jst,
  required List<TrainDeparture> candidates,
  TrainDeparture? selected,
  TrainDeparture? suggested,
  String? title,
  String? hint,
}) => showModalBottomSheet<TrainDeparture>(
  context: context,
  isScrollControlled: true,
  backgroundColor: PixelColors.card,
  showDragHandle: true,
  builder: (_) => DraggableScrollableSheet(
    expand: false,
    initialChildSize: 0.62,
    maxChildSize: 0.9,
    builder: (context, scroll) => _TrainPickerBody(
      city: city,
      leg: leg,
      jst: jst,
      candidates: candidates,
      selected: selected,
      suggested: suggested,
      title: title,
      hint: hint,
      scroll: scroll,
    ),
  ),
);

class _TrainPickerBody extends StatelessWidget {
  const _TrainPickerBody({
    required this.city,
    required this.leg,
    required this.jst,
    required this.candidates,
    required this.selected,
    required this.scroll,
    this.suggested,
    this.title,
    this.hint,
  });

  final CityData city;
  final RouteLeg leg;
  final DateTime jst;
  final List<TrainDeparture> candidates;
  final TrainDeparture? selected;
  final ScrollController scroll;

  /// The first train the user can still reach: marked, and picked with one tap.
  final TrainDeparture? suggested;
  final String? title;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final lang = langOf(context);
    final line = city.line(leg.lineId);
    // Keep route colours on the outline, with darker type on bright lines.
    final emphasis = Color.lerp(line.color, PixelColors.ink, 0.48)!;
    final running = PixelColors.dark ? const Color(0xFF78D8A1) : const Color(0xFF216B45);
    final nowMin = LineTimetable.serviceMinute(jst);
    int departure(TrainDeparture d) => d.departMin + Services.liveTrains.delayOf(leg.lineId, d.run.no);
    final ordered = [...candidates]..sort((a, b) {
      final byTime = departure(a).compareTo(departure(b));
      return byTime != 0 ? byTime : a.departMin.compareTo(b.departMin);
    });
    final recent = ordered.where((d) => departure(d) < nowMin).toList();
    final upcoming = ordered.where((d) => departure(d) >= nowMin).toList();
    final legIndex = {for (final (i, id) in leg.stationIds.indexed) id: i};

    Widget buildRow(TrainDeparture d, {required bool departed}) {
      final isSuggested = suggested?.key == d.key;
      final isSelected = selected?.key == d.key || isSuggested;
      final delay = Services.liveTrains.delayOf(leg.lineId, d.run.no);
      final live = Services.liveTrains.train(leg.lineId, d.run.no);
      final arrMin = d.arriveMinAt(leg.stationIds.last);
      final depClock = LineTimetable.clock(d.departMin + delay);
      final arrClock = arrMin == null ? null : LineTimetable.clock(arrMin + delay);
      final endAt = d.run.indexFrom(leg.stationIds.last, d.fromIndex + 1);
      final actualStops = endAt == null ? leg.stopCount : endAt - d.fromIndex;
      final skipped = math.max(0, (legIndex[leg.stationIds.last] ?? leg.stopCount) - actualStops);
      final diffMin = (d.departMin + delay) - nowMin;
      final remainMin = arrMin == null ? null : math.max(1, (arrMin + delay) - nowMin);
      final timingText = departed
          ? (diffMin >= 0 ? t.departedJustNow : t.departedAgo(-diffMin))
          : (diffMin <= 0 ? t.boardSoon : t.minutesLater(diffMin));

      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => Navigator.of(context).pop(d),
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
            decoration: BoxDecoration(
              color: isSelected ? line.color.withValues(alpha: 0.1) : PixelColors.background,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: isSelected ? line.color : PixelColors.line, width: isSelected ? 2 : 1.5),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          TrainKindBadge(run: d.run, lineColor: line.color),
                          if (isSuggested) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: PixelColors.card,
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(color: line.color, width: 1.5),
                              ),
                              child: PixelText(t.pickTrainSuggested, size: 11, color: emphasis, bold: true),
                            ),
                          ],
                          PixelText(t.boardBound(trainToText(city, d.run, lang)), size: 16, bold: isSelected),
                          if (skipped > 0) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                              decoration: BoxDecoration(
                                color: PixelColors.soft,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: PixelText(t.passingStopsNote(skipped), size: 11, color: PixelColors.caption),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 5),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          PixelText(
                            arrClock != null ? '$depClock → $arrClock' : depClock,
                            size: 15,
                            bold: true,
                            color: isSelected ? emphasis : PixelColors.ink,
                          ),
                          PixelText(timingText, size: 13, color: departed ? running : PixelColors.caption),
                          if (delay > 0) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                              decoration: BoxDecoration(
                                color: PixelColors.danger,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: PixelText(t.delayMin(delay), size: 11, color: PixelColors.card),
                            ),
                          ] else if (live != null) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                              decoration: BoxDecoration(
                                color: const Color(0xFF3FA66B),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: PixelText(t.onTime, size: 11, color: PixelColors.card),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (remainMin != null) PixelText(t.minutesShort(remainMin), size: 16, bold: true, color: emphasis),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => showTrainSheet(context, city, leg.lineId, d.run),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                            child: Center(
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                                decoration: BoxDecoration(
                                  color: PixelColors.card,
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(color: PixelColors.line),
                                ),
                                child: PixelText(t.viewStopsButton, size: 12, color: PixelColors.caption),
                              ),
                            ),
                          ),
                        ),
                        if (isSelected) ...[
                          const SizedBox(width: 6),
                          Icon(Icons.check_circle_rounded, size: 20, color: line.color),
                        ],
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }

    return ListView(
      controller: scroll,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
      children: [
        Row(
          children: [
            PixelSquare(color: line.color, size: 14),
            const SizedBox(width: 8),
            Expanded(child: PixelText(title ?? t.pickTrainTitle, size: 20, bold: true)),
          ],
        ),
        const SizedBox(height: 4),
        PixelText(hint ?? t.pickTrainHint, size: 13, color: PixelColors.caption),
        const SizedBox(height: 14),
        for (final departed in (suggested == null ? const [true, false] : const [false, true]))
          if ((departed ? recent : upcoming).isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: PixelText(
                departed ? t.alreadyBoardedSection : t.upcomingTrainsSection,
                size: 13,
                color: departed ? running : PixelColors.caption,
                bold: true,
              ),
            ),
            for (final d in departed ? recent : upcoming) buildRow(d, departed: departed),
            const SizedBox(height: 6),
          ],
      ],
    );
  }
}

/// Modal bottom sheet letting the user snap the trip to their current station
/// (works on every line, including underground tunnels and non-timetabled lines).
Future<({int index, bool atStation})?> showSyncStationSheet(
  BuildContext context, {
  required CityData city,
  required TripPlan plan,
  required int currentIndex,
}) => showModalBottomSheet<({int index, bool atStation})>(
  context: context,
  isScrollControlled: true,
  backgroundColor: PixelColors.card,
  showDragHandle: true,
  builder: (_) => DraggableScrollableSheet(
    expand: false,
    initialChildSize: 0.62,
    maxChildSize: 0.9,
    builder: (context, scroll) {
      final t = AppLocalizations.of(context);
      final lang = langOf(context);
      return ListView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
        children: [
          PixelText(t.syncStationTitle, size: 20, bold: true),
          const SizedBox(height: 4),
          PixelText(t.syncStationHint, size: 13, color: PixelColors.caption),
          const SizedBox(height: 14),
          for (var i = 0; i < plan.stops.length; i++)
            _SyncStopTile(
              city: city,
              stop: plan.stops[i],
              lang: lang,
              isCurrent: i == currentIndex,
              isLast: i == plan.lastIndex,
              onPick: (atStation) => Navigator.of(context).pop((index: i, atStation: atStation)),
            ),
        ],
      );
    },
  ),
);

class _SyncStopTile extends StatelessWidget {
  const _SyncStopTile({
    required this.city,
    required this.stop,
    required this.lang,
    required this.isCurrent,
    required this.isLast,
    required this.onPick,
  });

  final CityData city;
  final TripStop stop;
  final String lang;
  final bool isCurrent;
  final bool isLast;
  final ValueChanged<bool> onPick;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final station = city.station(stop.stationId);
    final line = city.line(stop.lineId);
    final sub = lang == 'ja' ? '' : station.name.of(lang);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onPick(true),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: isCurrent ? line.color.withValues(alpha: 0.1) : PixelColors.background,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: isCurrent ? line.color : PixelColors.line, width: isCurrent ? 2 : 1.2),
          ),
          child: Row(
            children: [
              Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  color: isCurrent ? line.color : PixelColors.card,
                  shape: BoxShape.circle,
                  border: Border.all(color: line.color, width: 2.5),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    PixelText(station.name.ja, size: 17, bold: isCurrent, maxLines: 1),
                    if (sub.isNotEmpty && sub != station.name.ja)
                      PixelText(sub, size: 12, color: PixelColors.caption, maxLines: 1),
                  ],
                ),
              ),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onPick(true),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                  decoration: BoxDecoration(
                    color: isCurrent ? line.color : PixelColors.card,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: isCurrent ? line.color : PixelColors.line),
                  ),
                  child: PixelText(t.syncAtStation, size: 12, color: isCurrent ? PixelColors.card : PixelColors.ink),
                ),
              ),
              if (!isLast) ...[
                const SizedBox(width: 6),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onPick(false),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(
                      color: PixelColors.card,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: line.color.withValues(alpha: 0.6)),
                    ),
                    child: PixelText(t.syncJustLeft, size: 12, color: line.color),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
