import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../../core/pixel/pixel_scene.dart';
import 'side_train_view.dart';

part 'tracking_shots.dart';

/// The layers of a shot looking out of the train's window (cut by
/// tools/cut_window_view.py): the inside of the car with clear glass, its
/// hanging straps, and what passes outside. Only what the shot needs is loaded.
class WindowArt {
  WindowArt._(this.inside, this.straps, this._layers);
  final ui.Image inside, straps;
  final Map<String, ui.Image> _layers;

  ui.Image? get far => _layers['far'];
  ui.Image? get mid => _layers['mid'];
  ui.Image? get tunnel => _layers['tunnel'];
  ui.Image? get platform => _layers['platform'];
  ui.Image? get signal => _layers['signal'];
  ui.Image? get express => _layers['express'];
  ui.Image? get expressStripe => _layers['stripe'];
  ui.Image? get expressGlass => _layers['glass'];

  static const _dir = 'assets/art/window';

  static Future<WindowArt> load(DayPart part, String theme, bool underground, TrackingShot shot) async {
    final light = underground ? DayPart.night.name : part.name;
    final names = {
      'inside': '$_dir/inside_$light.webp',
      'straps': '$_dir/strap_$light.webp',
      if (underground) 'tunnel': '$_dir/tunnel.webp',
      if (!underground) 'far': '$_dir/far_${theme}_${part.name}.webp',
      if (!underground) 'mid': SideTrainArt.midAsset(part, theme),
      if (shot == TrackingShot.platform) 'platform': '$_dir/platform_${underground ? 'ug' : part.name}.webp',
      if (shot == TrackingShot.signal) 'signal': '$_dir/signal.webp',
      if (shot == TrackingShot.express) ...{
        'express': '$_dir/express.webp',
        'stripe': '$_dir/express_stripe.webp',
        'glass': '$_dir/express_glass.webp',
      },
    };
    final images = await Future.wait(names.values.map(SceneArt.load));
    final layers = Map.fromIterables(names.keys, images);
    return WindowArt._(layers.remove('inside')!, layers.remove('straps')!, layers);
  }
}

/// How long a shot at the window plays; the view outside needs its time.
const _windowMs = 3400;

/// The inside of the car with its straps, and the glass a view is drawn behind.
abstract class _Window extends CustomPainter {
  _Window(this.art);
  final WindowArt art;

  static const w = 384.0, h = 160.0;

  /// The glass on that grid.
  static const glass = Rect.fromLTRB(16, 29, 364, 153);
  static const _plain = Color(0xffffffff);
  static const _ink = Color(0xff261a3a);

  /// How far the train has run, in art pixels.
  double get run;

  /// Art pixels between the rail joints that rock the car.
  double get joint => 90;

  /// How far strap [i] leans (degrees), and the ring under it.
  double lean(int i);
  double ring(int i);

  /// Draws the view; returns how much it darkens the car.
  double _outside(Canvas c, double bob);

  /// The tunnel's wall running past; between its lamps the car falls a little darker.
  double _tunnel(Canvas c, ui.Image wall, double bob) {
    _tile(c, wall, -run * 1.5, 30 + bob);
    return .06 + .06 * math.sin(run * 1.5 * 4 * math.pi / wall.width);
  }

  final _p = Paint()
    ..isAntiAlias = false
    ..filterQuality = FilterQuality.none;

  void _put(Canvas c, ui.Image img, double x, double y, {Color tint = _plain, Rect? src, bool flip = false}) {
    final from = src ?? Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble());
    final to = Rect.fromLTWH(x.roundToDouble(), y.roundToDouble(), from.width, from.height);
    if (to.right <= 0 || to.left >= w) return;
    _p
      ..color = _plain
      ..colorFilter = tint == _plain ? null : ColorFilter.mode(tint, BlendMode.modulate);
    if (!flip) {
      c.drawImageRect(img, from, to, _p);
    } else {
      c.save();
      c.translate(to.left + to.right, 0);
      c.scale(-1, 1);
      c.drawImageRect(img, from, to, _p);
      c.restore();
    }
    _p.colorFilter = null;
  }

  void _tile(Canvas c, ui.Image img, double x, double y) {
    for (double at = x.roundToDouble() % img.width - img.width; at < w; at += img.width) {
      _put(c, img, at, y);
    }
  }

  void _box(Canvas c, double x, double y, double bw, double bh, Color col) {
    c.drawRect(Rect.fromLTWH(x.roundToDouble(), y, bw, bh), _p..color = col);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final c = canvas;
    c.save();
    c.scale(size.width / w, size.height / h);
    c.clipRect(const Rect.fromLTWH(0, 0, w, h));
    // The body rocks on the rail joints: outside it all moves a pixel.
    final bob = run > 20 && (run / joint) % 1 < .12 ? 1.0 : 0.0;
    c.save();
    c.clipRect(glass);
    final shade = _outside(c, bob);
    c.restore();
    final light = 1 - (shade * 12).round() / 12;
    final tint = Color.from(alpha: 1, red: light, green: light, blue: math.min(1, light * 1.05));
    _put(c, art.inside, 0, 0, tint: tint);
    for (int i = 0; i < 3; i++) {
      _strap(c, i, tint);
    }
    c.drawRect(
      const Rect.fromLTWH(0, 0, w, h),
      Paint()
        ..shader = ui.Gradient.radial(
          const Offset(w / 2, h / 2),
          220,
          [const Color(0x00000000), const Color(0x40201939)],
          [.62, 1],
        ),
    );
    c.restore();
  }

  /// A strap and, below it, its ring.
  void _strap(Canvas c, int i, Color tint) {
    final a = lean(i), b = ring(i) * 1.3;
    final col = (a.round() + 8).clamp(0, 16), row = ((b - a).round() + 4).clamp(0, 8);
    _put(
      c,
      art.straps,
      const [74.0, 184.0, 300.0][i],
      0,
      tint: tint,
      src: Rect.fromLTWH(col * 48.0, row * 30.0, 48, 30),
    );
  }
}

/// The ride through a tunnel, seen from inside the car: goes on as long as
/// the train is under ground.
class WindowRide extends _Window {
  WindowRide(super.art, {required this.metres, required this.time, required this.speed, required this.cruise});
  final double metres, time, speed, cruise;

  static Future<WindowArt> load(DayPart part, String theme) => WindowArt.load(part, theme, true, TrackingShot.orbit);

  // About as fast at full speed as the opening shot is when it ends.
  @override
  double get run => metres * 8;
  @override
  double get joint => 230;

  @override
  double _outside(Canvas c, double bob) => _tunnel(c, art.tunnel!, bob);

  @override
  double lean(int i) => _lean(time, i);
  @override
  double ring(int i) => _lean(time - .13, i);

  /// Hanging back while the train gains speed, then swaying gently with it.
  double _lean(double at, int i) {
    final v = (speed / cruise).clamp(0.0, 1.0);
    final gaining = ((cruise - speed) / 4).clamp(0.0, 1.0) * (speed / 1.5).clamp(0.0, 1.0);
    return v * (1.7 * math.sin(at * 2.1 - i * .5) + .8 * math.sin(at * 4.7 + i * 1.7)) - 2.6 * gaining;
  }

  @override
  bool shouldRepaint(WindowRide old) =>
      old.art != art || old.metres != metres || old.time != time || old.speed != speed;
}

/// Looking out of the window as the train pulls away (orbit), waits for the
/// signal, leaves the platform, or meets an express.
class _WindowView extends _Window {
  _WindowView(super.art, this.start, this.t);
  final TripOpening start;
  final double t;

  TrackingShot get shot => start.shot;
  bool get dark => start.underground || start.part == DayPart.night;

  /// Seconds into the shot.
  double get s => t * _windowMs / 1000;

  /// When the signal turns to go, and when the express is alongside.
  static const go = .65, meet = .75;

  @override
  double get run => switch (shot) {
    TrackingShot.platform => 8 * s + 46 * s * s,
    TrackingShot.express => 150 * s,
    TrackingShot.signal => s < go ? 0 : 30 * (s - go) * (s - go),
    _ => 14 * s + 22 * s * s,
  };

  /// The express's nose; it comes from the right and is four cars long.
  double get nose => 384 - 1250 * (s - meet);
  static const _car = 262.0, _expressEnd = 384 + 3 * _car;
  bool get alongside => shot == TrackingShot.express && nose < 340 && nose + _expressEnd > 40;

  @override
  double _outside(Canvas c, double bob) {
    var shade = 0.0;
    if (art.tunnel case final wall?) {
      final between = _tunnel(c, wall, bob);
      if (shot != TrackingShot.platform || run > 300) shade = between;
    } else {
      // The far side hardly moves; mirrored beside itself, so there is one sun.
      final x = -68 - run * .03;
      _put(c, art.far!, x, 14);
      _put(c, art.far!, x + 384, 14, flip: true);
      _tile(c, art.mid!, 60 - run, _Window.glass.bottom + 9 - art.mid!.height + bob);
      if (start.electric) {
        for (double at = (330 - run * 2) % 560 - 40; at < _Window.w; at += 560) {
          if (shot == TrackingShot.platform && run < 330) break;
          _box(c, at - 2, 0, 9, _Window.h, const Color(0x66261a3a));
          _box(c, at, 0, 5, _Window.h, _Window._ink);
          _box(c, at + 5, 39 + bob, 42, 3, _Window._ink);
          _box(c, at + 5, 50 + bob, 26, 2, _Window._ink);
          _box(c, at + 29, 42 + bob, 2, 8, _Window._ink);
          shade = math.max(shade, .16 * (1 - (at - 150).abs() / 80));
        }
      }
    }
    if (art.platform case final deck?) _platform(c, deck, bob);
    if (art.signal case final post?) _signal(c, post, bob);
    if (art.express != null) _express(c);
    return alongside ? (dark ? .10 : .24) : shade;
  }

  /// The platform slides away with its name board and the people on it.
  void _platform(Canvas c, ui.Image deck, double bob) {
    final ug = start.underground;
    final x = 12 - run, y = _Window.glass.bottom - deck.height + bob;
    if (x + deck.width < _Window.glass.left) return;
    if (ug) _box(c, x, 0, deck.width.toDouble(), y, _Window._ink);
    _put(c, deck, x, y);
    _box(c, x + deck.width, 0, 3, _Window.h, _Window._ink);
    // The white of the board, from the raw pictures.
    final board = ug ? const Rect.fromLTWH(119, 28, 70, 24) : const Rect.fromLTWH(116, 27, 76, 15);
    final at = board.shift(Offset(x.roundToDouble(), y));
    _type(c, start.origin, at.center.translate(0, ug ? -3 : 0), ug ? 15 : 13, at.width - 6, 'DotGothic16');
    if (ug) _type(c, start.roman, at.center.translate(0, 8), 7, at.width - 6, 'Galmuri11');
  }

  /// The signal by the track turns from stop to go, and the train sets off.
  void _signal(Canvas c, ui.Image post, double bob) {
    final x = (92 - run * 2.2).roundToDouble(), y = 34 + bob;
    if (x < -80) return;
    _put(
      c,
      post,
      x,
      y,
      tint: switch (start.part) {
        _ when dark => const Color(0xffa3a0c4),
        DayPart.evening => const Color(0xffffdcc8),
        _ => _Window._plain,
      },
    );
    final green = s > go - .15;
    final lamp = Offset(x + 20, y + (green ? 26 : 77));
    final col = green ? const Color(0xff4dffc4) : const Color(0xffff4a3d);
    for (int j = -7; j <= 7; j++) {
      final half = math.sqrt(56 - j * j).floorToDouble();
      _box(c, lamp.dx - half, lamp.dy + j, half * 2, 1, col);
    }
    _box(c, lamp.dx - 3, lamp.dy - 3, 6, 6, Color.lerp(col, _Window._plain, .7)!);
    _box(c, lamp.dx - 5, lamp.dy - 5, 2, 2, _Window._plain);
    c.drawCircle(
      lamp,
      34,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = ui.Gradient.radial(lamp, 34, [col.withAlpha(120), col.withAlpha(0)]),
    );
  }

  void _type(Canvas c, String text, Offset at, double size, double width, String font) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(fontFamily: font, fontSize: size, height: 1, color: const Color(0xff1d2742)),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    c.save();
    c.translate(at.dx, at.dy);
    c.scale(math.min(1, width / math.max(1, tp.width)));
    tp.paint(c, Offset(-tp.width / 2, -tp.height / 2));
    tp.dispose();
    c.restore();
  }

  void _express(Canvas c) {
    final x = nose;
    if (x > _Window.w || x + _expressEnd < 0) return;
    final y = _Window.glass.bottom - art.express!.height + 2 + (s * 40).floor() % 2;
    final tint = switch (start.part) {
      _ when start.underground => const Color(0xff8f88ab),
      DayPart.night => const Color(0xff777cb4),
      DayPart.evening => const Color(0xffffd0b4),
      DayPart.day => _Window._plain,
    };
    void car(double at, Rect? src) {
      _put(c, art.express!, at, y, tint: tint, src: src);
      _put(c, art.expressStripe!, at, y, tint: Color.lerp(start.line, _Window._ink, dark ? .3 : 0)!, src: src);
      if (dark || start.part == DayPart.evening) _put(c, art.expressGlass!, at, y, src: src);
    }

    car(x, null);
    for (int i = 0; i < 3; i++) {
      final at = x + 384 + i * _car;
      car(at, Rect.fromLTWH(384 - _car, 0, _car, art.express!.height.toDouble()));
      _box(c, at - 3, y + 4, 6, 80, _Window._ink);
    }
    // Its speed: light dragged along the side.
    for (int i = 0; i < 22; i++) {
      final long = 40.0 + i * 37 % 90;
      final sx = (i * 97 - s * 2100) % (_Window.w + 140) - 140;
      if (sx < x + 30 || sx + long > x + _expressEnd) continue;
      _box(c, sx, y + 6 + (i * 29 % 84), long, i % 5 == 0 ? 2 : 1, Color.fromRGBO(255, 250, 235, .14 + .2 * (i % 4) / 3));
    }
    if (dark && x > 60) {
      final lamp = Offset(x + 8, y + 78);
      c.drawCircle(
        lamp,
        54,
        Paint()
          ..blendMode = BlendMode.plus
          ..shader = ui.Gradient.radial(lamp, 54, [const Color(0x99fff0c0), const Color(0x00fff0c0)]),
      );
    }
  }

  @override
  double lean(int i) => _lean(s, i);
  @override
  double ring(int i) => _lean(s - .13, i);

  /// Hanging back as the train pulls away and swinging on; the ring a moment later.
  double _lean(double at, int i) {
    final from = shot == TrackingShot.signal ? go : 0.0;
    final u = at - from - i * .06;
    var a = .5 * math.sin(at * 9 + i * 1.7);
    if (shot == TrackingShot.express) {
      a += 2.6 * math.sin(at * 4.1 - i * .5);
      final hit = at - meet - .05 - i * .05; // the gust as it meets us
      if (hit > 0) a += 4.6 * math.exp(-hit * 1.1) * math.sin(hit * 8.5);
    } else if (u > 0) {
      a -= 4.2 * (1 - 1.35 * math.exp(-.45 * u) * math.cos(4.6 * u)) - 1.5 * math.exp(-3 * u);
    }
    return a;
  }

  @override
  bool shouldRepaint(_WindowView old) => old.t != t || old.art != art || old.start != start;
}
