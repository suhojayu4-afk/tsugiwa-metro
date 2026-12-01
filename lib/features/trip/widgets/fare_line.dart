import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/pixel/pixel_ui.dart';
import '../../../data/fares.dart';
import '../../../data/models/city.dart';
import '../../../l10n/app_localizations.dart';
import '../route_finder.dart';

/// One line under a route: about how much it costs to the destination (the
/// express fee too, when an express is on it) and whether IC cards work.
/// Nothing at all where the city has no fare tables yet.
class FareLine extends StatelessWidget {
  const FareLine({super.key, required this.city, required this.route, this.size = 13, this.boxed = false});
  final CityData city;
  final RouteResult route;
  final double size;

  /// In a card of its own (the trip screen).
  final bool boxed;

  @override
  Widget build(BuildContext context) => FutureBuilder<FareData?>(
    future: FareData.load(city.id),
    builder: (context, snap) {
      final f = snap.data?.estimate(route);
      if (f == null) return const SizedBox.shrink();
      final t = AppLocalizations.of(context);
      final yen = NumberFormat.decimalPattern('ja');
      final (icText, icColor) = switch (f.ic) {
        'yes' => (t.fareIcYes, const Color(0xFF3FA66B)),
        'no' => (t.fareIcNo, PixelColors.danger),
        _ => (t.fareIcPartly, PixelColors.muted),
      };
      final texts = [
        PixelText(
          f.expressYen > 0 ? t.fareWithExpress(yen.format(f.total), yen.format(f.yen)) : t.fareAbout(yen.format(f.yen)),
          size: size + 1,
        ),
        PixelText(icText, size: size, color: icColor),
      ];
      final icon = Icon(Icons.confirmation_number_outlined, size: size + 3, color: PixelColors.ink);
      final row = boxed
          // The icon beside the two lines, not above them.
          ? Row(
              children: [
                icon,
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: texts),
                ),
              ],
            )
          : Wrap(spacing: 8, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [icon, ...texts]);
      return boxed ? PixelBox(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10), child: row) : row;
    },
  );
}
