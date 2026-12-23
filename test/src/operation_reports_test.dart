import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rozkladka_common/src/operation_reports.dart';

void main() {
  late Directory dir;
  var now = DateTime(2026, 12, 1);
  OperationReports make() =>
      OperationReports(dir: () async => dir, now: () => now);

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('reports');
    now = DateTime(2026, 12, 1);
  });
  tearDown(() => dir.delete(recursive: true));

  const row = ReportRow(
    uid: 'u1',
    name: 'Маршрутизатор',
    inventoryNumber: '101',
  );

  test('номери наскрізні й переживають перезапуск', () async {
    final a = make();
    await a.load();
    expect((await a.add(title: 'Передача', rows: [row]))!.number, 1);
    expect(await a.add(title: 'Порожньо', rows: []), isNull);
    final b = make();
    await b.load();
    expect((await b.add(title: 'ТО', rows: [row]))!.number, 2);
    expect(b.items.map((r) => r.number), [1, 2]);
  });

  test(
    'здано через 5 днів після запису, видаляється після знімка + 5 днів',
    () async {
      final r = make();
      await r.load();
      await r.add(title: 'Передача', rows: [row]);
      expect(r.unsubmitted, hasLength(1));
      await r.markWritten();
      now = now.add(const Duration(days: 4));
      expect(r.unsubmitted, hasLength(1));
      now = now.add(const Duration(days: 1));
      expect(r.unsubmitted, isEmpty);
      expect(r.items, hasLength(1), reason: 'здано, але ще не звірено знімком');

      await r.add(title: 'ТО', rows: [row]);
      await r.coverBySnapshot(1);
      now = now.add(const Duration(days: 5));
      final again = make();
      await again.load();
      expect(again.items.map((x) => x.number), [2]);
    },
  );

  test('вміст для флешки — усі звіти без службового стану', () async {
    final r = make();
    await r.load();
    await r.add(
      title: 'Передача',
      rows: [row],
      full: [
        {'k': 1},
      ],
    );
    await r.markWritten();
    final m = jsonDecode(utf8.decode(r.payload('rozkladka_e')));
    expect(m['app'], 'rozkladka_e');
    expect(m['reports'][0]['n'], 1);
    expect(m['reports'][0]['rows'][0]['inv'], '101');
    expect(m['reports'][0]['full'], [
      {'k': 1},
    ]);
    expect(m['reports'][0].containsKey('written'), isFalse);
  });
}
