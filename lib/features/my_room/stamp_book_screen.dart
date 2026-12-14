import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/pixel/pixel_ui.dart';
import '../../core/services.dart';
import '../../data/models/city.dart';
import '../../data/models/rail_line.dart';
import '../../data/my_store.dart';
import '../../data/stamp_extras.dart';
import '../../core/localized_text.dart';
import '../../l10n/app_localizations.dart';
import '../guide/guide_data.dart';
import 'eki_in_book.dart';

/// The 御朱印帳-style book of the same stamps (opened from the stamp book).
const _ekiInOpen = LocalizedText({
  'ja': '駅印帳で見る　御朱印帳のように一冊に',
  'ko': '역 도장첩으로 보기 · 고슈인첩처럼 한 권으로',
  'en': 'Open as a seal book, like a goshuin-cho',
});

/// 駅スタンプ帳: a stamp for every station reached, line by line, plus short
/// mini stamp rally courses that pay coin rewards on completion.
class StampBookScreen extends StatefulWidget {
  const StampBookScreen({super.key, required this.city});
  final CityData city;

  @override
  State<StampBookScreen> createState() => _StampBookScreenState();
}

class _StampBookScreenState extends State<StampBookScreen> {
  List<GuideCourse> _courses = const [];

  @override
  void initState() {
    super.initState();
    GuideData.load(widget.city.id).then((g) {
      if (!mounted) return;
      setState(() => _courses = g.courses);
    });
  }

  @override
  Widget build(BuildContext context) {
    final city = widget.city;
    final t = AppLocalizations.of(context);
    final lang = langOf(context);
    final store = Services.my;
    final all = city.stations.keys.toSet();
    return Scaffold(
      backgroundColor: PixelColors.background,
      appBar: AppBar(
        backgroundColor: PixelColors.background,
        surfaceTintColor: Colors.transparent,
        title: PixelText(t.stampTitle, size: 22),
      ),
      body: ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final done = all.where(store.stamped).length;
          final goldCount = all.where(store.stayed).length;
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
            children: [
              Row(
                children: [
                  Expanded(child: PixelText(t.stampTotal(done, all.length), size: 16, color: PixelColors.muted)),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF4D6),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFE2A61E)),
                    ),
                    child: PixelText('★ $goldCount', size: 13, bold: true, color: const Color(0xFFB9861A)),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  _StampLegendDot(color: const Color(0xFF3E7B5A), label: t.stampLegendRide),
                  _StampLegendDot(color: const Color(0xFFC9951E), label: t.stampLegendGold, gold: true),
                ],
              ),
              const SizedBox(height: 10),
              _ExtrasCard(stations: all, city: city),
              const SizedBox(height: 6),
              PixelText(t.stampHint, size: 12, color: PixelColors.muted),
              const SizedBox(height: 12),
              // The same stamps as a 駅印帳 (it used to be a button of its own in MY).
              PixelButton(
                expand: true,
                color: PixelColors.card,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => EkiInBookScreen(city: city, stamps: store.stamps),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(Icons.menu_book_rounded, size: 20, color: PixelColors.ink),
                    const SizedBox(width: 8),
                    Expanded(child: PixelText(_ekiInOpen.of(lang), size: 14, maxLines: 1)),
                    Icon(Icons.chevron_right_rounded, size: 20, color: PixelColors.muted),
                  ],
                ),
              ),
              if (_courses.isNotEmpty) _MiniRallySection(city: city, courses: _courses),
              for (final line in city.lines) _LineSection(city: city, line: line),
              if (kDebugMode)
                for (final line in city.lines)
                  TextButton(
                    onPressed: () => store.rewardTrip(line.stations, confirmed: true),
                    child: Text('${t.myTestCoins}: ${line.name.of('ja')}'),
                  ),
            ],
          );
        },
      ),
    );
  }
}

const _seasonTitle = LocalizedText({'ja': '{s}のスタンプ', 'ko': '{s} 스탬프', 'en': '{s} stamps'});
const _seasonHint = LocalizedText({
  'ja': '季節ごとに同じ駅でもう一度押せます（降りた駅は +${MyStore.seasonCoins}コイン）',
  'ko': '계절마다 같은 역에서 한 번 더 찍을 수 있어요 (내린 역은 +${MyStore.seasonCoins}코인)',
  'en': 'Each season every station can be stamped again (+${MyStore.seasonCoins} coins where you get off)',
});
const _regularTitle = LocalizedText({'ja': '常連の駅', 'ko': '단골 역', 'en': 'Regular stations'});
const _regularHint = LocalizedText({
  'ja': '乗り降りした日を数えます。10・30・100・300日でランクアップ',
  'ko': '타고 내린 날을 세요. 10·30·100·300일에 등급이 올라가요',
  'en': 'Days you got on or off. Levels at 10, 30, 100 and 300 days',
});
const _regularNone = LocalizedText({
  'ja': 'まだありません。同じ駅で10日乗り降りすると「顔なじみ」',
  'ko': '아직 없어요. 같은 역에서 10일 타고 내리면 「낯익은 손님」',
  'en': 'None yet. 10 days at one station makes you a familiar face',
});
const _daysLabel = LocalizedText({'ja': '{n}日', 'ko': '{n}일', 'en': '{n} days'});
const _nextLabel = LocalizedText({'ja': 'あと{n}日', 'ko': '{n}일 남음', 'en': '{n} to go'});

/// This season's stamps and the 常連 stations, above the lines.
class _ExtrasCard extends StatelessWidget {
  const _ExtrasCard({required this.stations, required this.city});
  final CityData city;
  final Set<String> stations;

  @override
  Widget build(BuildContext context) {
    final lang = langOf(context);
    final store = Services.my;
    final season = StampSeason.of(DateTime.now().toUtc().add(const Duration(hours: 9)));
    final stamped = stations.where(store.stamped).toList();
    final inSeason = stamped.where((id) => store.seasonsAt(id).contains(season)).length;
    final regulars = stations.where((id) => store.regularDays(id) > 0).toList()
      ..sort((a, b) => store.regularDays(b).compareTo(store.regularDays(a)));
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: PixelColors.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: PixelColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              PixelText(season.emoji, size: 16),
              const SizedBox(width: 6),
              Expanded(
                child: PixelText(_seasonTitle.of(lang).replaceAll('{s}', season.name.of(lang)), size: 15, bold: true),
              ),
              PixelText('$inSeason/${stamped.length}', size: 15, bold: true, color: season.color),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: stamped.isEmpty ? 0 : inSeason / stamped.length,
              minHeight: 6,
              color: season.color,
              backgroundColor: PixelColors.line,
            ),
          ),
          const SizedBox(height: 4),
          PixelText(_seasonHint.of(lang), size: 11, color: PixelColors.muted, maxLines: 2),
          const SizedBox(height: 12),
          Row(
            children: [
              const Icon(Icons.diamond_rounded, size: 16, color: Color(0xFF3F7FD0)),
              const SizedBox(width: 6),
              Expanded(child: PixelText(_regularTitle.of(lang), size: 15, bold: true)),
            ],
          ),
          const SizedBox(height: 4),
          if (regulars.isEmpty)
            PixelText(_regularNone.of(lang), size: 12, color: PixelColors.muted, maxLines: 2)
          else
            for (final id in regulars.take(5))
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(
                  children: [
                    Expanded(child: PixelText(city.station(id).name.of(lang), size: 13, maxLines: 1)),
                    if (store.regularLevel(id) > 0) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(
                          color: Regulars.colors[store.regularLevel(id) - 1],
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: PixelText(
                          Regulars.names[store.regularLevel(id) - 1].of(lang),
                          size: 11,
                          bold: true,
                          color: PixelColors.card,
                        ),
                      ),
                      const SizedBox(width: 6),
                    ],
                    PixelText(
                      _daysLabel.of(lang).replaceAll('{n}', '${store.regularDays(id)}'),
                      size: 12,
                      color: PixelColors.muted,
                    ),
                    if (Regulars.toNext(store.regularDays(id)) case final n?) ...[
                      const SizedBox(width: 6),
                      PixelText(_nextLabel.of(lang).replaceAll('{n}', '$n'), size: 11, color: PixelColors.muted),
                    ],
                  ],
                ),
              ),
          const SizedBox(height: 4),
          PixelText(_regularHint.of(lang), size: 11, color: PixelColors.muted, maxLines: 2),
        ],
      ),
    );
  }
}

class _StampLegendDot extends StatelessWidget {
  const _StampLegendDot({required this.color, required this.label, this.gold = false});
  final Color color;
  final String label;
  final bool gold;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(gold ? Icons.star_rounded : Icons.approval_rounded, size: 14, color: color),
      const SizedBox(width: 4),
      PixelText(label, size: 11, color: PixelColors.muted),
    ],
  );
}

class _MiniRallySection extends StatelessWidget {
  const _MiniRallySection({required this.city, required this.courses});
  final CityData city;
  final List<GuideCourse> courses;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final lang = langOf(context);
    final store = Services.my;
    final doneCourses = courses.where((c) => c.finished(store.stamped)).length;
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.tour_rounded, size: 20, color: Color(0xFFB9861A)),
              const SizedBox(width: 6),
              Expanded(child: PixelText(t.stampMiniRallyTitle, size: 19)),
              PixelText('$doneCourses/${courses.length}', size: 16, bold: true, color: const Color(0xFFB9861A)),
            ],
          ),
          const SizedBox(height: 4),
          PixelText(t.stampMiniRallyHint(MyStore.courseCoins), size: 12, color: PixelColors.muted),
          const SizedBox(height: 10),
          for (final c in courses) _CourseRallyCard(city: city, course: c, lang: lang),
        ],
      ),
    );
  }
}

class _CourseRallyCard extends StatelessWidget {
  const _CourseRallyCard({required this.city, required this.course, required this.lang});
  final CityData city;
  final GuideCourse course;
  final String lang;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final store = Services.my;
    final uniqueStations = {for (final s in course.stops) s.station}.toList();
    final done = uniqueStations.where(store.stamped).length;
    final total = uniqueStations.length;
    final finished = total > 0 && done == total;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: finished ? const Color(0xFFFFF8E2) : PixelColors.card,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: finished ? const Color(0xFFE2A61E) : PixelColors.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: PixelText(course.name.of(lang), size: 15, maxLines: 1)),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: finished ? const Color(0xFFE8B33A) : PixelColors.background,
                    borderRadius: BorderRadius.circular(8),
                    border: finished ? null : Border.all(color: PixelColors.line),
                  ),
                  child: PixelText(
                    finished ? t.courseRewardGot(MyStore.courseCoins) : t.courseRewardCoins(MyStore.courseCoins),
                    size: 11,
                    color: finished ? PixelColors.card : const Color(0xFFB7791F),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: total == 0 ? 0 : done / total,
                minHeight: 5,
                color: const Color(0xFFE2A61E),
                backgroundColor: PixelColors.line,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 4,
              children: [
                for (final id in uniqueStations)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        store.stayed(id)
                            ? Icons.star_rounded
                            : store.stamped(id)
                            ? Icons.approval_rounded
                            : Icons.radio_button_unchecked_rounded,
                        size: 15,
                        color: store.stayed(id)
                            ? const Color(0xFFC9951E)
                            : store.stamped(id)
                            ? const Color(0xFF3E7B5A)
                            : PixelColors.muted,
                      ),
                      const SizedBox(width: 3),
                      PixelText(
                        city.station(id).name.of(lang),
                        size: 12,
                        color: store.stamped(id) ? PixelColors.ink : PixelColors.muted,
                      ),
                    ],
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _LineSection extends StatelessWidget {
  const _LineSection({required this.city, required this.line});
  final CityData city;
  final RailLine line;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final lang = langOf(context);
    final store = Services.my;
    final progress = store.lineProgress(line.id);
    final reward = store.rewardFor(line.id);
    final complete = store.lineComplete(line.id);
    return Padding(
      padding: const EdgeInsets.only(top: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(width: 6, height: 22, color: line.color),
              const SizedBox(width: 8),
              Expanded(child: PixelText(line.name.of(lang), size: 19)),
              PixelText('${progress.done}/${progress.total}', size: 17, bold: true),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: progress.total == 0 ? 0 : progress.done / progress.total,
              minHeight: 6,
              color: line.color,
              backgroundColor: PixelColors.line,
            ),
          ),
          if (reward != null) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: complete ? const Color(0xFFFFF4D6) : PixelColors.card,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: complete ? const Color(0xFFE2A61E) : PixelColors.line),
              ),
              child: Row(
                children: [
                  Icon(
                    complete ? Icons.emoji_events_rounded : Icons.card_giftcard_rounded,
                    size: 20,
                    color: complete ? const Color(0xFFE2A61E) : PixelColors.muted,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: PixelText(
                      complete ? t.stampRewardGot(reward.name.of(lang)) : t.stampReward(reward.name.of(lang)),
                      size: 13,
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          GridView.count(
            crossAxisCount: 4,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            children: [
              for (final id in line.stations)
                StationStamp(
                  name: city.station(id).name.of('ja'),
                  day: store.stamps[id],
                  color: line.color,
                  seed: id.hashCode,
                  gold: store.stayed(id),
                  seasons: store.seasonsAt(id),
                  regular: store.regularLevel(id),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// One stamp: inked in the line colour once visited (with the day), a
/// faint dotted circle before.
class StationStamp extends StatelessWidget {
  const StationStamp({
    super.key,
    required this.name,
    required this.day,
    required this.color,
    this.seed = 0,
    this.gold = false,
    this.seasons = const {},
    this.regular = 0,
  });

  /// Stayed there 5 minutes: gold ink and a star.
  final bool gold;

  /// 季節スタンプ got here: a small mark in each corner (春 top left, 夏 top
  /// right, 秋 bottom right, 冬 bottom left).
  final Set<StampSeason> seasons;

  /// 常連 level (0–4): that many small diamonds on the ring.
  final int regular;

  final String name;

  /// First visit day (yyyy-mm-dd); null = not yet visited.
  final String? day;
  final Color color;
  final int seed;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _StampPainter(
      name: name,
      day: day,
      color: gold ? _gold : color,
      seed: seed,
      gold: gold,
      seasons: seasons,
      regular: regular,
    ),
  );
}

const _gold = Color(0xFFC9951E);

class _StampPainter extends CustomPainter {
  _StampPainter({
    required this.name,
    required this.day,
    required this.color,
    required this.seed,
    this.gold = false,
    this.seasons = const {},
    this.regular = 0,
  });
  final String name;
  final String? day;
  final Color color;
  final int seed;
  final bool gold;
  final Set<StampSeason> seasons;
  final int regular;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2 - 3;
    final got = day != null;
    if (got) {
      // 季節スタンプ in the corners of the cell, outside the round stamp:
      // filled when got, a faint ring when not yet.
      const corners = {
        StampSeason.spring: Offset(-1, -1),
        StampSeason.summer: Offset(1, -1),
        StampSeason.autumn: Offset(1, 1),
        StampSeason.winter: Offset(-1, 1),
      };
      final d = size.shortestSide / 2 - 4;
      for (final e in corners.entries) {
        final at = c + e.value * d;
        if (seasons.contains(e.key)) {
          canvas.drawCircle(at, 3.6, Paint()..color = e.key.color);
        } else {
          canvas.drawCircle(
            at,
            3,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1
              ..color = PixelColors.line,
          );
        }
      }
    }
    canvas.save();
    canvas.translate(c.dx, c.dy);
    // Real stamps are never quite straight.
    if (got) canvas.rotate(((seed % 15) - 7) * math.pi / 180);
    final ink = got ? color.withValues(alpha: 0.9) : PixelColors.line;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..color = ink;
    if (got) {
      canvas.drawCircle(Offset.zero, r, ring..strokeWidth = 2.6);
      canvas.drawCircle(Offset.zero, r - 5, ring..strokeWidth = 1);
      // A little train at the top.
      final p = Paint()..color = ink;
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(-7, -r + 7, 14, 6), const Radius.circular(1.5)), p);
      canvas.drawRect(Rect.fromLTWH(-5, -r + 8.5, 3, 2), Paint()..color = PixelColors.card);
      canvas.drawRect(Rect.fromLTWH(2, -r + 8.5, 3, 2), Paint()..color = PixelColors.card);
      if (gold) {
        // Gold: a soft fill and a small star on the right of the ring.
        canvas.drawCircle(Offset.zero, r - 5, Paint()..color = const Color(0x22E8B33A));
        final star = Path();
        for (var i = 0; i < 10; i++) {
          final a = -math.pi / 2 + i * math.pi / 5;
          final rr = i.isEven ? 5.5 : 2.4;
          final q = Offset(r * 0.72 + rr * math.cos(a), -r * 0.62 + rr * math.sin(a));
          i == 0 ? star.moveTo(q.dx, q.dy) : star.lineTo(q.dx, q.dy);
        }
        canvas.drawPath(star..close(), Paint()..color = const Color(0xFFE8B33A));
      }
    } else {
      // Dotted outline.
      const n = 28;
      for (var i = 0; i < n; i += 2) {
        canvas.drawArc(
          Rect.fromCircle(center: Offset.zero, radius: r),
          i * 2 * math.pi / n,
          2 * math.pi / n,
          false,
          ring..strokeWidth = 1.5,
        );
      }
    }
    _text(
      canvas,
      name,
      r * (name.length > 3 ? 0.42 : 0.5),
      got ? ink : PixelColors.muted,
      Offset(0, got ? 1 : 0),
      r * 1.5,
    );
    if (got && day!.length >= 10) {
      _text(
        canvas,
        '${int.parse(day!.substring(5, 7))}.${int.parse(day!.substring(8, 10))}',
        r * 0.28,
        ink,
        Offset(0, r * 0.55),
        r,
      );
    }
    if (got && regular > 0) {
      // 常連: one diamond per level, in that level's colour, on the ring.
      final p = Paint()..color = Regulars.colors[regular - 1];
      const gap = 7.0;
      for (var i = 0; i < regular; i++) {
        final x = (i - (regular - 1) / 2) * gap;
        final y = r - 1;
        canvas.drawPath(
          Path()
            ..moveTo(x, y - 3.5)
            ..lineTo(x + 3, y)
            ..lineTo(x, y + 3.5)
            ..lineTo(x - 3, y)
            ..close(),
          p,
        );
      }
    }
    canvas.restore();
  }

  void _text(Canvas canvas, String s, double size, Color color, Offset at, double maxWidth) {
    final tp = TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(fontFamily: 'DotGothic16', fontSize: size, color: color, height: 1),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final k = tp.width > maxWidth ? maxWidth / tp.width : 1.0;
    canvas.save();
    canvas.translate(at.dx - tp.width * k / 2, at.dy - tp.height / 2);
    canvas.scale(k, 1);
    tp.paint(canvas, Offset.zero);
    canvas.restore();
    tp.dispose();
  }

  @override
  bool shouldRepaint(_StampPainter old) =>
      old.day != day ||
      old.name != name ||
      old.color != color ||
      old.gold != gold ||
      !setEquals(old.seasons, seasons) ||
      old.regular != regular;
}
