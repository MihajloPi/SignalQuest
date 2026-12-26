// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

/// The operator's own station, as in fldigi's Operator-Station settings.
library;

class StationField {
  const StationField(
    this.key,
    this.label,
    this.tag,
    this.adif, {
    this.hint = '',
    this.upper = false,
  });

  /// Preference key.
  final String key;
  final String label;

  /// Macro tag that inserts the value.
  final String tag;

  /// ADIF field written with each contact.
  final String adif;
  final String hint;
  final bool upper;
}

const stationFields = [
  StationField(
    'mycall',
    'Station callsign',
    '<MYCALL>',
    'STATION_CALLSIGN',
    upper: true,
  ),
  StationField(
    'myop',
    'Operator callsign',
    '<MYOP>',
    'OPERATOR',
    hint: 'If different from the station callsign',
    upper: true,
  ),
  StationField('myname', 'Operator name', '<MYNAME>', 'MY_NAME'),
  StationField(
    'myrig',
    'Rig',
    '<MYRIG>',
    'MY_RIG',
    hint: 'For example IC-7300',
  ),
  StationField(
    'mypower',
    'Power (W)',
    '<TX_PWR>',
    'TX_PWR',
    hint: 'For example 50',
  ),
  StationField(
    'myant',
    'Antenna',
    '<MYANT>',
    'MY_ANTENNA',
    hint: 'For example dipole, 10 m up',
  ),
  StationField(
    'myqth',
    'City (QTH)',
    '<MYQTH>',
    'MY_CITY',
    hint: 'For example Nis, or 15km SE from Nis',
  ),
  StationField(
    'myloc',
    'Locator',
    '<MYLOC>',
    'MY_GRIDSQUARE',
    hint: 'Maidenhead grid square, for example JJ00aa',
  ),
  StationField('mystate', 'State / province', '<MYSTATE>', 'MY_STATE'),
  StationField('mycountry', 'Country', '<MYCOUNTRY>', 'MY_COUNTRY'),
  StationField('mycounty', 'County / region', '<MYCOUNTY>', 'MY_CNTY'),
];

/// ADIF wants the state before a county of the United States: "FL,Miami-Dade".
String adifCounty(Map<String, String> station) {
  final county = station['mycounty']!.trim(),
      state = station['mystate']!.trim();
  final american = const {
    'united states',
    'united states of america',
    'usa',
  }.contains(station['mycountry']!.trim().toLowerCase());
  return american &&
          county.isNotEmpty &&
          !county.contains(',') &&
          RegExp(r'^[A-Z]{2}$').hasMatch(state)
      ? '$state,$county'
      : county;
}

/// A callsign has letters and at least one digit, and may have / parts.
bool looksLikeCallsign(String s) =>
    RegExp(r'^[A-Z0-9/]{3,}$').hasMatch(s) &&
    RegExp('[A-Z]').hasMatch(s) &&
    RegExp('[0-9]').hasMatch(s);
