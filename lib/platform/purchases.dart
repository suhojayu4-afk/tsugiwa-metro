import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_android/billing_client_wrappers.dart' show PurchaseStateWrapper;
import 'package:in_app_purchase_android/in_app_purchase_android.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'play_signature.dart';

/// In-app purchases (coin packs, station scenes and trains bought with money).
///
/// Store rules: digital items sold inside the app must use Apple In-App
/// Purchase / Google Play Billing, show the store's localised price, and let
/// buyers restore non-consumable items on a new phone.
abstract class Purchases {
  /// Fires whenever store availability or loaded product prices change.
  ValueListenable<int> get updates;

  /// Money purchases work in this build and at least one product is loaded.
  /// While false the shop shows no money prices at all.
  bool get available;

  /// Store-localised price string (e.g. `₩3,300`, `¥320`, `$1.99`), or null
  /// when [productId] is not currently active in the store.
  String? priceOf(String productId);

  /// Whether [productId] can be purchased right now.
  bool canBuy(String productId) => available && priceOf(productId) != null;

  /// Starts the store's payment flow for [productId].
  /// Delivery of items/coins happens via the registered delivery handler
  /// before [PurchaseOutcome.purchased] is returned.
  Future<PurchaseOutcome> buy(String productId);

  /// Restores previously purchased non-consumable items from Apple / Google.
  Future<RestoreOutcome> restore();

  /// Loads store availability, product prices and begins listening for
  /// completed or deferred transactions. [onRevoke] takes back an item bought
  /// with money that the store no longer lists as owned (a refund).
  Future<void> init({
    required Set<String> consumables,
    required Set<String> nonConsumables,
    required Future<bool> Function(String productId) onDeliver,
    Future<void> Function(String productId)? onRevoke,
  });

  /// Releases stream subscriptions.
  void dispose();
}

enum PurchaseOutcome { purchased, cancelled, pending, error, notAvailable }

enum RestoreStatus { ok, none, notAvailable, error }

class RestoreOutcome {
  const RestoreOutcome(this.status, [this.count = 0]);
  final RestoreStatus status;
  final int count;
}

class NotReadyPurchases implements Purchases {
  const NotReadyPurchases();

  static final _staticUpdates = ValueNotifier<int>(0);

  @override
  ValueListenable<int> get updates => _staticUpdates;

  @override
  bool get available => false;

  @override
  String? priceOf(String productId) => null;

  @override
  bool canBuy(String productId) => false;

  @override
  Future<PurchaseOutcome> buy(String productId) async => PurchaseOutcome.notAvailable;

  @override
  Future<RestoreOutcome> restore() async => const RestoreOutcome(RestoreStatus.notAvailable);

  @override
  Future<void> init({
    required Set<String> consumables,
    required Set<String> nonConsumables,
    required Future<bool> Function(String productId) onDeliver,
    Future<void> Function(String productId)? onRevoke,
  }) async {}

  @override
  void dispose() {}
}

/// Real Apple App Store / Google Play Billing implementation backed by
/// Flutter's official `in_app_purchase` plugin.
class StorePurchases implements Purchases {
  StorePurchases({
    this.client,
    this.buyTimeout = const Duration(minutes: 2),
    this.restoreSettle = const Duration(milliseconds: 1200),
    this.restoreMaxWait = const Duration(seconds: 6),
    this.verify,
    this.ownedQuery,
    this.now = DateTime.now,
    this.revokeAfterDays = 2,
  });

  final InAppPurchase? client;
  final Duration buyTimeout;
  final Duration restoreSettle;
  final Duration restoreMaxWait;

  /// Whether a purchase really comes from the store. Left out, Google Play
  /// purchases are checked against [playLicenseKey] when that key is set
  /// (StoreKit 2 checks Apple's signature itself before the app sees one).
  final bool Function(PurchaseDetails purchase)? verify;

  /// The money-bought items the store lists as owned right now, or null when
  /// it could not be asked. Left out, Google Play is asked on Android.
  final Future<Set<String>?> Function()? ownedQuery;
  final DateTime Function() now;

  /// An item is taken back only when the store has not listed it for this
  /// many days: one odd answer (Play signed out, its cache cleared) must not
  /// cost a buyer what they paid for.
  final int revokeAfterDays;

  static const _boughtKey = 'iap.bought_items';
  static const _missingKey = 'iap.missing_since';
  static const _deliveredKey = 'iap.delivered_consumables';
  static const _maxSavedIds = 120;

  final _updates = ValueNotifier<int>(0);
  final Map<String, ProductDetails> _products = {};
  final Map<String, Completer<PurchaseOutcome>> _pendingBuys = {};
  final Set<String> _inFlightKeys = {};
  final List<String> _deliveredConsumables = [];

  /// Items that came from a money purchase (not the slot, not coins).
  final Set<String> _bought = {};

  /// Bought item -> the day (days since 1970) the store first stopped listing it.
  final Map<String, int> _missingSince = {};
  late final PlaySignature? _playSignature = PlaySignature.fromKey(playLicenseKey);

  Set<String> _consumables = const {};
  Set<String> _nonConsumables = const {};
  Future<bool> Function(String productId)? _onDeliver;
  Future<void> Function(String productId)? _onRevoke;
  StreamSubscription<List<PurchaseDetails>>? _sub;
  bool _storeReady = false;
  bool _initialized = false;
  bool _restoring = false;
  int _restoredCount = 0;
  Timer? _restoreTimer;
  Completer<RestoreOutcome>? _restoreCompleter;

  InAppPurchase get _iap => client ?? InAppPurchase.instance;

  @override
  ValueListenable<int> get updates => _updates;

  @override
  bool get available => _storeReady && _products.isNotEmpty;

  @override
  String? priceOf(String productId) => _products[productId]?.price;

  @override
  bool canBuy(String productId) => _storeReady && _products.containsKey(productId);

  void _bump() => _updates.value++;

  @override
  Future<void> init({
    required Set<String> consumables,
    required Set<String> nonConsumables,
    required Future<bool> Function(String productId) onDeliver,
    Future<void> Function(String productId)? onRevoke,
  }) async {
    _consumables = Set<String>.unmodifiable(consumables);
    _nonConsumables = Set<String>.unmodifiable(nonConsumables);
    _onDeliver = onDeliver;
    _onRevoke = onRevoke;
    if (_initialized) {
      await _queryProducts();
      return;
    }
    _initialized = true;
    await _loadDeliveredIds();
    await _loadBought();

    if (kIsWeb) return;
    try {
      _storeReady = await _iap.isAvailable();
    } catch (_) {
      _storeReady = false;
      return;
    }
    if (!_storeReady) {
      _bump();
      return;
    }

    _sub ??= _iap.purchaseStream.listen(
      _onPurchaseUpdates,
      onError: (_) {
        for (final c in _pendingBuys.values) {
          if (!c.isCompleted) c.complete(PurchaseOutcome.error);
        }
        _pendingBuys.clear();
        _finishRestore(const RestoreOutcome(RestoreStatus.error));
      },
    );
    await _queryProducts();
    await _syncOwned();
    // Google Play does not hand owned items back by itself after a reinstall,
    // and buying one again answers "already owned". Asking for them here is
    // silent on Android (no sign-in sheet), so bought items simply come back.
    if (defaultTargetPlatform == TargetPlatform.android && _nonConsumables.isNotEmpty) {
      unawaited(_iap.restorePurchases().catchError((_) {}));
    }
  }

  Future<void> _queryProducts() async {
    if (!_storeReady) return;
    final ids = {..._consumables, ..._nonConsumables};
    if (ids.isEmpty) return;
    try {
      final response = await _iap.queryProductDetails(ids);
      _products
        ..clear()
        ..addEntries(response.productDetails.map((d) => MapEntry(d.id, d)));
    } catch (_) {
      // Offline or store temporarily unreachable: keep previously known state.
    }
    _bump();
  }

  Future<void> _loadDeliveredIds() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getStringList(_deliveredKey) ?? const [];
      _deliveredConsumables
        ..clear()
        ..addAll(saved);
    } catch (_) {}
  }

  Future<void> _loadBought() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _bought
        ..clear()
        ..addAll(prefs.getStringList(_boughtKey) ?? const []);
      _missingSince.clear();
      final raw = prefs.getString(_missingKey);
      if (raw != null) {
        (jsonDecode(raw) as Map<String, dynamic>).forEach((k, v) {
          if (v is int) _missingSince[k] = v;
        });
      }
    } catch (_) {}
  }

  Future<void> _saveBought() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_boughtKey, _bought.toList());
      await prefs.setString(_missingKey, jsonEncode(_missingSince));
    } catch (_) {}
  }

  Future<void> _rememberBought(String productId) async {
    final added = _bought.add(productId);
    final cleared = _missingSince.remove(productId) != null;
    if (added || cleared) await _saveBought();
  }

  bool _verified(PurchaseDetails purchase) {
    final check = verify;
    if (check != null) return check(purchase);
    final play = _playSignature;
    if (play == null || purchase is! GooglePlayPurchaseDetails) return true;
    return play.purchaseOk(
      signedData: purchase.billingClientPurchase.originalJson,
      signatureBase64: purchase.billingClientPurchase.signature,
      productId: purchase.productID,
    );
  }

  Future<Set<String>?> _queryOwnedAndroid() async {
    try {
      final addition = _iap.getPlatformAddition<InAppPurchaseAndroidPlatformAddition>();
      final response = await addition.queryPastPurchases();
      if (response.error != null) return null;
      return {
        for (final p in response.pastPurchases)
          if (p.billingClientPurchase.purchaseState == PurchaseStateWrapper.purchased && _verified(p)) p.productID,
      };
    } catch (_) {
      return null;
    }
  }

  /// Refunds: an item bought with money that the store has stopped listing
  /// as owned for [revokeAfterDays] days is taken back. Items from the slot
  /// or bought with coins are never touched (they are not in [_bought]).
  Future<void> _syncOwned() async {
    final revoke = _onRevoke;
    if (revoke == null || _bought.isEmpty) return;
    final query = ownedQuery ?? (defaultTargetPlatform == TargetPlatform.android ? _queryOwnedAndroid : null);
    if (query == null) return;
    Set<String>? owned;
    try {
      owned = await query();
    } catch (_) {
      owned = null;
    }
    if (owned == null) return;
    final today = now().millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;
    var changed = false;
    for (final id in _bought.toList()) {
      if (owned.contains(id)) {
        changed = (_missingSince.remove(id) != null) || changed;
        continue;
      }
      final since = _missingSince[id];
      if (since == null) {
        _missingSince[id] = today;
        changed = true;
      } else if (today - since >= revokeAfterDays) {
        try {
          await revoke(id);
        } catch (_) {
          continue;
        }
        _bought.remove(id);
        _missingSince.remove(id);
        changed = true;
      }
    }
    if (changed) await _saveBought();
  }

  Future<void> _rememberConsumable(String purchaseId) async {
    if (purchaseId.isEmpty || _deliveredConsumables.contains(purchaseId)) return;
    _deliveredConsumables.add(purchaseId);
    if (_deliveredConsumables.length > _maxSavedIds) {
      _deliveredConsumables.removeRange(0, _deliveredConsumables.length - _maxSavedIds);
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_deliveredKey, _deliveredConsumables);
    } catch (_) {}
  }

  @override
  Future<PurchaseOutcome> buy(String productId) async {
    if (!_storeReady) return PurchaseOutcome.notAvailable;
    if (!_products.containsKey(productId)) {
      await _queryProducts();
    }
    final product = _products[productId];
    if (product == null) return PurchaseOutcome.notAvailable;

    // Avoid starting two simultaneous purchases of the same product.
    final existing = _pendingBuys[productId];
    if (existing != null && !existing.isCompleted) return existing.future;

    final completer = Completer<PurchaseOutcome>();
    _pendingBuys[productId] = completer;

    try {
      final param = PurchaseParam(productDetails: product);
      final started = _consumables.contains(productId)
          ? await _iap.buyConsumable(purchaseParam: param, autoConsume: true)
          : await _iap.buyNonConsumable(purchaseParam: param);
      if (!started) {
        _pendingBuys.remove(productId);
        return PurchaseOutcome.error;
      }
    } catch (_) {
      _pendingBuys.remove(productId);
      return PurchaseOutcome.error;
    }

    return completer.future.timeout(
      buyTimeout,
      onTimeout: () {
        _pendingBuys.remove(productId);
        return PurchaseOutcome.pending;
      },
    );
  }

  @override
  Future<RestoreOutcome> restore() async {
    if (!_storeReady) return const RestoreOutcome(RestoreStatus.notAvailable);
    if (_restoreCompleter != null && !_restoreCompleter!.isCompleted) {
      return _restoreCompleter!.future;
    }
    _restoring = true;
    _restoredCount = 0;
    final completer = Completer<RestoreOutcome>();
    _restoreCompleter = completer;

    // The timers start only after the store call returns: on iPhone it can
    // stop at the Apple ID sign-in sheet for a long time, and answering
    // "nothing to restore" while the buyer is still typing would be wrong.
    Timer? maxTimer;
    try {
      await _iap.restorePurchases();
      if (!completer.isCompleted) {
        maxTimer = Timer(restoreMaxWait, () {
          _finishRestore(RestoreOutcome(_restoredCount > 0 ? RestoreStatus.ok : RestoreStatus.none, _restoredCount));
        });
        _bumpRestoreSettle();
      }
    } catch (_) {
      _finishRestore(const RestoreOutcome(RestoreStatus.error));
    }

    final result = await completer.future;
    maxTimer?.cancel();
    return result;
  }

  void _bumpRestoreSettle() {
    if (!_restoring) return;
    _restoreTimer?.cancel();
    _restoreTimer = Timer(restoreSettle, () {
      _finishRestore(RestoreOutcome(_restoredCount > 0 ? RestoreStatus.ok : RestoreStatus.none, _restoredCount));
    });
  }

  void _finishRestore(RestoreOutcome outcome) {
    _restoring = false;
    _restoreTimer?.cancel();
    _restoreTimer = null;
    final c = _restoreCompleter;
    _restoreCompleter = null;
    if (c != null && !c.isCompleted) c.complete(outcome);
  }

  Future<void> _onPurchaseUpdates(List<PurchaseDetails> updates) async {
    for (final p in updates) {
      await _handleOne(p);
    }
  }

  Future<void> _handleOne(PurchaseDetails purchase) async {
    final id = purchase.productID;
    switch (purchase.status) {
      case PurchaseStatus.pending:
        // Native payment sheet or deferred approval in progress; keep waiting.
        return;

      case PurchaseStatus.purchased:
      case PurchaseStatus.restored:
        final txKey = '$id:${purchase.purchaseID ?? purchase.transactionDate ?? ''}';
        if (_inFlightKeys.contains(txKey)) return;
        _inFlightKeys.add(txKey);
        try {
          if (!_verified(purchase)) {
            // Not signed by the store: nothing is given and the purchase is
            // left open, so a real one that failed here is tried again at the
            // next start (and refunded by the store if never confirmed).
            _completeBuy(id, PurchaseOutcome.error);
            return;
          }
          final isConsumable = _consumables.contains(id);
          final pid = purchase.purchaseID ?? '';
          var delivered = false;

          // Never double-credit a consumable transaction ID.
          if (isConsumable && pid.isNotEmpty && _deliveredConsumables.contains(pid)) {
            delivered = false;
          } else if (_onDeliver != null) {
            delivered = await _onDeliver!(id);
            if (isConsumable && pid.isNotEmpty) {
              await _rememberConsumable(pid);
            }
            if (!isConsumable && _nonConsumables.contains(id)) {
              await _rememberBought(id);
            }
          }

          if (purchase.pendingCompletePurchase) {
            await _iap.completePurchase(purchase);
          }

          if (_restoring && !isConsumable) {
            if (delivered) _restoredCount++;
            _bumpRestoreSettle();
          }
          _completeBuy(id, PurchaseOutcome.purchased);
        } catch (_) {
          _completeBuy(id, PurchaseOutcome.error);
        } finally {
          _inFlightKeys.remove(txKey);
        }

      case PurchaseStatus.canceled:
        if (purchase.pendingCompletePurchase) {
          try {
            await _iap.completePurchase(purchase);
          } catch (_) {}
        }
        _completeBuy(id, PurchaseOutcome.cancelled);

      case PurchaseStatus.error:
        if (purchase.pendingCompletePurchase) {
          try {
            await _iap.completePurchase(purchase);
          } catch (_) {}
        }
        _completeBuy(id, PurchaseOutcome.error);
    }
  }

  void _completeBuy(String productId, PurchaseOutcome outcome) {
    final c = _pendingBuys.remove(productId);
    if (c != null && !c.isCompleted) c.complete(outcome);
  }

  @override
  void dispose() {
    _restoreTimer?.cancel();
    _sub?.cancel();
    _sub = null;
    for (final c in _pendingBuys.values) {
      if (!c.isCompleted) c.complete(PurchaseOutcome.cancelled);
    }
    _pendingBuys.clear();
    _finishRestore(const RestoreOutcome(RestoreStatus.none));
    _updates.dispose();
  }
}
