// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

/// The picture being prepared for transmission: a photo with texts over it.
///
/// Positions and sizes are fractions of the picture, so that the same
/// composition can be drawn on the screen and in the size of every mode.
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'controller.dart';
import 'engine.dart';
import 'macros.dart';

/// A text on the picture. It may contain macro tags, such as `<CALL>`.
@immutable
class PictureText {
  const PictureText(
    this.text, {
    this.x = 0.5,
    this.y = 0.5,
    this.size = 0.12,
    this.color = 0xffffffff,
    this.boxed = false,
  });

  factory PictureText.fromJson(Map<String, Object?> json) => PictureText(
    json['text']! as String,
    x: (json['x']! as num).toDouble(),
    y: (json['y']! as num).toDouble(),
    size: (json['size']! as num).toDouble(),
    color: json['color']! as int,
    boxed: json['boxed']! as bool,
  );

  static const minSize = 0.05, maxSize = 0.4;

  final String text;

  /// The centre.
  final double x, y;

  /// The height of a line.
  final double size;
  final int color;

  /// On a dark box instead of with an outline.
  final bool boxed;

  PictureText copyWith({
    String? text,
    double? x,
    double? y,
    double? size,
    int? color,
    bool? boxed,
  }) => PictureText(
    text ?? this.text,
    x: x ?? this.x,
    y: y ?? this.y,
    size: size ?? this.size,
    color: color ?? this.color,
    boxed: boxed ?? this.boxed,
  );

  Map<String, Object> toJson() => {
    'text': text,
    'x': x,
    'y': y,
    'size': size,
    'color': color,
    'boxed': boxed,
  };
}

/// Named texts that can be laid over any picture.
class PictureLayout {
  const PictureLayout(this.name, this.texts);
  final String name;
  final List<PictureText> texts;
}

const _yellow = 0xffffeb3b, _green = 0xff69f0ae;

const defaultLayouts = [
  PictureLayout('Callsign', [
    PictureText('<MYCALL>', x: 0.22, y: 0.08, size: 0.13),
  ]),
  PictureLayout('CQ', [
    PictureText('CQ SSTV', y: 0.13, size: 0.2, color: _yellow),
    PictureText('de <MYCALL>', y: 0.8, size: 0.16),
    PictureText('<MYQTH>', y: 0.93, size: 0.08),
  ]),
  PictureLayout('Report', [
    PictureText('<CALL>', y: 0.1, size: 0.17, color: _yellow),
    PictureText('UR <RST>', y: 0.27, size: 0.13, color: _green),
    PictureText('de <MYCALL>', y: 0.8, size: 0.14),
    PictureText('<MYQTH>', y: 0.93, size: 0.08),
  ]),
  PictureLayout('73', [
    PictureText('<CALL>', y: 0.1, size: 0.17, color: _yellow),
    PictureText('TNX QSO 73', y: 0.76, size: 0.17, color: _green),
    PictureText('de <MYCALL>', y: 0.92, size: 0.13),
  ]),
];

/// A text with its tags replaced.
class ResolvedText {
  const ResolvedText(this.source, this.text, this.missing);
  final PictureText source;

  /// What is sent; empty if a value is missing.
  final String text;
  final Missing missing;

  /// What the editor shows, so that the text can still be selected.
  String get label => text.isEmpty ? source.text : text;
}

/// How a photo of another shape gets into the picture. It can be moved and
/// resized from there.
enum PhotoFit {
  /// Fills the picture; what is too much is cut off.
  fill('Fill'),

  /// Shows the whole photo, with the background beside it.
  fit('Fit'),

  /// Shows the whole photo in the shape of the picture.
  stretch('Stretch');

  const PhotoFit(this.label);
  final String label;
}

class PictureComposer extends ChangeNotifier {
  PictureComposer(this._prefs) {
    layouts = _loadLayouts();
    final name = _prefs.getString('picture_layout');
    final layout =
        layouts.where((l) => l.name == name).firstOrNull ?? layouts.firstOrNull;
    if (layout != null) {
      layoutName = layout.name;
      texts = [...layout.texts];
    }
  }

  final SharedPreferences _prefs;

  late List<PictureLayout> layouts;
  String layoutName = '';
  List<PictureText> texts = [];

  ui.Image? _photo;
  ui.Image? get photo => _photo;

  /// True when there is something to send.
  bool ready = false;

  static const minZoom = 0.1, maxZoom = 8.0;

  PhotoFit fit = PhotoFit.fill;

  /// 1 is the size that [fit] gives.
  double zoom = 1;

  static const maxWiden = 3.0;

  /// The width is multiplied by this, but not the height.
  double widen = 1;

  /// The shift of the photo, as a fraction of the picture.
  Offset pan = Offset.zero;
  int quarterTurns = 0;
  bool mirrored = false;

  /// From -1 to 1.
  double brightness = 0, contrast = 0, saturation = 0;

  /// The colour behind the photo, or alone.
  int background = 0xff1a237e;

  ui.Image? _inset;

  /// A received picture, shown small to its sender in the answer.
  ui.Image? get inset => _inset;

  static const minInset = 0.15, maxInset = 0.7;

  /// The centre of [inset], and its width.
  Offset insetCentre = const Offset(1, 1);
  double insetWidth = 0.35;

  /// Throws an [Exception] if [bytes] are not a picture.
  Future<void> loadInset(Uint8List bytes) async {
    final image = await _decode(bytes);
    _inset?.dispose();
    _inset = image;
    notifyListeners();
  }

  void removeInset() => update(() {
    _inset?.dispose();
    _inset = null;
  });

  /// Where [inset] is drawn, always inside the picture.
  Rect? insetRect(Size size) {
    final image = _inset;
    if (image == null) return null;
    // A high picture must not cover the whole height.
    final scale = math.min(
      insetWidth * size.width / image.width,
      maxInset * size.height / image.height,
    );
    final width = image.width * scale, height = image.height * scale;
    final margin = size.shortestSide * 0.03;
    double inside(double centre, double length, double total) =>
        (centre * total - length / 2).clamp(margin, total - length - margin);
    return Rect.fromLTWH(
      inside(insetCentre.dx, width, size.width),
      inside(insetCentre.dy, height, size.height),
      width,
      height,
    );
  }

  void _paintInset(ui.Canvas canvas, Size size) {
    final image = _inset, rect = insetRect(size);
    if (image == null || rect == null) return;
    canvas
      ..drawRect(
        rect.inflate(math.max(1, size.shortestSide * 0.008)),
        Paint()..color = const Color(0xffffffff),
      )
      ..drawImageRect(
        image,
        Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
        rect,
        Paint()..filterQuality = FilterQuality.medium,
      );
  }

  /// Large enough for zooming in, and safe for the memory of the phone.
  static const _maxPhotoSide = 1600;

  /// Throws an [Exception] if [bytes] are not a picture.
  Future<void> load(Uint8List bytes) async {
    final image = await _decode(bytes);
    _photo?.dispose();
    _photo = image;
    ready = true;
    resetPhoto();
  }

  static Future<ui.Image> _decode(Uint8List bytes) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    final codec = await ui.instantiateImageCodecWithSize(
      buffer,
      getTargetSize: (w, h) {
        final scale = _maxPhotoSide / math.max(w, h);
        return scale >= 1
            ? const ui.TargetImageSize()
            : ui.TargetImageSize(
                width: math.max(1, (w * scale).round()),
                height: math.max(1, (h * scale).round()),
              );
      },
    );
    final image = (await codec.getNextFrame()).image;
    codec.dispose();
    return image;
  }

  /// A plain background for texts only.
  void useBackground(int color) {
    _photo?.dispose();
    _photo = null;
    background = color;
    ready = true;
    resetPhoto();
  }

  void resetPhoto() {
    _centre();
    fit = PhotoFit.fill;
    quarterTurns = 0;
    mirrored = false;
    brightness = contrast = saturation = 0;
    notifyListeners();
  }

  void _centre() {
    zoom = widen = 1;
    pan = Offset.zero;
  }

  void setFit(PhotoFit value) => update(() {
    fit = value;
    _centre();
  });

  void turn() => update(() {
    quarterTurns = (quarterTurns + 1) % 4;
    _centre();
  });

  void update(void Function() change) {
    change();
    notifyListeners();
  }

  void setText(int index, PictureText text) =>
      update(() => texts = [...texts]..[index] = text);

  void addText(PictureText text) => update(() => texts = [...texts, text]);

  void removeText(int index) =>
      update(() => texts = [...texts]..removeAt(index));

  /// The size of the photo in a picture of the shape [size].
  Size? photoSize(Size size) {
    final photo = _photoSize;
    if (photo == null) return null;
    final x = size.width / photo.width, y = size.height / photo.height;
    final (scaleX, scaleY) = switch (fit) {
      PhotoFit.fill => (math.max(x, y), math.max(x, y)),
      PhotoFit.fit => (math.min(x, y), math.min(x, y)),
      PhotoFit.stretch => (x, y),
    };
    return Size(
      photo.width * scaleX * zoom * widen,
      photo.height * scaleY * zoom,
    );
  }

  /// Moves and resizes the photo in a picture of the shape [size]. It may leave
  /// the picture, but never completely.
  void place(double newZoom, Offset newPan, Size size) => update(() {
    zoom = newZoom.clamp(minZoom, maxZoom);
    final photo = photoSize(size);
    if (photo == null) return;
    pan = Offset(
      _placeAlong(newPan.dx, photo.width / size.width),
      _placeAlong(newPan.dy, photo.height / size.height),
    );
  });

  /// Snaps to the centre and the edges. [length] is that of the photo, and all
  /// are fractions of the picture.
  static double _placeAlong(double pan, double length) {
    const snap = 0.02, visible = 0.15;
    final edge = (length - 1).abs() / 2;
    for (final target in [0.0, edge, -edge]) {
      if ((pan - target).abs() < snap) return target;
    }
    final most = (1 + length) / 2 - math.min(visible, length);
    return pan.clamp(-most, most);
  }

  /// The width of the photo divided by its height, also without one.
  double get aspectRatio => _photoSize?.aspectRatio ?? 4 / 3;

  /// After turning.
  Size? get _photoSize {
    final photo = _photo;
    if (photo == null) return null;
    final size = Size(photo.width.toDouble(), photo.height.toDouble());
    return quarterTurns.isOdd ? size.flipped : size;
  }

  /// Changes whenever the picture has to be drawn again.
  int revision = 0;

  @override
  void notifyListeners() {
    revision++;
    super.notifyListeners();
  }

  static List<ResolvedText> resolve(Controller c, List<PictureText> texts) => [
    for (final t in texts)
      () {
        final e = c.expand(t.text);
        return ResolvedText(t, e.text.trim(), e.missing);
      }(),
  ];

  void paint(ui.Canvas canvas, Size size, List<ResolvedText> texts) {
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..drawRect(Offset.zero & size, Paint()..color = Color(background));
    final photo = _photo, turned = _photoSize;
    if (photo != null && turned != null) {
      final shown = photoSize(size)!;
      final scale = shown.width / turned.width;
      canvas
        ..save()
        ..translate(size.width * (0.5 + pan.dx), size.height * (0.5 + pan.dy))
        ..scale(mirrored ? -scale : scale, shown.height / turned.height)
        ..rotate(quarterTurns * math.pi / 2)
        ..drawImage(
          photo,
          Offset(-photo.width / 2, -photo.height / 2),
          Paint()
            ..filterQuality = FilterQuality.medium
            ..colorFilter = ColorFilter.matrix(_colors()),
        )
        ..restore();
    }
    _paintInset(canvas, size);
    for (final t in texts) {
      paintText(canvas, size, t.source, t.text);
    }
    canvas.restore();
  }

  List<double> _colors() {
    final c = contrast < 0 ? 1 + contrast * 0.8 : 1 + contrast * 2;
    final s = 1 + saturation;
    final offset = 127.5 * (1 - c) + 127.5 * brightness;
    // The weights of red, green and blue in the brightness of a colour.
    const weights = [0.299, 0.587, 0.114];
    return [
      for (var row = 0; row < 3; row++) ...[
        for (var column = 0; column < 3; column++)
          c * ((1 - s) * weights[column] + (row == column ? s : 0)),
        0,
        offset,
      ],
      ...[0, 0, 0, 1, 0],
    ];
  }

  static TextPainter _painter(PictureText t, String s, Size size, Paint? p) {
    final style = TextStyle(
      fontSize: t.size * size.height,
      height: 1.15,
      fontWeight: FontWeight.w900,
      color: p == null ? Color(t.color) : null,
      foreground: p,
    );
    // Long texts continue on the next line instead of outside the picture.
    return TextPainter(
      text: TextSpan(text: s, style: style),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: size.width * 0.98);
  }

  /// Where [s] is drawn. It stays inside the picture if it fits.
  static Rect textRect(Size size, PictureText t, String s) {
    final painter = _painter(t, s, size, null);
    final text = painter.size;
    painter.dispose();
    double inside(double centre, double length, double total) => length >= total
        ? (total - length) / 2
        : (centre * total - length / 2).clamp(0, total - length);
    return Offset(
          inside(t.x, text.width, size.width),
          inside(t.y, text.height, size.height),
        ) &
        text;
  }

  static void paintText(ui.Canvas canvas, Size size, PictureText t, String s) {
    if (s.isEmpty) return;
    final rect = textRect(size, t, s);
    void draw(Paint? paint) => _painter(t, s, size, paint)
      ..paint(canvas, rect.topLeft)
      ..dispose();
    if (t.boxed) {
      canvas.drawRect(
        rect.inflate(t.size * size.height * 0.12),
        Paint()..color = const Color(0xb0000000),
      );
    } else {
      // The outline contrasts with the colour of the text.
      final dark = Color(t.color).computeLuminance() > 0.2;
      draw(
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = t.size * size.height * 0.16
          ..strokeJoin = StrokeJoin.round
          ..color = dark ? const Color(0xff000000) : const Color(0xffffffff),
      );
    }
    draw(null);
  }

  /// Draws the picture as it is sent.
  Future<PictureData> render(
    int width,
    int height,
    List<ResolvedText> texts,
  ) async {
    final image = await renderImage(width, height, texts);
    final pixels = await image.toByteData();
    image.dispose();
    return PictureData(width, height, pixels!.buffer.asUint8List());
  }

  Future<ui.Image> renderImage(
    int width,
    int height,
    List<ResolvedText> texts,
  ) async {
    final recorder = ui.PictureRecorder();
    paint(
      ui.Canvas(recorder),
      Size(width.toDouble(), height.toDouble()),
      texts,
    );
    final picture = recorder.endRecording();
    final image = await picture.toImage(width, height);
    picture.dispose();
    return image;
  }

  List<PictureLayout> _loadLayouts() {
    final saved = _prefs.getString('picture_layouts');
    if (saved == null) return [...defaultLayouts];
    return [
      for (final l in jsonDecode(saved) as List)
        PictureLayout(l['name'] as String, [
          for (final t in l['texts'] as List)
            PictureText.fromJson(t as Map<String, Object?>),
        ]),
    ];
  }

  void _saveLayouts() {
    _prefs.setString(
      'picture_layouts',
      jsonEncode([
        for (final l in layouts)
          {
            'name': l.name,
            'texts': [for (final t in l.texts) t.toJson()],
          },
      ]),
    );
    notifyListeners();
  }

  static final _cq = RegExp(r'\bCQ\b', caseSensitive: false);
  static final _contactTag = RegExp('<(CALL|RST)>');

  /// The picture calls everyone, so there is no other station yet.
  bool get callsEveryone =>
      texts.any((t) => _cq.hasMatch(t.text)) &&
      !texts.any((t) => _contactTag.hasMatch(t.text));

  /// Replaces the texts on the picture.
  void useLayout(PictureLayout layout) {
    texts = [...layout.texts];
    layoutName = layout.name;
    _prefs.setString('picture_layout', layoutName);
    notifyListeners();
  }

  /// Keeps the texts on the picture as a layout, replacing one of that name.
  void saveLayout(String name) {
    final layout = PictureLayout(name, [...texts]);
    final index = layouts.indexWhere((l) => l.name == name);
    if (index < 0) {
      layouts.add(layout);
    } else {
      layouts[index] = layout;
    }
    layoutName = name;
    _prefs.setString('picture_layout', name);
    _saveLayouts();
  }

  void insertLayout(int index, PictureLayout layout) {
    layouts.insert(index, layout);
    _saveLayouts();
  }

  void deleteLayout(PictureLayout layout) {
    layouts.remove(layout);
    _saveLayouts();
  }

  @override
  void dispose() {
    _photo?.dispose();
    _inset?.dispose();
    super.dispose();
  }
}
