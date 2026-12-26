// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

/// The texts of contacts and radiograms that were kept.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

enum TextGroup { contact, received, sent }

/// A piece of a text, or the name of a file in the picture store.
class TextPart {
  const TextPart(this.text, {this.sent = false, this.isPicture = false});
  final String text;
  final bool sent;
  final bool isPicture;
}

class TextRecord {
  const TextRecord({
    required this.group,
    required this.time,
    required this.mode,
    required this.call,
    required this.parts,
    this.name = '',
  });

  final TextGroup group;

  /// UTC.
  final DateTime time;
  final String mode;

  /// The other station, or empty.
  final String call;
  final List<TextPart> parts;

  /// The file, given when it is stored.
  final String name;

  String get plainText =>
      [for (final p in parts) p.isPicture ? '[picture]' : p.text.trim()]
          .join('\n')
          .trim();

  String get title => call.isNotEmpty
      ? call
      : switch (group) {
          TextGroup.contact => 'Contact',
          TextGroup.received => 'Received text',
          TextGroup.sent => 'Sent radiogram',
        };

  String get description => [
    if (mode.isNotEmpty) mode,
    '${time.toIso8601String().substring(0, 16).replaceFirst('T', ' ')} UTC',
  ].join(', ');
}

/// Keeps each text in a file of its own.
class TextStore extends ChangeNotifier {
  TextStore(this.directory) {
    _load();
  }

  final Directory directory;

  /// Newest first.
  final _records = <TextRecord>[];

  List<TextRecord> list(TextGroup group) => [
    for (final r in _records)
      if (r.group == group) r,
  ];

  void _load() {
    if (!directory.existsSync()) return;
    for (final file in directory.listSync().whereType<File>()) {
      if (!file.path.endsWith('.json')) continue;
      try {
        final r = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
        _records.add(
          TextRecord(
            name: file.uri.pathSegments.last,
            group: TextGroup.values.byName(r['group'] as String),
            time: DateTime.parse(r['time'] as String),
            mode: r['mode'] as String,
            call: r['call'] as String,
            parts: [
              for (final p in r['parts'] as List)
                TextPart(
                  p['text'] as String,
                  sent: p['sent'] as bool,
                  isPicture: p['picture'] as bool,
                ),
            ],
          ),
        );
      } on Object catch (e) {
        // One damaged file does not hide the others.
        debugPrint('${file.path} cannot be read: $e');
      }
    }
    _records.sort((a, b) => b.time.compareTo(a.time));
  }

  void add(TextRecord r) {
    directory.createSync(recursive: true);
    var name = '${r.time.microsecondsSinceEpoch}';
    while (File('${directory.path}/$name.json').existsSync()) {
      name += '_';
    }
    name += '.json';
    File('${directory.path}/$name.new')
      ..writeAsStringSync(
        jsonEncode({
          'group': r.group.name,
          'time': r.time.toIso8601String(),
          'mode': r.mode,
          'call': r.call,
          'parts': [
            for (final p in r.parts)
              {'text': p.text, 'sent': p.sent, 'picture': p.isPicture},
          ],
        }),
        flush: true,
      )
      ..renameSync('${directory.path}/$name');
    _records.insert(
      0,
      TextRecord(
        name: name,
        group: r.group,
        time: r.time,
        mode: r.mode,
        call: r.call,
        parts: r.parts,
      ),
    );
    notifyListeners();
  }

  void delete(TextRecord record) {
    _records.remove(record);
    final file = File('${directory.path}/${record.name}');
    if (file.existsSync()) file.deleteSync();
    notifyListeners();
  }
}
