// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

/// Shows a file while it is still arriving.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'ascii.dart';
import 'file_transfer.dart';

enum PreviewKind { text, picture, unknown }

const _textTypes = {
  'txt', 'csv', 'log', 'md', 'json', 'xml', 'html', 'htm', 'adi', 'adif', //
  'ini', 'cfg', 'conf', 'yaml', 'yml', 'kml', 'gpx', 'py', 'c', 'h', 'cpp',
};
const _pictureTypes = {'png', 'jpg', 'jpeg', 'gif', 'webp', 'bmp'};

/// Judges by the end of the file name.
PreviewKind previewKind(String? name) {
  final type = name?.split('.').last.toLowerCase();
  if (_textTypes.contains(type)) return PreviewKind.text;
  if (_pictureTypes.contains(type)) return PreviewKind.picture;
  return PreviewKind.unknown;
}

const _pngSignature = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];
const _maxPixels = 16 * 1000 * 1000;

bool _startsWith(Uint8List bytes, List<int> start) {
  if (bytes.length < start.length) return false;
  for (final (i, b) in start.indexed) {
    if (bytes[i] != b) return false;
  }
  return true;
}

/// Makes a picture whose end is missing decodable. The missing part becomes
/// black or grey. Returns null if there is too little of it.
Uint8List? completePicture(Uint8List bytes) {
  if (_startsWith(bytes, _pngSignature)) return _completePng(bytes);
  if (_startsWith(bytes, const [0xff, 0xd8])) {
    return Uint8List.fromList([...bytes, 0xff, 0xd9]);
  }
  return null;
}

Uint8List? _completePng(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  final compressed = BytesBuilder();
  final output = BytesBuilder()..add(_pngSignature);
  void write(String type, List<int> content) {
    final body = [...type.codeUnits, ...content];
    final crc = crc32(body);
    output
      ..add((ByteData(4)..setUint32(0, content.length)).buffer.asUint8List())
      ..add(body)
      ..add((ByteData(4)..setUint32(0, crc)).buffer.asUint8List());
  }

  int? size;
  for (var at = _pngSignature.length; at + 8 <= bytes.length;) {
    final length = data.getUint32(at);
    final type = String.fromCharCodes(bytes, at + 4, at + 8);
    final start = at + 8;
    final end = math.min(start + length, bytes.length);
    final content = Uint8List.sublistView(bytes, start, end);
    if (type == 'IDAT') {
      compressed.add(content);
    } else if (content.length < length) {
      break;
    } else if (type == 'IHDR') {
      if (length != 13) return null;
      final width = data.getUint32(start);
      final height = data.getUint32(start + 4);
      final channels = const {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}[content[9]];
      final interlaced = content[12] != 0;
      if (channels == null || interlaced || width == 0 || height == 0) {
        return null;
      }
      if (width > _maxPixels || height > _maxPixels) return null;
      if (width * height > _maxPixels) return null;
      size = ((width * channels * content[8] + 7) ~/ 8 + 1) * height;
      write(type, content);
    } else if (type == 'PLTE' || type == 'tRNS') {
      write(type, content);
    }
    at = start + length + 4;
  }
  if (size == null) return null;
  final pixels = inflatePart(compressed.toBytes(), ZLibDecoder(), limit: size);
  if (pixels == null || pixels.isEmpty) return null;
  // Zeros are black rows without a filter.
  final all = Uint8List(size)
    ..setRange(0, math.min(size, pixels.length), pixels);
  write('IDAT', ZLibEncoder(level: 1).convert(all));
  write('IEND', const []);
  return output.toBytes();
}

Future<ui.Image?> _decode(Uint8List bytes) async {
  try {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    // A small file can claim to be a huge picture.
    if (descriptor.width * descriptor.height > _maxPixels) return null;
    final codec = await descriptor.instantiateCodec();
    return (await codec.getNextFrame()).image;
  } on Exception {
    return null;
  }
}

/// The picture in [bytes], which may lack its end.
Future<ui.Image?> decodePartialPicture(Uint8List bytes) async {
  final whole = await _decode(bytes);
  if (whole != null) return whole;
  final completed = completePicture(bytes);
  return completed == null ? null : _decode(completed);
}

/// The name, the sender and the content of a file on the air.
class IncomingFileView extends StatefulWidget {
  const IncomingFileView({super.key, required this.file});
  final IncomingFile file;

  @override
  State<IncomingFileView> createState() => _IncomingFileViewState();
}

class _IncomingFileViewState extends State<IncomingFileView> {
  /// What the user chose; before that, what can be shown is shown.
  bool? _chosen;
  bool get _preview =>
      _chosen ?? previewKind(widget.file.name) != PreviewKind.unknown;
  ui.Image? _picture;
  bool _busy = false;
  int _decodedLines = -1;

  @override
  void didUpdateWidget(IncomingFileView old) {
    super.didUpdateWidget(old);
    if (old.file.name != widget.file.name) {
      _picture?.dispose();
      _picture = null;
      _decodedLines = -1;
    }
    unawaited(_update());
  }

  @override
  void dispose() {
    _picture?.dispose();
    super.dispose();
  }

  Future<void> _update() async {
    final file = widget.file;
    if (!_preview ||
        _busy ||
        file.received == _decodedLines ||
        previewKind(file.name) != PreviewKind.picture) {
      return;
    }
    _busy = true;
    _decodedLines = file.received;
    final picture = await decodePartialPicture(file.beginning());
    _busy = false;
    if (!mounted || widget.file.name != file.name) {
      picture?.dispose();
      return;
    }
    if (picture != null) {
      setState(() {
        _picture?.dispose();
        _picture = picture;
      });
    }
    // More may have arrived in the meantime.
    unawaited(_update());
  }

  Widget _text(String text) => SingleChildScrollView(
    reverse: true,
    padding: const EdgeInsets.all(8),
    child: SizedBox(
      width: double.infinity,
      child: Text(
        text,
        style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
      ),
    ),
  );

  Widget _note(String text) => Center(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Text(text, textAlign: TextAlign.center),
    ),
  );

  Widget _content() {
    final file = widget.file;
    if (!_preview) return _text(file.raw);
    switch (previewKind(file.name)) {
      case PreviewKind.picture:
        final picture = _picture;
        return picture == null
            ? _note('Waiting for the beginning of the picture')
            : RawImage(image: picture, fit: BoxFit.contain);
      case PreviewKind.text:
        final bytes = file.beginning();
        return bytes.isEmpty
            ? _note('Waiting for the beginning of the text')
            : _text(utf8.decode(bytes, allowMalformed: true));
      case PreviewKind.unknown:
        return _note(
          file.name == null
              ? 'The name of the file has not arrived yet'
              : 'There is no preview for this type of file',
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final file = widget.file;
    final total = file.total;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        Text(
          ascii(file.name ?? 'Name not received yet'),
          key: const Key('incoming name'),
          style: theme.textTheme.titleSmall,
        ),
        Text(
          [
            'from ${file.callsign ?? 'an unknown station'}',
            if (file.qth.isNotEmpty) file.qth,
            if (file.size case final size?)
              '${file.receivedBytes} of $size bytes',
            if (total != null) '${math.min(file.received, total)}/$total lines',
            if (file.finished) 'complete',
          ].join(', '),
          key: const Key('incoming details'),
        ),
        const SizedBox(height: 8),
        LinearProgressIndicator(value: file.progress ?? 0),
        const SizedBox(height: 8),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('Base64')),
            ButtonSegment(value: true, label: Text('Preview')),
          ],
          selected: {_preview},
          onSelectionChanged: (s) {
            setState(() => _chosen = s.single);
            unawaited(_update());
          },
        ),
        const SizedBox(height: 8),
        Container(
          height: 220,
          decoration: BoxDecoration(
            border: Border.all(color: theme.colorScheme.outlineVariant),
            borderRadius: BorderRadius.circular(8),
          ),
          clipBehavior: Clip.antiAlias,
          child: _content(),
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}
