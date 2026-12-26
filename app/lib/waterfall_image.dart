// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

/// The picture of the waterfall, which only loads the rows that are new.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

import 'engine.dart';

/// Rows that are one image. They are numbered from the first one ever received.
class _Strip {
  _Strip(this.start, this.end, this.range, this.image);
  final int start, end;
  final WaterfallRange range;
  final ui.Image image;
}

/// Keeps the waterfall as a few strips. A new row replaces only the newest
/// strip; the others just move down.
class WaterfallImage extends ChangeNotifier {
  WaterfallImage(this._read);
  final ({int total, Uint8List rgba}) Function(int rows, WaterfallRange) _read;

  WaterfallRange _range = WaterfallRange.standard;
  WaterfallRange get range => _range;

  /// Until the rows are loaded again, the old ones are stretched to fit.
  set range(WaterfallRange value) {
    if (value == _range) return;
    _range = value;
    notifyListeners();
    unawaited(update(_expected, all: true));
  }

  /// Moves the shown part if [hz] is not in it.
  void show(double hz) {
    if (!_range.contains(hz)) range = WaterfallRange.around(hz, _range.span);
  }

  static const _stripRows = 16;

  final _strips = <_Strip>[];
  int _total = 0, _expected = 0;
  bool _busy = false, _again = false, _all = false, _disposed = false;

  /// Loads the rows up to number [total]; with [all], also those shown already,
  /// because the colors have changed.
  Future<void> update(int total, {bool all = false}) async {
    _all |= all;
    _expected = total;
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    do {
      _again = false;
      await _load();
    } while (_again && !_disposed);
    _busy = false;
  }

  Future<void> _load() async {
    var start = 0;
    if (!_all && _strips.isNotEmpty) {
      final last = _strips.last;
      start = last.end - last.start < _stripRows ? last.start : last.end;
    }
    _all = false;
    final range = _range;
    // A few rows more, in case some arrive at this moment.
    var wanted = math.max(4, math.min(waterfallHeight, _expected - start + 4));
    var (:total, :rgba) = _read(wanted, range);
    if (total - wanted > start && wanted < waterfallHeight) {
      wanted = waterfallHeight;
      (:total, :rgba) = _read(wanted, range);
    }
    start = math.max(start, total - wanted);
    final rows = total - start;
    if (rows <= 0) return;
    final image = await _decode(
      Uint8List.sublistView(rgba, 0, rows * waterfallWidth * 4),
      rows,
    );
    if (_disposed) {
      image.dispose();
      return;
    }
    _strips.removeWhere((strip) {
      final old = strip.start >= start || strip.end <= total - waterfallHeight;
      if (old) strip.image.dispose();
      return old;
    });
    _strips.add(_Strip(start, total, range, image));
    _total = total;
    notifyListeners();
  }

  static Future<ui.Image> _decode(Uint8List rgba, int rows) {
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      rgba,
      waterfallWidth,
      rows,
      ui.PixelFormat.rgba8888,
      done.complete,
    );
    return done.future;
  }

  /// Fills [size], with the newest row at the top.
  void paint(ui.Canvas canvas, ui.Size size) {
    final height = size.height / waterfallHeight;
    final perHz = size.width / _range.span;
    // Without smooth edges there are no lines between the strips.
    final paint = ui.Paint()
      ..isAntiAlias = false
      ..filterQuality = ui.FilterQuality.low;
    canvas
      ..save()
      ..clipRect(ui.Offset.zero & size);
    for (final strip in _strips) {
      canvas.drawImageRect(
        strip.image,
        ui.Rect.fromLTWH(
          0,
          0,
          strip.image.width.toDouble(),
          strip.image.height.toDouble(),
        ),
        ui.Rect.fromLTRB(
          (strip.range.first - _range.first) * perHz,
          (_total - strip.end) * height,
          (strip.range.last - _range.first) * perHz,
          (_total - strip.start) * height,
        ),
        paint,
      );
    }
    canvas.restore();
  }

  @override
  void dispose() {
    _disposed = true;
    for (final strip in _strips) {
      strip.image.dispose();
    }
    _strips.clear();
    super.dispose();
  }
}

/// The signal strength over the frequencies at this moment. It is only read
/// while something shows it.
class SpectrumLine extends ChangeNotifier {
  SpectrumLine(this._read);
  final Uint8List Function(WaterfallRange) _read;

  /// What the lowest and the highest level mean, in dB above the noise.
  static const bottomDb = -3.0, topDb = 42.0;

  /// From 0 to 1, over [range].
  final levels = Float32List(waterfallWidth);
  WaterfallRange range = WaterfallRange.standard;

  void update(WaterfallRange range) {
    if (!hasListeners) return;
    final now = _read(range);
    final moved = range != this.range;
    this.range = range;
    for (var i = 0; i < levels.length; i++) {
      final change = now[i] / 255 - levels[i];
      // Rises fast and falls slowly, so that short signals can be seen.
      levels[i] += moved ? change : change * (change > 0 ? 0.6 : 0.25);
    }
    notifyListeners();
  }
}
