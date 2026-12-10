import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/localized_text.dart';
import '../../core/pixel/pixel_ui.dart';
import '../../core/services.dart';
import '../../data/station_slot.dart';
import 'my_room_screen.dart' show CoinIcon;

/// 駅スロット: three LED reels like a departure board. Points (coins earned
/// by riding; they cannot be bought) go in, train goods come out. The
/// chances and the pity are on the screen, as the rules say.

const slotOnlyHint = LocalizedText({
  'ja': 'このアイテムはお金で買うか、乗ってためたコインで回す「駅スロット」で当たります',
  'ko': '이 아이템은 현금으로 사거나, 타서 모은 코인으로 돌리는 「역 슬롯」에서 나와요',
  'en': 'Buy this with money, or win it in the Station Slot with coins you earned riding',
});
const slotOpenLabel = LocalizedText({'ja': '駅スロットへ', 'ko': '역 슬롯 가기', 'en': 'Go to the Station Slot'});
const _title = LocalizedText({'ja': '駅スロット', 'ko': '역 슬롯', 'en': 'Station Slot'});
const _bannerSub = LocalizedText({
  'ja': '乗ってためたコインで鉄道グッズが当たる',
  'ko': '타서 모은 코인으로 철도 굿즈 뽑기',
  'en': 'Win train goods with the coins you earned',
});
const _spinLabel = LocalizedText({'ja': '{n}コインで回す', 'ko': '{n}코인으로 돌리기', 'en': 'Spin for {n} coins'});
const _short = LocalizedText({'ja': 'あと{n}コイン', 'ko': '{n}코인 부족', 'en': '{n} more coins'});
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
const _oddsTitle = LocalizedText({'ja': '出る確率', 'ko': '나오는 확률', 'en': 'Chances'});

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

/// The symbols on the reels.
const _symbols = ['🚃', '🚄', '🎫', '🔔', '⭐', '🚉'];

Future<void> openStationSlot(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  backgroundColor: PixelColors.card,
  shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
  builder: (_) => const StationSlotSheet(),
);

/// The way in, on the MY screen.
class StationSlotBanner extends StatelessWidget {
  const StationSlotBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final lang = langOf(context);
    return PixelButton(
      expand: true,
      color: const Color(0xFF1C1E24),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      onPressed: () => openStationSlot(context),
      child: Row(
        children: [
          const PixelText('🎰', size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PixelText(_title.of(lang), size: 16, bold: true, color: const Color(0xFFFFC83D)),
                PixelText(_bannerSub.of(lang), size: 12, color: const Color(0xFFD7D9DE), maxLines: 1),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded, color: Color(0xFFD7D9DE)),
        ],
      ),
    );
  }
}

class StationSlotSheet extends StatefulWidget {
  const StationSlotSheet({super.key});

  @override
  State<StationSlotSheet> createState() => _StationSlotSheetState();
}

class _StationSlotSheetState extends State<StationSlotSheet> {
  final _random = math.Random();
  var _reels = ['🚃', '🎫', '🚉'];
  Timer? _timer;
  bool _spinning = false;
  SlotResult? _result;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _spin() async {
    final store = Services.my;
    final result = await store.spinSlot(random: _random);
    if (result == null || !mounted) return;
    setState(() {
      _spinning = true;
      _result = null;
    });
    // Roll for a moment, then stop the reels one by one.
    var ticks = 0;
    _timer = Timer.periodic(const Duration(milliseconds: 70), (t) {
      ticks++;
      final stopped = ticks ~/ 8; // reels stopped so far
      setState(() {
        _reels = [
          for (var i = 0; i < 3; i++) i < stopped ? _final(result)[i] : _symbols[_random.nextInt(_symbols.length)],
        ];
      });
      if (stopped >= 3) {
        t.cancel();
        setState(() {
          _spinning = false;
          _result = result;
        });
      }
    });
  }

  /// Three of a kind for a graded item, two for small goods, none for points.
  List<String> _final(SlotResult r) => switch (r.prize) {
    SlotPrize.rare => ['⭐', '⭐', '⭐'],
    SlotPrize.premier => ['🚄', '🚄', '🚄'],
    SlotPrize.normal => ['🔔', '🔔', '🔔'],
    SlotPrize.basic => ['🚃', '🚃', '🚃'],
    SlotPrize.small => ['🎫', '🎫', '🚉'],
    SlotPrize.points => ['🚃', '🎫', '🔔'],
  };

  @override
  Widget build(BuildContext context) {
    final lang = langOf(context);
    final store = Services.my;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final enough = store.coins >= StationSlot.cost;
        final r = _result;
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: PixelText('🎰 ${_title.of(lang)}', size: 24)),
                    const CoinIcon(size: 20),
                    const SizedBox(width: 6),
                    PixelText('${store.coins}', size: 18, bold: true),
                  ],
                ),
                const SizedBox(height: 14),
                // The reels: an LED board.
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF14161B),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFF3A3F4A), width: 3),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      for (final s in _reels)
                        Container(
                          width: 64,
                          height: 64,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: const Color(0xFF22262E),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(s, style: const TextStyle(fontSize: 34)),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                if (r != null && !_spinning) _ResultCard(result: r),
                const SizedBox(height: 6),
                PixelButton(
                  expand: true,
                  color: enough && !_spinning ? const Color(0xFFE5486A) : PixelColors.soft,
                  onPressed: enough && !_spinning ? _spin : null,
                  child: PixelText(
                    enough
                        ? _spinLabel.of(lang).replaceAll('{n}', '${StationSlot.cost}')
                        : _short.of(lang).replaceAll('{n}', '${StationSlot.cost - store.coins}'),
                    size: 18,
                    bold: true,
                    color: enough && !_spinning ? PixelColors.card : PixelColors.muted,
                  ),
                ),
                const SizedBox(height: 8),
                PixelText(
                  _pity.of(lang).replaceAll('{n}', '${store.slotToPity}'),
                  size: 13,
                  color: const Color(0xFFB36B00),
                  align: TextAlign.center,
                ),
                const SizedBox(height: 16),
                PixelText(_oddsTitle.of(lang), size: 15, bold: true),
                const SizedBox(height: 6),
                for (final e in StationSlot.odds.entries)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      children: [
                        Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(color: prizeColors[e.key], shape: BoxShape.circle),
                        ),
                        const SizedBox(width: 8),
                        Expanded(child: PixelText(prizeNames[e.key]!.of(lang), size: 13)),
                        PixelText('${e.value}%', size: 13, bold: true),
                      ],
                    ),
                  ),
                const SizedBox(height: 10),
                PixelText(_rules.of(lang), size: 12, color: PixelColors.muted),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ResultCard extends StatelessWidget {
  const _ResultCard({required this.result});
  final SlotResult result;

  @override
  Widget build(BuildContext context) {
    final lang = langOf(context);
    final item = result.item;
    final color = prizeColors[result.prize]!;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color, width: 2),
      ),
      child: item == null
          ? PixelText(
              _gotPoints.of(lang).replaceAll('{n}', '${result.points}'),
              size: 16,
              bold: true,
              align: TextAlign.center,
            )
          : Column(
              children: [
                PixelText(
                  '${_gotItem.of(lang)}  ${prizeNames[result.prize]!.of(lang).split('（').first.split(' (').first}',
                  size: 14,
                  bold: true,
                  color: color,
                ),
                const SizedBox(height: 4),
                PixelText(item.name.of(lang), size: 20, bold: true, align: TextAlign.center),
              ],
            ),
    );
  }
}
