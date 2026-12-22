// Plays ten "start tracking" situations against the real TripController and
// TripScreen and writes what the user would see (log + screenshots) into
// docs/captures/sim_tracking/. An observation tool: it records, it does not judge.
//   flutter test --no-pub test/tools/sim_tracking_start.dart
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tsugiwa_metro/core/services.dart';
import 'package:tsugiwa_metro/data/models/city.dart';
import 'package:tsugiwa_metro/data/models/timetable.dart';
import 'package:tsugiwa_metro/data/models/train_run.dart';
import 'package:tsugiwa_metro/data/my_store.dart';
import 'package:tsugiwa_metro/features/trip/location_source.dart';
import 'package:tsugiwa_metro/features/trip/route_finder.dart';
import 'package:tsugiwa_metro/features/trip/trip_controller.dart';
import 'package:tsugiwa_metro/features/trip/trip_estimator.dart';
import 'package:tsugiwa_metro/features/trip/trip_plan.dart';
import 'package:tsugiwa_metro/features/trip/trip_screen.dart';
import 'package:tsugiwa_metro/l10n/app_localizations.dart';
import 'package:tsugiwa_metro/platform/live_status_bridge.dart';

const boardText = '탔어요 · 출발하기';

class _FakeLocation implements LocationSource {
  final fixes = StreamController<GpsFix>.broadcast();
  @override
  Future<bool> ensurePermission() async => true;
  @override
  Future<bool> hasPermission() async => true;
  @override
  Future<GpsFix?> currentFix() async => null;
  @override
  Stream<GpsFix> watch({GpsPower power = GpsPower.precise, bool background = false}) => fixes.stream;
  @override
  Stream<double> heading() => const Stream.empty();
}

CityData _loadTokyo() {
  dynamic read(String f) => jsonDecode(File('assets/cities/tokyo/$f').readAsStringSync());
  return CityData.fromJson(
    city: read('city.json') as Map<String, dynamic>,
    stations: read('stations.json') as List<dynamic>,
    lines: read('lines.json') as List<dynamic>,
    timetables: read('timetables.json') as Map<String, dynamic>,
    walks: read('walks.json') as List<dynamic>,
    throughs: read('through.json') as List<dynamic>,
    trains: read('trains.json') as Map<String, dynamic>,
  );
}

final tokyo = _loadTokyo();
final out = Directory('docs/captures/sim_tracking')..createSync(recursive: true);
final logFile = File('${out.path}/log.txt');
bool _fontsLoaded = false;

String hms(DateTime phone) {
  final j = phone.toUtc().add(const Duration(hours: 9));
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(j.hour)}:${two(j.minute)}:${two(j.second)}';
}

int jstSecOfDay(DateTime phone) {
  final j = phone.toUtc().add(const Duration(hours: 9));
  return j.hour * 3600 + j.minute * 60 + j.second;
}

String trainText(TrainDeparture? d) =>
    d == null ? 'none' : '${d.run.kind} ${LineTimetable.clock(d.departMin)}발 #${d.run.no}';

/// Where a train on [p]'s timeline is at second [sec]: straight lines between stops.
(double, double) posAt(TripPlan p, int sec) {
  for (var i = 0; i < p.lastIndex; i++) {
    final a = p.stops[i], b = p.stops[i + 1];
    if (sec < b.arriveSec) {
      final sa = tokyo.station(a.stationId), sb = tokyo.station(b.stationId);
      final run = b.arriveSec - a.departSec;
      final f = run <= 0 ? 0.0 : ((sec - a.departSec) / run).clamp(0.0, 1.0);
      return (sa.lat + (sb.lat - sa.lat) * f, sa.lng + (sb.lng - sa.lng) * f);
    }
  }
  final e = tokyo.station(p.stops.last.stationId);
  return (e.lat, e.lng);
}

class Sim {
  Sim(this.tester, this.id, int h, int m, [int s = 0]) : phoneNow = DateTime.utc(2026, 11, 17, h - 9, m, s);

  final WidgetTester tester;
  final String id;
  DateTime phoneNow;
  final loc = _FakeLocation();
  final buf = StringBuffer();
  final errors = <String>[];
  final key = GlobalKey();
  late TripController c;
  StreamSubscription<TripEvent>? _sub;
  void Function(FlutterErrorDetails)? _oldOnError;

  DateTime get jstNaive {
    final j = phoneNow.add(const Duration(hours: 9));
    return DateTime(j.year, j.month, j.day, j.hour, j.minute, j.second);
  }

  static final wall = Stopwatch()..start();
  void log(String s) {
    buf.writeln('[$id] ${hms(phoneNow)} $s');
    stderr.writeln('+${wall.elapsed.inSeconds}s [$id] $s');
  }

  Future<void> init() async {
    SharedPreferences.setMockInitialValues({});
    Services.my = MyStore()..lines = {for (final l in tokyo.lines) l.id: l.stations};
    if (!_fontsLoaded) {
      _fontsLoaded = true;
      await tester.runAsync(() async {
        final sys = FontLoader('Roboto')..addFont(rootBundle.load('assets/fonts/DotGothic16-Regular.ttf'));
        await sys.load();
        for (final f in ['DotGothic16-Regular.ttf', 'Galmuri11.ttf']) {
          final font = FontLoader(f.startsWith('Dot') ? 'DotGothic16' : 'Galmuri11')
            ..addFont(rootBundle.load('assets/fonts/$f'));
          await font.load();
        }
        var dir = File(Platform.resolvedExecutable).parent;
        while (dir.parent.path != dir.path && !dir.path.endsWith('artifacts')) {
          dir = dir.parent;
        }
        final otf = File('${dir.path}/material_fonts/materialicons-regular.otf');
        if (otf.existsSync()) {
          final icons = FontLoader('MaterialIcons')
            ..addFont(Future.value(ByteData.sublistView(otf.readAsBytesSync())));
          await icons.load();
        }
      });
    }
    _oldOnError = FlutterError.onError;
    FlutterError.onError = (d) {
      final line = d.exceptionAsString().split('\n').first;
      if (!errors.contains(line)) errors.add(line);
    };
  }

  TripController make(RouteResult route, {bool waiting = true, TrainDeparture? first, bool locked = false}) {
    final plan = TripPlan.build(tokyo, route, jstNaive, firstTrain: first);
    return TripController(
      city: tokyo,
      plan: plan,
      lang: 'ko',
      location: loc,
      bridge: const NoopLiveStatusBridge(),
      clock: () => phoneNow,
      trainLocked: locked,
      waitingToBoard: waiting && plan.initialElapsedSec == 0,
    );
  }

  Future<void> mount(TripController controller, {String lang = 'ko', Size size = const Size(390, 844)}) async {
    unawaited(_sub?.cancel());
    c = controller;
    _sub = c.events.listen((e) => log('EVENT ${e.name}'));
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MaterialApp(
          key: UniqueKey(),
          debugShowCheckedModeBanner: false,
          locale: Locale(lang),
          localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
          supportedLocales: AppLocalizations.supportedLocales,
          home: TripScreen(controller: c),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<void> advance(Duration d, {Duration step = const Duration(seconds: 5)}) async {
    var left = d;
    while (left > Duration.zero) {
      final s = left < step ? left : step;
      phoneNow = phoneNow.add(s);
      await tester.pump(s);
      left -= s;
    }
  }

  Future<void> fix(double lat, double lng, {double acc = 15}) async {
    loc.fixes.add(GpsFix(lat: lat, lng: lng, accuracyM: acc, time: phoneNow));
    await tester.pump();
  }

  List<String> texts() {
    final seen = <String>{};
    for (final w in tester.widgetList<Text>(find.byType(Text))) {
      final s = (w.data ?? w.textSpan?.toPlainText() ?? '').replaceAll('\n', ' / ').trim();
      if (s.isNotEmpty) seen.add(s);
    }
    return seen.toList();
  }

  void rec(String label, {bool showTexts = false, int maxTexts = 34}) {
    final s = c.snapshot;
    final st = tokyo.station(c.plan.stops[s.currentIndex].stationId).name.of('ko');
    final etaMin = (s.eta.difference(phoneNow).inSeconds / 60).toStringAsFixed(1);
    log(
      '$label | wait=${c.waitingToBoard ? 'Y' : 'n'} appr=${c.approaching ? 'Y' : 'n'} '
      '| #${s.currentIndex} $st ${s.atStation ? '정차' : '주행'} 남은역=${s.remainingStops} el=${s.elapsedSec}s '
      '| ETA ${hms(s.eta)} ($etaMin분) | ${trainText(c.currentTrain)}'
      '${c.autoMatchedTrain ? ' [GPS일치]' : ''} | gps=${c.gpsState.name}',
    );
    if (showTexts) buf.writeln('      화면: ${texts().take(maxTexts).join(' ¦ ')}');
  }

  Future<void> shot(String name) async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pump(const Duration(milliseconds: 40));
    }
    await tester.runAsync(() async {
      final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final img = await b.toImage(pixelRatio: 2);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      File('${out.path}/${id}_$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  Future<bool> tap(String text) async {
    final f = find.text(text);
    if (f.evaluate().isEmpty) {
      log('!! "$text" 화면에 없음');
      return false;
    }
    await tester.ensureVisible(f.first);
    await tester.pump();
    await tester.tap(f.first, warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 60));
    return true;
  }

  /// Rides on (no GPS unless [each] feeds it) until arrival.
  Future<void> ride({
    Set<int> recAt = const {},
    int maxMin = 120,
    Future<void> Function()? each,
    int stepSec = 5,
  }) async {
    var last = c.snapshot.currentIndex;
    final end = phoneNow.add(Duration(minutes: maxMin));
    while (!c.snapshot.arrived && phoneNow.isBefore(end)) {
      await advance(Duration(seconds: stepSec), step: Duration(seconds: stepSec));
      if (each != null) await each();
      final i = c.snapshot.currentIndex;
      if (i != last) {
        last = i;
        if (recAt.contains(i)) rec('역 #$i 도착');
      }
    }
    rec(c.snapshot.arrived ? '도착' : '!! $maxMin분 안에 도착 못함');
  }

  Future<void> finish() async {
    // Pictures still loading (real I/O) must land before the screen goes,
    // or the test never completes.
    Future<void> drain() async {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pump(const Duration(milliseconds: 40));
      }
    }

    await drain();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 8));
    await drain();
    // Not awaited: the trip's event stream is closed by now and the
    // cancel never completes under the test clock.
    unawaited(_sub?.cancel());
    FlutterError.onError = _oldOnError;
    tester.view.reset();
    for (final e in errors) {
      buf.writeln('[$id] FLUTTER ERROR: $e');
    }
    buf.writeln();
    logFile.writeAsStringSync(buf.toString(), mode: FileMode.append);
  }
}

RouteResult ginza(DateTime at) => RouteFinder(tokyo).find('tokyo.shibuya', 'tokyo.asakusa', at: at)!;

RouteResult yurikamome() {
  final line = tokyo.line('tokyo.yurikamome');
  return RouteResult([RouteLeg(lineId: line.id, forward: true, stationIds: line.stations)]);
}

const yamanote = RouteResult([
  RouteLeg(
    lineId: 'tokyo.yamanote',
    forward: true,
    stationIds: ['tokyo.shinjuku', 'tokyo.yoyogi', 'tokyo.harajuku', 'tokyo.shibuya'],
  ),
]);

void main() {
  if (logFile.existsSync()) logFile.deleteSync();

  testWidgets('S01 지하 시간표 노선: 대기 후 탑승, 끝까지', (tester) async {
    final sim = Sim(tester, 'S01', 12, 10);
    await sim.init();
    await sim.mount(sim.make(ginza(sim.jstNaive)));
    final c = sim.c;
    sim.rec('시작', showTexts: true);
    await sim.shot('1_waiting');
    await sim.advance(const Duration(seconds: 45));
    sim.rec('45초 대기');
    final left = c.departAt.difference(sim.phoneNow).inSeconds;
    sim.log('표시 열차 출발까지 $left초');
    if (left > 20) await sim.advance(Duration(seconds: left - 20), step: const Duration(seconds: 1));
    final train = c.currentTrain!;
    final printed = train.arriveMinAt('tokyo.asakusa')! * 60;
    sim.rec('탑승 탭 직전(출발 20초 전)');
    await sim.tap(boardText);
    sim.rec('탑승 탭 직후', showTexts: true);
    sim.log('탭 후 열차=${trainText(c.currentTrain)} / ETA−시간표 도착 = ${jstSecOfDay(c.snapshot.eta) - printed}초');
    await sim.advance(const Duration(seconds: 1), step: const Duration(seconds: 1));
    await sim.shot('2_departing');
    await sim.advance(const Duration(seconds: 5), step: const Duration(seconds: 1));
    sim.rec('탑승 6초 뒤');
    await sim.shot('3_riding');
    await sim.ride(recAt: {1, 3, c.plan.lastIndex - 1});
    sim.log('실제 도착 − 시간표 도착 = ${jstSecOfDay(sim.phoneNow) - printed}초');
    await sim.advance(const Duration(seconds: 2));
    await sim.shot('4_arrived');
    await sim.finish();
  });

  testWidgets('S02 열차를 골라 두고 일찍 탑승', (tester) async {
    final sim = Sim(tester, 'S02', 12, 10);
    await sim.init();
    await sim.mount(sim.make(ginza(sim.jstNaive)));
    final c = sim.c;
    const nowMin = 12 * 60 + 10;
    final later = c.candidateTrains().firstWhere((d) => (d.departMin - nowMin) * 60 >= 150);
    c.selectTrain(later);
    await tester.pump();
    final printed = later.arriveMinAt('tokyo.asakusa')! * 60;
    final depLeft = (later.departMin - nowMin) * 60;
    sim.rec('${trainText(later)} 선택 (출발 $depLeft초 전)', showTexts: true);
    await sim.tap(boardText);
    sim.rec('일찍 탑승 탭 직후');
    sim.log('ETA−시간표 도착 = ${jstSecOfDay(c.snapshot.eta) - printed}초 (음수 = 실제보다 이르게 표시)');
    await sim.shot('1_early_board');
    await sim.advance(Duration(seconds: depLeft));
    sim.rec('시간표상 출발 순간');
    await sim.advance(const Duration(seconds: 60));
    sim.rec('출발 60초 뒤');
    sim.log('ETA−시간표 도착 = ${jstSecOfDay(c.snapshot.eta) - printed}초');
    await sim.finish();
  });

  testWidgets('S03 안 타고 13분: 열차 넘어가기', (tester) async {
    final sim = Sim(tester, 'S03', 12, 10);
    await sim.init();
    await sim.mount(sim.make(ginza(sim.jstNaive)));
    final c = sim.c;
    sim.rec('시작');
    var key = c.currentTrain?.key;
    var dep = c.currentTrain?.departMin ?? 0;
    var shown30 = false;
    var shots = 0;
    for (var i = 0; i < 13 * 60; i++) {
      await sim.advance(const Duration(seconds: 1), step: const Duration(seconds: 1));
      final late = jstSecOfDay(sim.phoneNow) - dep * 60;
      if (!shown30 && late == 30 && c.currentTrain?.key == key) {
        shown30 = true;
        sim.rec('출발 시각 30초 지남(아직 안 넘어감)');
        sim.buf.writeln(
          '      열차 줄: ${sim.texts().where((t) => t.contains('출발') || t.contains('분 후')).join(' ¦ ')}',
        );
        if (shots++ == 0) await sim.shot('1_just_missed');
      }
      if (c.currentTrain?.key != key) {
        sim.log(
          '열차 교체: ${LineTimetable.clock(dep)}발 → ${trainText(c.currentTrain)} '
          '(이전 열차 출발 $late초 뒤) wait=${c.waitingToBoard} el=${c.snapshot.elapsedSec}',
        );
        key = c.currentTrain?.key;
        dep = c.currentTrain?.departMin ?? 0;
        shown30 = false;
      }
    }
    sim.rec('13분 뒤', showTexts: true);
    await sim.tap(boardText);
    sim.rec('탑승 탭');
    await sim.finish();
  });

  testWidgets('S04 시간표 없는 노선(야마노테)', (tester) async {
    final sim = Sim(tester, 'S04', 12, 10);
    await sim.init();
    await sim.mount(sim.make(yamanote));
    final c = sim.c;
    sim.rec('시작', showTexts: true);
    await sim.shot('1_waiting_estimate');
    await sim.advance(const Duration(minutes: 5));
    sim.rec('5분 대기');
    await sim.tap(boardText);
    final tapped = sim.phoneNow;
    final rideSec = c.plan.rideSec;
    sim.rec('탑승 탭 직후', showTexts: true);
    await sim.advance(const Duration(seconds: 3), step: const Duration(seconds: 1));
    await sim.shot('2_riding_estimate');
    await sim.ride(recAt: {1, 2});
    sim.log('탭→도착 ${sim.phoneNow.difference(tapped).inSeconds}초 / plan.rideSec $rideSec초');
    await sim.finish();
  });

  testWidgets('S05 「이미 탔어요」로 시작', (tester) async {
    final sim = Sim(tester, 'S05', 12, 10);
    await sim.init();
    await sim.mount(sim.make(ginza(sim.jstNaive), waiting: false));
    final c = sim.c;
    final train = c.currentTrain!;
    final printed = train.arriveMinAt('tokyo.asakusa')! * 60;
    sim.rec('시작', showTexts: true);
    sim.log('ETA−시간표 도착 = ${jstSecOfDay(c.snapshot.eta) - printed}초');
    await sim.shot('1_already_boarded');
    await sim.advance(const Duration(seconds: 30));
    sim.rec('30초 뒤');
    final left = c.departAt.difference(sim.phoneNow).inSeconds;
    if (left > 0) await sim.advance(Duration(seconds: left), step: const Duration(seconds: 1));
    sim.rec('시간표상 출발 순간');
    await sim.advance(const Duration(seconds: 60));
    sim.rec('출발 60초 뒤', showTexts: true);
    await sim.finish();
  });

  testWidgets('S06 지상 GPS 자동 출발 감지(유리카모메)', (tester) async {
    final sim = Sim(tester, 'S06', 12, 0);
    await sim.init();
    final route = yurikamome();
    await sim.mount(sim.make(route));
    final c = sim.c;
    final origin = tokyo.station(route.legs.first.stationIds.first);
    sim.rec('시작', showTexts: true);
    for (var i = 0; i < 18; i++) {
      await sim.advance(const Duration(seconds: 10));
      await sim.fix(origin.lat, origin.lng);
    }
    sim.rec('역에서 3분 (GPS 있음)');
    await sim.shot('1_waiting_gps');
    // The real train: the one shown now, leaving at its timetable time.
    var left = c.departAt.difference(sim.phoneNow).inSeconds;
    while (left > 0) {
      final s = left < 5 ? left : 5;
      await sim.advance(Duration(seconds: s));
      await sim.fix(origin.lat, origin.lng);
      left = c.departAt.difference(sim.phoneNow).inSeconds;
    }
    final truth = c.plan;
    final truthTrain = c.currentTrain;
    final depClock = sim.phoneNow;
    final dep0 = truth.stops.first.departSec;
    int truthEl() => dep0 + sim.phoneNow.difference(depClock).inSeconds;
    final truthArrive = depClock.add(Duration(seconds: truth.totalSec - dep0));
    sim.rec('실제 열차 출발: ${trainText(truthTrain)}');
    var flipped = false;
    var nextTruth = 1;
    await sim.ride(
      each: () async {
        final (lat, lng) = posAt(truth, truthEl());
        await sim.fix(lat, lng);
        if (!flipped && !c.waitingToBoard) {
          flipped = true;
          final o = distanceMeters(lat, lng, origin.lat, origin.lng).round();
          sim.rec('자동 출발 감지 (실제 출발 ${truthEl() - dep0}초 뒤, 역에서 ${o}m)', showTexts: true);
          await sim.shot('2_auto_departed');
        }
        if (nextTruth <= truth.lastIndex && truthEl() >= truth.stops[nextTruth].arriveSec) {
          if (nextTruth <= 5 || nextTruth == truth.lastIndex) {
            sim.rec(
              '실제 #$nextTruth 도착 → 앱 #${c.snapshot.currentIndex}, '
              'ETA 오차 ${c.snapshot.eta.difference(truthArrive).inSeconds}초, '
              '열차 ${c.currentTrain?.key == truthTrain?.key ? '같음' : '다름!'}',
            );
          }
          nextTruth++;
        }
      },
    );
    sim.log(
      '도착 시각 오차 ${sim.phoneNow.difference(truthArrive).inSeconds}초, '
      'rideConfirmed=${c.rideConfirmed}, 대기 풀림=$flipped',
    );
    await sim.finish();
  });

  testWidgets('S07 역에서 1km 떨어져 시작', (tester) async {
    final sim = Sim(tester, 'S07', 12, 0);
    await sim.init();
    final route = yurikamome();
    await sim.mount(sim.make(route));
    final c = sim.c;
    final origin = tokyo.station(route.legs.first.stationIds.first);
    final firstKey = c.currentTrain?.key;
    var off = 0.009; // about 1 km north
    await sim.fix(origin.lat + off, origin.lng);
    sim.rec('1km 밖 첫 위치', showTexts: true);
    await sim.shot('1_walking');
    var flipped = false;
    while (off > 0.0008) {
      await sim.advance(const Duration(seconds: 10));
      off -= 0.00012; // 13 m each 10 s = 80 m a minute
      await sim.fix(origin.lat + off, origin.lng);
      if (!flipped && !c.approaching) {
        flipped = true;
        final d = distanceMeters(origin.lat + off, origin.lng, origin.lat, origin.lng).round();
        sim.rec(
          '도보 끝 (역까지 ${d}m), 열차 ${c.currentTrain?.key == firstKey ? '처음 그대로' : '다음 열차로'}',
          showTexts: true,
        );
        await sim.shot('2_reached');
      }
    }
    for (var i = 0; i < 12; i++) {
      await sim.advance(const Duration(seconds: 10));
      await sim.fix(origin.lat, origin.lng);
    }
    sim.rec('역에서 2분 더');
    await sim.tap(boardText);
    sim.rec('탑승 탭');
    await sim.finish();
  });

  testWidgets('S08 쾌속(통과역) + 골라 둔 열차를 안 탔을 때', (tester) async {
    final line = tokyo.line('tokyo.tozai');
    final rapid = tokyo.trains['tokyo.tozai']!.weekday.firstWhere(
      (r) =>
          r.kind == '快速' &&
          r.indexFrom('tokyo.nakano') != null &&
          r.indexFrom('tokyo.nishi_funabashi', r.indexFrom('tokyo.nakano')! + 1) != null &&
          r.stops[r.indexFrom('tokyo.nakano')!].departMin > 10 * 60,
    );
    final dep = TrainDeparture(rapid, rapid.indexFrom('tokyo.nakano')!, 0);
    final all = line.stations.sublist(
      line.stations.indexOf('tokyo.nakano'),
      line.stations.indexOf('tokyo.nishi_funabashi') + 1,
    );
    final route = RouteResult([RouteLeg(lineId: line.id, forward: true, stationIds: all)]);
    final startMin = dep.departMin - 3;
    final printed = dep.arriveMinAt('tokyo.nishi_funabashi')! * 60;

    final sim = Sim(tester, 'S08', startMin ~/ 60, startMin % 60);
    await sim.init();
    await sim.mount(sim.make(route, first: dep, locked: true));
    final c = sim.c;
    sim.rec('시작 (쾌속 골라 둠, 노선 역 ${all.length}개)', showTexts: true);
    await sim.shot('1_waiting_rapid');
    await sim.advance(const Duration(seconds: 165));
    await sim.tap(boardText);
    sim.rec('출발 15초 전 탑승 탭', showTexts: true);
    sim.log(
      '정차역 ${c.plan.stops.length}개, 통과 ${c.plan.skippedStopCount}개, '
      'ETA−시간표 = ${jstSecOfDay(c.snapshot.eta) - printed}초',
    );
    await sim.advance(const Duration(seconds: 4), step: const Duration(seconds: 1));
    await sim.shot('2_riding_rapid');
    var shotDone = false;
    var last = 0;
    await sim.ride(
      each: () async {
        final i = c.snapshot.currentIndex;
        if (i != last) {
          last = i;
          if (i <= 6) {
            final st = c.plan.stops[i];
            sim.rec('역 #$i (직전 통과 ${st.skippedBefore})');
          }
          if (!shotDone && i + 1 <= c.plan.lastIndex && c.plan.stops[i + 1].skippedBefore > 0) {
            shotDone = true;
            await sim.advance(const Duration(seconds: 40));
            sim.rec('통과 구간 주행 중', showTexts: true);
            await sim.shot('3_passing');
          }
        }
      },
    );
    sim.log('실제 도착 − 시간표 도착 = ${jstSecOfDay(sim.phoneNow) - printed}초');
    await sim.finish();

    final sim2 = Sim(tester, 'S08b', startMin ~/ 60, startMin % 60);
    await sim2.init();
    await sim2.mount(sim2.make(route, first: dep, locked: true));
    await sim2.advance(const Duration(minutes: 6));
    sim2.rec('골라 둔 쾌속 출발 3분 지남, 안 탐', showTexts: true);
    await sim2.shot('1_locked_missed');
    // Without a station fix, a locked train starts on its own timetable.
    expect(sim2.c.waitingToBoard, isFalse);
    expect(sim2.c.currentTrain?.key, dep.key);
    expect(find.text(boardText), findsNothing);
    await sim2.finish();
  });

  testWidgets('S09 환승 경로', (tester) async {
    final sim = Sim(tester, 'S09', 12, 10);
    await sim.init();
    // The first destination that needs a real change between two timetabled lines.
    late RouteResult route;
    search:
    for (final line in tokyo.lines) {
      if (tokyo.trains[line.id] == null) continue;
      for (final to in line.stations) {
        final r = RouteFinder(tokyo).find('tokyo.shibuya', to, at: sim.jstNaive);
        if (r != null &&
            r.legs.length == 2 &&
            r.legs.every((l) => !l.through && tokyo.trains[l.lineId] != null && l.stationIds.length >= 4)) {
          route = r;
          break search;
        }
      }
    }
    for (final l in route.legs) {
      sim.log(
        '구간: ${l.lineId} ${l.stationIds.first} → ${l.stationIds.last} '
        '(${l.stationIds.length}역, through=${l.through})',
      );
    }
    await sim.mount(sim.make(route));
    final c = sim.c;
    sim.rec('시작', showTexts: true);
    final left = c.departAt.difference(sim.phoneNow).inSeconds;
    if (left > 0) await sim.advance(Duration(seconds: left));
    await sim.tap(boardText);
    sim.rec('출발 시각에 탑승 탭');
    final change = [
      for (var i = 1; i < c.plan.lastIndex; i++)
        if (c.plan.stops[i].transferToLineId != null && !c.plan.stops[i].through) i,
    ];
    sim.log('환승 정차 인덱스 $change, 전체 ${c.plan.stops.length}정차');
    var last = 0;
    var atChange = false, afterChange = false;
    await sim.ride(
      each: () async {
        final i = c.snapshot.currentIndex;
        if (i != last) {
          last = i;
          if (change.contains(i + 1)) {
            await sim.advance(const Duration(seconds: 10));
            sim.rec('환승 한 정거장 전', showTexts: true, maxTexts: 14);
            await sim.shot('1_before_change');
          }
          if (change.contains(i) && !atChange) {
            atChange = true;
            await sim.advance(const Duration(seconds: 15));
            final stop = c.plan.stops[i];
            sim.rec(
              '환승역 대기 (연결 열차까지 ${stop.departSec - c.snapshot.elapsedSec}초, '
              '환승 계획 ${stop.departSec - stop.arriveSec}초)',
              showTexts: true,
            );
            await sim.shot('2_at_change');
          }
        }
        if (atChange && !afterChange && change.contains(i) && !c.snapshot.atStation) {
          afterChange = true;
          sim.rec('연결 열차 출발', showTexts: true, maxTexts: 14);
        }
      },
    );
    await sim.finish();
  });

  testWidgets('S10 중간 탑승·수동 맞추기·되돌리기', (tester) async {
    final sim = Sim(tester, 'S10a', 12, 10);
    await sim.init();
    await sim.mount(sim.make(ginza(sim.jstNaive)));
    var c = sim.c;
    final departed = c.candidateTrains().where((d) => d.departMin < 12 * 60 + 10).toList();
    sim.log('이미 출발한 후보: ${departed.map(trainText).join(', ')}');
    c.selectTrain(departed.first);
    await tester.pump(const Duration(milliseconds: 60));
    sim.rec('이미 출발한 열차 선택', showTexts: true);
    sim.log(
      'ETA−시간표 도착 = '
      '${jstSecOfDay(c.snapshot.eta) - departed.first.arriveMinAt('tokyo.asakusa')! * 60}초',
    );
    await sim.shot('1_picked_departed');
    await sim.finish();

    final simB = Sim(tester, 'S10b', 12, 10);
    await simB.init();
    await simB.mount(simB.make(ginza(simB.jstNaive)));
    c = simB.c;
    c.syncToStation(4, atStation: false);
    await tester.pump(const Duration(milliseconds: 60));
    simB.rec('대기 중 → 4번 역 「방금 출발」로 맞춤');
    await simB.advance(const Duration(seconds: 30));
    simB.rec('30초 뒤');
    c.syncToStation(0, atStation: true);
    await tester.pump(const Duration(milliseconds: 60));
    simB.rec('다시 0번 역 「정차 중」으로 맞춤', showTexts: true);
    await simB.advance(const Duration(minutes: 2));
    simB.rec('2분 뒤 (다시 대기로 돌아왔는지)');
    await simB.finish();

    final simC = Sim(tester, 'S10c', 12, 10);
    await simC.init();
    await simC.mount(simC.make(ginza(simC.jstNaive)));
    c = simC.c;
    await simC.tap(boardText);
    await simC.advance(const Duration(seconds: 90));
    simC.rec('잘못 탑승 탭 후 90초', showTexts: true);
    if (await simC.tap('변경')) {
      await tester.pump(const Duration(milliseconds: 400));
      simC.buf.writeln('      열차 고르기: ${simC.texts().join(' ¦ ')}');
      await simC.shot('1_train_picker');
      await tester.tapAt(const Offset(20, 20));
      await tester.pump(const Duration(milliseconds: 400));
    }
    if (await simC.tap('현재 역 맞추기')) {
      await tester.pump(const Duration(milliseconds: 400));
      simC.buf.writeln('      현재 역 맞추기: ${simC.texts().take(40).join(' ¦ ')}');
      await simC.shot('2_sync_sheet');
      await tester.tapAt(const Offset(20, 20));
      await tester.pump(const Duration(milliseconds: 400));
    }
    await simC.finish();
  });

  testWidgets('X 언어·작은 화면', (tester) async {
    for (final (lang, size) in [
      ('ja', const Size(390, 844)),
      ('en', const Size(390, 844)),
      ('ko', const Size(320, 568)),
      ('en', const Size(320, 568)),
    ]) {
      final tag = '${lang}_${size.width.toInt()}';
      final sim = Sim(tester, 'X_$tag', 12, 10);
      await sim.init();
      await sim.mount(sim.make(ginza(sim.jstNaive)), lang: lang, size: size);
      sim.rec('대기 화면', showTexts: true, maxTexts: 22);
      await sim.shot('1_waiting');
      sim.c.boardNow();
      await sim.advance(const Duration(seconds: 8), step: const Duration(seconds: 1));
      sim.rec('주행 화면', showTexts: true, maxTexts: 22);
      await sim.shot('2_riding');
      await sim.finish();
    }
  });
}
