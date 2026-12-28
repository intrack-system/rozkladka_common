import 'package:flutter/foundation.dart';
import 'package:local_auth/local_auth.dart';

import 'activation.dart';
import 'activation_store.dart';
import 'device_code.dart' as code;
import 'device_key.dart';
import 'operation_reports.dart';
import 'restore_file.dart';
import 'snapshot.dart';

const lockedMessage =
    'Дозвіл закінчився — внесення змін заблоковане. Потрібен новий QR-код від '
    'посадової особи, що веде облік майна.';

const blockedMessage =
    'Дозвіл закінчився більше місяця тому — застосунок заблоковано. Можна лише '
    'зберегти зашифрований знімок для обліку майна.';

/// Активація застосунку. Сплячий режим: доки QR-код не відкрито жодного
/// разу, застосунок працює як раніше; після — назавжди лише з доступом.
class ActivationService extends ChangeNotifier {
  /// Поточний екземпляр застосунку — для перевірки в шарі бази.
  static ActivationService? current;

  /// `rozkladka` (В) · `rozkladka_s` · `rozkladka_e` · `rozkladka_d`.
  final String app;
  final List<int> issuerSpki;
  final DeviceKey key;
  final ActivationStore _store;
  final DateTime Function() _now;

  /// Підтвердження відбитком або PIN; null — без підтвердження.
  final Future<bool> Function()? _authenticate;

  ActivationService({
    required this.app,
    required this.issuerSpki,
    this.key = const DeviceKey(),
    ActivationStore? store,
    DateTime Function()? now,
    Future<bool> Function()? authenticate,
  }) : _store = store ?? ActivationStore(),
       _now = now ?? DateTime.now,
       _authenticate = authenticate ?? _localAuth;

  static Future<bool> _localAuth() => LocalAuthentication().authenticate(
    localizedReason: 'Підтвердіть збереження знімка',
  );

  Activation? activation;
  int _counter = 0;
  bool _askAuth = false;
  String? _restoredAid;

  /// ПІБ, введене особою на телефоні (InTrack 1.143.0). Зберігається лише в
  /// стані активації, не в базі й не в знімку: на сервер не йде.
  String? personName;

  bool get isActivated => activation != null;

  /// Дозвіл закінчився: місяць — лише перегляд і знімок (у застосунку
  /// експлуатації — ще й напрацювання).
  bool get isLocked => activation?.isExpired(_now()) ?? false;

  /// Через місяць після кінця дозволу без нового — повне блокування: лише
  /// зашифрований знімок.
  bool get isBlocked {
    final exp = activation?.expiresAt;
    if (exp == null) return false;
    final local = exp.toLocal();
    final limit = DateTime(
      local.year,
      local.month + 1,
      local.day,
      local.hour,
      local.minute,
      local.second,
    );
    return !_now().isBefore(limit);
  }

  /// Відбиток або PIN на кожен знімок — лише якщо людина ввімкнула.
  bool get askAuth => _askAuth;

  Future<void> load() async {
    final data = await _store.read();
    _counter = (data['counter'] as int?) ?? 0;
    _askAuth = (data['askAuth'] as bool?) ?? false;
    _restoredAid = data['restored'] as String?;
    personName = data['pib'] as String?;
    final token = data['token'] as String?;
    final dev = data['dev'] as String?;
    if (token != null && dev != null) {
      activation = verifyActivation(
        token,
        issuerSpki: issuerSpki,
        app: app,
        deviceCode: dev,
        now: _now(),
        firstScan: false,
        personName: personName,
      );
    }
    notifyListeners();
  }

  Future<void> _save() => _store.write({
    if (activation != null) 'token': activation!.token,
    if (activation != null) 'dev': activation!.deviceCode,
    'counter': _counter,
    'askAuth': _askAuth,
    'restored': ?_restoredAid,
    'pib': ?personName,
  });

  /// Код цього телефона; ключ створюється при першому зверненні. З ПІБ — 15
  /// символів (з кількістю букв), без — 12.
  Future<String> deviceCode() async {
    final spki = await key.publicKey();
    final name = personName;
    return name == null
        ? code.deviceCode(spki)
        : code.deviceCodeWithName(spki, name);
  }

  /// ПІБ особи, що експлуатує застосунок, — до активації. Змінене ПІБ дає
  /// новий код телефона: виданий на старий QR-код не відкриється.
  Future<void> setPersonName(String fullName) async {
    if (isActivated) {
      throw const ActivationException(
        'Застосунок уже активовано — ПІБ змінити не можна',
      );
    }
    personName = fullName.trim().split(RegExp(r'\s+')).join(' ');
    await _save();
    notifyListeners();
  }

  /// Відкриває QR-код або вміст файлу `.rza`. Новий код того самого
  /// телефона замінює попередній (продовження на новий рік).
  Future<Activation> activate(String token) async {
    activation = verifyActivation(
      token,
      issuerSpki: issuerSpki,
      app: app,
      deviceCode: await deviceCode(),
      now: _now(),
      personName: personName,
    );
    await _save();
    notifyListeners();
    return activation!;
  }

  /// Файл відновлення бази від InTrack ще можна прийняти: QR-код несе
  /// разовий ключ і за цим доступом базу ще не відновлювали.
  bool get canRestore =>
      activation?.restoreKey != null && _restoredAid != activation!.aid;

  /// Відкриває файл відновлення; кидає [ActivationException] з причиною.
  RestorePack openRestore(List<int> bytes) {
    if (!canRestore) {
      throw const ActivationException(
        'За цим доступом базу вже відновлено — файл приймається один раз',
      );
    }
    return openRestoreFile(
      bytes,
      issuerSpki: issuerSpki,
      activation: activation!,
    );
  }

  /// Базу відновлено: повторно файл до цього доступу не приймається.
  Future<void> markRestored() async {
    _restoredAid = activation?.aid;
    await _save();
    notifyListeners();
  }

  Future<void> setAskAuth(bool value) async {
    _askAuth = value;
    await _save();
    notifyListeners();
  }

  /// Кидає [ActivationException], якщо вносити зміни не можна.
  /// [hours] — облік напрацювання: його вносять і в місяць після кінця
  /// дозволу.
  void ensureCanEdit({bool hours = false}) {
    if (isBlocked) throw const ActivationException(blockedMessage);
    if (isLocked && !hours) throw const ActivationException(lockedMessage);
  }

  /// Знімок `.rzs` для InTrack. Лічильник зберігається до віддачі файла,
  /// тож номер ніколи не повторюється. У заголовку — номер останнього
  /// звіту після операції, який знімок уже містить.
  Future<Uint8List> seal(Uint8List db) async {
    final reports = OperationReports.current;
    final covered = reports?.lastNumber ?? 0;
    final sealed = await _seal(db, {'r': covered});
    await reports?.coverBySnapshot(covered);
    return sealed;
  }

  /// Файл звітів після операцій для флешки — так само зашифрований і
  /// підписаний, як знімок.
  Future<Uint8List> sealReports(OperationReports reports) async {
    final items = reports.items;
    if (items.isEmpty) {
      throw const ActivationException('Звітів для запису немає');
    }
    final sealed = await _seal(reports.payload(app), {
      'kind': 'reports',
      'rf': items.first.number,
      'rt': items.last.number,
    });
    await reports.markWritten();
    return sealed;
  }

  Future<Uint8List> _seal(Uint8List body, Map<String, Object?> extra) async {
    final a = activation;
    if (a == null) {
      throw const ActivationException('Застосунок не активовано');
    }
    if (_askAuth && !await _authenticate!()) {
      throw const ActivationException('Підтвердження не пройдено');
    }
    _counter++;
    await _save();
    return sealSnapshot(
      db: body,
      app: app,
      aid: a.aid,
      counter: _counter,
      devicePublicSpki: await key.publicKey(),
      sign: key.sign,
      issuerSpki: issuerSpki,
      time: _now(),
      extra: extra,
    );
  }
}
