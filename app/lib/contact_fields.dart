// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:material_ui/material_ui.dart';

import 'ascii.dart';
import 'controller.dart';
import 'logbook_page.dart';
import 'map_page.dart';

/// The callsign of the other station and the report for it, which layouts put
/// on the picture.
class ContactFields extends StatefulWidget {
  const ContactFields({super.key, required this.controller});
  final Controller controller;

  @override
  State<ContactFields> createState() => _ContactFieldsState();
}

class _ContactFieldsState extends State<ContactFields> {
  Controller get c => widget.controller;

  late final _call = TextEditingController(text: c.qso['CALL']);
  late final _report = TextEditingController(text: c.qso['RST_SENT']);

  @override
  void initState() {
    super.initState();
    c.addListener(_show);
  }

  @override
  void dispose() {
    c.removeListener(_show);
    _call.dispose();
    _report.dispose();
    super.dispose();
  }

  /// They also change when a callsign is received or the contact is logged.
  void _show() {
    final call = c.qso['CALL']!, report = c.qso['RST_SENT']!;
    if (_call.text.trim() != call) _call.text = call;
    if (_report.text.trim() != report) _report.text = report;
  }

  void _set(String field, String value) =>
      c.composer.update(() => c.setQso(field, value));

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        flex: 3,
        child: TextField(
          key: const Key('picture call'),
          controller: _call,
          textCapitalization: TextCapitalization.characters,
          inputFormatters: const [CallsignFormatter()],
          onChanged: (v) => _set('CALL', v),
          onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
          autocorrect: false,
          decoration: const InputDecoration(
            labelText: 'Their callsign',
            isDense: true,
          ),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        flex: 2,
        child: TextField(
          key: const Key('picture report'),
          controller: _report,
          keyboardType: TextInputType.number,
          inputFormatters: const [AsciiFormatter()],
          onChanged: (v) => _set('RST_SENT', v),
          onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
          decoration: const InputDecoration(
            labelText: 'Their RST',
            isDense: true,
          ),
        ),
      ),
      IconButton(
        tooltip: 'Log this contact',
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => ContactPage(controller: c)),
        ),
        icon: const Icon(Icons.post_add),
      ),
      IconButton(
        tooltip: 'Map',
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => MapPage(controller: c, contact: c.qso),
          ),
        ),
        icon: const Icon(Icons.public),
      ),
    ],
  );
}
