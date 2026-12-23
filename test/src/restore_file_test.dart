import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rozkladka_common/rozkladka_common.dart';
import 'package:rozkladka_common/src/p256.dart' show b64u, fromB64u;

/// Файл відновлення `.rzv`, зібраний InTrack (backend/src/services/
/// appActivation.js, sealRestore) — відкривається лише ключем з QR-коду.
void main() {
  final v =
      jsonDecode(File('test/src/restore_vector.json').readAsStringSync())
          as Map<String, dynamic>;
  final file = base64.decode(v['file'] as String);
  final issuer = base64.decode(v['issuer'] as String);

  Activation access({String? aid, String? rk}) => Activation(
    token: '',
    aid: aid ?? v['aid'] as String,
    app: 'rozkladka_e',
    deviceCode: 'ABCDEFGHJKM0',
    personId: 1,
    personName: 'Коваль О.М.',
    position: '',
    departmentId: 1,
    departmentName: 'Підрозділ',
    issuedAt: DateTime(2026, 12, 23),
    expiresAt: DateTime(2026, 12, 31),
    scanBefore: DateTime(2026, 12, 30),
    issuedBy: '',
    restoreKey: fromB64u(rk ?? v['rk'] as String),
  );

  test('база і звіти після неї — з файла InTrack', () {
    final pack = openRestoreFile(
      file,
      issuerSpki: issuer,
      activation: access(),
    );
    expect(utf8.decode(pack.db.sublist(16)), 'тест');
    final r = pack.reports.single;
    expect((r.number, r.title), (5, 'ТО'));
    expect(
      [for (final (unit, gone) in r.units) (unit['equipment']['uid'], gone)],
      [('u1', false), ('u2', true)],
    );
  });

  test('інший доступ, інший ключ, змінений файл — не відкривається', () {
    expect(
      () => openRestoreFile(
        file,
        issuerSpki: issuer,
        activation: access(aid: '00000000-0000-4000-8000-000000000000'),
      ),
      throwsA(isA<ActivationException>()),
    );
    expect(
      () => openRestoreFile(
        file,
        issuerSpki: issuer,
        activation: access(rk: b64u(List.filled(32, 7))),
      ),
      throwsA(isA<ActivationException>()),
    );
    final broken = [...file]..[file.length - 1] ^= 1;
    expect(
      () => openRestoreFile(broken, issuerSpki: issuer, activation: access()),
      throwsA(isA<ActivationException>()),
    );
  });
}
