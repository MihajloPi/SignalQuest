// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:convert';
import 'dart:io';

/// A logged contact. Keys are ADIF field names, all times are UTC.
typedef Contact = Map<String, String>;

const _bands = <(double, double, String)>[
  (0.1357, 0.1378, '2190m'),
  (0.472, 0.479, '630m'),
  (1.8, 2.0, '160m'),
  (3.5, 4.0, '80m'),
  (5.06, 5.45, '60m'),
  (7.0, 7.3, '40m'),
  (10.1, 10.15, '30m'),
  (14.0, 14.35, '20m'),
  (18.068, 18.168, '17m'),
  (21.0, 21.45, '15m'),
  (24.89, 24.99, '12m'),
  (28.0, 29.7, '10m'),
  (50, 54, '6m'),
  (70, 71, '4m'),
  (144, 148, '2m'),
  (222, 225, '1.25m'),
  (420, 450, '70cm'),
  (902, 928, '33cm'),
  (1240, 1300, '23cm'),
];

/// ADIF band for a frequency in MHz, or '' outside the amateur bands.
String bandOf(double mhz) {
  for (final (low, high, name) in _bands) {
    if (mhz >= low && mhz <= high) return name;
  }
  return '';
}

String _digits(int n, [int width = 2]) => n.toString().padLeft(width, '0');
String adifDate(DateTime t) =>
    '${_digits(t.year, 4)}${_digits(t.month)}${_digits(t.day)}';
String adifTime(DateTime t) =>
    '${_digits(t.hour)}${_digits(t.minute)}${_digits(t.second)}';

/// Lengths count UTF-8 bytes, as in the desktop program.
String toAdif(Iterable<Contact> contacts) {
  String field(String name, String value) =>
      '<$name:${utf8.encode(value).length}>$value';
  final out = StringBuffer()
    ..writeln('SignalQuest logbook')
    ..write(field('ADIF_VER', '3.1.4'))
    ..write(field('PROGRAMID', 'SignalQuest'))
    ..writeln('<EOH>');
  for (final c in contacts) {
    for (final e in c.entries) {
      if (e.value.isNotEmpty) out.write(field(e.key, e.value));
    }
    out.writeln('<EOR>');
  }
  return out.toString();
}

List<Contact> parseAdif(List<int> bytes) {
  final contacts = <Contact>[];
  var record = <String, String>{};
  var i = 0;
  while ((i = bytes.indexOf(0x3C, i)) >= 0) {
    final end = bytes.indexOf(0x3E, i);
    if (end < 0) break;
    final tag = latin1.decode(bytes.sublist(i + 1, end)).split(':');
    final name = tag[0].toUpperCase();
    i = end + 1;
    if (name == 'EOH') {
      record = {};
    } else if (name == 'EOR') {
      if (record.isNotEmpty) contacts.add(record);
      record = {};
    } else if (tag.length > 1) {
      final stop = i + (int.tryParse(tag[1]) ?? 0);
      if (stop > bytes.length) break;
      record[name] = utf8.decode(bytes.sublist(i, stop), allowMalformed: true);
      i = stop;
    }
  }
  return contacts;
}

/// The contacts, kept in an ADIF file.
class Logbook {
  Logbook(this.file) {
    if (file.existsSync()) contacts.addAll(parseAdif(file.readAsBytesSync()));
  }

  final File file;
  final contacts = <Contact>[];

  /// Writes a new file first, so that the old one survives a failure.
  void save() {
    final next = File('${file.path}.new')
      ..writeAsStringSync(toAdif(contacts), flush: true);
    next.renameSync(file.path);
  }
}
