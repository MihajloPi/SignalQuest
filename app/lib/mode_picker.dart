// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:material_ui/material_ui.dart';

import 'controller.dart';
import 'engine.dart';
import 'file_modes.dart';

/// What a mode carries.
enum ModeKind {
  text('Text'),
  images('Images'),
  mixed('Mixed'),
  other('Other');

  const ModeKind(this.label);
  final String label;

  static ModeKind of(Mode mode) => switch (mode.group) {
    'SSTV' || 'WEFAX' || 'APT' => images,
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
    this.controller,
  });
  final List<Mode> modes;
  final int current;

  /// The text for a mode, if not its name.
  final String Function(Mode)? label;

  /// Shows the settings of RTTY custom and KG-STV with the modes, if not null.
  final Controller? controller;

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
                    ButtonSegment(
                      value: kind,
                      // Large letters must not break a word.
                      label: FittedBox(child: Text(kind.label, maxLines: 1)),
                    ),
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
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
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
        if (widget.controller case final controller?
            when group.value.any((m) => m.name == customRtty))
          _RttySettings(controller),
        if (widget.controller case final controller? when group.key == 'KG-STV')
          _KgStvSettings(controller),
        if (widget.controller case final controller? when group.key == 'APT')
          _AptSettings(controller),
        if (widget.controller case final controller? when group.key == 'SSTV')
          _SstvSettings(controller),
      ],
    );
  }
}

/// How pictures are received, as in MMSSTV.
class _SstvSettings extends StatelessWidget {
  const _SstvSettings(this.controller);
  final Controller controller;

  static const _detectors = [
    (2.0, 'Hilbert transform', 'Best for good signals'),
    (0.0, 'PLL', 'Phase-locked loop'),
    (1.0, 'Zero crossing', 'Best for noisy signals'),
  ];

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final detector = controller.options['sstv_detector'];
      return Column(
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Detector'),
            subtitle: Text(_detectors.firstWhere((d) => d.$1 == detector).$3),
            trailing: DropdownButton<double>(
              key: const Key('sstv_detector'),
              value: detector,
              items: [
                for (final (value, label, _) in _detectors)
                  DropdownMenuItem(value: value, child: Text(label)),
              ],
              onChanged: (v) => controller.setOption('sstv_detector', v!),
            ),
          ),
          SwitchListTile(
            key: const Key('sstv_differentiator'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Differentiator'),
            subtitle: const Text('Sharper edges, but also more noise'),
            value: controller.options['sstv_differentiator'] != 0,
            onChanged: (v) =>
                controller.setOption('sstv_differentiator', v ? 1 : 0),
          ),
        ],
      );
    },
  );
}

/// How APT pictures are sent. Both kinds are received.
class _AptSettings extends StatelessWidget {
  const _AptSettings(this.controller);
  final Controller controller;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final ssb = controller.options['apt_ssb'] != 0;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Modulation'),
            trailing: DropdownButton<double>(
              key: const Key('apt_ssb'),
              value: controller.options['apt_ssb'],
              items: const [
                DropdownMenuItem(value: 0, child: Text('Standard (AM)')),
                DropdownMenuItem(value: 1, child: Text('SSB (for HF)')),
              ],
              onChanged: (v) => controller.setOption('apt_ssb', v!),
            ),
          ),
          Text(
            ssb
                ? 'Fits into the filter of an SSB radio, up to 2.6 kHz. Set '
                      'the radio to USB. Other programs show such pictures '
                      'less sharp.'
                : 'As sent by the NOAA weather satellites, up to 4.5 kHz: for '
                      'FM or a cable.',
          ),
          const SizedBox(height: 8),
          const Text(
            'Pictures can have any height. Colour and wide are additions; '
            'other programs show colour pictures in black and white. Wide '
            'puts the halves of a black and white picture side by side, for '
            'twice the width. Everything is received in any of these modes.',
          ),
        ],
      );
    },
  );
}

class _KgStvSettings extends StatelessWidget {
  const _KgStvSettings(this.controller);
  final Controller controller;

  static const _qualities = [
    (7.0, 'Fine, slow'),
    (10.0, 'Normal'),
    (15.0, 'Coarse, fast'),
  ];

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) => ListTile(
      contentPadding: EdgeInsets.zero,
      title: const Text('Picture quality'),
      trailing: DropdownButton<double>(
        key: const Key('kgstv_scale'),
        value: controller.options['kgstv_scale'],
        items: [
          for (final (value, label) in _qualities)
            DropdownMenuItem(value: value, child: Text(label)),
        ],
        onChanged: (v) => controller.setOption('kgstv_scale', v!),
      ),
    ),
  );
}

/// What [customRtty] uses.
class _RttySettings extends StatelessWidget {
  const _RttySettings(this.controller);
  final Controller controller;

  Widget _choice(String title, String option, List<String> labels) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(title),
    trailing: DropdownButton<int>(
      key: Key(option),
      value: controller.options[option]!.toInt(),
      items: [
        for (final (i, label) in labels.indexed)
          DropdownMenuItem(value: i, child: Text(label)),
      ],
      onChanged: (v) => controller.setOption(option, v!.toDouble()),
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        Text(
          'Settings of $customRtty',
          style: TextStyle(color: Theme.of(context).colorScheme.primary),
        ),
        _choice('Speed', 'rtty_baud', [
          for (final baud in rttyBauds) '$baud baud',
        ]),
        _choice('Shift', 'rtty_shift', const [
          '23 Hz',
          '85 Hz',
          '160 Hz',
          '170 Hz',
          '182 Hz',
          '200 Hz',
          '240 Hz',
          '350 Hz',
          '425 Hz',
          '850 Hz',
        ]),
        _choice('Characters', 'rtty_bits', const [
          '5 bits (Baudot)',
          '7 bits (ASCII)',
          '8 bits (ASCII)',
        ]),
      ],
    ),
  );
}
