// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import 'station.dart';

class Macro {
  const Macro(this.name, this.text);
  final String name;
  final String text;
}

const defaultMacros = [
  Macro('CQ', 'CQ CQ CQ de <MYCALL> <MYCALL> <MYCALL> pse k\n'),
  Macro('Answer', '<CALL> de <MYCALL> <MYCALL> k\n'),
  Macro(
    'Report',
    '<CALL> de <MYCALL>\nUR RST <RST> <RST>\nName <MYNAME>\nQTH <MYQTH>\n'
        'Loc <MYLOC>\nBTU <CALL> de <MYCALL> k\n',
  ),
  Macro(
    'Brag',
    '<CALL> de <MYCALL>\nRig: <MYRIG>\nPower: <TX_PWR> W\nAnt: <MYANT>\n'
        'QTH: <MYQTH>\nLoc: <MYLOC>\nSoftware: SignalQuest on Android\n'
        'BTU <CALL> de <MYCALL> k\n',
  ),
  Macro('WX', 'WX at <MYQTH>: <WX>\n'),
  Macro('73', '<CALL> de <MYCALL> TNX QSO 73 sk\n'),
];

/// Is replaced with the current weather from OpenWeatherMap.
const weatherTag = '<WX>';

/// Tags that do not come from the station settings.
const contactTags = {
  '<CALL>': 'Their callsign',
  '<NAME>': 'Their name',
  '<QTH>': 'Their QTH',
  '<LOC>': 'Their locator',
  '<RST>': 'Report you send',
  '<MYRST>': 'Report you got',
  '<MODE>': 'Current mode',
  '<FREQ>': 'Radio frequency (MHz)',
  '<ZDT>': 'Date and time, UTC',
  weatherTag: 'Weather here',
};

enum Missing { nothing, theirCall, station }

class Expansion {
  const Expansion(this.text, this.missing);
  final String text;
  final Missing missing;
}

/// How the place of the station is sent.
enum QthStyle {
  both('Name and locator'),
  name('Name only'),
  locator('Locator only');

  const QthStyle(this.label);
  final String label;

  /// Prepares [template], if it asks for the place, and the [values] for
  /// [expandMacro]. If the wanted form is not known the other one is sent.
  String apply(String template, Map<String, String> values) {
    const qth = '<MYQTH>', loc = '<MYLOC>';
    if (this == both || !template.contains(qth)) return template;
    final name = values[qth] ?? '', locator = values[loc] ?? '';
    final wanted = this == QthStyle.name ? name : locator;
    values[qth] = wanted.isNotEmpty ? wanted : '$name$locator';
    // The place is sent once, so the separate locator is left out.
    return template
        .split('\n')
        .where((line) => !line.contains(loc) || line.contains(qth))
        .map((line) => line.replaceAll(loc, '').trimRight())
        .join('\n');
  }
}

/// Replaces the tags in [template]. Both callsigns are required. A line that
/// uses any other unset station value is left out, so that a macro works
/// without filling in every detail.
Expansion expandMacro(String template, Map<String, String> values) {
  if (template.contains('<MYCALL>') && (values['<MYCALL>'] ?? '').isEmpty) {
    return const Expansion('', Missing.station);
  }
  if (template.contains('<CALL>') && (values['<CALL>'] ?? '').isEmpty) {
    return const Expansion('', Missing.theirCall);
  }
  final lines = <String>[];
  for (var line in template.split('\n')) {
    if (stationFields.any(
      (f) => line.contains(f.tag) && (values[f.tag] ?? '').isEmpty,
    )) {
      continue;
    }
    for (final e in values.entries) {
      line = line.replaceAll(e.key, e.value);
    }
    lines.add(line);
  }
  final text = lines.join('\n');
  return Expansion(
    text,
    text.trim().isEmpty ? Missing.station : Missing.nothing,
  );
}
