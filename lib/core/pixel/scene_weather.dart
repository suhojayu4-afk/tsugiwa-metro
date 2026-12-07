part of 'pixel_scene.dart';

/// Weather drawn over the picture: the grey veil and the train's wind.
extension _SceneWeather on _ScenePainter {
  /// The wind of the arriving train: leaves (or snow, or spray in the rain)
  /// blow from the track over the platform.
  void _wind(Canvas canvas) {
    final a = arrive?.value ?? 1;
    if (_gust(a) <= 0) return;
    final snow = !underground && (sky == 'snow' || weather == WeatherKind.snow);
    final rain = !underground && (sky == 'rain' || weather == WeatherKind.rain);
    final colors = snow
        ? const [Color(0xF2FFFFFF), Color(0xCCE6ECF8)]
        : rain
        ? const [Color(0x99C8D8EE), Color(0x77A8B8D0)]
        // Down in the subway the tunnel wind only lifts a little dust.
        : underground
        ? const [Color(0x66E8E8F0), Color(0x55C8CCD8)]
        : const [Color(0xFF6E8F3A), Color(0xFFA0702E), Color(0xFF8DA84A), Color(0xFFC49A4A)];
    final p = Paint();
    for (var i = 0; i < 26; i++) {
      // Each one lifts off a little after the one before, from the track
      // beside the train, and blows out over the platform.
      final t = ((a - 0.58 - i * 0.008) / 0.32).clamp(0.0, 1.0);
      if (t <= 0 || t >= 1) continue;
      final ease = 1 - (1 - t) * (1 - t);
      final x = 228 + (i * 7) % 30 + ease * (70 + (i * 13) % 80);
      final y = 150 - (i * 5) % 34 - ease * (14 + (i * 3) % 22) + math.sin(t * 9 + i) * 3;
      final c = colors[i % colors.length];
      p.color = c.withValues(alpha: c.a * (1 - t * t * t));
      // Leaves flutter: lying flat, then on their side.
      final flat = ((t * 10 + i) % 2) < 1;
      final big = i % 3 == 0 ? 1.0 : 0.0;
      if (underground) {
        // Dust: single specks.
        if (i.isEven) canvas.drawRect(Rect.fromLTWH(x, y, 1 + big, 1), p);
        continue;
      }
      if (rain) {
        // Fine mist spray, never chunky blocks.
        p.color = c.withValues(alpha: (c.a * 0.55) * (1 - t * t * t));
        canvas.drawRect(Rect.fromLTWH(x, y, 1 + big, 1), p);
        continue;
      }
      canvas.drawRect(Rect.fromLTWH(x, y, (flat || snow ? 3 : 1) + big, (flat ? 1 : 3) + (snow ? 1 : 0)), p);
    }
  }

  /// Grey veil on cloudy, rainy and snowy days.
  void _weather(Canvas canvas) {
    if (underground) return;
    final alreadyWet = weathered && SceneArt.wetSkies.contains(sky);
    final veil = switch (weather) {
      WeatherKind.cloudy => alreadyWet ? null : const Color(0x2E7A7F8C),
      WeatherKind.rain => alreadyWet ? const Color(0x14535A6B) : const Color(0x30535A6B),
      WeatherKind.snow => alreadyWet ? const Color(0x10D0D6E2) : const Color(0x22D0D6E2),
      WeatherKind.sunny || WeatherKind.unknown => null,
    };
    if (veil == null) return;
    canvas.drawRect(Rect.fromLTWH(0, 0, SceneArt.width.toDouble(), SceneArt.height.toDouble()), Paint()..color = veil);
  }
}

/// Falling rain or snow.
///
/// Rain is drawn as delicate, organically scattered, anti-aliased hairline
/// streaks in screen space (softening under the station canopy on the right)
/// so it never looks like a coarse mosaic grid over the pixel-art platform.
/// Snow keeps crisp tiny 1-art-px flakes on a cached tile.
class _FallPainter extends CustomPainter {
  _FallPainter({required this.view, required this.weather, required this.frame, this.arrive})
    : super(repaint: arrive == null ? frame : Listenable.merge([frame, arrive]));

  /// The arriving train's wind pushes the rain or snow aside.
  final Animation<double>? arrive;

  final SceneView view;
  final WeatherKind weather;
  final ValueNotifier<int> frame;

  static ui.Image? _snowTile;

  static ui.Image _snow() => _snowTile ??= () {
    const w = SceneArt.width, h = SceneArt.height;
    final recorder = ui.PictureRecorder();
    final c = Canvas(recorder);
    final p = Paint()..color = const Color(0xCCE8F0FA);
    for (var i = 0; i < 140; i++) {
      final hx = ((i * 73856093) ^ (i * 19349663)) & 0x7fffffff;
      final hy = ((i * 83492791) ^ (i * 297121507)) & 0x7fffffff;
      final x = hx % w;
      final y = hy % h;
      c.drawRect(Rect.fromLTWH(x.toDouble(), y.toDouble(), 1, 1), p);
    }
    return recorder.endRecording().toImageSync(w, h);
  }();

  void _paintRain(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final f = frame.value.toDouble();
    final gust = _gust(arrive?.value ?? 1);
    final paint = Paint()
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;

    // Two subtle depth layers: faint distant drizzle + slender midground rain.
    const layers = [
      (count: 34, speedY: 9.5, slant: -2.0, lenMin: 5.5, lenSpan: 4.0, width: 0.75, alpha: 0.17, seed: 101),
      (count: 32, speedY: 14.5, slant: -3.2, lenMin: 9.5, lenSpan: 5.5, width: 0.95, alpha: 0.28, seed: 409),
    ];

    final pad = 20.0;
    final spanW = size.width + pad * 2;
    final spanH = size.height + pad * 2;

    for (final layer in layers) {
      paint.strokeWidth = layer.width;
      final slantX = layer.slant + gust * 7.5;
      final driftX = f * (layer.slant * 0.85 + gust * 4.0);
      final driftY = f * layer.speedY;

      for (var i = 0; i < layer.count; i++) {
        final h1 = ((i + layer.seed) * 2654435761) & 0x7fffffff;
        final h2 = ((i + layer.seed * 3) * 2246822519) & 0x7fffffff;
        final h3 = ((i + layer.seed * 7) * 3266489917) & 0x7fffffff;
        final u = (h1 % 10000) / 10000.0;
        final v = (h2 % 10000) / 10000.0;
        final k = (h3 % 1000) / 1000.0;

        final x = ((u * spanW + driftX) % spanW + spanW) % spanW - pad;
        final y = ((v * spanH + driftY) % spanH + spanH) % spanH - pad;
        final len = layer.lenMin + k * layer.lenSpan;

        // Soften rain gently over the covered platform canopy on the right.
        final rightT = ((x / size.width - 0.60) / 0.32).clamp(0.0, 1.0);
        final canopyFade = 1.0 - rightT * 0.72;
        final a = (layer.alpha * (0.78 + 0.22 * k) * canopyFade).clamp(0.0, 1.0);
        if (a < 0.03) continue;

        paint.color = Color.fromRGBO(218, 232, 248, a);
        canvas.drawLine(Offset(x, y), Offset(x + slantX * (len / 12.0), y + len), paint);
      }
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (weather == WeatherKind.rain) {
      _paintRain(canvas, size);
      return;
    }
    const w = SceneArt.width, h = SceneArt.height;
    final f = frame.value ~/ 2;
    final dy = f % h;
    final push = (_gust(arrive?.value ?? 1) * 14).round();
    final dx = ((((f ~/ 4) % 3) - 1) + push) % w;
    final tile = _snow();
    final paint = Paint()..filterQuality = FilterQuality.none;
    canvas.save();
    canvas.scale(view.scale);
    canvas.translate(-view.src.left, -view.src.top);
    canvas.clipRect(Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()));
    for (final ox in [dx - w, dx]) {
      for (final oy in [dy - h, dy]) {
        canvas.drawImage(tile, Offset(ox.toDouble(), oy.toDouble()), paint);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FallPainter old) =>
      old.weather != weather || old.view.src != view.src || old.view.scale != view.scale;
}
