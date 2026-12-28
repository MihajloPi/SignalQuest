// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

/// Current weather from OpenWeatherMap.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';

import 'ascii.dart';
import 'locator.dart';

/// Why there is no weather, in words for the user.
class WeatherException implements Exception {
  const WeatherException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// The report in one ASCII line, for example "clear sky, 12C, humidity 60%,
/// 1015 hPa, wind 3 m/s SE".
String describeWeather(Map<String, Object?> json) {
  final conditions = json['weather'] as List<Object?>? ?? const [];
  final main = json['main'] as Map<String, Object?>? ?? const {};
  final wind = json['wind'] as Map<String, Object?>? ?? const {};
  final temperature = main['temp'] as num?;
  final humidity = main['humidity'] as num?;
  final pressure = main['pressure'] as num?;
  final speed = wind['speed'] as num?;
  final direction = wind['deg'] as num?;
  return ascii(
    [
      if (conditions.isNotEmpty)
        '${(conditions.first! as Map<String, Object?>)['description']}',
      if (temperature != null) '${temperature.round()}C',
      if (humidity != null) 'humidity ${humidity.round()}%',
      if (pressure != null) '${pressure.round()} hPa',
      if (speed != null)
        [
          'wind ${speed.round()} m/s',
          if (direction != null) compassPoint(direction.toDouble()),
        ].join(' '),
    ].join(', '),
  );
}

/// The current weather at one place.
class WeatherReport {
  const WeatherReport({
    required this.text,
    this.description = '',
    this.icon = '',
    this.temperature,
    this.feelsLike,
    this.humidity,
    this.pressure,
    this.windSpeed,
    this.windDirection,
    this.clouds,
    this.visibility,
    this.time,
    this.json = const {},
  });

  factory WeatherReport.fromJson(Map<String, Object?> json) {
    final conditions = json['weather'] as List<Object?>? ?? const [];
    final condition = conditions.isEmpty
        ? const <String, Object?>{}
        : conditions.first! as Map<String, Object?>;
    final main = json['main'] as Map<String, Object?>? ?? const {};
    final wind = json['wind'] as Map<String, Object?>? ?? const {};
    final clouds = json['clouds'] as Map<String, Object?>? ?? const {};
    final time = json['dt'] as num?;
    return WeatherReport(
      json: json,
      text: describeWeather(json),
      description: condition['description'] as String? ?? '',
      icon: condition['icon'] as String? ?? '',
      temperature: (main['temp'] as num?)?.toDouble(),
      feelsLike: (main['feels_like'] as num?)?.toDouble(),
      humidity: (main['humidity'] as num?)?.toDouble(),
      pressure: (main['pressure'] as num?)?.toDouble(),
      windSpeed: (wind['speed'] as num?)?.toDouble(),
      windDirection: (wind['deg'] as num?)?.toDouble(),
      clouds: (clouds['all'] as num?)?.toDouble(),
      visibility: (json['visibility'] as num?)?.toDouble(),
      time: time == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(time.toInt() * 1000),
    );
  }

  /// The answer of OpenWeatherMap.
  final Map<String, Object?> json;

  /// One ASCII line for the air.
  final String text;
  final String description;

  /// OpenWeatherMap's code: a number for the kind, and d or n for day or night.
  final String icon;

  /// In degrees Celsius.
  final double? temperature, feelsLike;

  /// In percent.
  final double? humidity, clouds;

  /// In hPa.
  final double? pressure;

  /// In m/s, and the degrees that it comes from.
  final double? windSpeed, windDirection;

  /// In metres.
  final double? visibility;

  /// When it was measured.
  final DateTime? time;
}

/// The API key in [text], which may be a copied address or have spaces in it.
String cleanWeatherKey(String text) {
  final compact = text.replaceAll(RegExp(r'\s'), '');
  return RegExp(
        r'(?<![0-9a-f])[0-9a-f]{32}(?![0-9a-f])',
        caseSensitive: false,
      ).stringMatch(compact) ??
      compact;
}

/// Why [key] cannot be right, or null.
String? weatherKeyProblem(String key) {
  if (key.length != 32) {
    return 'An OpenWeatherMap API key has 32 characters, this one has '
        '${key.length}. Copy it again from "My API keys".';
  }
  if (!RegExp(r'^[0-9a-fA-F]+$').hasMatch(key)) {
    return 'An OpenWeatherMap API key has only the digits 0-9 and the letters '
        'a-f. Copy it again from "My API keys".';
  }
  return null;
}

/// Keeps the last report, also when the app is closed, so that OpenWeatherMap
/// is not asked twice within [maxAge] for the same place.
class WeatherCache {
  WeatherCache(this.prefs);
  final SharedPreferences prefs;

  static const maxAge = Duration(minutes: 10);
  static const _key = 'weather_report';

  WeatherReport? get(String locator, DateTime now) {
    try {
      final saved =
          jsonDecode(prefs.getString(_key) ?? '') as Map<String, Object?>;
      final age = now.difference(
        DateTime.fromMillisecondsSinceEpoch(saved['fetched']! as int),
      );
      if (saved['locator'] != locator || age.isNegative || age >= maxAge) {
        return null;
      }
      return WeatherReport.fromJson(saved['report']! as Map<String, Object?>);
    } on Object {
      return null; // nothing saved, or by another version
    }
  }

  Future<void> put(String locator, WeatherReport report, DateTime now) =>
      prefs.setString(
        _key,
        jsonEncode({
          'locator': locator,
          'fetched': now.millisecondsSinceEpoch,
          'report': report.json,
        }),
      );
}

class WeatherService {
  /// OpenWeatherMap's picture for the icon [code]; null if there is none.
  Future<Uint8List?> icon(String code) async {
    if (!RegExp(r'^\d\d[dn]$').hasMatch(code)) return null;
    return _picture('/img/wn/$code@2x.png');
  }

  /// OpenWeather's white logo, which its terms ask for; null if there is none.
  Future<Uint8List?> logo() =>
      _picture('/payload/api/media/file/logo_white.png');

  Future<Uint8List?> _picture(String path) async {
    final client = HttpClient()..connectionTimeout = _timeout;
    try {
      final request = await client.getUrl(
        Uri.https('openweathermap.org', path),
      );
      final response = await request.close().timeout(_timeout);
      if (response.statusCode != HttpStatus.ok) return null;
      final bytes = BytesBuilder();
      await response.forEach(bytes.add).timeout(_timeout);
      return bytes.takeBytes();
    } on Exception {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static const _host = 'api.openweathermap.org';
  static const _timeout = Duration(seconds: 15);

  /// Throws a [WeatherException] if there is no report.
  Future<WeatherReport> fetch(GeoPoint point, String apiKey) async {
    final client = HttpClient()..connectionTimeout = _timeout;
    try {
      final request = await client.getUrl(
        Uri.https(_host, '/data/2.5/weather', {
          // The centre of the locator square is precise enough.
          'lat': point.latitude.toStringAsFixed(2),
          'lon': point.longitude.toStringAsFixed(2),
          'units': 'metric',
          'appid': apiKey,
        }),
      );
      final response = await request.close().timeout(_timeout);
      final body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(_timeout);
      if (response.statusCode == HttpStatus.unauthorized) {
        throw const WeatherException(
          'OpenWeatherMap does not accept the API key yet. A new key works '
          'after up to two hours, and only when you have confirmed the e-mail '
          'address of your account.',
        );
      }
      if (response.statusCode != HttpStatus.ok) {
        throw WeatherException(
          'OpenWeatherMap answered with error ${response.statusCode}',
        );
      }
      return WeatherReport.fromJson(jsonDecode(body) as Map<String, Object?>);
    } on IOException {
      throw const WeatherException(
        'Could not reach OpenWeatherMap. Check the connection, and in '
        "Android's App info > Mobile data usage that SignalQuest may use the "
        'network.',
      );
    } on TimeoutException {
      throw const WeatherException('OpenWeatherMap did not answer');
    } on FormatException {
      throw const WeatherException('OpenWeatherMap sent an invalid answer');
    } finally {
      client.close(force: true);
    }
  }
}
