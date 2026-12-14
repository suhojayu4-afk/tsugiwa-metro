import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tsugiwa_metro/core/services.dart';
import 'package:tsugiwa_metro/data/my_catalog.dart';
import 'package:tsugiwa_metro/data/my_store.dart';
import 'package:tsugiwa_metro/features/my_room/my_room_screen.dart';
import 'package:tsugiwa_metro/features/settings/settings_screen.dart';
import 'package:tsugiwa_metro/l10n/app_localizations.dart';
import 'package:tsugiwa_metro/platform/purchases.dart';

class _FakeIap implements InAppPurchase {
  _FakeIap({this.storeAvailable = true, this.products = const []});

  final bool storeAvailable;
  final List<ProductDetails> products;
  final controller = StreamController<List<PurchaseDetails>>.broadcast();
  final List<String> completed = [];
  final List<String> boughtNonConsumables = [];
  final List<String> boughtConsumables = [];
  void Function(PurchaseParam param)? onBuyNonConsumable;
  void Function(PurchaseParam param)? onBuyConsumable;
  void Function()? onRestore;

  @override
  Stream<List<PurchaseDetails>> get purchaseStream => controller.stream;

  @override
  Future<bool> isAvailable() async => storeAvailable;

  @override
  Future<ProductDetailsResponse> queryProductDetails(Set<String> identifiers) async {
    final found = products.where((p) => identifiers.contains(p.id)).toList();
    final foundIds = found.map((p) => p.id).toSet();
    return ProductDetailsResponse(
      productDetails: found,
      notFoundIDs: identifiers.difference(foundIds).toList(),
    );
  }

  @override
  Future<bool> buyNonConsumable({required PurchaseParam purchaseParam}) async {
    boughtNonConsumables.add(purchaseParam.productDetails.id);
    onBuyNonConsumable?.call(purchaseParam);
    return true;
  }

  @override
  Future<bool> buyConsumable({required PurchaseParam purchaseParam, bool autoConsume = true}) async {
    boughtConsumables.add(purchaseParam.productDetails.id);
    onBuyConsumable?.call(purchaseParam);
    return true;
  }

  @override
  Future<void> completePurchase(PurchaseDetails purchase) async {
    completed.add(purchase.productID);
  }

  @override
  Future<void> restorePurchases({String? applicationUserName}) async {
    onRestore?.call();
  }

  @override
  Future<String> countryCode() async => 'JP';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  Future<void> close() => controller.close();
}

ProductDetails _pd(String id, String price, double raw) => ProductDetails(
  id: id,
  title: id,
  description: id,
  price: price,
  rawPrice: raw,
  currencyCode: 'KRW',
);

PurchaseDetails _tx(String productId, PurchaseStatus status, {String? purchaseID, bool pendingComplete = true}) =>
    PurchaseDetails(
      purchaseID: purchaseID ?? 'tx_$productId',
      productID: productId,
      verificationData: PurchaseVerificationData(
        localVerificationData: '',
        serverVerificationData: '',
        source: 'test',
      ),
      transactionDate: '1700000000000',
      status: status,
    )..pendingCompletePurchase = pendingComplete;

void main() {
  late MyCatalog catalog;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    catalog = MyCatalog.fromJson(
      jsonDecode(File('assets/my/catalog.json').readAsStringSync()) as Map<String, dynamic>,
    );
    Services.my = MyStore();
    Services.purchases = const NotReadyPurchases();
  });

  test('StorePurchases loads localized prices, buys non-consumable, handles cancel & restore', () async {
    final store = MyStore();
    await store.load(catalog: catalog);

    final iap = _FakeIap(
      products: [
        _pd('scene.tokyo', '₩3,300', 3300),
        _pd('train.ryusei', '₩11,000', 11000),
      ],
    );
    final purchases = StorePurchases(
      client: iap,
      restoreSettle: const Duration(milliseconds: 30),
      restoreMaxWait: const Duration(milliseconds: 200),
    );
    addTearDown(() async {
      purchases.dispose();
      await iap.close();
    });

    await purchases.init(
      consumables: const {},
      nonConsumables: const {'scene.tokyo', 'train.ryusei', 'scene.missing'},
      onDeliver: (id) async {
        final already = store.owns(id);
        await store.grant(id);
        return !already;
      },
    );

    expect(purchases.available, isTrue);
    expect(purchases.priceOf('scene.tokyo'), '₩3,300');
    expect(purchases.canBuy('scene.tokyo'), isTrue);
    expect(purchases.canBuy('scene.missing'), isFalse);

    // Non-consumable buy: pending -> purchased delivers item & completes transaction.
    iap.onBuyNonConsumable = (param) {
      iap.controller.add([_tx(param.productDetails.id, PurchaseStatus.pending, pendingComplete: false)]);
      Future<void>.delayed(const Duration(milliseconds: 10), () {
        iap.controller.add([_tx(param.productDetails.id, PurchaseStatus.purchased)]);
      });
    };
    expect(await purchases.buy('scene.tokyo'), PurchaseOutcome.purchased);
    expect(store.owns('scene.tokyo'), isTrue);
    expect(iap.completed, contains('scene.tokyo'));

    // Cancelled buy does not grant item and still completes StoreKit/Play pending state.
    iap.onBuyNonConsumable = (param) {
      iap.controller.add([_tx(param.productDetails.id, PurchaseStatus.canceled)]);
    };
    expect(await purchases.buy('train.ryusei'), PurchaseOutcome.cancelled);
    expect(store.owns('train.ryusei'), isFalse);
    expect(iap.completed, contains('train.ryusei'));

    // Restore brings back previously bought non-consumable items (counts only newly restored).
    iap.onRestore = () {
      iap.controller.add([
        _tx('scene.tokyo', PurchaseStatus.restored), // already owned
        _tx('train.ryusei', PurchaseStatus.restored), // newly restored
      ]);
    };
    final restored = await purchases.restore();
    expect(restored.status, RestoreStatus.ok);
    expect(restored.count, 1);
    expect(store.owns('train.ryusei'), isTrue);
  });

  test('StorePurchases deduplicates consumable transaction IDs across retries', () async {
    final iap = _FakeIap(products: [_pd('coins.1500', '₩1,500', 1500)]);
    var credits = 0;
    final purchases = StorePurchases(client: iap);
    addTearDown(() async {
      purchases.dispose();
      await iap.close();
    });

    await purchases.init(
      consumables: const {'coins.1500'},
      nonConsumables: const {},
      onDeliver: (_) async {
        credits++;
        return true;
      },
    );

    iap.onBuyConsumable = (_) {
      // Simulate the same transaction ID emitted twice.
      iap.controller.add([_tx('coins.1500', PurchaseStatus.purchased, purchaseID: 'dup_tx_1')]);
    };
    expect(await purchases.buy('coins.1500'), PurchaseOutcome.purchased);
    iap.controller.add([_tx('coins.1500', PurchaseStatus.purchased, purchaseID: 'dup_tx_1')]);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(credits, 1);
  });

  test('StorePurchases degrades cleanly when store billing is unavailable', () async {
    final iap = _FakeIap(storeAvailable: false);
    final purchases = StorePurchases(client: iap);
    addTearDown(() async {
      purchases.dispose();
      await iap.close();
    });

    await purchases.init(
      consumables: const {},
      nonConsumables: const {'scene.tokyo'},
      onDeliver: (_) async => true,
    );

    expect(purchases.available, isFalse);
    expect(purchases.canBuy('scene.tokyo'), isFalse);
    expect(await purchases.buy('scene.tokyo'), PurchaseOutcome.notAvailable);
    expect((await purchases.restore()).status, RestoreStatus.notAvailable);
  });

  test('every priceYen catalog item uses a valid Google Play & App Store product ID', () {
    final validId = RegExp(r'^[a-z][a-z0-9_.]*$');
    final paid = catalog.items.where((i) => i.priceYen != null).toList();
    expect(paid.length, 25);
    for (final item in paid) {
      expect(validId.hasMatch(item.id), isTrue, reason: item.id);
    }
  });

  testWidgets('SettingsScreen shows Restore Purchases row when store is available', (tester) async {
    final fake = _WidgetFakePurchases();
    Services.purchases = fake;
    addTearDown(() => Services.purchases = const NotReadyPurchases());

    await tester.pumpWidget(
      const MaterialApp(
        locale: Locale('ko'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
        home: SettingsScreen(),
      ),
    );
    await tester.pumpAndSettle();

    final restoreRow = find.byKey(const ValueKey('settings.restore'));
    await tester.ensureVisible(restoreRow);
    expect(restoreRow, findsOneWidget);
    expect(find.text(restorePurchasesLabel.of('ko')), findsOneWidget);

    await tester.tap(restoreRow);
    await tester.pumpAndSettle();
    expect(fake.restoreCalls, 1);
    expect(find.text('구매 내역 2건을 복원했어요'), findsOneWidget);
  });
}

class _WidgetFakePurchases implements Purchases {
  final _updates = ValueNotifier<int>(0);
  int restoreCalls = 0;

  @override
  ValueListenable<int> get updates => _updates;

  @override
  bool get available => true;

  @override
  String? priceOf(String productId) => '₩3,300';

  @override
  bool canBuy(String productId) => true;

  @override
  Future<PurchaseOutcome> buy(String productId) async => PurchaseOutcome.purchased;

  @override
  Future<RestoreOutcome> restore() async {
    restoreCalls++;
    return const RestoreOutcome(RestoreStatus.ok, 2);
  }

  @override
  Future<void> init({
    required Set<String> consumables,
    required Set<String> nonConsumables,
    required Future<bool> Function(String productId) onDeliver,
    Future<void> Function(String productId)? onRevoke,
  }) async {}

  @override
  void dispose() => _updates.dispose();
}
