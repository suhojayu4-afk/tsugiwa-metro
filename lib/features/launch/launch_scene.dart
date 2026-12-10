import 'package:flutter/scheduler.dart' show Ticker;
import 'package:material_ui/material_ui.dart';

import '../../core/localized_text.dart';
import '../settings/app_city.dart';

/// What the app shows while it starts: the つぎは icon opened out to the whole
/// screen. A dusk city, a train on the viaduct, the logo, and an LED line.
///
/// The phone's own launch picture (ios LaunchImage, android launch_image) is
/// this scene's first frame, so the hand-over is not seen: the train then
/// leaves, comes round again, and stops, for as long as loading takes. The
/// clock is shared, so the scene carries on unbroken when one loading step
/// hands over to the next.
class LaunchScene extends StatefulWidget {
  const LaunchScene({super.key});

  /// Art size of the scene (assets/art/launch/launch_bg.png).
  static const artW = 192.0, artH = 352.0;

  /// Where the train stands at first, and the rail it runs on.
  static const trainX = 28.0, trainY = 192.0, trainW = 136.0, trainH = 31.0;
  static const logoX = 50.0, logoY = 34.0, logoW = 91.0, logoH = 32.0;

  /// Same dusk as the top of the sky (android/.../launch_colors.xml).
  static const sky = Color(0xFF664880);

  @override
  State<LaunchScene> createState() => _LaunchSceneState();
}

final _clock = Stopwatch()..start();

const _bg = 'assets/art/launch/launch_bg.png';
const _train = 'assets/art/launch/launch_train.png';
const _logo = 'assets/art/launch/launch_logo.png';

const _next = LocalizedText({'ja': 'つぎは', 'ko': '다음은', 'en': 'Next'});
const _soon = LocalizedText({'ja': 'まもなく発車します', 'ko': '곧 출발합니다', 'en': 'Departing soon'});

/// Stars in the sky, in art pixels: (x, y, phase).
const _stars = [(18.0, 22.0, 0.0), (160.0, 14.0, 0.4), (122.0, 30.0, 0.7), (34.0, 92.0, 0.25), (176.0, 84.0, 0.55)];

class _LaunchSceneState extends State<LaunchScene> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker((_) => setState(() {}));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (still && _ticker.isActive) _ticker.stop();
    if (!still && !_ticker.isActive) _ticker.start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  /// One round of the train: it leaves to the left, is gone a moment, comes
  /// in from the right and stands at the platform again.
  static const _round = 4.6;

  static (double x, bool moving) _trainAt(double sec) {
    final t = (sec % _round) / _round;
    const out = -LaunchScene.trainW - 8, inn = LaunchScene.artW + 8, stop = LaunchScene.trainX;
    if (t < 0.36) return (stop + (out - stop) * Curves.easeInQuad.transform(t / 0.36), t > 0.02);
    if (t < 0.44) return (out, false);
    if (t < 0.86) return (inn + (stop - inn) * Curves.easeOutCubic.transform((t - 0.44) / 0.42), true);
    return (stop, false);
  }

  static List<Widget> _star(double x, double y, double phase) {
    if (phase > 0.5) return const [];
    const c = ColoredBox(color: Color(0xFFFFF4C2));
    return [
      Positioned(left: x, top: y, width: 1, height: 1, child: c),
      if (phase > 0.15 && phase < 0.35) ...[
        Positioned(left: x - 1, top: y, width: 3, height: 1, child: c),
        Positioned(left: x, top: y - 1, width: 1, height: 3, child: c),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final code = Localizations.maybeLocaleOf(context)?.languageCode ?? 'ja';
    final lang = const ['ja', 'ko', 'en'].contains(code) ? code : 'ja';
    final sec = _ticker.isActive ? _clock.elapsedMilliseconds / 1000 : 0.0;
    final (x, moving) = _trainAt(sec);
    // A one-pixel rock on the rail joints while it runs.
    final bob = moving && (sec * 9).floor().isOdd ? 1.0 : 0.0;
    final city = AppCity.names[AppCity.current.value]?.of(lang) ?? '';
    final led = '${_next.of(lang)}　$city　　${_soon.of(lang)}　　';

    return ColoredBox(
      color: LaunchScene.sky,
      child: SizedBox.expand(
        child: FittedBox(
          fit: BoxFit.cover,
          clipBehavior: Clip.hardEdge,
          child: SizedBox(
            width: LaunchScene.artW,
            height: LaunchScene.artH,
            child: Stack(
              clipBehavior: Clip.hardEdge,
              children: [
                const Positioned.fill(child: Image(image: AssetImage(_bg), filterQuality: FilterQuality.none)),
                // Stars as pixels: a dot, a little cross, a dot, gone.
                for (final (sx, sy, o) in _stars) ..._star(sx, sy, (sec / 2.2 + o) % 1),
                Positioned(
                  left: x,
                  top: LaunchScene.trainY - bob,
                  width: LaunchScene.trainW,
                  height: LaunchScene.trainH,
                  child: const Image(image: AssetImage(_train), filterQuality: FilterQuality.none),
                ),
                const Positioned(
                  left: LaunchScene.logoX,
                  top: LaunchScene.logoY,
                  width: LaunchScene.logoW,
                  height: LaunchScene.logoH,
                  child: Image(image: AssetImage(_logo), filterQuality: FilterQuality.none),
                ),
                // The LED line under the logo, its words running by.
                Positioned(
                  left: 40,
                  top: 72,
                  width: 112,
                  height: 13,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: const Color(0xE6120E1C),
                      border: Border.all(color: const Color(0xFF3B3350), width: 1),
                    ),
                    child: ClipRect(child: _Marquee(text: led, sec: sec)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Orange LED words sliding to the left, round and round.
class _Marquee extends StatelessWidget {
  const _Marquee({required this.text, required this.sec});
  final String text;
  final double sec;

  static const _style = TextStyle(
    fontFamily: 'DotGothic16',
    fontSize: 8,
    height: 1.1,
    color: Color(0xFFFFB43A),
  );

  @override
  Widget build(BuildContext context) {
    final tp = TextPainter(text: TextSpan(text: text, style: _style), textDirection: TextDirection.ltr)..layout();
    final w = tp.width;
    tp.dispose();
    // Whole art pixels only, as a real LED board steps.
    final shift = ((sec * 22) % w).floorToDouble();
    return OverflowBox(
      alignment: Alignment.centerLeft,
      maxWidth: double.infinity,
      child: Transform.translate(
        offset: Offset(4 - shift, 0),
        child: Text(text + text, style: _style, maxLines: 1, softWrap: false),
      ),
    );
  }
}
