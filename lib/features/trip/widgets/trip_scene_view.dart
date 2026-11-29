import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/pixel/pixel_scene.dart';
import '../../../core/services.dart';
import '../../../data/models/city.dart';
import 'side_train_view.dart' show SideTrainArt;

/// The picture at the top of the trip screen, in the look of the のりば:
/// at a station, that station's platform (the same scene as on のりば, the
/// train pulling in when the trip gets there); on the way, the view from the
/// cab, the track running ahead in the same perspective and pixel paint
/// (rendered in Blender, tools/blender/cabview.py), with the scenery set's
/// far picture behind it. Underground: a tunnel with its lamps rushing past.
class TripSceneView extends StatefulWidget {
  const TripSceneView({
    super.key,
    required this.city,
    required this.stationId,
    required this.lineId,
    required this.atStation,
    required this.underground,
    required this.lineColor,
    this.theme = 'city',
    this.electric = true,
    this.now,
  });

  final CityData city;

  /// The station the train is at, or has just left.
  final String stationId;
  final String lineId;
  final bool atStation;
  final bool underground;
  final Color lineColor;

  /// The scenery set (see sceneryFor), for the far picture and the cab's surroundings.
  final String theme;

  /// false: a line without overhead wires (no masts in the cab view).
  final bool electric;

  /// Only for tests and previews; defaults to Japan time now.
  final DateTime? now;

  /// Width / height of the picture.
  static const aspect = 2.4;

  @override
  State<TripSceneView> createState() => _TripSceneViewState();
}

class _TripSceneViewState extends State<TripSceneView> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  Duration _last = Duration.zero;
  final _frame = ValueNotifier<int>(0);

  /// Metres run (the cab view's frames follow it) and the speed now (m/s).
  double _metres = 0;
  double _speed = 0;
  double _time = 0;

  CabArt? _cab;
  ui.Image? _far;
  String? _farKey;

  DayPart get _part => dayPartOf(widget.now ?? DateTime.now().toUtc().add(const Duration(hours: 9)));

  @override
  void initState() {
    super.initState();
    _speed = widget.atStation ? 0 : _cruise;
    _ticker = createTicker(_tick)..start();
    _load();
  }

  @override
  void didUpdateWidget(TripSceneView old) {
    super.didUpdateWidget(old);
    _load();
  }

  void _load() {
    final part = _part;
    CabArt.load(widget.theme, part).then((c) {
      if (mounted) setState(() => _cab = c);
    });
    final key = '${widget.theme}/${part.name}';
    if (key != _farKey) {
      _farKey = key;
      SideTrainArt.loadWith(part, SceneArt.load, theme: widget.theme).then((a) async {
        final far = a.far ?? (await SideTrainArt.loadWith(part, SceneArt.load)).far;
        if (mounted && _farKey == key) setState(() => _far = far);
      });
    }
  }

  // A train passing the other way on a double line: when it started (in
  // [_time] seconds) and in which colours; the next one some while later.
  double? _passAt;
  int _livery = 0;
  double _nextPass = 20;
  final _rnd = math.Random();

  static const _cruise = 22.0; // m/s, about 80 km/h

  void _tick(Duration elapsed) {
    final dt = ((elapsed - _last).inMicroseconds / 1e6).clamp(0.0, 0.05);
    _last = elapsed;
    _time += dt;
    final target = widget.atStation ? 0.0 : _cruise;
    // Pulling away gently, braking a little harder.
    _speed = target > _speed ? math.min(target, _speed + 1.6 * dt) : math.max(target, _speed - 2.4 * dt);
    _metres += _speed * dt;
    final cab = _cab;
    if (cab != null && cab.passes.isNotEmpty && cab.twoTracks && !widget.underground && _speed > 8) {
      if (_passAt == null && _time >= _nextPass) {
        _passAt = _time;
        _livery = _rnd.nextInt(cab.passes.length);
      }
      if (_passAt != null && _time - _passAt! > cab.passSeconds) {
        _passAt = null;
        _nextPass = _time + 35 + _rnd.nextInt(45);
      }
    }
    _frame.value++;
  }

  @override
  void dispose() {
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final station = widget.city.station(widget.stationId);
    // The platform: the のりば scene of this station, with its name on the sign.
    final look = Services.my
        .lookFor(widget.stationId)
        .withUnderground(widget.underground)
        .withSign(StationSign(name: station.name.ja, sub: station.name.of('en').toUpperCase(), band: widget.lineColor));
    final platform = PixelSceneBanner(
      key: const ValueKey('platform'),
      lineColor: widget.lineColor,
      look: look,
      aspect: TripSceneView.aspect,
      arrivalKey: widget.stationId,
      weather: Services.weatherNow.value?.kind,
      now: widget.now,
    );
    final cab = RepaintBoundary(
      key: const ValueKey('cab'),
      child: AspectRatio(
        aspectRatio: TripSceneView.aspect,
        child: ValueListenableBuilder<int>(
          valueListenable: _frame,
          builder: (context, _, _) => CustomPaint(
            painter: _CabPainter(
              cab: _cab,
              far: _far,
              part: _part,
              metres: _metres,
              time: _time,
              speed: _speed,
              electric: widget.electric,
              underground: widget.underground,
              passing: _passAt == null || _cab == null ? null : _cab!.passFrame(_livery, _time - _passAt!),
            ),
          ),
        ),
      ),
    );
    // On the platform until the train has pulled away a little.
    final showPlatform = widget.atStation;
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: AnimatedSwitcher(duration: const Duration(milliseconds: 700), child: showPlatform ? platform : cab),
    );
  }
}

/// The Blender cab view: one atlas of frames per surroundings and time of
/// day, and one of the overhead masts and wires (tools/blender/pack_cabview.py).
class CabArt {
  CabArt._(this.env, this.frames, this.wires, this.passes, this.meta);

  final String env;
  final ui.Image frames;
  final ui.Image? wires;

  /// Trains passing the other way (one atlas per livery), for double lines.
  final List<ui.Image> passes;
  final Map<String, dynamic> meta;

  /// Every scene has two tracks: a train can pass the other way anywhere.
  bool get twoTracks => true;

  /// The cab scene for a scenery set (see sceneryFor).
  static String sceneOf(String theme) => switch (theme) {
    'city' => 'city',
    'oldtown' => 'oldtown',
    'country' || 'flower' || 'snow' => 'country',
    'seaside' || 'harbor' => 'seaside',
    'mountain' => 'mountain',
    _ => 'town',
  };
  Map<String, dynamic> get _pass => meta['pass'] as Map<String, dynamic>;

  /// How long one passes by (its frames at 20 a second).
  double get passSeconds => (_pass['frames'] as int) / 20;

  /// The frame of the passing train [seconds] after it appeared, or null when it is gone.
  (ui.Image, Rect)? passFrame(int livery, double seconds) {
    final n = _pass['frames'] as int, cols = _pass['cols'] as int;
    final f = (seconds * 20).floor();
    if (f < 0 || f >= n || livery >= passes.length) return null;
    return (
      passes[livery],
      Rect.fromLTWH(((f % cols) * w).toDouble(), ((f ~/ cols) * h).toDouble(), w.toDouble(), h.toDouble()),
    );
  }

  static final _cache = <String, Future<CabArt>>{};

  static Future<CabArt> load(String env, DayPart part) => _cache['$env/${part.name}'] ??= () async {
    const dir = 'assets/art/train3d';
    // tools/blender/pack_cabview3.py: 3D scenes with pixel textures; each scenery set has its own.
    final meta = jsonDecode(await rootBundle.loadString('$dir/cab3.json')) as Map<String, dynamic>;
    final scenes = (meta['scenes'] as List).cast<String>();
    final wanted = sceneOf(env);
    final set = scenes.contains(wanted) ? wanted : scenes.first;
    // Evening: the day frames, painted over with the evening light (see _CabPainter).
    final own = part == DayPart.evening && meta['eveningFromDay'] == true ? DayPart.day : part;
    final frames = await SceneArt.load('$dir/cab3_${set}_${own.name}.webp');
    ui.Image? wires;
    try {
      wires = await SceneArt.load('$dir/cab3_wires_${part.name}.webp');
    } catch (_) {}
    final passes = <ui.Image>[];
    for (final l in ((meta['pass'] as Map?)?['liveries'] as List? ?? const []).cast<String>()) {
      try {
        passes.add(await SceneArt.load('$dir/cab3_pass_${l}_${part.name}.webp'));
      } catch (_) {}
    }
    return CabArt._(env, frames, wires, passes, meta);
  }();

  int get w => meta['w'] as int;
  int get h => meta['h'] as int;
  int get count => meta['frames'] as int;
  int get cols => meta['cols'] as int;
  double get metres => (meta['metres'] as num).toDouble();

  Rect frameRect(double metresRun) {
    final f = ((metresRun % metres) / metres * count).floor() % count;
    return Rect.fromLTWH(((f % cols) * w).toDouble(), ((f ~/ cols) * h).toDouble(), w.toDouble(), h.toDouble());
  }
}

class _CabPainter extends CustomPainter {
  _CabPainter({
    required this.cab,
    required this.far,
    required this.part,
    required this.metres,
    required this.time,
    required this.speed,
    required this.electric,
    required this.underground,
    this.passing,
  });

  /// A train going the other way, this frame (drawn over the line, under the wires).
  final (ui.Image, Rect)? passing;

  final CabArt? cab;
  final ui.Image? far;
  final DayPart part;
  final double metres;
  final double time;
  final double speed;
  final bool electric;
  final bool underground;

  /// The grid: 384 x 160, the cab frames fill it (sky transparent).
  static const gridW = 384.0;
  static const gridH = gridW / TripSceneView.aspect;

  static Color _sky(DayPart p) => switch (p) {
    DayPart.day => const Color(0xFF8CCBF0),
    DayPart.evening => const Color(0xFFB07AA8),
    DayPart.night => const Color(0xFF141B3A),
  };

  Paint get _px => Paint()
    ..filterQuality = FilterQuality.none
    ..isAntiAlias = false;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.scale(size.width / gridW, size.height / gridH);
    if (underground) {
      _tunnel(canvas);
    } else {
      _outside(canvas);
    }
    canvas.restore();
  }

  void _outside(Canvas c) {
    final art = cab;
    final evening = part == DayPart.evening && art?.meta['eveningFromDay'] == true;
    // Where the track meets the sky in the frames.
    // In the frames' own pixels; the frames fill the view.
    final horizon = art == null ? gridH / 2 : (art.meta['horizon'] as num).toDouble() * gridH / art.h;
    c.drawRect(const Rect.fromLTWH(0, 0, gridW, gridH), Paint()..color = _sky(part));
    // The far scenery (a side-view panorama), drifting very slowly, standing on the horizon.
    final f = far;
    if (f != null) {
      final y = horizon + 4 - f.height;
      final dx = -(metres * 0.02) % f.width;
      for (var x = dx - f.width; x < gridW; x += f.width) {
        c.drawImage(f, Offset(x.floorToDouble(), y), _px);
      }
    }
    if (art == null) return;
    final src = art.frameRect(metres);
    const dst = Rect.fromLTWH(0, 0, gridW, gridH);
    // The evening on day frames: warm light, cooler shade.
    c.drawImageRect(
      art.frames,
      src,
      dst,
      evening ? (_px..colorFilter = const ColorFilter.mode(Color(0xFFF4C7B2), BlendMode.modulate)) : _px,
    );
    if (passing case (final img, final r)) c.drawImageRect(img, r, dst, _px);
    if (electric && art.wires != null) c.drawImageRect(art.wires!, src, dst, _px);
    // The cab's window frame: dark corners, as seen from the driver's seat.
    c.drawRect(
      const Rect.fromLTWH(0, 0, gridW, gridH),
      Paint()
        ..shader = ui.Gradient.radial(
          const Offset(gridW / 2, gridH * 0.55),
          gridW * 0.62,
          [const Color(0x00000000), Color.fromRGBO(8, 10, 20, part == DayPart.night ? 0.5 : 0.28)],
          [0.62, 1],
        ),
    );
  }

  /// A tunnel: the dark mouth ahead, lamps on both walls rushing towards us.
  void _tunnel(Canvas c) {
    c.drawRect(const Rect.fromLTWH(0, 0, gridW, gridH), Paint()..color = const Color(0xFF14161C));
    const vp = Offset(gridW / 2, gridH * 0.46);
    // Rings of the tunnel coming closer: each one's distance d (m) ahead.
    const spacing = 12.0;
    final first = metres % spacing;
    for (var i = 14; i >= 0; i--) {
      final d = i * spacing + spacing - first;
      if (d < 1.5) continue;
      final k = 30 / d; // perspective size
      final r = Rect.fromCenter(center: vp, width: 7.0 * k * 8, height: 5.6 * k * 8);
      final fade = (1 - d / (15 * spacing)).clamp(0.0, 1.0);
      c.drawRRect(
        RRect.fromRectAndRadius(r, Radius.circular(r.width * 0.45)),
        Paint()
          ..color = Color.fromRGBO(70, 74, 86, 0.25 + 0.5 * fade)
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1, k * 1.2),
      );
      // A lamp on each side wall of this ring.
      for (final side in [-1.0, 1.0]) {
        final p = Offset(vp.dx + side * r.width * 0.46, vp.dy - r.height * 0.1);
        c.drawCircle(p, math.max(0.8, k * 0.9), Paint()..color = Color.fromRGBO(255, 226, 160, 0.4 + 0.6 * fade));
      }
    }
    // The rails in the headlights.
    final rail = Paint()
      ..color = const Color(0xFF9AA0AE)
      ..strokeWidth = 1.5;
    for (final side in [-1.0, 1.0]) {
      c.drawLine(Offset(vp.dx + side * 1.5, vp.dy + 4), Offset(vp.dx + side * 70, gridH), rail);
    }
    c.drawRect(
      const Rect.fromLTWH(0, 0, gridW, gridH),
      Paint()..shader = ui.Gradient.radial(vp, gridW * 0.35, [const Color(0x22FFE6B0), const Color(0x00000000)]),
    );
  }

  @override
  bool shouldRepaint(_CabPainter old) => true;
}
