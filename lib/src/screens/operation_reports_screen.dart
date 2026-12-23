import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../activation.dart';
import '../activation_service.dart';
import '../operation_reports.dart';

String _two(int v) => v.toString().padLeft(2, '0');

String _stamp(DateTime t) {
  final l = t.toLocal();
  return '${_two(l.day)}.${_two(l.month)}.${l.year} '
      '${_two(l.hour)}:${_two(l.minute)}';
}

String _num(double v) =>
    v == v.roundToDouble() ? '${v.toInt()}' : v.toString().replaceAll('.', ',');

/// Звіти після операцій: таблиця майна по кожній операції й запис усіх звітів
/// на облікову флешку.
class OperationReportsScreen extends StatelessWidget {
  final OperationReports reports;

  /// Назва застосунку для імені файла.
  final String fileTitle;

  const OperationReportsScreen({
    super.key,
    required this.reports,
    required this.fileTitle,
  });

  Future<void> _write(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final activation = ActivationService.current;
    if (activation == null || !activation.isActivated) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Застосунок не активовано')),
      );
      return;
    }
    try {
      final bytes = await activation.sealReports(reports);
      final now = DateTime.now();
      final name =
          '${fileTitle}_звіти_${now.year}-${_two(now.month)}-${_two(now.day)}'
          '_${_two(now.hour)}${_two(now.minute)}.rzr';
      final path = await FilePicker.platform.saveFile(
        dialogTitle: 'Запис звітів на флешку',
        fileName: name,
        bytes: bytes,
      );
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            path == null ? 'Запис скасовано' : 'Звіти записано: $name',
          ),
        ),
      );
    } on ActivationException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: reports,
      builder: (context, _) {
        final items = reports.items.reversed.toList();
        final open = reports.unsubmitted.length;
        return Scaffold(
          appBar: AppBar(title: const Text('Звіти після операцій')),
          body: items.isEmpty
              ? const Center(child: Text('Звітів немає'))
              : ListView(
                  padding: const EdgeInsets.all(12),
                  children: [
                    Text(
                      open == 0
                          ? 'Усі звіти здано'
                          : 'Не здано звітів: $open. Звіт вважається зданим '
                                'через $reportSubmitDays днів після запису на '
                                'флешку.',
                    ),
                    const SizedBox(height: 8),
                    for (final r in items) _ReportCard(report: r),
                  ],
                ),
          floatingActionButton: items.isEmpty
              ? null
              : FloatingActionButton.extended(
                  onPressed: () => _write(context),
                  icon: const Icon(Icons.usb),
                  label: const Text('Записати на флешку'),
                ),
        );
      },
    );
  }
}

class _ReportCard extends StatelessWidget {
  final OperationReport report;

  const _ReportCard({required this.report});

  @override
  Widget build(BuildContext context) {
    final written = report.writtenAt;
    final state = written == null
        ? 'не записано на флешку'
        : report.submitted(DateTime.now())
        ? 'здано'
        : 'записано ${_stamp(written)}';
    return Card(
      child: ExpansionTile(
        title: Text('№ ${report.number} · ${report.title}'),
        subtitle: Text('${_stamp(report.time)} · $state'),
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              columns: const [
                DataColumn(label: Text('Інв. №')),
                DataColumn(label: Text('Найменування')),
                DataColumn(label: Text('Зав. №')),
                DataColumn(label: Text('К-сть'), numeric: true),
                DataColumn(label: Text('')),
              ],
              rows: [
                for (final row in report.rows)
                  DataRow(
                    cells: [
                      DataCell(Text(row.inventoryNumber ?? '')),
                      DataCell(Text(row.name)),
                      DataCell(Text(row.serialNumber ?? '')),
                      DataCell(Text('${_num(row.quantity)} ${row.unit}')),
                      DataCell(Text(row.gone ? 'вибуло' : '')),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
