// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'ascii.dart';
import 'controller.dart';
import 'engine.dart';
import 'file_modes.dart';
import 'files_page.dart' show describeDuration;
import 'macros.dart';
import 'picture_composer.dart';
import 'picture_editor.dart';

/// The MFSK modes that carry pictures between the text.
const radiogramModes = {'MFSK-16', 'MFSK-32', 'MFSK-64', 'MFSK-128'};

/// A paragraph or a picture.
sealed class RadiogramPart {}

class RadiogramText extends RadiogramPart {
  RadiogramText([String text = ''])
    : controller = TextEditingController(text: text);
  final TextEditingController controller;
}

class RadiogramPicture extends RadiogramPart {
  RadiogramPicture(this.image);

  /// As chosen; it is made smaller for sending.
  final ui.Image image;

  /// The longer side in pixels.
  int side = 160;
  bool color = true;

  /// Samples per byte: 8, 4 or 2.
  int samples = 8;

  static const sides = [80, 120, 160, 200, 240, 320];

  ({int width, int height}) get size {
    final scale = side / math.max(image.width, image.height);
    return (
      width: math.max(1, (image.width * scale).round()),
      height: math.max(1, (image.height * scale).round()),
    );
  }

  /// All these modes use 8000 samples per second.
  double get seconds =>
      size.width * size.height * (color ? 3 : 1) * samples / 8000;

  Future<PictureData> render() async {
    final (:width, :height) = size;
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder)
      ..drawColor(Colors.white, BlendMode.src)
      ..drawImageRect(
        image,
        Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
        Paint()..filterQuality = FilterQuality.medium,
      );
    final drawing = recorder.endRecording();
    final small = await drawing.toImage(width, height);
    final pixels = await small.toByteData();
    drawing.dispose();
    small.dispose();
    return PictureData(width, height, pixels!.buffer.asUint8List());
  }
}

/// Writes a message with text and pictures, as Shortwave Radiogram sends them.
class RadiogramPage extends StatefulWidget {
  const RadiogramPage({super.key, required this.controller});
  final Controller controller;

  @override
  State<RadiogramPage> createState() => _RadiogramPageState();
}

class _RadiogramPageState extends State<RadiogramPage> {
  Controller get c => widget.controller;
  List<RadiogramPart> get _parts => c.radiogram;

  late final _modes = [
    for (final m in c.engine.modes)
      if (radiogramModes.contains(m.name)) m,
  ];
  late Mode? _mode = _modes.contains(c.mode)
      ? c.mode
      : _modes.where((m) => m.name == 'MFSK-32').firstOrNull;
  bool _sending = false;

  void _show(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _addPicture(Future<Uint8List?> source) async {
    try {
      final bytes = await source;
      if (bytes == null) return;
      final codec = await ui.instantiateImageCodecWithSize(
        await ui.ImmutableBuffer.fromUint8List(bytes),
        getTargetSize: (w, h) => w >= h
            ? ui.TargetImageSize(width: math.min(w, 1024))
            : ui.TargetImageSize(height: math.min(h, 1024)),
      );
      final image = (await codec.getNextFrame()).image;
      codec.dispose();
      if (mounted) setState(() => _parts.add(RadiogramPicture(image)));
    } on Exception catch (e) {
      _show(
        e is PlatformException && e.message != null
            ? e.message!
            : 'This picture cannot be read',
      );
    }
  }

  /// Adds a picture with texts, or with a received picture in the corner.
  Future<void> _compose() async {
    final composer = c.composer;
    if (!composer.ready) composer.useBackground(composer.background);
    final done = await Navigator.of(context).push(
      MaterialPageRoute<bool>(builder: (_) => PictureEditor(controller: c)),
    );
    if (done != true || !mounted) return;
    final texts = PictureComposer.resolve(c, composer.texts);
    if (texts.any((t) => t.missing == Missing.theirCall)) {
      _show("Enter the other station's callsign, or choose another layout");
      return;
    }
    // The shape that the editor has shown.
    final size =
        c.engine.pictureSize(c.status.mode) ?? (width: 320, height: 240);
    final image = await composer.renderImage(
      size.width * 2,
      size.height * 2,
      texts,
    );
    if (mounted) {
      setState(() => _parts.add(RadiogramPicture(image)));
    } else {
      image.dispose();
    }
  }

  void _remove(RadiogramPart part) {
    setState(() => _parts.remove(part));
    // It is still shown until the next frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      switch (part) {
        case RadiogramText(:final controller):
          controller.dispose();
        case RadiogramPicture(:final image):
          image.dispose();
      }
    });
  }

  double get _seconds {
    final speed = _mode == null ? null : fileSpeed(_mode!);
    var characters = 40; // Callsign and picture announcements.
    var seconds = 5.0;
    for (final part in _parts) {
      switch (part) {
        case RadiogramText(:final controller):
          characters += controller.text.length;
        case RadiogramPicture():
          characters += 24;
          seconds += part.seconds;
      }
    }
    return seconds + (speed == null ? 0 : characters / speed);
  }

  bool get _empty => _parts.every(
    (p) => p is RadiogramText && p.controller.text.trim().isEmpty,
  );

  Future<void> _send() async {
    if (c.station['mycall']!.isEmpty) {
      _show('Fill in your callsign in Settings');
      return;
    }
    setState(() => _sending = true);
    final text = StringBuffer();
    final pictures = <OutgoingPicture>[];
    for (final part in [..._parts]) {
      switch (part) {
        case RadiogramText(:final controller):
          text.write('${ascii(controller.text)}\n');
        case RadiogramPicture():
          text.write(pictureMark);
          pictures.add(
            OutgoingPicture(
              await part.render(),
              color: part.color,
              samples: part.samples,
            ),
          );
      }
    }
    // Not from the background, nor after leaving the page.
    if (!mounted || c.transmitting || c.inBackground) return;
    if (_mode!.id != c.status.mode) c.chooseMode(_mode!.id);
    c.sendRadiogram(text.toString(), pictures);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Radiogram')),
    body: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: SegmentedButton<Mode>(
              showSelectedIcon: false,
              segments: [
                for (final m in _modes)
                  ButtonSegment(
                    value: m,
                    label: FittedBox(child: Text(m.name)),
                  ),
              ],
              selected: {?_mode},
              onSelectionChanged: (s) => setState(() => _mode = s.single),
            ),
          ),
          Expanded(
            child: _parts.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Add text and pictures in the order in which they are '
                        'sent.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      for (final part in _parts)
                        Padding(
                          key: ObjectKey(part),
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: switch (part) {
                                  RadiogramText() => _textField(part),
                                  RadiogramPicture() => _picture(part),
                                },
                              ),
                              IconButton(
                                tooltip: 'Remove',
                                onPressed: () => _remove(part),
                                icon: const Icon(Icons.close),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 12, 8),
            child: Row(
              children: [
                IconButton(
                  key: const Key('add text'),
                  tooltip: 'Add text',
                  onPressed: () => setState(() => _parts.add(RadiogramText())),
                  icon: const Icon(Icons.notes),
                ),
                IconButton(
                  key: const Key('add picture'),
                  tooltip: 'Add a picture from the gallery',
                  onPressed: () => _addPicture(c.platform.pickPicture()),
                  icon: const Icon(Icons.add_photo_alternate_outlined),
                ),
                IconButton(
                  tooltip: 'Take a photo',
                  onPressed: () => _addPicture(c.platform.takePicture()),
                  icon: const Icon(Icons.photo_camera_outlined),
                ),
                IconButton(
                  key: const Key('compose'),
                  tooltip: 'Compose a picture with texts',
                  onPressed: _compose,
                  icon: const Icon(Icons.picture_in_picture_alt),
                ),
                Expanded(
                  child: Text(
                    _empty ? '' : 'About ${describeDuration(_seconds)}',
                    textAlign: TextAlign.center,
                  ),
                ),
                ListenableBuilder(
                  listenable: c,
                  builder: (_, _) => FilledButton.icon(
                    key: const Key('send radiogram'),
                    onPressed:
                        _empty || _sending || _mode == null || c.transmitting
                        ? null
                        : _send,
                    icon: const Icon(Icons.cell_tower),
                    label: const Text('Send'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _textField(RadiogramText part) => TextField(
    controller: part.controller,
    inputFormatters: const [AsciiFormatter()],
    autocorrect: false,
    minLines: 2,
    maxLines: 12,
    decoration: const InputDecoration(
      hintText: 'Text',
      border: OutlineInputBorder(),
    ),
    onChanged: (_) => setState(() {}),
  );

  Widget _picture(RadiogramPicture part) {
    final (:width, :height) = part.size;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 180),
          child: RawImage(
            image: part.image,
            color: part.color ? null : Colors.white,
            colorBlendMode: part.color ? null : BlendMode.saturation,
          ),
        ),
        const SizedBox(height: 4),
        Text('${width}x$height, ${describeDuration(part.seconds)}'),
        Wrap(
          spacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            DropdownButton<int>(
              value: part.side,
              items: [
                for (final side in RadiogramPicture.sides)
                  DropdownMenuItem(value: side, child: Text('$side pixels')),
              ],
              onChanged: (v) => setState(() => part.side = v!),
            ),
            DropdownButton<int>(
              value: part.samples,
              items: const [
                DropdownMenuItem(value: 8, child: Text('Best quality')),
                DropdownMenuItem(value: 4, child: Text('2x speed')),
                DropdownMenuItem(value: 2, child: Text('4x speed')),
              ],
              onChanged: (v) => setState(() => part.samples = v!),
            ),
            FilterChip(
              label: const Text('Color'),
              selected: part.color,
              onSelected: (v) => setState(() => part.color = v),
            ),
          ],
        ),
      ],
    );
  }
}
