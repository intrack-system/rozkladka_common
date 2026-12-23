import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'activation.dart';
import 'p256.dart';

/// Звіт після операції у файлі відновлення: повні записи одиниць і ознака
/// вибуття кожної (у тому самому порядку).
class RestoreReport {
  final int number;
  final String title;
  final List<Object?> full;
  final List<bool> gone;

  const RestoreReport(this.number, this.title, this.full, this.gone);

  /// Пари «повний запис — вибула», без порожніх записів.
  Iterable<(Map<String, dynamic>, bool)> get units sync* {
    for (var i = 0; i < full.length; i++) {
      final unit = full[i];
      if (unit is Map<String, dynamic>) {
        yield (unit, i < gone.length && gone[i]);
      }
    }
  }
}

/// Вміст файла відновлення: остання база особи в InTrack і звіти після неї.
class RestorePack {
  final Uint8List db;
  final List<RestoreReport> reports;

  const RestorePack(this.db, this.reports);
}

/// Відкриває файл відновлення `.rzv` від InTrack: підпис ключем InTrack,
/// застосунок і доступ цього телефона, вміст — разовим ключем з QR-коду.
RestorePack openRestoreFile(
  List<int> bytes, {
  required List<int> issuerSpki,
  required Activation activation,
}) {
  const fail = ActivationException.new;
  const magic = 'RZV1\n';
  if (bytes.length < magic.length ||
      ascii.decode(bytes.sublist(0, magic.length), allowInvalid: true) !=
          magic) {
    throw fail('Це не файл відновлення бази');
  }
  final nl = bytes.indexOf(0x0a, magic.length);
  if (nl < 0) throw fail('Пошкоджений файл відновлення');
  final parts = ascii.decode(bytes.sublist(magic.length, nl)).split('.');
  if (parts.length != 3 ||
      !verifyEs256(
        decodeSpki(issuerSpki),
        ascii.encode('${parts[0]}.${parts[1]}'),
        fromB64u(parts[2]),
      )) {
    throw fail('Файл підготовлено не вашою системою обліку майна або змінено');
  }
  final head = jsonDecode(utf8.decode(fromB64u(parts[1])));
  if (head['app'] != activation.app) {
    throw fail('Файл відновлення іншого застосунку');
  }
  final key = activation.restoreKey;
  if (head['aid'] != activation.aid || key == null) {
    throw fail(
      'Файл підготовлено для іншого доступу — потрібен файл до вашого '
      'останнього QR-коду',
    );
  }
  final Uint8List plain;
  try {
    plain = aesGcmDecrypt(
      hkdfSha256(key, ascii.encode('RZV1'), utf8.encode(activation.aid)),
      fromB64u(head['iv'] as String),
      utf8.encode(activation.aid),
      bytes.sublist(nl + 1),
      fromB64u(head['tag'] as String),
    );
  } catch (_) {
    throw fail('Файл відновлення не розшифровується — його змінено');
  }
  final data =
      jsonDecode(utf8.decode(GZipCodec().decode(plain)))
          as Map<String, dynamic>;
  return RestorePack(base64.decode(data['db'] as String), [
    for (final r in (data['reports'] as List?) ?? const [])
      RestoreReport(
        (r as Map<String, dynamic>)['n'] as int,
        r['title'] as String,
        (r['full'] as List?) ?? const [],
        [for (final g in (r['gone'] as List?) ?? const []) g == true],
      ),
  ]);
}
