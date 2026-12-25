// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

/// The looks of the app: its colors, and the panels and meters of the main
/// screen.
library;

import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

enum AppLook {
  standard('Standard'),
  field('Field radio'),
  terminal('Terminal'),
  glass('Glass');

  const AppLook(this.label);
  final String label;

  ThemeData theme(Brightness brightness) => switch (this) {
    standard => ThemeData(
      colorSchemeSeed: Colors.teal,
      brightness: brightness,
      extensions: const [LookStyle(standard)],
    ),
    field => _theme(
      this,
      accent: const Color(0xffffb054),
      onAccent: const Color(0xff2a1500),
      send: const Color(0xff8e2a16),
      onSend: const Color(0xffffe0b0),
      stop: const Color(0xffff5a36),
      background: const Color(0xff202425),
      surface: const Color(0xff2c3132),
      line: const Color(0xff687072),
      text: const Color(0xffe2e0d8),
      radius: 5,
    ),
    terminal => _theme(
      this,
      accent: const Color(0xff5fe3c0),
      onAccent: const Color(0xff00201a),
      send: const Color(0xff0b4a60),
      onSend: const Color(0xff8fe6ff),
      stop: const Color(0xffff5963),
      background: const Color(0xff020b12),
      surface: const Color(0xff08202a),
      line: const Color(0xff3b7480),
      text: const Color(0xffcfeaec),
      radius: 5,
      fontFamily: 'monospace',
    ),
    glass => _theme(
      this,
      accent: const Color(0xff4fe0cf),
      onAccent: const Color(0xff00201c),
      send: const Color(0xff0d8f88),
      onSend: Colors.white,
      stop: const Color(0xffff6b70),
      background: const Color(0xff07182a),
      surface: const Color(0xff1b3042),
      line: const Color(0xff587083),
      text: const Color(0xffecf4f6),
      radius: 12,
    ),
  };
}

ThemeData _theme(
  AppLook look, {
  required Color accent,
  required Color onAccent,
  required Color send,
  required Color onSend,
  required Color stop,
  required Color background,
  required Color surface,
  required Color line,
  required Color text,
  required double radius,
  String? fontFamily,
}) {
  final raised = Color.lerp(surface, Colors.white, 0.06)!;
  final scheme =
      ColorScheme.fromSeed(
        seedColor: accent,
        brightness: Brightness.dark,
      ).copyWith(
        primary: accent,
        onPrimary: onAccent,
        secondaryContainer: Color.lerp(surface, accent, 0.3),
        onSecondaryContainer: text,
        error: stop,
        onError: Colors.black,
        surface: background,
        onSurface: text,
        onSurfaceVariant: Color.lerp(text, surface, 0.25),
        surfaceContainerLowest: background,
        surfaceContainerLow: surface,
        surfaceContainer: surface,
        surfaceContainerHigh: raised,
        surfaceContainerHighest: raised,
        outline: line,
        outlineVariant: Color.lerp(line, surface, 0.4),
      );
  final shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(radius),
  );
  final border = BorderSide(color: line);
  return ThemeData(
    colorScheme: scheme,
    fontFamily: fontFamily,
    scaffoldBackgroundColor: background,
    appBarTheme: AppBarTheme(
      backgroundColor: background,
      scrolledUnderElevation: 0,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(
        shape: WidgetStatePropertyAll(shape),
        backgroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.disabled) ? raised : send,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.disabled)
              ? text.withValues(alpha: 0.4)
              : onSend,
        ),
        side: WidgetStateProperty.resolveWith(
          (s) => BorderSide(
            color: s.contains(WidgetState.disabled)
                ? line
                : Color.lerp(send, onSend, 0.5)!,
          ),
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(shape: shape, side: border),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        shape: WidgetStatePropertyAll(shape),
        side: WidgetStatePropertyAll(border),
      ),
    ),
    chipTheme: ChipThemeData(
      shape: shape,
      side: border,
      backgroundColor: raised,
      selectedColor: Color.lerp(surface, accent, 0.4),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.black.withValues(alpha: 0.25),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(radius),
        borderSide: border,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(radius),
        borderSide: border,
      ),
    ),
    extensions: [LookStyle(look)],
  );
}

/// Android would shade the navigation bar for its own light or dark setting,
/// which may differ from the look.
SystemUiOverlayStyle navigationBarStyle(ThemeData theme) =>
    SystemUiOverlayStyle(
      systemNavigationBarColor: theme.scaffoldBackgroundColor,
      systemNavigationBarContrastEnforced: false,
      systemNavigationBarIconBrightness: theme.brightness == Brightness.dark
          ? Brightness.light
          : Brightness.dark,
    );

/// Tells the widgets below which look the theme belongs to.
class LookStyle extends ThemeExtension<LookStyle> {
  const LookStyle(this.look);
  final AppLook look;

  static AppLook of(BuildContext context) =>
      Theme.of(context).extension<LookStyle>()?.look ?? AppLook.standard;

  @override
  LookStyle copyWith() => this;

  @override
  LookStyle lerp(LookStyle? other, double t) => t < 0.5 ? this : other ?? this;
}

/// Color of received text on a [LookPanel] that is a [LookPanel.screen].
Color receivedColor(BuildContext context) => switch (LookStyle.of(context)) {
  AppLook.field => const Color(0xffffb054),
  AppLook.terminal => const Color(0xff7cf29a),
  _ => Theme.of(context).colorScheme.onSurface,
};

/// The background of the main screen.
class LookBackground extends StatelessWidget {
  const LookBackground({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final look = LookStyle.of(context);
    final colors = switch (look) {
      AppLook.standard || AppLook.terminal => null,
      AppLook.field => const [Color(0xff34393a), Color(0xff1d2122)],
      AppLook.glass => const [
        Color(0xff07182a),
        Color(0xff083b48),
        Color(0xff0a1526),
      ],
    };
    // Always the same widgets, so that a new look keeps the state below.
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).scaffoldBackgroundColor,
        gradient: colors == null
            ? null
            : LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: colors,
              ),
      ),
      child: child,
    );
  }
}

/// A part of the main screen, framed as the look wants it.
class LookPanel extends StatelessWidget {
  const LookPanel({super.key, required this.child, this.screen = false});
  final Widget child;

  /// Whether the panel shows something received, rather than controls.
  final bool screen;

  @override
  Widget build(BuildContext context) {
    final look = LookStyle.of(context);
    final (margin, padding) = switch (look) {
      AppLook.standard => (EdgeInsets.zero, EdgeInsets.zero),
      AppLook.field when screen => (
        const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        const EdgeInsets.all(12),
      ),
      AppLook.field => (
        const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        const EdgeInsets.symmetric(vertical: 4),
      ),
      _ => (
        const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        const EdgeInsets.all(2),
      ),
    };
    return Padding(
      padding: margin,
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _PanelPainter(look, screen),
          child: Padding(
            padding: padding,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(switch (look) {
                AppLook.standard => 0,
                AppLook.glass => 12,
                _ => 4,
              }),
              // The waterfall changes often, the frame does not.
              child: RepaintBoundary(child: child),
            ),
          ),
        ),
      ),
    );
  }
}

class _PanelPainter extends CustomPainter {
  const _PanelPainter(this.look, this.screen);
  final AppLook look;
  final bool screen;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    if (rect.isEmpty) return;
    switch (look) {
      case AppLook.standard:
        break;
      case AppLook.field:
        _metal(canvas, rect);
      case AppLook.terminal:
        final frame = RRect.fromRectAndRadius(
          rect.deflate(0.6),
          const Radius.circular(5),
        );
        canvas.drawRRect(frame, Paint()..color = const Color(0xff051720));
        final line = Paint()..color = const Color(0x0a7ff0e0);
        for (var y = 3.0; y < size.height - 1; y += 3) {
          canvas.drawLine(Offset(2, y), Offset(size.width - 2, y), line);
        }
        canvas.drawRRect(frame, _stroke(const Color(0xff3b7480), 1.2));
      case AppLook.glass:
        final frame = RRect.fromRectAndRadius(
          rect.deflate(0.5),
          const Radius.circular(13),
        );
        canvas
          ..drawRRect(
            frame,
            Paint()
              ..shader = const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0x30ffffff), Color(0x12ffffff)],
              ).createShader(rect),
          )
          ..drawRRect(frame, _stroke(const Color(0x40ffffff), 1))
          ..drawRect(
            Rect.fromLTWH(size.width * 0.2, 0, size.width * 0.6, 1.5),
            Paint()
              ..shader = const LinearGradient(
                colors: [
                  Color(0x0064ffe8),
                  Color(0xff64ffe8),
                  Color(0x0064ffe8),
                ],
              ).createShader(rect),
          );
    }
  }

  void _metal(Canvas canvas, Rect rect) {
    final frame = RRect.fromRectAndRadius(
      rect.deflate(1),
      const Radius.circular(6),
    );
    canvas
      ..drawRRect(
        frame,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xff454b4d), Color(0xff2b3031)],
          ).createShader(rect),
      )
      ..drawRRect(frame.shift(const Offset(0, 1)), _stroke(Colors.black87, 1))
      ..drawRRect(frame, _stroke(const Color(0x60ffffff), 0.8));
    if (!screen) return;
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect.deflate(10), const Radius.circular(5)),
      Paint()..color = const Color(0xff0c1a10),
    );
    for (final at in [
      rect.topLeft + const Offset(6.5, 6.5),
      rect.topRight + const Offset(-6.5, 6.5),
      rect.bottomLeft + const Offset(6.5, -6.5),
      rect.bottomRight + const Offset(-6.5, -6.5),
    ]) {
      const slot = Offset(1.8, 1.8);
      canvas
        ..drawCircle(at, 3.4, Paint()..color = Colors.black87)
        ..drawCircle(at, 2.8, Paint()..color = const Color(0xff8b9192))
        ..drawLine(at - slot, at + slot, _stroke(Colors.black87, 1));
    }
  }

  static Paint _stroke(Color color, double width) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..color = color;

  @override
  bool shouldRepaint(_PanelPainter old) =>
      old.look != look || old.screen != screen;
}

/// The lit window that shows the mode and the frequency.
class LookReadout extends StatelessWidget {
  const LookReadout(this.text, {super.key, this.style});
  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final field = LookStyle.of(context) == AppLook.field;
    const amber = Color(0xffff9a3c);
    final label = Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: field
          ? (style ?? const TextStyle()).copyWith(
              color: amber,
              fontFamily: 'monospace',
              fontWeight: FontWeight.bold,
              shadows: const [Shadow(color: amber, blurRadius: 8)],
            )
          : style,
    );
    if (!field) return label;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xff1e0d04),
        borderRadius: BorderRadius.circular(3),
        border: Border.all(color: Colors.black),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        // Long names of modes get smaller letters.
        child: FittedBox(fit: BoxFit.scaleDown, child: label),
      ),
    );
  }
}

/// A bar for the level or the quality, [value] from 0 to 1.
class LookMeter extends StatelessWidget {
  const LookMeter({
    super.key,
    required this.value,
    required this.color,
    this.rising = false,
  });
  final double value;
  final Color color;

  /// Whether more is better: the field radio then goes from red to green, and
  /// otherwise from green to red.
  final bool rising;

  @override
  Widget build(BuildContext context) {
    final look = LookStyle.of(context);
    final v = value.clamp(0.0, 1.0);
    if (look == AppLook.standard) {
      return LinearProgressIndicator(value: v, minHeight: 6, color: color);
    }
    return Semantics(
      value: '${(100 * v).round()}%',
      child: CustomPaint(
        size: Size.fromHeight(look == AppLook.glass ? 8 : 14),
        painter: _MeterPainter(look, v, rising, overload: color == Colors.red),
      ),
    );
  }
}

class _MeterPainter extends CustomPainter {
  const _MeterPainter(
    this.look,
    this.value,
    this.rising, {
    required this.overload,
  });
  final AppLook look;
  final double value;
  final bool rising, overload;

  static const _red = Color(0xffff4a30), _green = Color(0xff62e05a);

  Color _color(double at) {
    if (overload) return _red;
    if (look != AppLook.field) {
      return Color.lerp(const Color(0xff3db8d8), const Color(0xff66f0a8), at)!;
    }
    final good = rising ? at : 1 - at;
    const middle = Color(0xffffc040);
    return good < 0.5
        ? Color.lerp(_red, middle, 2 * good)!
        : Color.lerp(middle, _green, 2 * good - 1)!;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    if (rect.isEmpty) return;
    if (look == AppLook.glass) {
      final radius = Radius.circular(size.height / 2);
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, radius),
        Paint()..color = const Color(0x30ffffff),
      );
      if (value == 0) return;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Offset.zero & Size(size.width * value, size.height),
          radius,
        ),
        Paint()
          ..shader = LinearGradient(colors: [_color(0), _color(1)])
              .createShader(rect),
      );
      return;
    }
    canvas.drawRect(rect, Paint()..color = const Color(0xff050a0c));
    final count = math.max(1, (size.width - 2) ~/ 6);
    final step = (size.width - 2) / count;
    final lit = (value * count).round();
    for (var i = 0; i < count; i++) {
      final color = _color(count == 1 ? 0 : i / (count - 1));
      canvas.drawRect(
        Rect.fromLTWH(1 + i * step, 2, step - 1.5, size.height - 4),
        Paint()..color = i < lit ? color : color.withValues(alpha: 0.16),
      );
    }
  }

  @override
  bool shouldRepaint(_MeterPainter old) =>
      old.look != look ||
      old.value != value ||
      old.rising != rising ||
      old.overload != overload;
}
