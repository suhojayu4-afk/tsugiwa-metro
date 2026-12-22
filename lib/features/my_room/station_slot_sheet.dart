import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/localized_text.dart';
import '../../core/pixel/pixel_ui.dart';
import '../../core/services.dart';
import '../../data/my_catalog.dart';
import '../../data/station_slot.dart';
import '../settings/app_look.dart';
import 'my_room_screen.dart' show CoinIcon;

/// 駅スロット: a slot machine standing on a station wall, three reels of train goods.
/// Tap the machine, the lever on its side goes down and the reels roll.
/// Coins (earned by riding; they cannot be bought) go in, small goods that
/// money cannot buy come out. The chances and the pity are on the screen, as the rules say.

const slotOnlyHint = LocalizedText({
  'ja': 'ためたコインで買えます。「駅スロット」（1回100コイン）で当たることも',
  'ko': '모은 코인으로 살 수 있어요. 「역 슬롯」(1회 100코인)에서 나올 수도 있어요',
  'en': 'Buy it with saved coins. It can also come out of the Station Slot (100 coins a go)',
});
const slotOpenLabel = LocalizedText({'ja': '駅スロットへ', 'ko': '역 슬롯 가기', 'en': 'Go to the Station Slot'});
const _title = LocalizedText({'ja': '駅スロット', 'ko': '역 슬롯', 'en': 'Station Slot'});
const _bannerSub = LocalizedText({
  'ja': '乗ってためたコインで駅の小物が当たる',
  'ko': '타서 모은 코인으로 역 소품 뽑기',
  'en': 'Win small station goods with the coins you earned',
});
const _tapHint = LocalizedText({
  'ja': 'スロットをタッチで回す・1回 {n}コイン',
  'ko': '터치로 돌리기 · {n}코인',
  'en': 'Tap to spin · {n} coins',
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
  'ja': 'あと{n}回で小物が確定',
  'ko': '{n}번 더 돌리면 소품 확정',
  'en': 'A small item guaranteed in {n} spins',
});
const _rules = LocalizedText({
  'ja': '・持っているものは出ません\n・景品はお金では買えない小物だけです\n・コインは乗車でのみたまり、お金では買えません',
  'ko': '・이미 가진 아이템은 나오지 않아요\n・상품은 돈으로 살 수 없는 소품뿐이에요\n・코인은 타야만 모이고, 돈으로는 살 수 없어요',
  'en': '・Never something you already own\n・Prizes are only small goods that money cannot buy\n・Coins come only from riding; they cannot be bought',
});
const _gotItem = LocalizedText({'ja': '当たり！', 'ko': '당첨!', 'en': 'You won!'});
const _gotPoints = LocalizedText({'ja': '{n}コイン もどってきた', 'ko': '{n}코인 돌려받았어요', 'en': '{n} coins back'});
const _coinLine = LocalizedText({'ja': '└ {n}コイン', 'ko': '└ {n}코인', 'en': '└ {n} coins'});
const _oddsTitle = LocalizedText({'ja': '景品と確率', 'ko': '상품과 당첨 확률', 'en': 'Prizes and odds'});

const prizeNames = {
  SlotPrize.rare: LocalizedText({'ja': 'レア', 'ko': '레어', 'en': 'Rare'}),
  SlotPrize.premier: LocalizedText({'ja': 'プレミア', 'ko': '프리미어', 'en': 'Premier'}),
  SlotPrize.normal: LocalizedText({'ja': 'ノーマル', 'ko': '노말', 'en': 'Normal'}),
  SlotPrize.basic: LocalizedText({'ja': 'ベーシック', 'ko': '베이직', 'en': 'Basic'}),
  SlotPrize.small: LocalizedText({'ja': '小物（装飾・メロディ）', 'ko': '소품 (장식·멜로디)', 'en': 'Small goods'}),
  SlotPrize.points: LocalizedText({'ja': 'コイン 10〜500', 'ko': '코인 10~500', 'en': '10–500 coins'}),
};
const prizeColors = {
  SlotPrize.rare: Color(0xFFD9A21B),
  SlotPrize.premier: Color(0xFF8A4FC8),
  SlotPrize.normal: Color(0xFF3F7FD0),
  SlotPrize.basic: Color(0xFF6B8E5A),
  SlotPrize.small: Color(0xFFE07B2A),
  SlotPrize.points: Color(0xFF8A8F98),
};

/// One reel picture per prize, in [SlotPrize] order: the trains they win
/// (Ryusei, Oni Express, Night Sleeper, easygoing railcar), ticket, coin.
const _prizeFiles = ['rare', 'premier', 'normal', 'basic', 'small', 'points'];
const _art = 'assets/art/slot3d';
final _symbols = [for (final n in _prizeFiles) '$_art/gpt_$n.png'];
const _scene = '$_art/bg.png';

/// The ticket-machine cabinet, painted as pixel art: [_idleFrames] pictures
/// of its lights going round, and [_leverFrames] of the lever from sprung
/// back (-0.25) to pulled down (1).
const _idleFrames = 12, _leverFrames = 20;
String _machineFrame(int i) => '$_art/gpt_machine_${i.toString().padLeft(2, '0')}.png';

/// A switch button drawn lit, over the machine (transparent elsewhere).
String _litButton(String name) => '$_art/gpt_${name}_on.png';
String _leverFrame(int i) => '$_art/gpt_lever_${i.toString().padLeft(2, '0')}.png';
const _icon = 'assets/art/slot/machine_icon.png';

/// The scene is 304×336; where things sit in it (from the model's camera).
const _artW = 304.0, _artH = 336.0;
const _windows = [Rect.fromLTWH(50, 99, 53, 82), Rect.fromLTWH(107, 99, 53, 82), Rect.fromLTWH(165, 99, 53, 82)];
const _tabs = [Rect.fromLTWH(64, 77, 24, 12), Rect.fromLTWH(122, 77, 24, 12), Rect.fromLTWH(179, 77, 24, 12)];
const _boardRect = Rect.fromLTWH(81, 27, 143, 34);
const _betRect = Rect.fromLTWH(32, 199, 56, 28);
const _spinRect = Rect.fromLTWH(93, 198, 80, 31);
const _skipRect = Rect.fromLTWH(179, 199, 55, 28);
const _pointsRect = Rect.fromLTWH(141, 276, 89, 23);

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
  // Pinned to the top, so the machine stays put when the result card below
  // it appears or grows (AUTO and SKIP stay under your finger).
  pageBuilder: (context, _, _) => SafeArea(
    child: Align(
      alignment: Alignment.topCenter,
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
                PixelText(_bannerSub.of(lang), size: 12, color: const Color(0xFFB8CDE4), maxLines: 3),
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
  late final AnimationController _idle = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400))
    ..repeat();

  /// Where each reel is, in symbols (fractional while rolling).
  final List<double> _pos = [];
  final List<double> _from = [];
  final List<double> _to = [];

  /// 0 = up, 1 = pulled all the way down; a little below 0 when it springs back.
  late final AnimationController _lever = AnimationController(vsync: this, lowerBound: -0.25, value: 0);

  /// The cabinet shakes: a small jolt when a reel stops, a big one on a win.
  late final AnimationController _shake = AnimationController(vsync: this, duration: const Duration(milliseconds: 320));
  double _shakeSize = 0;

  /// Shake the machine by [size] art pixels, with a buzz to go with it.
  void _jolt(double size) {
    // Reduce motion (system setting): the buzz stays, the cabinet keeps still.
    if (MediaQuery.disableAnimationsOf(context)) return;
    _shakeSize = size;
    _shake.forward(from: 0);
  }

  /// The buzz for a prize, sized to what it costs in the shop: a ¥1,100
  /// rare rumbles longest, a ¥320 basic gives a short double tap.
  Future<void> _winBuzz(SlotPrize prize) async {
    final (beats, gap) = switch (prize) {
      SlotPrize.rare => (9, 90),
      SlotPrize.premier => (6, 100),
      SlotPrize.normal => (4, 110),
      SlotPrize.basic => (2, 130),
      SlotPrize.small => (1, 0),
      SlotPrize.points => (0, 0),
    };
    for (var b = 0; b < beats; b++) {
      if (!mounted) return;
      if (prize == SlotPrize.small || prize == SlotPrize.basic) {
        if (AppLook.vibration.value) HapticFeedback.mediumImpact();
      } else {
        if (AppLook.vibration.value) HapticFeedback.heavyImpact();
      }
      await Future<void>.delayed(Duration(milliseconds: gap));
    }
  }

  /// How far the cabinet jumps for a prize (art pixels), by its price.
  static double _winShake(SlotPrize prize) => switch (prize) {
    SlotPrize.rare => 8,
    SlotPrize.premier => 6,
    SlotPrize.normal => 4,
    SlotPrize.basic => 2,
    SlotPrize.small => 2,
    SlotPrize.points => 0,
  };

  /// Reel ticks: a tiny click each time a symbol passes the middle line.
  final List<int> _lastTick = [0, 0, 0];
  int _tickAt = 0;
  bool _busy = false;
  SlotResult? _result;
  String? _board;

  @override
  void initState() {
    super.initState();
    for (var i = 0; i < 3; i++) {
      _pos.add(0); // At rest the reels show the top prize: three Ryusei.
      _from.add(0);
      _to.add(0);
    }
    _reels = [
      for (var i = 0; i < 3; i++)
        AnimationController(
          vsync: this,
          duration: Duration(milliseconds: 900 + i * 450),
        )..addListener(() => _roll(i)),
    ];
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _precacheLook();
  }

  /// Load the machine's pictures before they are needed (machine
  /// and lever frames, lit buttons, reel pictures), so nothing blinks in.
  void _precacheLook() {
    void pre(String a) => precacheImage(AssetImage(a), context);
    pre(_scene);
    for (var i = 0; i < _idleFrames; i++) {
      pre(_machineFrame(i));
    }
    for (var i = 0; i < _leverFrames; i++) {
      pre(_leverFrame(i));
    }
    pre(_litButton('auto'));
    pre(_litButton('skip'));
    _symbols.forEach(pre);
  }

  @override
  void dispose() {
    for (final c in _reels) {
      c.dispose();
    }
    if (_playingMusic) unawaited(Services.melody.stop());
    _idle.dispose();
    _lever.dispose();
    _shake.dispose();
    super.dispose();
  }

  static const _stopCurve = Cubic(0.15, 0.6, 0.25, 1.05);

  void _roll(int i) {
    final t = _stopCurve.transform(_reels[i].value);
    // No setState: only this reel repaints (it listens to its controller).
    _pos[i] = _from[i] + (_to[i] - _from[i]) * t;
    final cell = _pos[i].floor();
    if (cell != _lastTick[i]) {
      _lastTick[i] = cell;
      final now = DateTime.now().millisecondsSinceEpoch;
      if (!_auto && now - _tickAt > 60) {
        _tickAt = now;
        if (AppLook.vibration.value) HapticFeedback.selectionClick();
      }
    }
  }

  /// AUTO: one press spins up to this many times in a row.
  static const _autoMax = 100;
  bool _auto = false;
  int _autoDone = 0;
  int _autoSession = 0;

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
      if (AppLook.vibration.value) HapticFeedback.heavyImpact();
      return;
    }
    final session = ++_autoSession;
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
      // A stop and restart during the pause gives the new run its own tally.
      if (session != _autoSession) return;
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

  bool _playingMusic = false;
  void _music(String name) {
    if (!AppLook.music.value) return;
    _playingMusic = true;
    unawaited(Services.melody.play('assets/sounds/slot_$name.wav'));
  }

  Future<void> _pull() async {
    if (_busy) return;
    final store = Services.my;
    if (store.coins < StationSlot.cost) {
      if (AppLook.vibration.value) HapticFeedback.heavyImpact();
      return;
    }
    _busy = true;
    _music(_skip ? 'spin_skip' : (_auto ? 'spin_auto' : 'spin'));
    if (AppLook.vibration.value) HapticFeedback.mediumImpact();
    setState(() {
      _result = null;
      _board = _auto ? 'AUTO ${_autoDone + 1}' : 'GO!';
    });
    // Pull: the arm comes towards you and down, faster as it goes.
    final pulled = _lever.animateTo(1, duration: const Duration(milliseconds: 320), curve: Curves.easeInCubic);
    final result = await store.spinSlot(random: _random);
    await pulled;
    if (!mounted) return;
    if (AppLook.vibration.value) HapticFeedback.heavyImpact();
    await Future<void>.delayed(const Duration(milliseconds: 90));
    if (!mounted) return;
    // Let go: the spring throws it back up, a little past, and it settles.
    _lever.animateTo(0, duration: const Duration(milliseconds: 1150), curve: const _SpringBack());
    if (result == null) {
      if (_playingMusic) unawaited(Services.melody.stop());
      setState(() => _board = null);
      _busy = false;
      return;
    }
    // The reels show just what came out: three of the prize's picture.
    final faces = List.filled(3, result.prize.index);
    final n = _symbols.length;
    if (_skip) {
      setState(() {
        for (var i = 0; i < 3; i++) {
          _pos[i] = faces[i].toDouble();
        }
      });
      if (AppLook.vibration.value) HapticFeedback.mediumImpact();
      _jolt(2);
    } else {
      // Roll downwards a few turns and land on the faces, left reel first.
      // Each stop is a thunk; for an item the last reel turns a little longer.
      final stops = <Future<void>>[];
      for (var i = 0; i < 3; i++) {
        final start = _pos[i] % n;
        var end = faces[i].toDouble() - n * (3 + i);
        while (end > start - n * (3 + i)) {
          end -= n;
        }
        if (i == 2 && result.prize.graded && !_auto) end -= n * 2;
        _from[i] = start;
        _to[i] = end;
        _lastTick[i] = start.floor();
        // AUTO rolls quicker.
        _reels[i].duration = Duration(milliseconds: _auto ? 380 + i * 170 : 900 + i * 450);
        stops.add(
          _reels[i].forward(from: 0).then((_) {
            if (!mounted) return;
            if (AppLook.vibration.value) HapticFeedback.mediumImpact();
            _jolt(_auto ? 0 : 2);
          }),
        );
      }
      await Future.wait(stops);
      if (!mounted) return;
      setState(() {
        for (var i = 0; i < 3; i++) {
          _pos[i] = faces[i].toDouble();
        }
      });
    }
    if (result.prize != SlotPrize.points || result.points >= 300) _music('win');
    if (result.prize == SlotPrize.points && result.points >= 300) {
      // A big coin win shakes and rumbles like a premier (500) or normal (300).
      final like = result.points >= 500 ? SlotPrize.premier : SlotPrize.normal;
      _jolt(_winShake(like));
      unawaited(_winBuzz(like));
    } else if (result.prize != SlotPrize.points) {
      _jolt(_winShake(result.prize));
      // The big ones jolt again as the rumble goes on.
      if (result.prize == SlotPrize.rare || result.prize == SlotPrize.premier) {
        Future<void>.delayed(const Duration(milliseconds: 380), () {
          if (mounted) _jolt(_winShake(result.prize) - 2);
        });
      }
      unawaited(_winBuzz(result.prize));
    }
    setState(() {
      _result = result;
      _board = switch (result.prize) {
        SlotPrize.rare => 'JACKPOT!!',
        SlotPrize.premier => 'BIG WIN!',
        SlotPrize.normal => 'WIN!',
        SlotPrize.points when result.points >= 500 => '+${result.points}!!',
        SlotPrize.points when result.points >= 300 => 'BIG +${result.points}',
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
            boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 24, offset: Offset(0, 10))],
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 4, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: PixelText(_title.of(lang), size: 18, bold: true, color: const Color(0xFFBFE4FF)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    const CoinIcon(size: 18),
                    const SizedBox(width: 5),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 84),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: PixelText('${store.coins}', size: 15, bold: true, color: Colors.white),
                      ),
                    ),
                    IconButton(
                      tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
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
                        reels: _reels,
                        lever: _lever,
                        shake: _shake,
                        shakeSize: _shakeSize,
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
                              color: const Color(0xFFAFC6DF),
                              align: TextAlign.center,
                            ),
                            PixelText(
                              _autoHint.of(lang).replaceAll('{n}', '$_autoMax'),
                              size: 12,
                              color: const Color(0xFFAFC6DF),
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
                                  color: const Color(0xFFAFC6DF),
                                ),
                                label: PixelText(_oddsTitle.of(lang), size: 14, bold: true, color: _neon),
                              ),
                            ),
                            if (_showOdds) ...[
                              for (final e in StationSlot.odds.entries)
                                Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 2),
                                  child: Row(
                                    children: [
                                      for (var k = 0; k < 3; k++)
                                        Image.asset(
                                          _symbols[e.key.index],
                                          width: 24,
                                          filterQuality: FilterQuality.none,
                                        ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: PixelText(
                                          prizeNames[e.key]!.of(lang),
                                          size: 13,
                                          color: Color.lerp(prizeColors[e.key], Colors.white, 0.35),
                                          bold: true,
                                        ),
                                      ),
                                      PixelText(
                                        StationSlot.formatPercent(e.value),
                                        size: 13,
                                        bold: true,
                                        color: Colors.white,
                                      ),
                                    ],
                                  ),
                                ),
                              // The coins, amount by amount.
                              for (final c in StationSlot.pointOdds.entries)
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(84, 1, 0, 1),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: PixelText(
                                          _coinLine.of(lang).replaceAll('{n}', '${c.key}'),
                                          size: 12,
                                          color: const Color(0xFFB8C2CF),
                                        ),
                                      ),
                                      PixelText(
                                        StationSlot.formatPercent(c.value),
                                        size: 12,
                                        color: const Color(0xFFB8C2CF),
                                      ),
                                    ],
                                  ),
                                ),
                              const SizedBox(height: 8),
                              PixelText(_rules.of(lang), size: 12, color: const Color(0xFFAFC6DF)),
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
    required this.reels,
    required this.lever,
    required this.shake,
    required this.shakeSize,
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

  /// Each reel's spin; a reel rebuilds on its own while it turns.
  final List<Animation<double>> reels;
  final Animation<double> lever;

  /// The jolt: 0 → 1 over a third of a second, [shakeSize] art pixels at first.
  final Animation<double> shake;
  final double shakeSize;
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
  static Widget _block(Rect r, Color color) => Positioned.fromRect(
    rect: r,
    child: ColoredBox(color: color),
  );

  /// Sparkles around the machine, in art pixels: (x, y, phase offset).
  static const _sparkles = [(6.0, 150.0, 0.0), (288.0, 30.0, 0.33), (290.0, 160.0, 0.66), (6.0, 300.0, 0.5)];

  /// What is drawn on top of the model's own lights: the LED sign takes
  /// turns, the SPIN word blinks, sparkles pop. All in whole pixels.
  Widget _lights(Rect Function(Rect) at, double k) {
    final t = idle.value;
    final tick = DateTime.now().millisecondsSinceEpoch ~/ 400; // blink step
    final turn = DateTime.now().millisecondsSinceEpoch ~/ 1800; // sign turn
    final sign =
        board ??
        switch (turn % 3) {
          0 => 'METRO SLOT',
          1 => 'PUSH SPIN!',
          _ => '${StationSlot.cost}P/1PLAY',
        };
    final blink = attract && turn % 3 == 1 && tick.isOdd;
    return Stack(
      children: [
        if (!blink) _label(sign, at(_boardRect), const Color(0xFFBFE4FF), k, px: 22),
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
      _block(at(Rect.fromLTWH(x, y, 2, 2)), c),
      if (big) ...[_block(at(Rect.fromLTWH(x - 4, y, 10, 2)), c), _block(at(Rect.fromLTWH(x, y - 4, 2, 10)), c)],
    ];
  }

  /// A switch button (AUTO, SKIP): the button itself lights up when on, and
  /// under its name an LED chip says ON (green) or OFF (dark), so its state
  /// reads at a glance.
  /// Where a switch takes a tap: the button and the name plate under it
  /// (people press either), read out as a toggle by screen readers.
  static Widget _switchTap(String name, Rect r, bool on, VoidCallback onTap, Rect Function(Rect) at, double k) {
    final area = Rect.fromLTRB(r.left - 4, r.top - 4, r.right + 4, 264);
    return Positioned.fromRect(
      rect: at(area),
      child: Semantics(
        button: true,
        toggled: on,
        label: name,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            if (AppLook.vibration.value) HapticFeedback.selectionClick();
            onTap();
          },
        ),
      ),
    );
  }

  static List<Widget> _switch(String name, String lit, Rect r, bool on, Rect Function(Rect) at, double k) {
    // Like a ticket machine: the button says ON/OFF, a name plate under it
    // says what it is (the word in the pixel font is wider than the button).
    final plate = Rect.fromLTWH(((r.center.dx - 35) / 2).roundToDouble() * 2, 236, 70, 26);
    return [
      if (on)
        Positioned.fill(
          child: IgnorePointer(
            child: Image.asset(lit, filterQuality: FilterQuality.none, fit: BoxFit.fill, gaplessPlayback: true),
          ),
        ),
      _label(
        on ? 'ON' : 'OFF',
        at(Rect.fromLTWH(r.left, r.top + 2, r.width, 22)),
        on ? Colors.white : const Color(0xFF2A3A52),
        k,
        px: 22,
      ),
      IgnorePointer(
        child: Stack(
          children: [
            _block(at(plate), const Color(0xFF0B1220)),
            _block(at(plate.deflate(2)), on ? const Color(0xFF1FA84A) : const Color(0xFF1A2434)),
          ],
        ),
      ),
      _label(name, at(plate), on ? Colors.white : const Color(0xFF8FA0B6), k, px: 22),
    ];
  }

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'SPIN',
    child: GestureDetector(
      onTap: onSpin,
      // The whole machine is the spin button (the lever, SPIN, the reels).
      child: LayoutBuilder(
        builder: (context, box) {
          // Whole screen pixels per art pixel, so every art pixel is the same
          // size; the scene sits in the middle of the window.
          // The art is drawn in 2×2 blocks: each block is a whole number of
          // screen pixels, and the machine takes about 85% of the width.
          final dpr = MediaQuery.devicePixelRatioOf(context);
          final k = math.max(2, (box.maxWidth * 0.85 * dpr * 2 / _artW).floor()) / (2 * dpr);
          Rect at(Rect r) => Rect.fromLTWH(r.left * k, r.top * k, r.width * k, r.height * k);
          Widget frame(String asset) => Positioned.fill(
            child: Image.asset(asset, filterQuality: FilterQuality.none, fit: BoxFit.fill, gaplessPlayback: true),
          );
          final machine = Stack(
            clipBehavior: Clip.none,
            children: [
              // The cabinet: its bulbs chase and the neon breathes, quicker
              // while the reels turn.
              Positioned.fill(
                child: AnimatedBuilder(
                  animation: idle,
                  builder: (context, _) {
                    final steps = attract ? _idleFrames : _idleFrames * 3;
                    return Stack(children: [frame(_machineFrame((idle.value * steps).floor() % _idleFrames))]);
                  },
                ),
              ),
              for (var i = 0; i < 3; i++)
                Positioned.fromRect(
                  rect: at(_windows[i]),
                  child: AnimatedBuilder(
                    animation: reels[i],
                    builder: (context, _) => _Reel(pos: pos[i], k: k),
                  ),
                ),
              for (var i = 0; i < 3; i++) _label('${i + 1}', at(_tabs[i]), Colors.white, k),
              Positioned.fill(
                child: IgnorePointer(
                  child: AnimatedBuilder(animation: idle, builder: (context, _) => _lights(at, k)),
                ),
              ),
              _label('${coins}P', at(_pointsRect), const Color(0xFFBFF2FF), k, px: 22),
              // AUTO: its own tap; lit with an ON chip while it runs.
              _switchTap('AUTO', _betRect, auto, onAuto, at, k),
              ..._switch('AUTO', _litButton('auto'), _betRect, auto, at, k),
              _label('SPIN', at(_spinRect.shift(const Offset(0, -3))), const Color(0xFF3A1A00), k, px: 22),
              // The lever: one rendered picture for each step of the pull.
              Positioned.fill(
                child: IgnorePointer(
                  child: AnimatedBuilder(
                    animation: lever,
                    builder: (context, _) {
                      final i = ((lever.value + 0.25) / 1.25 * (_leverFrames - 1)).round().clamp(0, _leverFrames - 1);
                      return Stack(children: [frame(_leverFrame(i))]);
                    },
                  ),
                ),
              ),
              // SKIP: its own tap; lit with an ON chip when on.
              _switchTap('SKIP', _skipRect, skip, onSkip, at, k),
              ..._switch('SKIP', _litButton('skip'), _skipRect, skip, at, k),
            ],
          );
          return Center(
            child: SizedBox(
              width: _artW * k,
              height: _artH * k,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  frame(_scene),
                  // The whole cabinet dips as the lever reaches the bottom.
                  Positioned.fill(
                    child: AnimatedBuilder(
                      animation: Listenable.merge([lever, shake]),
                      child: machine,
                      builder: (context, child) {
                        final dip = ((lever.value - 0.55) / 0.45 * 2).clamp(0.0, 2.0).roundToDouble();
                        // The jolt, in whole 2-pixel blocks: left, right, fading.
                        final t = shake.value;
                        final wobble = t >= 1 ? 0.0 : shakeSize * (1 - t) * math.sin(t * math.pi * 7);
                        final dx = (wobble / 2).roundToDouble() * 2;
                        final dy = t >= 1 ? 0.0 : ((wobble.abs() / 2) / 2).roundToDouble() * 2;
                        return Transform.translate(offset: Offset(dx * k, (dip + dy) * k), child: child);
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );
}

/// One reel: the symbols on a white strip, moving in whole art pixels.
/// Symbols are 48×52 art pixels (drawn in 2×2 blocks), one to a 56-pixel
/// cell; they move in 2-pixel steps so the blocks stay whole.
class _Reel extends StatelessWidget {
  const _Reel({required this.pos, required this.k});
  final double pos;
  final double k;

  static const _cell = 56.0, _symW = 48.0, _symH = 52.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final w = box.maxWidth / k, h = box.maxHeight / k; // in art pixels
      final mid = (((h - _cell) / 2) / 2).roundToDouble() * 2;
      final base = pos.floor();
      final n = _symbols.length;
      final x = (((w - _symW) / 2) / 2).floorToDouble() * 2;
      return ClipRect(
        child: ColoredBox(
          color: const Color(0xFFF6F1E4),
          child: Stack(
            children: [
              for (var i = base - 2; i <= base + 2; i++)
                Positioned(
                  left: x * k,
                  top: (mid + ((i - pos) * _cell / 2).roundToDouble() * 2 + 2) * k,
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
                (0.0, 4.0, 0x66000000),
                (4.0, 4.0, 0x2A000000),
                (h - 8, 4.0, 0x2A000000),
                (h - 4, 4.0, 0x66000000),
              ])
                Positioned(
                  left: 0,
                  right: 0,
                  top: y * k,
                  height: hh * k,
                  child: ColoredBox(color: Color(c)),
                ),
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
            // What you won: its own picture when it has one.
            (item == null ? null : _itemPicture(item, 52)) ??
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
                        PixelText(
                          item.name.of(lang),
                          size: 18,
                          bold: true,
                          maxLines: 2,
                          color: const Color(0xFF1C1E24),
                        ),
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
          if (items.length > 8) PixelText('… +${items.length - 8}', size: 12, color: ink),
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

/// The item's own picture, [h] high: a train's face, or a station scene.
/// Null for things without one (decor, melodies…).
Widget? _itemPicture(MyItem item, double h) {
  final art = item.art;
  if (art != null) {
    Widget img(String a) => Image.asset(a, height: h, filterQuality: FilterQuality.none);
    return Stack(
      children: [
        img('$art/front_base_day.webp'),
        if (item.color case final c?)
          ColorFiltered(colorFilter: ColorFilter.mode(c, BlendMode.modulate), child: img('$art/front_stripe.webp'))
        else
          img('$art/front_stripe.webp'),
      ],
    );
  }
  if (item.images.isNotEmpty) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: Image.asset(
        item.images.values.first,
        height: h,
        width: h * 1.3,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.none,
      ),
    );
  }
  return null;
}
