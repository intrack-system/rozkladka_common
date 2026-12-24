import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:rozkladka_common/src/p256.dart';

/// Ключ пристрою на комп'ютері: підпис DER перевіряється так само, як
/// підпис Keystore; ключ відновлюється з закритої частини.
void main() {
  test('підпис DER і відновлення ключа з закритої частини', () {
    final pair = generateKeyPair();
    final again = keyPairFromScalar(scalarBytes(pair.privateKey));
    expect(encodeSpki(again.publicKey), encodeSpki(pair.publicKey));
    final message = utf8.encode('RZS1 заголовок');
    for (var i = 0; i < 20; i++) {
      final raw = derSignatureToRaw(
        signEs256Der(again.privateKey, [...message, i]),
      );
      expect(verifyEs256(pair.publicKey, [...message, i], raw), isTrue);
    }
  });
}
