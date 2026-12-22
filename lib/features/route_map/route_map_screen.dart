import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/localized_text.dart';
import '../../core/pixel/pixel_ui.dart';
import '../../core/services.dart';
import '../../data/models/city.dart';
import '../../data/models/rail_line.dart';
import '../../data/models/route_map.dart';
import '../../data/my_store.dart';
import '../../l10n/app_localizations.dart';
import '../platform/nearest_station.dart';
import '../trip/trip_estimator.dart' show GpsFix;
import '../platform/station_picker.dart';
import '../trip/route_finder.dart';
import '../../core/japan_time.dart';
import '../guide/guide_data.dart';
import '../guide/station_tips.dart';
import 'landmark_sheet.dart';
import 'map_seasons.dart';
import 'my_location.dart';
import '../trip/train_sheet.dart';
import 'map_trains.dart';

/// Called when the user picks "出発にする" (from = true) or "到着にする".
typedef UseStation = void Function(String stationId, {required bool from});

/// 路線図 tab: a flat pixel-terrain map with clean straight / 45° lines and
/// 3D pixel landmarks. Pinch to zoom; one tap zooms in there; tapping a
/// station opens its card (transfers, tips, set as start / destination).
class RouteMapScreen extends StatefulWidget {
  const RouteMapScreen({super.key, required this.city, this.onUseStation});
  final CityData city;
  final UseStation? onUseStation;

  @override
  State<RouteMapScreen> createState() => _RouteMapScreenState();
}

class _RouteMapScreenState extends State<RouteMapScreen> with TickerProviderStateMixin {
  /// Drives the twinkling sea glints (stops while the tab is hidden).
  late final AnimationController _twinkle = AnimationController(vsync: this, duration: const Duration(seconds: 6))
    ..repeat();

  static const _cycleFrames = 32;

  // Repaint the scenery only when its sprite frame actually changes.
  final _scenery = ValueNotifier<double>(0);
  late final Ticker _sceneryTicker = createTicker((elapsed) {
    _scenery.value = (elapsed.inMilliseconds ~/ 140) % _cycleFrames / _cycleFrames;
  });

  final _controller = TransformationController();
  late final AnimationController _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 380));
  Animation<Matrix4>? _zoom;

  RouteMapData? _map;
  ui.Image? _terrain;
  ui.FragmentProgram? _detail;
  ui.Image? _outer;
  final _landmarkImages = <String, ui.Image>{};

  /// Sticker pictures for the stickers stuck on stations (after trips).
  final Map<String, ui.Image> _stickerImages = {};
  Size? _viewport;
  bool _fitted = false;
  String? _selected;
  String? _focusLine;

  /// Estimated trains on the lines (from the timetables).
  TrainSim? _sim;

  /// Ticks about 20 times a second for the trains (the ticker stops while
  /// the tab is hidden).
  final _trainTick = ValueNotifier<int>(0);
  Duration _lastTrainFrame = Duration.zero;
  late final Ticker _trainTicker = createTicker((e) {
    if (e - _lastTrainFrame < const Duration(milliseconds: 50)) return;
    _lastTrainFrame = e;
    _trainTick.value++;
  });

  /// Where the user is, once 現在地 was pressed: the spot on the map, how
  /// sure the fix is, and which way the phone points (followed while the
  /// map is open).
  MapPlace? _me;
  double _meAccuracy = 0;
  double? _meHeading;
  bool _locatingMe = false;
  StreamSubscription<GpsFix>? _meFixes;
  StreamSubscription<double>? _meHeadings;

  /// The route set on のりば, on the map; hidden by the user with the eye button.
  RouteOnMap? _route;
  String? _routeKey;
  bool _routeHidden = false;

  /// Night map: on by itself after dark in Japan; the moon button flips it.
  bool? _nightOverride;
  Timer? _minute;
  static bool nightAt(DateTime now) {
    final h = now.toUtc().add(const Duration(hours: 9)).hour;
    return h >= 18 || h < 5;
  }

  bool get _night => _nightOverride ?? nightAt(DateTime.now());

  /// The ground at night: dark navy, water deeper, parks dark green.
  static const _nightGround = ColorFilter.matrix([
    0.36, 0, 0, 0, 8, //
    0, 0.38, 0, 0, 12,
    0.16, 0, 0.36, 0, 30,
    0, 0, 0, 1, 0,
  ]);

  /// 「現在地」: the nearest station, shown on the map.
  Future<void> _goToMe() async {
    // One search at a time: the fix can take 10 s, and each extra tap used to
    // start another and stack its message.
    if (_locatingMe) return;
    _locatingMe = true;
    final t = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    GpsFix? found;
    try {
      found = await Services.location.currentFix();
    } finally {
      // Also after an error: the button must never stay dead.
      _locatingMe = false;
    }
    if (!mounted) return;
    final fix = found;
    if (fix == null) {
      messenger.showSnackBar(SnackBar(content: Text(t.locationOff)));
      return;
    }
    // Anywhere on the map, not only by a station: the user finds the way from there.
    final near = nearestStation(widget.city, fix.lat, fix.lng, maxMeters: _meReach);
    final stops = near == null ? const <MapStop>[] : _map!.stopsOf(near.station.id);
    final place = placeOnMap(widget.city, _map!, fix.lat, fix.lng, maxMeters: _meReach);
    if (near == null || stops.isEmpty || place == null) {
      // Somewhere else: no marker on this city's map.
      _meFixes?.cancel();
      _meHeadings?.cancel();
      setState(() => _me = null);
      messenger.showSnackBar(SnackBar(content: Text(t.nearestNone)));
      return;
    }
    setState(() {
      _selected = near.station.id;
      _me = place;
      _meAccuracy = fix.accuracyM;
    });
    _followMe();
    // The user's own spot in the middle, the nearest station beside it.
    final s = math.min(math.max(_scale, 1.4), _maxScaleAt(place.position));
    _animateTo(_matrixFor(place.position, s));
    final name = near.station.name.of(langOf(context));
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          near.meters <= 3000
              ? t.nearestFound(name, near.meters.round())
              : t.nearestFar(name, (near.meters / 1000).toStringAsFixed(1)),
        ),
      ),
    );
  }

  /// How far from the city's stations the user is still shown on its map.
  static const _meReach = 60000.0;

  /// Keeps the marker where the user is and turned the way the phone
  /// points, while the map is open.
  void _followMe() {
    final map = _map;
    if (map == null) return;
    _meFixes ??= Services.location.watch().listen((fix) {
      final place = placeOnMap(widget.city, map, fix.lat, fix.lng, maxMeters: _meReach);
      if (!mounted || place == null) return;
      setState(() {
        _me = place;
        _meAccuracy = fix.accuracyM;
      });
    }, onError: (_) {});
    _meHeadings ??= Services.location.heading().listen((h) {
      // Small wobbles of the compass are not worth a repaint.
      final old = _meHeading;
      if (!mounted || (old != null && ((h - old + 540) % 360 - 180).abs() < 2)) return;
      setState(() => _meHeading = h);
    }, onError: (_) {});
  }

  /// Landmark notes and nearest stations, by picture name.
  Map<String, LandmarkInfo> _lmInfo = const {};

  /// Seasonal decorations (初詣, 桜, 花火, 紅葉, イルミネーション; map_seasons.dart).
  MapSeasons _seasons = MapSeasons.empty;

  static const _maxScale = 4.0;

  /// Where the buttons may begin: under the top bar.
  static const _controlsTop = 84.0;

  @override
  void initState() {
    super.initState();
    _anim.addListener(() {
      final z = _zoom;
      if (z != null) _controller.value = z.value;
    });
    _controller.addListener(_keepOuterZoom);
    _controller.addListener(_keepInside);
    _controller.addListener(_loadTiles);
    Services.chosenRoute.addListener(_onRoute);
    Services.stickers.addListener(_onStickers);
    _onStickers();
    Services.my.addListener(_onStamps);
    GuideData.load(widget.city.id).then((g) {
      if (mounted) setState(() => _guide = g);
    });
    _trainTicker.start();
    // The night map comes on by itself at dusk.
    _minute = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted && _nightOverride == null) setState(() {});
    });
    _load();
    ui.FragmentProgram.fromAsset('shaders/map_ground.frag').then((program) {
      if (mounted) setState(() => _detail = program);
    }, onError: (Object error) {
      debugPrint('Using plain terrain tiles: $error');
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      if (_sceneryTicker.isActive) _sceneryTicker.stop();
      _scenery.value = 0;
    } else if (!_sceneryTicker.isActive) {
      _sceneryTicker.start();
    }
  }

  /// The small picture of all Kanto: shown at once, while the map itself loads.
  static const _overviewAsset = 'assets/art/map_overview.png';
  ui.Image? _preview;

  /// Goes up with every batch of pictures that comes in (the painters redraw).
  int _art = 0;

  /// The map is on screen as soon as its data and the overview picture are
  /// in (ground, lines, stations, names); the landmark and scenery pictures,
  /// the trains and the seasonal spots follow without holding it back.
  Future<void> _load() async {
    final preview = _image(_overviewAsset).then<ui.Image?>((img) {
      if (!mounted) {
        img.dispose();
        return null;
      }
      if (_map == null) setState(() => _preview = img);
      return img;
    }, onError: (_) => null);
    final map = await RouteMapData.load(widget.city.id);
    final first = await preview;
    final useFirst = first != null && map.terrainImage == _overviewAsset;
    final terrain = useFirst ? first : await _image(map.terrainImage);
    final outer = map.outer == null ? null : await _image(map.outer!.image);
    if (!mounted) {
      // The preview itself went with the screen (dispose).
      if (!useFirst) terrain.dispose();
      outer?.dispose();
      return;
    }
    setState(() {
      _map = map;
      _terrain = terrain;
      _outer = outer;
      _preview = null;
    });
    // Only now: the preview was on screen until the map took its place.
    if (!useFirst) first?.dispose();
    _onRoute();
    // The trains, once the map has been drawn.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _sim = TrainSim(map, widget.city));
    });
    // The pictures, all at once (they are small) instead of one after another.
    final pictures = {
      for (final lm in map.landmarks) lm.image,
      for (final d in map.decor) d.image,
      ...MapSeasons.images,
      ...MapSeasons.landmarkArt,
    };
    final art =
        Future.wait([
          for (final p in pictures)
            _image(p).then<void>(
              (img) {
                if (!mounted) {
                  img.dispose();
                  return;
                }
                _landmarkImages[p]?.dispose();
                _landmarkImages[p] = img;
              },
              onError: (_) {
                // A picture missing from the app: drawn without it.
              },
            ),
        ]).then((_) {
          if (mounted) setState(() => _art++);
        });
    final info = loadLandmarkInfo(widget.city.id).then((info) {
      if (mounted) setState(() => _lmInfo = info);
    });
    // Seasonal decorations: room for each is found off the UI thread.
    final seasons =
        MapSeasons.load(
          widget.city.id,
          map,
          nameEms: {for (final id in map.stations.keys) id: stationNameEms(widget.city, id)},
        ).then((seasons) {
          if (mounted) setState(() => _seasons = seasons);
        });
    await Future.wait([art, info, seasons]);
  }

  // ---------------- my route ----------------

  /// A new route on のりば: draw it and show all of it.
  void _onRoute() {
    final map = _map, r = Services.chosenRoute.value;
    if (map == null || r?.key == _routeKey) return;
    setState(() {
      _routeKey = r?.key;
      _routeHidden = false;
      _route = r == null ? null : RouteOnMap.build(map, widget.city, r);
    });
    if (_route != null && _fitted && _viewport != null) _showRoute(animate: false);
  }

  bool get _routeOn => _route != null && !_routeHidden;

  /// Zoom to the whole route, above the route bar.
  void _showRoute({bool animate = true}) {
    final route = _route, vp = _viewport;
    if (route == null || vp == null) return;
    final b = route.bounds.inflate(70);
    final s = math
        .min((vp.width - 60) / b.width, (vp.height - 280) / b.height)
        .clamp(_minScaleIn(), math.max(_minScaleIn(), math.min(2.2, _maxScaleAt(b.center))))
        .toDouble();
    final m = _matrixFor(b.center, s, screenAt: Offset(vp.width / 2, vp.height / 2 + 10));
    if (animate) {
      _animateTo(m);
    } else {
      _controller.value = m;
    }
  }

  /// How strongly a line's trains are drawn: the route's lines, or the
  /// focused ones, stand out.
  double _trainAlpha(String lineId) {
    final route = _route;
    if (route != null && !_routeHidden) return route.legs.any((l) => l.lineId == lineId) ? 1 : 0.28;
    final f = _focusLine;
    if (f == null || f == lineId) return 1;
    if (f.startsWith('g:') && widget.city.line(lineId).group == f.substring(2)) return 1;
    return 0.2;
  }

  static Future<ui.Image> _image(String asset) async {
    final data = await rootBundle.load(asset);
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }

  /// Loads the pictures of the stickers stuck on stations, then redraws.
  // ---------------- sightseeing courses ----------------

  GuideData _guide = const GuideData();

  /// The course shown on the map (numbered stops), or null.
  GuideCourse? _course;

  Future<void> _openCourses() async {
    final picked = await showModalBottomSheet<GuideCourse>(
      context: context,
      isScrollControlled: true,
      backgroundColor: PixelColors.card,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (_) => _CourseSheet(city: widget.city, courses: _guide.courses),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _course = picked;
      _stampMode = false;
    });
    _showCourse();
  }

  /// Zoom to the whole course.
  void _showCourse() {
    final c = _course, map = _map, vp = _viewport;
    if (c == null || map == null || vp == null) return;
    Rect? box;
    for (final st in c.stops) {
      final p = map.stopsOf(st.station).firstOrNull?.position;
      if (p == null) continue;
      final r = Rect.fromCircle(center: p, radius: 1);
      box = box == null ? r : box.expandToInclude(r);
    }
    if (box == null) return;
    final b = box.inflate(120);
    final s = math
        .min((vp.width - 60) / b.width, (vp.height - 280) / b.height)
        .clamp(_minScaleIn(), math.max(_minScaleIn(), math.min(2.0, _maxScaleAt(b.center))))
        .toDouble();
    _animateTo(_matrixFor(b.center, s, screenAt: Offset(vp.width / 2, vp.height / 2 + 10)));
  }

  // ---------------- stamp map ----------------

  /// Stamp map: visited stations in gold, ★ where the user stayed, finished
  /// lines glowing; the rest faded.
  bool _stampMode = false;

  /// Lines with every station stamped.
  Set<String> _doneLines = const {};

  /// Station names: Japanese first (signs in Japan) or the app's language
  /// first. Null = by the language (Japanese for ja, else the language).
  bool? _namesJa;

  void _onStamps() {
    if (!mounted) return;
    final my = Services.my;
    setState(
      () => _doneLines = {
        for (final l in widget.city.lines)
          if (my.lineComplete(l.id)) l.id,
      },
    );
  }

  Future<void> _onStickers() async {
    await Services.stickers.load();
    for (final name in Services.stickers.marks.values.toSet()) {
      if (_stickerImages.containsKey(name)) continue;
      try {
        final img = await _image('assets/art/stickers/$name.png');
        if (!mounted) {
          img.dispose();
          return;
        }
        _stickerImages[name] = img;
      } catch (_) {
        // A sticker that is gone from the app: skip it.
      }
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _anim.dispose();
    _twinkle.dispose();
    _sceneryTicker.dispose();
    _scenery.dispose();
    Services.chosenRoute.removeListener(_onRoute);
    Services.stickers.removeListener(_onStickers);
    Services.my.removeListener(_onStamps);
    _trainTicker.dispose();
    _meFixes?.cancel();
    _meHeadings?.cancel();
    _minute?.cancel();
    _trainTick.dispose();
    for (final img in <ui.Image>{
      ?_preview,
      ?_terrain,
      ?_outer,
      ..._tiles.values,
      ..._landmarkImages.values,
      ..._stickerImages.values,
    }) {
      img.dispose();
    }
    _tiles.clear();
    _landmarkImages.clear();
    _stickerImages.clear();
    _controller.dispose();
    super.dispose();
  }

  // ---------------- zoom helpers ----------------

  /// Map zoom (x scale). Not getMaxScaleOnAxis(): the unused z axis stays 1
  /// and would hide any zoom below 1.
  double get _scale => _controller.value.storage[0];

  double _fitScale() {
    final map = _map!, vp = _viewport!;
    final b = map.contentBounds;
    // Station names are drawn at screen size beside the stops, so keep a
    // fixed on-screen margin for them on the left and right.
    final w = b.max.dx - b.min.dx + 50, h = b.max.dy - b.min.dy + 60;
    // A phone held upright: fill the height (all of Kanto top to bottom) and
    // let the sides be panned, instead of a thin band in the middle.
    // Tottori, long and thin, fits across instead (with room for Sakaiminato's
    // name on the west and the map buttons on the east).
    final marginX = widget.city.id == 'tokyo' ? 150.0 : 175.0;
    final across = math.min((vp.width - marginX) / w, (vp.height - 190) / h);
    final fit = vp.height > vp.width && widget.city.id == 'tokyo' ? (vp.height - 190) / h : across;
    return math.max(fit, _minScaleIn());
  }

  /// The part of the map that may be shown: the lines and landmarks with a
  /// little room round them. Beyond it there is no route map, only pale
  /// ground, so the map does not pan or zoom out past it.
  Rect get _allowed {
    final map = _map!, vp = _viewport, b = map.contentBounds;
    var a = Rect.fromLTRB(b.min.dx, b.min.dy, b.max.dx, b.max.dy).inflate(350);
    // Tottori is long and thin: on a tall screen, let the view reach into
    // the ground drawn round the map (the outer picture) so the whole
    // prefecture fits across. Tokyo keeps its limits.
    final o = map.outer;
    if (widget.city.id == 'tokyo' || o == null || vp == null || vp.width <= 0) return a;
    // Where open sea lies all along the north, it goes on above the outer picture.
    final sea = hasNorthSea(widget.city.id) ? outerReach : 0.0;
    final room = Rect.fromLTRB(
      o.origin.dx,
      o.origin.dy - sea,
      map.size.width - o.origin.dx,
      map.size.height - o.origin.dy,
    );
    // Wide enough that "fit all" shows every line left of the map buttons
    // and Sakaiminato's name on the west (else the least zoom cuts them).
    final needW = (b.max.dx - b.min.dx + 50) * vp.width / math.max(1.0, vp.width - 185);
    if (a.width < needW) {
      final gx = math.min((needW - a.width) / 2, math.max(0.0, math.min(a.left - room.left, room.right - a.right)));
      a = Rect.fromLTRB(a.left - gx, a.top, a.right + gx, a.bottom);
    }
    final h = a.width * vp.height / vp.width;
    if (h <= a.height) return a;
    // Half above and half below where there is ground; what the south lacks
    // goes to the sea in the north.
    final need = h - a.height;
    final down = math.min(need / 2, math.max(0.0, room.bottom - a.bottom));
    final up = math.min(need - down, math.max(0.0, a.top - room.top));
    return Rect.fromLTRB(a.left, a.top - up, a.right, a.bottom + down);
  }

  /// Least zoom: the allowed area still fills the whole screen.
  double _minScaleIn() {
    final a = _allowed, vp = _viewport!;
    return math.max(vp.width / a.width, vp.height / a.height);
  }

  /// [m] pulled back inside the allowed area (zoom no less than
  /// [_minScaleIn], no empty space at any edge).
  Matrix4 _inside(Matrix4 m) {
    final vp = _viewport!, a = _allowed;
    var s = m.storage[0];
    var tx = m.storage[12], ty = m.storage[13];
    // From this same area: worked out again it can differ (and the clamps below would cross).
    final min = math.max(vp.width / a.width, vp.height / a.height);
    if (s < min) {
      // Keep the middle of the screen where it was.
      final cx = (vp.width / 2 - tx) / s, cy = (vp.height / 2 - ty) / s;
      s = min;
      tx = vp.width / 2 - cx * s;
      ty = vp.height / 2 - cy * s;
    }
    double keep(double v, double lo, double hi) => lo <= hi ? v.clamp(lo, hi) : (lo + hi) / 2;
    tx = keep(tx, vp.width - a.right * s, -a.left * s);
    ty = keep(ty, vp.height - a.bottom * s, -a.top * s);
    if (s == m.storage[0] && tx == m.storage[12] && ty == m.storage[13]) return m;
    return Matrix4.identity()
      ..translateByDouble(tx, ty, 0, 1)
      ..scaleByDouble(s, s, 1, 1);
  }

  bool _keeping = false;

  /// Pinch and drag too: never past the edge of the route map.
  void _keepInside() {
    if (_keeping || _map == null || _viewport == null) return;
    final m = _controller.value, n = _inside(m);
    if (identical(m, n)) return;
    _keeping = true;
    _controller.value = n;
    _keeping = false;
  }

  /// Matrix that shows world point [center] at [screenAt] (default: middle) at [scale].
  Matrix4 _matrixFor(Offset center, double scale, {Offset? screenAt}) {
    final vp = _viewport!;
    final at = screenAt ?? Offset(vp.width / 2, vp.height / 2);
    return Matrix4.identity()
      ..translateByDouble(at.dx - center.dx * scale, at.dy - center.dy * scale, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);
  }

  void _animateTo(Matrix4 target) {
    _zoom = Matrix4Tween(
      begin: _controller.value.clone(),
      end: _inside(target),
    ).animate(CurvedAnimation(parent: _anim, curve: Curves.easeOutCubic));
    _anim.forward(from: 0);
  }

  void _fitAll({bool animate = true}) {
    final b = _map!.contentBounds;
    final center = Offset((b.min.dx + b.max.dx) / 2, (b.min.dy + b.max.dy) / 2);
    final vp = _viewport!;
    // A little below the middle, to leave room for the top bar.
    // Centred on the room left of the map buttons (a little below the top bar).
    // Tottori: near the middle across, nudged slightly east so Sakaiminato's
    // name on the left fits inside the screen while Tottori clears the buttons.
    final x = widget.city.id == 'tokyo' ? (vp.width - 70) / 2 : vp.width / 2 + 6;
    final m = _matrixFor(center, _fitScale(), screenAt: Offset(x, vp.height / 2 + 30));
    if (animate) {
      _animateTo(m);
    } else {
      _controller.value = m;
    }
  }

  /// Where a city's first view centres, when not round most of its stations.
  static const _hearts = {
    // Yonago and the 境線 up to Sakaiminato (the 山陰線 and 伯備線 leave Yonago eastwards).
    'tottori': ['tottori.yonago', 'tottori.sakaiminato'],
  };

  /// First view: central Tokyo (round the Yamanote Line), or the heart of
  /// another city; the whole area is one tap on "fit all" away.
  void _fitCentre() {
    final map = _map!, vp = _viewport!;
    final ring = map.lines.where((l) => l.lineId == 'tokyo.yamanote').firstOrNull;
    // Other cities: where most of the stations are. A long line running out
    // to a far town (Otaru, Matsushima) would shrink the whole city to a
    // speck, so the outermost tenth of the stops on each side is left out.
    final Rect b;
    final heart = [
      for (final id in _hearts[widget.city.id] ?? const <String>[]) ...?map.stations[id]?.map((x) => x.position),
    ];
    if (ring != null) {
      b = ring.bounds.inflate(120);
    } else if (heart.length >= 2) {
      // A city that opens on its own heart (Tottori: Yonago and the 境線 to Sakaiminato).
      var r = Rect.fromPoints(heart.first, heart.first);
      for (final p in heart) {
        r = r.expandToInclude(Rect.fromPoints(p, p));
      }
      // Room round them: most on the west, where Sakaiminato's name sits left
      // of its dot, and to the south for the lines leaving Yonago.
      b = Rect.fromLTRB(r.left - 500, r.top - 250, r.right + 150, r.bottom + 500);
    } else {
      final xs = [
        for (final l in map.lines)
          for (final st in l.stops.values) st.position.dx,
      ]..sort();
      final ys = [
        for (final l in map.lines)
          for (final st in l.stops.values) st.position.dy,
      ]..sort();
      if (xs.length < 4) return _fitAll(animate: false);
      double at(List<double> v, double q) => v[(q * (v.length - 1)).round()];
      b = Rect.fromLTRB(at(xs, 0.1), at(ys, 0.1), at(xs, 0.9), at(ys, 0.9)).inflate(90);
    }
    // The map buttons stand down the right edge: centre on the room left of them.
    const buttons = 70.0;
    final s = math.min((vp.width - 40 - buttons) / b.width, (vp.height - 190) / b.height);
    _controller.value = _matrixFor(b.center, s, screenAt: Offset((vp.width - buttons) / 2, vp.height / 2 + 30));
  }

  /// Outside the detailed Tokyo-area picture the ground has big pixels
  /// (the rest of Kanto): zooming in that far only shows blocks.
  /// Out in the countryside (outside the detailed Tokyo tiles) the ground is
  /// coarser: zoom up to 2 there.
  static const _outerMaxScale = 2.0;

  // ---------------- tiles (only the ones on screen are in memory) ----------------

  final _tiles = <String, ui.Image>{};
  final _tileLoading = <String>{};
  final _tileUsed = <String, int>{};
  int _tileClock = 0;
  int _tileRevision = 0;
  int _activeLayers = 0;
  static const _keepTiles = 24;

  void _loadTiles() {
    final map = _map, vp = _viewport;
    if (map == null || vp == null) return;
    final a = _toWorld(Offset.zero), b = _toWorld(Offset(vp.width, vp.height));
    // A zoom-out can change the layers without loading a single new tile.
    final count = map.layersAt(_scale).length + (_scale >= _detailZoom ? 1 : 0);
    if (_activeLayers != count) {
      _activeLayers = count;
      _tileRevision++;
      // The initial fit runs inside LayoutBuilder, before the painter is built.
      if (SchedulerBinding.instance.schedulerPhase != SchedulerPhase.persistentCallbacks) {
        setState(() {});
      }
    }
    _tileClock++;
    for (final asset in mapTilesFor(map, Rect.fromPoints(a, b).inflate(64 / _scale), _scale)) {
      _tileUsed[asset] = _tileClock;
      if (_tiles.containsKey(asset) || !_tileLoading.add(asset)) continue;
      _image(asset).then((img) {
        _tileLoading.remove(asset);
        if (!mounted) return img.dispose();
        setState(() {
          _tiles[asset] = img;
          _forgetOldTiles();
          // Eviction can keep the count unchanged while the picture changes.
          _tileRevision++;
        });
      });
    }
  }

  /// Keep memory small: drop the tiles not seen for longest, but never one
  /// that is on screen now (a tablet at the fine zoom shows more than
  /// [_keepTiles] at once; dropping those would reload them on every pan).
  void _forgetOldTiles() {
    if (_tiles.length <= _keepTiles) return;
    final old =
        (_tiles.keys.where((k) => (_tileUsed[k] ?? 0) < _tileClock).toList()
              ..sort((x, y) => (_tileUsed[x] ?? 0) - (_tileUsed[y] ?? 0)))
            .take(_tiles.length - _keepTiles)
            .toList();
    for (final k in old) {
      _tiles.remove(k)?.dispose();
    }
  }

  /// The most zoom that still looks good with [world] in the middle.
  double _maxScaleAt(Offset world) {
    final map = _map;
    if (map == null) return _maxScale;
    return map.hasDetailAt(world) ? _maxScale : _outerMaxScale;
  }

  bool _clamping = false;

  /// Pinch zoom too: pull back to [_outerMaxScale] out in the countryside.
  void _keepOuterZoom() {
    if (_clamping || _map == null || _terrain == null || _viewport == null) return;
    final vp = _viewport!;
    final centre = _toWorld(Offset(vp.width / 2, vp.height / 2));
    final limit = _maxScaleAt(centre);
    if (_scale <= limit + 1e-6) return;
    _clamping = true;
    _controller.value = _matrixFor(centre, limit);
    _clamping = false;
  }

  Offset _toWorld(Offset screen) => MatrixUtils.transformPoint(Matrix4.inverted(_controller.value), screen);

  void _zoomBy(double factor) {
    final vp = _viewport!;
    var centre = _toWorld(Offset(vp.width / 2, vp.height / 2));
    // Zooming in on open sea or empty hills: go towards the nearest station
    // instead, so "+" always ends up on the lines.
    if (factor > 1 && _map != null) {
      Offset? near;
      var best = double.infinity;
      for (final stop in _map!.allStops) {
        final d = (stop.position - centre).distance;
        if (d < best) {
          best = d;
          near = stop.position;
        }
      }
      if (near != null && best * _scale > vp.shortestSide * 0.2) centre = near;
    }
    final s = (_scale * factor).clamp(_minScaleIn(), math.max(_minScaleIn(), _maxScaleAt(centre))).toDouble();
    _animateTo(_matrixFor(centre, s));
  }

  // ---------------- taps ----------------

  void _onTap(TapUpDetails d) {
    final map = _map;
    if (map == null) return;
    final world = _toWorld(d.localPosition);
    MapStop? best;
    var bestDist = double.infinity;
    for (final stop in map.allStops) {
      final dist = (stop.position - world).distance * _scale;
      if (dist < bestDist) {
        bestDist = dist;
        best = stop;
      }
    }
    // A station wins a tap near it; only a finger exactly on a seasonal
    // picture (they never lie on a station) goes to the picture instead.
    final seasonal = _seasons.spotsAt(MapSeasons.now());
    final onPicture = seasonSpotAt(seasonal, _controller.value, d.localPosition, exact: true);
    if (best != null && stationWinsTap(bestDist, _scale, onPicture: onPicture != null)) {
      _openStation(best.stationId);
      return;
    }
    // A real train (Tottori): its stops, times and delay.
    final train = onPicture == null ? _trainAt(d.localPosition) : null;
    if (train != null) {
      showTrainSheet(context, widget.city, train.run.line.id, train.train!);
      return;
    }
    final lmHit = onPicture == null ? _landmarkAt(d.localPosition) : null;
    if (lmHit != null) {
      _openLandmark(lmHit.lm, infoOverride: lmHit.info);
      return;
    }
    // A seasonal spot (お花見, 花火 ...): its name in a snackbar.
    final spot = onPicture ?? seasonSpotAt(seasonal, _controller.value, d.localPosition);
    if (spot != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(spot.label(langOf(context)))));
      return;
    }
    // Empty spot: zoom in there.
    final s = math.min(_maxScaleAt(world), math.max(_scale * 2.2, _fitScale() * 2.5));
    _animateTo(_matrixFor(world, s));
  }

  /// The real (timetabled) train drawn under [screen], if any.
  TrainAt? _trainAt(Offset screen) {
    final sim = _sim, vp = _viewport;
    if (sim == null || vp == null || widget.city.trains.isEmpty || _scale < TrainPainter.from) return null;
    final m = _controller.value;
    final inv = Matrix4.inverted(m);
    final view = Rect.fromPoints(
      MatrixUtils.transformPoint(inv, Offset.zero),
      MatrixUtils.transformPoint(inv, Offset(vp.width, vp.height)),
    );
    TrainAt? best;
    var bestD = 22.0; // px
    for (final tr in sim.trainsIn(view, DateTime.now())) {
      if (tr.train == null) continue;
      final p = MatrixUtils.transformPoint(m, tr.run.geo.at(tr.s));
      final dist = (p - screen).distance;
      if (dist < bestD) {
        bestD = dist;
        best = tr;
      }
    }
    return best;
  }

  /// The landmark (or named `map_obj` building) under [screen], if any.
  ({MapLandmark lm, LandmarkInfo? info})? _landmarkAt(Offset screen) {
    final map = _map;
    if (map == null) return null;
    final px = _landmarkPx(_scale);
    ({MapLandmark lm, LandmarkInfo? info})? hit;
    var hitY = -double.infinity;
    for (final lm in map.landmarks) {
      if (_scale <= landmarksFrom(widget.city.id) + 0.03 && !lm.giant) continue;
      final img = _landmarkImages[lm.image];
      if (img == null) continue;
      final p = MatrixUtils.transformPoint(_controller.value, lm.position);
      final k = _MapOverlayPainter.sizeOf(lm, _scale, px);
      final box = _landmarkBounds(img, lm, p, k);
      final r = Rect.fromCenter(
        center: box.center,
        width: math.max(44, box.width * .9),
        height: math.max(44, box.height * .9),
      );
      if (r.contains(screen) && p.dy > hitY) {
        hit = (lm: lm, info: null);
        hitY = p.dy;
      }
    }
    if (_scale > 0.55) {
      for (final d in map.decor) {
        if (d.name == null || d.frames > 1) continue;
        final img = _landmarkImages[d.image];
        if (img == null) continue;
        final p = MatrixUtils.transformPoint(_controller.value, d.position);
        final k = decorScale(d.unit, _scale);
        final w = img.width * k, h = img.height * k;
        final box = Rect.fromLTWH(p.dx - w / 2, p.dy - h * 0.75, w, h);
        final grow = math.max(0.0, (40 - math.min(w, h)) / 2);
        final r = grow > 0 ? box.inflate(grow) : box.deflate(w * 0.08);
        if (r.contains(screen) && p.dy > hitY) {
          final lm = MapLandmark(image: d.image, position: d.position, name: d.name!, frames: d.frames, unit: d.unit);
          final info = d.about == null ? null : (about: d.about!, stations: d.stations);
          hit = (lm: lm, info: info);
          hitY = p.dy;
        }
      }
    }
    return hit;
  }

  Future<void> _openLandmark(MapLandmark lm, {LandmarkInfo? infoOverride}) async {
    final vp = _viewport!;
    final s = math.min(math.max(_scale, 1.2), _maxScaleAt(lm.position));
    _animateTo(_matrixFor(lm.position, s, screenAt: Offset(vp.width / 2, vp.height * 0.3)));
    final picked = await showModalBottomSheet<(String, bool)>(
      context: context,
      isScrollControlled: true,
      backgroundColor: PixelColors.card,
      barrierColor: const Color(0x22000000),
      showDragHandle: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (_) => LandmarkSheet(
        city: widget.city,
        landmark: lm,
        image: _landmarkImages[MapSeasons.landmarkArtAt(MapSeasons.now())[lm.image] ?? lm.image],
        info: infoOverride ?? _lmInfo[landmarkKey(lm)],
      ),
    );
    if (!mounted || picked == null) return;
    widget.onUseStation?.call(picked.$1, from: picked.$2);
  }

  /// 名所をさがす: the list of landmarks; the one picked is flown to and opened.
  Future<void> _openSights() async {
    final map = _map;
    if (map == null) return;
    final lm = await showModalBottomSheet<MapLandmark>(
      context: context,
      isScrollControlled: true,
      backgroundColor: PixelColors.card,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        maxChildSize: 0.92,
        builder: (context, scroll) => SightsSheet(
          city: widget.city,
          // The ones with a note first (the city's own sights), in map order.
          landmarks: [
            ...map.landmarks.where((l) => _lmInfo.containsKey(landmarkKey(l))),
            ...map.landmarks.where((l) => !_lmInfo.containsKey(landmarkKey(l)) && !l.giant),
          ],
          images: _landmarkImages,
          info: _lmInfo,
          scroll: scroll,
        ),
      ),
    );
    if (lm == null || !mounted) return;
    await _openLandmark(lm);
  }

  Future<void> _search() async {
    final id = await pickStation(context, widget.city);
    if (id == null || !mounted || _map == null) return;
    _openStation(id);
  }

  Future<void> _openStation(String id) async {
    final stops = _map!.stopsOf(id);
    if (stops.isEmpty) return;
    setState(() => _selected = id);
    // Bring the station into the upper part of the screen, above the card.
    final vp = _viewport!;
    final s = math.min(math.max(_scale, 1.6), _maxScaleAt(stops.first.position));
    _animateTo(_matrixFor(stops.first.position, s, screenAt: Offset(vp.width / 2, vp.height * 0.28)));
    final from = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: PixelColors.card,
      barrierColor: const Color(0x22000000),
      showDragHandle: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (_) => StationSheet(
        city: widget.city,
        map: _map!,
        stationId: id,
        exits: _guide.exits[id] ?? const [],
        fact: _guide.facts[id],
        landmarks: _lmInfo,
      ),
    );
    if (!mounted) return;
    setState(() => _selected = null);
    if (from != null) widget.onUseStation?.call(id, from: from);
  }

  // ---------------- build ----------------

  /// Wraps [child] in the night colours when [night].
  Widget _maybeNight(bool night, Widget child) =>
      night ? ColorFiltered(colorFilter: _nightGround, child: child) : child;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final lang = langOf(context);
    final night = _night;
    final my = Services.my;
    final stamp = _StampLook(
      on: _stampMode,
      visited: my.loaded ? my.stamps.keys.toSet() : const {},
      stayed: my.loaded
          ? {
              for (final id in my.stamps.keys)
                if (my.stayed(id)) id,
            }
          : const {},
      doneLines: _doneLines,
      namesJa: _namesJa ?? lang == 'ja',
    );
    final map = _map, terrain = _terrain;
    // Seasonal spots shown today (Japan time), and reduce-motion.
    final seasonal = _seasons.spotsAt(MapSeasons.now());
    // Landmarks with cherry trees wear the season's colours.
    final swap = MapSeasons.landmarkArtAt(MapSeasons.now());
    final still = MediaQuery.of(context).disableAnimations;
    final List<({Offset at, bool done})>? course = _course == null || map == null
        ? null
        : [
            for (final st in _course!.stops)
              if (map.stopsOf(st.station).firstOrNull case final p?)
                (at: p.position, done: my.loaded && my.stamped(st.station)),
          ];
    final buttons = <(IconData, String, VoidCallback)>[
      (Icons.add, t.mapZoomIn, () => _zoomBy(1.8)),
      (Icons.remove, t.mapZoomOut, () => _zoomBy(1 / 1.8)),
      (Icons.zoom_out_map_rounded, t.mapFitAll, _fitAll),
      (
        night ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
        night ? t.mapDayView : t.mapNightView,
        () => setState(() => _nightOverride = !night),
      ),
      (Icons.my_location_rounded, t.nearestButton, _goToMe),
      if (map != null && map.landmarks.isNotEmpty) (Icons.attractions_rounded, t.mapSights, _openSights),
      (Icons.tour_rounded, t.mapCourses, _openCourses),
      (
        _stampMode ? Icons.close_rounded : Icons.approval_rounded,
        t.mapStampMode,
        () {
          if (!_stampMode) _onStamps();
          setState(() {
            _stampMode = !_stampMode;
            if (_stampMode) _course = null;
          });
        },
      ),
      if (lang != 'ja')
        (Icons.translate_rounded, t.mapNamesSwap, () => setState(() => _namesJa = !(_namesJa ?? false))),
    ];
    return LayoutBuilder(
      builder: (context, box) {
        _viewport = box.biggest;
        final controls = mapControlsLayout(box.biggest.height - _controlsTop - 20, buttons.length);
        // The bars along the bottom end where the buttons begin.
        final barRight = 28 + controls.columns * (controls.size + 10);
        if (map != null && !_fitted) {
          _fitted = true;
          if (_route != null) {
            _showRoute(animate: false);
          } else {
            _fitCentre();
          }
        }
        return ClipRect(
          child: Stack(
            children: [
              Positioned.fill(
                child: ColoredBox(
                  color: night ? const Color(0xFF151A30) : const Color(0xFFF3F2EC),
                  child: map == null || terrain == null
                      ? _MapLoading(
                          preview: _preview,
                          clock: _twinkle,
                          night: night,
                          lang: lang,
                          still: still,
                          wrap: (child) => _maybeNight(night, child),
                        )
                      : GestureDetector(
                          onTapUp: _onTap,
                          child: InteractiveViewer(
                            transformationController: _controller,
                            constrained: false,
                            minScale: 0.02, // the whole of Kanto with a little round it
                            maxScale: _maxScale,
                            boundaryMargin: const EdgeInsets.all(35000), // _keepInside holds the exact limits
                            onInteractionStart: (_) => _anim.stop(),
                            child: SizedBox(
                              width: map.size.width,
                              height: map.size.height,
                              // The ground is its own layer, drawn again only when a tile
                              // comes in; the twinkling glints repaint on their own above it.
                              child: Stack(
                                children: [
                                  Positioned.fill(
                                    child: _maybeNight(
                                      night,
                                      RepaintBoundary(
                                        child: CustomPaint(
                                          painter: _TerrainPainter(
                                            terrain,
                                            map.size,
                                            detail: _scale >= _detailZoom ? _detail : null,
                                            tiles: _tiles,
                                            tileRevision: _tileRevision,
                                            sets: map.layersAt(_scale),
                                            outer: _outer,
                                            outerAt: map.outer,
                                            northSea: hasNorthSea(widget.city.id),
                                            origin: map.terrainOrigin,
                                            scale: map.terrainScale,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  Positioned.fill(
                                    child: RepaintBoundary(
                                      child: CustomPaint(painter: _GlintPainter(map.glints, _twinkle)),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                ),
              ),
              // Seasonal decorations on the ground (under the lines and landmarks).
              if (map != null && seasonal.isNotEmpty)
                Positioned.fill(
                  child: IgnorePointer(
                    child: RepaintBoundary(
                      child: CustomPaint(
                        painter: SeasonPainter(
                          spots: seasonal,
                          images: _landmarkImages,
                          matrix: _controller,
                          clock: _twinkle,
                          night: night,
                          still: still,
                        ),
                      ),
                    ),
                  ),
                ),
              // The moving pictures, on their own layer (only it repaints with the clock).
              if (map != null)
                Positioned.fill(
                  child: IgnorePointer(
                    child: RepaintBoundary(
                      child: CustomPaint(
                        painter: _MovingPainter(
                          map: map,
                          images: _landmarkImages,
                          matrix: _controller,
                          clock: _scenery,
                          swap: swap,
                          cityId: widget.city.id,
                          night: night,
                          art: _art,
                          still: still,
                        ),
                      ),
                    ),
                  ),
                ),
              // Lines, stations, names and landmarks are drawn at screen size so
              // they stay readable and crisp at every zoom level.
              if (map != null)
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: _MapOverlayPainter(
                        map: map,
                        city: widget.city,
                        lang: lang,
                        matrix: _controller,
                        landmarks: _landmarkImages,
                        selected: _selected,
                        focusLine: _focusLine,
                        route: _routeOn && !_stampMode && _course == null ? _route : null,
                        night: night,
                        stamp: stamp,
                        course: course,
                        labels: false,
                        swap: swap,
                        art: _art,
                      ),
                    ),
                  ),
                ),
              // Trains between the lines and the station dots, on their own layer.
              if (map != null && _sim != null)
                Positioned.fill(
                  child: IgnorePointer(
                    child: RepaintBoundary(
                      child: CustomPaint(
                        painter: TrainPainter(
                          sim: _sim!,
                          matrix: _controller,
                          clock: _trainTick,
                          visible: _trainAlpha,
                          night: night,
                          sparse: mapIsSparse(map),
                        ),
                      ),
                    ),
                  ),
                ),
              // Seasonal fireworks and petals, in the air above the lines.
              if (map != null && SeasonPainter.hasSky(seasonal))
                Positioned.fill(
                  child: IgnorePointer(
                    child: RepaintBoundary(
                      child: CustomPaint(
                        painter: SeasonPainter(
                          spots: seasonal,
                          images: _landmarkImages,
                          matrix: _controller,
                          clock: _twinkle,
                          night: night,
                          still: still,
                          sky: true,
                        ),
                      ),
                    ),
                  ),
                ),
              if (map != null)
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: _MapOverlayPainter(
                        map: map,
                        city: widget.city,
                        lang: lang,
                        matrix: _controller,
                        landmarks: _landmarkImages,
                        selected: _selected,
                        focusLine: _focusLine,
                        route: _routeOn && !_stampMode && _course == null ? _route : null,
                        night: night,
                        stamp: stamp,
                        course: course,
                        labels: true,
                        stickers: Services.stickers.marks,
                        stickerImages: _stickerImages,
                        swap: swap,
                        art: _art,
                      ),
                    ),
                  ),
                ),
              // Where the user is (after 現在地), over everything on the map.
              if (map != null && _me != null)
                Positioned.fill(
                  child: IgnorePointer(
                    child: RepaintBoundary(
                      child: CustomPaint(
                        painter: MyLocationPainter(
                          place: _me!,
                          matrix: _controller,
                          clock: _twinkle,
                          heading: _meHeading,
                          accuracyM: _meAccuracy,
                          still: still,
                        ),
                      ),
                    ),
                  ),
                ),
              Positioned(
                left: 16,
                right: 16,
                top: 12,
                child: _TopBar(
                  city: widget.city,
                  focus: _focusLine,
                  onFocus: (id) => setState(() => _focusLine = id),
                  onSearch: _search,
                ),
              ),
              // The buttons are there from the start (dimmed until the map is
              // ready), and wrap into a second column on a short screen.
              Positioned(
                right: 16,
                bottom: 20,
                top: _controlsTop,
                child: Align(
                  alignment: Alignment.bottomRight,
                  child: Wrap(
                    direction: Axis.vertical,
                    alignment: WrapAlignment.end,
                    textDirection: TextDirection.rtl,
                    spacing: controls.gap,
                    runSpacing: 10,
                    children: [
                      for (final (icon, label, onTap) in buttons)
                        _MapButton(icon: icon, label: label, size: controls.size, onTap: map == null ? null : onTap),
                    ],
                  ),
                ),
              ),
              if (map != null && _course != null)
                Positioned(
                  left: 16,
                  right: barRight,
                  bottom: 20,
                  child: _CourseBar(
                    course: _course!,
                    done: _course!.done(Services.my.loaded ? Services.my.stamped : (_) => false),
                    onShow: _showCourse,
                    onGo: () {
                      // The first stop without a stamp yet.
                      final next = _course!.stops.firstWhere(
                        (st) => !(Services.my.loaded && Services.my.stamped(st.station)),
                        orElse: () => _course!.stops.first,
                      );
                      widget.onUseStation?.call(next.station, from: false);
                    },
                    onClose: () => setState(() => _course = null),
                  ),
                ),
              if (map != null && _stampMode)
                Positioned(
                  left: 16,
                  right: barRight,
                  bottom: 20,
                  child: _StampBar(
                    visited: stamp.visited.length,
                    total: widget.city.stations.length,
                    lines: _doneLines.length,
                    gold: stamp.stayed.length,
                    onClose: () => setState(() => _stampMode = false),
                  ),
                ),
              if (map != null && _route != null && !_stampMode && _course == null)
                Positioned(
                  left: 16,
                  right: barRight,
                  bottom: 20,
                  child: _RouteBar(
                    city: widget.city,
                    route: _route!,
                    hidden: _routeHidden,
                    onShow: () {
                      setState(() => _routeHidden = false);
                      _showRoute();
                    },
                    onToggle: () => setState(() => _routeHidden = !_routeHidden),
                  ),
                ),
              // The coast, rivers, parks and expressways are traced from
              // OpenStreetMap (ODbL), which asks for this credit.
              if (map != null)
                Positioned(
                  left: 8,
                  bottom: 4,
                  child: IgnorePointer(
                    child: Text(
                      '© OpenStreetMap contributors · ${t.mapTrainsNote}',
                      style: const TextStyle(fontSize: 9, color: Color(0x99606670)),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

// ---------------- painters ----------------

/// Little light glints on the sea that twinkle one after another.
class _GlintPainter extends CustomPainter {
  _GlintPainter(this.glints, this.time) : super(repaint: time);
  final List<Offset> glints;
  final Animation<double> time;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint();
    for (var i = 0; i < glints.length; i++) {
      final phase = (time.value + i * 0.618) % 1.0;
      // A short flash now and then.
      final a = phase < 0.12 ? math.sin(phase / 0.12 * math.pi) : 0.0;
      if (a <= 0) continue;
      final g = glints[i];
      p.color = Color.fromRGBO(255, 255, 255, a * 0.95);
      canvas.drawRect(Rect.fromLTWH(g.dx - 1, g.dy - 3, 2, 6), p);
      canvas.drawRect(Rect.fromLTWH(g.dx - 3, g.dy - 1, 6, 2), p);
    }
  }

  @override
  bool shouldRepaint(_GlintPainter old) => old.glints != glints;
}

const _detailZoom = 0.4;

class _TerrainPainter extends CustomPainter {
  _TerrainPainter(
    this.image,
    this.mapSize, {
    this.outer,
    this.outerAt,
    this.northSea = false,
    this.origin = Offset.zero,
    this.scale = 2,
    this.tiles = const {},
    this.tileRevision = 0,
    this.detail,
    this.sets = const [],
  });
  final ui.Image image;
  final Size mapSize;

  /// Tiles loaded so far (asset -> picture), of these [sets].
  final Map<String, ui.Image> tiles;
  final int tileRevision;
  final ui.FragmentProgram? detail;
  final List<MapTileSet> sets;

  /// Top-left of the overview picture (map units) and map units per pixel.
  final Offset origin;
  final double scale;
  final ui.Image? outer;
  final ({String image, Offset origin, double scale})? outerAt;
  final bool northSea;

  void _ground(Canvas canvas, ui.Image image, Rect dst, double units, {Rect? area, bool soften = false}) {
    final program = detail;
    // Only fade the perimeter of a whole survey, never the seams between tiles.
    final fine = units <= 1;
    final inner = area?.deflate(84);
    final edge = fine && area != null && inner != null &&
        !(inner.contains(dst.topLeft) && inner.contains(dst.bottomRight));
    final paint = Paint()..isAntiAlias = false;
    if (soften) {
      paint.colorFilter = const ColorFilter.mode(Color(0x1AF7F6F2), BlendMode.srcATop);
    }
    if (program == null || (fine && !edge)) {
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        dst,
        paint..filterQuality = FilterQuality.none,
      );
      return;
    }
    final shader = program.fragmentShader()
      ..setFloat(0, dst.left)
      ..setFloat(1, dst.top)
      ..setFloat(2, dst.width)
      ..setFloat(3, dst.height)
      ..setFloat(4, edge ? area.left : 0)
      ..setFloat(5, edge ? area.top : 0)
      ..setFloat(6, edge ? area.right : 0)
      ..setFloat(7, edge ? area.bottom : 0)
      ..setImageSampler(0, image, filterQuality: fine ? ui.FilterQuality.none : ui.FilterQuality.low);
    paint.shader = shader;
    canvas.drawRect(dst, paint);
    shader.dispose();
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (outer != null && outerAt != null) {
      final o = outer!, at = outerAt!;
      final outerPaint = Paint()..filterQuality = FilterQuality.none;
      final w = o.width * at.scale;
      _ground(canvas, o, at.origin & Size(w, o.height * at.scale), at.scale);
      if (northSea) {
        // Carry the sea northwards using the outer picture's own top sea band
        // (flipped on alternate strips so row 0 meets row 0 with no seam).
        canvas.drawRect(
          Rect.fromLTWH(at.origin.dx, at.origin.dy - outerReach, w, outerReach + 1),
          Paint()..color = outerSea,
        );
        final bandPx = math.min(40.0, o.height.toDouble());
        final bandH = bandPx * at.scale;
        final src = Rect.fromLTWH(0, 0, o.width.toDouble(), bandPx);
        for (var k = 0, y = at.origin.dy - bandH; y + bandH > at.origin.dy - outerReach; k++, y -= bandH) {
          final flipY = k.isEven;
          final flipX = (k ~/ 2).isOdd;
          canvas.save();
          canvas.translate(flipX ? at.origin.dx + w : at.origin.dx, flipY ? y + bandH : y);
          canvas.scale(flipX ? -1 : 1, flipY ? -1 : 1);
          canvas.drawImageRect(o, src, Rect.fromLTWH(0, 0, w, bandH + 0.5), outerPaint);
          canvas.restore();
        }
      }
    }
    // The small overview of all Kanto (far zooms), then the loaded tiles,
    // coarse to fine (Kanto, then Tokyo) - only those near the view are loaded.
    final paint = Paint()..filterQuality = FilterQuality.none;
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      origin & Size(image.width * scale, image.height * scale),
      paint,
    );
    for (final set in sets) {
      final head = '${set.dir}/${set.prefix}';
      for (final MapEntry(key: asset, value: img) in tiles.entries) {
        if (!asset.startsWith(head)) continue;
        final xy = asset.substring(head.length, asset.length - 4).split('_');
        final x = int.parse(xy[0]), y = int.parse(xy[1]);
        final dst = Rect.fromLTWH(
          set.origin.dx + x * set.span,
          set.origin.dy + y * set.span,
          img.width * set.scale,
          img.height * set.scale,
        );
        _ground(canvas, img, dst, set.scale, area: set.area, soften: set.dir == 'assets/art/map_fine_tokyo');
      }
    }
  }

  @override
  bool shouldRepaint(_TerrainPainter old) =>
      old.image != image ||
      old.outer != outer ||
      old.northSea != northSea ||
      old.detail != detail ||
      old.tileRevision != tileRevision ||
      !identical(old.tiles, tiles);
}

enum _Anchor { left, right, top, bottom }

double _landmarkOpacity(String cityId, double zoom) =>
    ((zoom - landmarksFrom(cityId)) / (cityId == 'tokyo' ? 0.2 : 0.04)).clamp(0.0, 1.0);

double _landmarkPx(double zoom) => (zoom * 0.68).clamp(0.30, 0.96);

Rect _landmarkBounds(ui.Image image, MapLandmark lm, Offset foot, double scale) {
  final w = image.width / lm.frames * scale, h = image.height * scale;
  return Rect.fromLTWH(foot.dx - w / 2, foot.dy - h + 4 * scale, w, h);
}

// Keep the shadow attached to the footprint. A long projected silhouette
// used to spill onto the neighbouring street, especially for tall towers.
void _contactShadow(Canvas canvas, ui.Image img, Rect src, Rect dst, double opacity) {
  final offset = (dst.shortestSide * 0.04).clamp(1.0, 3.0);
  canvas.drawImageRect(
    img,
    src,
    dst.translate(offset, offset),
    Paint()
      ..filterQuality = FilterQuality.none
      ..colorFilter = ColorFilter.mode(Color.fromARGB((37 * opacity).round(), 56, 58, 62), BlendMode.srcIn),
  );
}

/// Decorations and landmarks that move (frames side by side in one picture),
/// drawn like the still ones in _MapOverlayPainter but on their own layer,
/// so only this repaints with the clock - and only what is on screen.
class _MovingPainter extends CustomPainter {
  _MovingPainter({
    required this.map,
    required this.images,
    required this.matrix,
    required this.clock,
    required this.still,
    required this.swap,
    required this.cityId,
    this.night = false,
    this.art = 0,
  }) : super(repaint: still ? matrix : Listenable.merge([matrix, clock]));

  final String cityId;
  final bool night;
  final int art;
  final RouteMapData map;
  final Map<String, ui.Image> images;
  final TransformationController matrix;
  final ValueListenable<double> clock;
  final Map<String, String> swap;

  /// Reduce-motion setting: stay on the first frame.
  final bool still;

  @override
  void paint(Canvas canvas, Size size) {
    final m = matrix.value;
    final s = m.storage[0];
    Offset sp(Offset w) => MatrixUtils.transformPoint(m, w);
    final inv = Matrix4.inverted(m);
    final view = Rect.fromPoints(
      MatrixUtils.transformPoint(inv, Offset.zero),
      MatrixUtils.transformPoint(inv, Offset(size.width, size.height)),
    ).inflate(140 / s);
    int frameOf(int frames) => still ? 0 : (clock.value * _RouteMapScreenState._cycleFrames).floor() % frames;
    Rect src(ui.Image img, int frames) {
      final fw = img.width / frames;
      return Rect.fromLTWH(frameOf(frames) * fw, 0, fw, img.height.toDouble());
    }

    final decorAlpha = ((s - 0.5) / 0.25).clamp(0.0, 1.0);
    if (decorAlpha > 0) {
      final paint = Paint()
        ..filterQuality = FilterQuality.none
        ..color = Color.fromRGBO(0, 0, 0, decorAlpha * 0.92);
      if (night) paint.colorFilter = _MapOverlayPainter._nightTone;
      for (final d in map.decor) {
        if (d.frames <= 1 || !view.contains(d.position)) continue;
        final img = images[d.image];
        if (img == null) continue;
        final p = sp(d.position);
        final fw = img.width / d.frames;
        final k = decorScale(d.unit, s);
        final w = fw * k, h = img.height * k;
        canvas.drawImageRect(img, src(img, d.frames), Rect.fromLTWH(p.dx - w / 2, p.dy - h * 0.75, w, h), paint);
      }
    }
    final lmAlpha = _landmarkOpacity(cityId, s);
    if (lmAlpha <= 0) return;
    final px = _landmarkPx(s);
    for (final lm in map.landmarks) {
      if (lm.frames <= 1 || !view.contains(lm.position)) continue;
      final img = images[swap[lm.image]] ?? images[lm.image];
      if (img == null) continue;
      final p = sp(lm.position);
      final k = _MapOverlayPainter.sizeOf(lm, s, px);
      final dst = _landmarkBounds(img, lm, p, k);
      final from = src(img, lm.frames);
      _contactShadow(canvas, img, from, dst, lmAlpha);
      canvas.drawImageRect(
        img,
        from,
        dst,
        Paint()
          ..filterQuality = FilterQuality.none
          ..colorFilter = night ? _MapOverlayPainter._nightLandmark(lmAlpha) : _MapOverlayPainter._tone(lmAlpha),
      );
    }
  }

  @override
  bool shouldRepaint(_MovingPainter old) =>
      old.night != night ||
      old.swap != swap ||
      old.map != map ||
      old.still != still ||
      old.art != art ||
      old.cityId != cityId ||
      old.images != images;
}

/// Names already drawn this frame, in 64-px buckets so a new one is checked
/// only against its neighbours.
class _Placed {
  final _cells = <int, List<Rect>>{};

  bool tryAdd(Rect r, {bool reserve = false}) {
    final x0 = (r.left / 64).floor(), x1 = (r.right / 64).floor();
    final y0 = (r.top / 64).floor(), y1 = (r.bottom / 64).floor();
    if (!reserve) {
      for (var x = x0; x <= x1; x++) {
        for (var y = y0; y <= y1; y++) {
          for (final q in _cells[x * 100003 + y] ?? const <Rect>[]) {
            if (q.overlaps(r)) return false;
          }
        }
      }
    }
    for (var x = x0; x <= x1; x++) {
      for (var y = y0; y <= y1; y++) {
        (_cells[x * 100003 + y] ??= []).add(r);
      }
    }
    return true;
  }
}

class _MapOverlayPainter extends CustomPainter {
  _MapOverlayPainter({
    required this.map,
    required this.city,
    required this.lang,
    required this.matrix,
    required this.landmarks,
    required this.selected,
    required this.focusLine,
    required this.route,
    required this.labels,
    this.night = false,
    this.stamp = const _StampLook(),
    this.course,
    this.stickers = const {},
    this.stickerImages = const {},
    this.swap = const {},
    this.art = 0,
  }) : super(repaint: matrix);

  /// Landmark pictures drawn with another one in this season (picture → picture).
  final Map<String, String> swap;

  /// Batches of pictures loaded so far (a new batch redraws).
  final int art;

  /// Stickers stuck on stations (station id → sticker), and their pictures.
  final Map<String, String> stickers;
  final Map<String, ui.Image> stickerImages;

  /// Night map: lights round the towns, dimmed pictures, light names.
  final bool night;

  /// Stamps (and the stamp map) and the language of the station names.
  final _StampLook stamp;

  /// A sightseeing course on the map: its stops in order, stamped or not.
  final List<({Offset at, bool done})>? course;

  /// The route set on のりば (drawn boldly, the rest faded), or null.
  final RouteOnMap? route;

  /// false: ground layer (scenery, landmarks, lines, the route) under the
  /// trains; true: stations and names over them.
  final bool labels;

  /// Stations the route passes (its names stay; the others make room).
  static final _routeStations = Expando<Set<String>>();
  Set<String> get _onRoute => _routeStations[route!] ??= {
    for (final l in Services.chosenRoute.value?.legs ?? const <RouteLeg>[]) ...l.stationIds,
  };

  final RouteMapData map;
  final CityData city;
  final String lang;
  final TransformationController matrix;
  final Map<String, ui.Image> landmarks;
  final String? selected;

  /// Line picked in the top bar; null shows every line equally.
  final String? focusLine;

  /// The line is in the focus picked in the top bar (one line, or 'g:' and a company).
  bool _inFocus(String lineId) {
    final f = focusLine;
    if (f == null || f == lineId) return true;
    return f.startsWith('g:') && city.line(lineId).group == f.substring(2);
  }

  static final _paths = Expando<Path>();

  /// The line's path in map units, made once.
  static Path _pathOf(MapLine line) => _paths[line] ??= () {
    final p = Path()..moveTo(line.path.first.dx, line.path.first.dy);
    for (final q in line.path.skip(1)) {
      p.lineTo(q.dx, q.dy);
    }
    if (line.closed) p.close();
    return p;
  }();

  /// Text layouts kept between frames (laying out 1,000+ names every frame is slow).
  static final _textCache = <(String, double, int, double?), TextPainter>{};

  /// Stations in the order their names get room: the big ones first, then
  /// transfer stations (most lines first), then the rest.
  static final _labelOrder = Expando<List<String>>();

  static const _nightTone = ColorFilter.matrix([
    0.55, 0, 0, 0, 6, //
    0, 0.55, 0, 0, 8,
    0.1, 0, 0.62, 0, 22,
    0, 0, 0, 1, 0,
  ]);

  /// Landmarks at night: dimmed, but lit a little warmer than the ground.
  static ColorFilter _nightLandmark(double alpha) => ColorFilter.matrix([
    0.7, 0, 0, 0, 10, //
    0, 0.66, 0, 0, 8,
    0.08, 0, 0.7, 0, 20,
    0, 0, 0, alpha, 0,
  ]);

  /// Soft warm glows round the stations: big ones where many lines meet,
  /// so the city centres shine and the countryside stays dark.
  static final _townGlow = [
    for (var lines = 1; lines <= 6; lines++)
      Paint()
        ..shader = ui.Gradient.radial(Offset.zero, 1, [
          Color.fromRGBO(255, 196, 120, 0.10 + 0.035 * lines),
          const Color.fromRGBO(255, 180, 100, 0),
        ]),
  ];

  void _townLights(Canvas canvas, double s, Offset Function(Offset) sp, Rect view) {
    for (final stops in map.stations.values) {
      final at = stops.first.position;
      if (!view.contains(at)) continue;
      final lines = stops.length;
      final radius = (26.0 + 16 * math.min(lines, 6)) * s;
      if (radius < 3) continue;
      final p = sp(at);
      // One glow per strength (radius 1 at the origin), scaled into place:
      // no new shader for every station on every frame.
      canvas.save();
      canvas.translate(p.dx, p.dy);
      canvas.scale(radius);
      canvas.drawCircle(Offset.zero, 1, _townGlow[math.min(lines, 6) - 1]);
      canvas.restore();
    }
  }

  /// Screen pixels per picture pixel of [lm] at zoom [s] ([px]: the usual
  /// landmark size). Ground pictures follow the map; Mt. Fuji never gets
  /// smaller than about 120 px across, so it is seen at a glance from afar.
  static double sizeOf(MapLandmark lm, double s, double px) {
    if (!lm.ground) return px;
    // Fit illustrated station buildings into their own block at close zoom.
    if (lm.frames > 1) return (lm.unit * s).clamp(0.32, 1.25);
    final k = lm.unit * s;
    if (!lm.giant) return k;
    // Mt. Daisen sits close to the Sea of Japan coast, so taper its minimum
    // screen size in the full-prefecture overview to keep its peaks inland.
    final floor = lm.image.contains('fuji') ? 1.0 : (s * 16.5).clamp(0.45, 1.0);
    return math.max(k, floor);
  }

  /// Landmarks a little softer than the raw art so they belong to the map.
  static ColorFilter _tone(double alpha) {
    const k = 0.12; // 12 % towards grey
    const r = 0.299, g = 0.587, b = 0.114;
    return ColorFilter.matrix([
      r * k + 1 - k,
      g * k,
      b * k,
      0,
      4,
      r * k,
      g * k + 1 - k,
      b * k,
      0,
      2,
      r * k,
      g * k,
      b * k + 1 - k,
      0,
      0,
      0,
      0,
      0,
      alpha,
      0,
    ]);
  }

  /// Marks on the start / destination pins.
  String get _startMark => switch (lang) {
    'ko' => '출',
    'en' => 'A',
    _ => '発',
  };
  String get _endMark => switch (lang) {
    'ko' => '도',
    'en' => 'B',
    _ => '着',
  };

  /// Names always shown, even fully zoomed out.
  static const _major = mapMajorStations;

  @override
  void paint(Canvas canvas, Size size) {
    final m = matrix.value;
    final s = m.storage[0];
    Offset sp(Offset w) => MatrixUtils.transformPoint(m, w);
    // The part of the map on screen (with a margin for pictures and names).
    final inv = Matrix4.inverted(m);
    final view = Rect.fromPoints(
      MatrixUtils.transformPoint(inv, Offset.zero),
      MatrixUtils.transformPoint(inv, Offset(size.width, size.height)),
    ).inflate(140 / s);

    // ---- night: warm light round the stations (the towns light up) ----
    if (night && !labels) _townLights(canvas, s, sp, view);

    // ---- scenery: little trees, houses and boats, only when zoomed in ----
    // They belong to the ground, so they grow with the map (1 picture pixel
    // = 2 map units), and fade in a little before the landmarks.
    final decorAlpha = ((s - 0.5) / 0.25).clamp(0.0, 1.0);
    if (decorAlpha > 0 && !labels) {
      final paint = Paint()
        ..filterQuality = FilterQuality.none
        ..color = Color.fromRGBO(0, 0, 0, decorAlpha * 0.92);
      if (night) paint.colorFilter = _nightTone;
      for (final d in map.decor) {
        if (d.frames > 1 || !view.contains(d.position)) continue;
        final img = landmarks[d.image];
        if (img == null) continue;
        final p = sp(d.position);
        final k = decorScale(d.unit, s);
        final w = img.width * k, h = img.height * k;
        final dst = Rect.fromLTWH(p.dx - w / 2, p.dy - h * 0.75, w, h);
        canvas.drawImageRect(img, Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()), dst, paint);
      }
    }

    // ---- landmarks (3D pixel art) ----
    // Hidden in the overview (Tokyo will have many lines); they fade in as
    // you zoom, standing on the ground with a shadow cast to the lower
    // right, like the light in the pictures (from the top left).
    final from = landmarksFrom(city.id);
    final lmAlphaAll = _landmarkOpacity(city.id, s);
    // Names a little after the pictures (Tokyo: from 0.75).
    final namesFrom = city.id == 'tokyo' ? from + 0.33 : 0.17;
    final lmNames = <(String, Offset)>[];
    if (labels && s > 1.35) {
      for (final d in map.decor) {
        if (d.name == null || d.frames > 1 || !view.contains(d.position)) continue;
        final img = landmarks[d.image];
        if (img == null) continue;
        final k = decorScale(d.unit, s);
        lmNames.add((d.name!.of(lang), sp(d.position).translate(0, img.height * k * 0.25 + 6)));
      }
    }
    {
      final px = _landmarkPx(s);
      for (final lm in map.landmarks) {
        // Mt. Fuji is shown at every zoom; the others fade in when zooming.
        final lmAlpha = lm.giant ? 1.0 : lmAlphaAll;
        if (lmAlpha <= 0) continue;
        if (!view.inflate(lm.giant ? 700 : 0).contains(lm.position)) continue;
        if (lm.frames > 1) {
          // Drawn by _MovingPainter; only its name here.
          // The station marker already labels Tokyo Station.
          if (s > namesFrom && lm.image != 'assets/art/anim/station.webp') {
            lmNames.add((lm.name.of(lang), sp(lm.position).translate(0, 6)));
          }
          continue;
        }
        final img = landmarks[swap[lm.image] ?? lm.image] ?? landmarks[lm.image];
        if (img == null) continue;
        final p = sp(lm.position);
        if (labels) {
          if (s > (lm.giant ? 0.06 : namesFrom)) lmNames.add((lm.name.of(lang), p.translate(0, 6)));
          continue;
        }
        final k = _MapOverlayPainter.sizeOf(lm, s, px);
        final src = Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble());
        final dst = _landmarkBounds(img, lm, p, k);
        if (!lm.giant) _contactShadow(canvas, img, src, dst, lmAlpha);
        canvas.drawImageRect(
          img,
          src,
          dst,
          Paint()
            ..filterQuality = FilterQuality.none
            ..colorFilter = night ? _nightLandmark(lmAlpha) : _tone(lmAlpha),
        );
        // Its name is drawn last, over the lines (see the end of paint).
        if (s > (lm.giant ? 0.06 : 0.75)) lmNames.add((lm.name.of(lang), p.translate(0, 6)));
      }
    }

    // ---- lines ----
    // Paths are built once in map units and drawn through the zoom matrix
    // (no rebuilding 160+ paths every frame while panning).
    final width = mapLineWidth(s, sparse: mapIsSparse(map));
    if (!labels) {
      _lines(canvas, m, s, view, width);
      return;
    }
    _stations(canvas, size, s, sp, view, lmNames);
  }

  void _lines(Canvas canvas, Matrix4 m, double s, Rect view, double width) {
    final route = this.route;
    canvas.save();
    canvas.transform(m.storage);
    final course = this.course;
    for (final line in map.lines) {
      if (!line.bounds.overlaps(view)) continue;
      final done = stamp.on && stamp.doneLines.contains(line.lineId);
      final dim = route != null || !_inFocus(line.lineId) || (stamp.on && !done);
      if (done) {
        // A finished line glows gold under its colour.
        canvas.drawPath(
          _pathOf(line),
          Paint()
            ..color = const Color(0x99F2C14E)
            ..style = PaintingStyle.stroke
            ..strokeWidth = (width + 7) / s
            ..strokeJoin = StrokeJoin.round
            ..strokeCap = StrokeCap.round
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
        );
      }
      if (mapIsSparse(map) && !dim) {
        canvas.drawPath(
          _pathOf(line),
          Paint()
            ..color = night ? const Color(0xE6101426) : const Color(0xF2FFFFFF)
            ..style = PaintingStyle.stroke
            ..strokeWidth = (width + 3.5) / s
            ..strokeJoin = StrokeJoin.round
            ..strokeCap = StrokeCap.round,
        );
      }
      canvas.drawPath(
        _pathOf(line),
        Paint()
          ..color = city.line(line.lineId).color.withValues(alpha: dim ? (stamp.on ? 0.35 : 0.22) : 1)
          ..style = PaintingStyle.stroke
          ..strokeWidth = width / s
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round,
      );
    }
    if (route != null) {
      // My route: a white rim, then the line colours, bold.
      final bold = (width * 1.7 + 2) / s;
      for (final leg in route.legs) {
        canvas.drawPath(
          leg.path,
          Paint()
            ..color = const Color(0xFFFFFFFF)
            ..style = PaintingStyle.stroke
            ..strokeWidth = bold + 5 / s
            ..strokeJoin = StrokeJoin.round
            ..strokeCap = StrokeCap.round,
        );
      }
      for (final leg in route.legs) {
        canvas.drawPath(
          leg.path,
          Paint()
            ..color = city.line(leg.lineId).color
            ..style = PaintingStyle.stroke
            ..strokeWidth = bold
            ..strokeJoin = StrokeJoin.round
            ..strokeCap = StrokeCap.round,
        );
      }
      // Walks between two stations: dots.
      final dot = Paint()..color = PixelColors.ink;
      for (final (a, b) in route.walks) {
        final d = b - a;
        final n = math.max(2, (d.distance * s / 7).round());
        for (var i = 0; i <= n; i++) {
          canvas.drawCircle(a + d * (i / n), 1.8 / s, dot);
        }
      }
    }
    if (course != null && course.length > 1) {
      // The course: a dashed gold line from stop to stop.
      final dash = Paint()
        ..color = const Color(0xFFE0A21C)
        ..strokeWidth = 4 / s
        ..strokeCap = StrokeCap.round;
      for (var k = 1; k < course.length; k++) {
        final a = course[k - 1].at, b = course[k].at;
        final d = b - a;
        final n = math.max(1, (d.distance * s / 12).round());
        for (var i = 0; i < n; i += 2) {
          canvas.drawLine(a + d * (i / n), a + d * ((i + 1) / n), dash);
        }
      }
    }
    canvas.restore();
  }

  void _stations(
    Canvas canvas,
    Size size,
    double s,
    Offset Function(Offset) sp,
    Rect view,
    List<(String, Offset)> lmNames,
  ) {
    final route = this.route;
    final onRoute = route == null ? const <String>{} : _onRoute;
    // ---- stations ----
    final placed = _Placed();
    final sparse = mapIsSparse(map);
    final r = mapStationRadius(s, sparse: sparse);
    final fill = Paint()..color = PixelColors.card;
    final outline = Paint()
      ..color = PixelColors.ink
      ..style = PaintingStyle.stroke;
    for (final MapEntry(key: id, value: stops) in map.stations.entries) {
      if (!view.contains(stops.first.position)) continue;
      final onFocus = route != null ? onRoute.contains(id) : focusLine == null || stops.any((x) => _inFocus(x.lineId));
      fill.color = PixelColors.card.withValues(alpha: onFocus ? 1 : 0.5);
      outline.color = PixelColors.ink.withValues(alpha: onFocus ? 1 : 0.25);
      final got = stamp.on && stamp.visited.contains(id);
      if (stamp.on) {
        fill.color = got ? const Color(0xFFFFE7A0) : const Color(0xCCECEBE6);
        outline.color = got ? const Color(0xFFB98516) : const Color(0x66808590);
      }
      // Zoomed far out the whole network is on screen: only transfer
      // stations get a dot, so the lines stay readable.
      // (A sparse map keeps every station much further out: they are far apart.)
      if (s < (sparse ? 0.09 : 0.3) && stops.length == 1 && id != selected) continue;
      // All of Kanto on screen: only the big stations, or the middle is one white blob.
      if (s < (sparse ? 0.025 : 0.12) && !_major.contains(id) && id != selected) continue;
      if ((focusLine != null || route != null) && !onFocus && s < 0.6) continue;
      final pts = [for (final x in stops) sp(x.position)];
      if (pts.length > 1) {
        // Transfer station: one white pill round its stop on each line.
        var box = Rect.fromPoints(pts.first, pts.first);
        for (final p in pts) {
          box = box.expandToInclude(Rect.fromPoints(p, p));
        }
        // Keep every track inside the outline, even at wide junctions.
        final compact = id.startsWith('tokyo.') ? ((box.longestSide - 6) / 14).clamp(0.0, 1.0) : 0.0;
        final pad = r + 2 - compact * (2 + r * 0.22);
        final rr = RRect.fromRectAndRadius(box.inflate(pad), Radius.circular(pad));
        placed.tryAdd(rr.outerRect.inflate(1), reserve: true);
        canvas.drawRRect(rr, fill);
        canvas.drawRRect(rr, outline..strokeWidth = r < 3 ? 1.2 : (r < 5 ? 2 : 3));
      } else {
        placed.tryAdd(Rect.fromCircle(center: pts.first, radius: r + 1), reserve: true);
        canvas.drawCircle(pts.first, r, fill);
        canvas.drawCircle(pts.first, r, outline..strokeWidth = r < 3 ? 1.0 : (r < 5 ? 1.6 : 2.4));
      }
      if (got && stamp.stayed.contains(id)) _star(canvas, pts.first.translate(r + 3, -r - 3), math.max(4, r * 0.9));
      if (id == selected) {
        for (final (rad, a) in [(r + 18.0, 0x33), (r + 10.0, 0x77)]) {
          canvas.drawCircle(
            pts.first,
            rad,
            Paint()
              ..color = Color.fromARGB(a, 46, 148, 71)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 4,
          );
        }
      }
    }

    // ---- stickers the user stuck on stations after trips ----
    // They shrink with the map (within a readable size) and fade out far
    // out, where they would cover the middle of Tokyo.
    final stickerAlpha = mapStickerAlpha(s);
    if (stickerAlpha > 0) {
      final stickerSize = mapStickerSize(s);
      final paint = Paint()
        ..filterQuality = FilterQuality.none
        ..color = Color.fromRGBO(0, 0, 0, stickerAlpha);
      for (final MapEntry(key: id, value: name) in stickers.entries) {
        final img = stickerImages[name];
        final stops = map.stopsOf(id);
        if (img == null || stops.isEmpty || !view.contains(stops.first.position)) continue;
        var box = Rect.fromPoints(sp(stops.first.position), sp(stops.first.position));
        for (final x in stops) {
          box = box.expandToInclude(Rect.fromPoints(sp(x.position), sp(x.position)));
        }
        // A pin stands on this station (a course stop, or an end of my route): go below it.
        final pinned =
            (course?.any((c) => (c.at - stops.first.position).distance < 1) ?? false) ||
            (route?.stops.any((x) => x.stationId == id && x.kind != RouteStopKind.change) ?? false);
        final k = stickerSize / math.max(img.width, img.height);
        final w = img.width * k, h = img.height * k;
        canvas.save();
        final at = mapStickerCentre(box, r, Size(w, h), below: pinned);
        canvas.translate(at.dx, at.dy);
        // Slightly tilted, like a real sticker.
        canvas.rotate(((id.hashCode % 7) - 3) * 0.04);
        canvas.drawImageRect(
          img,
          Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
          Rect.fromCenter(center: Offset.zero, width: w, height: h),
          paint,
        );
        canvas.restore();
      }
    }

    // ---- a sightseeing course: numbered stops (gold once stamped) ----
    if (course != null) {
      for (final (k, stop) in course!.indexed) {
        final p = sp(stop.at).translate(0, -22);
        canvas.drawCircle(p.translate(0, 22), 5, Paint()..color = const Color(0x55000000));
        canvas.drawCircle(p, 14, Paint()..color = PixelColors.card);
        canvas.drawCircle(p, 12, Paint()..color = stop.done ? const Color(0xFFE0A21C) : const Color(0xFF3A7BD5));
        final tp = _tp(stop.done ? '✓' : '${k + 1}', 13, PixelColors.card);
        tp.paint(canvas, p - Offset(tp.width / 2, tp.height / 2));
      }
    }

    // ---- my route: start, changes, destination ----
    final ends = <String>{};
    if (route != null) {
      for (final stop in route.stops) {
        final p = sp(stop.at);
        if (stop.kind == RouteStopKind.change) {
          canvas.drawCircle(p, r + 4, Paint()..color = PixelColors.card);
          canvas.drawCircle(
            p,
            r + 4,
            Paint()
              ..color = PixelColors.ink
              ..style = PaintingStyle.stroke
              ..strokeWidth = 3,
          );
          continue;
        }
        ends.add(stop.stationId);
        final start = stop.kind == RouteStopKind.start;
        final color = start ? const Color(0xFF2E9447) : const Color(0xFFE0513F);
        // A pin standing on the station.
        final head = p.translate(0, -24);
        final pin = Path()
          ..moveTo(p.dx, p.dy - 2)
          ..lineTo(head.dx - 8, head.dy + 6)
          ..lineTo(head.dx + 8, head.dy + 6)
          ..close();
        canvas.drawCircle(p, 4, Paint()..color = const Color(0x55000000));
        canvas.drawPath(pin, Paint()..color = color);
        canvas.drawCircle(head, 13, Paint()..color = PixelColors.card);
        canvas.drawCircle(head, 11, Paint()..color = color);
        final tp = _tp(start ? _startMark : _endMark, 12, PixelColors.card);
        tp.paint(canvas, head - Offset(tp.width / 2, tp.height / 2));
        placed.tryAdd(Rect.fromCircle(center: head, radius: 14), reserve: true);
      }
    }

    // ---- names: minor ones only when zoomed in, never overlapping ----
    final font = (11 + 7 * (s - 0.4)).clamp(11.0, 19.0);
    final order = _labelOrder[map] ??= (map.stations.keys.toList()
      ..sort((a, b) {
        final ma = _major.contains(a) ? 1 : 0, mb = _major.contains(b) ? 1 : 0;
        if (ma != mb) return mb - ma;
        return map.stopsOf(b).length - map.stopsOf(a).length;
      }));
    // A station on one line only gets its name from this zoom on.
    final minorFrom = 0.6, transferFrom = 0.32;
    for (final id in order) {
      final all = map.stopsOf(id);
      if (!view.contains(all.first.position)) continue;
      final major = _major.contains(id);
      if (route != null) {
        // Only the route's names (the ends and changes at every zoom).
        if (!onRoute.contains(id)) continue;
        final key = ends.contains(id) || route.stops.any((x) => x.stationId == id);
        if (!key && s < transferFrom) continue;
      } else {
        if (focusLine != null && !all.any((x) => _inFocus(x.lineId))) continue;
        if (!major && s < (all.length > 1 ? transferFrom : minorFrom)) continue;
      }
      final station = city.station(id);
      // Transfer stations take their name from the outer (loop) side.
      final at = all.length > 1
          ? all.firstWhere((x) => x.label == LabelSide.right, orElse: () => all.first)
          : all.first;
      // Use the outer edge of the whole transfer marker, not one track.
      var marker = Rect.fromPoints(sp(at.position), sp(at.position));
      for (final stop in all) {
        final point = sp(stop.position);
        marker = marker.expandToInclude(Rect.fromPoints(point, point));
      }
      marker = marker.inflate(r + (all.length > 1 ? 8 : 6));
      // Japanese first (as on the signs) or the app's language first; the
      // other one small underneath when zoomed in.
      // (Without the 「（千代田区）」 / "(Chiyoda)" that only tells two stations of one name apart.)
      final main = mapStationName(stamp.namesJa ? station.name.ja : station.name.of(lang));
      final sub = stamp.namesJa
          ? (s > 1.3 ? (lang == 'ja' ? station.kana : mapStationName(station.name.of(lang))) : null)
          : (s > 0.9 ? mapStationName(station.name.ja) : null);
      final fs = ((font * (major ? 1.15 : 1)) * 2).roundToDouble() / 2;
      // Prefer the designed side. Try the other sides before dropping
      // the secondary name, then the station label itself.
      bool drawName(String? secondary, {bool force = false}) {
        for (final side in [at.label, ...LabelSide.values.where((side) => side != at.label)]) {
          final (anchor, origin) = switch (side) {
            LabelSide.right => (_Anchor.left, marker.centerRight),
            LabelSide.left => (_Anchor.right, marker.centerLeft),
            LabelSide.top => (_Anchor.bottom, marker.topCenter),
            LabelSide.bottom => (_Anchor.top, marker.bottomCenter),
          };
          final rect = _bounds(main, secondary, origin, anchor, fs);
          if (!rect.overlaps(Offset.zero & size)) continue;
          if (!placed.tryAdd(rect, reserve: force)) continue;
          _label(canvas, main, origin, size: fs, color: PixelColors.ink, anchor: anchor, sub: secondary);
          return true;
        }
        return false;
      }

      if (!drawName(sub) && (sub == null || !drawName(null)) && ends.contains(id)) drawName(null, force: true);
    }

    // ---- landmark names: on top of the lines, where no station name is ----
    for (final (name, at) in lmNames) {
      final rect = _bounds(name, null, at, _Anchor.top, 12);
      if (!placed.tryAdd(rect)) continue;
      _label(canvas, name, at, size: 12, color: const Color(0xFF60666F), anchor: _Anchor.top);
    }
  }

  /// A small gold star (a gold stamp: the user stayed at the station).
  static void _star(Canvas canvas, Offset c, double r) {
    final p = Path();
    for (var i = 0; i < 10; i++) {
      final a = -math.pi / 2 + i * math.pi / 5;
      final rr = i.isEven ? r : r * 0.45;
      final q = c + Offset(rr * math.cos(a), rr * math.sin(a));
      i == 0 ? p.moveTo(q.dx, q.dy) : p.lineTo(q.dx, q.dy);
    }
    p.close();
    canvas.drawPath(
      p,
      Paint()
        ..color = const Color(0xFFFFFFFF)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );
    canvas.drawPath(p, Paint()..color = const Color(0xFFE8B33A));
  }

  /// Name colours at night: ink becomes a soft white, greys a light grey.
  static Color _nightText(Color c) => c == PixelColors.ink ? const Color(0xFFF2F0E6) : const Color(0xFFC8CEDF);

  TextPainter _tp(String text, double size, Color color, {Paint? stroke}) {
    final key = (text, size, color.toARGB32(), stroke?.strokeWidth);
    final hit = _textCache[key];
    if (hit != null) return hit;
    if (_textCache.length > 4000) _textCache.clear();
    final base = pixelStyle(size: 16, color: color);
    return _textCache[key] = TextPainter(
      text: TextSpan(
        text: text,
        style: base.copyWith(fontSize: size, color: stroke == null ? color : null, foreground: stroke),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
  }

  Offset _topLeft(TextPainter front, double totalH, Offset o, _Anchor a) => switch (a) {
    _Anchor.left => Offset(o.dx, o.dy - front.height / 2),
    _Anchor.right => Offset(o.dx - front.width, o.dy - front.height / 2),
    _Anchor.top => Offset(o.dx - front.width / 2, o.dy),
    _Anchor.bottom => Offset(o.dx - front.width / 2, o.dy - totalH),
  };

  Rect _bounds(String text, String? sub, Offset o, _Anchor a, double size) {
    final tp = _tp(text, size, PixelColors.ink);
    final second = sub == null ? null : _tp(sub, _subSize(size), _subColor);
    final height = tp.height + (second?.height ?? 0);
    final width = math.max(tp.width, second?.width ?? 0.0);
    final tl = _topLeft(tp, height, o, a);
    final left = switch (a) {
      _Anchor.left => o.dx,
      _Anchor.right => o.dx - width,
      _ => o.dx - width / 2,
    };
    return Rect.fromLTWH(left, tl.dy, width, height).inflate(2);
  }

  double _subSize(double size) => math.max(11, size * 0.65);
  Color get _subColor => night ? const Color(0xFFD7DFEF) : const Color(0xFF4C5563);

  /// The pale rims round the names (made once, not for every name on every frame).
  static final _halos = <(bool, double), Paint>{};

  void _label(
    Canvas canvas,
    String text,
    Offset o, {
    required double size,
    required Color color,
    required _Anchor anchor,
    String? sub,
  }) {
    Paint halo(double w) => _halos[(night, w)] ??= (Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..strokeJoin = StrokeJoin.round
      ..color = night ? const Color(0xE6141A2E) : const Color(0xF2FAFAF6));
    final front = _tp(text, size, night ? _nightText(color) : color);
    final subColor = _subColor;
    final subFront = sub == null ? null : _tp(sub, _subSize(size), subColor);
    final tl = _topLeft(front, front.height + (subFront?.height ?? 0), o, anchor);
    _tp(text, size, night ? _nightText(color) : color, stroke: halo(4)).paint(canvas, tl);
    front.paint(canvas, tl);
    if (subFront != null) {
      final st = switch (anchor) {
        _Anchor.left => Offset(tl.dx, tl.dy + front.height),
        _Anchor.right => Offset(tl.dx + front.width - subFront.width, tl.dy + front.height),
        _ => Offset(o.dx - subFront.width / 2, tl.dy + front.height),
      };
      _tp(sub!, _subSize(size), subColor, stroke: halo(3)).paint(canvas, st);
      subFront.paint(canvas, st);
    }
  }

  @override
  bool shouldRepaint(_MapOverlayPainter old) =>
      old.map != map ||
      old.lang != lang ||
      old.selected != selected ||
      old.focusLine != focusLine ||
      old.route != route ||
      old.labels != labels ||
      old.night != night ||
      old.stamp != stamp ||
      old.course?.length != course?.length ||
      old.stickers != stickers ||
      old.stickerImages.length != stickerImages.length ||
      old.swap != swap ||
      old.art != art;
}

// ---------------- chrome ----------------

/// Zoom from which the landmark pictures fade in: Tokyo is full of lines
/// and names, so only when zoomed in; Tottori's few lines leave room for
/// them almost from the start.
/// Screen pixels per picture pixel of a decor picture at map zoom [s]. The
/// small scenery (unit >= 1) grows with the map up to 1.05x so coarse sprites
/// stay delicate over the fine zoom tiles; the buildings of the fine tiles
/// (unit below 1) stay between 0.55x and 0.92x their own pixels, harmonising
/// with the landmarks without towering over streets or station names.
double decorScale(double unit, double s) => unit >= 1 ? (unit * s).clamp(0.0, 1.05) : (unit * s).clamp(0.55, 0.92);

double landmarksFrom(String cityId) => cityId == 'tokyo' ? 0.42 : 0.085;

/// Railway companies for the chips, in the order shown.
/// How far (map units) the outer picture's sea is carried on above it where a
/// city has open sea all along the north, and its base colour.
bool hasNorthSea(String cityId) => _northSea.contains(cityId);

const _northSea = {'tottori'};
const outerReach = 30000.0;
const outerSea = Color(0xFF96C4E4);

const _groups = <String, ({String ja, String ko, String en})>{
  'jr': (ja: 'JR', ko: 'JR', en: 'JR'),
  'metro': (ja: '東京メトロ', ko: '도쿄 메트로', en: 'Tokyo Metro'),
  'toei': (ja: '都営', ko: '도에이', en: 'Toei'),
  'tokyu': (ja: '東急', ko: '도큐', en: 'Tokyu'),
  'odakyu': (ja: '小田急', ko: '오다큐', en: 'Odakyu'),
  'keio': (ja: '京王', ko: '게이오', en: 'Keio'),
  'seibu': (ja: '西武', ko: '세이부', en: 'Seibu'),
  'tobu': (ja: '東武', ko: '도부', en: 'Tobu'),
  'keisei': (ja: '京成・北総', ko: '게이세이·호쿠소', en: 'Keisei / Hokuso'),
  'keikyu': (ja: '京急', ko: '게이큐', en: 'Keikyu'),
  'sotetsu': (ja: '相鉄', ko: '소테쓰', en: 'Sotetsu'),
  'yokohama': (ja: '横浜', ko: '요코하마', en: 'Yokohama'),
  'keihan': (ja: '京阪', ko: '게이한', en: 'Keihan'),
  'nankai': (ja: '南海', ko: '난카이', en: 'Nankai'),
  'hankyu': (ja: '阪急', ko: '한큐', en: 'Hankyu'),
  'kintetsu': (ja: '近鉄', ko: '긴테쓰', en: 'Kintetsu'),
  'nishitetsu': (ja: '西鉄', ko: '니시테쓰', en: 'Nishitetsu'),
  'wakasa': (ja: '若桜鉄道', ko: '와카사 철도', en: 'Wakasa Railway'),
  'chizukyu': (ja: '智頭急行', ko: '지즈 급행', en: 'Chizu Express'),
  'other': (ja: 'その他', ko: '기타', en: 'Others'),
};

/// The same group keys under each city's own company names.
const _cityGroups = <String, Map<String, ({String ja, String ko, String en})>>{
  'osaka': {'metro': (ja: '大阪メトロ', ko: '오사카 메트로', en: 'Osaka Metro')},
  'fukuoka': {'metro': (ja: '福岡市地下鉄', ko: '후쿠오카 지하철', en: 'Fukuoka Subway')},
  'sendai': {'metro': (ja: '仙台市地下鉄', ko: '센다이 지하철', en: 'Sendai Subway')},
  'sapporo': {
    'metro': (ja: '札幌市営地下鉄', ko: '삿포로 지하철', en: 'Sapporo Subway'),
    'streetcar': (ja: '札幌市電', ko: '삿포로 시덴', en: 'Sapporo Streetcar'),
  },
};

/// Top bar: company chips; tapping one lights up its lines and opens a
/// second row with each of them.
class _TopBar extends StatefulWidget {
  const _TopBar({required this.city, required this.focus, required this.onFocus, required this.onSearch});
  final String? focus;
  final ValueChanged<String?> onFocus;
  final CityData city;
  final VoidCallback onSearch;

  @override
  State<_TopBar> createState() => _TopBarState();
}

class _TopBarState extends State<_TopBar> {
  String? _group;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final lang = langOf(context);
    final city = widget.city, focus = widget.focus;
    String name(({String ja, String ko, String en}) g) => switch (lang) {
      'ja' => g.ja,
      'ko' => g.ko,
      _ => g.en,
    };
    final groups = [
      for (final g in _groups.keys)
        if (city.lines.any((l) => l.group == g)) g,
      for (final g in {for (final l in city.lines) l.group})
        if (!_groups.containsKey(g)) g,
    ];
    final open = _group == null
        ? const <RailLine>[]
        : [
            for (final l in city.lines)
              if (l.group == _group) l,
          ];

    Widget chip({required String label, required Color color, required bool on, required VoidCallback onTap}) =>
        Semantics(
          button: true,
          selected: on,
          child: GestureDetector(
            onTap: onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              margin: const EdgeInsets.only(right: 6),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: on ? color.withValues(alpha: 0.18) : PixelColors.background,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: on ? color : Colors.transparent, width: 1.5),
              ),
              child: Opacity(
                opacity: focus == null || on ? 1 : 0.55,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 5),
                    PixelText(label, size: 13),
                  ],
                ),
              ),
            ),
          ),
        );

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      decoration: BoxDecoration(
        color: PixelColors.card.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 10, offset: Offset(0, 2))],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              PixelText(t.tabMap, size: 24),
              const SizedBox(width: 10),
              // The chips scroll in their own room and fade out at its end,
              // so a long row (English names) never runs under the search button.
              Expanded(
                child: _FadeEnd(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.only(right: 14),
                    child: Row(
                      children: [
                        for (final g in groups)
                          chip(
                            label: name(_cityGroups[city.id]?[g] ?? _groups[g] ?? (ja: g, ko: g, en: g)),
                            color: city.lines.firstWhere((l) => l.group == g).color,
                            on: _group == g,
                            onTap: () {
                              final close = _group == g;
                              setState(() => _group = close ? null : g);
                              widget.onFocus(close ? null : 'g:$g');
                            },
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Semantics(
                button: true,
                label: t.mapSearch,
                child: GestureDetector(
                  onTap: widget.onSearch,
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(color: PixelColors.background, shape: BoxShape.circle),
                    child: Icon(Icons.search_rounded, size: 22, color: PixelColors.ink),
                  ),
                ),
              ),
            ],
          ),
          if (open.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: SizedBox(
                height: 28,
                child: _FadeEnd(
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.only(right: 14),
                    children: [
                      for (final line in open)
                        chip(
                          label: line.name.of(lang),
                          color: line.color,
                          on: focus == line.id,
                          onTap: () => widget.onFocus(focus == line.id ? 'g:$_group' : line.id),
                        ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Fades the last few pixels of a row that scrolls sideways: more is there.
class _FadeEnd extends StatelessWidget {
  const _FadeEnd({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => ShaderMask(
    blendMode: BlendMode.dstIn,
    shaderCallback: (r) => LinearGradient(
      colors: const [Color(0xFFFFFFFF), Color(0xFFFFFFFF), Color(0x00FFFFFF)],
      stops: [0, math.max(0, 1 - 18 / math.max(r.width, 1)), 1],
    ).createShader(r),
    child: child,
  );
}

class _MapButton extends StatelessWidget {
  const _MapButton({required this.icon, required this.label, required this.onTap, this.size = 46});
  final IconData icon;
  final String label;
  final double size;

  /// Null while the map is not ready: the button is there, dimmed.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: onTap != null,
    label: label,
    child: GestureDetector(
      onTap: onTap,
      child: Opacity(
        opacity: onTap == null ? 0.55 : 1,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: PixelColors.card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: PixelColors.line),
            boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 8, offset: Offset(0, 2))],
          ),
          child: Icon(icon, size: size * 0.52, color: onTap == null ? PixelColors.muted : PixelColors.ink),
        ),
      ),
    ),
  );
}

/// The map's buttons in the [height] free for them: their size, the gap
/// between them and how many columns they take. Smaller and closer on a
/// short screen, then a second column, so none is ever pushed off screen.
({double size, double gap, int columns}) mapControlsLayout(double height, int count) {
  double tall(double size, double gap, int n) => n * size + (n - 1) * gap;
  if (tall(46, 10, count) <= height) return (size: 46, gap: 10, columns: 1);
  const size = 40.0, gap = 8.0;
  final perColumn = math.max(1, ((height + gap) / (size + gap)).floor());
  return (size: size, gap: gap, columns: (count / perColumn).ceil());
}

/// What the 路線図 tab shows while the map loads: the small picture of all
/// Kanto (as soon as it is in), a pixel loading mark and a short line.
class _MapLoading extends StatelessWidget {
  const _MapLoading({
    required this.preview,
    required this.clock,
    required this.night,
    required this.lang,
    required this.still,
    required this.wrap,
  });
  final ui.Image? preview;
  final Animation<double> clock;
  final bool night, still;
  final String lang;

  /// The night colours over the picture.
  final Widget Function(Widget) wrap;

  static const _text = LocalizedText({'ja': '路線図を読み込み中…', 'ko': '노선도를 불러오는 중…', 'en': 'Loading the map…'});

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      if (preview != null)
        Opacity(
          opacity: 0.6,
          child: wrap(RawImage(image: preview, fit: BoxFit.cover, filterQuality: FilterQuality.none)),
        ),
      // (Clear of the buttons on the right.)
      Container(
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 68),
        child: Semantics(
          liveRegion: true,
          label: _text.of(lang),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            decoration: BoxDecoration(
              color: PixelColors.card,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: PixelColors.line),
              boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 8, offset: Offset(0, 2))],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Four square lamps lighting up one after another.
                AnimatedBuilder(
                  animation: clock,
                  builder: (context, _) {
                    final lit = still ? 3 : (clock.value * 18).floor() % 5;
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < 4; i++)
                          Container(
                            width: 10,
                            height: 10,
                            margin: const EdgeInsets.symmetric(horizontal: 3),
                            color: i < lit ? const Color(0xFF2E9447) : PixelColors.line,
                          ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 8),
                ExcludeSemantics(child: PixelText(_text.of(lang), size: 14, color: PixelColors.muted, maxLines: 2)),
              ],
            ),
          ),
        ),
      ),
    ],
  );
}

/// Station card: name, transfer lines, tips, set as start / destination.
/// Pops true for "start", false for "destination".
/// One small fact of a station, with its icon.
class _FactChip extends StatelessWidget {
  const _FactChip({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(color: PixelColors.background, borderRadius: BorderRadius.circular(16)),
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

class StationSheet extends StatelessWidget {
  const StationSheet({
    super.key,
    this.landmarks = const {},
    required this.city,
    required this.map,
    required this.stationId,
    this.exits = const [],
    this.fact,
  });
  final CityData city;
  final RouteMapData map;
  final String stationId;

  /// When it opened and the nearest toilet, where known.
  final StationFact? fact;
  final Map<String, LandmarkInfo> landmarks;

  /// The station's exits and what is near them (出口ガイド).
  final List<StationExit> exits;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final lang = langOf(context);
    final station = city.station(stationId);
    final tips = map.tips[stationId] ?? const <LocalizedText>[];
    // A place can be reached from several stations. Only use the explicit
    // associations from the city guide, and prefer the station's own advice.
    final sight = tips.isEmpty
        ? map.landmarks.where((lm) => landmarks[landmarkKey(lm)]?.stations.contains(stationId) == true).firstOrNull
        : null;
    final sub = [station.kana, station.name.of(lang == 'ja' ? 'en' : lang)].join(' · ');
    final area = map.areaOf(stationId, lang);
    final walk = station.lines.length > 1 ? station.transferWalkMin(station.lines.first, station.lines.last) : null;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .78),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.end,
                        spacing: 10,
                        children: [
                          PixelText(station.name.ja, size: 36),
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: PixelText(sub, size: 14, color: PixelColors.muted),
                          ),
                        ],
                      ),
                      if (area != null) ...[
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Icon(Icons.place_outlined, size: 14, color: PixelColors.muted),
                            const SizedBox(width: 4),
                            Expanded(child: PixelText(area, size: 16, color: PixelColors.muted, maxLines: 1)),
                          ],
                        ),
                      ],
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Color.alphaBlend(const Color(0x142E9447), PixelColors.card),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: const Color(0x552E9447)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.lightbulb_rounded, color: Color(0xFFDA9720), size: 20),
                                const SizedBox(width: 6),
                                Expanded(child: PixelText(t.mapTips, size: 16, bold: true)),
                              ],
                            ),
                            if (sight != null) ...[
                              const SizedBox(height: 10),
                              PixelText(sight.name.of(lang), size: 16, bold: true),
                              const SizedBox(height: 4),
                              PixelText(landmarks[landmarkKey(sight)]!.about.of(lang), size: 15),
                            ],
                            for (final tip in tips)
                              Padding(padding: const EdgeInsets.only(top: 8), child: PixelText(tip.of(lang), size: 15)),
                            if (sight != null || tips.isNotEmpty)
                              Divider(height: 20, color: PixelColors.line)
                            else
                              const SizedBox(height: 8),
                            PixelText(travelTip(city, stationId).of(lang), size: 15),
                            const SizedBox(height: 8),
                            PixelText(t.mapTipsNote, size: 11, color: PixelColors.muted),
                          ],
                        ),
                      ),
                      // Toilet nearby and the station's age.
                      if (fact case final f? when f.toiletM != null || f.opened != null) ...[
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            if (f.toiletM case final m?)
                              _FactChip(
                                icon: Icons.wc_rounded,
                                text: [
                                  t.factToilet(m),
                                  if (f.toiletWheelchair) t.factWheelchair,
                                  if (f.toiletFee) t.factPaid,
                                ].join(' · '),
                              ),
                            if (f.opened case final d?)
                              _FactChip(
                                icon: Icons.history_edu_rounded,
                                text: t.factOpened(d.year, d.month, japanNow().year - d.year),
                              ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        PixelText(t.factSource, size: 11, color: PixelColors.muted),
                      ],
                      if (exits.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        PixelText(t.exitGuide, size: 13, color: PixelColors.muted),
                        const SizedBox(height: 6),
                        for (final e in exits)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Flexible(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFFFD43B),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: PixelText(e.name.of(lang), size: 13),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(child: PixelText(e.near.of(lang), size: 14)),
                              ],
                            ),
                          ),
                      ],
                      const SizedBox(height: 14),
                      PixelText(t.mapTransfers, size: 13, color: PixelColors.muted),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          for (final id in station.lines)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: PixelColors.background,
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 14,
                                    height: 14,
                                    decoration: BoxDecoration(
                                      color: city.line(id).color,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Flexible(child: PixelText(city.line(id).name.of(lang), size: 16)),
                                ],
                              ),
                            ),
                          if (walk != null)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.directions_walk_rounded, size: 16, color: PixelColors.muted),
                                PixelText(t.transferWalk(walk), size: 13, color: PixelColors.muted),
                              ],
                            ),
                        ],
                      ),
                      // Nearby stations with another name, reached on foot.
                      if (city.walksFrom(stationId).isNotEmpty) ...[
                        const SizedBox(height: 12),
                        PixelText(t.mapWalkTransfers, size: 13, color: PixelColors.muted),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            for (final w in city.walksFrom(stationId))
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                decoration: BoxDecoration(
                                  color: PixelColors.background,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(color: PixelColors.line),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.directions_walk_rounded, size: 16, color: PixelColors.muted),
                                    const SizedBox(width: 4),
                                    Flexible(child: PixelText(city.station(w.stationId).name.ja, size: 16)),
                                    const SizedBox(width: 6),
                                    for (final id in city.station(w.stationId).lines)
                                      Container(
                                        width: 10,
                                        height: 10,
                                        margin: const EdgeInsets.only(right: 3),
                                        decoration: BoxDecoration(
                                          color: city.line(id).color,
                                          borderRadius: BorderRadius.circular(3),
                                        ),
                                      ),
                                    const SizedBox(width: 3),
                                    PixelText(t.walkMinutes(w.minutes), size: 13, color: PixelColors.muted),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: _SheetButton(
                      label: t.mapSetFrom,
                      color: const Color(0xFF2E9447),
                      onTap: () => Navigator.pop(context, true),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _SheetButton(
                      label: t.mapSetTo,
                      color: const Color(0xFFE0513F),
                      onTap: () => Navigator.pop(context, false),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SheetButton extends StatelessWidget {
  const _SheetButton({required this.label, required this.color, required this.onTap});
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: GestureDetector(
      onTap: onTap,
      child: Container(
        height: 52,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(16)),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: PixelText(label, size: 19, color: Colors.white),
        ),
      ),
    ),
  );
}

/// Bottom bar while a route is set on のりば: from → to with the lines,
/// a tap shows all of it; the eye hides / shows it on the map.
class _RouteBar extends StatelessWidget {
  const _RouteBar({
    required this.city,
    required this.route,
    required this.hidden,
    required this.onShow,
    required this.onToggle,
  });

  final CityData city;
  final RouteOnMap route;
  final bool hidden;
  final VoidCallback onShow;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final from = route.stops.first.stationId, to = route.stops.last.stationId;
    return Container(
      height: 54,
      padding: const EdgeInsets.only(left: 12, right: 4),
      decoration: BoxDecoration(
        color: PixelColors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: PixelColors.line),
        boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 10, offset: Offset(0, 3))],
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              button: true,
              label: t.mapRouteShow,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onShow,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        PixelText(t.mapMyRoute, size: 11, color: PixelColors.muted),
                        const SizedBox(width: 6),
                        for (final leg in route.legs)
                          Container(
                            width: 14,
                            height: 5,
                            margin: const EdgeInsets.only(right: 2),
                            decoration: BoxDecoration(
                              color: city.line(leg.lineId).color,
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    PixelText('${city.station(from).name.ja} → ${city.station(to).name.ja}', size: 16, maxLines: 1),
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: hidden ? t.mapRouteShow : t.mapRouteHide,
            onPressed: onToggle,
            icon: Icon(hidden ? Icons.visibility_off_outlined : Icons.visibility_outlined, color: PixelColors.muted),
          ),
        ],
      ),
    );
  }
}

/// What the station marks show: the stamp map (and the stamps), and which
/// language the station names come first in.
@immutable
class _StampLook {
  const _StampLook({
    this.on = false,
    this.visited = const {},
    this.stayed = const {},
    this.doneLines = const {},
    this.namesJa = true,
  });

  final bool on;
  final Set<String> visited;
  final Set<String> stayed;
  final Set<String> doneLines;
  final bool namesJa;

  @override
  bool operator ==(Object other) =>
      other is _StampLook &&
      other.on == on &&
      other.namesJa == namesJa &&
      other.visited.length == visited.length &&
      other.stayed.length == stayed.length &&
      other.doneLines.length == doneLines.length;

  @override
  int get hashCode => Object.hash(on, namesJa, visited.length, stayed.length, doneLines.length);
}

/// Bottom bar of the stamp map: stations stamped, lines finished, gold stamps.
class _StampBar extends StatelessWidget {
  const _StampBar({
    required this.visited,
    required this.total,
    required this.lines,
    required this.gold,
    required this.onClose,
  });
  final int visited;
  final int total;
  final int lines;
  final int gold;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return Container(
      height: 54,
      padding: const EdgeInsets.only(left: 12, right: 4),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF8E2),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE8C66A)),
        boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 10, offset: Offset(0, 3))],
      ),
      child: Row(
        children: [
          const Icon(Icons.approval_rounded, color: Color(0xFFB98516), size: 22),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PixelText(t.mapStampMode, size: 11, color: PixelColors.muted),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: PixelText(t.mapStampSummary(visited, total, lines, gold), size: 15, maxLines: 1),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: t.mapStampMode,
            onPressed: onClose,
            icon: Icon(Icons.close_rounded, color: PixelColors.muted),
          ),
        ],
      ),
    );
  }
}

String _courseTime(AppLocalizations t, String time) =>
    time.endsWith('d') ? t.courseDay : t.courseHours(int.tryParse(time.replaceAll('h', '')) ?? 3);

/// The sightseeing courses, each with its stamp rally progress.
class _CourseSheet extends StatelessWidget {
  const _CourseSheet({required this.city, required this.courses});
  final CityData city;
  final List<GuideCourse> courses;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final lang = langOf(context);
    final my = Services.my;
    bool stamped(String id) => my.loaded && my.stamped(id);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.75),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            PixelText(t.mapCourses, size: 22),
            const SizedBox(height: 4),
            PixelText(t.courseHint, size: 13, color: PixelColors.muted),
            const SizedBox(height: 12),
            for (final c in courses)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Semantics(
                  button: true,
                  child: GestureDetector(
                    onTap: () => Navigator.pop(context, c),
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: c.finished(stamped) ? const Color(0xFFFFF8E2) : PixelColors.background,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: c.finished(stamped) ? const Color(0xFFE8C66A) : PixelColors.line),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(child: PixelText(c.name.of(lang), size: 17, maxLines: 1)),
                              PixelText(_courseTime(t, c.time), size: 12, color: PixelColors.muted),
                            ],
                          ),
                          const SizedBox(height: 4),
                          PixelText(c.about.of(lang), size: 13, color: PixelColors.muted, maxLines: 2),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              for (final st in c.stops) ...[
                                Icon(
                                  stamped(st.station) ? Icons.approval_rounded : Icons.radio_button_unchecked_rounded,
                                  size: 16,
                                  color: stamped(st.station) ? const Color(0xFFB98516) : PixelColors.muted,
                                ),
                                const SizedBox(width: 2),
                                Flexible(
                                  child: PixelText(
                                    city.station(st.station).name.of(lang),
                                    size: 12,
                                    maxLines: 1,
                                    color: stamped(st.station) ? PixelColors.ink : PixelColors.muted,
                                  ),
                                ),
                                const SizedBox(width: 8),
                              ],
                              if (c.finished(stamped))
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFE8B33A),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: PixelText(
                                    t.courseRewardGot(MyStore.courseCoins),
                                    size: 11,
                                    color: PixelColors.card,
                                  ),
                                )
                              else
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: PixelColors.card,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: PixelColors.line),
                                  ),
                                  child: PixelText(
                                    t.courseRewardCoins(MyStore.courseCoins),
                                    size: 11,
                                    color: const Color(0xFFB7791F),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Bottom bar while a course is shown: its name, stamps so far, go and close.
class _CourseBar extends StatelessWidget {
  const _CourseBar({
    required this.course,
    required this.done,
    required this.onShow,
    required this.onGo,
    required this.onClose,
  });
  final GuideCourse course;
  final int done;
  final VoidCallback onShow;
  final VoidCallback onGo;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final lang = langOf(context);
    final finished = done == course.stops.length;
    return Container(
      height: 58,
      padding: const EdgeInsets.only(left: 12, right: 4),
      decoration: BoxDecoration(
        color: PixelColors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: finished ? const Color(0xFFE8C66A) : PixelColors.line),
        boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 10, offset: Offset(0, 3))],
      ),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onShow,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  PixelText(
                    finished ? t.courseDone : t.courseProgress(done, course.stops.length),
                    size: 11,
                    color: finished ? const Color(0xFFB98516) : PixelColors.muted,
                  ),
                  const SizedBox(height: 2),
                  PixelText(course.name.of(lang), size: 15, maxLines: 1),
                ],
              ),
            ),
          ),
          if (!finished)
            TextButton(
              onPressed: onGo,
              child: PixelText(t.courseGo, size: 13, color: PixelColors.title),
            ),
          IconButton(
            tooltip: MaterialLocalizations.of(context).closeButtonLabel,
            onPressed: onClose,
            icon: Icon(Icons.close_rounded, color: PixelColors.muted),
          ),
        ],
      ),
    );
  }
}

/// A sticker on a station, on screen at zoom [s]: its size (it shrinks with
/// the map, between a size that still reads and the full one) and how
/// strongly it shows (gone when all of Kanto is on screen).
double mapStickerSize(double s) => (6 + 28 * s).clamp(13.0, 34.0);
double mapStickerAlpha(double s) => ((s - 0.16) / 0.1).clamp(0.0, 1.0);

/// Where a [size] sticker sits: beside the station's dot or pill (its stops
/// span [stops] on screen, drawn with radius [r]), up and to the left - or
/// down and to the left when a pin stands on the station ([below]) - never on it.
Offset mapStickerCentre(Rect stops, double r, Size size, {bool below = false}) {
  // Clear of the dot's rim (and a transfer station's wider pill).
  final rim = r + 3, dx = size.width / 2 * 0.95, dy = size.height / 2 * 0.95;
  return below
      ? Offset(stops.left - rim * 0.7 - dx, stops.bottom + rim * 0.7 + dy)
      : Offset(stops.left - rim * 0.7 - dx, stops.top - rim * 0.7 - dy);
}

/// A station's name as written on the map: without the bracket at its end
/// that only tells two stations of one name apart in lists, 「小川町（千代田区）」
/// or "Ogawamachi (Chiyoda)" (on the map they are far from each other).
String mapStationName(String name) {
  final cut = _nameBracket.firstMatch(name);
  return cut == null || cut.start == 0 ? name : name.substring(0, cut.start);
}

final _nameBracket = RegExp(r'(（[^（）]*）| \([^()]*\))$');

/// How wide a station's name is on the map, in ems: the widest of the app's
/// languages (Latin letters are about half an em).
double stationNameEms(CityData city, String id) {
  var ems = 1.0;
  for (final v in city.station(id).name.values.values) {
    final name = mapStationName(v);
    var w = 0.0;
    for (final c in name.runes) {
      w += c < 0x2000 ? 0.55 : 1;
    }
    ems = math.max(ems, w);
  }
  return ems;
}

/// Always keep the backing layer under transparent edges and partial tiles.
List<String> mapTilesFor(RouteMapData map, Rect view, double scale) {
  final out = <String>[];
  for (final set in map.layersAt(scale)) {
    final span = set.span;
    final y1 = ((view.bottom - set.origin.dy) / span).floor(), x1 = ((view.right - set.origin.dx) / span).floor();
    for (var ty = ((view.top - set.origin.dy) / span).floor(); ty <= y1; ty++) {
      for (var tx = ((view.left - set.origin.dx) / span).floor(); tx <= x1; tx++) {
        final asset = set.asset(tx, ty);
        if (asset == null) continue;
        out.add(asset);
      }
    }
  }
  return out;
}

/// One layer of the map as build() stacks them: [world] layers are drawn in
/// map units (through the zoom matrix), the others in screen pixels;
/// [filter] is the night colour filter over the layer, if any.
typedef MapLayer = ({String name, CustomPainter painter, bool world, ColorFilter? filter});

/// The map's own painters, bottom to top, for the render and benchmark tools
/// (test/tools/render_map_polish.dart, test/map_paint_bench_test.dart):
/// the same layers as [RouteMapScreen] builds, without the widgets.
@visibleForTesting
List<MapLayer> debugMapLayers({
  required RouteMapData map,
  required CityData city,
  required ui.Image overview,
  ui.FragmentProgram? detail,
  required Map<String, ui.Image> tiles,
  required Map<String, ui.Image> images,
  required TransformationController matrix,
  required Animation<double> clock,
  String lang = 'ja',
  bool night = false,
  bool still = false,
  List<SeasonSpot> seasonal = const [],
  TrainSim? sim,
  Listenable? trainClock,
  Map<String, String> stickers = const {},
  Map<String, ui.Image> stickerImages = const {},
  DateTime? now,
  MapPlace? me,
  double? meHeading,
  double meAccuracy = 0,
}) {
  _MapOverlayPainter overlay(bool labels) => _MapOverlayPainter(
    map: map,
    city: city,
    lang: lang,
    matrix: matrix,
    landmarks: images,
    selected: null,
    focusLine: null,
    route: null,
    night: night,
    labels: labels,
    stickers: labels ? stickers : const {},
    stickerImages: stickerImages,
    swap: now == null ? const {} : MapSeasons.landmarkArtAt(now),
  );
  return [
    (
      name: 'terrain',
      painter: _TerrainPainter(
        overview,
        map.size,
        outer: map.outer == null ? null : images[map.outer!.image],
        outerAt: map.outer,
        northSea: hasNorthSea(city.id),
        tiles: tiles,
        detail: matrix.value.storage[0] >= _detailZoom ? detail : null,
        tileRevision: tiles.length,
        sets: map.layersAt(matrix.value.storage[0]),
        origin: map.terrainOrigin,
        scale: map.terrainScale,
      ),
      world: true,
      filter: night ? _RouteMapScreenState._nightGround : null,
    ),
    (name: 'glints', painter: _GlintPainter(map.glints, clock), world: true, filter: null),
    if (seasonal.isNotEmpty)
      (
        name: 'season',
        painter: SeasonPainter(
          spots: seasonal,
          images: images,
          matrix: matrix,
          clock: clock,
          night: night,
          still: still,
        ),
        world: false,
        filter: null,
      ),
    (
      name: 'moving',
      painter: _MovingPainter(
        map: map,
        swap: now == null ? const {} : MapSeasons.landmarkArtAt(now),
        cityId: city.id,
        night: night,
        images: images,
        matrix: matrix,
        clock: clock,
        still: still,
      ),
      world: false,
      filter: null,
    ),
    (name: 'lines', painter: overlay(false), world: false, filter: null),
    if (sim != null)
      (
        name: 'trains',
        painter: TrainPainter(sim: sim, matrix: matrix, clock: trainClock ?? clock, visible: (_) => 1, night: night),
        world: false,
        filter: null,
      ),
    if (SeasonPainter.hasSky(seasonal))
      (
        name: 'season_sky',
        painter: SeasonPainter(
          spots: seasonal,
          images: images,
          matrix: matrix,
          clock: clock,
          night: night,
          still: still,
          sky: true,
        ),
        world: false,
        filter: null,
      ),
    (name: 'names', painter: overlay(true), world: false, filter: null),
    if (me != null)
      (
        name: 'me',
        painter: MyLocationPainter(
          place: me,
          matrix: matrix,
          clock: clock,
          heading: meHeading,
          accuracyM: meAccuracy,
          still: still,
        ),
        world: false,
        filter: null,
      ),
  ];
}

/// Pictures the map screen has loaded so far (landmarks, scenery, seasons,
/// ground tiles), for test/tools/render_map_load.dart.
@visibleForTesting
int debugMapPictureCount(State<RouteMapScreen> state) {
  final s = state as _RouteMapScreenState;
  return s._landmarkImages.length + s._tiles.length;
}
