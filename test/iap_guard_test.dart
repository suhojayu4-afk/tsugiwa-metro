import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tsugiwa_metro/data/my_catalog.dart';
import 'package:tsugiwa_metro/data/my_store.dart';
import 'package:tsugiwa_metro/platform/play_signature.dart';
import 'package:tsugiwa_metro/platform/purchases.dart';

// A throwaway 2048-bit key made with openssl for this test only, and two
// purchases signed with it the way Google Play signs them (SHA1withRSA):
//   openssl dgst -sha1 -sign priv.pem data.json | base64
const _key =
    'MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAsqL9B5ZUYZnDAFCBgPUJ5rctT8bkU7ZnQa1PgtKYDoq9NHxbvAPLeYVQNpK31NYAJUBWYSUCZeL7pY2/y9/9Re8zfrbzA2gj0L4yfwRRJIpaKFHQM29yxcwNRwEbsby7/+h0phPLUsm+ISOhsGOLBuDiv8b+DwefYkkXr5YnPoj1vDGQiJivKSFY93fYfA6yfnAwzgSKw0o4uEQ4Zeya4oa+JiS7WyQgEv63metKxGln4Gk0ty/0C1fPb7fifvmeu5MwzVSdG+ZWMRcyjlzXLm5ysvJkLYYyrdyViQk5q8jMY+X3rV4ykcuCAjESXDLovvRKVR5oASf8I9Ug2kdVnwIDAQAB';
const _paid =
    '{"orderId":"GPA.1234-5678-9012-34567","packageName":"jp.tsugiwa.tsugiwa_metro","productId":"scene.tokyo","purchaseTime":1700000000000,"purchaseState":0,"purchaseToken":"tok","acknowledged":false}';
const _paidSig =
    'onMMf7zqfN8RaVgQA7H9m1U9TamYIs7rUDUDA0Zg+IodwTGV2+Vy1JJ+46MgsKmdB71e7oeaDJ3EFfK1Kcm7qccQegPc3NTZYBS95bGHCIHEhAbbn4r6vYyqYipus9WKB4/LAcEPSa8BQ5p7+XPTMbpAc/0IN4dlHJ1bPtq3zmwzeFI7aPOOnt38EEMb1U1ygYPjXy980JG1+jFPJN2nDV0OPObuSlQWYSl6zkArGOKY2X3CIZ+KlAjsiCyxnaBoOJleC0YeDu8+dFEVm4T2DRxq99w45bbUBrTrGwmKXWHIWXS+amojbFMZpDLRkO84tAZMZYvFxacsbMn9YNlsYQ==';
const _refunded =
    '{"orderId":"GPA.1234-5678-9012-34567","packageName":"jp.tsugiwa.tsugiwa_metro","productId":"scene.tokyo","purchaseTime":1700000000000,"purchaseState":2,"purchaseToken":"tok","acknowledged":false}';
const _refundedSig =
    'cjQF4evLYbdlSmHT+szwwa6dvftR9zOGj56OkHJpI58tmEJSuLAuf42pehqEkAXpNRSnj1UPJ8S/3/QtixM/b6yUZEcqqFoTJoDmyYXQbJOFy2OLcfHk2H/ugU68t85bCYEYpvKDP2gwynC2NaTPyXSGsJzM5yCJU2PBBB88oasNJXuGUVpVqMAZDNniGzYeNfyAMGMy8CL+7b4tqwmDv+m07A7jvsX8q7ptIxCO2Tf8Gr/qMzhTt/Nt9601wznnBItuaMf7DZeTxqL9eC5VwA8bH91rkm13FqlYplA4cIy5PJU+Fls3an1WBILcgejRc55DgH8PgHQcbW5L+D7M3A==';

class _FakeIap implements InAppPurchase {
  _FakeIap(this.products);

  final List<String> products;
  final controller = StreamController<List<PurchaseDetails>>.broadcast();
  final List<String> completed = [];
  int restoreCalls = 0;
  Future<void> Function()? onRestore;
  void Function(String id)? onBuy;

  @override
  Stream<List<PurchaseDetails>> get purchaseStream => controller.stream;

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<ProductDetailsResponse> queryProductDetails(Set<String> identifiers) async => ProductDetailsResponse(
    productDetails: [
      for (final id in products)
        if (identifiers.contains(id))
          ProductDetails(id: id, title: id, description: id, price: '¥320', rawPrice: 320, currencyCode: 'JPY'),
    ],
    notFoundIDs: const [],
  );

  @override
  Future<bool> buyNonConsumable({required PurchaseParam purchaseParam}) async {
    onBuy?.call(purchaseParam.productDetails.id);
    return true;
  }

  @override
  Future<void> completePurchase(PurchaseDetails purchase) async => completed.add(purchase.productID);

  @override
  Future<void> restorePurchases({String? applicationUserName}) async {
    restoreCalls++;
    await onRestore?.call();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

PurchaseDetails _tx(String id, PurchaseStatus status) => PurchaseDetails(
  purchaseID: 'tx_$id',
  productID: id,
  verificationData: PurchaseVerificationData(localVerificationData: '', serverVerificationData: '', source: 'test'),
  transactionDate: '1700000000000',
  status: status,
)..pendingCompletePurchase = true;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('Google Play signature', () {
    final play = PlaySignature.fromKey(_key)!;

    test('a purchase signed by the store passes', () {
      expect(play.signed(_paid, _paidSig), isTrue);
      expect(play.purchaseOk(signedData: _paid, signatureBase64: _paidSig, productId: 'scene.tokyo'), isTrue);
    });

    test('a changed purchase, a borrowed signature or none at all fails', () {
      expect(play.signed(_paid.replaceFirst('scene.tokyo', 'train.ryusei'), _paidSig), isFalse);
      expect(play.signed(_paid, _refundedSig), isFalse);
      expect(play.signed(_paid, ''), isFalse);
      expect(play.signed(_paid, 'not base64 !!'), isFalse);
    });

    test('signed, but for another item, another app or not paid: fails', () {
      expect(play.purchaseOk(signedData: _paid, signatureBase64: _paidSig, productId: 'train.ryusei'), isFalse);
      expect(
        play.purchaseOk(signedData: _paid, signatureBase64: _paidSig, productId: 'scene.tokyo', packageName: 'other.app'),
        isFalse,
      );
      expect(play.signed(_refunded, _refundedSig), isTrue);
      expect(play.purchaseOk(signedData: _refunded, signatureBase64: _refundedSig, productId: 'scene.tokyo'), isFalse);
    });

    test('text that is not a key gives no checker (so a wrong setting blocks nobody)', () {
      expect(PlaySignature.fromKey(''), isNull);
      expect(PlaySignature.fromKey('ここにライセンスキー'), isNull);
      expect(PlaySignature.fromKey(_key.substring(0, 80)), isNull);
    });
  });

  test('MyStore.revoke takes the item out of the room and off its slot', () async {
    final catalog = MyCatalog.fromJson(
      jsonDecode(File('assets/my/catalog.json').readAsStringSync()) as Map<String, dynamic>,
    );
    final store = MyStore();
    await store.load(catalog: catalog);
    final item = catalog.items.firstWhere((i) => i.priceYen != null);
    await store.grant(item.id);
    await store.equip(item.id);
    expect(store.isEquipped(item.id), isTrue);

    await store.revoke(item.id);
    expect(store.owns(item.id), isFalse);
    expect(store.equipped(item.slot), catalog.defaultFor(item.slot));

    final again = MyStore();
    await again.load(catalog: catalog);
    expect(again.owns(item.id), isFalse);
  });

  group('StorePurchases', () {
    late _FakeIap iap;
    late Set<String> owned; // what the app's room holds
    late List<String> revoked;

    setUp(() {
      iap = _FakeIap(['scene.tokyo', 'train.ryusei']);
      owned = {};
      revoked = [];
      addTearDown(iap.controller.close);
    });

    Future<StorePurchases> start({
      bool Function(PurchaseDetails)? verify,
      Future<Set<String>?> Function()? ownedQuery,
      DateTime Function()? now,
    }) async {
      final p = StorePurchases(
        client: iap,
        buyTimeout: const Duration(seconds: 2),
        restoreSettle: const Duration(milliseconds: 30),
        restoreMaxWait: const Duration(milliseconds: 300),
        verify: verify,
        ownedQuery: ownedQuery ?? () async => null,
        now: now ?? DateTime.now,
      );
      addTearDown(p.dispose);
      await p.init(
        consumables: const {},
        nonConsumables: const {'scene.tokyo', 'train.ryusei'},
        onDeliver: (id) async => owned.add(id),
        onRevoke: (id) async {
          owned.remove(id);
          revoked.add(id);
        },
      );
      return p;
    }

    Future<void> buy(StorePurchases p, String id) async {
      iap.onBuy = (id) => scheduleMicrotask(() => iap.controller.add([_tx(id, PurchaseStatus.purchased)]));
      expect(await p.buy(id), PurchaseOutcome.purchased);
    }

    test('a purchase the store did not sign gives nothing and stays open', () async {
      final p = await start(verify: (_) => false);
      iap.onBuy = (id) => scheduleMicrotask(() => iap.controller.add([_tx(id, PurchaseStatus.purchased)]));
      expect(await p.buy('scene.tokyo'), PurchaseOutcome.error);
      expect(owned, isEmpty);
      expect(iap.completed, isEmpty);
    });

    test('restore waits for the store (a slow sign-in sheet is not "nothing to restore")', () async {
      final p = await start();
      iap.onRestore = () async {
        await Future<void>.delayed(const Duration(milliseconds: 150)); // far longer than restoreSettle
        iap.controller.add([_tx('scene.tokyo', PurchaseStatus.restored)]);
      };
      final r = await p.restore();
      expect(r.status, RestoreStatus.ok);
      expect(r.count, 1);
      expect(owned, {'scene.tokyo'});
    });

    test('on Android the bought items are asked for at start, without a tap', () async {
      await start();
      expect(iap.restoreCalls, 1);
    });

    test('a refunded item is taken back only after the store left it out for two days', () async {
      await buy(await start(), 'scene.tokyo');
      await buy(await start(), 'train.ryusei');
      expect(owned, {'scene.tokyo', 'train.ryusei'});

      var day = DateTime(2026, 12, 15, 9);
      var listed = <String>{'train.ryusei'};
      Future<Set<String>?> query() async => listed;

      await start(ownedQuery: query, now: () => day); // first day it is missing
      expect(revoked, isEmpty);

      day = DateTime(2026, 12, 16, 9);
      await start(ownedQuery: query, now: () => day);
      expect(revoked, isEmpty);

      day = DateTime(2026, 12, 17, 9);
      await start(ownedQuery: query, now: () => day);
      expect(revoked, ['scene.tokyo']);
      expect(owned, {'train.ryusei'});

      day = DateTime(2027, 1, 20);
      await start(ownedQuery: query, now: () => day); // taken back once, not again
      expect(revoked, ['scene.tokyo']);
    });

    test('one odd answer from the store costs the buyer nothing', () async {
      await buy(await start(), 'scene.tokyo');
      var day = DateTime(2026, 12, 15);
      Set<String>? listed = {};
      Future<Set<String>?> query() async => listed;

      await start(ownedQuery: query, now: () => day); // left out once...
      day = DateTime(2026, 12, 16);
      listed = {'scene.tokyo'};
      await start(ownedQuery: query, now: () => day); // ...and listed again: the count starts over
      day = DateTime(2026, 12, 18);
      listed = {};
      await start(ownedQuery: query, now: () => day);
      expect(revoked, isEmpty);

      day = DateTime(2026, 12, 30);
      listed = null; // the store could not be asked
      await start(ownedQuery: query, now: () => day);
      expect(revoked, isEmpty);
      expect(owned, {'scene.tokyo'});
    });

    test('items that did not come from a money purchase are never taken back', () async {
      owned.add('train.ryusei'); // won at the slot
      var day = DateTime(2026, 12, 15);
      Future<Set<String>?> query() async => <String>{};
      await start(ownedQuery: query, now: () => day);
      day = DateTime(2026, 12, 25);
      await start(ownedQuery: query, now: () => day);
      expect(revoked, isEmpty);
      expect(owned, {'train.ryusei'});
    });
  });
}
