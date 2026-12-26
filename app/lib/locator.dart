// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

/// Maidenhead locators and the nearest city, computed on the phone.
library;

import 'dart:math' as math;
import 'dart:typed_data';

class GeoPoint {
  const GeoPoint(this.latitude, this.longitude);

  /// In degrees, north and east positive.
  final double latitude;
  final double longitude;
}

class City {
  const City(this.name, this.position);
  final String name;
  final GeoPoint position;
}

/// The six character locator of [p], for example JJ00aa.
String maidenhead(GeoPoint p) {
  // The poles and the date line belong to the last square.
  final lon = (p.longitude + 180).clamp(0.0, 359.999999);
  final lat = (p.latitude + 90).clamp(0.0, 179.999999);
  String letter(int first, double value) =>
      String.fromCharCode(first + value.floor());
  const upperA = 0x41;
  const lowerA = 0x61;
  return [
    letter(upperA, lon / 20),
    letter(upperA, lat / 10),
    (lon % 20) ~/ 2,
    (lat % 10).floor(),
    letter(lowerA, (lon % 2) * 12),
    letter(lowerA, (lat % 1) * 24),
  ].join();
}

/// The centre of a locator of four or six characters, or null if it is not
/// valid.
GeoPoint? parseMaidenhead(String locator) {
  final s = locator.trim().toUpperCase();
  if (!RegExp(r'^[A-R]{2}[0-9]{2}([A-X]{2})?$').hasMatch(s)) return null;
  int letter(int i) => s.codeUnitAt(i) - 0x41;
  int digit(int i) => s.codeUnitAt(i) - 0x30;
  var lon = letter(0) * 20.0 + digit(2) * 2 - 180;
  var lat = letter(1) * 10.0 + digit(3) - 90;
  if (s.length == 6) {
    lon += (letter(4) + 0.5) / 12;
    lat += (letter(5) + 0.5) / 24;
  } else {
    lon += 1;
    lat += 0.5;
  }
  return GeoPoint(lat, lon);
}

double _radians(double degrees) => degrees * math.pi / 180;

const earthRadius = 6371.0;
const earthCircumference = 2 * math.pi * earthRadius;

/// Great circle distance in kilometres.
double distanceKm(GeoPoint a, GeoPoint b) {
  final dLat = _radians(b.latitude - a.latitude);
  final dLon = _radians(b.longitude - a.longitude);
  final h =
      math.pow(math.sin(dLat / 2), 2) +
      math.cos(_radians(a.latitude)) *
          math.cos(_radians(b.latitude)) *
          math.pow(math.sin(dLon / 2), 2);
  return 2 * earthRadius * math.asin(math.min(1, math.sqrt(h)));
}

/// Direction in which [to] lies as seen from [from], in degrees from north.
double bearing(GeoPoint from, GeoPoint to) {
  final lat1 = _radians(from.latitude);
  final lat2 = _radians(to.latitude);
  final dLon = _radians(to.longitude - from.longitude);
  final y = math.sin(dLon) * math.cos(lat2);
  final x =
      math.cos(lat1) * math.sin(lat2) -
      math.sin(lat1) * math.cos(lat2) * math.cos(dLon);
  return (math.atan2(y, x) * 180 / math.pi + 360) % 360;
}

String compassPoint(double degrees) => const [
  'N',
  'NE',
  'E',
  'SE',
  'S',
  'SW',
  'W',
  'NW',
][((degrees % 360) / 45).round() % 8];

/// One of the two ways a signal can take around the Earth.
class SignalPath {
  const SignalPath(this.km, this.bearing, this.points);

  final double km;

  /// Where to turn the antenna, in degrees from north.
  final double bearing;

  /// From the own station to the other one.
  final List<GeoPoint> points;

  static const _lightSpeed = 299792.458; // km/s

  /// The time along the ground. Reflections between the ionosphere and the
  /// ground make the real way slightly longer.
  double get milliseconds => 1000 * km / _lightSpeed;
}

/// The short and the long way from [a] to [b], in opposite directions along
/// the same great circle.
({SignalPath short, SignalPath long}) signalPaths(GeoPoint a, GeoPoint b) {
  final short = distanceKm(a, b);
  final direction = bearing(a, b);
  SignalPath path(double km, double degrees) {
    const step = 100.0; // km
    final count = math.max(1, (km / step).ceil());
    return SignalPath(km, degrees, [
      for (var i = 0; i < count; i++) destination(a, degrees, km * i / count),
      b,
    ]);
  }

  return (
    short: path(short, direction),
    long: path(earthCircumference - short, (direction + 180) % 360),
  );
}

/// The point [km] away from [from] when starting in direction [degrees].
GeoPoint destination(GeoPoint from, double degrees, double km) {
  final angle = km / earthRadius;
  final lat = _radians(from.latitude), direction = _radians(degrees);
  final sinLat =
      math.sin(lat) * math.cos(angle) +
      math.cos(lat) * math.sin(angle) * math.cos(direction);
  final lon = math.atan2(
    math.sin(direction) * math.sin(angle) * math.cos(lat),
    math.cos(angle) - math.sin(lat) * sinLat,
  );
  return GeoPoint(
    math.asin(sinLat.clamp(-1.0, 1.0)) * 180 / math.pi,
    (from.longitude + lon * 180 / math.pi + 540) % 360 - 180,
  );
}

/// The last locator in [text] that is not [own]. Contacts often end with
/// "RR73", which looks like one.
String? findLocator(String text, {String own = ''}) {
  final pattern = RegExp(
    r'\b[A-R]{2}[0-9]{2}(?:[A-X]{2})?\b',
    caseSensitive: false,
  );
  String? found;
  for (final m in pattern.allMatches(text)) {
    final s = m[0]!;
    final upper = s.toUpperCase();
    if (upper == 'RR73' ||
        (own.length >= 4 &&
            upper.startsWith(own.substring(0, 4).toUpperCase()))) {
      continue;
    }
    found = upper.substring(0, 4) + s.substring(4).toLowerCase();
  }
  return found;
}

/// The places of the GeoNames list in assets/cities.tsv.
class Cities {
  const Cities(this.all);

  /// One city per line: name, latitude and longitude, separated by tabs.
  factory Cities.parse(String table) {
    final list = <City>[];
    for (final line in table.split('\n')) {
      final fields = line.split('\t');
      if (fields.length != 3) continue;
      list.add(
        City(
          fields[0],
          GeoPoint(double.parse(fields[1]), double.parse(fields[2])),
        ),
      );
    }
    return Cities(list);
  }

  final List<City> all;

  /// All cities called [name], in either case; the closest to [p] first.
  List<City> named(String name, GeoPoint p) {
    final wanted = name.trim().toLowerCase();
    if (wanted.isEmpty) return const [];
    return [
      for (final city in all)
        if (city.name.toLowerCase() == wanted) city,
    ]..sort(
      (a, b) => distanceKm(p, a.position).compareTo(distanceKm(p, b.position)),
    );
  }

  City? nearest(GeoPoint p) {
    City? best;
    var bestDistance = double.infinity;
    for (final city in all) {
      final distance = distanceKm(p, city.position);
      if (distance < bestDistance) {
        best = city;
        bestDistance = distance;
      }
    }
    return best;
  }

  /// The position in words, for example "15km SE from Nis". Only the name
  /// within the city.
  String describe(GeoPoint p) {
    final city = nearest(p);
    if (city == null) return '';
    final km = distanceKm(p, city.position).round();
    if (km < 3) return city.name;
    final direction = compassPoint(bearing(city.position, p));
    return '${km}km $direction from ${city.name}';
  }
}

/// The country, state and county of a position. Unknown ones are empty.
class Region {
  const Region(this.country, this.state, this.county);
  final String country, state, county;

  /// Such as "Nisava, Central Serbia, Serbia".
  String get description => [
    for (final part in [county, state, country])
      if (part.isNotEmpty) part,
  ].join(', ');
}

/// Finds the [Region] of the nearest of many small places. Borders are not
/// known, so close to one it can be the wrong side.
class Regions {
  /// Of assets/regions.txt and assets/places.bin; tools/make_regions.py
  /// describes them.
  Regions(String names, this._places) : _names = names.split('\n');

  final List<String> _names;
  final ByteData _places;

  static const _size = 6;

  /// Farther away than this is the sea, or nobody's land.
  static const maxKm = 100.0;

  int get length => _places.lengthInBytes ~/ _size;
  double _latitude(int i) =>
      _places.getInt16(i * _size, Endian.little) * 90 / 32767;
  double _longitude(int i) =>
      _places.getInt16(i * _size + 2, Endian.little) * 180 / 32767;

  Region? at(GeoPoint p) {
    // The first place that is not south of [p].
    var low = 0, high = length;
    while (low < high) {
      final middle = (low + high) ~/ 2;
      _latitude(middle) < p.latitude ? low = middle + 1 : high = middle;
    }
    int? best;
    var bestKm = maxKm;
    // Returns false once the difference in latitude alone is too large.
    bool compare(int i) {
      final latitude = _latitude(i);
      if ((latitude - p.latitude).abs() * _kmPerDegree > bestKm) return false;
      final km = distanceKm(p, GeoPoint(latitude, _longitude(i)));
      if (km < bestKm) {
        best = i;
        bestKm = km;
      }
      return true;
    }

    var south = low - 1, north = low;
    var goSouth = true, goNorth = true;
    while (goSouth || goNorth) {
      goSouth = goSouth && south >= 0 && compare(south--);
      goNorth = goNorth && north < length && compare(north++);
    }
    if (best == null) return null;
    final line = _places.getUint16(best! * _size + 4, Endian.little);
    final fields = _names[line].split('\t');
    return Region(fields[0], fields[1], fields[2]);
  }

  /// A little less than on the smallest usual sphere, to miss nothing.
  static const _kmPerDegree = 110.0;
}
