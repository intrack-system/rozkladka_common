import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pointycastle/export.dart';

import 'p256.dart';

/// Ключ пристрою ECDSA P-256. На телефоні — у Keystore / Secure Enclave:
/// закрита частина телефона не покидає; створюється при першому зверненні.
/// На комп'ютері (Windows) — файлом у теці даних застосунку.
// ponytail: на комп'ютері ключ лежить файлом без додаткового захисту —
// DPAPI, якщо знадобиться прив'язка до облікового запису Windows.
class DeviceKey {
  static const _channel = MethodChannel('rozkladka_common/device_key');

  const DeviceKey();

  static bool get _desktop => Platform.isWindows || Platform.isLinux;
  static AsymmetricKeyPair<ECPublicKey, ECPrivateKey>? _soft;

  static Future<AsymmetricKeyPair<ECPublicKey, ECPrivateKey>> _softKey() async {
    if (_soft != null) return _soft!;
    final file = File(
      p.join((await getApplicationSupportDirectory()).path, 'device_key'),
    );
    if (await file.exists()) {
      return _soft = keyPairFromScalar(await file.readAsBytes());
    }
    final pair = generateKeyPair();
    await file.parent.create(recursive: true);
    await file.writeAsBytes(scalarBytes(pair.privateKey), flush: true);
    return _soft = pair;
  }

  /// Відкритий ключ, SubjectPublicKeyInfo DER.
  Future<Uint8List> publicKey() async => _desktop
      ? encodeSpki((await _softKey()).publicKey)
      : (await _channel.invokeMethod<Uint8List>('publicKey'))!;

  /// Підпис SHA-256/ECDSA у DER.
  Future<Uint8List> sign(Uint8List message) async => _desktop
      ? signEs256Der((await _softKey()).privateKey, message)
      : (await _channel.invokeMethod<Uint8List>('sign', message))!;
}
