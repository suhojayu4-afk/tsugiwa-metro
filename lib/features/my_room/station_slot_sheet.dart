import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/localized_text.dart';
import '../../core/pixel/pixel_ui.dart';
import '../../core/services.dart';
import '../../data/station_slot.dart';
import 'my_room_screen.dart' show CoinIcon;

/// 駅スロット: a slot machine standing on a station wall, three reels of train goods.
/// Tap the machine, the lever on its side goes down and the reels roll.
/// Coins (earned by riding; they cannot be bought) go in, train goods
/// come out. The chances and the pity are on the screen, as the rules say.

const slotOnlyHint = LocalizedText({
  'ja': 'ためたコインかお金で買えます。「駅スロット」（1回100コイン）で当たることも',
  'ko': '모은 코인이나 현금으로 살 수 있어요. 「역 슬롯」(1회 100코인)에서 나올 수도 있어요',
  'en': 'Buy it with saved coins or money. It can also come out of the Station Slot (100 coins a go)',
});
const slotOpenLabel = LocalizedText({'ja': '駅スロットへ', 'ko': '역 슬롯 가기', 'en': 'Go to the Station Slot'});
const _title = LocalizedText({'ja': '駅スロット', 'ko': '역 슬롯', 'en': 'Station Slot'});
const _bannerSub = LocalizedText({
  'ja': '乗ってためたコインで鉄道グッズが当たる',
  'ko': '타서 모은 코인으로 철도 굿즈 뽑기',
  'en': 'Win train goods with the coins you earned',
});
const _tapHint = LocalizedText({
  'ja': 'スロットをタッチで回す・1回 {n}コイン',
  'ko': '슬롯을 터치하면 레버가 내려가며 돌아가요 · 1회 {n}코인',
  'en': 'Tap the machine to pull the lever · {n} coins a go',
});
const _short = LocalizedText({'ja': 'あと{n}コイン', 'ko': '{n}코인 부족', 'en': '{n} more coins'});
const _autoHint = LocalizedText({
  'ja': 'AUTOで{n}回まで自動・もう一度押すと止まります',
  'ko': 'AUTO는 {n}번까지 자동 · 다시 누르면 멈춰요',
  'en': 'AUTO spins up to {n} times · press again to stop',
});
const _autoTitle = LocalizedText({'ja': 'AUTO {n}回の結果', 'ko': 'AUTO {n}번 결과', 'en': 'AUTO: {n} spins'});
const _autoCoins = LocalizedText({'ja': 'もどったコイン +{n}', 'ko': '돌아온 코인 +{n}', 'en': 'Coins back +{n}'});
const _skipHint = LocalizedText({
  'ja': 'SKIPボタンを光らせると、すぐ結果が出ます',
  'ko': 'SKIP 버튼을 켜면 바로 결과가 나와요',
  'en': 'Light up SKIP to see the result at once',
});
const _pity = LocalizedText({
  'ja': 'あと{n}回でベーシック以上が確定',
  'ko': '{n}번 더 돌리면 베이직 이상 확정',
  'en': 'Basic or better guaranteed in {n} spins',
});
const _rules = LocalizedText({
  'ja': '・持っているものは出ません\n・コインは乗車でのみたまり、お金では買えません',
  'ko': '・이미 가진 아이템은 나오지 않아요\n・코인은 타야만 모이고, 돈으로는 살 수 없어요',
  'en': '・Never something you already own\n・Coins come only from riding; they cannot be bought',
});
const _gotItem = LocalizedText({'ja': '当たり！', 'ko': '당첨!', 'en': 'You won!'});
const _gotPoints = LocalizedText({'ja': '{n}コイン もどってきた', 'ko': '{n}코인 돌려받았어요', 'en': '{n} coins back'});
const _oddsTitle = LocalizedText({'ja': '3つそろうと', 'ko': '3개 맞으면', 'en': 'Three in a row'});

const prizeNames = {
  SlotPrize.rare: LocalizedText({'ja': 'レア', 'ko': '레어', 'en': 'Rare'}),
  SlotPrize.premier: LocalizedText({'ja': 'プレミア', 'ko': '프리미어', 'en': 'Premier'}),
  SlotPrize.normal: LocalizedText({'ja': 'ノーマル', 'ko': '노말', 'en': 'Normal'}),
  SlotPrize.basic: LocalizedText({'ja': 'ベーシック', 'ko': '베이직', 'en': 'Basic'}),
  SlotPrize.small: LocalizedText({'ja': '小物（装飾・メロディ）', 'ko': '소품 (장식·멜로디)', 'en': 'Small goods'}),
  SlotPrize.points: LocalizedText({'ja': 'コイン 60〜150', 'ko': '코인 60~150', 'en': '60–150 coins'}),
};
const prizeColors = {
  SlotPrize.rare: Color(0xFFD9A21B),
  SlotPrize.premier: Color(0xFF8A4FC8),
  SlotPrize.normal: Color(0xFF3F7FD0),
  SlotPrize.basic: Color(0xFF6B8E5A),
  SlotPrize.small: Color(0xFFE07B2A),
  SlotPrize.points: Color(0xFF8A8F98),
};

/// One reel picture per prize, in [SlotPrize] order: gold shinkansen, steam
/// locomotive, commuter train, departure bell, ticket, train coin.
const _symbols = [
  'assets/art/slot/sym_rare.png',
  'assets/art/slot/sym_premier.png',
  'assets/art/slot/sym_normal.png',
  'assets/art/slot/sym_basic.png',
  'assets/art/slot/sym_small.png',
  'assets/art/slot/sym_points.png',
];
const _scene = 'assets/art/slot/slot_scene.png';
const _leverKnob = 'assets/art/slot/lever_knob.png';
const _leverBox = 'assets/art/slot/lever_box.png';

/// The lever: its box bolted to the cabinet side (art 23×42), a steel rod
/// from the hub and a round knob (26×26) at its end. Pulling turns the rod
/// towards you and down, so seen from the front it shortens, the knob comes
/// closer (bigger), then it grows again below the hub.
const _leverBoxRect = Rect.fromLTWH(168, 146, 23, 42);
const _leverPivot = Offset(184, 168);
const _leverLength = 77.0;
const _knobSize = 26.0;

/// How far the rod turns at the bottom (about 173°: it ends pointing down).
const _leverSwing = math.pi * 0.96;
const _icon = 'assets/art/slot/machine_icon.png';

/// The station scene is 228×260; where things sit in it.
const _artW = 228.0, _artH = 260.0;
const _windows = [
  Rect.fromLTWH(46, 83, 25, 52),
  Rect.fromLTWH(77, 83, 26, 52),
  Rect.fromLTWH(109, 83, 25, 52),
];
const _tabs = [Rect.fromLTWH(48, 66, 20, 11), Rect.fromLTWH(80, 66, 20, 11), Rect.fromLTWH(112, 66, 20, 11)];
const _boardRect = Rect.fromLTWH(48, 22, 104, 21);
const _betRect = Rect.fromLTWH(36, 166, 23, 13);
const _spinRect = Rect.fromLTWH(75, 164, 30, 17);
const _skipRect = Rect.fromLTWH(121, 166, 23, 13);
const _pointsRect = Rect.fromLTWH(108, 215, 42, 13);

/// The window's colours: the machine's steel and its blue neon.
const _navy = Color(0xFF18202C);
const _neon = Color(0xFF4FB3FF);

/// Opens as a window over the current screen.
Future<void> openStationSlot(BuildContext context) => showGeneralDialog<void>(
  context: context,
  barrierDismissible: true,
  barrierLabel: 'close',
  barrierColor: const Color(0x99000000),
  transitionDuration: const Duration(milliseconds: 260),
  pageBuilder: (context, _, _) => SafeArea(
    child: Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: const Material(type: MaterialType.transparency, child: StationSlotSheet()),
        ),
      ),
    ),
  ),
  transitionBuilder: (context, a, _, child) {
    final t = CurvedAnimation(parent: a, curve: Curves.easeOutBack, reverseCurve: Curves.easeIn);
    return FadeTransition(
      opacity: a,
      child: ScaleTransition(scale: Tween(begin: 0.85, end: 1.0).animate(t), child: child),
    );
  },
);

/// The way in, on the MY screen: the machine itself, small.
class StationSlotBanner extends StatelessWidget {
  const StationSlotBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final lang = langOf(context);
    return PixelButton(
      expand: true,
      color: _navy,
      padding: const EdgeInsets.fromLTRB(10, 6, 14, 6),
      onPressed: () => openStationSlot(context),
      child: Row(
        children: [
          Image.asset(_icon, height: 54, filterQuality: FilterQuality.none),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PixelText(_title.of(lang), size: 18, bold: true, color: const Color(0xFFBFE4FF)),
                const SizedBox(height: 2),
                PixelText(_bannerSub.of(lang), size: 12, color: const Color(0xFF8FA6BF), maxLines: 1),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded, color: _neon),
        ],
      ),
    );
  }
}

/// The slot window (kept under its old name: other screens open it).
class StationSlotSheet extends StatefulWidget {
  const StationSlotSheet({super.key});

  @override
  State<StationSlotSheet> createState() => _StationSlotSheetState();
}

class _StationSlotSheetState extends State<StationSlotSheet> with TickerProviderStateMixin {
  /// Remembered while the app runs.
  static bool _skip = false;

  final _random = math.Random();
  late final List<AnimationController> _reels;

  /// Runs all the time: the machine's attract lights while nobody plays.
  late final AnimationController _idle = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  )..repeat();

  /// Where each reel is, in symbols (fractional while rolling).
  final List<double> _pos = [];
  final List<double> _from = [];
  final List<double> _to = [];
  /// 0 = up, 1 = pulled all the way down; a little below 0 when it springs back.
  late final AnimationController _lever = AnimationController(vsync: this, lowerBound: -0.25, value: 0);
  bool _busy = false;
  SlotResult? _result;
  String? _board;

  @override
  void initState() {
    super.initState();
    for (var i = 0; i < 3; i++) {
      _pos.add(_random.nextInt(_symbols.length).toDouble());
      _from.add(0);
      _to.add(0);
    }
    _reels = [
      for (var i = 0; i < 3; i++)
        AnimationController(vsync: this, duration: Duration(milliseconds: 900 + i * 450))
          ..addListener(() => _roll(i)),
    ];
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    precacheImage(const AssetImage(_leverKnob), context);
    precacheImage(const AssetImage(_leverBox), context);
    for (final s in _symbols) {
      precacheImage(AssetImage(s), context);
    }
  }

  @override
  void dispose() {
    for (final c in _reels) {
      c.dispose();
    }
    _idle.dispose();
    _lever.dispose();
    super.dispose();
  }

  static const _stopCurve = Cubic(0.15, 0.6, 0.25, 1.05);

  void _roll(int i) {
    final t = _stopCurve.transform(_reels[i].value);
    setState(() => _pos[i] = _from[i] + (_to[i] - _from[i]) * t);
  }

  /// AUTO: one press spins up to this many times in a row.
  static const _autoMax = 100;
  bool _auto = false;
  int _autoDone = 0;

  /// What the AUTO run has won so far: how many of each prize, the items,
  /// and the coins that came back.
  final Map<SlotPrize, int> _tally = {};
  final List<SlotResult> _autoItems = [];
  int _autoCoinsBack = 0;

  /// AUTO on: spin again and again until 100 are done, the coins run out,
  /// or AUTO (or the machine) is pressed again.
  Future<void> _toggleAuto() async {
    if (_auto) {
      setState(() => _auto = false);
      return;
    }
    if (_busy) return;
    if (Services.my.coins < StationSlot.cost) {
      HapticFeedback.heavyImpact();
      return;
    }
    setState(() {
      _auto = true;
      _autoDone = 0;
      _tally.clear();
      _autoItems.clear();
      _autoCoinsBack = 0;
    });
    while (mounted && _auto && _autoDone < _autoMax && Services.my.coins >= StationSlot.cost) {
      await _pull();
      if (!mounted) return;
      final r = _result;
      if (r == null) break;
      setState(() {
        _autoDone++;
        _tally[r.prize] = (_tally[r.prize] ?? 0) + 1;
        if (r.item != null) _autoItems.add(r);
        _autoCoinsBack += r.points;
      });
      await Future<void>.delayed(Duration(milliseconds: _skip ? 90 : 260));
    }
    if (mounted) setState(() => _auto = false);
  }

  /// A tap on the machine: stops AUTO if it is running, otherwise one spin.
  void _tapMachine() {
    if (_auto) {
      setState(() => _auto = false);
    } else {
      if (_tally.isNotEmpty) setState(_tally.clear);
      _pull();
    }
  }

  Future<void> _pull() async {
    if (_busy) return;
    final store = Services.my;
    if (store.coins < StationSlot.cost) {
      HapticFeedback.heavyImpact();
      return;
    }
    _busy = true;
    HapticFeedback.mediumImpact();
    setState(() {
      _result = null;
      _board = _auto ? 'AUTO ${_autoDone + 1}' : 'GO!';
    });
    // Pull: the arm comes towards you and down, faster as it goes.
    final pulled = _lever.animateTo(1, duration: const Duration(milliseconds: 320), curve: Curves.easeInCubic);
    final result = await store.spinSlot(random: _random);
    await pulled;
    if (!mounted) return;
    HapticFeedback.heavyImpact();
    await Future<void>.delayed(const Duration(milliseconds: 90));
    if (!mounted) return;
    // Let go: the spring throws it back up, a little past, and it settles.
    _lever.animateTo(0, duration: const Duration(milliseconds: 1150), curve: const _SpringBack());
    if (result == null) {
      setState(() => _board = null);
      _busy = false;
      return;
    }
    final target = result.prize.index;
    final n = _symbols.length;
    if (_skip) {
      setState(() {
        for (var i = 0; i < 3; i++) {
          _pos[i] = target.toDouble();
        }
      });
    } else {
      // Roll downwards a few turns and land on the prize, left reel first.
      final stops = <Future<void>>[];
      for (var i = 0; i < 3; i++) {
        final start = _pos[i] % n;
        var end = target.toDouble() - n * (3 + i);
        while (end > start - n * (3 + i)) {
          end -= n;
        }
        _from[i] = start;
        _to[i] = end;
        // AUTO rolls quicker.
        _reels[i].duration = Duration(milliseconds: _auto ? 380 + i * 170 : 900 + i * 450);
        stops.add(_reels[i].forward(from: 0).then((_) => HapticFeedback.lightImpact()));
      }
      await Future.wait(stops);
      if (!mounted) return;
      setState(() {
        for (var i = 0; i < 3; i++) {
          _pos[i] = target.toDouble();
        }
      });
    }
    if (result.prize == SlotPrize.rare) HapticFeedback.heavyImpact();
    setState(() {
      _result = result;
      _board = switch (result.prize) {
        SlotPrize.rare => 'JACKPOT!',
        SlotPrize.points => '+${result.points}',
        _ => 'LUCKY!',
      };
    });
    _busy = false;
  }

  bool _showOdds = false;

  @override
  Widget build(BuildContext context) {
    final lang = langOf(context);
    final store = Services.my;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final enough = store.coins >= StationSlot.cost;
        final r = _result;
        return Container(
          decoration: BoxDecoration(
            color: _navy,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: _neon, width: 3),
            boxShadow: const [
              BoxShadow(color: Color(0x66000000), blurRadius: 24, offset: Offset(0, 10)),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 4, 6),
                child: Row(
                  children: [
                    PixelText(_title.of(lang), size: 18, bold: true, color: const Color(0xFFBFE4FF)),
                    const Spacer(),
                    const CoinIcon(size: 18),
                    const SizedBox(width: 5),
                    PixelText('${store.coins}', size: 15, bold: true, color: Colors.white),
                    IconButton(
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: const Icon(Icons.close_rounded, color: Color(0xFFBFE4FF)),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _Machine(
                        pos: _pos,
                        lever: _lever,
                        board: _board,
                        attract: !_busy && _board == null,
                        idle: _idle,
                        coins: store.coins,
                        skip: _skip,
                        auto: _auto,
                        onAuto: _toggleAuto,
                        onSpin: _tapMachine,
                        onSkip: () => setState(() => _skip = !_skip),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            PixelText(
                              enough
                                  ? _tapHint.of(lang).replaceAll('{n}', '${StationSlot.cost}')
                                  : _short.of(lang).replaceAll('{n}', '${StationSlot.cost - store.coins}'),
                              size: 14,
                              bold: true,
                              color: enough ? Colors.white : const Color(0xFFFF8A8A),
                              align: TextAlign.center,
                            ),
                            const SizedBox(height: 2),
                            PixelText(
                              _skipHint.of(lang),
                              size: 12,
                              color: const Color(0xFF8FA6BF),
                              align: TextAlign.center,
                            ),
                            PixelText(
                              _autoHint.of(lang).replaceAll('{n}', '$_autoMax'),
                              size: 12,
                              color: const Color(0xFF8FA6BF),
                              align: TextAlign.center,
                            ),
                            if (_tally.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 10),
                                child: _AutoCard(
                                  done: _autoDone,
                                  tally: _tally,
                                  items: _autoItems,
                                  coinsBack: _autoCoinsBack,
                                ),
                              )
                            else
                              AnimatedSwitcher(
                                duration: const Duration(milliseconds: 200),
                                child: r != null && !_busy
                                    ? Padding(
                                        key: ValueKey(r),
                                        padding: const EdgeInsets.only(top: 10),
                                        child: _ResultCard(result: r),
                                      )
                                    : const SizedBox(key: ValueKey('none')),
                              ),
                            const SizedBox(height: 8),
                            PixelText(
                              _pity.of(lang).replaceAll('{n}', '${store.slotToPity}'),
                              size: 12,
                              color: const Color(0xFFFFC857),
                              align: TextAlign.center,
                            ),
                            Center(
                              child: TextButton.icon(
                                onPressed: () => setState(() => _showOdds = !_showOdds),
                                icon: Icon(
                                  _showOdds ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                                  color: const Color(0xFF8FA6BF),
                                ),
                                label: PixelText(_oddsTitle.of(lang), size: 13, color: const Color(0xFF8FA6BF)),
                              ),
                            ),
                            if (_showOdds) ...[
                              for (final e in StationSlot.odds.entries)
                                Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 2),
                                  child: Row(
                                    children: [
                                      for (var k = 0; k < 3; k++)
                                        Image.asset(_symbols[e.key.index], width: 24, filterQuality: FilterQuality.none),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: PixelText(
                                          prizeNames[e.key]!.of(lang),
                                          size: 13,
                                          color: Color.lerp(prizeColors[e.key], Colors.white, 0.35),
                                          bold: true,
                                        ),
                                      ),
                                      PixelText('${e.value}%', size: 13, bold: true, color: Colors.white),
                                    ],
                                  ),
                                ),
                              const SizedBox(height: 8),
                              PixelText(_rules.of(lang), size: 12, color: const Color(0xFF8FA6BF)),
                            ],
                          ],
                        ),
                      ),
                    ],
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

/// The machine in its station: the art, the reels in its window, and the
/// LED boards and buttons with their words. Tap anywhere to spin; the SKIP
/// button turns the reel animation off.
class _Machine extends StatelessWidget {
  const _Machine({
    required this.pos,
    required this.lever,
    required this.board,
    required this.attract,
    required this.idle,
    required this.coins,
    required this.skip,
    required this.auto,
    required this.onAuto,
    required this.onSpin,
    required this.onSkip,
  });
  final List<double> pos;
  final Animation<double> lever;
  final String? board;

  /// Nobody is playing: the sign takes turns and the lights chase.
  final bool attract;
  final Animation<double> idle;
  final int coins;
  final bool skip;

  /// AUTO is running (its button is lit).
  final bool auto;
  final VoidCallback onAuto;
  final VoidCallback onSpin;
  final VoidCallback onSkip;

  /// The pixel font, [px] art pixels tall (Galmuri11 is drawn on an 11 grid).
  static TextStyle _font(double size, Color color) => TextStyle(
    fontFamily: 'Galmuri11',
    fontFamilyFallback: const ['DotGothic16'],
    fontWeight: FontWeight.w700,
    fontSize: size,
    height: 1,
    color: color,
  );

  /// Words on the art, in the pixel font: one font pixel is one art pixel
  /// where it fits ([k] is the art scale), smaller where the space is tight.
  static Widget _label(String text, Rect r, Color color, double k, {double px = 11}) => Positioned.fromRect(
    rect: r,
    child: IgnorePointer(
      child: Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: k),
            child: Text(text, maxLines: 1, style: _font(px * k, color)),
          ),
        ),
      ),
    ),
  );

  /// A flat block of colour, in art pixels: how this machine lights up.
  static Widget _block(Rect r, Color color) => Positioned.fromRect(rect: r, child: ColoredBox(color: color));

  /// Sparkles around the machine, in art pixels: (x, y, phase offset).
  static const _sparkles = [(14.0, 70.0, 0.0), (178.0, 30.0, 0.33), (200.0, 150.0, 0.66), (20.0, 205.0, 0.5)];

  /// The neon tubes down both sides of the cabinet.
  static const _tubes = [Rect.fromLTWH(8, 40, 5, 143), Rect.fromLTWH(167, 51, 5, 132)];

  /// Everything that moves on its own, all in whole pixels and steps (no
  /// soft glows): the neon tubes brighten and dim, the SPIN button flashes,
  /// the number tabs chase, the LED sign takes turns, sparkles pop.
  Widget _lights(Rect Function(Rect) at, double k) {
    final t = idle.value;
    final wave = 0.5 - 0.5 * math.cos(t * 2 * math.pi); // 0 → 1 → 0
    final level = (wave * 3.99).floor(); // four brightness steps
    final tick = DateTime.now().millisecondsSinceEpoch ~/ 400; // chaser step
    final turn = DateTime.now().millisecondsSinceEpoch ~/ 1800; // sign turn
    final sign =
        board ??
        switch (turn % 3) {
          0 => 'METRO SLOT',
          1 => 'PUSH SPIN!',
          _ => '100P/1PLAY',
        };
    final blink = attract && turn % 3 == 1 && tick.isOdd;
    return Stack(
      children: [
        if (level > 0)
          for (final r in _tubes) _block(at(r), Color.fromARGB(level * 0x22, 255, 255, 255)),
        // The number tabs light one after another while waiting.
        if (attract) _block(at(_tabs[tick % 3]), const Color(0x66FFFFFF)),
        // SPIN calls you.
        if (attract && level > 1) _block(at(_spinRect.deflate(3)), Color.fromARGB((level - 1) * 0x2A, 255, 255, 255)),
        if (!blink) _label(sign, at(_boardRect), const Color(0xFFBFE4FF), k),
        for (final (x, y, o) in _sparkles) ..._sparkle(x, y, (t + o) % 1, at),
      ],
    );
  }

  /// A pixel sparkle at art pixel ([x], [y]): a dot, a cross, a dot, gone.
  static List<Widget> _sparkle(double x, double y, double phase, Rect Function(Rect) at) {
    const c = Color(0xFFFFF4C2);
    if (phase > 0.45) return const [];
    final big = phase > 0.15 && phase < 0.3;
    return [
      _block(at(Rect.fromLTWH(x, y, 1, 1)), c),
      if (big) ...[
        _block(at(Rect.fromLTWH(x - 2, y, 5, 1)), c),
        _block(at(Rect.fromLTWH(x, y - 2, 1, 5)), c),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onSpin,
    child: LayoutBuilder(
      builder: (context, box) {
        // Whole screen pixels per art pixel, so every art pixel is the same
        // size; the scene sits in the middle of the window.
        final dpr = MediaQuery.devicePixelRatioOf(context);
        final k = math.max(1, (box.maxWidth * dpr / _artW).floor()) / dpr;
        Rect at(Rect r) => Rect.fromLTWH(r.left * k, r.top * k, r.width * k, r.height * k);
        return Center(
          child: SizedBox(
            width: _artW * k,
            height: _artH * k,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: Image.asset(_scene, filterQuality: FilterQuality.none, fit: BoxFit.fill),
                ),
                for (var i = 0; i < 3; i++)
                  Positioned.fromRect(
                    rect: at(_windows[i]),
                    child: _Reel(pos: pos[i], k: k),
                  ),
                for (var i = 0; i < 3; i++) _label('${i + 1}', at(_tabs[i]), Colors.white, k, px: 8),
                Positioned.fill(
                  child: IgnorePointer(
                    child: AnimatedBuilder(animation: idle, builder: (context, _) => _lights(at, k)),
                  ),
                ),
                _label('${coins}P', at(_pointsRect), const Color(0xFF7FE0FF), k),
                // AUTO: its own tap; lit while it runs.
                Positioned.fromRect(
                  rect: at(_betRect).inflate(6 * k),
                  child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: onAuto),
                ),
                IgnorePointer(
                  child: Stack(
                    children: [_block(at(_betRect.deflate(2)), auto ? const Color(0x55FFFFFF) : const Color(0x33000000))],
                  ),
                ),
                _label('AUTO', at(_betRect), auto ? Colors.white : const Color(0xFFCFE0F2), k, px: 8),
                _label('SPIN', at(_spinRect), const Color(0xFF3A2400), k),
                // The lever, every frame: box, then rod, hub and knob.
                Positioned.fromRect(
                  rect: at(_leverBoxRect),
                  child: Image.asset(_leverBox, filterQuality: FilterQuality.none, fit: BoxFit.fill),
                ),
                Positioned.fill(
                  child: IgnorePointer(
                    child: AnimatedBuilder(
                      animation: lever,
                      builder: (context, _) {
                        final l = _LeverPose(lever.value);
                        return Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Positioned.fill(child: CustomPaint(painter: _LeverPainter(l, k))),
                            Positioned.fromRect(
                              rect: at(l.knob),
                              child: Image.asset(_leverKnob, filterQuality: FilterQuality.none, fit: BoxFit.fill),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
                // SKIP: its own tap; dark when off, lit when on.
                Positioned.fromRect(
                  rect: at(_skipRect).inflate(6 * k),
                  child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: onSkip),
                ),
                IgnorePointer(
                  child: Stack(
                    children: [_block(at(_skipRect.deflate(2)), skip ? const Color(0x44FFFFFF) : const Color(0x55000000))],
                  ),
                ),
                _label('SKIP', at(_skipRect), skip ? Colors.white : const Color(0xFFB0C4DA), k, px: 8),
              ],
            ),
          ),
        );
      },
    ),
  );
}

/// Where the lever's rod and knob are for position [v] (0 up, 1 down), in
/// whole art pixels. Seen from the front the rod turns towards you: it
/// shortens, the knob comes closer (bigger), then it grows again downwards.
class _LeverPose {
  _LeverPose(double v) {
    final a = v * _leverSwing;
    final depth = _leverLength * math.sin(a); // towards you
    near = 1 / (1 - depth * 0.0042); // perspective: closer is bigger
    endY = (_leverPivot.dy - _leverLength * math.cos(a) * near).roundToDouble();
    final size = (_knobSize * near).roundToDouble();
    final left = (_leverPivot.dx + 0.5 - size / 2).roundToDouble();
    knob = Rect.fromLTWH(left, (endY - size / 2).roundToDouble(), size, size);
  }
  late final double near;
  late final double endY;
  late final Rect knob;
}

/// The steel rod and the hub it turns on, as pixels: flat columns of colour,
/// no gradients, so it is drawn like the rest of the machine.
class _LeverPainter extends CustomPainter {
  _LeverPainter(this.pose, this.k);
  final _LeverPose pose;
  final double k;

  static const _thin = [0xFF28343F, 0xFF96AABA, 0xFFE2ECF2, 0xFF60728A, 0xFF28343F];
  static const _thick = [0xFF28343F, 0xFF96AABA, 0xFFC4D2DC, 0xFFE2ECF2, 0xFF96AABA, 0xFF60728A, 0xFF28343F];

  /// The hub: a 7×7 pixel disc, as the half-width of each row.
  static const _disc = [1, 2, 3, 3, 3, 2, 1];

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..isAntiAlias = false;
    void px(double x, double y, double w, double h, int color) =>
        canvas.drawRect(Rect.fromLTWH(x * k, y * k, w * k, h * k), p..color = Color(color));
    final cols = pose.near > 1.13 ? _thick : _thin;
    final cx = _leverPivot.dx, cy = _leverPivot.dy;
    final top = math.min(cy, pose.endY), bottom = math.max(cy, pose.endY);
    final left = cx - (cols.length - 1) / 2;
    for (var i = 0; i < cols.length; i++) {
      px(left + i, top, 1, math.max(bottom - top, 1), cols[i]);
    }
    for (var r = 0; r < _disc.length; r++) {
      final h = _disc[r];
      px(cx - h, cy - 3 + r, h * 2 + 1, 1, 0xFF3A1614);
      if (r > 0 && r < _disc.length - 1) px(cx - h + 1, cy - 3 + r, h * 2 - 1, 1, 0xFF7A2F2A);
    }
    px(cx - 1, cy - 2, 2, 1, 0xFFA8524A); // a glint on the hub
  }

  @override
  bool shouldRepaint(_LeverPainter old) => old.pose.endY != pose.endY || old.pose.near != pose.near || old.k != k;
}

/// One reel: the symbols on a white strip, moving in whole art pixels.
/// Symbols are 24×26 art pixels, one to a 28-pixel cell.
class _Reel extends StatelessWidget {
  const _Reel({required this.pos, required this.k});
  final double pos;
  final double k;

  static const _cell = 28.0, _symW = 24.0, _symH = 26.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final w = box.maxWidth / k, h = box.maxHeight / k; // in art pixels
      final mid = ((h - _cell) / 2).roundToDouble();
      final base = pos.floor();
      final n = _symbols.length;
      final x = ((w - _symW) / 2).floorToDouble();
      return ClipRect(
        child: ColoredBox(
          color: const Color(0xFFF6F1E4),
          child: Stack(
            children: [
              for (var i = base - 2; i <= base + 2; i++)
                Positioned(
                  left: x * k,
                  top: (mid + ((i - pos) * _cell).roundToDouble() + 1) * k,
                  width: _symW * k,
                  height: _symH * k,
                  child: Image.asset(
                    _symbols[i % n],
                    filterQuality: FilterQuality.none,
                    fit: BoxFit.fill,
                    gaplessPlayback: true,
                  ),
                ),
              // The drum's curve, as two flat bands of shade top and bottom.
              for (final (y, hh, c) in [
                (0.0, 3.0, 0x66000000),
                (3.0, 4.0, 0x2A000000),
                (h - 7, 4.0, 0x2A000000),
                (h - 3, 3.0, 0x66000000),
              ])
                Positioned(left: 0, right: 0, top: y * k, height: hh * k, child: ColoredBox(color: Color(c))),
            ],
          ),
        ),
      );
    },
  );
}

class _ResultCard extends StatelessWidget {
  const _ResultCard({required this.result});
  final SlotResult result;

  @override
  Widget build(BuildContext context) {
    final lang = langOf(context);
    final item = result.item;
    final color = prizeColors[result.prize]!;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.85, end: 1),
      duration: const Duration(milliseconds: 380),
      curve: Curves.elasticOut,
      builder: (context, s, child) => Transform.scale(scale: s, child: child),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Color.alphaBlend(color.withValues(alpha: 0.14), Colors.white),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color, width: 2),
        ),
        child: Row(
          children: [
            Image.asset(_symbols[result.prize.index], width: 48, filterQuality: FilterQuality.none),
            const SizedBox(width: 10),
            Expanded(
              child: item == null
                  ? PixelText(
                      _gotPoints.of(lang).replaceAll('{n}', '${result.points}'),
                      size: 16,
                      bold: true,
                      color: const Color(0xFF1C1E24),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        PixelText(
                          '${_gotItem.of(lang)}  ${prizeNames[result.prize]!.of(lang).split('（').first.split(' (').first}',
                          size: 14,
                          bold: true,
                          color: color,
                        ),
                        const SizedBox(height: 2),
                        PixelText(item.name.of(lang), size: 18, bold: true, maxLines: 2, color: const Color(0xFF1C1E24)),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// What an AUTO run has won so far: a count for each prize, the coins that
/// came back, and the names of the items.
class _AutoCard extends StatelessWidget {
  const _AutoCard({required this.done, required this.tally, required this.items, required this.coinsBack});
  final int done;
  final Map<SlotPrize, int> tally;
  final List<SlotResult> items;
  final int coinsBack;

  @override
  Widget build(BuildContext context) {
    final lang = langOf(context);
    const ink = Color(0xFF1C1E24);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF6F1E4),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _neon, width: 2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PixelText(_autoTitle.of(lang).replaceAll('{n}', '$done'), size: 15, bold: true, color: ink),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 6,
            children: [
              for (final p in SlotPrize.values)
                if ((tally[p] ?? 0) > 0)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Image.asset(_symbols[p.index], width: 24, filterQuality: FilterQuality.none),
                      const SizedBox(width: 4),
                      PixelText('×${tally[p]}', size: 15, bold: true, color: ink),
                    ],
                  ),
            ],
          ),
          if (coinsBack > 0) ...[
            const SizedBox(height: 6),
            PixelText(_autoCoins.of(lang).replaceAll('{n}', '$coinsBack'), size: 13, color: ink),
          ],
          for (final r in items.reversed.take(8))
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: PixelText(
                '・${r.item!.name.of(lang)}',
                size: 13,
                bold: true,
                color: Color.lerp(prizeColors[r.prize], ink, 0.35),
                maxLines: 1,
              ),
            ),
          if (items.length > 8)
            PixelText('… +${items.length - 8}', size: 12, color: ink),
        ],
      ),
    );
  }
}

/// A lever let go: it shoots back, swings a little past the top and settles.
class _SpringBack extends Curve {
  const _SpringBack();

  @override
  double transformInternal(double t) => 1 - math.exp(-6 * t) * math.cos(t * 3 * math.pi);
}
