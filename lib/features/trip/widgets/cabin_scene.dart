import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../../core/pixel/pixel_scene.dart';
import '../../../data/models/city.dart';
import '../trip_estimator.dart' show distanceMeters;
import '../../../data/weather/weather_source.dart';

enum CabinLight {
  morning,
  noon,
  sunset,
  evening;

  static CabinLight at(int hour) => switch (hour) {
    >= 5 && < 10 => morning,
    >= 10 && < 16 => noon,
    >= 16 && < 19 => sunset,
    _ => evening,
  };
}

enum WindowView {
  castle,
  umeda,
  shinsekai,
  tempozan,
  skytree,
  tower,
  shinjuku,
  odaiba,
  dunes,
  daisen,
  koyama,
  sakaiminato,
  tunnel;

  bool get paired => const {
    shinsekai,
    tempozan,
    shinjuku,
    odaiba,
    koyama,
    sakaiminato,
  }.contains(this);
  bool get right => const {
    umeda,
    tower,
    daisen,
    tempozan,
    odaiba,
    sakaiminato,
  }.contains(this);
}

/// Representative stations, not a claim that the landmark is visible from the train.
const regionalWindows = {
  'osaka': {
    'osakajokoen': WindowView.castle,
    'umeda': WindowView.umeda,
    'dobutsuen-mae': WindowView.shinsekai,
    'osakako': WindowView.tempozan,
  },
  'tokyo': {
    'tokyo_skytree': WindowView.skytree,
    'akabanebashi': WindowView.tower,
    'shinjuku': WindowView.shinjuku,
    'odaiba_kaihinkoen': WindowView.odaiba,
  },
  'tottori': {
    'tottori': WindowView.dunes,
    'daisenguchi': WindowView.daisen,
    'koyama': WindowView.koyama,
    'sakaiminato': WindowView.sakaiminato,
  },
};

typedef CabinScene = ({String city, CabinLight light, WindowView view});

CabinScene? cabinScene(
  CityData city,
  String stationId,
  int hour,
  bool underground,
) {
  final choices = regionalWindows[city.id];
  if (choices == null) return null;
  final current = city.station(stationId);
  WindowView? view;
  if (underground) {
    view = WindowView.tunnel;
  } else {
    var nearest = double.infinity;
    for (final entry in choices.entries) {
      final anchor = city.stations['${city.id}.${entry.key}'];
      if (anchor == null) continue;
      final distance = distanceMeters(
        current.lat,
        current.lng,
        anchor.lat,
        anchor.lng,
      );
      if (distance < nearest) {
        nearest = distance;
        view = entry.value;
      }
    }
  }
  if (view == null) return null;
  return (city: city.id, light: CabinLight.at(hour), view: view);
}

class CabinArt {
  CabinArt(this.scene, this.interior, this.outside);
  final CabinScene scene;
  final ui.Image interior;
  final ui.Image outside;

  static Future<CabinArt> load(CabinScene scene) async {
    final images = await Future.wait([
      SceneArt.load('assets/art/cabin_${scene.light.name}.webp'),
      if (scene.view == WindowView.tunnel)
        SceneArt.load('assets/art/side_tunnel.webp')
      else
        SceneArt.load(
          'assets/art/cabin_${scene.city}${scene.view.paired ? '_pair' : ''}.webp',
        ),
    ]);
    return CabinArt(scene, images.first, images.last);
  }
}

/// Only the foreground moves at train speed. The two windows share one
/// continuous panorama and one world coordinate for all passing objects.
class CabinPainter extends CustomPainter {
  CabinPainter(this.art, this.metres, this.weather);
  final CabinArt art;
  final double metres;
  final WeatherKind? weather;
  static final _windows = Path()
    ..addRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTRB(164, 242, 795, 548),
        const Radius.circular(31),
      ),
    )
    ..addRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTRB(879, 242, 1513, 548),
        const Radius.circular(31),
      ),
    );
  static const _span = Rect.fromLTRB(164, 242, 1513, 548);

  @override
  void paint(Canvas c, Size size) {
    final px = Paint()
      ..filterQuality = FilterQuality.low
      ..isAntiAlias = false;
    final scene = art.scene;
    final night = scene.light == CabinLight.evening;
    final tunnel = scene.view == WindowView.tunnel;
    final scale = size.width / 1632;
    c.save();
    c.clipRect(Offset.zero & size);
    c.scale(scale);
    c.translate(-20, (size.height / scale - 940) * .5);
    final base = art.interior;
    c.drawImageRect(
      base,
      Rect.fromLTWH(0, 0, base.width.toDouble(), base.height.toDouble()),
      const Rect.fromLTWH(0, 0, 1672, 940),
      px,
    );
    c.save();
    c.clipPath(_windows);
    final bg = art.outside;
    if (tunnel) {
      final w = bg.width * 306 / bg.height;
      for (double x = 164 - (metres * 53) % w; x < 1513; x += w) {
        c.drawImageRect(
          bg,
          Rect.fromLTWH(0, 0, bg.width.toDouble(), bg.height.toDouble()),
          Rect.fromLTWH(x, 242, w + 1, 306),
          px,
        );
      }
    } else {
      final row = bg.height / 4;
      final right = scene.view.right;
      final paired = scene.view.paired;
      final span = paired ? bg.width / 2 : bg.width.toDouble();
      final width = paired
          ? span * .98
          : (row - 6) * _span.width / _span.height;
      final spare = span - width;
      final drift = (1 - math.cos(metres * .009)) * .5;
      final dx = paired
          ? (right ? span : 0) + spare * (.2 + .6 * drift)
          : spare * ((right ? .93 : .01) + .06 * drift);
      final height = switch (scene.view) {
        WindowView.tempozan => row * .79,
        WindowView.shinsekai || WindowView.shinjuku => row * .86,
        _ when paired => row * .74,
        _ => row - 6,
      };
      final top =
          row * scene.light.index +
          (paired &&
                  !const {
                    WindowView.tempozan,
                    WindowView.shinsekai,
                    WindowView.shinjuku,
                  }.contains(scene.view)
              ? (row - height) * .55
              : 3);
      c.drawImageRect(bg, Rect.fromLTWH(dx, top, width, height), _span, px);
    }
    final p = Paint()..isAntiAlias = false;
    void box(double x, double y, double w, double h, int color) {
      c.drawRect(Rect.fromLTWH(x, y, w, h), p..color = Color(color));
    }

    final ink = night || tunnel ? 0xff242139 : 0xff394058;
    final shine = night || tunnel ? 0xffc18967 : 0xffeddbb5;
    if (!tunnel) {
      // Distant trees on the embankment, below the skyline.
      for (double x = -(metres * 24) % 913 - 100; x < 1513; x += 913) {
        for (int j = 0; j < 3; j++) {
          final a = x + 48 * j, y = 495.0 + 13 * (j % 2);
          box(a, y, 9, 65, ink);
          for (int k = 0; k < 3; k++) {
            box(
              a - 25 + k * 4,
              y + 12 * k,
              56,
              12,
              night ? 0xff26253f : 0xff21575a,
            );
            box(
              a - 16 + k * 4,
              y - 6 + 12 * k,
              32,
              9,
              night ? 0xff464263 : 0xff64885d,
            );
          }
        }
      }
      for (double x = -(metres * 55) % 294; x < 1513; x += 294) {
        box(x, 507, 10, 45, ink);
        box(x + 2, 507, 3, 45, shine);
      }
      box(164, 507, 1349, 8, ink);
      box(164, 505, 1349, 2, shine);
      box(164, 532, 1349, 4, ink);
    }
    final pole = -(metres * 55 + 205) % 2058;
    box(pole, 230, 23, 330, ink);
    box(pole + 3, 230, 4, 330, shine);
    box(pole - 7, 330, 37, 32, ink);
    box(pole - 6, 335, 35, 4, shine);
    if (!tunnel &&
        weather != null &&
        weather != WeatherKind.sunny &&
        weather != WeatherKind.unknown) {
      box(
        164,
        242,
        1349,
        306,
        weather == WeatherKind.snow ? 0x44d8eeff : 0x5545526b,
      );
      final snow = weather == WeatherKind.snow;
      if (snow || weather == WeatherKind.rain) {
        for (int j = 0; j < 96; j++) {
          final x = (j * 373 - metres * (snow ? 11 : 18)) % 1500 + 110,
              y = (j * 73 + metres * (snow ? 4 : 16)) % 325 + 230;
          if (snow) {
            box(x, y, 6, 6, 0xbfffffff);
          } else {
            c.drawLine(
              Offset(x, y),
              Offset(x - 11, y + 18),
              p
                ..color = const Color(0x88ddf1ff)
                ..strokeWidth = 3,
            );
          }
        }
      }
    }
    box(164, 242, 1349, 8, 0x33212b4a);
    for (final x in [310.0, 1160.0]) {
      c.drawPath(
        Path()
          ..moveTo(x, 242)
          ..relativeLineTo(39, 0)
          ..relativeLineTo(-122, 306)
          ..relativeLineTo(-39, 0)
          ..close(),
        p..color = const Color(0x13fff6dc),
      );
    }
    c.restore();
    if (tunnel) box(0, 0, 1672, 940, 0x40252344);
    c.restore();
  }

  @override
  bool shouldRepaint(CabinPainter old) =>
      art != old.art || metres != old.metres || weather != old.weather;
}
