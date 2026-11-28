import 'package:flutter_test/flutter_test.dart';
import 'package:rozkladka_common/rozkladka_common.dart';

void main() {
  StockRow row(double i, double o, String at) => StockRow(
    date: '2026-11-28',
    document: 'Накладна № 1',
    counterparty: 'Склад',
    inQty: i,
    outQty: o,
    createdAt: at,
  );

  test('залишок наростає за рядками', () {
    expect(runningBalances([row(10, 0, ''), row(0, 3, ''), row(5, 0, '')]), [
      10,
      7,
      12,
    ]);
  });

  test('контроль — перша передача знімка після внесення рядка', () {
    final r = row(1, 0, '2026-11-28T10:00:00');
    expect(controlFor(r, ['2026-11-28T09:00:00']), isNull);
    expect(
      controlFor(r, [
        '2026-11-28T09:00:00',
        '2026-11-29T08:00:00',
        '2026-11-28T12:00:00',
      ]),
      DateTime.parse('2026-11-28T12:00:00'),
    );
    final s = addSnapshotExport(
      addSnapshotExport(null, DateTime(2026, 11, 28)),
      DateTime(2026, 11, 29),
    );
    expect(readSnapshotExports(s), hasLength(2));
  });

  test('дорогоцінні метали — у JSON і назад', () {
    const m = [PreciousMetal('золото', 0.5), PreciousMetal('срібло', 2)];
    final back = PreciousMetal.decode(PreciousMetal.encode(m));
    expect(back.map((x) => (x.name, x.grams)), [
      ('золото', 0.5),
      ('срібло', 2.0),
    ]);
    expect(PreciousMetal.encode(const []), isNull);
  });
}
