import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:sensors_plus/sensors_plus.dart';

/// One reading of the phone's own acceleration with gravity taken out
/// (m/s², the phone's axes).
class MotionSample {
  const MotionSample(this.time, this.x, this.y, this.z);
  final DateTime time;
  final double x;
  final double y;
  final double z;
}

/// The phone's motion sensor. Swappable so tests can play a ride.
abstract class MotionSource {
  /// Readings while listened to (a few a second). Empty where there is no sensor.
  Stream<MotionSample> watch();
}

class SensorsMotionSource implements MotionSource {
  const SensorsMotionSource();

  @override
  Stream<MotionSample> watch() {
    // Widget tests have no sensor plugin.
    if (Platform.environment.containsKey('FLUTTER_TEST')) return const Stream.empty();
    return userAccelerometerEventStream(samplingPeriod: SensorInterval.uiInterval)
        .map((e) => MotionSample(DateTime.now(), e.x, e.y, e.z))
        .handleError((Object _) {});
  }
}

/// Tells a train pulling away while the phone is held fairly still (a hand,
/// a pocket, a bag): the push keeps one direction for several seconds, at
/// about 0.4–1.5 m/s² (Tokyo trains start at ~0.9). Walking shakes much
/// harder and its steps cancel out on average; a lift pushes for only a
/// second or two; standing still gives next to nothing.
class TrainStartDetector {
  TrainStartDetector({
    this.window = const Duration(seconds: 6),
    this.minPush = 0.35,
    this.maxPush = 2.5,
    this.maxShake = 1.0,
  });

  final Duration window;
  final double minPush;
  final double maxPush;

  /// Spread of the readings around their average (walking is ~1.5–3).
  final double maxShake;

  final _buf = <MotionSample>[];

  void reset() => _buf.clear();

  /// Adds a reading; true once the last [window] looks like a train starting.
  bool add(MotionSample s) {
    _buf.add(s);
    while (_buf.length > 1 && s.time.difference(_buf.first.time) > window) {
      _buf.removeAt(0);
    }
    if (_buf.length < 20 || s.time.difference(_buf.first.time) < window * 0.9) return false;

    (double, double, double) mean(Iterable<MotionSample> list) {
      var x = 0.0, y = 0.0, z = 0.0, n = 0;
      for (final m in list) {
        x += m.x;
        y += m.y;
        z += m.z;
        n++;
      }
      return (x / n, y / n, z / n);
    }

    double len((double, double, double) v) => math.sqrt(v.$1 * v.$1 + v.$2 * v.$2 + v.$3 * v.$3);

    final m = mean(_buf);
    final push = len(m);
    if (push < minPush || push > maxPush) return false;
    var spread = 0.0;
    for (final r in _buf) {
      final dx = r.x - m.$1, dy = r.y - m.$2, dz = r.z - m.$3;
      spread += dx * dx + dy * dy + dz * dz;
    }
    if (math.sqrt(spread / _buf.length) > maxShake) return false;
    // Both halves push the same way, about as hard (not one jolt).
    final half = _buf.length ~/ 2;
    final a = mean(_buf.take(half)), b = mean(_buf.skip(half));
    final la = len(a), lb = len(b);
    if (la < minPush * 0.6 || lb < minPush * 0.6) return false;
    final cos = (a.$1 * b.$1 + a.$2 * b.$2 + a.$3 * b.$3) / (la * lb);
    return cos > 0.7;
  }
}
