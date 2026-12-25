// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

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
///
/// The lines are sent in chunks. Each chunk begins with a header, line number
/// 0xFFFE, which tells its number, the sender and the QTH. The receiver can ask
/// for chunks that it still needs with line number 0xFFFD. These lines have the
/// same error correction.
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
const _headerNumber = 0xfffe;
const _requestNumber = 0xfffd;

/// Chunks between descriptions.
const _descriptionInterval = 3;
const _openingRepeats = 3;
const _requestRepeats = 3;
const _minChunkLines = 8;

/// As many as a request has bits for.
const _maxChunks = (_payloadSize - 4) * 8;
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

/// The checksum that PNG uses too.
int crc32(List<int> bytes) {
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
  int groupOf(int line) =>
      (line < dataLines ? line : line - dataLines) % groups;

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

  int get _chunkLines =>
      math.max(_minChunkLines, (totalLines / _maxChunks).ceil());
  int get chunks => (totalLines / _chunkLines).ceil();

  Iterable<int> linesOfChunk(int chunk) sync* {
    final first = chunk * _chunkLines;
    for (var i = first; i < first + _chunkLines && i < totalLines; i++) {
      yield i;
    }
  }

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

/// The first line of a transmission, readable for people too.
String announceFile(String callsign, String name, int size) =>
    'de $callsign file $name $size bytes';

/// A file that is ready to be sent, as a whole or in parts.
class EncodedFile {
  /// [redundancy] is the share of additional lines, for example 0.25. The
  /// header of each chunk tells the [callsign] and the [qth].
  factory EncodedFile(
    String name,
    Uint8List bytes, {
    required double redundancy,
    String callsign = '',
    String qth = '',
  }) {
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
    return EncodedFile._(
      name,
      bytes.length,
      crc32(data),
      layout,
      payloads,
      callsign,
      qth,
    );
  }

  EncodedFile._(
    this.name,
    this.size,
    this.crc,
    this._layout,
    this._payloads,
    this.callsign,
    this.qth,
  );

  final String name;

  /// Bytes of the file itself.
  final int size;
  final int crc;
  final String callsign;
  final String qth;
  final _Layout _layout;
  final List<Uint8List> _payloads;

  int get _transfer => crc & 0xff;
  int get chunks => _layout.chunks;

  String _description() {
    final description = Uint8List(13);
    ByteData.sublistView(description)
      ..setUint32(0, _layout.size)
      ..setUint32(4, crc)
      ..setUint8(8, _layout.parityLines)
      ..setUint32(9, size);
    return _encodeLine(_transfer, _descriptionNumber, description);
  }

  String _chunk(int chunk) {
    final sender = ascii('$callsign $qth').trim().codeUnits;
    final text = StringBuffer(
      _encodeLine(
        _transfer,
        _headerNumber,
        Uint8List.fromList([chunk, chunks, ...sender.take(_payloadSize - 2)]),
      ),
    );
    for (final n in _layout.linesOfChunk(chunk)) {
      text.write(_encodeLine(_transfer, n, _payloads[n]));
    }
    return text.toString();
  }

  /// The lines of the [wanted] chunks, or of all.
  String text([Iterable<int>? wanted]) {
    final description = _description();
    final text = StringBuffer('\n');
    final numbers = wanted ?? Iterable<int>.generate(chunks);
    for (final (i, chunk) in numbers.indexed) {
      if (i % _descriptionInterval == 0) text.write(description);
      text.write(_chunk(chunk));
    }
    text.write(description);
    return text.toString();
  }

  /// Everything that is sent: the opening several times, so that a receiver
  /// that misses the start still learns the name, the sender and the size,
  /// then the [wanted] chunks, or all.
  String transmission([Iterable<int>? wanted]) {
    final opening =
        '${announceFile(callsign, ascii(name), size)}\n${_description()}';
    return ascii(
      '${opening * _openingRepeats}${text(wanted)}\nde $callsign k\n',
    );
  }
}

/// The lines that transfer a file.
String encodeFile(String name, Uint8List bytes, {required double redundancy}) =>
    EncodedFile(name, bytes, redundancy: redundancy).text();

/// Asks the sender of a file for chunks that are missing.
class FileRequest {
  const FileRequest(this.crc, this.chunks);

  /// Which file.
  final int crc;
  final List<int> chunks;

  /// What the station [callsign] sends.
  String text(String callsign) {
    final payload = Uint8List(_payloadSize);
    ByteData.sublistView(payload).setUint32(0, crc);
    for (final c in chunks) {
      payload[4 + c ~/ 8] |= 1 << (c % 8);
    }
    final line = _encodeLine(crc & 0xff, _requestNumber, payload);
    return ascii(
      'de $callsign please send ${missingParts(chunks.length)}\n'
      '${line * _requestRepeats}de $callsign k\n',
    );
  }

  static FileRequest _read(Uint8List payload) =>
      FileRequest(ByteData.sublistView(payload).getUint32(0), [
        for (var c = 0; c < _maxChunks; c++)
          if (payload[4 + c ~/ 8] & 1 << (c % 8) != 0) c,
      ]);
}

String missingParts(int count) =>
    count == 1 ? '1 missing part' : '$count missing parts';

class _Announcement {
  const _Announcement(this.callsign, this.name, this.size);
  final String callsign;
  final String name;
  final int? size;

  bool isSame(_Announcement? other) =>
      callsign == other?.callsign && name == other?.name && size == other?.size;
}

/// What is known of a file while it arrives.
class IncomingFile {
  IncomingFile._(
    this._transfer,
    _Announcement? announced,
    (String, String)? sender,
    this.raw,
  ) : callsign = announced?.callsign ?? sender?.$1,
      qth = sender?.$2 ?? '',
      name = _transfer?.name ?? announced?.name,
      size = _transfer?.fileSize ?? announced?.size;
  final _Transfer? _transfer;

  /// The sender, if its announcement or a header was received.
  final String? callsign;
  final String qth;

  /// What to ask the sender for, or null if nothing is missing or too little
  /// is known.
  FileRequest? get request {
    final transfer = _transfer;
    if (transfer == null || transfer.finished) return null;
    return FileRequest(transfer.crc, transfer.missingChunks());
  }

  final String? name;

  /// The end of the received text.
  final String raw;

  /// The size of the file in bytes.
  final int? size;

  /// About how much of [size] has arrived.
  int? get receivedBytes {
    final size = this.size;
    return size == null ? null : (size * (progress ?? 0)).round();
  }

  /// Lines that have arrived, and that are necessary.
  int get received => _transfer?.lines.length ?? 0;
  int? get total => _transfer?.layout.dataLines;
  bool get finished => _transfer?.finished ?? false;
  double? get progress {
    if (finished) return 1;
    final total = this.total;
    return total == null ? null : math.min(1, received / total);
  }

  /// The file up to the first gap.
  Uint8List beginning() => _transfer?.beginning() ?? Uint8List(0);
}

/// Unpacks as much as possible of compressed data whose end is missing, but at
/// most [limit] bytes. Null if it is damaged from the start.
Uint8List? inflatePart(
  Uint8List bytes,
  Converter<List<int>, List<int>> decoder, {
  int limit = maxFileSize,
}) {
  final output = _LimitedSink(limit);
  try {
    final input = decoder.startChunkedConversion(output);
    const step = 64;
    for (var i = 0; i < bytes.length && !output.full; i += step) {
      input.add(bytes.sublist(i, math.min(i + step, bytes.length)));
    }
  } on FormatException {
    if (output.bytes.isEmpty) return null;
  }
  return output.bytes.toBytes();
}

/// One incoming file.
class _Transfer {
  _Transfer(this.crc, this.layout, this.fileSize);

  /// The size of the file itself, null from old versions.
  final int? fileSize;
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

  /// The fewest chunks, about, that complete the file.
  List<int> missingChunks() {
    final needed = [
      for (var group = 0; group < layout.groups; group++)
        layout.linesOf(group).length -
            layout.parityLines -
            layout.linesOf(group).where(lines.containsKey).length,
    ];
    final missing = <int, List<int>>{
      for (var c = 0; c < layout.chunks; c++)
        c: [
          for (final n in layout.linesOfChunk(c))
            if (!lines.containsKey(n)) layout.groupOf(n),
        ],
    };
    final order = missing.keys.toList()
      ..sort((a, b) {
        final more = missing[b]!.length.compareTo(missing[a]!.length);
        return more != 0 ? more : a.compareTo(b);
      });
    final wanted = <int>[];
    for (final c in order) {
      if (!missing[c]!.any((group) => needed[group] > 0)) continue;
      wanted.add(c);
      for (final group in missing[c]!) {
        needed[group]--;
      }
    }
    return wanted..sort();
  }

  int _beginningLines = -1;
  Uint8List _beginning = Uint8List(0);

  /// The name at the start of the data, null until it has arrived.
  String? get name {
    final data = _contiguous();
    if (data.length < 2 || data.length < 2 + data[1]) return null;
    return _cleanName(data, 2 + data[1]);
  }

  /// The data up to the first line that is missing and cannot be restored.
  Uint8List _contiguous() {
    if (_beginningLines == lines.length) return _beginning;
    _beginningLines = lines.length;
    final restored = <int, Uint8List>{};
    for (var group = 0; group < layout.groups; group++) {
      final numbers = layout.linesOf(group);
      final dataCount = numbers.length - layout.parityLines;
      final missing = [
        for (final (i, n) in numbers.indexed)
          if (!lines.containsKey(n)) i,
      ];
      if (missing.length > layout.parityLines ||
          missing.isEmpty ||
          missing.first >= dataCount) {
        continue;
      }
      final columns = [
        for (var c = 0; c < _payloadSize; c++)
          Uint8List.fromList([for (final n in numbers) lines[n]?[c] ?? 0]),
      ];
      if (columns.every((c) => rsCorrect(c, layout.parityLines, missing))) {
        for (final i in missing.where((i) => i < dataCount)) {
          restored[numbers[i]] = Uint8List.fromList([
            for (final column in columns) column[i],
          ]);
        }
      }
    }
    final data = BytesBuilder();
    for (var i = 0; i < layout.dataLines; i++) {
      final line = lines[i] ?? restored[i];
      if (line == null) break;
      data.add(line);
    }
    final bytes = data.toBytes();
    return _beginning = Uint8List.sublistView(
      bytes,
      0,
      math.min(bytes.length, layout.size),
    );
  }

  Uint8List beginning() {
    final data = _contiguous();
    if (data.length < 2 || data.length < 2 + data[1]) return Uint8List(0);
    final bytes = Uint8List.sublistView(data, 2 + data[1]);
    if (data[0] != 1) return bytes;
    return inflatePart(bytes, gzip.decoder) ?? Uint8List(0);
  }

  static String _cleanName(Uint8List data, int end) =>
      ascii(String.fromCharCodes(data, 2, end))
          .replaceAll(RegExp(r'[\n/\\]'), '_');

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
    if (crc32(content) != crc || content.length < 2) return null;
    final nameEnd = 2 + content[1];
    if (nameEnd > content.length) return null;
    final name = _cleanName(content, nameEnd);
    final bytes = Uint8List.sublistView(content, nameEnd);
    final unpacked = content[0] == 1 ? _unzip(bytes) : bytes;
    if (unpacked == null) return null;
    return TransferredFile(name.isEmpty ? 'file' : name, unpacked);
  }

  /// Stops at the size limit: a tiny file can expand to gigabytes.
  static Uint8List? _unzip(Uint8List bytes) {
    final output = _LimitedSink(maxFileSize);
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
  _LimitedSink(this.limit);
  final int limit;
  final bytes = BytesBuilder();
  bool full = false;

  @override
  void add(List<int> data) {
    final room = limit - bytes.length;
    if (data.length > room) full = true;
    bytes.add(data.length > room ? data.sublist(0, room) : data);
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

  static const _maxRaw = 6000;
  static const _maxTail = 200;
  static final _announcement = RegExp(
    r'de ([A-Z0-9/]{3,15}) file ([^\r\n]{1,60}?)(?: (\d{1,5}) bytes)?\r?\n',
  );

  /// Received text that may contain the start of an announcement.
  String _tail = '';

  /// The end of the text since the file was announced or began.
  String _raw = '';

  /// From an announcement whose transfer has not begun.
  _Announcement? _announced;
  final _senders = <int, _Announcement>{};

  /// Callsign and QTH from the headers.
  final _headers = <int, (String, String)>{};

  /// The last request that was received.
  FileRequest? request;

  /// The file that is arriving or was the last to arrive.
  IncomingFile? get incoming {
    final transfer = _transfers[_current];
    if (_current == null && _announced == null) return null;
    return IncomingFile._(
      transfer,
      _announced ?? _senders[_current],
      _headers[_current],
      _raw,
    );
  }

  void _findAnnouncement(String text) {
    _raw += text;
    _tail += text;
    final found = _announcement.allMatches(_tail).lastOrNull;
    if (found != null) {
      final announced = _Announcement(
        found[1]!,
        ascii(found[2]!).replaceAll(RegExp(r'[/\\]'), '_'),
        int.tryParse(found[3] ?? ''),
      );
      // The header is repeated.
      final going = _transfers[_current];
      if (going == null ||
          going.finished ||
          !announced.isSame(_senders[_current])) {
        _announced = announced;
        _current = null;
        _raw = _tail.substring(found.start);
      }
      _tail = _tail.substring(found.end);
    }
    if (_tail.length > _maxTail) {
      _tail = _tail.substring(_tail.length - _maxTail);
    }
    if (_raw.length > _maxRaw) _raw = _raw.substring(_raw.length - _maxRaw);
  }

  void _begin(int transfer) {
    if (_announced case final announced?) {
      _senders[transfer] = announced;
    } else {
      _senders.remove(transfer);
      final start = _raw.lastIndexOf(_marker);
      if (start > 0) _raw = _raw.substring(start);
    }
    _announced = null;
    _current = transfer;
  }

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
    _findAnnouncement(text);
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
    if (number == _requestNumber) {
      final received = FileRequest._read(payload);
      if (received.chunks.isNotEmpty) request = received;
      return true;
    }
    if (number == _headerNumber) {
      final words = ascii(
        String.fromCharCodes(payload.skip(2).takeWhile((c) => c != 0)),
      ).split(' ');
      if (words.first.isNotEmpty) {
        _headers[transfer] = (words.first, words.skip(1).join(' '));
      }
    } else if (number == _descriptionNumber) {
      _describe(transfer, payload);
    } else {
      final known = _transfers[transfer];
      final lines = known?.lines ?? _early.putIfAbsent(transfer, () => {});
      if (known == null || number < known.layout.totalLines) {
        lines[number] = payload;
      }
    }
    if (transfer != _current) _begin(transfer);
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
    final fileSize = fields.getUint32(9);
    final created = _Transfer(
      crc,
      layout,
      fileSize == 0 || fileSize > maxFileSize ? null : fileSize,
    );
    (_early.remove(transfer) ?? {}).forEach((number, line) {
      if (number < layout.totalLines) created.lines[number] = line;
    });
    _transfers[transfer] = created;
  }
}
