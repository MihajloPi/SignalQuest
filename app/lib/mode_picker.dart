// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:material_ui/material_ui.dart';

import 'engine.dart';

/// What a mode carries.
enum ModeKind {
  text('Text'),
  images('Images'),
  mixed('Mixed'),
  other('Other');

  const ModeKind(this.label);
  final String label;

  static ModeKind of(Mode mode) => switch (mode.group) {
    'SSTV' || 'WEFAX' => images,
    // Radiograms: text with pictures in between.
    'MFSK' || 'THOR' || 'IFKP' || 'FSQ' || 'KG-STV' => mixed,
    'Measurement' || 'Waterfall only' => other,
    _ => text,
  };
}

/// A sheet to choose a mode, which it returns.
class ModePicker extends StatefulWidget {
  const ModePicker({
    super.key,
    required this.modes,
    required this.current,
    this.label,
  });
  final List<Mode> modes;
  final int current;

  /// The text for a mode, if not its name.
  final String Function(Mode)? label;

  @override
  State<ModePicker> createState() => _ModePickerState();
}

class _ModePickerState extends State<ModePicker> {
  late ModeKind _kind =
      widget.modes
          .where((m) => m.id == widget.current)
          .map(ModeKind.of)
          .firstOrNull ??
      ModeKind.text;

  @override
  Widget build(BuildContext context) {
    final groups = <String, List<Mode>>{};
    for (final mode in widget.modes) {
      if (ModeKind.of(mode) == _kind) {
        groups.putIfAbsent(mode.group, () => []).add(mode);
      }
    }
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      maxChildSize: 0.95,
      builder: (context, scroll) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
            child: SegmentedButton<ModeKind>(
              showSelectedIcon: false,
              segments: [
                for (final kind in ModeKind.values)
                  if (widget.modes.any((m) => ModeKind.of(m) == kind))
                    ButtonSegment(value: kind, label: Text(kind.label)),
              ],
              selected: {_kind},
              onSelectionChanged: (s) => setState(() => _kind = s.single),
            ),
          ),
          if (_kind == ModeKind.mixed)
            const Padding(
              padding: EdgeInsets.all(4),
              child: Text('Text with pictures, for example radiograms'),
            ),
          Expanded(
            child: ListView(
              key: ValueKey(_kind),
              controller: scroll,
              children: [for (final group in groups.entries) _group(group)],
            ),
          ),
        ],
      ),
    );
  }

  Widget _group(MapEntry<String, List<Mode>> group) {
    if (group.value.length == 1) {
      final mode = group.value.single;
      return ListTile(
        title: Text(group.key),
        selected: mode.id == widget.current,
        onTap: () => Navigator.pop(context, mode),
      );
    }
    return ExpansionTile(
      title: Text(group.key),
      initiallyExpanded: group.value.any((m) => m.id == widget.current),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      expandedAlignment: Alignment.topLeft,
      children: [
        Wrap(
          spacing: 8,
          children: [
            for (final mode in group.value)
              ChoiceChip(
                label: Text(widget.label?.call(mode) ?? mode.name),
                selected: mode.id == widget.current,
                onSelected: (_) => Navigator.pop(context, mode),
              ),
          ],
        ),
      ],
    );
  }
}
