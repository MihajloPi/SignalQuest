// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'ascii.dart';
import 'controller.dart';
import 'engine.dart';
import 'file_modes.dart';
import 'file_preview.dart';
import 'file_transfer.dart';
import 'mode_picker.dart';
import 'platform.dart';
import 'waterfall.dart';

/// "1 h 5 min", "3 min" or "20 s".
String describeDuration(double seconds) {
  if (seconds < 60) return '${seconds.ceil()} s';
  final minutes = (seconds / 60).round();
  if (minutes < 60) return '$minutes min';
  return '${minutes ~/ 60} h ${minutes % 60} min';
}

/// Sends a small file as text, and lists the files that have arrived.
class FilesPage extends StatefulWidget {
  const FilesPage({super.key, required this.controller});
  final Controller controller;

  @override
  State<FilesPage> createState() => _FilesPageState();
}

class _FilesPageState extends State<FilesPage> {
  /// The share of additional lines for error correction.
  static const _redundancies = [
    (0.1, 'Low (10%)'),
    (0.25, 'Medium (25%)'),
    (0.5, 'High (50%)'),
    (1.0, 'Highest (100%)'),
  ];

  Controller get c => widget.controller;

  /// Sent before each transmission: preamble, mode identification.
  static const _startSeconds = 5;

  late final List<Mode> _modes = [
    for (final m in c.engine.modes)
      if (fileSpeed(m) != null) m,
  ];
  late Mode? _mode = _modes.contains(c.mode)
      ? c.mode
      : _modes.where((m) => m.name == 'PSK-250R').firstOrNull ??
            _modes.firstOrNull;
  double _redundancy = 0.25;
  ({String name, Uint8List bytes})? _file;

  /// What the user chose; [_file] is made from it.
  PickedFile? _picked;

  /// The largest size of the JPEG file; 0 sends the file as it is.
  int _jpegSize = 0;
  bool _progressive = true;
  JpegFile? _jpeg;

  /// Counts the conversions, because only the last one is wanted.
  int _conversion = 0;
  bool _converting = false;

  static const _jpegSizes = [64, 48, 32, 16, 8];
  static const _usualJpegSize = 32;
  EncodedFile? _encoded;
  int _characters = 0;

  Future<void> _choose() async {
    try {
      final file = await c.platform.pickFile(maxFileSize);
      if (file == null || !mounted) return;
      _picked = file;
      _jpegSize = file.bytes == null ? _usualJpegSize : 0;
      await _prepare();
    } on PlatformException catch (e) {
      _show(e.message ?? 'This file cannot be read');
    }
  }

  String _describeMode(Mode mode) {
    final speed = fileSpeed(mode, rttyBaud: _rttyBaud)!;
    return '${mode.name}, ${speed.toStringAsFixed(1)} characters/s';
  }

  Future<void> _chooseMode() async {
    final mode = await showModalBottomSheet<Mode>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => ModePicker(
        modes: _modes,
        current: _mode?.id ?? -1,
        label: _describeMode,
      ),
    );
    if (mode != null && mounted) setState(() => _mode = mode);
  }

  /// Makes the file to send from the chosen one.
  Future<void> _prepare() async {
    final picked = _picked!;
    final conversion = ++_conversion;
    _jpeg = null;
    if (_jpegSize == 0) {
      _converting = false;
      _file = (name: picked.name, bytes: picked.bytes!);
      _encode();
      return;
    }
    setState(() {
      _file = null;
      _converting = true;
    });
    final jpeg = await c.engine.makeJpeg(
      picked.picture!,
      maxBytes: _jpegSize * 1024,
      progressive: _progressive,
    );
    if (!mounted || conversion != _conversion) return;
    _converting = false;
    if (jpeg == null) {
      setState(() {});
      _show('This picture cannot be compressed');
      return;
    }
    _jpeg = jpeg;
    final dot = picked.name.lastIndexOf('.');
    final stem = dot > 0 ? picked.name.substring(0, dot) : picked.name;
    _file = (name: '$stem.jpg', bytes: jpeg.bytes);
    _encode();
  }

  /// How to send a picture.
  List<Widget> _pictureOptions(PickedFile picked) => [
    const SizedBox(height: 12),
    DropdownButtonFormField<int>(
      key: ValueKey(('jpeg', picked)),
      initialValue: _jpegSize,
      decoration: const InputDecoration(
        labelText: 'Picture',
        border: OutlineInputBorder(),
      ),
      items: [
        if (picked.bytes case final bytes?)
          DropdownMenuItem(
            value: 0,
            child: Text('As it is, ${bytes.length} bytes'),
          ),
        for (final size in _jpegSizes)
          DropdownMenuItem(value: size, child: Text('JPEG up to $size KB')),
      ],
      onChanged: (v) {
        _jpegSize = v!;
        unawaited(_prepare());
      },
    ),
    if (_jpegSize != 0)
      SwitchListTile(
        key: const Key('progressive'),
        contentPadding: EdgeInsets.zero,
        title: const Text('Progressive'),
        subtitle: const Text(
          'The whole picture appears early and becomes sharper',
        ),
        value: _progressive,
        onChanged: (v) {
          _progressive = v;
          unawaited(_prepare());
        },
      ),
    if (_converting) const LinearProgressIndicator(),
    if (_jpeg case final jpeg?)
      Text(
        '${jpeg.width} x ${jpeg.height} pixels, ${jpeg.bytes.length} bytes',
        key: const Key('jpeg size'),
      ),
  ];

  void _encode() => setState(() {
    final file = _file;
    if (file == null) return;
    final qth = c.station['myqth']!;
    final encoded = _encoded = EncodedFile(
      file.name,
      file.bytes,
      redundancy: _redundancy,
      callsign: c.station['mycall']!,
      qth: qth.isEmpty ? c.station['myloc']! : qth,
    );
    _characters = encoded.transmission().length;
  });

  void _show(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  void _send() {
    if (c.station['mycall']!.isEmpty) {
      _show('Fill in your callsign in Settings');
      return;
    }
    final mode = _mode!;
    if (mode.name == customRtty && c.options['rtty_bits'] == 0) {
      // Baudot has no lower case letters.
      c.setOption('rtty_bits', 1);
    }
    if (mode.id != c.status.mode) c.chooseMode(mode.id);
    c.sendFile(_encoded!);
  }

  Future<void> _export(ReceivedFile file, {required bool share}) async {
    try {
      final bytes = file.file.readAsBytesSync();
      if (share) {
        await c.platform.shareFile(file.name, bytes);
      } else if (await c.platform.saveFile(file.name, bytes)) {
        _show('${file.name} saved');
      }
    } on Exception catch (e) {
      _show('Failed: $e');
    }
  }

  Future<void> _delete(ReceivedFile file) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${file.name}?'),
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
    if (yes == true) c.deleteReceivedFile(file);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Files')),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: Listenable.merge([c, c.receivedFile]),
        builder: (context, _) => Column(
          children: [
            SizedBox(
              height: 150,
              // A change of frequency would spoil the file on the air.
              child: IgnorePointer(
                ignoring: c.transmitting,
                child: WaterfallView(controller: c),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Text('Send', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  ...c.outgoing == null ? _form() : _progress(c.outgoing!),
                  const Divider(height: 32),
                  Text(
                    'Received',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  ..._received(),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );

  int get _rttyBaud => c.options['rtty_baud']!.toInt();

  List<Widget> _form() {
    final file = _file;
    final mode = _mode;
    final speed = mode == null ? null : fileSpeed(mode, rttyBaud: _rttyBaud);
    return [
      OutlinedButton.icon(
        onPressed: _choose,
        icon: const Icon(Icons.attach_file),
        label: Text(
          file == null
              ? _picked?.name ??
                    'Choose a photo, or a file up to ${maxFileSize ~/ 1024} KB'
              : '${file.name}, ${file.bytes.length} bytes',
        ),
      ),
      if (_picked case final picked? when picked.picture != null)
        ..._pictureOptions(picked),
      const SizedBox(height: 12),
      InkWell(
        key: const Key('file mode'),
        onTap: _chooseMode,
        child: InputDecorator(
          decoration: const InputDecoration(
            labelText: 'Mode and speed',
            border: OutlineInputBorder(),
            suffixIcon: Icon(Icons.arrow_drop_down),
          ),
          child: Text(mode == null ? '' : _describeMode(mode)),
        ),
      ),
      if (mode?.name == customRtty) ...[
        const SizedBox(height: 12),
        DropdownButtonFormField<int>(
          key: const Key('file baud'),
          initialValue: _rttyBaud,
          decoration: const InputDecoration(
            labelText: 'Baud rate',
            helperText:
                'The other station needs the same RTTY settings: 7 bits, and '
                'the shift chosen in Settings',
            helperMaxLines: 2,
            border: OutlineInputBorder(),
          ),
          items: [
            for (final (i, baud) in rttyBauds.indexed)
              DropdownMenuItem(value: i, child: Text('$baud')),
          ],
          onChanged: (i) => c.setOption('rtty_baud', i!.toDouble()),
        ),
      ],
      const SizedBox(height: 12),
      DropdownButtonFormField<double>(
        key: const Key('redundancy'),
        initialValue: _redundancy,
        decoration: const InputDecoration(
          labelText: 'Error correction (Reed-Solomon)',
          border: OutlineInputBorder(),
        ),
        items: [
          for (final (value, label) in _redundancies)
            DropdownMenuItem(value: value, child: Text(label)),
        ],
        onChanged: (v) {
          _redundancy = v!;
          _encode();
        },
      ),
      if (c.requestedParts.isNotEmpty) ...[
        const SizedBox(height: 12),
        FilledButton.icon(
          key: const Key('send parts'),
          onPressed: c.transmitting
              ? null
              : () => c.sendFile(c.sentFile!, parts: c.requestedParts),
          icon: const Icon(Icons.replay),
          label: Text(
            'Send ${missingParts(c.requestedParts.length)} of '
            '${ascii(c.sentFile!.name)}',
          ),
        ),
      ],
      if (c.fileError.isNotEmpty) ...[
        const SizedBox(height: 12),
        Text(
          c.fileError,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      ],
      if (mode != null && needsCleanLink(mode)) ...[
        const SizedBox(height: 12),
        const Text(
          'Too fast for a phone that lies next to the radio or another phone: '
          'the echo of the room destroys it. Use a cable, or for example '
          'BPSK-500 or 8PSK-250F.',
          key: Key('clean link'),
        ),
      ],
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(
            child: Text(
              file == null || speed == null
                  ? ''
                  : 'Takes about '
                        '${describeDuration(_startSeconds + _characters / speed)}',
            ),
          ),
          FilledButton.icon(
            key: const Key('send file'),
            onPressed: file == null || mode == null || c.transmitting
                ? null
                : _send,
            icon: const Icon(Icons.cell_tower),
            label: const Text('Send'),
          ),
        ],
      ),
    ];
  }

  List<Widget> _progress(OutgoingFile outgoing) => [
    Text('Sending ${outgoing.name}: ${(100 * outgoing.progress).round()}%'),
    const SizedBox(height: 8),
    LinearProgressIndicator(value: outgoing.progress),
    const SizedBox(height: 12),
    Align(
      alignment: Alignment.centerRight,
      child: FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: Theme.of(context).colorScheme.error,
          foregroundColor: Theme.of(context).colorScheme.onError,
        ),
        onPressed: c.stopTransmitting,
        icon: const Icon(Icons.stop),
        label: const Text('Stop'),
      ),
    ),
  ];

  List<Widget> _received() {
    final files = c.receivedFiles();
    final incoming = c.incomingFile;
    return [
      if (incoming != null) IncomingFileView(file: incoming),
      if (c.fileIncomplete)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: FilledButton.tonalIcon(
            key: const Key('request parts'),
            onPressed: c.transmitting || c.station['mycall']!.isEmpty
                ? null
                : c.requestMissingParts,
            icon: const Icon(Icons.replay),
            label: Text(
              'Ask for '
              '${missingParts(incoming!.request!.chunks.length)}',
            ),
          ),
        ),
      if (files.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Text(
            'Files are received by themselves when the mode is right. Only '
            'open files from stations that you trust.',
          ),
        ),
      for (final file in files)
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(file.name),
          subtitle: Text('${file.time} UTC, ${file.file.lengthSync()} bytes'),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: 'Save',
                onPressed: () => _export(file, share: false),
                icon: const Icon(Icons.save_alt),
              ),
              IconButton(
                tooltip: 'Share',
                onPressed: () => _export(file, share: true),
                icon: const Icon(Icons.share),
              ),
              IconButton(
                tooltip: 'Delete',
                onPressed: () => _delete(file),
                icon: const Icon(Icons.delete_outline),
              ),
            ],
          ),
        ),
    ];
  }
}
