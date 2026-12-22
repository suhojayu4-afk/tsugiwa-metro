import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/japan_time.dart';
import '../../../core/pixel/pixel_scene.dart';
import '../../../core/services.dart';
import '../../../data/models/city.dart';
import 'cabin_scene.dart';
import 'side_train_view.dart' show SideTrainArt;
import 'tracking_intro.dart';

/// Which opening shots one tracking has used: at most one on the platform and
/// one at departure. Kept by the trip screen, not by the picture, which the
/// list throws away when it is scrolled out.
class TrackingShotLog {
  /// [onBoard]: started already on the train, so there is no wait to show.
  TrackingShotLog({bool onBoard = false}) : _waitDone = onBoard;

  bool _waitDone;
  bool _departed = false;

  /// null until the picture is first built, then whether it is in the list.
  bool? _shown;

  /// The picture moves or stops: the kind of shot to start now, if any.
  ({bool waiting})? _take({required bool atStation}) {
    if (_departed || (atStation && _waitDone)) return null;
    _waitDone = true;
    _departed = !atStation;
    return (waiting: atStation);
  }

  void _skipAll() => _waitDone = _departed = true;

  /// Follows the train while the picture is scrolled out of the list: a
  /// departure nobody saw is over, not saved up for later.
  void follow({required bool atStation}) {
    if (_shown == false && !atStation) _skipAll();
  }
}

/// Station platform when stopped. In supported regions, watch the view
/// from the passenger seat. Other cities retain the forward cab camera.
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
    this.destination,
    this.status,
    this.introShot,
    this.shotLog,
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
  final String? destination;
  final Widget? status;

  /// Pin one shot in preview renders. Normal trips use the shuffled deck.
  final TrackingShot? introShot;

  /// The tracking's record of shots; without one the picture keeps its own.
  final TrackingShotLog? shotLog;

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

  CabinArt? _passenger;
  CabinScene? _selection;
  bool _reduceMotion = false;
  CabArt? _cab;
  ui.Image? _far;

  /// The car's inside while under ground. Going under or coming up, the view
  /// before stays until the next one's pictures are in.
  WindowArt? _ride;
  TrackingShot? _shot;
  late final TrackingShotLog _log = widget.shotLog ?? TrackingShotLog();

  void _startShot() {
    if (_reduceMotion) {
      _shot = null;
      _log._skipAll();
      return;
    }
    if (_log._take(atStation: widget.atStation) case final take?) {
      _shot = widget.introShot ?? TrackingDeck.next(waiting: take.waiting);
    } else if (_log._departed && widget.atStation) {
      _shot = null;
    }
  }

  String? _farKey;

  DateTime get _now => widget.now ?? japanNow();
  DayPart get _part => dayPartOf(_now);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    _startShot();
  }

  @override
  void initState() {
    super.initState();
    _log._shown = true;
    _speed = widget.atStation ? 0 : _cruise;
    _ticker = createTicker(_tick)..start();
    _load();
  }

  @override
  void didUpdateWidget(TripSceneView old) {
    super.didUpdateWidget(old);
    _startShot();
    _load();
  }

  void _load() {
    final scene = cabinScene(
      widget.city, widget.stationId, _now.hour, widget.underground,
    );
    if (scene != null) {
      if (_selection == scene) return;
      _selection = scene;
      _farKey = null;
      _loadPassenger(scene);
      return;
    }
    _selection = null;
    _passenger = null;
    _loadCab();
  }

  Future<void> _loadPassenger(CabinScene scene) async {
    try {
      final art = await CabinArt.load(scene);
      if (mounted && _selection == scene) setState(() => _passenger = art);
    } catch (_) {
      if (!mounted || _selection != scene) return;
      setState(() => _passenger = null);
      _loadCab();
    }
  }

  void _loadCab() {
    final part = _part;
    final key = '${widget.theme}/${part.name}/${widget.underground}/${widget.electric}';
    if (key == _farKey) return;
    _farKey = key;
    if (widget.underground) {
      WindowRide.load(part, widget.theme).then((ride) {
        if (!mounted || _farKey != key) return;
        setState(() {
          _ride = ride;
          // Nothing of the open line shows now: let its big pictures go.
          _cab = null;
          _far = null;
          _passAt = null;
        });
      });
      return;
    }
    CabArt.load(widget.theme, part).then((c) {
      if (!mounted || _farKey != key) return;
      setState(() {
        _cab = c;
        _ride = null;
      });
    });
    _loadScenery(key, part);
  }

  Future<void> _loadScenery(String key, DayPart part) async {
    final theme = widget.theme;
    if (widget.underground) return;
    final far = await SceneArt.load(SideTrainArt.farAsset(part, theme))
        .catchError((_) => SceneArt.load(SideTrainArt.farAsset(part, 'city')));
    if (mounted && _farKey == key) setState(() => _far = far);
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
    final previous = (_time * 24).floor();
    final previousSecond = _time.floor();
    _time += dt;
    if (_selection != null && _time.floor() != previousSecond && _selection!.light != CabinLight.at(_now.hour)) {
      _load();
    }
    final target = widget.atStation ? 0.0 : _cruise;
    // Pulling away gently, braking a little harder.
    _speed = target > _speed ? math.min(target, _speed + 1.6 * dt) : math.max(target, _speed - 2.4 * dt);
    if (_passenger != null) {
      if (!_reduceMotion) {
        _metres += _speed * dt;
        if (_speed > 0 && (_time * 24).floor() != previous) _frame.value++;
      }
      return;
    }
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
    _log._shown = false;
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
            painter: _passenger != null
                ? CabinPainter(_passenger!, _metres, Services.weatherNow.value?.kind)
                : _ride != null
                ? WindowRide(
                    _ride!,
                    metres: _reduceMotion ? 0 : _metres,
                    time: _reduceMotion ? 0 : _time,
                    speed: _reduceMotion ? 0 : _speed,
                    cruise: _cruise,
                  )
                : _CabPainter(
                    cab: _cab,
                    far: _far,
                    part: _part,
                    metres: _metres,
                    time: _time,
                    speed: _speed,
                    electric: widget.electric,
                    underground: widget.underground && _cab == null,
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
      child: Stack(
        children: [
          AnimatedSwitcher(duration: const Duration(milliseconds: 700), child: showPlatform ? platform : cab),
          if (widget.status case final status?)
            Positioned(
              left: 8,
              top: 8,
              child: AnimatedOpacity(
                opacity: _shot == null ? 1 : 0,
                duration: _reduceMotion || _shot != null ? Duration.zero : const Duration(milliseconds: 160),
                child: status,
              ),
            ),
          if (_shot case final shot?)
            Positioned.fill(
              child: TripOpening(
                key: ValueKey(shot),
                shot: shot,
                part: _part,
                theme: widget.theme,
                underground: widget.underground,
                electric: widget.electric,
                line: widget.lineColor,
                origin: station.name.ja,
                roman: station.name.of('en').toUpperCase(),
                destination: widget.destination ?? station.name.ja,
                now: _now,
                onEnd: () {
                  if (mounted && _shot == shot) setState(() => _shot = null);
                },
              ),
            ),
        ],
      ),
    );
  }
}

/// The Blender cab view: one atlas of frames per surroundings and time of
/// day, and one of the overhead masts and wires (tools/blender/pack_cabview.py).
class CabArt {
  CabArt._(this.env, this.set, this.frames, this.wires, this.passes, this.meta);

  final String env;

  /// Which frames these are (`town_day`).
  final String set;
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

  /// The surroundings seen last, oldest first. One is about 20 MB once
  /// decoded, so only the newest [keep] stay (a dropped one is not disposed:
  /// a view still showing it keeps drawing it).
  static final _cache = <String, Future<CabArt>>{};
  static const keep = 2;

  @visibleForTesting
  static int get cachedCount => _cache.length;

  static String _framesAsset(String key) => 'assets/art/train3d/cab3_$key.webp';

  static Future<CabArt> load(String env, DayPart part) {
    final key = '$env/${part.name}';
    final art = _cache.remove(key) ?? _read(env, part);
    _cache[key] = art;
    while (_cache.length > keep) {
      _cache.remove(_cache.keys.first)!.then((a) => SceneArt.forget(_framesAsset(a.set)), onError: (_) {});
    }
    return art;
  }

  static Future<CabArt> _read(String env, DayPart part) async {
    const dir = 'assets/art/train3d';
    // tools/blender/pack_cabview3.py: 3D scenes with pixel textures; each scenery set has its own.
    final meta = jsonDecode(await rootBundle.loadString('$dir/cab3.json')) as Map<String, dynamic>;
    final scenes = (meta['scenes'] as List).cast<String>();
    final wanted = sceneOf(env);
    final set = scenes.contains(wanted) ? wanted : scenes.first;
    // Evening: the day frames, painted over with the evening light (see _CabPainter).
    final own = part == DayPart.evening && meta['eveningFromDay'] == true ? DayPart.day : part;
    final frames = await SceneArt.load(_framesAsset('${set}_${own.name}'));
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
    return CabArt._(env, '${set}_${own.name}', frames, wires, passes, meta);
  }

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
      // The car's inside is still loading.
      canvas.drawRect(const Rect.fromLTWH(0, 0, gridW, gridH), Paint()..color = const Color(0xFF14161C));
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

  @override
  bool shouldRepaint(_CabPainter old) => true;
}
