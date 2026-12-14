import 'dart:convert';
import 'dart:typed_data';

import 'package:pointycastle/asn1.dart';
import 'package:pointycastle/export.dart';

/// Google Play's licence key for this app (Play Console > Monetization setup >
/// Licensing, the long Base64 text). Passed with
/// `--dart-define-from-file=secrets.json`. While empty, purchases are taken
/// as Google Play reports them.
const playLicenseKey = String.fromEnvironment('PLAY_LICENSE_KEY');

/// The app's id on Google Play (android/app/build.gradle.kts).
const playPackageName = 'jp.tsugiwa.tsugiwa_metro';

/// Checks that a purchase really comes from Google Play: Play signs every
/// purchase with the app's licence key, and tools that fake a purchase on the
/// phone cannot make that signature.
class PlaySignature {
  PlaySignature._(this._key);

  final RSAPublicKey _key;

  /// The checker for [publicKeyBase64], or null when that text is not a key
  /// (empty, a placeholder, cut short). A wrong setting must not stop real
  /// buyers from getting what they paid for, so no key means no check.
  static PlaySignature? fromKey(String publicKeyBase64) {
    final text = publicKeyBase64.replaceAll(RegExp(r'\s'), '');
    if (text.isEmpty) return null;
    try {
      // X.509 SubjectPublicKeyInfo: SEQUENCE { algorithm, BIT STRING { SEQUENCE { n, e } } }
      final info = ASN1Parser(base64.decode(text)).nextObject() as ASN1Sequence;
      final bits = info.elements![1] as ASN1BitString;
      final pair = ASN1Parser(Uint8List.fromList(bits.stringValues!)).nextObject() as ASN1Sequence;
      final modulus = (pair.elements![0] as ASN1Integer).integer!;
      final exponent = (pair.elements![1] as ASN1Integer).integer!;
      if (modulus.bitLength < 1024) return null;
      return PlaySignature._(RSAPublicKey(modulus, exponent));
    } catch (_) {
      return null;
    }
  }

  /// [signedData] (the purchase JSON exactly as Play gave it) was signed by
  /// Google Play: SHA1withRSA, the signature in Base64.
  bool signed(String signedData, String signatureBase64) {
    if (signedData.isEmpty || signatureBase64.isEmpty) return false;
    try {
      // The hex is the DER id of SHA-1, as PKCS#1 v1.5 wants it.
      final signer = RSASigner(SHA1Digest(), '06052b0e03021a')
        ..init(false, PublicKeyParameter<RSAPublicKey>(_key));
      return signer.verifySignature(
        Uint8List.fromList(utf8.encode(signedData)),
        RSASignature(base64.decode(signatureBase64.replaceAll(RegExp(r'\s'), ''))),
      );
    } catch (_) {
      return false;
    }
  }

  /// A signed, paid purchase of [productId] in this app.
  bool purchaseOk({
    required String signedData,
    required String signatureBase64,
    required String productId,
    String packageName = playPackageName,
  }) {
    if (!signed(signedData, signatureBase64)) return false;
    try {
      final j = jsonDecode(signedData) as Map<String, dynamic>;
      if (j['packageName'] != packageName) return false;
      // 0 = purchased (1 = cancelled, 2 = refunded, 4 = pending).
      if ((j['purchaseState'] ?? 0) != 0) return false;
      final ids = <Object?>{j['productId'], ...?(j['productIds'] as List?)};
      return ids.contains(productId);
    } catch (_) {
      return false;
    }
  }
}
