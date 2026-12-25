// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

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

/// Waterfall with a frequency scale. Tap or drag to tune.
class WaterfallView extends StatelessWidget {
  const WaterfallView({super.key, required this.controller});
  final Controller controller;

  static const _span = waterfallWidth * hzPerPixel;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      void tune(Offset p) => controller.engine.setFrequency(
        (p.dx / box.maxWidth * _span).clamp(0, _span),
      );
      return Semantics(
        label: 'Waterfall, tap to tune',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) => tune(d.localPosition),
          onHorizontalDragUpdate: (d) => tune(d.localPosition),
          child: Stack(
            fit: StackFit.expand,
            children: [
              const ColoredBox(color: Color(0xFF000018)),
              RepaintBoundary(
                child: CustomPaint(painter: _RowsPainter(controller.waterfall)),
              ),
              const RepaintBoundary(
                child: CustomPaint(painter: _ScalePainter()),
              ),
              ListenableBuilder(
                listenable: Listenable.merge([controller, controller.live]),
                builder: (context, _) => CustomPaint(
                  painter: _MarkerPainter(
                    controller.status.frequency,
                    controller.status.bandwidth.toDouble(),
                    controller.transmitting,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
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
  _MarkerPainter(this.frequency, this.bandwidth, this.transmitting);
  final double frequency, bandwidth;
  final bool transmitting;

  @override
  void paint(Canvas canvas, Size size) {
    final perHz = size.width / WaterfallView._span;
    final colour = transmitting ? Colors.redAccent : Colors.lightGreenAccent;
    final x = frequency * perHz, half = bandwidth / 2 * perHz;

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
      old.frequency != frequency ||
      old.bandwidth != bandwidth ||
      old.transmitting != transmitting;
}

/// The frequencies along the top.
class _ScalePainter extends CustomPainter {
  const _ScalePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final perHz = size.width / WaterfallView._span;
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, 16),
      Paint()..color = Colors.black54,
    );
    final tick = Paint()..color = Colors.white70;
    for (var hz = 500; hz < WaterfallView._span; hz += 500) {
      final tx = hz * perHz;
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
  bool shouldRepaint(_ScalePainter old) => false;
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
