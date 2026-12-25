// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

/// Position, satellites and compass from Android; see LocationSource.kt.
library;

import 'package:flutter/services.dart';

import 'locator.dart';

enum PositionSource {
  network('Mobile network and Wi-Fi'),
  satellite('Satellites');

  const PositionSource(this.label);
  final String label;
}

class PositionFix {
  const PositionFix({
    required this.source,
    required this.point,
    required this.accuracy,
    required this.time,
    this.altitude,
  });
  final PositionSource source;
  final GeoPoint point;

  /// Radius in metres that holds the true position with 68 % probability.
  final double accuracy;
  final DateTime time;

  /// Metres above the ellipsoid.
  final double? altitude;
}

/// The systems, in the order of the lists. Each has a symbol of its own.
enum SatelliteSystem {
  gps('GPS'),
  glonass('GLONASS'),
  galileo('GALILEO'),
  beidou('BEIDOU'),
  qzss('QZSS'),
  sbas('SBAS'),
  unknown('UNKNOWN');

  const SatelliteSystem(this.label);
  final String label;

  static SatelliteSystem of(String name) => values.firstWhere(
    (s) => s.label == name.toUpperCase(),
    orElse: () => unknown,
  );
}

class Satellite {
  const Satellite({
    required this.system,
    required this.id,
    required this.signal,
    required this.elevation,
    required this.azimuth,
    required this.used,
  });

  final SatelliteSystem system;
  final int id;

  /// Carrier to noise density in dB-Hz; 0 when it is not received.
  final double signal;

  /// In degrees above the horizon, and clockwise from true north.
  final double elevation;
  final double azimuth;

  /// Whether it is part of the position fix.
  final bool used;
}

/// Everything known so far. Each event replaces one part of it.
class PositioningState {
  const PositioningState({
    this.fixes = const {},
    this.satellites = const [],
    this.heading,
    this.declination,
    this.networkEnabled = true,
    this.satelliteEnabled = true,
  });

  final Map<PositionSource, PositionFix> fixes;
  final List<Satellite> satellites;

  /// Where the top of the phone points, in degrees from true north. Null
  /// without a compass.
  final double? heading;

  /// How far the compass needle points east of true north, in degrees. Known
  /// after the first fix.
  final double? declination;
  final bool networkEnabled;
  final bool satelliteEnabled;

  /// The network position arrives first; a satellite fix replaces it.
  PositionFix? get best =>
      fixes[PositionSource.satellite] ?? fixes[PositionSource.network];

  PositioningState apply(Map<Object?, Object?> event) {
    double number(String key) => (event[key]! as num).toDouble();
    switch (event['type']) {
      case 'fix':
        final fix = PositionFix(
          source: event['source'] == 'network'
              ? PositionSource.network
              : PositionSource.satellite,
          point: GeoPoint(number('latitude'), number('longitude')),
          accuracy: number('accuracy'),
          time: DateTime.fromMillisecondsSinceEpoch(event['time']! as int),
          altitude: (event['altitude'] as num?)?.toDouble(),
        );
        return _copy(
          fixes: {...fixes, fix.source: fix},
          declination: (event['declination'] as num?)?.toDouble(),
        );
      case 'satellites':
        return _copy(
          satellites: [
            for (final s in event['list']! as List<Object?>)
              _satellite(s! as Map<Object?, Object?>),
          ],
        );
      case 'heading':
        return _copy(heading: number('degrees'));
      case 'providers':
        return _copy(
          networkEnabled: event['network']! as bool,
          satelliteEnabled: event['satellite']! as bool,
        );
      default:
        return this;
    }
  }

  static Satellite _satellite(Map<Object?, Object?> map) => Satellite(
    system: SatelliteSystem.of(map['system']! as String),
    id: map['id']! as int,
    signal: (map['signal']! as num).toDouble(),
    elevation: (map['elevation']! as num).toDouble(),
    azimuth: (map['azimuth']! as num).toDouble(),
    used: map['used']! as bool,
  );

  PositioningState _copy({
    Map<PositionSource, PositionFix>? fixes,
    List<Satellite>? satellites,
    double? heading,
    double? declination,
    bool? networkEnabled,
    bool? satelliteEnabled,
  }) => PositioningState(
    fixes: fixes ?? this.fixes,
    satellites: satellites ?? this.satellites,
    heading: heading ?? this.heading,
    declination: declination ?? this.declination,
    networkEnabled: networkEnabled ?? this.networkEnabled,
    satelliteEnabled: satelliteEnabled ?? this.satelliteEnabled,
  );
}

/// The receivers run only while somebody listens to [events].
class Positioning {
  const Positioning();
  static const _channel = MethodChannel(
    'io.github.mihajlopi.signalquest/platform',
  );
  static const _events = EventChannel(
    'io.github.mihajlopi.signalquest/position',
  );

  /// Asks for the location permission if needed; true when granted.
  Future<bool> requestPermission() async =>
      await _channel.invokeMethod<bool>('requestLocation') ?? false;

  Future<void> openLocationSettings() =>
      _channel.invokeMethod('openLocationSettings');

  Stream<Map<Object?, Object?>> events() => _events
      .receiveBroadcastStream()
      .map((event) => event as Map<Object?, Object?>);
}
