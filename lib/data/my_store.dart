import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/pixel/pixel_scene.dart';
import 'my_catalog.dart';
import 'stamp_extras.dart';
import 'station_slot.dart';

/// What a finished trip earned.
class TripReward {
  const TripReward({
    required this.trip,
    required this.newStations,
    required this.firstOfDay,
    this.starter = 0,
    this.courseBonus = 0,
    this.stamped = const [],
    this.completedLines = const [],
    this.completedCourses = const [],
    this.unlocked = const [],
    this.limited = false,
    this.confirmed = true,
    this.season,
    this.seasonStamped = const [],
    this.seasonCoins = 0,
    this.regularUps = const [],
  });

  /// The season of this trip's 季節スタンプ.
  final StampSeason? season;

  /// Stations (already in the book) that got this season's stamp on this
  /// trip; new stations get it too but are counted in [stamped].
  final List<String> seasonStamped;
  final int seasonCoins;

  /// Stations that reached a new 常連 level.
  final List<RegularUp> regularUps;
  int get regularCoins => regularUps.fold(0, (s, u) => s + u.coins);

  /// Today's coin limit cut this trip's coins (see MyStore.coinTripsPerDay).
  final bool limited;

  /// False when GPS did not confirm a real ride along the route (practice ride:
  /// no stamps, no line/course completion).
  final bool confirmed;
  final int trip;
  final int newStations;
  final int firstOfDay;

  /// The newcomer's bonus (CoinRules.starterBonus), on the first few trips.
  final int starter;

  /// Bonus coins earned from completing mini stamp rally courses on this trip.
  final int courseBonus;

  /// Stations stamped for the first time on this trip.
  final List<String> stamped;

  /// Lines whose every station is now stamped.
  final List<String> completedLines;

  /// Mini stamp rally course keys (e.g. 'tokyo.asakusa') newly completed.
  final List<String> completedCourses;

  /// Reward items given for those lines.
  final List<String> unlocked;

  int get total => trip + newStations + firstOfDay + starter + courseBonus + seasonCoins + regularCoins;
}

enum BuyResult { ok, notEnoughCoins, alreadyOwned }

/// One finished trip, for the monthly ride report on the share card.
@immutable
class TripLog {
  const TripLog({required this.day, required this.minute, required this.stations, this.lines = const []});

  factory TripLog.fromJson(Map<String, dynamic> j) => TripLog(
    day: j['d'] as String,
    minute: (j['m'] as num).toInt(),
    stations: List<String>.from(j['s'] as List),
    lines: List<String>.from(j['l'] as List? ?? const []),
  );

  /// yyyy-mm-dd and minutes after midnight, Japan time (when it ended).
  final String day;
  final int minute;

  /// Every station passed, in order, and the lines ridden.
  final List<String> stations;
  final List<String> lines;

  Map<String, dynamic> toJson() => {'d': day, 'm': minute, 's': stations, 'l': lines};
}

/// What a friend's invite code did.
enum InviteResult { ok, own, used, invalid }

/// The user's own station sign: name, reading, the stations either side
/// and the colour of the band. An empty name shows the scene's name.
@immutable
class PlateText {
  const PlateText({this.name = '', this.kana = '', this.prev = '', this.next = '', this.band});

  static const maxName = 6;
  static const maxKana = 8;
  static const maxSide = 6;

  final String name;
  final String kana;
  final String prev;
  final String next;

  /// ARGB band colour; null = the colour of the equipped train.
  final int? band;

  Map<String, dynamic> toJson() => {'name': name, 'kana': kana, 'prev': prev, 'next': next, 'band': band};

  factory PlateText.fromJson(Map<String, dynamic> j) => PlateText(
    name: cut(j['name'], maxName),
    kana: cut(j['kana'], maxKana),
    prev: cut(j['prev'], maxSide),
    next: cut(j['next'], maxSide),
    band: j['band'] as int?,
  );

  /// Trims [v] and keeps at most [max] characters (emoji count as one).
  static String cut(Object? v, int max) {
    final s = (v is String ? v : '').trim();
    final chars = s.characters;
    return chars.length > max ? chars.take(max).toString() : s;
  }

  @override
  bool operator ==(Object other) =>
      other is PlateText &&
      other.name == name &&
      other.kana == kana &&
      other.prev == prev &&
      other.next == next &&
      other.band == band;

  @override
  int get hashCode => Object.hash(name, kana, prev, next, band);
}

/// Test builds only (`--dart-define=TSUGIWA_UNLIMITED_COINS=true`, see
/// codemagic.yaml): coins never run out. Off in normal builds: it can only
/// be set when the app is built, never in an installed app, and a build
/// that has it says so on the MY screen (a red TEST mark by the coins) so
/// it cannot be shipped unnoticed. A store build must not pass it.
const unlimitedCoins = bool.fromEnvironment('TSUGIWA_UNLIMITED_COINS');
const unlimitedCoinsShown = 999999;

/// MY駅 state kept on the phone: coins, owned items, what is equipped in
/// each slot, the station sign, and the stamp book (stations visited, with
/// the day of the first visit).
class MyStore extends ChangeNotifier {
  MyStore({this.prefix = 'my', this.unlimited = unlimitedCoins});

  final String prefix;

  /// Test builds: coins never run out (buying costs nothing).
  final bool unlimited;
  MyCatalog? _catalog;
  int _coins = 0;
  final Set<String> _owned = {};
  final Map<MySlot, String> _equipped = {};
  final Map<String, String> _visited = {};

  /// Stations where the user really stayed 5 minutes (gold stamps).
  final Set<String> _stayed = {};

  /// Mini stamp rally course keys (e.g. 'tokyo.asakusa') already rewarded.
  final Set<String> _claimedCourses = {};

  /// 季節スタンプ: station id → the seasons it has been stamped in.
  final Map<String, Set<StampSeason>> _seasons = {};

  /// 常連: station id → days the user got on or off there, and the last one.
  final Map<String, int> _regular = {};
  final Map<String, String> _regularDay = {};

  /// Coins for each 季節スタンプ on a station already in the book.
  static const seasonCoins = 10;

  /// Course keys completed by the most recent [stampStay] call.
  List<String> lastStayCompletedCourses = const [];
  String? _lastTripDay;
  PlateText _plate = const PlateText();
  final List<TripLog> _trips = [];
  String _invite = '';
  bool _inviteUsed = false;

  /// Coins for entering a friend's invite code (once).
  static const inviteCoins = 100;

  /// Coins from riding have a daily limit, so they cannot be collected
  /// without end: this many trips a day pay coins.
  static const coinTripsPerDay = 10;

  /// A trip the phone's location could not confirm (location off, or trying
  /// the app away from the route) does not stamp stations or complete lines /
  /// courses, and only pays the base ride coin up to this many times a day.
  static const unconfirmedCoinTripsPerDay = 3;
  static const unconfirmedNewStationsPerDay = 0;

  /// Bonus coins awarded once for completing a mini stamp rally course.
  static const courseCoins = 100;

  // Today's count for the limits above (Japan date).
  String? _limitDay;
  int _paidTrips = 0;

  /// The latest Japan date a trip was ever rewarded on. A trip dated before
  /// it means the phone's clock was set back (to get a new day's coins
  /// again): it pays nothing and leaves the day's counts alone.
  String? _seenDay;

  /// Paid trips that have had the newcomer's bonus (never more than CoinRules.starterTrips).
  int _starterUsed = 0;

  /// How many trips still bring the newcomer's bonus.
  int get starterLeft {
    final r = _catalog?.rules ?? const CoinRules();
    return math.max(0, r.starterTrips - _starterUsed);
  }

  int _paidUnconfirmedTrips = 0;
  int _paidUnconfirmedStations = 0;

  /// Trips kept for the ride report.
  static const _keepTrips = 400;

  /// Station ids of each line in the city, for line-complete rewards.
  Map<String, List<String>> lines = const {};

  /// Station ids of each mini stamp rally course in the city (keyed by
  /// '$cityId.$courseId', e.g. 'tokyo.asakusa'), for course-complete rewards.
  Map<String, List<String>> courses = const {};

  /// The city's own station picture per time of day (Tottori: the country
  /// station). The station scenes in the shop are Tokyo's, so outside Tokyo
  /// this picture is shown whatever scene is equipped. Empty = Tokyo.
  Map<DayPart, String> cityScene = const {};

  /// The city shown ('tokyo', 'tottori'): a station scene bought for one of
  /// its stations is shown there instead of [cityScene].
  String cityId = 'tokyo';

  /// The city's own train pictures (Tottori: the diesel railcar), used while
  /// the equipped train has none of its own. Null = the standard train.
  String? cityTrainArt;

  MyCatalog? get catalog => _catalog;
  bool get loaded => _catalog != null;
  int get coins => unlimited ? unlimitedCoinsShown : _coins;
  PlateText get plate => _plate;
  bool owns(String id) => _owned.contains(id) || (_catalog?.item(id).free ?? false);
  String equipped(MySlot slot) => _equipped[slot] ?? _catalog!.defaultFor(slot);
  bool isEquipped(String id) => _catalog != null && equipped(_catalog!.item(id).slot) == id;

  /// Stamp book: station id → first visit day (yyyy-mm-dd, Japan time).
  Map<String, String> get stamps => Map.unmodifiable(_visited);

  /// Finished trips, oldest first (the latest [_keepTrips]).
  List<TripLog> get trips => List.unmodifiable(_trips);

  /// This phone's invite code for friends (6 letters and digits that cannot
  /// be mistaken for each other).
  String get inviteCode => _invite;
  bool get inviteUsed => _inviteUsed;

  static const _inviteLetters = 'ACDEFGHJKLMNPQRTUVWXY3479';

  /// The two check letters of an invite code's first four: a code typed at
  /// random is almost never a real one (1 in 625).
  static String _inviteCheck(String four) {
    var h = 7;
    for (final c in four.codeUnits) {
      h = (h * 31 + c) % 625;
    }
    return _inviteLetters[h ~/ 25] + _inviteLetters[h % 25];
  }

  static bool validInvite(String code) =>
      RegExp(r'^[ACDEFGHJKLMNPQRTUVWXY3479]{6}$').hasMatch(code) &&
      _inviteCheck(code.substring(0, 4)) == code.substring(4);

  /// A new invite code: four letters and their two check letters.
  static String newInvite([math.Random? random]) {
    final r = random ?? math.Random.secure();
    final four = String.fromCharCodes([
      for (var i = 0; i < 4; i++) _inviteLetters.codeUnitAt(r.nextInt(_inviteLetters.length)),
    ]);
    return four + _inviteCheck(four);
  }

  /// A friend's code: [inviteCoins] coins, once, and not your own.
  Future<InviteResult> useInvite(String code) async {
    final c = code.trim().toUpperCase();
    if (!validInvite(c)) return InviteResult.invalid;
    if (c == _invite) return InviteResult.own;
    if (_inviteUsed) return InviteResult.used;
    _inviteUsed = true;
    _coins += inviteCoins;
    await _save();
    return InviteResult.ok;
  }

  bool stamped(String stationId) => _visited.containsKey(stationId);

  /// The seasons [stationId] has been stamped in.
  Set<StampSeason> seasonsAt(String stationId) => Set.unmodifiable(_seasons[stationId] ?? const {});

  /// Days the user got on or off at [stationId], and its 常連 level (0–4).
  int regularDays(String stationId) => _regular[stationId] ?? 0;
  int regularLevel(String stationId) => Regulars.level(regularDays(stationId));

  void _addSeason(String id, StampSeason s) => (_seasons[id] ??= {}).add(s);

  /// Counts [id] as a day got on / off at, once per [day]. Returns the new
  /// level when it went up.
  int? _countRegular(String id, String day) {
    if (_regularDay[id] == day) return null;
    final before = Regulars.level(_regular[id] ?? 0);
    _regular[id] = (_regular[id] ?? 0) + 1;
    _regularDay[id] = day;
    final after = Regulars.level(_regular[id]!);
    return after > before ? after : null;
  }

  /// Older saves have neither: give each stamp its first visit's season,
  /// each ridden station the seasons of its trips, and count 常連 days from
  /// the kept trips (no coins for levels reached that way).
  void _migrateExtras() {
    for (final e in _visited.entries) {
      final s = StampSeason.ofDay(e.value);
      if (s != null) _addSeason(e.key, s);
    }
    for (final t in _trips) {
      final s = StampSeason.ofDay(t.day);
      if (s != null) {
        for (final id in t.stations) {
          if (_visited.containsKey(id)) _addSeason(id, s);
        }
      }
      if (t.stations.isNotEmpty) {
        for (final id in {t.stations.first, t.stations.last}) {
          _countRegular(id, t.day);
        }
      }
    }
  }

  /// Gold stamp: the user stayed at this station (StayWatcher).
  bool stayed(String stationId) => _stayed.contains(stationId);

  /// Coins for a gold stamp.
  static const stayCoins = 30;

  /// Stayed 5 minutes at [stationId]: a gold stamp the first time (and the
  /// usual stamp too if it is new, plus any line or mini-course completion
  /// triggered by it). Returns total coins earned, 0 if it already had its
  /// gold stamp.
  Future<int> stampStay(String stationId, {DateTime? now}) async {
    lastStayCompletedCourses = const [];
    if (_stayed.contains(stationId)) return 0;
    final rules = _catalog?.rules ?? const CoinRules();
    final jst = now ?? DateTime.now().toUtc().add(const Duration(hours: 9));
    var coins = stayCoins;
    final doneLinesBefore = {for (final l in lines.keys) l: lineComplete(l)};
    if (!_visited.containsKey(stationId)) {
      _visited[stationId] = jst.toIso8601String().substring(0, 10);
      coins += rules.firstVisit;
    }
    _addSeason(stationId, StampSeason.of(jst));
    _stayed.add(stationId);
    for (final l in lines.keys) {
      if (!doneLinesBefore[l]! && lineComplete(l)) {
        final item = rewardFor(l);
        if (item != null) _owned.add(item.id);
      }
    }
    final completedCourses = _claimCompletedCourses();
    lastStayCompletedCourses = completedCourses;
    coins += completedCourses.length * courseCoins;
    _coins += coins;
    await _save();
    return coins;
  }

  Future<void> load({MyCatalog? catalog}) async {
    _catalog = catalog ?? await MyCatalog.load();
    final prefs = await SharedPreferences.getInstance();
    _coins = prefs.getInt('$prefix.coins') ?? 0;
    _owned
      ..clear()
      ..addAll(prefs.getStringList('$prefix.owned') ?? const []);
    _stayed
      ..clear()
      ..addAll(prefs.getStringList('$prefix.stayed') ?? const []);
    _claimedCourses
      ..clear()
      ..addAll(prefs.getStringList('$prefix.claimedCourses') ?? const []);
    _visited.clear();
    for (final id in prefs.getStringList('$prefix.visited') ?? const <String>[]) {
      _visited[id] = '';
    }
    try {
      final days = jsonDecode(prefs.getString('$prefix.visitedAt') ?? '{}') as Map<String, dynamic>;
      for (final e in days.entries) {
        if (e.value is String) _visited[e.key] = e.value as String;
      }
    } catch (_) {
      // Dates are a nicety; the stamps themselves are kept above.
    }
    _lastTripDay = prefs.getString('$prefix.lastTripDay');
    _trips.clear();
    try {
      for (final t in jsonDecode(prefs.getString('$prefix.trips') ?? '[]') as List) {
        _trips.add(TripLog.fromJson(t as Map<String, dynamic>));
      }
    } catch (_) {
      // The ride report is a nicety; start it again.
    }
    _seasons.clear();
    _regular.clear();
    _regularDay.clear();
    final seasonsRaw = prefs.getString('$prefix.seasons');
    if (seasonsRaw == null) {
      _migrateExtras();
    } else {
      try {
        for (final e in (jsonDecode(seasonsRaw) as Map<String, dynamic>).entries) {
          _seasons[e.key] = StampSeason.decode(e.value as String?);
        }
        for (final e in (jsonDecode(prefs.getString('$prefix.regular') ?? '{}') as Map<String, dynamic>).entries) {
          final v = e.value as List;
          _regular[e.key] = (v[0] as num).toInt();
          _regularDay[e.key] = v[1] as String;
        }
      } catch (_) {
        _seasons.clear();
        _regular.clear();
        _regularDay.clear();
        _migrateExtras();
      }
    }
    _slotSince = prefs.getInt('$prefix.slotSince') ?? 0;
    _inviteUsed = prefs.getBool('$prefix.inviteUsed') ?? false;
    _limitDay = prefs.getString('$prefix.limitDay');
    _seenDay = prefs.getString('$prefix.seenDay');
    _paidTrips = prefs.getInt('$prefix.paidTrips') ?? 0;
    _starterUsed = prefs.getInt('$prefix.starterUsed') ?? 0;
    _paidUnconfirmedTrips = prefs.getInt('$prefix.paidUnconfirmedTrips') ?? 0;
    _paidUnconfirmedStations = prefs.getInt('$prefix.paidUnconfirmedStations') ?? 0;
    _invite = prefs.getString('$prefix.invite') ?? '';
    if (!validInvite(_invite)) {
      _invite = newInvite();
      await prefs.setString('$prefix.invite', _invite);
    }
    _equipped.clear();
    try {
      final raw = jsonDecode(prefs.getString('$prefix.equipped') ?? '{}') as Map<String, dynamic>;
      for (final e in raw.entries) {
        final slot = MySlot.values.where((s) => s.name == e.key).firstOrNull;
        final id = e.value;
        if (slot != null && id is String && _catalog!.items.any((i) => i.id == id)) {
          _equipped[slot] = id;
        }
      }
    } catch (_) {
      // Broken saved data: start from the defaults.
    }
    try {
      _plate = PlateText.fromJson(jsonDecode(prefs.getString('$prefix.plate') ?? '{}') as Map<String, dynamic>);
    } catch (_) {
      _plate = const PlateText();
    }
    notifyListeners();
  }

  /// Spend coins on [id]. Free and owned items need no purchase; reward
  /// items cannot be bought.
  Future<BuyResult> buyWithCoins(String id) async {
    final item = _catalog!.item(id);
    if (owns(id)) return BuyResult.alreadyOwned;
    if (item.unlock != null || coins < item.price) return BuyResult.notEnoughCoins;
    if (!unlimited) _coins -= item.price;
    _owned.add(id);
    await _save();
    return BuyResult.ok;
  }

  /// Spins since the last graded item from the 駅スロット (for its pity).
  int _slotSince = 0;
  int get slotSinceGraded => _slotSince;

  /// Spins left until a graded item is certain.
  int get slotToPity => math.max(1, StationSlot.pity - _slotSince);

  /// One 駅スロット spin: [StationSlot.cost] coins; the item won is owned at
  /// once, points are added. Null when there are not enough coins.
  Future<SlotResult?> spinSlot({math.Random? random, DateTime? now}) async {
    if (_catalog == null || coins < StationSlot.cost) return null;
    final jst = now ?? DateTime.now().toUtc().add(const Duration(hours: 9));
    final result = StationSlot.draw(catalog: _catalog!, owns: owns, jst: jst, sinceGraded: _slotSince, random: random);
    if (!unlimited) _coins -= StationSlot.cost;
    _coins += result.points;
    if (result.item != null) _owned.add(result.item!.id);
    _slotSince = result.prize.graded ? 0 : _slotSince + 1;
    await _save();
    return result;
  }

  /// After a successful in-app purchase of [id] (money, not coins).
  Future<void> grant(String id) async {
    _owned.add(id);
    await _save();
  }

  /// The store took a money purchase of [id] back (refund): the item leaves
  /// the room, and whatever it was set on goes back to the default.
  Future<void> revoke(String id) async {
    if (!_owned.remove(id)) return;
    _equipped.removeWhere((_, v) => v == id);
    await _save();
  }

  Future<void> addCoins(int amount) async {
    _coins += amount;
    await _save();
  }

  Future<void> equip(String id) async {
    if (!owns(id)) return;
    _equipped[_catalog!.item(id).slot] = id;
    await _save();
  }

  Future<void> setPlate(PlateText plate) async {
    _plate = PlateText.fromJson(plate.toJson());
    await _save();
  }

  /// How many stations of [lineId] are stamped.
  ({int done, int total}) lineProgress(String lineId) {
    final ids = (lines[lineId] ?? const []).toSet();
    return (done: ids.where(_visited.containsKey).length, total: ids.length);
  }

  bool lineComplete(String lineId) {
    final p = lineProgress(lineId);
    return p.total > 0 && p.done == p.total;
  }

  /// The item given for completing [lineId], if any.
  MyItem? rewardFor(String lineId) => _catalog?.items.where((i) => i.unlock == 'line:$lineId').firstOrNull;

  /// How many unique stations of mini rally [courseKey] are stamped.
  ({int done, int total}) courseProgress(String courseKey) {
    final ids = (courses[courseKey] ?? const []).toSet();
    return (done: ids.where(_visited.containsKey).length, total: ids.length);
  }

  bool courseComplete(String courseKey) {
    final p = courseProgress(courseKey);
    return p.total > 0 && p.done == p.total;
  }

  bool courseClaimed(String courseKey) => _claimedCourses.contains(courseKey);

  /// Total number of mini stamp rally courses completed across all cities.
  int get completedCourseCount => _claimedCourses.length;

  /// Marks any newly finished courses in [courses] as claimed and returns them.
  List<String> _claimCompletedCourses() {
    final newly = <String>[];
    for (final key in courses.keys) {
      if (!_claimedCourses.contains(key) && courseComplete(key)) {
        _claimedCourses.add(key);
        newly.add(key);
      }
    }
    return newly;
  }

  /// Retroactively awards coins for any mini courses whose stations were
  /// already stamped (e.g. after updating or loading a city's courses).
  Future<List<String>> claimPendingCourses() async {
    final newly = _claimCompletedCourses();
    if (newly.isEmpty) return const [];
    _coins += newly.length * courseCoins;
    await _save();
    return newly;
  }

  /// Coins for a finished trip: per trip, first visit to each station, and
  /// a small bonus for the first trip of the day (Japan time). New stations
  /// are stamped and line / mini-course rewards are granted ONLY when
  /// [confirmed] is true (GPS confirmed a real ride along the route).
  /// Unconfirmed practice rides award no stamps and at most
  /// [unconfirmedCoinTripsPerDay] small ride bonuses a day.
  Future<TripReward> rewardTrip(
    List<String> stationIds, {
    DateTime? now,
    List<String> ridden = const [],
    required bool confirmed,
  }) async {
    final rules = _catalog?.rules ?? const CoinRules();
    final jst = now ?? DateTime.now().toUtc().add(const Duration(hours: 9));
    final day = jst.toIso8601String().substring(0, 10);
    final clockBack = _seenDay != null && day.compareTo(_seenDay!) < 0;
    if (!clockBack) {
      _seenDay = day;
      if (_limitDay != day) {
        _limitDay = day;
        _paidTrips = _paidUnconfirmedTrips = _paidUnconfirmedStations = 0;
      }
    }
    if (!confirmed) {
      final pays = !clockBack && _paidTrips < coinTripsPerDay && _paidUnconfirmedTrips < unconfirmedCoinTripsPerDay;
      if (pays) {
        _paidTrips++;
        _paidUnconfirmedTrips++;
      }
      final starter = pays && _starterUsed < rules.starterTrips ? rules.starterBonus : 0;
      if (starter > 0) _starterUsed++;
      final reward = TripReward(
        starter: starter,
        trip: pays ? rules.perTrip : 0,
        newStations: 0,
        firstOfDay: _lastTripDay == day || !pays ? 0 : rules.firstTripOfDay,
        limited: !pays,
        confirmed: false,
      );
      if (pays) _lastTripDay = day;
      _coins += reward.total;
      await _save();
      return reward;
    }
    _trips.add(TripLog(day: day, minute: jst.hour * 60 + jst.minute, stations: stationIds, lines: ridden));
    if (_trips.length > _keepTrips) _trips.removeRange(0, _trips.length - _keepTrips);
    final fresh = [
      for (final id in stationIds.toSet())
        if (!_visited.containsKey(id)) id,
    ];
    final doneBefore = {for (final l in lines.keys) l: lineComplete(l)};
    for (final id in fresh) {
      _visited[id] = day;
    }
    // 季節スタンプ: every station passed gets this season's stamp once.
    final season = StampSeason.of(jst);
    final seasonStamped = [
      for (final id in stationIds.toSet())
        if (!fresh.contains(id) && !(_seasons[id]?.contains(season) ?? false)) id,
    ];
    for (final id in stationIds.toSet()) {
      _addSeason(id, season);
    }
    // 常連: where the user got on and off, once a day each.
    final regularUps = <RegularUp>[];
    if (!clockBack && stationIds.isNotEmpty) {
      for (final id in {stationIds.first, stationIds.last}) {
        final up = _countRegular(id, day);
        if (up != null) regularUps.add((station: id, level: up, coins: Regulars.coins[up - 1]));
      }
    }
    final completed = [
      for (final l in lines.keys)
        if (!doneBefore[l]! && lineComplete(l)) l,
    ];
    final unlocked = [for (final l in completed) ?rewardFor(l)?.id];
    _owned.addAll(unlocked);
    final completedCourses = _claimCompletedCourses();
    final courseBonus = completedCourses.length * courseCoins;
    final pays = !clockBack && _paidTrips < coinTripsPerDay;
    final alight = stationIds.isEmpty ? null : stationIds.last;
    final newCoins = !pays ? 0 : fresh.fold(0, (sum, id) => sum + (id == alight ? rules.firstVisit : rules.passVisit));
    if (pays) _paidTrips++;
    final starter = pays && _starterUsed < rules.starterTrips ? rules.starterBonus : 0;
    if (starter > 0) _starterUsed++;
    final reward = TripReward(
      starter: starter,
      trip: pays ? rules.perTrip : 0,
      newStations: newCoins,
      firstOfDay: _lastTripDay == day || !pays ? 0 : rules.firstTripOfDay,
      courseBonus: courseBonus,
      limited: !pays,
      confirmed: true,
      stamped: fresh,
      completedLines: completed,
      completedCourses: completedCourses,
      unlocked: unlocked,
      season: season,
      seasonStamped: seasonStamped,
      // Only the station the user got off at pays (passing stations still get the stamp).
      seasonCoins: pays && seasonStamped.contains(alight) ? seasonCoins : 0,
      regularUps: regularUps,
    );
    if (!clockBack) _lastTripDay = day;
    _coins += reward.total;
    await _save();
    return reward;
  }

  /// The equipped departure melody (asset), or null when it is off.
  String? get melody => _catalog?.item(equipped(MySlot.melody)).sound;

  /// Whether [scene] applies in the current city: seasonal scenes (Christmas,
  /// Sakura, Fireworks…) apply everywhere; station scenes apply in their own
  /// city (or in Tokyo, where [cityScene] is empty).
  bool _sceneAppliesHere(MyItem scene) {
    if (scene.images.isEmpty) return false;
    if (scene.season != null) return true;
    if (cityScene.isEmpty) return true;
    return scene.station?.startsWith('$cityId.') ?? false;
  }

  /// True when the user explicitly equipped a custom scene that applies in the
  /// current city (as opposed to the default `scene.standard` / `cityScene`).
  bool get hasActiveEquippedScene {
    final s = sceneItem;
    return s != null && _sceneAppliesHere(s);
  }

  /// The picture settings for the platform header and the MY preview.
  SceneLook get look {
    final cat = _catalog;
    if (cat == null) return const SceneLook();
    final scene = cat.item(equipped(MySlot.scene));
    final deco = [
      cat.item(equipped(MySlot.roof)),
      cat.item(equipped(MySlot.platform)),
      cat.item(equipped(MySlot.effect)),
    ];
    return SceneLook(
      images: _sceneAppliesHere(scene) ? scene.images : (cityScene.isNotEmpty ? cityScene : scene.images),
      overlays: [for (final d in deco) ?d.overlay],
      effects: {for (final d in deco) ?d.effect},
      trainColor: cat.item(equipped(MySlot.train)).color,
      trainArt: cat.item(equipped(MySlot.train)).art ?? cityTrainArt,
      headMark: cat.item(equipped(MySlot.mark)).sprite,
      skyArt: cat.item(equipped(MySlot.sky)).sprite,
    );
  }

  /// Look of the equipped station sign.
  PlateStyle get plateStyle {
    final cat = _catalog;
    if (cat == null) return PlateStyle.basic;
    return cat.item(equipped(MySlot.plate)).plate ?? PlateStyle.basic;
  }

  /// The scene of [stationId] in the shop, if there is one.
  MyItem? sceneForStation(String? stationId) {
    if (stationId == null || _catalog == null) return null;
    return _catalog!.items.where((i) => i.slot == MySlot.scene && i.station == stationId).firstOrNull;
  }

  /// Look for のりば when leaving from [stationId]: an explicitly equipped
  /// scene (e.g. Christmas or a chosen station scene) always wins; otherwise
  /// [stationId]'s own scene is shown when owned, falling back to [look].
  SceneLook lookFor(String? stationId) {
    final base = look;
    if (hasActiveEquippedScene) return base;
    final scene = sceneForStation(stationId);
    if (scene == null || !owns(scene.id)) return base;
    return SceneLook(
      images: scene.images,
      overlays: base.overlays,
      effects: base.effects,
      trainColor: base.trainColor,
      trainArt: base.trainArt,
      headMark: base.headMark,
      skyArt: base.skyArt,
      led: base.led,
      ledColors: base.ledColors,
    );
  }

  /// The equipped station scene; its name is shown when the sign has none.
  MyItem? get sceneItem => _catalog?.item(equipped(MySlot.scene));

  Future<void> _save() async {
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('$prefix.coins', _coins);
    await prefs.setStringList('$prefix.owned', _owned.toList());
    await prefs.setStringList('$prefix.visited', _visited.keys.toList());
    await prefs.setStringList('$prefix.stayed', _stayed.toList());
    await prefs.setStringList('$prefix.claimedCourses', _claimedCourses.toList());
    await prefs.setString('$prefix.visitedAt', jsonEncode(_visited));
    await prefs.setString(
      '$prefix.seasons',
      jsonEncode({for (final e in _seasons.entries) e.key: StampSeason.encode(e.value)}),
    );
    await prefs.setString(
      '$prefix.regular',
      jsonEncode({
        for (final e in _regular.entries) e.key: [e.value, _regularDay[e.key] ?? ''],
      }),
    );
    if (_lastTripDay != null) await prefs.setString('$prefix.lastTripDay', _lastTripDay!);
    await prefs.setString('$prefix.equipped', jsonEncode({for (final e in _equipped.entries) e.key.name: e.value}));
    await prefs.setString('$prefix.plate', jsonEncode(_plate.toJson()));
    await prefs.setString('$prefix.trips', jsonEncode([for (final t in _trips) t.toJson()]));
    await prefs.setBool('$prefix.inviteUsed', _inviteUsed);
    await prefs.setInt('$prefix.slotSince', _slotSince);
    if (_limitDay != null) await prefs.setString('$prefix.limitDay', _limitDay!);
    if (_seenDay != null) await prefs.setString('$prefix.seenDay', _seenDay!);
    await prefs.setInt('$prefix.paidTrips', _paidTrips);
    await prefs.setInt('$prefix.starterUsed', _starterUsed);
    await prefs.setInt('$prefix.paidUnconfirmedTrips', _paidUnconfirmedTrips);
    await prefs.setInt('$prefix.paidUnconfirmedStations', _paidUnconfirmedStations);
  }
}
