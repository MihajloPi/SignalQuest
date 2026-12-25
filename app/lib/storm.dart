// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

/// Warns of thunderstorms that are near or coming closer.
///
/// A forecast for one place does not show a storm next to it, so the current
/// weather is also read at points on rings around the station.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

import 'locator.dart';
import 'weather.dart';

enum StormLevel { none, watch, warning }

/// A place with a thunderstorm at the moment.
class StormCell {
  const StormCell(this.km, this.degrees);

  /// Distance from the station; 0 at the station itself.
  final double km;

  /// The direction in which it is.
  final double degrees;
}

/// An official warning that is about thunderstorms.
class StormAlert {
  const StormAlert(this.event, this.sender, this.start, this.end);
  final String event;
  final String sender;
  final DateTime start;
  final DateTime end;
}

/// What the weather service knows about thunderstorms around a place.
class StormData {
  const StormData({
    this.cells = const [],
    this.forecast = const [],
    this.alerts = const [],
    this.hasForecast = true,
    this.here,
  });
  final List<StormCell> cells;

  /// The hours with thunderstorms at the station.
  final List<DateTime> forecast;
  final List<StormAlert> alerts;

  /// False if the API key does not include the hourly forecast and alerts.
  final bool hasForecast;

  /// The current weather at the station.
  final WeatherReport? here;
}

/// The result of one check.
class StormReport {
  const StormReport({
    required this.level,
    required this.text,
    required this.time,
    this.locator = '',
    this.km,
    this.hasForecast = true,
    this.notifiedLevel = StormLevel.none,
    this.notifiedKm,
    this.notifiedAt,
  });

  static StormReport? parse(String? text) {
    if (text == null) return null;
    try {
      final json = jsonDecode(text) as Map<String, Object?>;
      DateTime? time(String key) => switch (json[key]) {
        final int ms => DateTime.fromMillisecondsSinceEpoch(ms),
        _ => null,
      };
      return StormReport(
        level: StormLevel.values.byName(json['level']! as String),
        text: json['text']! as String,
        time: time('time')!,
        locator: json['locator']! as String,
        km: (json['km'] as num?)?.toDouble(),
        hasForecast: json['forecast']! as bool,
        notifiedLevel: StormLevel.values.byName(
          json['notifiedLevel']! as String,
        ),
        notifiedKm: (json['notifiedKm'] as num?)?.toDouble(),
        notifiedAt: time('notifiedAt'),
      );
    } on Object {
      return null; // written by another version
    }
  }

  final StormLevel level;

  /// All reasons for the level, the most urgent first.
  final String text;
  final DateTime time;

  /// The place that was checked.
  final String locator;

  /// Distance of the closest thunderstorm.
  final double? km;
  final bool hasForecast;

  /// The last notification since the sky was clear.
  final StormLevel notifiedLevel;
  final double? notifiedKm;
  final DateTime? notifiedAt;

  bool isOld(DateTime now) =>
      now.difference(time) > const Duration(minutes: 45);

  /// Whether this needs a new notification: something got worse, or it still
  /// goes on after a long time.
  bool get needsNotice {
    if (level == StormLevel.none) return false;
    if (level.index > notifiedLevel.index) return true;
    if (km case final now? when now < (notifiedKm ?? double.infinity)) {
      return true;
    }
    final last = notifiedAt;
    return last == null || time.difference(last) > const Duration(hours: 6);
  }

  StormReport notified() => _copy(level, km, time);

  StormReport _copy(StormLevel level, double? km, DateTime? at) => StormReport(
    level: this.level,
    text: text,
    time: time,
    locator: locator,
    km: this.km,
    hasForecast: hasForecast,
    notifiedLevel: level,
    notifiedKm: km,
    notifiedAt: at,
  );

  String toJson() => jsonEncode({
    'level': level.name,
    'text': text,
    'time': time.millisecondsSinceEpoch,
    'locator': locator,
    'km': km,
    'forecast': hasForecast,
    'notifiedLevel': notifiedLevel.name,
    'notifiedKm': notifiedKm,
    'notifiedAt': notifiedAt?.millisecondsSinceEpoch,
  });
}

String _clock(DateTime t) {
  final local = t.toLocal();
  return '${local.hour.toString().padLeft(2, '0')}:'
      '${local.minute.toString().padLeft(2, '0')}';
}

/// Judges [data]. [previous] is the last report for the same place.
StormReport judgeStorms(
  StormData data, {
  required DateTime now,
  String locator = '',
  StormReport? previous,
}) {
  final reasons = <(StormLevel, String)>[];

  double? nearest;
  if (data.cells.isNotEmpty) {
    final cell = data.cells.reduce((a, b) => b.km < a.km ? b : a);
    final km = nearest = cell.km;
    final before =
        previous != null &&
            now.difference(previous.time) < const Duration(hours: 1)
        ? previous.km
        : null;
    final closer = before != null && km < before;
    if (km == 0) {
      reasons.add((StormLevel.warning, 'Thunderstorm at your place'));
    } else {
      reasons.add((
        km <= 30 || closer ? StormLevel.warning : StormLevel.watch,
        'Thunderstorm about ${km.round()} km ${compassPoint(cell.degrees)}'
            '${closer ? ', coming closer' : ''}',
      ));
    }
  }

  for (final hour in data.forecast) {
    final wait = hour.difference(now);
    if (wait > const Duration(hours: 12)) break;
    if (wait < const Duration(hours: -1)) continue;
    reasons.add((
      wait <= const Duration(hours: 1) ? StormLevel.warning : StormLevel.watch,
      wait.isNegative
          ? 'Thunderstorm forecast for this hour'
          : 'Thunderstorm forecast at ${_clock(hour)}',
    ));
    break;
  }

  for (final alert in data.alerts) {
    if (alert.end.isBefore(now)) continue;
    if (alert.start.difference(now) > const Duration(hours: 12)) continue;
    final severe = RegExp(
      r'orange|red|severe|extreme',
      caseSensitive: false,
    ).hasMatch(alert.event);
    reasons.add((
      severe && !alert.start.isAfter(now)
          ? StormLevel.warning
          : StormLevel.watch,
      '${alert.sender}: ${alert.event}, '
          '${_clock(alert.start)}-${_clock(alert.end)}',
    ));
  }

  final level = reasons.fold(
    StormLevel.none,
    (worst, r) => r.$1.index > worst.index ? r.$1 : worst,
  );
  final sorted = [
    for (final l in StormLevel.values.reversed)
      for (final (level, text) in reasons)
        if (level == l) text,
  ];
  final quiet = level == StormLevel.none;
  return StormReport(
    level: level,
    text: sorted.toSet().join('. '),
    time: now,
    locator: locator,
    km: nearest,
    hasForecast: data.hasForecast,
    notifiedLevel: quiet
        ? StormLevel.none
        : previous?.notifiedLevel ?? StormLevel.none,
    notifiedKm: quiet ? null : previous?.notifiedKm,
    notifiedAt: quiet ? null : previous?.notifiedAt,
  );
}

/// OpenWeatherMap's numbers for the kinds of thunderstorms.
bool isThunderstorm(Object? weather) =>
    weather is List &&
    weather.any((w) {
      final id = (w as Map<String, Object?>)['id'];
      return id is int && id >= 200 && id < 300;
    });

/// The thunderstorm hours and warnings in an answer of One Call 3.0.
StormData parseOneCall(
  Map<String, Object?> json,
  List<StormCell> cells, [
  WeatherReport? here,
]) {
  DateTime time(Object? seconds) =>
      DateTime.fromMillisecondsSinceEpoch((seconds! as num).toInt() * 1000);
  final storm = RegExp(
    r'thunder|lightning|tstorm|grmlj|grmlja|oluj|gewitter',
    caseSensitive: false,
  );
  return StormData(
    cells: cells,
    here: here,
    forecast: [
      for (final hour in json['hourly'] as List? ?? const [])
        if (isThunderstorm((hour as Map<String, Object?>)['weather']))
          time(hour['dt']),
    ],
    alerts: [
      for (final alert in json['alerts'] as List? ?? const [])
        if (alert case final Map<String, Object?> a
            when storm.hasMatch(
              '${a['event']} ${a['description']} ${a['tags']}',
            ))
          StormAlert(
            a['event'] as String? ?? 'Thunderstorm',
            a['sender_name'] as String? ?? 'Official warning',
            time(a['start']),
            time(a['end']),
          ),
    ],
  );
}

/// Reads the weather at and around a place.
class StormService {
  static const _host = 'api.openweathermap.org';
  static const _timeout = Duration(seconds: 15);
  static const rings = [25.0, 50.0, 75.0]; // km
  static const _directions = 8;

  /// The station first, then the rings from the inside.
  static List<(GeoPoint, StormCell)> pointsAround(GeoPoint p) => [
    (p, const StormCell(0, 0)),
    for (final km in rings)
      for (var i = 0; i < _directions; i++)
        (
          destination(p, i * 360 / _directions, km),
          StormCell(km, i * 360 / _directions),
        ),
  ];

  /// Throws a [WeatherException] if too little is known to judge. [here] is
  /// the weather at [point] if it is known already.
  Future<StormData> fetch(
    GeoPoint point,
    String apiKey, {
    WeatherReport? here,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = _timeout
      ..maxConnectionsPerHost = 6;
    try {
      return await collect(
        point,
        here: here,
        get: (path, p, more) async {
          final request = await client.getUrl(
            Uri.https(_host, path, {
              'lat': p.latitude.toStringAsFixed(2),
              'lon': p.longitude.toStringAsFixed(2),
              'units': 'metric',
              'appid': apiKey,
              ...more,
            }),
          );
          final response = await request.close().timeout(_timeout);
          final body = await response
              .transform(utf8.decoder)
              .join()
              .timeout(_timeout);
          return (response.statusCode, jsonDecode(body));
        },
      );
    } finally {
      client.close(force: true);
    }
  }

  /// Asks for everything with [get], which returns the status and the answer.
  static Future<StormData> collect(
    GeoPoint point, {
    required Future<(int, Object?)> Function(
      String path,
      GeoPoint p,
      Map<String, String> more,
    )
    get,
    WeatherReport? here,
  }) async {
    var failed = 0;
    var atHome = here;
    final cells = <StormCell>[];
    Future<void> look(GeoPoint p, StormCell cell) async {
      try {
        var json = cell.km == 0 ? here?.json : null;
        if (json == null) {
          final (status, answer) = await get('/data/2.5/weather', p, const {});
          if (status != HttpStatus.ok) {
            failed++;
            return;
          }
          json = answer! as Map<String, Object?>;
          if (cell.km == 0) atHome = WeatherReport.fromJson(json);
        }
        if (isThunderstorm(json['weather'])) cells.add(cell);
      } on Exception {
        failed++;
      }
    }

    final points = pointsAround(point);
    final forecast = get('/data/3.0/onecall', point, const {
      'exclude': 'current,minutely,daily',
    }).then<(int, Object?)>((r) => r, onError: (Object _) => (0, null));
    await Future.wait([for (final (p, cell) in points) look(p, cell)]);
    final (status, json) = await forecast;
    if (failed > points.length ~/ 4 ||
        status != HttpStatus.ok && status != HttpStatus.unauthorized) {
      throw const WeatherException('Could not check for thunderstorms');
    }
    if (status == HttpStatus.unauthorized) {
      return StormData(cells: cells, hasForecast: false, here: atHome);
    }
    return parseOneCall(json! as Map<String, Object?>, cells, atHome);
  }
}

/// The settings and the last report, shared by the app and the background job.
class StormWatch {
  StormWatch(this.prefs, this.service, this.notify);

  static const _enabledKey = 'storm_watch';
  static const _reportKey = 'storm_report';
  static const _triedKey = 'storm_tried';

  /// OpenWeatherMap is never asked more often than this for the same place.
  static const interval = WeatherCache.maxAge;

  final SharedPreferences prefs;
  final StormService service;

  /// Shows a notification, or removes it if the report is null.
  final Future<void> Function(StormReport? report) notify;

  bool get enabled => prefs.getBool(_enabledKey) ?? false;
  Future<void> setEnabled({required bool value}) async {
    await prefs.setBool(_enabledKey, value);
    await prefs.remove(_triedKey);
    if (!value) await notify(null);
  }

  String? _parsed;
  StormReport? _report;

  StormReport? get report {
    final text = prefs.getString(_reportKey);
    if (text != _parsed) {
      _parsed = text;
      _report = StormReport.parse(text);
    }
    return _report;
  }

  bool _checking = false;

  /// Checks unless it was done a moment ago. Throws a [WeatherException].
  Future<void> check({DateTime? now, bool force = false}) async {
    if (_checking) return;
    _checking = true;
    try {
      await prefs.reload(); // the other side may have checked
      if (!enabled) return;
      final time = now ?? DateTime.now();
      final locator = prefs.getString('myloc') ?? '';
      final point = parseMaidenhead(locator);
      final key = prefs.getString('weather_key') ?? '';
      if (point == null || key.isEmpty) {
        throw const WeatherException(
          'The thunderstorm warning needs your locator and an API key',
        );
      }
      final last = report?.locator == locator ? report : null;
      if (!force && last != null && time.difference(last.time) < interval) {
        return;
      }
      // After a failure too, wait before asking again.
      final tried = prefs.getInt(_triedKey);
      if (!force &&
          tried != null &&
          time.millisecondsSinceEpoch - tried < interval.inMilliseconds) {
        throw const WeatherException('Could not check for thunderstorms');
      }
      await prefs.setInt(_triedKey, time.millisecondsSinceEpoch);
      final cache = WeatherCache(prefs);
      final data = await service.fetch(
        point,
        key,
        here: cache.get(locator, time),
      );
      if (data.here case final here? when cache.get(locator, time) == null) {
        await cache.put(locator, here, time);
      }
      var next = judgeStorms(data, now: time, locator: locator, previous: last);
      if (!enabled) return; // turned off meanwhile
      if (next.needsNotice) {
        await notify(next);
        next = next.notified();
      } else if (next.level == StormLevel.none &&
          (last?.level ?? StormLevel.none) != StormLevel.none) {
        await notify(null);
      }
      await prefs.setString(_reportKey, next.toJson());
      await prefs.remove(_triedKey);
    } finally {
      _checking = false;
    }
  }
}
