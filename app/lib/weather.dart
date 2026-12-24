/// Current weather from OpenWeatherMap.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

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

class WeatherService {
  static const _host = 'api.openweathermap.org';
  static const _timeout = Duration(seconds: 15);

  /// Throws a [WeatherException] if there is no report.
  Future<String> fetch(GeoPoint point, String apiKey) async {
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
          'OpenWeatherMap does not accept the API key. A new key can take '
          'two hours to work.',
        );
      }
      if (response.statusCode != HttpStatus.ok) {
        throw WeatherException(
          'OpenWeatherMap answered with error ${response.statusCode}',
        );
      }
      return describeWeather(jsonDecode(body) as Map<String, Object?>);
    } on IOException {
      throw const WeatherException('Could not reach OpenWeatherMap');
    } on TimeoutException {
      throw const WeatherException('OpenWeatherMap did not answer');
    } on FormatException {
      throw const WeatherException('OpenWeatherMap sent an invalid answer');
    } finally {
      client.close(force: true);
    }
  }
}
