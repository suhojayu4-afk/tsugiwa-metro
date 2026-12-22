import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/localized_text.dart';
import '../../core/pixel/pixel_scene.dart';
import '../../core/pixel/pixel_ui.dart';
import '../../core/services.dart';
import '../../data/models/city.dart';
import '../../data/my_catalog.dart';
import '../../data/my_store.dart';
import '../../l10n/app_localizations.dart';
import '../../platform/purchases.dart';
import '../album/album_screen.dart';
import '../settings/app_city.dart';
import '../settings/settings_screen.dart';
import 'plate_editor.dart';
import 'share_card.dart';
import 'stamp_book_screen.dart';
import 'station_plate.dart';
import 'station_slot_sheet.dart';
import 'train_dex_screen.dart';

const _green = Color(0xFF2E9447);
const _gold = Color(0xFFF2B33D);

/// Train colour in MY when no train colour is equipped (Yamanote green).
const myDefaultLine = Color(0xFF80C241);

/// Badge on seasonal items (期間限定).
const _limitedLabel = LocalizedText({'ja': '期間限定', 'ko': '기간 한정', 'en': 'Limited'});

/// Shop grade badges: name and colour.
const _tierLabel = {
  ItemTier.basic: LocalizedText({'ja': 'ベーシック', 'ko': '베이직', 'en': 'Basic'}),
  ItemTier.normal: LocalizedText({'ja': 'ノーマル', 'ko': '노말', 'en': 'Normal'}),
  ItemTier.premier: LocalizedText({'ja': 'プレミア', 'ko': '프리미어', 'en': 'Premier'}),
  ItemTier.rare: LocalizedText({'ja': 'レア', 'ko': '레어', 'en': 'Rare'}),
};
const _tierColor = {
  ItemTier.basic: Color(0xFF6B8E5A),
  ItemTier.normal: Color(0xFF3F7FD0),
  ItemTier.premier: Color(0xFF8A4FC8),
  ItemTier.rare: Color(0xFFD9A21B),
};

/// The items the shop shows: seasonal items only in their season, unless
/// already owned. [jst] is the Japan date.
List<MyItem> shopItems(Iterable<MyItem> items, bool Function(String id) owns, DateTime jst) => [
  for (final i in items)
    if (i.onSale(jst) || owns(i.id)) i,
];

/// Station name for an unlock condition like `line:tokyo.ginza`.
String unlockLineName(CityData city, String? unlock, String lang) {
  final id = unlock?.startsWith('line:') == true ? unlock!.substring(5) : null;
  final line = id == null ? null : city.lines.where((l) => l.id == id).firstOrNull;
  return line?.name.of(lang) ?? '';
}

/// MY駅: decorate the station shown at the top of のりば. Pick the station
/// scene, the train colour, roof and platform decorations and effects;
/// buy them with coins earned by riding (or, later, with money).
class MyRoomScreen extends StatefulWidget {
  const MyRoomScreen({super.key, required this.city});
  final CityData city;

  @override
  State<MyRoomScreen> createState() => MyRoomScreenState();
}

class MyRoomScreenState extends State<MyRoomScreen> {
  /// From のりば: show [itemId]'s tab and open its purchase sheet (or just
  /// equip it when it is already owned).
  Future<void> openItem(String itemId) async {
    if (!_store.loaded) await _store.load();
    final cat = _store.catalog;
    if (cat == null || !mounted) return;
    final item = cat.items.where((i) => i.id == itemId).firstOrNull;
    if (item == null) return;
    setState(() => _tab = item.slot);
    await _tapItem(item);
  }

  /// From the coin chip on のりば.
  Future<void> openCoinShop() => _openCoinShop();

  MyStore get _store => Services.my;
  MySlot _tab = MySlot.scene;

  /// The city whose station scenes are listed (the 駅 tab is sorted by
  /// city); null = the city the app is showing. [seasonCity] = the seasonal
  /// scenes, which belong to no city.
  String? _sceneCity;
  static const seasonCity = 'season';

  /// The city a scene belongs to: its station's, the season's for the
  /// limited ones, Tokyo for the first station.
  static String cityOfScene(MyItem item) =>
      item.station?.split('.').first ?? (item.season != null ? seasonCity : 'tokyo');

  @override
  void initState() {
    super.initState();
    _store.addListener(_changed);
    if (!_store.loaded) _store.load();
  }

  @override
  void dispose() {
    _store.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _tapItem(MyItem item) async {
    // Melodies: hear it first (even on silent: the user asked for it).
    if (item.slot == MySlot.melody) {
      item.sound == null ? Services.melody.stop() : Services.melody.play(item.sound!, force: true);
    }
    if (_store.owns(item.id)) {
      // Sticker packs are not worn: owning them is enough.
      if (item.slot != MySlot.sticker) await _store.equip(item.id);
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      // As tall as it needs (not capped at 9/16 of the screen), and it
      // scrolls: on a small phone the buy button was pushed off the bottom.
      isScrollControlled: true,
      backgroundColor: PixelColors.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (_) => _BuySheet(item: item, city: widget.city, onCoinShop: _openCoinShop),
    );
  }

  PlateData _plate(String lang) {
    final scene = _store.sceneItem;
    // Another city's default picture is shown (Osaka …): its name, not an inactive Tokyo scene's.
    final own = _store.cityScene.isNotEmpty && !_store.hasActiveEquippedScene;
    return PlateData.of(_store, fallbackName: own ? widget.city.name.of(lang) : scene?.name.of(lang) ?? '');
  }

  Future<void> _sheet(Widget child, {bool drag = true}) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    enableDrag: drag,
    isScrollControlled: true,
    backgroundColor: PixelColors.card,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    builder: (_) => child,
  );

  /// Which widget to add: 'my' (MY駅), 'board' (地下鉄案内) or 'next' (つぎの電車).
  Future<String?> _chooseWidget(AppLocalizations t) => showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    backgroundColor: PixelColors.card,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PixelText(t.widgetChoose, size: 18),
            const SizedBox(height: 12),
            for (final (kind, icon, title, desc) in [
              ('my', Icons.photo_rounded, t.widgetKindMy, t.widgetKindMyDesc),
              ('board', Icons.departure_board_rounded, t.widgetKindBoard, t.widgetKindBoardDesc),
              ('next', Icons.timer_rounded, t.widgetKindNext, t.widgetKindNextDesc),
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Material(
                  color: const Color(0xFFEFF7F1),
                  borderRadius: BorderRadius.circular(12),
                  child: ListTile(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    leading: Icon(icon, color: _green),
                    title: PixelText(title, size: 17),
                    subtitle: PixelText(desc, size: 12, color: PixelColors.caption),
                    onTap: () => Navigator.pop(context, kind),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );

  void _editPlate(String lang) => _sheet(PlateEditor(fallbackName: _store.sceneItem?.name.of(lang) ?? ''));

  Future<void> _openCoinShop() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: PixelColors.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (_) => const _CoinShop(),
    );
  }

  Future<void> _enterInvite(AppLocalizations t) async {
    // No controller: one disposed here would still be in use while the dialog fades out.
    var typed = '';
    final code = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(t.myInviteEnter),
        content: TextField(
          onChanged: (v) => typed = v,
          autofocus: true,
          maxLength: 6,
          textCapitalization: TextCapitalization.characters,
          decoration: InputDecoration(hintText: t.myInviteField),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(context, typed), child: Text(t.myInviteUse))],
      ),
    );
    if (code == null || code.trim().isEmpty || !mounted) return;
    final result = await _store.useInvite(code);
    if (!mounted) return;
    final text = switch (result) {
      InviteResult.ok => t.myInviteOk(MyStore.inviteCoins),
      InviteResult.own => t.myInviteOwn,
      InviteResult.used => t.myInviteUsed,
      InviteResult.invalid => t.myInviteInvalid,
    };
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final lang = langOf(context);
    final cat = _store.catalog;
    if (cat == null) return const SizedBox.shrink();
    final rules = cat.rules;
    final tabs = {
      MySlot.scene: t.myTabScene,
      MySlot.plate: t.myTabPlate,
      MySlot.train: t.myTabTrain,
      MySlot.mark: t.myTabMark,
      MySlot.roof: t.myTabRoof,
      MySlot.sky: t.myTabSky,
      MySlot.platform: t.myTabPlatform,
      MySlot.effect: t.myTabEffect,
      MySlot.melody: t.myTabMelody,
      MySlot.sticker: t.shareStickers,
    };
    final jst = DateTime.now().toUtc().add(const Duration(hours: 9));
    final scenes = shopItems(cat.inSlot(MySlot.scene), _store.owns, jst);
    // Cities that have scenes, in the app's order, the seasonal ones last.
    final sceneCities = [
      for (final c in [...AppCity.choices, seasonCity])
        if (scenes.any((i) => cityOfScene(i) == c)) c,
    ];
    final sceneCity = sceneCities.contains(_sceneCity)
        ? _sceneCity!
        : sceneCities.contains(widget.city.id)
        ? widget.city.id
        : sceneCities.firstOrNull ?? 'tokyo';
    final items = _tab == MySlot.scene
        ? [
            for (final i in scenes)
              if (cityOfScene(i) == sceneCity) i,
          ]
        : shopItems(cat.inSlot(_tab), _store.owns, jst);
    // In a city with its own picture, only that city's station scenes show.
    final elsewhere =
        _tab == MySlot.scene && _store.cityScene.isNotEmpty && sceneCity != widget.city.id && sceneCity != seasonCity;
    Widget chip(String label, bool on, VoidCallback onTap, {bool small = false}) => Padding(
      padding: const EdgeInsets.only(right: 8),
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: EdgeInsets.symmetric(horizontal: small ? 12 : 16, vertical: small ? 6 : 8),
          decoration: BoxDecoration(
            color: on ? (small ? PixelColors.ink : _green) : PixelColors.card,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: on ? (small ? PixelColors.ink : _green) : PixelColors.line),
          ),
          child: PixelText(label, size: small ? 14 : 16, color: on ? PixelColors.card : PixelColors.ink),
        ),
      ),
    );
    final bar = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            children: [for (final e in tabs.entries) chip(e.value, _tab == e.key, () => setState(() => _tab = e.key))],
          ),
        ),
        if (_tab == MySlot.scene) ...[
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              children: [
                for (final c in sceneCities)
                  chip(
                    c == seasonCity ? t.mySceneSeason : (AppCity.names[c]?.of(lang) ?? c),
                    c == sceneCity,
                    () => setState(() => _sceneCity = c),
                    small: true,
                  ),
              ],
            ),
          ),
        ],
      ],
    );
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              Row(
                children: [
                  Expanded(child: PixelText(t.myTitle, size: 30)),
                  const SettingsGearButton(),
                  const SizedBox(width: 4),
                  _CoinChip(coins: _store.coins, onTap: _openCoinShop, test: _store.unlimited),
                ],
              ),
              const SizedBox(height: 14),
              // The same picture as the top of のりば, with everything equipped.
              MyStationView(
                look: _store.look,
                plate: _plate(lang),
                lineColor: myDefaultLine,
                onTap: () => _editPlate(lang),
              ),
              const SizedBox(height: 10),
              const StationSlotBanner(),
              const SizedBox(height: 10),
              // Four doors: the stamps (and the seal book inside), the trains
              // seen, the postcards, and sharing. The name plate is edited by
              // tapping the picture; the widget sits with the coin lines below.
              Row(
                children: [
                  Expanded(
                    child: _ActionChip(
                      icon: Icons.approval_rounded,
                      label: t.stampOpen,
                      onTap: () =>
                          Navigator.of(context)
                              .push(MaterialPageRoute<void>(builder: (_) => StampBookScreen(city: widget.city))),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _ActionChip(
                      icon: Icons.train_rounded,
                      label: trainDexTitle.of(lang),
                      onTap: () =>
                          Navigator.of(context)
                              .push(MaterialPageRoute<void>(builder: (_) => TrainDexScreen(city: widget.city))),
                    ),
                  ),
                  const SizedBox(width: 8),
                  // 旅のアルバム: a picture postcard from every station got off at.
                  Expanded(
                    child: _ActionChip(
                      icon: Icons.local_post_office_rounded,
                      label: albumTitle.of(lang),
                      onTap: () =>
                          Navigator.of(context)
                              .push(MaterialPageRoute<void>(builder: (_) => AlbumScreen(city: widget.city))),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _ActionChip(
                      icon: Icons.ios_share_rounded,
                      label: t.shareOpen,
                      onTap: () =>
                          // Stickers are dragged on the card: the sheet itself must not follow the finger.
                          _sheet(
                            ShareCardSheet(city: widget.city, plate: _plate(lang), lineColor: myDefaultLine),
                            drag: false,
                          ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              PixelText(
                t.myEarnRules(rules.perTrip, rules.firstVisit, rules.firstTripOfDay),
                size: 12,
                color: PixelColors.caption,
              ),
              if (_store.starterLeft > 0)
                PixelText(
                  t.myStarterRule(_store.starterLeft, rules.starterBonus),
                  size: 12,
                  color: const Color(0xFFB7791F),
                ),
              const SizedBox(height: 4),
              // A home-screen widget (Android; iPhone later).
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: Size.zero,
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: Icon(Icons.widgets_rounded, size: 16, color: PixelColors.ink),
                  label: PixelText(t.widgetAdd, size: 12, color: PixelColors.ink),
                  onPressed: () async {
                    // iPhone: apps cannot add a widget themselves; say how.
                    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
                      await showDialog<void>(
                        context: context,
                        builder: (_) => AlertDialog(
                          title: Text(t.widgetAdd),
                          content: Text(_widgetHowToIos.of(lang)),
                          actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
                        ),
                      );
                      return;
                    }
                    final kind = await _chooseWidget(t);
                    if (kind == null || !context.mounted) return;
                    if (await Services.homeWidget.requestPin(kind: kind) || !context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t.widgetManual)));
                  },
                ),
              ),
              // A friend's invite code (from their share card): coins, once.
              if (!_store.inviteUsed)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    style: TextButton.styleFrom(padding: EdgeInsets.zero, visualDensity: VisualDensity.compact),
                    onPressed: () => _enterInvite(t),
                    icon: const Icon(Icons.card_giftcard_rounded, size: 16, color: _green),
                    label: Text(
                      '${t.myInviteEnter} (+${MyStore.inviteCoins})',
                      style: TextStyle(fontSize: 12, color: PixelColors.ink),
                    ),
                  ),
                ),
              const SizedBox(height: 6),
            ]),
          ),
        ),
        // The tabs stay at the top while the items scroll under them.
        PinnedHeaderSliver(
          child: Container(color: PixelColors.background, padding: const EdgeInsets.symmetric(vertical: 8), child: bar),
        ),
        if (elsewhere)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            sliver: SliverToBoxAdapter(
              child: PixelText(
                t.mySceneElsewhere(AppCity.names[sceneCity]?.of(lang) ?? sceneCity),
                size: 12,
                color: PixelColors.caption,
              ),
            ),
          ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
          sliver: SliverGrid(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              mainAxisExtent:
                  (MediaQuery.sizeOf(context).width - 50) / 4 + 28 + 3.75 * MediaQuery.textScalerOf(context).scale(15),
            ),
            delegate: SliverChildListDelegate([
              for (final item in items)
                _ItemCard(
                  item: item,
                  owned: _store.owns(item.id),
                  equipped: _store.isEquipped(item.id),
                  onTap: () => _tapItem(item),
                ),
            ]),
          ),
        ),
      ],
    );
  }
}

class _CoinChip extends StatelessWidget {
  const _CoinChip({required this.coins, required this.onTap, this.test = false});
  final int coins;

  /// A test build with endless coins: marked, so it is never shipped unnoticed.
  final bool test;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.fromLTRB(8, 6, 6, 6),
      decoration: BoxDecoration(
        color: PixelColors.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: PixelColors.line),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CoinIcon(size: 22),
          const SizedBox(width: 8),
          if (test) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              color: const Color(0xFFD8402C),
              child: PixelText('TEST', size: 12, bold: true, color: PixelColors.card),
            ),
            const SizedBox(width: 6),
          ],
          PixelText('$coins', size: 20, bold: true),
          const SizedBox(width: 8),
          // The + promises a shop: only while coins can be bought.
          if (Services.purchases.available && (Services.my.catalog?.packs.isNotEmpty ?? false))
            Container(
              width: 24,
              height: 24,
              decoration: const BoxDecoration(color: _green, shape: BoxShape.circle),
              child: Icon(Icons.add, size: 18, color: PixelColors.card),
            ),
        ],
      ),
    ),
  );
}

/// Gold coin used wherever coins are shown.
class CoinIcon extends StatelessWidget {
  const CoinIcon({super.key, this.size = 16});
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: _gold,
      shape: BoxShape.circle,
      border: Border.all(color: const Color(0xFFC88A1E), width: size / 10),
    ),
    alignment: Alignment.center,
    child: Text(
      'C',
      style: TextStyle(fontSize: size * 0.55, fontWeight: FontWeight.w900, color: PixelColors.card, height: 1),
    ),
  );
}

/// Small rounded button under the preview.
class _ActionChip extends StatelessWidget {
  const _ActionChip({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    child: Container(
      height: 58,
      decoration: BoxDecoration(
        color: PixelColors.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: PixelColors.line),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 20, color: _green),
          const SizedBox(height: 3),
          // A long name (旅のアルバム, large text) shrinks to fit; it is not cut.
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                style: TextStyle(fontSize: 12, color: PixelColors.ink, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _ItemCard extends StatelessWidget {
  const _ItemCard({required this.item, required this.owned, required this.equipped, required this.onTap});
  final MyItem item;
  final bool owned;
  final bool equipped;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final lang = langOf(context);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: PixelColors.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: equipped ? _green : PixelColors.line, width: equipped ? 2.5 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _Thumb(item: item),
                  if (item.season != null)
                    Positioned(
                      left: 6,
                      top: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE5486A),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: PixelText(_limitedLabel.of(lang), size: 11, bold: true, color: PixelColors.card),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    height: MediaQuery.textScalerOf(context).scale(15) * 2.5 + 2,
                    child: PixelText(item.name.of(lang), size: 15, maxLines: 2),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (item.tier case final tier?)
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Padding(
                              padding: const EdgeInsets.only(right: 4),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: _tierColor[tier],
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: PixelText(
                                    _tierLabel[tier]!.of(lang),
                                    size: 11,
                                    bold: true,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (equipped)
                        PixelText(t.myEquipped, size: 12, color: _green)
                      else if (owned)
                        PixelText(item.free ? t.myFree : t.myOwned, size: 12, color: PixelColors.caption)
                      else if (item.unlock != null) ...[
                        Icon(Icons.lock_rounded, size: 14, color: PixelColors.muted),
                        const SizedBox(width: 2),
                        PixelText(t.myLocked, size: 12, color: PixelColors.caption),
                      ] else ...[
                        const CoinIcon(),
                        const SizedBox(width: 4),
                        PixelText('${item.price}', size: 15, bold: true),
                      ],
                    ],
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

/// Small picture for an item: the scene itself, the train in its colour,
/// or an icon for decorations.
class _Thumb extends StatelessWidget {
  const _Thumb({required this.item});
  final MyItem item;

  @override
  Widget build(BuildContext context) {
    switch (item.slot) {
      case MySlot.scene:
        // By day: the evening pictures are all the same pink at a glance.
        final path = item.images[DayPart.day] ?? item.images[DayPart.evening] ?? 'assets/art/scene_day.webp';
        return Image.asset(path, fit: BoxFit.cover, filterQuality: FilterQuality.none);
      case MySlot.plate:
        return ColoredBox(
          color: PixelColors.background,
          child: Center(
            child: LedSign(
              text: item.name.of(langOf(context)),
              colors: (item.plate ?? PlateStyle.basic).colors,
              width: 130,
            ),
          ),
        );
      case MySlot.train:
        return ColoredBox(
          color: PixelColors.background,
          child: Center(
            child: SideTrain(color: item.color ?? const Color(0xFF80C241), art: item.art, scale: 2),
          ),
        );
      case MySlot.sticker:
        // The pack's stickers, two by two.
        return ColoredBox(
          color: const Color(0xFFFFF4E6),
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: GridView.count(
              crossAxisCount: 2,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 2,
              crossAxisSpacing: 2,
              children: [
                for (final s in item.stickers.take(4))
                  Image.asset('assets/art/stickers/$s.png', filterQuality: FilterQuality.none),
              ],
            ),
          ),
        );
      case MySlot.mark || MySlot.sky when item.sprite != null:
        // The picture itself, enlarged.
        return ColoredBox(
          color: item.slot == MySlot.sky ? const Color(0xFF8CC4F4) : PixelColors.background,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Image.asset(item.sprite!, fit: BoxFit.contain, filterQuality: FilterQuality.none),
          ),
        );
      default:
        final icon = switch (item.id) {
          'roof.lanterns' => Icons.light_rounded,
          'roof.garland' => Icons.auto_awesome_rounded,
          'roof.tsurushi' => Icons.style_rounded,
          'roof.furin' => Icons.notifications_none_rounded,
          'roof.fuji' => Icons.local_florist_rounded,
          'roof.bunting' => Icons.flag_rounded,
          'roof.teru' => Icons.wb_cloudy_rounded,
          'platform.vending' => Icons.local_drink_rounded,
          'platform.bench' => Icons.chair_alt_rounded,
          'platform.bins' => Icons.delete_outline_rounded,
          'platform.umbrella' => Icons.umbrella_rounded,
          'platform.planter' => Icons.yard_rounded,
          'platform.phone' => Icons.phone_in_talk_rounded,
          'platform.board' => Icons.sticky_note_2_rounded,
          'platform.clock' => Icons.schedule_rounded,
          'platform.catbed' => Icons.pets_rounded,
          'platform.kiosk' => Icons.storefront_rounded,
          'platform.soba' => Icons.ramen_dining_rounded,
          'platform.kadomatsu' => Icons.grass_rounded,
          'platform.koinobori' => Icons.set_meal_rounded,
          'platform.tanabata' => Icons.star_rounded,
          'platform.pumpkin' => Icons.emoji_nature_rounded,
          'platform.xmastree' => Icons.park_rounded,
          'effect.petals' => Icons.filter_vintage_rounded,
          'effect.fireflies' => Icons.flare_rounded,
          'effect.bubbles' => Icons.bubble_chart_rounded,
          'effect.leaves' => Icons.eco_rounded,
          'effect.snow' => Icons.ac_unit_rounded,
          'effect.confetti' => Icons.celebration_rounded,
          'effect.dandelion' => Icons.spa_rounded,
          'effect.butterflies' => Icons.flutter_dash_rounded,
          'effect.dragonflies' => Icons.pest_control_rounded,
          'effect.planes' => Icons.send_rounded,
          'effect.meteors' => Icons.star_half_rounded,
          'effect.skylanterns' => Icons.emoji_objects_rounded,
          'melody.off' => Icons.music_off_rounded,
          _ when item.slot == MySlot.melody => Icons.music_note_rounded,
          _ => Icons.block_rounded,
        };
        return ColoredBox(
          color: PixelColors.background,
          child: Icon(icon, size: 40, color: item.price == 0 ? PixelColors.muted : const Color(0xFFE0513F)),
        );
    }
  }
}

/// The side-view pixel train with its stripe in [color].
class SideTrain extends StatelessWidget {
  const SideTrain({super.key, required this.color, this.art, this.scale = 2});
  final Color color;
  final double scale;

  /// A train with its own pictures (side_base / side_stripe in this folder).
  final String? art;

  @override
  Widget build(BuildContext context) {
    final (w, h) = art == null ? (56.0, 20.0) : (61.0, 18.0);
    Widget img(String a) =>
        Image.asset(a, width: w * scale, height: h * scale, fit: BoxFit.fill, filterQuality: FilterQuality.none);
    return Stack(
      children: [
        img(art == null ? 'assets/art/train_side_base.webp' : '$art/side_base.webp'),
        ColorFiltered(
          colorFilter: ColorFilter.mode(color, BlendMode.modulate),
          child: img(art == null ? 'assets/art/train_side_stripe.webp' : '$art/side_stripe.webp'),
        ),
      ],
    );
  }
}

class _BuySheet extends StatefulWidget {
  const _BuySheet({required this.item, required this.city, required this.onCoinShop});
  final MyItem item;
  final CityData city;
  final VoidCallback onCoinShop;

  @override
  State<_BuySheet> createState() => _BuySheetState();
}

class _BuySheetState extends State<_BuySheet> {
  bool _busy = false;

  Future<void> _done(String lang, AppLocalizations t) async {
    await Services.my.equip(widget.item.id);
    if (!mounted) return;
    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(t.myGot(widget.item.name.of(lang))), duration: const Duration(seconds: 2)),
    );
  }

  Future<void> _buyWithMoney(String lang, AppLocalizations t) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final r = await Services.purchases.buy(widget.item.id);
      if (!mounted) return;
      switch (r) {
        case PurchaseOutcome.purchased:
          await Services.my.grant(widget.item.id);
          await _done(lang, t);
        case PurchaseOutcome.pending:
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_iapPending.of(lang))));
        case PurchaseOutcome.cancelled:
          break;
        case PurchaseOutcome.error:
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_iapError.of(lang))));
        case PurchaseOutcome.notAvailable:
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t.myIapNotReady)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final lang = langOf(context);
    final store = Services.my;
    final item = widget.item;
    final missing = item.unlock != null ? 0 : item.price - store.coins;

    return ValueListenableBuilder<int>(
      valueListenable: Services.purchases.updates,
      builder: (context, _, _) {
        final storePrice = item.priceYen == null ? null : Services.purchases.priceOf(item.id);
        final canBuyMoney = Services.purchases.available && storePrice != null;
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PixelText(item.name.of(lang), size: 26),
                const SizedBox(height: 12),
                SizedBox(
                  height: 140,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: _Thumb(item: item),
                  ),
                ),
                const SizedBox(height: 16),
                if (item.unlock != null)
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(color: const Color(0xFFFFF4D6), borderRadius: BorderRadius.circular(14)),
                    child: Row(
                      children: [
                        const Icon(Icons.approval_rounded, color: Color(0xFFE2A61E)),
                        const SizedBox(width: 10),
                        Expanded(
                          child: PixelText(t.myUnlockHint(unlockLineName(widget.city, item.unlock, lang)), size: 15),
                        ),
                      ],
                    ),
                  ),
                // Small coin-only goods can also be won in the 駅スロット
                // (items sold for money never come out of it).
                if (item.tier == null && item.priceYen == null && item.price > 0 && item.unlock == null && !store.owns(item.id)) ...[
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(color: const Color(0xFFFFF4D6), borderRadius: BorderRadius.circular(14)),
                    child: Row(
                      children: [
                        const Icon(Icons.casino_rounded, color: Color(0xFFE2A61E)),
                        const SizedBox(width: 10),
                        Expanded(child: PixelText(slotOnlyHint.of(lang), size: 14, maxLines: 3)),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () {
                            Navigator.pop(context);
                            openStationSlot(context);
                          },
                    child: Text(
                      slotOpenLabel.of(lang),
                      style: const TextStyle(color: _green, fontWeight: FontWeight.w700),
                    ),
                  ),
                  const SizedBox(height: 4),
                ],
                if (item.price > 0 && item.unlock == null)
                  _BigButton(
                    color: missing > 0 ? PixelColors.soft : _green,
                    onTap: missing > 0 || _busy
                        ? null
                        : () async {
                            if (await store.buyWithCoins(item.id) == BuyResult.ok) await _done(lang, t);
                          },
                    child: PixelText(
                      missing > 0 ? t.myNotEnough(missing) : t.myBuyCoins(item.price),
                      size: 18,
                      color: missing > 0 ? PixelColors.muted : PixelColors.card,
                    ),
                  ),
                if (canBuyMoney) ...[
                  const SizedBox(height: 10),
                  _BigButton(
                    key: ValueKey('buy.money.${item.id}'),
                    color: PixelColors.ink,
                    onTap: _busy ? null : () => _buyWithMoney(lang, t),
                    child: _busy
                        ? SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(strokeWidth: 2.5, color: PixelColors.card),
                          )
                        : PixelText(_buyPriceLabel(lang, storePrice), size: 18, color: PixelColors.card),
                  ),
                ],
                if (missing > 0) ...[
                  const SizedBox(height: 10),
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () {
                            Navigator.pop(context);
                            widget.onCoinShop();
                          },
                    child: Text(
                      Services.purchases.available && (store.catalog?.packs.isNotEmpty ?? false)
                          ? t.myCoinShop
                          : _coinHowTo.of(lang),
                      style: const TextStyle(color: _green, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _CoinShop extends StatefulWidget {
  const _CoinShop();

  @override
  State<_CoinShop> createState() => _CoinShopState();
}

class _CoinShopState extends State<_CoinShop> {
  String? _buyingId;
  bool _restoring = false;

  Future<void> _buyPack(CoinPack pack, String lang, AppLocalizations t) async {
    if (_buyingId != null || _restoring) return;
    setState(() => _buyingId = pack.id);
    try {
      final r = await Services.purchases.buy(pack.id);
      if (!mounted) return;
      switch (r) {
        case PurchaseOutcome.purchased:
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(t.myCoinsEarned(pack.coins)), duration: const Duration(seconds: 2)),
          );
        case PurchaseOutcome.pending:
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_iapPending.of(lang))));
        case PurchaseOutcome.cancelled:
          break;
        case PurchaseOutcome.error:
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_iapError.of(lang))));
        case PurchaseOutcome.notAvailable:
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t.myIapNotReady)));
      }
    } finally {
      if (mounted) setState(() => _buyingId = null);
    }
  }

  Future<void> _restore(String lang) async {
    if (_buyingId != null || _restoring) return;
    setState(() => _restoring = true);
    try {
      final result = await Services.purchases.restore();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(restoreMessage(lang, result))));
    } finally {
      if (mounted) setState(() => _restoring = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final lang = langOf(context);
    final store = Services.my;
    return ValueListenableBuilder<int>(
      valueListenable: Services.purchases.updates,
      builder: (context, _, _) {
        final packs = [
          for (final p in store.catalog?.packs ?? const <CoinPack>[])
            if (Services.purchases.canBuy(p.id)) p,
        ];
        // No money purchases active in this build/store: explain how coins are earned.
        if (!Services.purchases.available || packs.isEmpty) {
          final rules = store.catalog?.rules;
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PixelText(_coinHowTo.of(lang), size: 24),
                  const SizedBox(height: 12),
                  if (rules != null) ...[
                    PixelText(t.myEarnRules(rules.perTrip, rules.firstVisit, rules.firstTripOfDay), size: 15),
                    if (store.starterLeft > 0)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: PixelText(
                          t.myStarterRule(store.starterLeft, rules.starterBonus),
                          size: 15,
                          color: const Color(0xFFB36B00),
                        ),
                      ),
                  ],
                  const SizedBox(height: 6),
                  PixelText('${t.myInviteEnter} +${MyStore.inviteCoins}', size: 15),
                  if (Services.purchases.available) ...[
                    const SizedBox(height: 12),
                    TextButton(
                      key: const ValueKey('coin.restore'),
                      onPressed: _restoring ? null : () => _restore(lang),
                      child: Text(
                        _restoring ? _iapRestoring.of(lang) : restorePurchasesLabel.of(lang),
                        style: const TextStyle(color: _green, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        }
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PixelText(t.myCoinShop, size: 24),
                const SizedBox(height: 12),
                for (final p in packs)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _BigButton(
                      key: ValueKey('coin.pack.${p.id}'),
                      color: PixelColors.background,
                      onTap: _buyingId != null || _restoring ? null : () => _buyPack(p, lang, t),
                      child: Row(
                        children: [
                          const SizedBox(width: 14),
                          const CoinIcon(size: 22),
                          const SizedBox(width: 10),
                          PixelText('${p.coins}', size: 20, bold: true),
                          const Spacer(),
                          if (_buyingId == p.id)
                            SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2, color: PixelColors.ink),
                            )
                          else
                            PixelText(Services.purchases.priceOf(p.id)!, size: 18),
                          const SizedBox(width: 14),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 4),
                PixelText(_iapCoinNote.of(lang), size: 12, color: PixelColors.caption),
                const SizedBox(height: 4),
                TextButton(
                  key: const ValueKey('coin.restore'),
                  onPressed: _buyingId != null || _restoring ? null : () => _restore(lang),
                  child: Text(
                    _restoring ? _iapRestoring.of(lang) : restorePurchasesLabel.of(lang),
                    style: const TextStyle(color: _green, fontWeight: FontWeight.w700),
                  ),
                ),
                if (kDebugMode) ...[
                  const SizedBox(height: 4),
                  TextButton(onPressed: () => store.addCoins(500), child: Text('${t.myTestCoins} (+500)')),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _BigButton extends StatelessWidget {
  const _BigButton({super.key, required this.color, required this.child, this.onTap});
  final Color color;
  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Container(
      height: 52,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(16)),
      child: child,
    ),
  );
}

String _buyPriceLabel(String lang, String price) => switch (lang) {
  'ko' => '$price로 사기',
  'en' => 'Buy for $price',
  _ => '$priceで買う',
};

const restorePurchasesLabel = LocalizedText({'ja': '購入を復元する', 'ko': '구매 복원', 'en': 'Restore purchases'});

const _iapRestoring = LocalizedText({'ja': '購入を復元しています…', 'ko': '구매 내역을 복원하는 중…', 'en': 'Restoring purchases…'});

const _iapPending = LocalizedText({
  'ja': 'お支払いの承認待ちです。完了すると自動で反映されます。',
  'ko': '결제 승인 대기 중이에요. 완료되면 자동으로 지급돼요.',
  'en': 'Payment is pending approval. Your item will unlock once confirmed.',
});

const _iapError = LocalizedText({
  'ja': 'お支払いを完了できませんでした。しばらくしてからお試しください。',
  'ko': '결제를 완료하지 못했어요. 잠시 후 다시 시도해 주세요.',
  'en': 'Could not complete the purchase. Please try again later.',
});

const _iapCoinNote = LocalizedText({
  'ja': 'お支払いはお使いのストアアカウントに請求されます。購入済みの駅・列車は「購入を復元する」から引き継げます。',
  'ko': '결제는 스토어 계정으로 청구돼요. 직접 구매한 역·열차는 「구매 복원」으로 되찾을 수 있어요.',
  'en': 'Charged to your store account. Purchased station scenes and trains can be restored anytime.',
});

String restoreMessage(String lang, RestoreOutcome outcome) => switch (outcome.status) {
  RestoreStatus.ok => switch (lang) {
    'ko' => '구매 내역 ${outcome.count}건을 복원했어요',
    'en' => 'Restored ${outcome.count} purchase(s)',
    _ => '${outcome.count}件の購入を復元しました',
  },
  RestoreStatus.none => switch (lang) {
    'ko' => '복원할 구매 내역이 없어요',
    'en' => 'No purchases to restore',
    _ => '復元できる購入はありません',
  },
  RestoreStatus.notAvailable || RestoreStatus.error => switch (lang) {
    'ko' => '복원하지 못했어요. 잠시 후 다시 시도해 주세요',
    'en' => 'Could not restore purchases. Please try again later',
    _ => '復元できませんでした。しばらくしてからお試しください',
  },
};

/// The coin sheet's title while coins cannot be bought.
const _coinHowTo = LocalizedText({'ja': 'コインのあつめかた', 'ko': '코인 모으는 법', 'en': 'How to get coins'});

/// iPhone: how to put one of the three widgets on the home screen.
const _widgetHowToIos = LocalizedText({
  'ja': '① ホーム画面の何もないところを長押し\n② 左上の「＋」（または「編集」→「ウィジェットを追加」）\n③「つぎは Metro」を選んで、MY駅・地下鉄案内・つぎの電車から好きなものを追加',
  'ko': '① 홈 화면의 빈 곳을 길게 누르기\n② 왼쪽 위 「＋」(또는 「편집」→「위젯 추가」)\n③ 「つぎは Metro」를 골라 MY駅·地下鉄案内·つぎの電車 중 원하는 위젯 추가',
  'en': '1. Touch and hold an empty spot on the Home Screen\n2. Tap “+” at the top left (or Edit → Add Widget)\n3. Choose “つぎは Metro” and add MY駅, 地下鉄案内 or つぎの電車',
});
