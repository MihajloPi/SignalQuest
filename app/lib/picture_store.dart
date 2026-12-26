// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

/// The pictures that were received and sent.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'engine.dart';
import 'logbook.dart';
import 'platform.dart';

class PictureRecord {
  PictureRecord({
    required this.file,
    required this.sent,
    required this.time,
    required this.mode,
    required this.call,
  });

  final File file;
  final bool sent;

  /// UTC.
  final DateTime time;
  final String mode;

  /// The other station, or empty.
  String call;

  /// Whether an APT picture is shown in color; null for other pictures.
  bool? get inColor => name.endsWith('_color.png')
      ? true
      : name.endsWith('_regular.png')
      ? false
      : null;

  /// Both channels of an APT picture, if they were kept.
  File get channelsFile => File('${file.path}.apt');

  String get name => file.uri.pathSegments.last;

  String get description => [
    if (call.isNotEmpty) '${sent ? 'to' : 'from'} $call',
    mode,
    '${time.toIso8601String().substring(0, 16).replaceFirst('T', ' ')} UTC',
  ].join(', ');
}

/// Keeps every picture twice: in the gallery of the phone for other apps, and
/// in the app's own storage with the station and the mode.
class PictureStore extends ChangeNotifier {
  PictureStore(this.directory, this.platform) {
    _load();
  }

  /// Older ones are only kept in the gallery.
  static const maxPictures = 500;

  final Directory directory;
  final Platform platform;

  /// Newest first.
  final _records = <PictureRecord>[];

  List<PictureRecord> list({required bool sent}) => [
    for (final r in _records)
      if (r.sent == sent) r,
  ];

  File get _index => File('${directory.path}/index.json');

  void _load() {
    if (!_index.existsSync()) return;
    try {
      for (final r in jsonDecode(_index.readAsStringSync()) as List) {
        final file = File('${directory.path}/${r['file']}');
        if (!file.existsSync()) continue;
        _records.add(
          PictureRecord(
            file: file,
            sent: r['sent'] as bool,
            time: DateTime.parse(r['time'] as String),
            mode: r['mode'] as String,
            call: r['call'] as String,
          ),
        );
      }
    } on Object catch (e) {
      // The pictures themselves are still in the gallery.
      debugPrint('The list of pictures cannot be read: $e');
    }
  }

  void _save() {
    // Renaming replaces the old list only after the new one is complete.
    File('${_index.path}.new')
      ..writeAsStringSync(
        jsonEncode([
          for (final r in _records)
            {
              'file': r.name,
              'sent': r.sent,
              'time': r.time.toIso8601String(),
              'mode': r.mode,
              'call': r.call,
            },
        ]),
        flush: true,
      )
      ..renameSync(_index.path);
    notifyListeners();
  }

  /// Returns the name of the new file.
  Future<String> add(
    PictureData p, {
    required bool sent,
    required String mode,
    required String call,
    AptChannels? channels,
    bool inColor = false,
  }) async {
    final now = DateTime.now().toUtc();
    final base =
        'SignalQuest_${sent ? 'TX' : 'RX'}_${adifDate(now)}_${adifTime(now)}';
    // The time tells pictures of the same second apart.
    final part = now.millisecond.toString().padLeft(3, '0');
    final view = channels == null ? '' : _suffix(color: inColor);
    final name = '${base}_$part$view.png';
    final png = await platform.encodePng(p.rgba, p.width, p.height);
    directory.createSync(recursive: true);
    final file = File('${directory.path}/$name')..writeAsBytesSync(png);
    if (channels != null) {
      File('${file.path}.apt').writeAsBytesSync(channels.toFile());
    }
    _records.insert(
      0,
      PictureRecord(file: file, sent: sent, time: now, mode: mode, call: call),
    );
    while (_records.length > maxPictures) {
      _deleteFile(_records.removeLast());
    }
    _save();
    await platform.savePicture(name, png);
    return name;
  }

  static String _suffix({required bool color}) => color ? '_color' : '_regular';

  /// Shows [record] in another way from now on. The gallery gets a copy.
  Future<PictureRecord> replace(
    PictureRecord record,
    PictureData p, {
    required bool color,
  }) async {
    final base = record.name.replaceFirst(RegExp(r'(_[a-z]+)?\.png$'), '');
    final name = '$base${_suffix(color: color)}.png';
    final png = await platform.encodePng(p.rgba, p.width, p.height);
    // Deleted meanwhile, or changed already.
    final i = _records.indexOf(record);
    if (i < 0 || name == record.name) return record;
    final file = File('${directory.path}/$name')..writeAsBytesSync(png);
    final changed = PictureRecord(
      file: file,
      sent: record.sent,
      time: record.time,
      mode: record.mode,
      call: record.call,
    );
    record.channelsFile.renameSync(changed.channelsFile.path);
    _records[i] = changed;
    _save();
    record.file.deleteSync();
    await platform.savePicture(name, png);
    return changed;
  }

  /// SSTV stations send their callsign within seconds after the picture.
  void nameLastReceived(String call) {
    final last = list(sent: false).firstOrNull;
    if (last == null ||
        last.mode != 'SSTV' ||
        last.call.isNotEmpty ||
        DateTime.now().difference(last.time) > const Duration(seconds: 30)) {
      return;
    }
    last.call = call;
    _save();
  }

  /// Leaves the copy in the gallery.
  void delete(PictureRecord record) {
    _records.remove(record);
    _deleteFile(record);
    _save();
  }

  void _deleteFile(PictureRecord record) {
    for (final f in [record.file, record.channelsFile]) {
      if (f.existsSync()) f.deleteSync();
    }
  }
}
