import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/services.dart';
import 'data/my_catalog.dart';
import 'features/settings/app_city.dart';
import 'features/settings/app_language.dart';
import 'features/settings/app_look.dart';
import 'features/settings/font_licenses.dart';
import 'platform/purchases.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  registerFontLicenses();
  await AppLanguage.load();
  await AppCity.load();
  await AppLook.load();
  unawaited(_initPurchases());
  runApp(const TsugiwaApp());
}

Future<void> _initPurchases() async {
  try {
    final catalog = await MyCatalog.load();
    final consumables = {for (final p in catalog.packs) p.id};
    final nonConsumables = {
      for (final i in catalog.items)
        if (i.priceYen != null) i.id,
    };
    final store = StorePurchases();
    Services.purchases = store;
    await store.init(
      consumables: consumables,
      nonConsumables: nonConsumables,
      onDeliver: (productId) async {
        if (!Services.my.loaded) await Services.my.load(catalog: catalog);
        final pack = catalog.packs.where((p) => p.id == productId).firstOrNull;
        if (pack != null) {
          await Services.my.addCoins(pack.coins);
          return true;
        }
        final item = catalog.items.where((i) => i.id == productId).firstOrNull;
        if (item != null) {
          final alreadyOwned = Services.my.owns(item.id);
          await Services.my.grant(item.id);
          return !alreadyOwned;
        }
        return false;
      },
      onRevoke: (productId) async {
        if (!Services.my.loaded) await Services.my.load(catalog: catalog);
        await Services.my.revoke(productId);
      },
    );
  } catch (_) {
    // Store billing unavailable on this device/environment.
  }
}
