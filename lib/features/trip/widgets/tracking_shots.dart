part of 'tracking_intro.dart';

/// The platform set never depicts a moving train before departure.
enum TrackingShot {
  ticket,
  doors,
  departureBoard,
  route,
  viewfinder,
  enamel,
  orbit,
  signal,
  platform,
  viaduct,
  express,
  window,
  chase,
  flyby;

  bool get waiting => index < orbit.index;

  /// Seen from inside the car, through its window.
  bool get fromInside => this == orbit || this == signal || this == platform || this == express;
}

/// A complete rotation before any repeats, including across deck boundaries.
class TrackingDeck {
  static final _bags = <bool, List<TrackingShot>>{};
  static final _last = <bool, TrackingShot>{};
  static TrackingShot next({required bool waiting}) {
    final bag = _bags.putIfAbsent(waiting, () => []);
    if (bag.isEmpty) {
      bag.addAll(TrackingShot.values.where((s) => s.waiting == waiting));
      bag.shuffle();
      if (bag.last == _last[waiting]) bag.insert(0, bag.removeLast());
    }
    return _last[waiting] = bag.removeLast();
  }
}

class TripOpening extends StatefulWidget {
  const TripOpening({
    super.key,
    required this.shot,
    required this.part,
    required this.theme,
    required this.underground,
    required this.electric,
    required this.line,
    required this.origin,
    required this.roman,
    required this.destination,
    required this.now,
    required this.onEnd,
  });
  final TrackingShot shot;
  final DayPart part;
  final String theme, origin, roman, destination;
  final bool underground, electric;
  final Color line;
  final DateTime now;
  final VoidCallback onEnd;
  @override
  State<TripOpening> createState() => _OpeningState();
}

class _OpeningState extends State<TripOpening> {
  WindowArt? view;
  SideTrainArt? side;
  late final TripOpening start;
  @override
  void initState() {
    super.initState();
    start = widget;
    if (!start.shot.waiting) _prepare();
  }

  Future<void> _prepare() async {
    final watch = Stopwatch()..start();
    try {
      if (start.shot.fromInside) {
        view = await WindowArt.load(start.part, start.theme, start.underground, start.shot);
      } else {
        side = await SideTrainArt.loadWith(start.part, SceneArt.load, theme: start.theme);
        if (side!.lead == null || side!.car == null) {
          if (mounted) widget.onEnd();
          return;
        }
      }
    } catch (_) {
      if (mounted) widget.onEnd();
      return;
    }
    if (!mounted) return;
    // Avoid a belated cut away from the live view on a slow device.
    if (watch.elapsedMilliseconds > 1400) {
      widget.onEnd();
      return;
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (!start.shot.waiting && view == null && side == null) return const SizedBox.shrink();
    return IgnorePointer(
      child: RepaintBoundary(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: Duration(milliseconds: start.shot.waiting ? 2100 : start.shot.fromInside ? _windowMs : 2400),
          onEnd: widget.onEnd,
          builder: (context, t, _) => Opacity(
            opacity: _openingOpacity(t),
            child: CustomPaint(painter: _ShotPainter(start, side, view, t), child: const SizedBox.expand()),
          ),
        ),
      ),
    );
  }
}

// Ease in over the live scene and settle back into it without a hard cut.
double _openingOpacity(double t) => _step(0, .075, t) * (1 - _step(.81, .99, t));

double _step(double a, double b, double t) {
  final x = ((t - a) / (b - a)).clamp(0.0, 1.0);
  return x * x * (3 - 2 * x);
}

class _ShotPainter extends CustomPainter {
  _ShotPainter(this.start, this.side, this.view, this.t);
  final TripOpening start;
  final SideTrainArt? side;
  final WindowArt? view;
  final double t;
  Color get line => start.line;
  static const ink = Color(0xff142037),
      navy = Color(0xff263857),
      paper = Color(0xfffff5d8),
      white = Color(0xfff4f9ff),
      steel = Color(0xff899bb3),
      gold = Color(0xffffc758),
      red = Color(0xffdb443d),
      mint = Color(0xff74ffd2);
  static const area = Rect.fromLTWH(0, 0, 336, 140);
  late Canvas c;
  final p = Paint()
    ..isAntiAlias = false
    ..filterQuality = FilterQuality.none;
  void box(num x, num y, num w, num h, Color col) {
    c.drawRect(
      Rect.fromLTWH(x.roundToDouble(), y.roundToDouble(), w.roundToDouble(), h.roundToDouble()),
      p..color = col,
    );
  }

  void panel(num x, num y, num w, num h, Color col, [double r = 3]) {
    box(x + r, y, w - 2 * r, h, col);
    box(x, y + r, w, h - 2 * r, col);
    if (r >= 2) box(x + 1, y + 1, w - 2, h - 2, col);
  }

  void dot(num x, num y, int r, Color col) {
    for (int j = -r; j <= r; j++) {
      final d = math.sqrt(r * r - j * j).floor();
      box(x - d, y + j, 2 * d + 1, 1, col);
    }
  }

  void glow(double x, double y, double radius, Color col) {
    c.drawCircle(
      Offset(x, y),
      radius,
      Paint()..shader = ui.Gradient.radial(Offset(x, y), radius, [col, col.withAlpha(0)]),
    );
  }

  void type(String text, double x, double y, double size, Color col, double width, {bool ja = false}) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: ja ? 'DotGothic16' : 'Galmuri11',
          fontWeight: ja ? FontWeight.normal : FontWeight.bold,
          fontSize: size,
          height: 1,
          color: col,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    final scale = math.min(1.0, width / math.max(1, tp.width));
    c.save();
    c.translate(x, y);
    c.scale(scale);
    tp.paint(c, Offset((-tp.width / 2).roundToDouble(), (-tp.height / 2).roundToDouble()));
    tp.dispose();
    c.restore();
  }

  void train(double x, double y, Color col, Color bg) {
    panel(x - 10, y - 11, 21, 20, col);
    box(x - 7, y - 7, 6, 7, bg);
    box(x + 2, y - 7, 6, 7, bg);
    box(x - 4, y - 10, 9, 2, bg);
    box(x - 7, y + 4, 3, 2, bg);
    box(x + 5, y + 4, 3, 2, bg);
    for (int i = 0; i < 4; i++) {
      box(x - 5 - i, y + 9 + i, 3, 1, col);
      box(x + 3 + i, y + 9 + i, 3, 1, col);
    }
  }

  void arrow(double x, double y, Color col) {
    box(x - 10, y - 1, 19, 3, col);
    for (int j = 0; j < 7; j++) {
      box(x + 7 - j, y - j, 4, 1, col);
      box(x + 7 - j, y + j, 4, 1, col);
    }
  }

  String get clock => '${start.now.hour.toString().padLeft(2, "0")}:${start.now.minute.toString().padLeft(2, "0")}';
  @override
  void paint(Canvas canvas, Size size) {
    c = canvas;
    c.save();
    c.scale(size.width / 336, size.height / 140);
    c.clipRect(area);
    if (start.shot.waiting && start.shot != TrackingShot.doors) {
      box(0, 0, 336, 140, ink.withAlpha((105 * _step(0, .17, t)).round()));
    }
    switch (start.shot) {
      case TrackingShot.ticket:
        ticket();
      case TrackingShot.doors:
        doors();
      case TrackingShot.departureBoard:
        board();
      case TrackingShot.route:
        route();
      case TrackingShot.viewfinder:
        camera();
      case TrackingShot.enamel:
        sign();
      case TrackingShot.signal:
      case TrackingShot.orbit:
      case TrackingShot.platform:
      case TrackingShot.express:
        _WindowView(view!, start, t).paint(c, area.size);
      default:
        run();
    }
    c.restore();
  }

  @override
  bool shouldRepaint(_ShotPainter old) => old.t != t || old.start != start || old.view != view || old.side != side;

  void ticket() {
    final hit = _step(.39, .45, t);
    c.save();
    c.translate(168, 71 + 145 * (1 - _step(0, .26, t)) - 145 * _step(.80, 1, t) + 3 * math.sin(hit * math.pi));
    c.rotate(-.10 * (1 - _step(0, .31, t)));
    panel(-123, -44, 254, 99, const Color(0x8a09142a), 5);
    panel(-126, -49, 252, 98, paper, 5);
    for (int x = -118; x < 124; x += 12) {
      box(x, -46, 5, 2, const Color(0xffe3cb9a));
      box(x, 44, 5, 2, const Color(0xffe3cb9a));
    }
    box(-120, -40, 177, 15, ink);
    box(-120, -40, 7, 15, line);
    type('TSUGIWA METRO', -30, -33, 11, paper, 150);
    // Give longer station names the entire ticket width, one per row.
    if (start.origin.runes.length > 5 || start.destination.runes.length > 5) {
      for (final end in [false, true]) {
        final y = end ? 4.0 : -14.0;
        dot(-109, y, 4, ink);
        dot(-109, y, 2, end ? line : paper);
        type(end ? start.destination : start.origin, -22, y, 15, ink, 153, ja: true);
      }
      box(-110, -10, 2, 11, ink);
    } else {
      type(start.origin, -80, -5, 20, ink, 74, ja: true);
      arrow(-31, -5, ink);
      type(start.destination, 16, -5, 20, ink, 70, ja: true);
    }
    box(-115, 13, 169, 2, line);
    type(clock, -89, 28, 15, ink, 50);
    for (int i = 0; i < 35; i++) {
      box(-55 + i * 3, 21, 1 + (i * 7 % 5 < 2 ? 1 : 0), 15, ink);
    }
    for (int i = -43; i < 46; i += 6) {
      box(64, i, 1, 3, steel);
    }
    box(77, -32, 36, 4, line);
    train(95, 0, ink, paper);
    type('TICKET', 95, 28, 10, ink, 45);
    if (t >= .45) {
      c.save();
      c.translate(49, 25);
      c.scale(.66);
      c.rotate(-.23);
      dot(0, 0, 24, red);
      dot(0, 0, 21, paper);
      dot(0, 0, 19, red);
      dot(0, 0, 18, paper);
      for (int i = 0; i < 9; i++) {
        box(-11 + i, -1 + i, 4, 3, red);
      }
      for (int i = 0; i < 15; i++) {
        box(-3 + i, 7 - i, 4, 3, red);
      }
      c.restore();
      for (int i = 0; i < 8; i++) {
        final burst = _step(.45, .64, t);
        final a = i * math.pi / 4, dist = 20 + 12 * burst;
        if (burst < 1) {
          box(49 + dist * math.cos(a), 25 + dist * math.sin(a), 2, 2, gold.withAlpha((255 * (1 - burst)).round()));
        }
      }
    }
    c.restore();
    if (t > .27 && t < .6) {
      final y = -79 + 171 * (_step(.27, .45, t) - _step(.45, .6, t));
      panel(201, y - 90, 27, 86, navy);
      panel(189, y - 58, 51, 24, red);
      box(195, y - 54, 38, 3, const Color(0xffff8374));
      panel(182, y - 24, 65, 25, ink);
      box(183, y - 8, 63, 5, steel);
      box(185, y, 59, 4, red);
    }
  }

  void doors() {
    final open = (168 * _step(.18, .81, t)).roundToDouble();
    for (final dir in [-1, 1]) {
      c.save();
      c.translate(168 + dir * open, 0);
      c.scale(dir.toDouble(), 1);
      c.save();
      c.clipPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(const Rect.fromLTWH(0, 0, 168, 140))
          ..addRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(26, 11, 132, 82), const Radius.circular(4))),
      );
      box(0, 0, 168, 140, ink);
      box(4, 0, 164, 140, steel);
      box(7, 0, 161, 140, const Color(0xffdce4eb));
      box(9, 0, 3, 140, white);
      box(7, 108, 161, 20, line);
      box(7, 131, 161, 3, line);
      panel(20, 5, 144, 94, ink, 6);
      panel(23, 8, 138, 88, steel, 5);
      c.restore();
      c.save();
      c.clipRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(26, 11, 132, 82), const Radius.circular(4)));
      c.drawColor(const Color(0x4233638b), BlendMode.srcOver);
      c.skew(-.45, 0);
      box(70, 0, 22, 113, const Color(0x38ffffff));
      box(97, 0, 5, 114, const Color(0x45ffffff));
      c.restore();
      box(28, 93, 128, 2, white);
      box(14, 102, 142, 1, steel);
      for (int i = 0; i < 3; i++) {
        box(17 + i * 6, 114, 3, 8, white);
      }
      box(0, 0, 168, 3, navy);
      panel(0, 0, 15, 10, ink);
      box(1, 1, 11, 6, t < .16 ? red : mint);
      glow(6, 4, 18, t < .16 ? const Color(0x99ff6644) : const Color(0x9900ffbf));
      c.restore();
    }
  }

  void board() {
    c.save();
    c.translate(0, -134 * (1 - _step(0, .22, t)) + 2 * math.sin(14 * t) * (1 - _step(.2, .43, t)));
    for (final x in [52, 277]) {
      box(x, -12, 7, 40, ink);
      box(x + 1, -12, 2, 40, steel);
    }
    panel(13, 18, 310, 110, ink, 5);
    panel(16, 20, 304, 103, steel);
    panel(18, 22, 300, 99, navy);
    box(23, 28, 290, 18, line);
    type('TSUGIWA METRO', 169, 37, 12, line.computeLuminance() > .18 ? ink : white, 255);
    final raw = start.origin.runes.toList();
    final cell = math.min(38.0, 194 / math.max(1, raw.length));
    final n = raw.length;
    for (int i = 0; i < n; i++) {
      final x = 120 + (i - (n - 1) / 2) * cell;
      final u = ((t - .17 - i * .12 / math.max(1, n - 1)) * 10).clamp(0.0, 3.0);
      panel(x - cell / 2 + 1, 52, cell - 2, 42, ink);
      c.save();
      c.translate(x, 73);
      c.scale(1, math.max(.06, (math.cos(u * math.pi)).abs()));
      box(-cell / 2 + 2, -19, cell - 4, 18, const Color(0xff39475d));
      type(
        u >= 2.5 ? String.fromCharCode(raw[i]) : String.fromCharCode(48 + (u.round() * 3 + i) % 10),
        0,
        0,
        math.min(26.0, cell - 2),
        white,
        cell - 2,
        ja: true,
      );
      c.restore();
      box(x - cell / 2 + 1, 72, cell - 2, 1, const Color(0x770e1625));
    }
    type(start.roman, 120, 106, 12, gold, 185);
    panel(224, 52, 84, 60, ink);
    type(clock, 266, 73, 21, gold, 72);
    for (int i = 0; i < 9; i++) {
      box(233 + i * 8, 96, 5, 5, i < 9 * _step(.18, .65, t) ? mint : navy);
    }
    c.restore();
  }

  void route() {
    final q = _step(.15, .76, t);
    box(0, 0, 336, 140, const Color(0xdd101c36));
    for (int x = 8; x < 336; x += 12) {
      for (int y = 6; y < 140; y += 12) {
        box(x, y, 1, 1, const Color(0xff344762));
      }
    }
    for (final y in [14, 125]) {
      box(0, y, 336, 1, steel);
    }
    type('TSUGIWA METRO', 168, 28, 12, white, 170);
    final path = Path()
      ..moveTo(42, 82)
      ..lineTo(119, 82)
      ..lineTo(147, 54)
      ..lineTo(294, 54);
    final rail = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8
      ..strokeJoin = StrokeJoin.round
      ..color = navy;
    c.drawPath(path, rail);
    final m = path.computeMetrics().first;
    if (q > 0) c.drawPath(m.extractPath(0, m.length * q), rail..color = line);
    for (final end in [false, true]) {
      final x = end ? 294.0 : 42.0, y = end ? 54.0 : 82.0;
      dot(x, y, 10, white);
      dot(x, y, 7, ink);
      dot(x, y, 4, end && q < 1 ? steel : line);
    }
    type(start.origin, 84, 107, 18, white, 148, ja: true);
    type(start.destination, 249, 84, 18, white, 150, ja: true);
    final point = m.getTangentForOffset(q * m.length)!.position;
    glow(point.dx, point.dy, 26, line.withAlpha(185));
    dot(point.dx, point.dy, 15, ink);
    train(point.dx, point.dy, white, ink);
    if (q == 1) {
      final pulse = _step(.76, .95, t);
      c.drawCircle(
        point,
        16 + 9 * pulse,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = line.withAlpha((200 * (1 - pulse)).round()),
      );
    }
  }

  void camera() {
    final snap = _step(.38, .47, t) - _step(.47, .58, t);
    for (final dir in [-1, 1]) {
      c.save();
      c.translate(168, 70);
      c.scale(1, dir.toDouble());
      box(-168, 55 - 55 * snap, 336, 70, ink);
      for (int x = -160; x < 164; x += 20) {
        panel(x, 59 - 55 * snap, 11, 6, steel, 1);
      }
      c.restore();
    }
    if (snap < .6 && t < .47) {
      for (int i = 0; i < 4; i++) {
        c.save();
        c.translate(168, 70);
        c.scale(i.isEven ? 1 : -1, i < 2 ? 1 : -1);
        final x = 73 - 37 * _step(.02, .32, t), y = 33 - 10 * _step(.02, .32, t);
        final col = t < .28 ? white : mint;
        box(x, y, 2, 10, col);
        box(x - 8, y + 8, 10, 2, col);
        c.restore();
      }
      panel(17, 19, 72, 19, const Color(0xbf0c1628));
      dot(28, 29, 3, red);
      type(clock, 59, 29, 13, white, 46);
    }
    if (t > .48 && t < .66) {
      final exposure = _step(.48, .54, t) * (1 - _step(.54, .66, t));
      box(0, 0, 336, 140, white.withAlpha((75 * exposure).round()));
    }
    if (t > .54) {
      c.save();
      c.translate(0, 50 * (1 - _step(.54, .7, t)));
      panel(12, 89, 148, 32, ink);
      box(16, 93, 4, 24, line);
      type(start.origin, 88, 104, 17, white, 125, ja: true);
      c.restore();
    }
  }

  void sign() {
    c.save();
    c.translate(168, 0);
    c.rotate(.06 * math.sin(17 * t) * (1 - _step(.14, .55, t)));
    c.translate(0, -128 * (1 - _step(0, .26, t)) - 130 * _step(.81, 1, t));
    for (final x in [-96, 91]) {
      box(x, -8, 6, 44, ink);
      box(x + 1, -8, 2, 44, steel);
    }
    panel(-135, 29, 272, 91, const Color(0xa00b1227), 5);
    panel(-135, 24, 270, 90, ink, 5);
    panel(-131, 28, 262, 82, white);
    for (final x in [-124, 124]) {
      for (final y in [34, 104]) {
        dot(x, y, 1, steel);
      }
    }
    type(start.origin, 0, 50, 30, ink, 222, ja: true);
    type(start.roman, 0, 73, 13, navy, 220);
    box(-130, 85, 260, 14, line);
    for (int i = 0; i < 3; i++) {
      final x = 80 + i * 15 + 3 * math.sin(9 * t);
      for (int j = -5; j <= 5; j++) {
        box(x - j.abs(), 92 + j, 5, 1, white);
      }
    }
    dot(-101, 92, 10, white);
    dot(-101, 92, 7, ink);
    dot(-101, 92, 4, line);
    c.restore();
  }

  void run() {
    final shot = start.shot;
    final bridge = shot == TrackingShot.viaduct;
    final window = shot == TrackingShot.window;
    final chase = shot == TrackingShot.chase;
    final fly = shot == TrackingShot.flyby;
    final z = chase
        ? 1.25 + .64 * _step(.12, .94, t)
        : window
        ? 1.57
        : 1.25;
    final offset = fly
        ? 95 * t
        : 145 * t + 414 * t * t;
    final sim = SideTrainSim(moving: true, underground: start.underground)
      ..offset = offset
      ..speed = fly
          ? 40
          : (145 + 828 * t) / 2.4
      ..time = t * 2.4;
    final nose = fly
        ? 29 + 540 * t
        : chase
        ? 158 + 173 * _step(.04, .9, t)
        : 312 + 19 * t;
    c.save();
    c.translate(336 - 384 * z, 140 - 112 * z);
    c.scale(z);
    SideTrainPainter(
      sim: sim,
      part: start.part,
      lineColor: line,
      art: side!,
      leadX: nose,
      wires: start.electric,
      snow: start.theme == 'snow',
    ).paint(c, const Size(384, 112));
    c.restore();
    if (!start.underground && (start.theme == 'flower' || start.theme == 'snow')) {
      final petals = start.theme == 'flower';
      for (int i = 0; i < 46; i++) {
        final z = .35 + (i * 19 % 15) / 14;
        final x = (i * 101 - z * offset * .58 + 9 * math.sin(i + t * 6)) % 344 - 4;
        final y = (i * 61 + z * 55 * t + 4 * math.cos(i + t * 9)) % 144 - 2;
        final col = petals ? const Color(0xffffd7ea) : white;
        box(x, y, z > 1 ? 3 : 1, z > .8 ? 2 : 1, col.withAlpha(z > .8 ? 223 : 157));
        if (petals && z > 1) {
          box(x + 1, y - 1, 2, 1, const Color(0xffff94bf));
        }
      }
    }
    if (bridge) {
      final dark = start.part == DayPart.day && !start.underground ? const Color(0xff314966) : ink;
      for (int i = 0; i < 4; i++) {
        final x = 170 * i - (offset * 1.35) % 170;
        c.save();
        c.translate(x, 0);
        box(0, 0, 9, 140, dark);
        box(1, 0, 2, 140, steel);
        c.skew(-.57, 0);
        box(80, 0, 7, 140, dark);
        box(80, 0, 1, 140, steel);
        c.restore();
      }
      for (final y in [0, 129]) {
        box(0, y, 336, 11, dark);
        box(0, y + 2, 336, 1, steel);
        for (int i = 0; i < 20; i++) {
          box(18 * i - (offset * 1.35) % 18, y + 5, 2, 2, ink);
        }
      }
    }
    if (window) {
      final cut = Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(area)
        ..addRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(15, 9, 306, 116), const Radius.circular(13)));
      c.drawPath(cut, p..color = ink);
      c.drawRRect(
        RRect.fromRectAndRadius(const Rect.fromLTWH(11, 5, 314, 124), const Radius.circular(16)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..color = steel,
      );
      box(0, 133, 336, 7, navy);
      box(22, 135, 292, 1, steel);
      c.save();
      c.clipRect(const Rect.fromLTWH(22, 10, 290, 113));
      c.skew(-.45, 0);
      box(160 - 25 * t, 0, 20, 129, const Color(0x25ffffff));
      box(184 - 25 * t, 0, 6, 129, const Color(0x36ffffff));
      c.restore();
      for (int i = 0; i < 4; i++) {
        final x = 63.0 + i * 71;
        box(x - 1, 0, 4, 22, navy);
        box(x, 1, 1, 19, steel);
        c.save();
        c.translate(x, 20);
        c.rotate(.11 * math.sin(10 * t + i * .19));
        panel(-4, -1, 9, 6, steel);
        panel(-3, 0, 7, 4, white);
        c.drawPath(
          Path()
            ..moveTo(0, 4)
            ..lineTo(-10, 20)
            ..lineTo(10, 20)
            ..close(),
          Paint()
            ..color = paper
            ..style = PaintingStyle.stroke
            ..strokeJoin = StrokeJoin.round
            ..strokeWidth = 4,
        );
        c.restore();
      }
    }
    if (chase) {
      final x = 381 - 555 * ((t - .32) / .56).clamp(0.0, 1.0);
      box(x, 0, 13, 140, ink);
      box(x + 3, 0, 5, 140, navy);
      panel(x - 16, 22, 46, 25, white);
      box(x - 15, 39, 44, 6, line);
      arrow(x + 6, 30, ink);
    }
    if (fly) {
      box(0, 0, 336, 7, ink);
      box(0, 127, 336, 13, ink);
      for (int i = 0; i < 14; i++) {
        box(i * 26 - offset % 26, 128, 22, 2, gold);
      }
    }
    c.drawRect(
      area,
      Paint()
        ..shader = ui.Gradient.radial(
          const Offset(168, 70),
          194,
          [const Color(0x00091331), const Color(0x6a091331)],
          [.5, 1],
        ),
    );
  }
}
