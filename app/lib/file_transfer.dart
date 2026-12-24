/// Sends small files as text, so that they pass through any digital mode with
/// upper and lower case letters.
///
/// The file, with its name, is cut into pieces of [_payloadSize] bytes. Each
/// one becomes a line: a colon and 56 base64 characters, which hold
///
///     1 byte   transfer number
///     2 bytes  line number
///     29 bytes payload
///     2 bytes  CRC-16 of the above
///     8 bytes  Reed-Solomon parity: corrects 4 wrong bytes in the line
///
/// A second Reed-Solomon code runs across the lines: byte i of each data line
/// of a group and byte i of its parity lines are one codeword. It restores
/// lines that are missing or too badly damaged. Line number 0xFFFF is the
/// description of the transfer, which is repeated.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'ascii.dart';
import 'reed_solomon.dart';

const _payloadSize = 29;
const _lineParity = 8;
const _lineSize = 3 + _payloadSize + 2 + _lineParity;
const _lineCharacters = _lineSize ~/ 3 * 4;
const _marker = ':';
const _descriptionNumber = 0xffff;
const _descriptionInterval = 25;
const _maxCodeword = 255;

/// Larger files would take hours.
const maxFileSize = 64 * 1024;

class TransferredFile {
  const TransferredFile(this.name, this.bytes);
  final String name;
  final Uint8List bytes;
}

int _crc16(List<int> bytes) {
  var crc = 0xffff;
  for (final byte in bytes) {
    crc ^= byte << 8;
    for (var i = 0; i < 8; i++) {
      crc = crc & 0x8000 != 0 ? (crc << 1) ^ 0x1021 : crc << 1;
    }
    crc &= 0xffff;
  }
  return crc;
}

int _crc32(List<int> bytes) {
  var crc = 0xffffffff;
  for (final byte in bytes) {
    crc ^= byte;
    for (var i = 0; i < 8; i++) {
      crc = crc & 1 != 0 ? (crc >> 1) ^ 0xedb88320 : crc >> 1;
    }
  }
  return crc ^ 0xffffffff;
}

/// How the data is divided into lines and codewords.
class _Layout {
  _Layout(this.size, this.parityLines)
    : dataLines = (size / _payloadSize).ceil(),
      groups = _groups((size / _payloadSize).ceil(), parityLines);

  /// Bytes to transfer.
  final int size;

  /// Per group.
  final int parityLines;
  final int dataLines;
  final int groups;

  static int _groups(int lines, int parityLines) =>
      (lines / (_maxCodeword - parityLines)).ceil();

  int get totalLines => dataLines + groups * parityLines;

  /// The lines of a group are spread out, so that fading hits all groups.
  List<int> linesOf(int group) => [
    for (var i = group; i < dataLines; i += groups) i,
    for (var i = 0; i < parityLines; i++) dataLines + i * groups + group,
  ];
}

String _encodeLine(int transfer, int number, List<int> payload) {
  final line = BytesBuilder()
    ..addByte(transfer)
    ..addByte(number >> 8)
    ..addByte(number & 0xff)
    ..add(payload)
    ..add(Uint8List(_payloadSize - payload.length));
  final crc = _crc16(line.toBytes());
  line
    ..addByte(crc >> 8)
    ..addByte(crc & 0xff)
    ..add(rsParity(line.toBytes(), _lineParity));
  return '$_marker${base64.encode(line.toBytes())}\n';
}

/// The text that transfers a file. [redundancy] is the share of additional
/// lines, for example 0.25.
String encodeFile(String name, Uint8List bytes, {required double redundancy}) {
  var cleanName = ascii(name).replaceAll(RegExp(r'[\n/\\]'), '_').trim();
  if (cleanName.isEmpty) cleanName = 'file';
  if (cleanName.length > 60) {
    cleanName = cleanName.substring(cleanName.length - 60);
  }
  final compressed = gzip.encode(bytes);
  final useCompressed = compressed.length < bytes.length;
  final data =
      (BytesBuilder()
            ..addByte(useCompressed ? 1 : 0)
            ..addByte(cleanName.length)
            ..add(cleanName.codeUnits)
            ..add(useCompressed ? compressed : bytes))
          .toBytes();
  final lines = (data.length / _payloadSize).ceil();
  // The size of the groups depends on the parity and the other way round.
  var perGroup = math.min(lines, (_maxCodeword / (1 + redundancy)).floor());
  final groups = (lines / perGroup).ceil();
  perGroup = (lines / groups).ceil();
  final parityLines = math.min(
    _maxCodeword - perGroup,
    math.max(2, (perGroup * redundancy).ceil()),
  );
  final layout = _Layout(data.length, parityLines);

  final crc = _crc32(data);
  final transfer = crc & 0xff;
  final payloads = List.generate(layout.totalLines, (_) {
    return Uint8List(_payloadSize);
  });
  for (var i = 0; i < data.length; i++) {
    payloads[i ~/ _payloadSize][i % _payloadSize] = data[i];
  }
  for (var group = 0; group < layout.groups; group++) {
    final numbers = layout.linesOf(group);
    final dataCount = numbers.length - parityLines;
    for (var column = 0; column < _payloadSize; column++) {
      final parity = rsParity([
        for (final n in numbers.take(dataCount)) payloads[n][column],
      ], parityLines);
      for (var i = 0; i < parityLines; i++) {
        payloads[numbers[dataCount + i]][column] = parity[i];
      }
    }
  }

  final description = Uint8List(9);
  ByteData.sublistView(description)
    ..setUint32(0, data.length)
    ..setUint32(4, crc)
    ..setUint8(8, parityLines);
  final descriptionLine = _encodeLine(
    transfer,
    _descriptionNumber,
    description,
  );
  final text = StringBuffer('\n$descriptionLine');
  for (final (i, payload) in payloads.indexed) {
    if (i % _descriptionInterval == 0) text.write(descriptionLine);
    text.write(_encodeLine(transfer, i, payload));
  }
  text.write(descriptionLine);
  return text.toString();
}

/// One incoming file.
class _Transfer {
  _Transfer(this.crc, this.layout);
  final int crc;
  final _Layout layout;
  final lines = <int, Uint8List>{};
  bool finished = false;

  bool get _complete {
    for (var group = 0; group < layout.groups; group++) {
      final numbers = layout.linesOf(group);
      final received = numbers.where(lines.containsKey).length;
      if (received < numbers.length - layout.parityLines) return false;
    }
    return true;
  }

  /// The file, or null while too few lines have arrived.
  TransferredFile? decode() {
    if (!_complete) return null;
    final data = Uint8List(layout.dataLines * _payloadSize);
    for (var group = 0; group < layout.groups; group++) {
      final numbers = layout.linesOf(group);
      final missing = [
        for (final (i, n) in numbers.indexed)
          if (!lines.containsKey(n)) i,
      ];
      final dataCount = numbers.length - layout.parityLines;
      for (var column = 0; column < _payloadSize; column++) {
        final codeword = Uint8List.fromList([
          for (final n in numbers) lines[n]?[column] ?? 0,
        ]);
        if (missing.isNotEmpty &&
            !rsCorrect(codeword, layout.parityLines, missing)) {
          return null;
        }
        for (var i = 0; i < dataCount; i++) {
          data[numbers[i] * _payloadSize + column] = codeword[i];
        }
      }
    }
    final content = Uint8List.sublistView(data, 0, layout.size);
    if (_crc32(content) != crc || content.length < 2) return null;
    final nameEnd = 2 + content[1];
    if (nameEnd > content.length) return null;
    final name = ascii(String.fromCharCodes(content, 2, nameEnd))
        .replaceAll(RegExp(r'[\n/\\]'), '_');
    final bytes = Uint8List.sublistView(content, nameEnd);
    final unpacked = content[0] == 1 ? _unzip(bytes) : bytes;
    if (unpacked == null) return null;
    return TransferredFile(name.isEmpty ? 'file' : name, unpacked);
  }

  /// Stops at the size limit: a tiny file can expand to gigabytes.
  static Uint8List? _unzip(Uint8List bytes) {
    final output = _LimitedSink();
    try {
      final input = gzip.decoder.startChunkedConversion(output);
      const step = 256;
      for (var i = 0; i < bytes.length && !output.full; i += step) {
        input.add(bytes.sublist(i, math.min(i + step, bytes.length)));
      }
      if (!output.full) input.close();
    } on FormatException {
      return null;
    }
    return output.full ? null : output.bytes.toBytes();
  }
}

class _LimitedSink implements Sink<List<int>> {
  final bytes = BytesBuilder();
  bool full = false;

  @override
  void add(List<int> data) {
    if (bytes.length + data.length > maxFileSize) full = true;
    if (!full) bytes.add(data);
  }

  @override
  void close() {}
}

/// Finds files in received text.
class FileReceiver {
  static const _maxTransfers = 8;

  final _transfers = <int, _Transfer>{};

  /// Lines that arrived before the description of their transfer.
  final _early = <int, Map<int, Uint8List>>{};
  String _buffer = '';

  int? _current;

  /// The share of the necessary lines that has arrived, or null if no
  /// transfer is going on.
  double? get progress {
    final transfer = _transfers[_current];
    if (transfer == null || transfer.finished) return null;
    return math.min(1, transfer.lines.length / transfer.layout.dataLines);
  }

  /// Returns the files that are completed by [text].
  List<TransferredFile> add(String text) {
    final files = <TransferredFile>[];
    _buffer += text;
    while (true) {
      // Either the marker or the end of the line may be damaged.
      final marker = _buffer.indexOf(_marker);
      final lineEnd = _buffer.indexOf('\n');
      if (marker >= 0 && (lineEnd < 0 || marker < lineEnd)) {
        final end = marker + 1 + _lineCharacters;
        if (_buffer.length < end) break;
        if (_accept(_buffer.substring(marker + 1, end), files)) {
          _buffer = _buffer.substring(end);
        } else {
          _buffer = _buffer.substring(marker + 1);
        }
      } else if (lineEnd >= 0) {
        if (lineEnd >= _lineCharacters) {
          _accept(_buffer.substring(lineEnd - _lineCharacters, lineEnd), files);
        }
        _buffer = _buffer.substring(lineEnd + 1);
      } else {
        break;
      }
    }
    const keep = 4 * _lineCharacters;
    if (_buffer.length > keep) {
      _buffer = _buffer.substring(_buffer.length - keep);
    }
    return files;
  }

  static final _notBase64 = RegExp('[^A-Za-z0-9+/]');

  bool _accept(String characters, List<TransferredFile> files) {
    // Damaged characters count as wrong bytes.
    final line = base64.decode(characters.replaceAll(_notBase64, 'A'));
    if (!rsCorrect(line, _lineParity)) return false;
    const crcAt = 3 + _payloadSize;
    if (_crc16(line.sublist(0, crcAt)) != line[crcAt] << 8 | line[crcAt + 1]) {
      return false;
    }
    final transfer = line[0];
    final number = line[1] << 8 | line[2];
    final payload = line.sublist(3, crcAt);
    if (number == _descriptionNumber) {
      _describe(transfer, payload);
    } else {
      final known = _transfers[transfer];
      final lines = known?.lines ?? _early.putIfAbsent(transfer, () => {});
      if (known == null || number < known.layout.totalLines) {
        lines[number] = payload;
      }
    }
    _current = transfer;
    final current = _transfers[transfer];
    if (current != null && !current.finished) {
      final file = current.decode();
      if (file != null) {
        current.finished = true;
        files.add(file);
      }
    }
    return true;
  }

  void _describe(int transfer, Uint8List payload) {
    final fields = ByteData.sublistView(payload);
    final size = fields.getUint32(0);
    final crc = fields.getUint32(4);
    final parityLines = fields.getUint8(8);
    if (_transfers[transfer]?.crc == crc) return;
    // The name and the flags need up to 62 bytes.
    if (size == 0 || size > maxFileSize + 62 || parityLines > 253) return;
    if (_transfers.length >= _maxTransfers) {
      _transfers.remove(_transfers.keys.first);
    }
    final layout = _Layout(size, parityLines);
    final created = _Transfer(crc, layout);
    (_early.remove(transfer) ?? {}).forEach((number, line) {
      if (number < layout.totalLines) created.lines[number] = line;
    });
    _transfers[transfer] = created;
  }
}
