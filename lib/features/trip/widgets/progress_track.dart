import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';

import '../../../core/pixel/pixel_ui.dart';
import '../trip_plan.dart';

/// The whole trip as one rounded rail: stations as dots (a ring where the
/// user changes), the part already travelled in the colour of each line
/// ridden, and a small train (the same paper style as the view at the top)
/// riding on it with its shadow. The nose points at where the trip is now,
/// so it starts at the left end and stops at the last station on the right.
class ProgressTrack extends StatefulWidget {
  const ProgressTrack({
    super.key,
    required this.plan,
    required this.progress,
    required this.moving,
    required this.lineColorOf,
    this.nameOf,
    this.electric = true,
    this.express = false,
  });

  /// A limited express: the cars drawn as one (long nose, a band of windows).
  final bool express;

  /// Whether the line has overhead wires (else the cars carry no pantograph).
  final bool electric;

  final TripPlan plan;

  /// The name shown under stop i (none when null).
  final String Function(int i)? nameOf;
  final double progress;
  final bool moving;
  final Color Function(String lineId) lineColorOf;

  @override
  State<ProgressTrack> createState() => _ProgressTrackState();
}

class _ProgressTrackState extends State<ProgressTrack> with SingleTickerProviderStateMixin {
  // The pixel train: two 42 x 17 block cars and a one-block gangway, one
  // block to a logical pixel.
  static const _trainW = 85.0;
  static const _trainH = 17.0;
  static const _railY = _trainH + 6;
  static const _railH = 6.0;

  late final Ticker _ticker;
  final _time = ValueNotifier<double>(0);

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((e) => _time.value = e.inMicroseconds / 1e6);
    if (widget.moving) _ticker.start();
    if (MiniTrainArt.ready == null) MiniTrainArt.load().then((_) => mounted ? setState(() {}) : null);
  }

  @override
  void didUpdateWidget(ProgressTrack old) {
    super.didUpdateWidget(old);
    if (widget.moving && !_ticker.isActive) _ticker.start();
    if (!widget.moving && _ticker.isActive) _ticker.stop();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _time.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final plan = widget.plan;
    final color = widget.lineColorOf(plan.lineAt(_currentIndex()));
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        // The rail runs nearly edge to edge; the train's nose is where the
        // trip is, the cars behind it running in from the edge at the start.
        const left = 10.0;
        double xOf(double fraction) => left + (w - left - 10) * fraction;
        // The stops evenly spaced, not by time or distance: each one is easy
        // to tell apart, and the train moves from dot to dot.
        final gaps = math.max(1, plan.stops.length - 1);
        double fractionOf(int i) => i / gaps;
        final at = _evenProgress();
        final labels = widget.nameOf == null ? const <(double, String, bool)>[] : _labels(xOf, fractionOf, w);
        return SizedBox(
          height: _railY + _railH + 6 + (labels.isEmpty ? 0 : 16),
          child: Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _RailPainter(
                    segments: [
                      for (var i = 0; i + 1 < plan.stops.length; i++)
                        (xOf(fractionOf(i)), xOf(fractionOf(i + 1)), widget.lineColorOf(plan.stops[i + 1].lineId)),
                    ],
                    stops: [
                      for (var i = 0; i < plan.stops.length; i++)
                        (
                          xOf(fractionOf(i)),
                          widget.lineColorOf(plan.stops[i].lineId),
                          plan.stops[i].transferToLineId != null || i == plan.lastIndex,
                        ),
                    ],
                    start: left,
                    end: w - 10,
                    filledTo: xOf(at),
                  ),
                ),
              ),
              for (final (x, name, strong) in labels)
                Positioned(
                  left: x - math.min(_labelW(name), w) / 2,
                  width: math.min(_labelW(name), w),
                  top: _railY + _railH + 6,
                  child: PixelText(
                    name,
                    size: 11,
                    color: strong ? PixelColors.ink : PixelColors.muted,
                    maxLines: 1,
                    align: TextAlign.center,
                  ),
                ),
              AnimatedPositioned(
                duration: const Duration(milliseconds: 900),
                curve: Curves.easeOutCubic,
                left: xOf(at) - _trainW + 8,
                top: 0,
                width: _trainW,
                height: _railY,
                child: ValueListenableBuilder<double>(
                  valueListenable: _time,
                  builder: (context, t, _) => CustomPaint(
                    painter: _MiniTrainPainter(
                      art: MiniTrainArt.ready,
                      electric: widget.electric,
                      express: widget.express,
                      color: color,
                      bob: widget.moving ? math.sin(t * 9) : 0,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// Where the train is on the evenly spaced rail: at a stop while it waits
  /// there, between two dots by the share of that run's time.
  double _evenProgress() {
    final plan = widget.plan;
    final n = plan.stops.length;
    if (n < 2) return widget.progress;
    final elapsed = widget.progress * plan.totalSec;
    for (var i = 0; i + 1 < n; i++) {
      final b = plan.stops[i + 1].arriveSec;
      if (elapsed >= b) continue;
      final a = plan.stops[i].departSec;
      final f = elapsed <= a || b <= a ? 0.0 : (elapsed - a) / (b - a);
      return (i + f) / (n - 1);
    }
    return 1;
  }

  static double _labelW(String name) => name.runes.fold(6.0, (sum, r) => sum + (r < 0x2000 ? 6.5 : 11.0));

  /// The names under the rail: the first and last stop, where the user
  /// changes, and the next stop come first; others only where there is room.
  List<(double, String, bool)> _labels(double Function(double) xOf, double Function(int) fractionOf, double w) {
    final plan = widget.plan;
    final n = plan.stops.length;
    if (n == 0 || w <= 0) return const [];
    final current = _currentIndex();
    final next = math.min(current + 1, n - 1);
    final order = <int>[
      0,
      n - 1,
      next,
      for (var i = 0; i < n; i++)
        if (plan.stops[i].transferToLineId != null) i,
      current,
      for (var i = 1; i < n - 1; i++) i,
    ];
    final taken = <(double, double)>[];
    final out = <(double, String, bool)>[];
    final seen = <int>{};
    for (final i in order) {
      if (!seen.add(i)) continue;
      final name = widget.nameOf!(i);
      final x = xOf(fractionOf(i));
      final lw = math.min(_labelW(name), w), half = lw / 2;
      // Kept on the screen: the end names slide inwards.
      final l = (x - half).clamp(0.0, w - lw), r = l + lw;
      if (taken.any((t) => l < t.$2 + 4 && r > t.$1 - 4)) continue;
      taken.add((l, r));
      out.add((l + half, name, i == next || i == 0 || i == n - 1 || plan.stops[i].transferToLineId != null));
    }
    return out;
  }

  int _currentIndex() {
    final plan = widget.plan;
    final elapsed = widget.progress * plan.totalSec + 1e-6;
    var current = 0;
    for (var i = 0; i < plan.stops.length; i++) {
      if (plan.stops[i].arriveSec <= elapsed) current = i;
    }
    return current;
  }
}

class _RailPainter extends CustomPainter {
  _RailPainter({
    required this.segments,
    required this.stops,
    required this.start,
    required this.end,
    required this.filledTo,
  });

  final List<(double, double, Color)> segments;

  /// x, colour, and whether it is a change (or the last stop): a ring.
  final List<(double, Color, bool)> stops;
  final double start;
  final double end;
  final double filledTo;

  static const y = _ProgressTrackState._railY;
  static const h = _ProgressTrackState._railH;

  @override
  void paint(Canvas canvas, Size size) {
    final rail = RRect.fromRectAndRadius(Rect.fromLTRB(start - h / 2, y, end + h / 2, y + h), const Radius.circular(h));
    canvas.drawRRect(rail.shift(const Offset(0, 2)), Paint()..color = const Color(0x14000000));
    canvas.drawRRect(rail, Paint()..color = PixelColors.soft);
    canvas.save();
    canvas.clipRRect(rail);
    for (final (a, b, c) in segments) {
      final to = math.min(b, filledTo);
      if (to <= a) continue;
      canvas.drawRect(Rect.fromLTRB(a, y, to, y + h), Paint()..color = c);
    }
    canvas.restore();
    var lastX = -1e9;
    for (final (x, c, ring) in stops) {
      // Stations close together: the small dots would run into each other.
      if (!ring && x - lastX < 10) continue;
      lastX = x;
      final passed = x <= filledTo + 0.5;
      final center = Offset(x, y + h / 2);
      if (ring) {
        canvas.drawCircle(center, 7, Paint()..color = PixelColors.card);
        canvas.drawCircle(
          center,
          6,
          Paint()
            ..color = c
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3,
        );
      } else {
        canvas.drawCircle(center, 3.5, Paint()..color = passed ? PixelColors.card : c.withValues(alpha: 0.55));
      }
    }
  }

  @override
  bool shouldRepaint(_RailPainter old) => old.filledTo != filledTo || old.segments != segments || old.stops != stops;
}

/// The pixel cars of the small train (tools/art/draw_mini_train.py), each
/// with a white mask of its stripe.
class MiniTrainArt {
  const MiniTrainArt(
    this.lead,
    this.leadStripe,
    this.mid,
    this.midStripe,
    this.midDiesel,
    this.leadExpress,
    this.leadExpressStripe,
    this.midExpress,
    this.midExpressElectric,
    this.midExpressStripe,
  );
  final ui.Image lead;
  final ui.Image leadStripe;
  final ui.Image mid;
  final ui.Image midStripe;

  /// The middle car with no pantograph (a line without wires).
  final ui.Image midDiesel;

  /// The limited express's cab and car (with or without a pantograph).
  final ui.Image leadExpress;
  final ui.Image leadExpressStripe;
  final ui.Image midExpress;
  final ui.Image midExpressElectric;
  final ui.Image midExpressStripe;

  /// Set once [load] has finished.
  static MiniTrainArt? ready;
  static Future<MiniTrainArt>? _loading;

  static Future<MiniTrainArt> load() => _loading ??= () async {
    Future<ui.Image> get(String name) async {
      final data = await rootBundle.load('assets/art/mini_car_$name.png');
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
      return (await codec.getNextFrame()).image;
    }

    final r = await Future.wait([
      for (final n in ['lead', 'lead_stripe', 'mid', 'mid_stripe', 'mid_diesel']) get(n),
      for (final n in [
        'lead_express',
        'lead_express_stripe',
        'mid_express',
        'mid_express_electric',
        'mid_express_stripe',
      ])
        get(n),
    ]);
    return ready = MiniTrainArt(r[0], r[1], r[2], r[3], r[4], r[5], r[6], r[7], r[8], r[9]);
  }();
}

/// The two pixel cars, nose on the right, the stripe in the line's colour.
class _MiniTrainPainter extends CustomPainter {
  _MiniTrainPainter({
    required this.art,
    required this.electric,
    required this.express,
    required this.color,
    required this.bob,
  });
  final MiniTrainArt? art;
  final bool electric;
  final bool express;
  final Color color;

  /// -1 … 1 while running: a gentle rattle.
  final double bob;

  @override
  void paint(Canvas canvas, Size size) {
    final a = art;
    if (a == null) return;
    final plain = Paint()..filterQuality = FilterQuality.none;
    final stripe = Paint()
      ..filterQuality = FilterQuality.none
      ..colorFilter = ColorFilter.mode(color, BlendMode.modulate);
    final h = a.mid.height.toDouble();
    final top = size.height - h - 1;
    // A hard shadow on the rail under the wheels.
    canvas.drawRect(
      Rect.fromLTWH(2, top + h, size.width - 4, 1),
      Paint()
        ..isAntiAlias = false
        ..color = const Color(0x33000000),
    );
    void car(ui.Image img, ui.Image mask, double x, double lift) {
      final src = Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble());
      final dst = Rect.fromLTWH(x, top - lift, img.width.toDouble(), img.height.toDouble());
      canvas.drawImageRect(img, src, dst, plain);
      canvas.drawImageRect(mask, src, dst, stripe);
    }

    final gap = a.mid.width.toDouble();
    // The gangway between the cars.
    canvas.drawRect(Rect.fromLTWH(gap - 1, top + 6, 3, 6), Paint()..color = const Color(0xFF2A2C36));
    if (express) {
      car(electric ? a.midExpressElectric : a.midExpress, a.midExpressStripe, 0, bob > 0.7 ? 1 : 0);
      car(a.leadExpress, a.leadExpressStripe, gap + 1, bob < -0.7 ? 1 : 0);
    } else {
      car(electric ? a.mid : a.midDiesel, a.midStripe, 0, bob > 0.7 ? 1 : 0);
      car(a.lead, a.leadStripe, gap + 1, bob < -0.7 ? 1 : 0);
    }
  }

  @override
  bool shouldRepaint(_MiniTrainPainter old) =>
      old.art != art || old.electric != electric || old.express != express || old.color != color || old.bob != bob;
}
