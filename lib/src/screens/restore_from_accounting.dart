import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../activation.dart';
import '../activation_service.dart';
import '../restore_file.dart';

/// Відновлення бази з файла InTrack (`.rzv` з облікової флешки): вибір файла,
/// перевірка, підтвердження, заміна бази. [apply] отримує шлях до тимчасової
/// копії бази й звіти після неї: замінює базу застосунку й накладає звіти.
/// Кидає [FormatException] з причиною, якщо базу замінити не вдалося.
Future<void> restoreFromAccounting(
  BuildContext context, {
  required ActivationService service,
  required Future<void> Function(String dbPath, List<RestoreReport> reports)
  apply,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  void say(String text) =>
      messenger.showSnackBar(SnackBar(content: Text(text)));

  final picked = await FilePicker.platform.pickFiles(type: FileType.any);
  final path = picked?.files.single.path;
  if (path == null) return;
  final RestorePack pack;
  try {
    pack = service.openRestore(await File(path).readAsBytes());
  } on ActivationException catch (e) {
    say(e.message);
    return;
  }
  if (!context.mounted) return;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Відновити базу з файла обліку майна?'),
      content: Text(
        'Усі дані на цьому телефоні буде замінено останньою базою з обліку '
        'майна${pack.reports.isEmpty ? '' : ' і звітами після неї (${pack.reports.length})'}. '
        'Файл приймається один раз.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Скасувати'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Відновити'),
        ),
      ],
    ),
  );
  if (confirmed != true) return;
  final copy = File(
    p.join((await getTemporaryDirectory()).path, 'restore_from_accounting.db'),
  );
  try {
    await copy.writeAsBytes(pack.db, flush: true);
    await apply(copy.path, pack.reports);
    await service.markRestored();
    say('Базу відновлено');
  } on FormatException catch (e) {
    say(e.message);
  } finally {
    if (await copy.exists()) await copy.delete();
  }
}
