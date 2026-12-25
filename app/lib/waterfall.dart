// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'controller.dart';
import 'engine.dart';
import 'waterfall_image.dart';

/// Shows raw RGBA pixels, scaled to the available space.
class PixelView extends StatefulWidget {
  const PixelView({
    super.key,
    required this.rgba,
    required this.width,
    required this.height,
    this.fit = BoxFit.fill,
  });
  final Uint8List rgba;
  final int width, height;
  final BoxFit fit;

  @override
  State<PixelView> createState() => _PixelViewState();
}

class _PixelViewState extends State<PixelView> {
  ui.Image? _image;
  bool _busy = false, _dirty = false;

  @override
  void initState() {
    super.initState();
    _decode();
  }

  @override
  void didUpdateWidget(PixelView old) {
    super.didUpdateWidget(old);
    if (!identical(old.rgba, widget.rgba)) _decode();
  }

  void _decode() {
    if (_busy) {
      _dirty = true;
      return;
    }
    _busy = true;
    ui.decodeImageFromPixels(
      widget.rgba,
      widget.width,
      widget.height,
      ui.PixelFormat.rgba8888,
      (image) {
        _busy = false;
        if (!mounted) {
          image.dispose();
          return;
        }
        setState(() {
          _image?.dispose();
          _image = image;
        });
        if (_dirty) {
          _dirty = false;
          _decode();
        }
      },
    );
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RawImage(
    image: _image,
    fit: widget.fit,
    filterQuality: FilterQuality.low,
  );
}

/// Waterfall with a frequency scale. Tap or drag to tune; two fingers or the
/// button zoom.
class WaterfallView extends StatefulWidget {
  const WaterfallView({super.key, required this.controller});
  final Controller controller;

  @override
  State<WaterfallView> createState() => _WaterfallViewState();
}

class _WaterfallViewState extends State<WaterfallView> {
  Controller get _c => widget.controller;
  WaterfallImage get _image => _c.waterfall;

  int _fingers = 0;

  /// Two fingers were down. The last one to leave does not tune.
  bool _pinched = false;
  WaterfallRange _start = WaterfallRange.all;
  double _startHz = 0;

  double _hz(Offset p, WaterfallRange range) {
    final width = context.size!.width;
    return range.first + (p.dx / width).clamp(0, 1) * range.span;
  }

  void _tune(Offset p) {
    if (!_pinched) _c.tune(_hz(p, _image.range));
  }

  void _scaleStart(ScaleStartDetails d) {
    _start = _image.range;
    _startHz = _hz(d.localFocalPoint, _start);
  }

  void _scaleUpdate(ScaleUpdateDetails d) {
    if (d.pointerCount < 2) return _tune(d.localFocalPoint);
    // The frequency between the fingers stays there.
    final span = (_start.span / d.scale).clamp(
      waterfallHz / WaterfallRange.maxZoom,
      waterfallHz,
    );
    final part = d.localFocalPoint.dx / context.size!.width;
    _image.range = WaterfallRange.around(_startHz + (0.5 - part) * span, span);
  }

  /// To the next of 1, 2, 4 and 8 times, then back to all.
  void _zoom() {
    var zoom = 1.0;
    while (zoom <= _image.range.zoom + 0.01) {
      zoom *= 2;
    }
    if (zoom > WaterfallRange.maxZoom) zoom = 1;
    _image.range = WaterfallRange.around(
      _c.status.frequency,
      waterfallHz / zoom,
    );
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      Semantics(
        label: 'Waterfall, tap to tune',
        child: Listener(
          onPointerDown: (_) {
            if (++_fingers > 1) _pinched = true;
          },
          onPointerUp: (_) => _lift(),
          onPointerCancel: (_) => _lift(),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) => _tune(d.localPosition),
            onScaleStart: _scaleStart,
            onScaleUpdate: _scaleUpdate,
            child: Stack(
              fit: StackFit.expand,
              children: [
                const ColoredBox(color: Color(0xFF000018)),
                RepaintBoundary(
                  child: CustomPaint(painter: _RowsPainter(_image)),
                ),
                RepaintBoundary(
                  child: ListenableBuilder(
                    listenable: _image,
                    builder: (context, _) =>
                        CustomPaint(painter: _ScalePainter(_image.range)),
                  ),
                ),
                ListenableBuilder(
                  listenable: Listenable.merge([_c, _c.live, _image]),
                  builder: (context, _) => CustomPaint(
                    painter: _MarkerPainter(
                      _image.range,
                      _c.status.frequency,
                      _c.status.bandwidth.toDouble(),
                      _c.transmitting,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      Align(
        alignment: Alignment.bottomRight,
        child: ListenableBuilder(
          listenable: _image,
          builder: (context, _) {
            final zoom = _image.range.zoom;
            final text = zoom.toStringAsFixed(
              (zoom - zoom.round()).abs() < 0.05 ? 0 : 1,
            );
            return TextButton.icon(
              key: const Key('zoom'),
              style: TextButton.styleFrom(
                foregroundColor: Colors.white,
                backgroundColor: Colors.black54,
                visualDensity: VisualDensity.compact,
              ),
              onPressed: _zoom,
              icon: const Icon(Icons.zoom_in, size: 18),
              label: Text('$text×', semanticsLabel: 'Zoom $text times'),
            );
          },
        ),
      ),
    ],
  );

  void _lift() {
    if (--_fingers > 0) return;
    _fingers = 0;
    // After the gestures of this touch
    scheduleMicrotask(() => _pinched = false);
  }
}

class _RowsPainter extends CustomPainter {
  _RowsPainter(this.image) : super(repaint: image);
  final WaterfallImage image;

  @override
  void paint(Canvas canvas, Size size) => image.paint(canvas, size);

  @override
  bool shouldRepaint(_RowsPainter old) => old.image != image;
}

class _MarkerPainter extends CustomPainter {
  _MarkerPainter(this.range, this.frequency, this.bandwidth, this.transmitting);
  final WaterfallRange range;
  final double frequency, bandwidth;
  final bool transmitting;

  @override
  void paint(Canvas canvas, Size size) {
    final perHz = size.width / range.span;
    canvas.clipRect(Offset.zero & size);
    final colour = transmitting ? Colors.redAccent : Colors.lightGreenAccent;
    final x = (frequency - range.first) * perHz, half = bandwidth / 2 * perHz;

    canvas.drawRect(
      Rect.fromLTRB(x - half, 0, x + half, size.height),
      Paint()..color = colour.withValues(alpha: 0.18),
    );
    final line = Paint()
      ..color = colour
      ..strokeWidth = 1;
    for (final dx in [x - half, x + half]) {
      canvas.drawLine(Offset(dx, 0), Offset(dx, size.height), line);
    }
  }

  @override
  bool shouldRepaint(_MarkerPainter old) =>
      old.range != range ||
      old.frequency != frequency ||
      old.bandwidth != bandwidth ||
      old.transmitting != transmitting;
}

/// The frequencies along the top.
class _ScalePainter extends CustomPainter {
  const _ScalePainter(this.range);
  final WaterfallRange range;

  @override
  void paint(Canvas canvas, Size size) {
    final perHz = size.width / range.span;
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, 16),
      Paint()..color = Colors.black54,
    );
    final tick = Paint()..color = Colors.white70;
    // About six labels
    final step = const [
      50,
      100,
      200,
      500,
    ].firstWhere((step) => range.span / step <= 7.5);
    for (
      var hz = (range.first ~/ step + 1) * step;
      hz < range.last;
      hz += step
    ) {
      final tx = (hz - range.first) * perHz;
      canvas.drawLine(Offset(tx, 12), Offset(tx, 16), tick);
      final label = TextPainter(
        text: TextSpan(
          text: '$hz',
          style: const TextStyle(color: Colors.white, fontSize: 10),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      label.paint(canvas, Offset(tx - label.width / 2, 0));
    }
  }

  @override
  bool shouldRepaint(_ScalePainter old) => old.range != range;
}

/// Feld Hell "text": every column is drawn as received, newest on the right.
class RasterView extends StatelessWidget {
  const RasterView({super.key, required this.columns, this.rowHeight = 56});
  final List<Uint8List> columns;
  final double rowHeight;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _RasterPainter(columns, rowHeight),
    size: Size.infinite,
  );
}

class _RasterPainter extends CustomPainter {
  _RasterPainter(this.columns, this.rowHeight);
  final List<Uint8List> columns;
  final double rowHeight;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    if (columns.isEmpty) return;
    const dx = 2.0;
    final perRow = (size.width / dx).floor();
    final rows = (size.height / rowHeight).floor().clamp(1, 20);
    if (perRow == 0) return;
    final skip = columns.length > perRow * rows
        ? columns.length - perRow * rows
        : 0;
    final paint = Paint()..isAntiAlias = false;
    for (var i = skip; i < columns.length; i++) {
      final c = columns[i], n = i - skip;
      final x = (n % perRow) * dx, top = (n ~/ perRow) * rowHeight;
      final dy = rowHeight / c.length;
      for (var y = 0; y < c.length; y++) {
        if (c[y] > 240) continue;
        paint.color = Color.fromARGB(255, c[y], c[y], c[y]);
        // The first sample of a column is the bottom of the letter
        canvas.drawRect(
          Rect.fromLTWH(x, top + rowHeight - (y + 1) * dy, dx, dy + 0.5),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_RasterPainter old) => old.columns != columns;
}
