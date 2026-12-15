import 'dart:convert';
import 'dart:io';

import 'activation.dart';
import 'p256.dart';

const _prefix = 'RZI1';

/// Рядок майна з таблички надходження.
class ReceiptItem {
  final String uid;
  final String inventoryNumber;
  final String serialNumber;
  final String name;
  final String unit;
  final double quantity;
  final double? cost;
  final int? manufactureYear;
  final String formularNumber;

  /// Код категорії для зберігання ([StorageCategory]); у старих
  /// табличках немає — «інше майно».
  final String? storageCategory;

  /// Одинадцята колонка (InTrack 1.113.0): графи інвентарної картки чи
  /// книги складського обліку запасів — `t` (`os`/`stock`), `acc`
  /// (субрахунок), `wh` (напрям майна), `mvo`, `purp`, `type`, `life`,
  /// `edrpou`, `nom`; у старих табличках немає.
  final Map<String, dynamic>? card;

  String? get account => card?['acc'] as String?;
  String? get direction => card?['wh'] as String?;

  const ReceiptItem({
    required this.uid,
    required this.inventoryNumber,
    required this.serialNumber,
    required this.name,
    required this.unit,
    required this.quantity,
    this.cost,
    this.manufactureYear,
    required this.formularNumber,
    this.storageCategory,
    this.card,
  });

  /// Число з таблички: дробова кількість чи вартість може прийти й рядком
  /// («2.500» — NUMERIC з бази обліку майна).
  static double? _number(Object? v) => switch (v) {
    num n => n.toDouble(),
    String t => double.tryParse(t.trim().replaceAll(',', '.')),
    _ => null,
  };

  /// Колонки за місцем; нові дописуються в кінець, тож зайві не заважають.
  factory ReceiptItem.fromRow(List<dynamic> r) => ReceiptItem(
    uid: r[0] as String,
    inventoryNumber: r[1] as String,
    serialNumber: r[2] as String,
    name: (r[3] as String).trim(),
    unit: r[4] as String,
    quantity: _number(r[5]) ?? 1,
    cost: _number(r[6]),
    manufactureYear: (r[7] as num?)?.toInt(),
    formularNumber: r[8] as String,
    storageCategory: r.length > 9 ? r[9] as String? : null,
    card: r.length > 10 ? (r[10] as Map?)?.cast<String, dynamic>() : null,
  );
}

/// Табличка надходження, надрукована обліком майна: майно з'являється на
/// складі без повторного внесення. Код підписаний, але не зашифрований.
class ReceiptSheet {
  final int departmentId;
  final String departmentName;
  final String? documentNumber;
  final String? documentDate;

  /// Вид документа-підстави (з InTrack 1.120.0): `transfer_act` — акт
  /// приймання-передачі основних засобів чи запасів, `invoice` — видаткова
  /// накладна, `order_write_off` — прибутковий ордер за актом списання,
  /// `order_inventory` — прибутковий ордер за актом інвентаризації; null —
  /// не вказано (старі таблички). Давні коди застосунки читають як «Інше».
  final String? documentKind;

  /// Другий документ (`doc.x`): договір (видаткова накладна), акт списання
  /// чи акт інвентаризації (прибутковий ордер).
  final String? extraNumber;
  final String? extraDate;

  /// Юридична особа, що передає (`doc.src`).
  final String? sourceEntity;
  final DateTime issuedAt;
  final List<ReceiptItem> items;

  const ReceiptSheet({
    required this.departmentId,
    required this.departmentName,
    this.documentNumber,
    this.documentDate,
    this.documentKind,
    this.extraNumber,
    this.extraDate,
    this.sourceEntity,
    required this.issuedAt,
    required this.items,
  });

  /// Кидає [ActivationException], якщо код чужий, змінений чи пошкоджений.
  factory ReceiptSheet.decode(String token, List<int> issuerSpki) {
    const bad = ActivationException('Це не QR-код таблички надходження');
    final parts = token.trim().split('.');
    if (parts.length != 3 || parts[0] != _prefix) throw bad;
    try {
      if (!verifyEs256(
        decodeSpki(issuerSpki),
        ascii.encode('$_prefix.${parts[1]}'),
        fromB64u(parts[2]),
      )) {
        throw const ActivationException(
          'Табличку видано не вашою системою обліку майна або її змінено',
        );
      }
      final m =
          jsonDecode(
                utf8.decode(ZLibCodec(raw: true).decode(fromB64u(parts[1]))),
              )
              as Map<String, dynamic>;
      if (m['v'] != 1) {
        throw const ActivationException('Невідома версія таблички');
      }
      final dept = m['dept'] as Map<String, dynamic>;
      final doc = m['doc'] as Map<String, dynamic>;
      final extra = doc['x'] as Map<String, dynamic>?;
      return ReceiptSheet(
        departmentId: dept['id'] as int,
        departmentName: dept['name'] as String,
        documentNumber: doc['n'] as String?,
        documentDate: doc['d'] as String?,
        documentKind: doc['k'] as String?,
        extraNumber: extra?['n'] as String?,
        extraDate: extra?['d'] as String?,
        sourceEntity: doc['src'] as String?,
        issuedAt: DateTime.parse(m['at'] as String),
        items: [
          for (final r in m['it'] as List) ReceiptItem.fromRow(r as List),
        ],
      );
    } on ActivationException {
      rethrow;
    } catch (_) {
      throw bad;
    }
  }
}
