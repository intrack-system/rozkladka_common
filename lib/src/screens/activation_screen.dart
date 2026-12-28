import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../activation.dart';
import '../activation_service.dart';
import '../device_code.dart';
import 'qr_code_views.dart';

String _date(DateTime d) {
  final l = d.toLocal();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(l.day)}.${two(l.month)}.${l.year}';
}

/// «Застосунок не активовано» з кодом телефона або картка чинного доступу.
class ActivationScreen extends StatefulWidget {
  final ActivationService service;

  const ActivationScreen({super.key, required this.service});

  @override
  State<ActivationScreen> createState() => _ActivationScreenState();
}

class _ActivationScreenState extends State<ActivationScreen> {
  Future<String>? _code;
  String? _codeFor;
  String? _error;

  /// Код перераховується, лише коли змінилось ПІБ.
  Future<String> get _currentCode {
    final name = widget.service.personName;
    if (_code == null || _codeFor != name) {
      _codeFor = name;
      _code = widget.service.deviceCode();
    }
    return _code!;
  }

  Future<void> _apply(String? token) async {
    if (token == null) return;
    try {
      await widget.service.activate(token);
      setState(() => _error = null);
    } on ActivationException catch (e) {
      setState(() => _error = e.message);
    }
  }

  /// Один QR-код або серія (великий список особового складу); з камери чи
  /// з фото.
  Future<void> _scan() async {
    final data = await Navigator.of(context).push<List<int>>(
      MaterialPageRoute(
        builder: (_) => const QrSeriesScanScreen(
          title: 'QR-код активації',
          acceptSingle: true,
        ),
      ),
    );
    if (data != null) await _apply(utf8.decode(data, allowMalformed: true));
  }

  Future<void> _openFile() async {
    final picked = await FilePicker.platform.pickFiles(withData: true);
    final file = picked?.files.single;
    if (file == null) return;
    final bytes = file.bytes ?? await File(file.path!).readAsBytes();
    await _apply(utf8.decode(bytes, allowMalformed: true));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Активація застосунку')),
      body: ListenableBuilder(
        listenable: widget.service,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (widget.service.activation case final a?)
              _ActivationCard(service: widget.service, activation: a)
            else if (widget.service.personName == null)
              _PersonNameForm(service: widget.service)
            else
              _NotActivated(service: widget.service, code: _currentCode),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            if (widget.service.isActivated ||
                widget.service.personName != null) ...[
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _scan,
                icon: const Icon(Icons.qr_code_scanner),
                label: const Text('Сканувати QR-код'),
              ),
              const SizedBox(height: 8),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 4),
                child: Text(
                  'QR-код надіслали на цей телефон (пошта, WhatsApp)? Збережіть '
                  'зображення й на екрані сканування натисніть значок зображення '
                  '(для серії — оберіть усі зображення).',
                ),
              ),
              OutlinedButton.icon(
                onPressed: _openFile,
                icon: const Icon(Icons.file_open),
                label: const Text('Відкрити файл активації'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Перший крок (InTrack 1.143.0): ПІБ особи, що експлуатує застосунок. З
/// нього — кількість букв у коді телефона; саме ПІБ з телефона не йде.
class _PersonNameForm extends StatefulWidget {
  final ActivationService service;

  /// Відкрито окремою сторінкою («Змінити ПІБ») — закрити після підтвердження.
  final bool popOnDone;

  const _PersonNameForm({required this.service, this.popOnDone = false});

  @override
  State<_PersonNameForm> createState() => _PersonNameFormState();
}

class _PersonNameFormState extends State<_PersonNameForm> {
  final _form = GlobalKey<FormState>();
  final _parts = List.generate(3, (_) => TextEditingController());

  @override
  void initState() {
    super.initState();
    final words = (widget.service.personName ?? '').split(' ');
    for (var i = 0; i < 3 && i < words.length; i++) {
      _parts[i].text = words[i];
    }
  }

  @override
  void dispose() {
    for (final c in _parts) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _confirm() async {
    if (!_form.currentState!.validate()) return;
    await widget.service.setPersonName(
      _parts.map((c) => c.text.trim()).where((t) => t.isNotEmpty).join(' '),
    );
    if (widget.popOnDone && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    // Одне слово без пробілів: прізвище з дефісом чи апострофом — можна.
    String? word(String? v, {bool required = true}) {
      final t = (v ?? '').trim();
      if (t.isEmpty) return required ? 'Обов\'язкове поле' : null;
      return t.contains(' ') ? 'Одним словом, без пробілів' : null;
    }

    const labels = ['Прізвище', 'Ім\'я', 'По батькові (якщо є)'];
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Хто користуватиметься застосунком',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          const Text(
            'Введіть своє прізвище, ім\'я та по батькові. Вони лишаються на '
            'цьому телефоні; у коді телефона — лише кількість букв, за якою '
            'посадова особа перевірить, що QR-код видається саме вам.',
          ),
          for (var i = 0; i < 3; i++)
            TextFormField(
              controller: _parts[i],
              decoration: InputDecoration(labelText: labels[i]),
              textCapitalization: TextCapitalization.words,
              validator: (v) => word(v, required: i < 2),
            ),
          const SizedBox(height: 16),
          FilledButton(onPressed: _confirm, child: const Text('Підтвердити')),
        ],
      ),
    );
  }
}

class _NotActivated extends StatelessWidget {
  final ActivationService service;
  final Future<String> code;

  const _NotActivated({required this.service, required this.code});

  /// ПІБ закріплене за кодом: змінене дає новий код і потребує нового QR.
  Future<void> _changeName(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Змінити ПІБ?'),
        content: const Text(
          'Код телефона зміниться. QR-код, виданий на поточний код, не '
          'відкриється — новий код треба знову передати посадовій особі.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Скасувати'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Змінити'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('ПІБ')),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [_PersonNameForm(service: service, popOnDone: true)],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Застосунок не активовано', style: theme.textTheme.titleLarge),
        const SizedBox(height: 8),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Особа'),
          subtitle: Text(service.personName ?? ''),
          trailing: TextButton(
            onPressed: () => _changeName(context),
            child: const Text('Змінити ПІБ'),
          ),
        ),
        const Text(
          'Передайте код телефона посадовій особі, що веде облік майна. '
          'Вона видасть QR-код активації (або файл), який відкривається тут.',
        ),
        const SizedBox(height: 16),
        FutureBuilder(
          future: code,
          builder: (context, snap) {
            final text = snap.hasData ? formatDeviceCode(snap.data!) : null;
            return Column(
              children: [
                SelectableText(
                  text ?? '…',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontFamily: 'monospace',
                    letterSpacing: 2,
                  ),
                ),
                if (text != null) ...[
                  const SizedBox(height: 12),
                  QrSeriesView(codes: [text]),
                  TextButton.icon(
                    onPressed: () => shareQrCodes(
                      [text],
                      'код_телефона_$text',
                      text: 'Код телефона: $text',
                    ),
                    icon: const Icon(Icons.share),
                    label: const Text('Надіслати код (пошта, WhatsApp)'),
                  ),
                ],
              ],
            );
          },
        ),
      ],
    );
  }
}

class _ActivationCard extends StatelessWidget {
  final ActivationService service;
  final Activation activation;

  const _ActivationCard({required this.service, required this.activation});

  @override
  Widget build(BuildContext context) {
    final a = activation;
    Widget row(String label, String value) =>
        ListTile(dense: true, title: Text(label), subtitle: Text(value));
    return Card(
      child: Column(
        children: [
          if (service.isLocked) const ActivationLockedBanner(),
          row('Особа', a.personName),
          if (a.position.isNotEmpty) row('Посада', a.position),
          // Підрозділ (InTrack 1.143.0) — у QR-коді є, на екрані не показується.
          if (a.self case final me?) row('Номер у списку', '${me.id}'),
          if (a.staff.isNotEmpty)
            row('Особовий склад у списку', '${a.staff.length}'),
          row('Дозвіл діє до', _date(a.expiresAt)),
          row('Код телефона', formatDeviceCode(a.deviceCode)),
          SwitchListTile(
            title: const Text('Відбиток або PIN на знімок'),
            value: service.askAuth,
            onChanged: service.setAskAuth,
          ),
        ],
      ),
    );
  }
}

/// Показується, коли доступ закінчився.
class ActivationLockedBanner extends StatelessWidget {
  const ActivationLockedBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      color: scheme.errorContainer,
      padding: const EdgeInsets.all(12),
      child: Text(
        'Дозвіл закінчився: місяць можна переглядати й зберігати знімок, '
        'вносити зміни не можна (крім напрацювання). Потрібен новий QR-код '
        'від посадової особи, що веде облік майна.',
        style: TextStyle(color: scheme.onErrorContainer),
      ),
    );
  }
}
