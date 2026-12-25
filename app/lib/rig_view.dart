// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'rig.dart';

/// The frequency and mode of the radio; a tap changes them.
class RigBar extends StatelessWidget {
  const RigBar({super.key, required this.rig});
  final Rig rig;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: rig,
    builder: (context, _) {
      if (!rig.enabled) return const SizedBox.shrink();
      final color = rig.error.isEmpty
          ? null
          : Theme.of(context).colorScheme.error;
      return InkWell(
        key: const Key('rig'),
        onTap: rig.connected
            ? () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                showDragHandle: true,
                builder: (_) => _RigSheet(rig: rig),
              )
            : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            children: [
              Icon(Icons.settings_input_antenna, size: 18, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  describeRig(rig),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: color),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

String describeRig(Rig rig) {
  if (rig.error.isNotEmpty) return rig.error;
  if (rig.host.isEmpty) return 'Enter the address of rigctld in Settings';
  final hz = rig.frequency;
  if (!rig.connected || hz == null) return 'Connecting to rigctld…';
  return '${megahertz(hz)} MHz  ${rig.mode}';
}

class _RigSheet extends StatefulWidget {
  const _RigSheet({required this.rig});
  final Rig rig;

  @override
  State<_RigSheet> createState() => _RigSheetState();
}

class _RigSheetState extends State<_RigSheet> {
  Rig get rig => widget.rig;

  late final _frequency = TextEditingController(
    text: rig.frequency == null ? '' : megahertz(rig.frequency!),
  );
  String? _error;

  @override
  void dispose() {
    _frequency.dispose();
    super.dispose();
  }

  Future<void> _show(Future<String?> change) async {
    final error = await change;
    if (mounted) setState(() => _error = error);
  }

  void _setFrequency() {
    final hz = parseMegahertz(_frequency.text);
    if (hz == null) {
      setState(() => _error = 'Enter the frequency in MHz, such as 14.070');
    } else {
      _show(rig.setFrequency(hz));
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: ListenableBuilder(
        listenable: rig,
        builder: (context, _) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              describeRig(rig),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('rig_frequency'),
                    controller: _frequency,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp('[0-9.,]')),
                    ],
                    // A new number replaces the old one.
                    onTap: () => _frequency.selection = TextSelection(
                      baseOffset: 0,
                      extentOffset: _frequency.text.length,
                    ),
                    onSubmitted: (_) => _setFrequency(),
                    decoration: const InputDecoration(
                      labelText: 'Frequency (MHz)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                FilledButton(
                  key: const Key('rig_set'),
                  onPressed: _setFrequency,
                  child: const Text('Set'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              children: [
                for (final mode in Rig.modes)
                  ChoiceChip(
                    label: Text(mode),
                    selected: rig.mode == mode,
                    onSelected: (_) => _show(rig.setMode(mode)),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            const Text('PKTUSB is the data mode that most digital modes use.'),
            if (_error case final error?)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

/// The connection, in Settings.
class RigSettings extends StatelessWidget {
  const RigSettings({super.key, required this.rig});
  final Rig rig;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: rig,
    builder: (context, _) => Column(
      children: [
        SwitchListTile(
          key: const Key('rig_on'),
          title: const Text('Control the radio'),
          subtitle: Text(
            rig.enabled
                ? describeRig(rig)
                : 'Through rigctld, a part of Hamlib, on a computer that is '
                      'connected to the radio',
          ),
          value: rig.enabled,
          onChanged: (on) => rig.configure(enabled: on),
        ),
        if (rig.enabled) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Row(
              children: [
                Expanded(
                  flex: 3,
                  child: _field(
                    'rig_host',
                    'Address of the computer',
                    rig.host,
                    TextInputType.url,
                    (text) => rig.configure(host: text),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _field(
                    'rig_port',
                    'Port',
                    '${rig.port}',
                    TextInputType.number,
                    (text) {
                      final port = int.tryParse(text);
                      if (port != null && port > 0 && port < 65536) {
                        rig.configure(port: port);
                      }
                    },
                  ),
                ),
              ],
            ),
          ),
          SwitchListTile(
            key: const Key('rig_ptt'),
            title: const Text('Switch to transmit (PTT)'),
            subtitle: const Text(
              'Turn it off if VOX or a cable switches the radio',
            ),
            value: rig.controlsPtt,
            onChanged: (on) => rig.configure(controlsPtt: on),
          ),
        ],
      ],
    ),
  );

  /// Connects when the entry is finished, not after every letter.
  Widget _field(
    String key,
    String label,
    String value,
    TextInputType type,
    void Function(String) onDone,
  ) => _DoneField(
    key: Key(key),
    label: label,
    value: value,
    type: type,
    onDone: onDone,
  );
}

class _DoneField extends StatefulWidget {
  const _DoneField({
    super.key,
    required this.label,
    required this.value,
    required this.type,
    required this.onDone,
  });
  final String label;
  final String value;
  final TextInputType type;
  final void Function(String) onDone;

  @override
  State<_DoneField> createState() => _DoneFieldState();
}

class _DoneFieldState extends State<_DoneField> {
  late final _text = TextEditingController(text: widget.value);
  late String _done = widget.value;

  void _finish() {
    if (_text.text == _done) return;
    _done = _text.text;
    widget.onDone(_done);
  }

  @override
  void deactivate() {
    // Leaving the page also finishes the entry; not while it is torn down.
    WidgetsBinding.instance.addPostFrameCallback((_) => _finishLate());
    super.deactivate();
  }

  String? _last;
  void _finishLate() {
    final text = _last;
    if (!mounted && text != null && text != _done) widget.onDone(text);
  }

  @override
  void dispose() {
    _last = _text.text;
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    onFocusChange: (focused) {
      if (!focused) _finish();
    },
    child: TextField(
      controller: _text,
      keyboardType: widget.type,
      autocorrect: false,
      enableSuggestions: false,
      onSubmitted: (_) => _finish(),
      decoration: InputDecoration(
        labelText: widget.label,
        border: const OutlineInputBorder(),
      ),
    ),
  );
}
