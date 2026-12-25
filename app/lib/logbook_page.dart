// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import 'ascii.dart';
import 'controller.dart';
import 'logbook.dart';
import 'map_page.dart';

class LogbookPage extends StatelessWidget {
  const LogbookPage({super.key, required this.controller});
  final Controller controller;

  Future<void> _export(BuildContext context, {required bool share}) async {
    final messenger = ScaffoldMessenger.of(context);
    final now = DateTime.now().toUtc();
    final name = 'SignalQuest_${adifDate(now)}.adi';
    final file = utf8.encode(toAdif(controller.logbook.contacts));
    String? result;
    try {
      if (share) {
        await controller.platform.shareFile(name, file);
      } else if (await controller.platform.saveFile(name, file)) {
        result = '${controller.logbook.contacts.length} contacts exported';
      }
    } on Exception catch (e) {
      result = 'Export failed: $e';
    }
    if (result != null) {
      messenger.showSnackBar(SnackBar(content: Text(result)));
    }
  }

  void _open(BuildContext context, {int? index}) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ContactPage(controller: controller, index: index),
    ),
  );

  static String _when(Contact c) {
    final d = c['QSO_DATE'] ?? '', t = c['TIME_ON'] ?? '';
    if (d.length < 8 || t.length < 4) return '$d $t';
    return '${d.substring(0, 4)}-${d.substring(4, 6)}-${d.substring(6, 8)} '
        '${t.substring(0, 2)}:${t.substring(2, 4)}';
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final all = controller.logbook.contacts;
      return Scaffold(
        appBar: AppBar(
          title: Text('Logbook (${all.length})'),
          actions: [
            PopupMenuButton<bool>(
              enabled: all.isNotEmpty,
              tooltip: 'Export ADIF',
              icon: const Icon(Icons.ios_share),
              onSelected: (share) => _export(context, share: share),
              itemBuilder: (_) => const [
                PopupMenuItem(value: false, child: Text('Save ADIF file')),
                PopupMenuItem(value: true, child: Text('Share ADIF file')),
              ],
            ),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => _open(context),
          icon: const Icon(Icons.add),
          label: const Text('Log contact'),
        ),
        body: all.isEmpty
            ? const Center(child: Text('No contacts yet'))
            : ListView.builder(
                padding: const EdgeInsets.only(bottom: 88),
                itemCount: all.length,
                itemBuilder: (context, i) {
                  final index = all.length - 1 - i; // newest first
                  final c = all[index];
                  return ListTile(
                    title: Text(
                      [c['CALL'], c['NAME']].nonNulls.join('  ').trim(),
                    ),
                    subtitle: Text(
                      [
                        '${_when(c)} UTC',
                        c['BAND'],
                        if ((c['SUBMODE'] ?? '').isEmpty)
                          c['MODE']
                        else
                          c['SUBMODE'],
                      ].nonNulls.where((s) => s.isNotEmpty).join('  ·  '),
                    ),
                    trailing: Text(
                      '${c['RST_SENT'] ?? ''}\n${c['RST_RCVD'] ?? ''}',
                      textAlign: TextAlign.end,
                    ),
                    onTap: () => _open(context, index: index),
                  );
                },
              ),
      );
    },
  );
}

/// Edits the contact in progress, or a logged one when [index] is given.
class ContactPage extends StatefulWidget {
  const ContactPage({super.key, required this.controller, this.index});
  final Controller controller;
  final int? index;

  @override
  State<ContactPage> createState() => _ContactPageState();
}

class _ContactPageState extends State<ContactPage> {
  final _form = GlobalKey<FormState>();
  late final Contact _fields;
  late String _when;

  Controller get c => widget.controller;
  bool get _isNew => widget.index == null;

  @override
  void initState() {
    super.initState();
    if (widget.index case final i?) {
      _fields = {...c.logbook.contacts[i]};
      _when = LogbookPage._when(_fields);
    } else {
      _fields = {
        ...c.qso,
        'MODE': c.mode?.adif ?? '',
        'SUBMODE': c.mode?.adifSubmode ?? '',
      };
      final start = c.qsoStart ?? DateTime.now().toUtc();
      _when = start.toIso8601String().substring(0, 16).replaceFirst('T', ' ');
    }
  }

  static DateTime? _parseWhen(String s) {
    final m = RegExp(r'^(\d{4})-(\d\d)-(\d\d) (\d\d):(\d\d)$')
        .firstMatch(s.trim());
    if (m == null) return null;
    final v = [for (var i = 1; i <= 5; i++) int.parse(m[i]!)];
    final t = DateTime.utc(v[0], v[1], v[2], v[3], v[4]);
    // DateTime accepts 31 February and 25 o'clock and moves them
    return t.month == v[1] && t.day == v[2] && t.hour == v[3] ? t : null;
  }

  static double? _mhz(String s) => double.tryParse(s.replaceAll(',', '.'));

  void _save() {
    if (!_form.currentState!.validate()) return;
    final when = _parseWhen(_when)!;
    final f = {..._fields};
    final mhz = _mhz(f['FREQ'] ?? '');
    if (mhz != null) {
      f['FREQ'] = f['FREQ']!.trim().replaceAll(',', '.');
      f['BAND'] = bandOf(mhz);
    } else if (_isNew) {
      f.remove('BAND');
    }
    f['QSO_DATE'] = adifDate(when);
    // Keep the seconds of a contact that was not moved
    final time = adifTime(when);
    if (!(f['TIME_ON'] ?? '').startsWith(time.substring(0, 4))) {
      f['TIME_ON'] = time;
    }
    if (_isNew) {
      c.logQso(f);
    } else {
      c.replaceContact(widget.index!, f);
    }
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('${f['CALL']} saved')));
    Navigator.pop(context);
  }

  Future<void> _delete() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete the contact with ${_fields['CALL']}?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    Navigator.pop(context);
    c.replaceContact(widget.index!, null);
  }

  Widget _field(
    String name,
    String label, {
    String? Function(String)? check,
    bool upper = false,
    TextInputType? keyboard,
    String? hint,
    int maxLines = 1,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: TextFormField(
      key: Key(name),
      initialValue: _fields[name],
      onChanged: (v) {
        _fields[name] = v.trim();
        if (_isNew) c.setQso(name, v);
      },
      validator: check == null ? null : (v) => check((v ?? '').trim()),
      autocorrect: false,
      maxLines: maxLines,
      keyboardType: keyboard,
      textCapitalization: upper
          ? TextCapitalization.characters
          : TextCapitalization.sentences,
      inputFormatters: [
        if (name == 'CALL')
          const CallsignFormatter()
        else if (upper)
          const UpperCaseFormatter()
        else
          const AsciiFormatter(),
      ],
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        border: const OutlineInputBorder(),
        isDense: true,
      ),
    ),
  );

  Widget _pair(Widget a, Widget b) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(child: a),
      const SizedBox(width: 12),
      Expanded(child: b),
    ],
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(_isNew ? 'Log contact' : 'Edit contact'),
      actions: [
        IconButton(
          tooltip: 'Map',
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => MapPage(controller: c, contact: _fields),
            ),
          ),
          icon: const Icon(Icons.public),
        ),
        if (!_isNew)
          IconButton(
            tooltip: 'Delete',
            onPressed: _delete,
            icon: const Icon(Icons.delete_outline),
          ),
        Padding(
          padding: const EdgeInsets.only(right: 12),
          child: FilledButton(onPressed: _save, child: const Text('Save')),
        ),
      ],
    ),
    body: Form(
      key: _form,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        child: Column(
          children: [
            _field(
              'CALL',
              'Callsign',
              upper: true,
              check: (v) => v.isEmpty ? 'Enter the callsign' : null,
            ),
            _pair(
              _field('RST_SENT', 'RST sent', keyboard: TextInputType.number),
              _field(
                'RST_RCVD',
                'RST received',
                keyboard: TextInputType.number,
              ),
            ),
            _field('NAME', 'Name'),
            _pair(
              _field('QTH', 'QTH'),
              _field('GRIDSQUARE', 'Locator', hint: 'JJ00aa'),
            ),
            _field('COUNTRY', 'Country'),
            _pair(
              _field(
                'FREQ',
                'Radio frequency (MHz)',
                hint: '14.070',
                keyboard: const TextInputType.numberWithOptions(decimal: true),
                check: (v) =>
                    v.isEmpty || (_mhz(v) ?? 0) > 0 ? null : 'Not a frequency',
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: TextFormField(
                  key: const Key('when'),
                  initialValue: _when,
                  onChanged: (v) => _when = v,
                  validator: (v) => _parseWhen(v ?? '') == null
                      ? 'Use YYYY-MM-DD HH:MM'
                      : null,
                  decoration: const InputDecoration(
                    labelText: 'Start (UTC)',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
            ),
            _pair(
              _field('MODE', 'Mode', upper: true),
              _field('SUBMODE', 'Submode', upper: true),
            ),
            _field('NOTES', 'Notes', maxLines: 3),
          ],
        ),
      ),
    ),
  );
}
