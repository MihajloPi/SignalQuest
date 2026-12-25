// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

/// The satellites in the sky and their signals.
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'positioning.dart';

const _grey = Color(0xff757575);
const _navy = Color(0xff00003c);
const _accent = Color(0xff80d0ff);
const _faint = Color(0x40ffffff);

/// The lowest signal of each colour, in dB-Hz.
const _levels = [
  (0.0, Color(0xffff0000)),
  (10.0, Color(0xffff8000)),
  (20.0, Color(0xffffff00)),
  (30.0, Color(0xffaaff00)),
  (50.0, Color(0xff00ff00)),
];
const _maxLevel = 99.0;

Color signalColor(double signal) => _levels
    .lastWhere((level) => signal >= level.$1, orElse: () => _levels[0])
    .$2;

String _twoDigits(int n) => n.toString().padLeft(2, '0');

/// Draws the symbol of a satellite system with [radius] around [center].
void drawSystem(
  Canvas canvas,
  SatelliteSystem system,
  Offset center,
  double radius,
  Color color, {
  Color? outline,
}) {
  Path polygon(int corners, {double start = -math.pi / 2, double inner = 1}) =>
      Path()..addPolygon([
        for (var i = 0; i < corners; i++)
          center +
              Offset.fromDirection(
                start + 2 * math.pi * i / corners,
                i.isOdd ? radius * inner : radius,
              ),
      ], true);
  if (system == SatelliteSystem.unknown) {
    _text(canvas, '?', center, radius * 2.2, color: color, bold: true);
    return;
  }
  final path = switch (system) {
    SatelliteSystem.glonass => polygon(3),
    SatelliteSystem.galileo => polygon(5),
    SatelliteSystem.beidou => polygon(8, inner: 0.3),
    SatelliteSystem.qzss => polygon(4, start: math.pi / 4),
    SatelliteSystem.sbas => polygon(4),
    _ => Path()..addOval(Rect.fromCircle(center: center, radius: radius * 0.9)),
  };
  canvas.drawPath(path, Paint()..color = color);
  if (outline != null) {
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = outline,
    );
  }
}

void _text(
  Canvas canvas,
  String text,
  Offset center,
  double size, {
  Color color = Colors.white,
  bool bold = false,
}) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        color: color,
        fontSize: size,
        fontWeight: bold ? FontWeight.bold : FontWeight.w500,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  painter
    ..paint(canvas, center - Offset(painter.width / 2, painter.height / 2))
    ..dispose();
}

/// A satellite number in a frame.
void _number(Canvas canvas, int id, Offset center, {double size = 15}) {
  final frame = RRect.fromRectAndRadius(
    Rect.fromCenter(center: center, width: size * 1.75, height: size * 1.4),
    Radius.circular(size / 3),
  );
  canvas
    ..drawRRect(frame, Paint()..color = _navy)
    ..drawRRect(
      frame,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3
        ..color = Colors.white,
    );
  _text(canvas, _twoDigits(id), center, size);
}

class SystemSymbol extends StatelessWidget {
  const SystemSymbol(this.system, {super.key, this.size = 24});
  final SatelliteSystem system;
  final double size;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _SymbolPainter(system));
}

class _SymbolPainter extends CustomPainter {
  const _SymbolPainter(this.system);
  final SatelliteSystem system;

  @override
  void paint(Canvas canvas, Size size) => drawSystem(
    canvas,
    system,
    size.center(Offset.zero),
    size.shortestSide / 2,
    Colors.white,
  );

  @override
  bool shouldRepaint(_SymbolPainter old) => old.system != system;
}

/// Where a satellite is drawn, relative to the centre of a circle of radius
/// one. Up is negative.
Offset skyPosition(double azimuth, double elevation, double heading) {
  final distance = (90 - elevation.clamp(0.0, 90.0)) / 90;
  final angle = (azimuth - heading) * math.pi / 180;
  return Offset(math.sin(angle), -math.cos(angle)) * distance;
}

/// The satellites as seen lying on the back with the head in the direction
/// that the phone points: the horizon outside, the zenith in the middle.
class SkyPage extends StatelessWidget {
  const SkyPage({
    super.key,
    required this.satellites,
    required this.heading,
    required this.declination,
    required this.firstFix,
  });

  final List<Satellite> satellites;

  /// In degrees from true north; it is drawn at the top.
  final double heading;
  final double? declination;
  final Duration? firstFix;

  @override
  Widget build(BuildContext context) {
    final fix = firstFix, east = declination;
    return ColoredBox(
      color: _grey,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: _Counts(satellites),
            ),
            Expanded(
              child: CustomPaint(
                key: const Key('sky'),
                size: Size.infinite,
                painter: _SkyPainter(satellites, heading),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _Value(
                    'Declination (° E)',
                    east == null ? '0.00' : east.toStringAsFixed(2),
                    known: east != null,
                    below: true,
                  ),
                  _Value(
                    'First Fix Time',
                    fix == null
                        ? '00:00'
                        : '${_twoDigits(fix.inMinutes)}:'
                              '${_twoDigits(fix.inSeconds % 60)}',
                    known: fix != null,
                    below: true,
                    right: true,
                  ),
                ],
              ),
            ),
            AverageSignal(satellites),
          ],
        ),
      ),
    );
  }
}

class _Counts extends StatelessWidget {
  const _Counts(this.satellites);
  final List<Satellite> satellites;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      _Value('In View', '${satellites.length}'),
      _Value(
        'In Use',
        '${satellites.where((s) => s.used).length}',
        right: true,
      ),
    ],
  );
}

/// Only for use in a [Row].
class _Value extends StatelessWidget {
  const _Value(
    this.label,
    this.value, {
    this.known = true,
    this.below = false,
    this.right = false,
  });
  final String label;
  final String value;
  final bool known;

  /// Whether the label is below the value.
  final bool below;
  final bool right;

  @override
  Widget build(BuildContext context) {
    final texts = [
      Text(label, style: const TextStyle(color: Colors.white, fontSize: 16)),
      Text(
        value,
        style: TextStyle(
          color: known ? Colors.white : _faint,
          fontSize: 28,
          height: 1.1,
        ),
      ),
    ];
    return Flexible(
      child: FittedBox(
        child: Column(
          crossAxisAlignment: right
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          children: below ? texts.reversed.toList() : texts,
        ),
      ),
    );
  }
}

void _dashedLine(Canvas canvas, Offset from, Offset to, Paint paint) {
  const dash = 4.0, gap = 4.0;
  final length = (to - from).distance;
  if (length == 0) return;
  final step = (to - from) / length;
  for (var at = 0.0; at < length; at += dash + gap) {
    canvas.drawLine(
      from + step * at,
      from + step * math.min(at + dash, length),
      paint,
    );
  }
}

class _SkyPainter extends CustomPainter {
  const _SkyPainter(this.satellites, this.heading);
  final List<Satellite> satellites;
  final double heading;

  @override
  void paint(Canvas canvas, Size size) {
    const symbol = 12.0;
    final center = size.center(Offset.zero);
    final outside = size.shortestSide / 2 - 4;
    // The bearings are written in a band outside the horizon.
    final horizon = outside * 0.92;
    canvas
      ..drawCircle(center, outside, Paint()..color = _navy)
      ..drawCircle(
        center,
        outside,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = Colors.white,
      );
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..color = const Color(0xa0ffffff);
    for (var ring = 1; ring <= 4; ring++) {
      final radius = horizon * ring / 4;
      final dashes = (radius * 2 * math.pi / 8).round();
      final rect = Rect.fromCircle(center: center, radius: radius);
      for (var i = 0; i < dashes; i++) {
        canvas.drawArc(
          rect,
          2 * math.pi * i / dashes,
          math.pi / dashes,
          false,
          line,
        );
      }
    }
    for (var azimuth = 0; azimuth < 360; azimuth += 15) {
      final edge = skyPosition(azimuth.toDouble(), 0, heading);
      if (azimuth % 30 == 0) {
        _dashedLine(canvas, center, center + edge * horizon, line);
      }
      final at = center + edge * (outside + horizon) / 2;
      canvas
        ..save()
        ..translate(at.dx, at.dy)
        ..rotate((azimuth - heading) * math.pi / 180);
      _text(canvas, '$azimuth', Offset.zero, 11);
      canvas.restore();
    }
    // The strongest are drawn last, on top of the others.
    final sorted = [...satellites]
      ..sort((a, b) => a.signal.compareTo(b.signal));
    for (final s in sorted) {
      final at =
          center + skyPosition(s.azimuth, s.elevation, heading) * horizon;
      final color = signalColor(s.signal);
      drawSystem(
        canvas,
        s.system,
        at,
        s.system == SatelliteSystem.beidou ? symbol * 1.3 : symbol,
        color,
        // Those in use have a bright outline.
        outline: s.used ? Colors.white : Color.lerp(color, Colors.black, 0.4),
      );
      _number(canvas, s.id, at + const Offset(0, symbol + 14));
    }
  }

  @override
  bool shouldRepaint(_SkyPainter old) =>
      old.heading != heading || !identical(old.satellites, satellites);
}

/// The colours of the signals, with a mark at the average of the received
/// ones.
class AverageSignal extends StatelessWidget {
  const AverageSignal(this.satellites, {super.key});
  final List<Satellite> satellites;

  @override
  Widget build(BuildContext context) {
    final received = [
      for (final s in satellites)
        if (s.signal > 0) s.signal,
    ];
    final average = received.isEmpty
        ? null
        : received.reduce((a, b) => a + b) / received.length;
    return Semantics(
      label: average == null
          ? 'No signal'
          : 'Average signal ${average.round()} dB-Hz',
      child: _Panel(
        child: SizedBox(
          height: 62,
          width: double.infinity,
          child: CustomPaint(painter: _AveragePainter(average)),
        ),
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child, this.color = _navy});
  final Widget child;
  final Color color;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: Colors.white, width: 1.5),
    ),
    child: Padding(padding: const EdgeInsets.all(12), child: child),
  );
}

class _AveragePainter extends CustomPainter {
  const _AveragePainter(this.average);
  final double? average;

  @override
  void paint(Canvas canvas, Size size) {
    const left = 34.0, top = 24.0, height = 16.0;
    final width = size.width - left - 8;
    double x(double level) => left + width * level / _maxLevel;
    _text(canvas, 'AVG', const Offset(14, 12), 13);
    _text(canvas, 'SNR', const Offset(14, top + height / 2), 13);
    for (final (i, (level, color)) in _levels.indexed) {
      final end = i + 1 < _levels.length ? _levels[i + 1].$1 : _maxLevel;
      canvas.drawRect(
        Rect.fromLTRB(x(level), top, x(end), top + height),
        Paint()..color = color,
      );
      _text(
        canvas,
        _twoDigits(level.round()),
        Offset(x(level) + 8, top + height + 11),
        13,
      );
    }
    _text(canvas, '99', Offset(x(_maxLevel) - 6, top + height + 11), 13);
    if (average case final average?) {
      final at = x(average);
      canvas.drawPath(
        Path()..addPolygon([
          Offset(at, top),
          Offset(at - 6, top - 8),
          Offset(at + 6, top - 8),
        ], true),
        Paint()..color = Colors.white,
      );
      _text(canvas, '${average.round()}', Offset(at, 8), 14, bold: true);
    }
  }

  @override
  bool shouldRepaint(_AveragePainter old) => old.average != average;
}

/// The signal of every satellite as a bar.
class SignalsPage extends StatefulWidget {
  const SignalsPage({super.key, required this.satellites, required this.fix});
  final List<Satellite> satellites;

  /// The satellite position, if there is one.
  final PositionFix? fix;

  @override
  State<SignalsPage> createState() => _SignalsPageState();
}

class _SignalsPageState extends State<SignalsPage> {
  static const _visible = 12;
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fix = widget.fix;
    // By system, and the strongest of each first.
    final sorted = [...widget.satellites]
      ..sort((a, b) {
        final system = a.system.index.compareTo(b.system.index);
        if (system != 0) return system;
        final signal = b.signal.round().compareTo(a.signal.round());
        return signal != 0 ? signal : a.id.compareTo(b.id);
      });
    return ColoredBox(
      color: _grey,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          children: [
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: _status(fix)),
                  const SizedBox(width: 8),
                  Expanded(child: _accuracy(fix)),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: _Panel(
                child: Column(
                  children: [
                    _Counts(widget.satellites),
                    const SizedBox(height: 8),
                    Expanded(child: _bars(sorted)),
                    const SizedBox(height: 12),
                    _position(sorted.length),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            AverageSignal(widget.satellites),
          ],
        ),
      ),
    );
  }

  Widget _status(PositionFix? fix) => _Panel(
    color: Colors.black,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'GNSS Status',
          style: TextStyle(color: Colors.white, fontSize: 16),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: fix == null
                    ? const Color(0xffff8000)
                    : const Color(0xff00c853),
                border: Border.all(color: Colors.white),
              ),
            ),
            const SizedBox(width: 12),
            Flexible(
              child: FittedBox(
                child: Text(
                  fix == null
                      ? 'No Fix'
                      : fix.altitude == null
                      ? '2D Fix'
                      : '3D Fix',
                  style: const TextStyle(color: Colors.white, fontSize: 30),
                ),
              ),
            ),
          ],
        ),
      ],
    ),
  );

  Widget _accuracy(PositionFix? fix) => _Panel(
    color: Colors.black,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Accuracy (± m)',
          style: TextStyle(color: Colors.white, fontSize: 16),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: FittedBox(
            child: Text(
              fix == null ? '0' : '${fix.accuracy.round()}',
              style: TextStyle(
                color: fix == null ? _grey : Colors.white,
                fontSize: 60,
                height: 1.1,
              ),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _bars(List<Satellite> sorted) => LayoutBuilder(
    builder: (_, box) => CustomPaint(
      painter: const _GridPainter(),
      child: ListView.builder(
        key: const Key('signals'),
        controller: _scroll,
        scrollDirection: Axis.horizontal,
        itemExtent: box.maxWidth / _visible,
        itemCount: sorted.length,
        itemBuilder: (_, i) => CustomPaint(painter: _BarPainter(sorted[i])),
      ),
    ),
  );

  /// Shows which part of the bars is visible.
  Widget _position(int count) => ListenableBuilder(
    listenable: _scroll,
    builder: (context, _) {
      final part = count <= _visible ? 1.0 : _visible / count;
      final end = _scroll.hasClients && _scroll.position.hasContentDimensions
          ? _scroll.position.maxScrollExtent
          : 0.0;
      final at = end > 0 ? (_scroll.offset / end).clamp(0.0, 1.0) : 0.0;
      return Container(
        height: 9,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: Colors.white, width: 1.3),
        ),
        child: FractionallySizedBox(
          widthFactor: part,
          alignment: Alignment(at * 2 - 1, 0),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(5),
            ),
          ),
        ),
      );
    },
  );
}

/// The room below the bars for the symbols and numbers.
const _barFooter = 48.0;
const _barTop = 60.0; // dB-Hz

class _GridPainter extends CustomPainter {
  const _GridPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final bottom = size.height - _barFooter;
    final paint = Paint()..color = const Color(0xa0ffffff);
    for (final level in const [20, 40, 60]) {
      final y = bottom - (bottom - 18) * level / _barTop;
      _dashedLine(canvas, Offset(0, y), Offset(size.width, y), paint);
    }
    canvas.drawLine(
      Offset(0, bottom),
      Offset(size.width, bottom),
      Paint()
        ..strokeWidth = 1.5
        ..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(_GridPainter old) => false;
}

class _BarPainter extends CustomPainter {
  const _BarPainter(this.satellite);
  final Satellite satellite;

  @override
  void paint(Canvas canvas, Size size) {
    final s = satellite;
    final bottom = size.height - _barFooter;
    final height = math.max(
      3.0,
      (bottom - 18) * math.min(s.signal, _barTop) / _barTop,
    );
    final middle = size.width / 2;
    canvas.drawRRect(
      RRect.fromRectAndCorners(
        Rect.fromLTRB(1.5, bottom - height, size.width - 1.5, bottom),
        topLeft: const Radius.circular(4),
        topRight: const Radius.circular(4),
      ),
      Paint()..color = signalColor(s.signal),
    );
    if (s.signal > 0) {
      _text(
        canvas,
        '${s.signal.round()}',
        Offset(middle, bottom - height - 9),
        16,
      );
    }
    drawSystem(
      canvas,
      s.system,
      Offset(middle, bottom + 12),
      6,
      // Those in use are marked green.
      s.used ? const Color(0xff00ff00) : Colors.white,
    );
    _number(canvas, s.id, Offset(middle, bottom + 34));
  }

  @override
  bool shouldRepaint(_BarPainter old) => !identical(old.satellite, satellite);
}

/// Returns the systems to hide, or null if cancelled.
Future<Set<SatelliteSystem>?> showSatelliteFilter(
  BuildContext context,
  Set<SatelliteSystem> hidden,
) => showDialog<Set<SatelliteSystem>>(
  context: context,
  builder: (_) => _FilterDialog(hidden),
);

class _FilterDialog extends StatefulWidget {
  const _FilterDialog(this.hidden);
  final Set<SatelliteSystem> hidden;

  @override
  State<_FilterDialog> createState() => _FilterDialogState();
}

class _FilterDialogState extends State<_FilterDialog> {
  late final _hidden = {...widget.hidden};

  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: Colors.black,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(28),
      side: const BorderSide(color: Colors.white, width: 1.5),
    ),
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(8, 20, 8, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Satellite Filter',
            style: TextStyle(
              color: Colors.white,
              fontSize: 20,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 12),
          for (final system in SatelliteSystem.values)
            SwitchListTile(
              secondary: SystemSymbol(system),
              title: Text(
                system.label,
                style: const TextStyle(color: Colors.white, fontSize: 18),
              ),
              activeThumbColor: _accent,
              activeTrackColor: _accent.withValues(alpha: 0.5),
              value: !_hidden.contains(system),
              onChanged: (on) => setState(
                () => on ? _hidden.remove(system) : _hidden.add(system),
              ),
            ),
          const SizedBox(height: 16),
          Row(
            children: [
              for (final (label, save) in const [
                ('Cancel', false),
                ('Save', true),
              ])
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: _accent,
                        foregroundColor: const Color(0xff00305a),
                        minimumSize: const Size.fromHeight(52),
                        textStyle: const TextStyle(fontSize: 18),
                      ),
                      onPressed: () =>
                          Navigator.pop(context, save ? _hidden : null),
                      child: Text(label),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    ),
  );
}
