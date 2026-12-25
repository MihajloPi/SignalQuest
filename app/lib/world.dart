// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

/// Draws the Earth, as a globe or as a flat map, with the two signal paths.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/rendering.dart';

import 'locator.dart';

/// Coastlines and borders from Natural Earth, as longitudes and latitudes.
class WorldOutline {
  const WorldOutline(this.land, this.borders);

  /// One line per outline: L or B, and points as "longitude,latitude".
  factory WorldOutline.parse(String text) {
    final land = <Float64List>[], borders = <Float64List>[];
    for (final line in text.split('\n')) {
      if (line.length < 2) continue;
      final values = [
        for (final point in line.substring(2).split(' '))
          for (final v in point.split(',')) double.parse(v),
      ];
      (line.startsWith('L') ? land : borders).add(Float64List.fromList(values));
    }
    return WorldOutline(land, borders);
  }

  /// Closed rings; seas inside the land are rings of their own.
  final List<Float64List> land;
  final List<Float64List> borders;
}

class MapStation {
  const MapStation(this.name, this.position);
  final String name;
  final GeoPoint position;
}

const _sea = Color(0xff0d2a45);
const _landColor = Color(0xff3f6b4b);
const _coast = Color(0xff8fbf9b);
const _border = Color(0x808fbf9b);
const _gridColor = Color(0x30ffffff);
const shortPathColor = Color(0xffffd54f);
const longPathColor = Color(0xff4dd0e1);

void _drawLine(Canvas canvas, Path path, {required bool long}) {
  final paint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = long ? 2 : 3
    ..strokeCap = StrokeCap.round
    ..color = long ? longPathColor : shortPathColor;
  if (!long) {
    canvas.drawPath(path, paint);
    return;
  }
  const dash = 7.0, gap = 5.0;
  for (final metric in path.computeMetrics()) {
    for (var at = 0.0; at < metric.length; at += dash + gap) {
      canvas.drawPath(metric.extractPath(at, at + dash), paint);
    }
  }
}

void _drawStation(Canvas canvas, Size size, Offset at, String name) {
  canvas
    ..drawCircle(at, 6, Paint()..color = const Color(0xffffffff))
    ..drawCircle(at, 4, Paint()..color = const Color(0xffd50000));
  final text = TextPainter(
    text: TextSpan(
      text: name,
      style: const TextStyle(
        color: Color(0xffffffff),
        fontSize: 13,
        fontWeight: FontWeight.bold,
        shadows: [Shadow(blurRadius: 3), Shadow(blurRadius: 3)],
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  // Keeps the name inside the map.
  final room = math.max<double>(0, size.width - text.width);
  final x = (at.dx - text.width / 2).clamp(0, room).toDouble();
  final y = at.dy < 28 ? at.dy + 8 : at.dy - 10 - text.height;
  text
    ..paint(canvas, Offset(x, y))
    ..dispose();
}

/// The Earth seen from far away, with [centre] in the middle.
class GlobePainter extends CustomPainter {
  GlobePainter({
    required this.world,
    required this.centre,
    required this.zoom,
    required this.stations,
    this.short,
    this.long,
  });

  final WorldOutline world;
  final GeoPoint centre;
  final double zoom;
  final List<MapStation> stations;
  final SignalPath? short, long;

  static double radius(Size size, double zoom) =>
      size.shortestSide / 2 * 0.94 * zoom;

  late final double _sinLat = math.sin(centre.latitude * math.pi / 180);
  late final double _cosLat = math.cos(centre.latitude * math.pi / 180);

  /// To the right, up, and towards the viewer, in units of the radius.
  (double, double, double) _project(double longitude, double latitude) {
    final lon = (longitude - centre.longitude) * math.pi / 180;
    final lat = latitude * math.pi / 180;
    final cos = math.cos(lat), sin = math.sin(lat);
    return (
      cos * math.sin(lon),
      _cosLat * sin - _sinLat * cos * math.cos(lon),
      _sinLat * sin + _cosLat * cos * math.cos(lon),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final r = radius(size, zoom);
    final middle = size.center(Offset.zero);
    final disc = Rect.fromCircle(center: middle, radius: r);
    Offset at(double x, double y) => middle + Offset(x * r, -y * r);

    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..drawOval(disc, Paint()..color = _sea);

    final land = Path()..fillType = PathFillType.evenOdd;
    for (final ring in world.land) {
      _addRing(land, ring, at, disc);
    }
    canvas
      ..save()
      ..clipPath(Path()..addOval(disc))
      ..drawPath(land, Paint()..color = _landColor)
      ..restore()
      ..drawPath(_graticule(at), _stroke(_gridColor, 0.7))
      ..drawPath(_lines(world.borders, at), _stroke(_border, 0.7))
      ..drawPath(_lines(world.land, at), _stroke(_coast, 0.9));

    for (final (path, isLong) in [(long, true), (short, false)]) {
      if (path == null) continue;
      final line = Path();
      _addLine(line, at, [
        for (final p in path.points) ...[p.longitude, p.latitude],
      ]);
      _drawLine(canvas, line, long: isLong);
    }
    for (final s in stations) {
      final (x, y, z) = _project(s.position.longitude, s.position.latitude);
      if (z > 0) _drawStation(canvas, size, at(x, y), s.name);
    }
    canvas.restore();
  }

  Paint _stroke(Color color, double width) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..color = color;

  /// Points behind the horizon are moved to it. Going around the point
  /// opposite to the viewer then encloses the whole disc, which is undone by
  /// adding the disc: the path is filled by the even-odd rule.
  void _addRing(
    Path path,
    Float64List ring,
    Offset Function(double, double) at,
    Rect disc,
  ) {
    final points = <Offset>[];
    var visible = false;
    void add(double lon, double lat) {
      var (x, y, z) = _project(lon, lat);
      if (z < 0) {
        final length = math.sqrt(x * x + y * y);
        if (length > 0) {
          x /= length;
          y /= length;
        }
      } else {
        visible = true;
      }
      points.add(at(x, y));
    }

    for (var i = 0; i + 3 < ring.length; i += 2) {
      final lon = ring[i], lat = ring[i + 1];
      final dLon = ring[i + 2] - lon, dLat = ring[i + 3] - lat;
      // Long edges would cut the corner along the horizon.
      final steps = math.max(1, (math.max(dLon.abs(), dLat.abs()) / 3).ceil());
      for (var s = 0; s < steps; s++) {
        add(lon + dLon * s / steps, lat + dLat * s / steps);
      }
    }
    if (!visible || points.isEmpty) return;
    path.addPolygon(points, true);
    if (_contains(ring, _opposite)) path.addOval(disc);
  }

  late final GeoPoint _opposite = GeoPoint(
    -centre.latitude,
    centre.longitude > 0 ? centre.longitude - 180 : centre.longitude + 180,
  );

  static bool _contains(Float64List ring, GeoPoint p) {
    var inside = false;
    for (var i = 0; i + 3 < ring.length; i += 2) {
      final x1 = ring[i], y1 = ring[i + 1], x2 = ring[i + 2], y2 = ring[i + 3];
      if ((y1 > p.latitude) != (y2 > p.latitude) &&
          p.longitude < (x2 - x1) * (p.latitude - y1) / (y2 - y1) + x1) {
        inside = !inside;
      }
    }
    return inside;
  }

  Path _lines(List<Float64List> lines, Offset Function(double, double) at) {
    final path = Path();
    for (final line in lines) {
      _addLine(path, at, line);
    }
    return path;
  }

  /// Leaves out what is behind the horizon.
  void _addLine(
    Path path,
    Offset Function(double, double) at,
    List<double> points,
  ) {
    var drawing = false;
    for (var i = 0; i + 1 < points.length; i += 2) {
      final (x, y, z) = _project(points[i], points[i + 1]);
      if (z < 0) {
        drawing = false;
        continue;
      }
      final p = at(x, y);
      drawing ? path.lineTo(p.dx, p.dy) : path.moveTo(p.dx, p.dy);
      drawing = true;
    }
  }

  Path _graticule(Offset Function(double, double) at) => _lines([
    for (var lon = -180.0; lon < 180; lon += 30)
      Float64List.fromList([
        for (var lat = -90.0; lat <= 90; lat += 5) ...[lon, lat],
      ]),
    for (var lat = -60.0; lat <= 60; lat += 30)
      Float64List.fromList([
        for (var lon = -180.0; lon <= 180; lon += 5) ...[lon, lat],
      ]),
  ], at);

  @override
  bool shouldRepaint(GlobePainter old) =>
      old.centre != centre ||
      old.zoom != zoom ||
      old.stations != stations ||
      old.short != short ||
      old.world != world;
}

/// The whole Earth, with straight meridians and parallels.
class FlatMapPainter extends CustomPainter {
  FlatMapPainter({
    required this.world,
    required this.stations,
    this.short,
    this.long,
  });

  final WorldOutline world;
  final List<MapStation> stations;
  final SignalPath? short, long;

  @override
  void paint(Canvas canvas, Size size) {
    Offset at(double lon, double lat) =>
        Offset((lon + 180) / 360 * size.width, (90 - lat) / 180 * size.height);
    Path lines(List<Float64List> all, {required bool close}) {
      final path = Path()..fillType = PathFillType.evenOdd;
      for (final line in all) {
        path.addPolygon([
          for (var i = 0; i + 1 < line.length; i += 2) at(line[i], line[i + 1]),
        ], close);
      }
      return path;
    }

    Paint stroke(Color color) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.6
      ..color = color;

    final land = lines(world.land, close: true);
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..drawRect(Offset.zero & size, Paint()..color = _sea)
      ..drawPath(land, Paint()..color = _landColor);
    for (var lon = -150.0; lon < 180; lon += 30) {
      canvas.drawLine(at(lon, 90), at(lon, -90), stroke(_gridColor));
    }
    for (var lat = -60.0; lat <= 60; lat += 30) {
      canvas.drawLine(at(-180, lat), at(180, lat), stroke(_gridColor));
    }
    canvas
      ..drawPath(land, stroke(_coast))
      ..drawPath(lines(world.borders, close: false), stroke(_border));
    for (final (path, isLong) in [(long, true), (short, false)]) {
      if (path == null) continue;
      _drawLine(canvas, _split(path.points, at), long: isLong);
    }
    for (final s in stations) {
      _drawStation(
        canvas,
        size,
        at(s.position.longitude, s.position.latitude),
        s.name,
      );
    }
    canvas.restore();
  }

  /// Continues at the other side of the map after the date line.
  static Path _split(
    List<GeoPoint> points,
    Offset Function(double, double) at,
  ) {
    final path = Path();
    GeoPoint? last;
    for (final p in points) {
      final from = last;
      last = p;
      final to = at(p.longitude, p.latitude);
      if (from == null) {
        path.moveTo(to.dx, to.dy);
        continue;
      }
      final jump = p.longitude - from.longitude;
      if (jump.abs() > 180) {
        // Reaches beyond both edges; the rest is clipped.
        final turn = jump > 0 ? 360 : -360;
        final beyond = at(p.longitude - turn, p.latitude);
        final before = at(from.longitude + turn, from.latitude);
        path
          ..lineTo(beyond.dx, beyond.dy)
          ..moveTo(before.dx, before.dy);
      }
      path.lineTo(to.dx, to.dy);
    }
    return path;
  }

  @override
  bool shouldRepaint(FlatMapPainter old) =>
      old.stations != stations || old.short != short || old.world != world;
}
