import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Через скільки днів після запису на флешку звіт вважається зданим.
const reportSubmitDays = 5;

/// Рядок звіту — одиниця майна після операції, як її бачить облік.
class ReportRow {
  final String uid;
  final String? inventoryNumber;
  final String? serialNumber;
  final String name;
  final double quantity;
  final String unit;

  /// Одиниця вибула з телефона (передана, списана, видалена).
  final bool gone;

  const ReportRow({
    required this.uid,
    required this.name,
    this.inventoryNumber,
    this.serialNumber,
    this.quantity = 1,
    this.unit = 'шт.',
    this.gone = false,
  });

  Map<String, Object?> toJson() => {
    'uid': uid,
    if (inventoryNumber != null) 'inv': inventoryNumber,
    if (serialNumber != null) 'sn': serialNumber,
    'name': name,
    'qty': quantity,
    'unit': unit,
    if (gone) 'gone': true,
  };

  factory ReportRow.fromJson(Map<String, dynamic> m) => ReportRow(
    uid: m['uid'] as String,
    inventoryNumber: m['inv'] as String?,
    serialNumber: m['sn'] as String?,
    name: m['name'] as String,
    quantity: (m['qty'] as num?)?.toDouble() ?? 1,
    unit: (m['unit'] as String?) ?? 'шт.',
    gone: m['gone'] == true,
  );
}

/// Звіт після операції: таблиця майна, з яким працювали. [full] — повні
/// записи застосунку (для відновлення бази на новому телефоні).
class OperationReport {
  final int number;
  final DateTime time;
  final String title;
  final List<ReportRow> rows;
  final List<Object?> full;
  final DateTime? writtenAt;

  const OperationReport({
    required this.number,
    required this.time,
    required this.title,
    required this.rows,
    this.full = const [],
    this.writtenAt,
  });

  bool submitted(DateTime now) =>
      writtenAt != null &&
      !now.isBefore(writtenAt!.add(const Duration(days: reportSubmitDays)));

  OperationReport written(DateTime at) => OperationReport(
    number: number,
    time: time,
    title: title,
    rows: rows,
    full: full,
    writtenAt: writtenAt ?? at,
  );

  Map<String, Object?> toJson({bool withState = true}) => {
    'n': number,
    't': time.toUtc().toIso8601String(),
    'title': title,
    'rows': [for (final r in rows) r.toJson()],
    if (full.isNotEmpty) 'full': full,
    if (withState && writtenAt != null)
      'written': writtenAt!.toUtc().toIso8601String(),
  };

  factory OperationReport.fromJson(Map<String, dynamic> m) => OperationReport(
    number: m['n'] as int,
    time: DateTime.parse(m['t'] as String),
    title: m['title'] as String,
    rows: [
      for (final r in m['rows'] as List)
        ReportRow.fromJson(r as Map<String, dynamic>),
    ],
    full: (m['full'] as List?) ?? const [],
    writtenAt: m['written'] == null
        ? null
        : DateTime.parse(m['written'] as String),
  );
}

/// Черга звітів після операцій — окремим файлом, не в базі: відновлення
/// старого знімка бази не губить незданих звітів. Звіт лишається на
/// телефоні, доки його не покрив знімок бази, записаний [reportSubmitDays]
/// днів тому (квартальна звірка), — щоб не загубити даних.
class OperationReports extends ChangeNotifier {
  /// Поточна черга застосунку — для знімка бази й екранів.
  static OperationReports? current;

  final Future<Directory> Function() _dir;
  final DateTime Function() _now;

  OperationReports({
    Future<Directory> Function()? dir,
    DateTime Function()? now,
  }) : _dir = dir ?? getApplicationSupportDirectory,
       _now = now ?? DateTime.now;

  int _last = 0;
  List<OperationReport> _items = [];
  int _coveredUpTo = 0;
  DateTime? _coveredAt;

  /// Від старих до нових.
  List<OperationReport> get items => List.unmodifiable(_items);

  /// Номер останнього звіту (0 — звітів ще не було).
  int get lastNumber => _last;

  /// Ще не записані на флешку або записані менше ніж [reportSubmitDays] днів
  /// тому.
  List<OperationReport> get unsubmitted => [
    for (final r in _items)
      if (!r.submitted(_now())) r,
  ];

  Future<File> get _file async =>
      File(p.join((await _dir()).path, 'reports.json'));

  Future<void> load() async {
    final f = await _file;
    if (await f.exists()) {
      final m = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      _last = (m['last'] as int?) ?? 0;
      _coveredUpTo = (m['covered'] as int?) ?? 0;
      _coveredAt = m['coveredAt'] == null
          ? null
          : DateTime.parse(m['coveredAt'] as String);
      _items = [
        for (final r in (m['items'] as List?) ?? const [])
          OperationReport.fromJson(r as Map<String, dynamic>),
      ];
    }
    if (_prune()) await _save();
    notifyListeners();
  }

  Future<void> _save() async {
    final f = await _file;
    await f.parent.create(recursive: true);
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(
      jsonEncode({
        'last': _last,
        'covered': _coveredUpTo,
        if (_coveredAt != null) 'coveredAt': _coveredAt!.toIso8601String(),
        'items': [for (final r in _items) r.toJson()],
      }),
      flush: true,
    );
    await tmp.rename(f.path);
  }

  /// Звіти, покриті знімком, записаним щонайменше [reportSubmitDays] днів
  /// тому, прибираються.
  bool _prune() {
    final at = _coveredAt;
    if (at == null ||
        _now().isBefore(at.add(const Duration(days: reportSubmitDays)))) {
      return false;
    }
    final before = _items.length;
    _items = [
      for (final r in _items)
        if (r.number > _coveredUpTo) r,
    ];
    return _items.length != before;
  }

  /// Новий звіт після операції; порожній перелік — звіту немає.
  Future<OperationReport?> add({
    required String title,
    required List<ReportRow> rows,
    List<Object?> full = const [],
  }) async {
    if (rows.isEmpty) return null;
    final report = OperationReport(
      number: ++_last,
      time: _now(),
      title: title,
      rows: rows,
      full: full,
    );
    _items = [..._items, report];
    await _save();
    notifyListeners();
    return report;
  }

  /// Вміст файла звітів для флешки: усі звіти, що лишаються на телефоні
  /// (повторний запис нічого не дублює — облік приймає кожен номер раз).
  Uint8List payload(String app) => Uint8List.fromList(
    utf8.encode(
      jsonEncode({
        'v': 1,
        'app': app,
        'reports': [for (final r in _items) r.toJson(withState: false)],
      }),
    ),
  );

  /// Звіти записано на флешку — від цього дня рахуються дні до «здано».
  Future<void> markWritten() async {
    final now = _now();
    _items = [for (final r in _items) r.written(now)];
    await _save();
    notifyListeners();
  }

  /// Знімок бази записано: він покриває всі звіти до [upTo] включно.
  Future<void> coverBySnapshot(int upTo) async {
    if (upTo <= _coveredUpTo) return;
    _coveredUpTo = upTo;
    _coveredAt = _now();
    await _save();
    notifyListeners();
  }
}
