import 'dart:convert';

import 'package:flutter/widgets.dart';

/// Книга складського обліку запасів (наказ Мінфіну № 431, вказівка Ярослава
/// 28.11.2026) — спільна для РозкладкаС і РозкладкаЕ: картка запасу
/// (вноситься один раз) і щоденний рух (надходження, вибуття, залишок,
/// контроль — коли дані передано знімком).

/// Дорогоцінний метал у запасі: найменування й маса, г.
class PreciousMetal {
  final String name;
  final double grams;

  const PreciousMetal(this.name, this.grams);

  static String? encode(List<PreciousMetal> metals) => metals.isEmpty
      ? null
      : jsonEncode([
          for (final m in metals) {'name': m.name, 'grams': m.grams},
        ]);

  static List<PreciousMetal> decode(String? json) => json == null
      ? const []
      : [
          for (final m in jsonDecode(json) as List)
            PreciousMetal(
              (m as Map)['name'] as String,
              (m['grams'] as num).toDouble(),
            ),
        ];
}

/// Картка запасу: склад, найменування чи однорідна група, номенклатурний
/// номер, одиниця, марка (ґатунок), норма запасу, дорогоцінні метали.
class StockCard {
  final String uid;
  final String warehouse;
  final String name;
  final String? nomenclature;
  final String unit;
  final String? brand;
  final double? norm;
  final List<PreciousMetal> metals;

  /// Ціна за одиницю, грн — партії одного номенклатурного номера з різною
  /// ціною ведуться окремими картками; null — не вказано.
  final double? price;

  /// Поточний залишок.
  final double balance;

  const StockCard({
    required this.uid,
    required this.warehouse,
    required this.name,
    this.nomenclature,
    required this.unit,
    this.brand,
    this.norm,
    this.metals = const [],
    this.price,
    this.balance = 0,
  });
}

/// Рядок руху запасу. [createdAt] — коли внесено (ISO), для графи «Контроль».
class StockRow {
  final String date;
  final String document;
  final String counterparty;
  final double inQty;
  final double outQty;
  final String createdAt;

  const StockRow({
    required this.date,
    required this.document,
    required this.counterparty,
    this.inQty = 0,
    this.outQty = 0,
    required this.createdAt,
  });
}

/// Залишок після кожного рядка — у порядку рядків.
List<double> runningBalances(List<StockRow> rows) {
  var b = 0.0;
  return [for (final r in rows) b += r.inQty - r.outQty];
}

/// «Контроль»: перша передача знімка після внесення рядка; null — ще не
/// передано. [exports] — моменти передачі (ISO).
DateTime? controlFor(StockRow row, List<String> exports) {
  final at = DateTime.tryParse(row.createdAt);
  if (at == null) return null;
  final after = [
    for (final e in exports)
      if (DateTime.tryParse(e) case final t? when !t.isBefore(at)) t,
  ]..sort();
  return after.firstOrNull;
}

/// Моменти передачі знімка — список у налаштуваннях застосунку.
const snapshotExportsKey = 'snapshot_exports';

String addSnapshotExport(String? stored, DateTime at) => jsonEncode([
  ...(stored == null ? const [] : jsonDecode(stored) as List),
  at.toIso8601String(),
]);

List<String> readSnapshotExports(String? stored) =>
    stored == null ? const [] : (jsonDecode(stored) as List).cast<String>();

/// Кнопка вгорі картки запасу: застосунок сам відкриває свою сторінку.
class StockCardAction {
  final String label;
  final IconData icon;
  final Future<void> Function(BuildContext context) open;

  const StockCardAction(this.label, this.icon, this.open);
}

/// Що застосунок дає книзі: картки, рух, запис.
abstract class StockBookStore {
  /// Склади, які можна вказати в картці.
  Future<List<String>> warehouses();

  Future<List<StockCard>> cards();

  /// Нова картка з першим надходженням [first] чи зміна наявної (null).
  Future<void> saveCard(StockCard card, {StockRow? first});

  Future<List<StockRow>> rows(String cardUid);

  Future<void> addRow(String cardUid, StockRow row);

  Future<List<String>> exports();

  /// Зміни заборонені (строк дії доступу минув).
  bool get readOnly => false;

  /// Кнопки вгорі картки запасу (напр. «Інформація про надходження»,
  /// «Розміщення на складі»); порожньо — без кнопок.
  List<StockCardAction> cardActions(StockCard card) => const [];

  /// Документи вибуття для складу [warehouse] — вибір у «Рух майна»;
  /// порожньо — назва документа вписується вручну.
  List<String> outDocuments(String warehouse) => const [];
}
