import 'dart:convert';

import 'package:flutter/services.dart';

import '../features/trip/route_finder.dart';

/// What a route costs, as far as the city's fare tables know
/// (`assets/cities/<city>/fares.json`, see tools/tottori/build_fares.py).
class FareEstimate {
  const FareEstimate({required this.yen, this.expressYen = 0, required this.ic});

  /// Adult fare (all operators added up; a through ticket can be a little cheaper).
  final int yen;

  /// The limited express's unreserved-seat fee on top, when an express is on the route.
  final int expressYen;

  /// IC cards (ICOCA …): 'yes' all the way, 'no' somewhere (buy a ticket), 'partly' (not sure everywhere).
  final String ic;

  int get total => yen + expressYen;
}

/// A city's fare tables.
class FareData {
  FareData._(this._j);

  final Map<String, dynamic> _j;

  static final _cache = <String, Future<FareData?>>{};

  /// Null when the city has no fare tables.
  static Future<FareData?> load(String cityId) => _cache[cityId] ??= () async {
    try {
      final s = await rootBundle.loadString('assets/cities/$cityId/fares.json');
      return FareData._(jsonDecode(s) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }();

  /// Tests: from the file's JSON.
  factory FareData.fromJson(Map<String, dynamic> j) => FareData._(j);

  Map<String, dynamic> get _lines => _j['lines'] as Map<String, dynamic>;
  List<String> get _junctions => (_j['junctions'] as List).cast<String>();
  Map<String, dynamic> get _pairs => _j['pairs'] as Map<String, dynamic>;

  /// Operating km from [a] to [b] on one JR line, with the line's kind.
  (double, String)? _onLine(String a, String b) {
    for (final l in _lines.values) {
      final km = (l as Map<String, dynamic>)['km'] as Map<String, dynamic>;
      final ka = km[a] as num?, kb = km[b] as num?;
      if (ka != null && kb != null) return ((ka - kb).abs().toDouble(), l['kind'] as String);
    }
    return null;
  }

  /// JR km from [a] to [b], split by kind: on one line, or over one junction
  /// (an express skips the stations in between: 米子 → 根雨 is 山陰本線 then 伯備線).
  ({double trunk, double local})? _jrKm(String a, String b) {
    ({double trunk, double local}) add(List<(double, String)> parts) {
      var t = 0.0, l = 0.0;
      for (final (km, kind) in parts) {
        if (kind == 'trunk') {
          t += km;
        } else {
          l += km;
        }
      }
      return (trunk: t, local: l);
    }

    final one = _onLine(a, b);
    if (one != null) return add([one]);
    for (final j in _junctions) {
      final x = _onLine(a, j), y = _onLine(j, b);
      if (x != null && y != null) return add([x, y]);
    }
    return null;
  }

  static int? _band(List<dynamic> table, double km) {
    for (final row in table.cast<List<dynamic>>()) {
      if (km <= (row[0] as num)) return (row[1] as num).toInt();
    }
    return null;
  }

  /// The fare of [route], or null where a stretch has no known fare.
  FareEstimate? estimate(RouteResult route) {
    var trunk = 0.0, local = 0.0, other = 0, expressKm = 0.0;
    final ic = <String>{};
    final expressLines = ((_j['express'] as Map)['lines'] as List).cast<String>();
    for (final leg in route.legs) {
      final ids = leg.stationIds;
      if (ids.length < 2) continue;
      ic.add((_j['ic'] as Map)[leg.lineId] as String? ?? 'no');
      final table = _pairs[leg.lineId] as Map<String, dynamic>?;
      if (table != null) {
        // A private line: its own fare from end to end of the leg.
        final yen = table['${ids.first}|${ids.last}'] as num?;
        if (yen == null) return null;
        other += yen.toInt();
        continue;
      }
      var legKm = 0.0;
      for (var i = 1; i < ids.length; i++) {
        final km = _jrKm(ids[i - 1], ids[i]);
        if (km == null) return null;
        trunk += km.trunk;
        local += km.local;
        legKm += km.trunk + km.local;
      }
      if (expressLines.contains(leg.lineId)) expressKm += legKm;
    }
    final jr = _j['jr'] as Map<String, dynamic>;
    int jrYen = 0;
    if (trunk + local > 0) {
      // Fractions of a km count as a whole one. Trunk and local lines together:
      // the local km grown by 1.1 (換算キロ), then the trunk table.
      final int? yen;
      if (trunk == 0) {
        yen = _band(jr['local'] as List, local.ceilToDouble());
      } else {
        final kanzan = (jr['kanzan'] as num).toDouble();
        yen = _band(jr['trunk'] as List, (trunk + local * kanzan).ceilToDouble());
      }
      if (yen == null) return null;
      jrYen = yen;
    }
    var express = 0;
    if (expressKm > 0) {
      express = _band((_j['express'] as Map)['unreserved'] as List, expressKm.ceilToDouble()) ?? 0;
    }
    final icAll = ic.contains('no') ? 'no' : (ic.contains('partly') ? 'partly' : 'yes');
    return FareEstimate(yen: jrYen + other, expressYen: express, ic: icAll);
  }
}
