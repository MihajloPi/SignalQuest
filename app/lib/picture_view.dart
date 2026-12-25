// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'ascii.dart';
import 'contact_fields.dart';
import 'controller.dart';
import 'engine.dart';
import 'macros.dart';
import 'picture_composer.dart';
import 'picture_editor.dart';
import 'picture_gallery.dart';
import 'waterfall.dart';

/// Receives and sends pictures with SSTV and KG-STV.
class PictureModeView extends StatefulWidget {
  const PictureModeView({super.key, required this.controller});
  final Controller controller;

  @override
  State<PictureModeView> createState() => _PictureModeViewState();
}

class _PictureModeViewState extends State<PictureModeView> {
  Controller get c => widget.controller;
  PictureComposer get composer => c.composer;

  /// A picture has arrived since the received ones were last shown.
  bool _unseen = false;
  bool _rendering = false;

  @override
  void initState() {
    super.initState();
    c.picture.addListener(_onPicture);
  }

  @override
  void dispose() {
    c.picture.removeListener(_onPicture);
    super.dispose();
  }

  void _onPicture() {
    if (c.showSentPictures.value && c.picture.value != null && !_unseen) {
      setState(() => _unseen = true);
    }
  }

  static void _tell(String text) => messengerKey.currentState
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _load(Future<Uint8List?> source) async {
    try {
      final bytes = await source;
      if (bytes != null) await composer.load(bytes);
    } on PlatformException catch (e) {
      _tell(e.message ?? 'This picture cannot be read');
    } on Exception {
      _tell('This picture cannot be read');
    }
  }

  void _edit() => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => PictureEditor(controller: c)));

  Future<void> _send() async {
    final mode = c.status.mode;
    final size = c.engine.pictureSize(mode);
    if (size == null || _rendering) return;
    if (c.station['mycall']!.isEmpty) {
      _tell('Fill in your callsign in Settings');
      return;
    }
    final texts = PictureComposer.resolve(c, composer.texts);
    if (texts.any((t) => t.missing == Missing.theirCall)) {
      _tell("Enter the other station's callsign, or choose another layout");
      return;
    }
    _rendering = true;
    try {
      final picture = await composer.render(size.width, size.height, texts);
      // Do not go on the air in another mode or from the background.
      if (mounted && !c.transmitting && c.status.mode == mode) {
        c.sendPicture(picture);
      }
    } finally {
      _rendering = false;
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: c.showSentPictures,
    builder: (context, sent, _) => LayoutBuilder(
      builder: (context, box) {
        // The row of older pictures gives way to the current one.
        final strip = box.maxHeight > 300;
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: SegmentedButton<bool>(
                style: const ButtonStyle(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                segments: [
                  ButtonSegment(
                    value: false,
                    icon: Badge(
                      isLabelVisible: _unseen,
                      child: const Icon(Icons.call_received),
                    ),
                    label: const Text('RX received'),
                  ),
                  const ButtonSegment(
                    value: true,
                    icon: Icon(Icons.call_made),
                    label: Text('TX send'),
                  ),
                ],
                selected: {sent},
                showSelectedIcon: false,
                onSelectionChanged: (s) {
                  _unseen = false;
                  c.showSentPictures.value = s.single;
                },
              ),
            ),
            Expanded(child: sent ? _composition() : _received()),
            if (c.status.state == EngineState.transmitting)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
                child: LinearProgressIndicator(value: c.status.txPercent / 100),
              ),
            if (sent && c.mode?.group == 'SSTV')
              Padding(
                // The labels stand on the upper edge of the fields.
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                child: ContactFields(controller: c),
              ),
            if (sent) _transmitBar() else if (c.transmitting) _stopButton(),
            if (strip) ...[
              PictureStrip(controller: c, sent: sent),
              const SizedBox(height: 6),
            ],
          ],
        );
      },
    ),
  );

  Widget _received() => ValueListenableBuilder(
    valueListenable: c.picture,
    builder: (_, picture, _) => picture == null
        ? Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                c.mode?.group == 'SSTV'
                    ? 'Waiting for a picture. The format of the other station '
                          'is recognized by itself; the mode chosen above is '
                          'for sending.'
                    : 'Waiting for a picture or a message.',
                textAlign: TextAlign.center,
              ),
            ),
          )
        : InteractiveViewer(
            maxScale: 6,
            child: SizedBox.expand(
              child: PixelView(
                key: const Key('received picture'),
                rgba: picture.rgba,
                width: picture.width,
                height: picture.height,
                fit: BoxFit.contain,
              ),
            ),
          ),
  );

  Widget _composition() => ListenableBuilder(
    listenable: composer,
    builder: (context, _) {
      final size = c.engine.pictureSize(c.status.mode);
      if (!composer.ready || size == null) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              'Take a photo, choose one from the gallery, or write on a plain '
              'background.'
              '${composer.inset == null ? '' : ' The received picture will be '
                        'in its corner.'}',
              textAlign: TextAlign.center,
            ),
          ),
        );
      }
      return Center(
        child: AspectRatio(
          aspectRatio: size.width / size.height,
          child: InkWell(
            key: const Key('composition'),
            onTap: c.transmitting ? null : _edit,
            child: CustomPaint(
              painter: CompositionPainter(
                composer,
                PictureComposer.resolve(c, composer.texts),
              ),
              foregroundPainter: c.transmitting && c.status.txScan >= 0
                  ? ScanLinePainter(c.status.txScan)
                  : null,
            ),
          ),
        ),
      );
    },
  );

  Widget _transmitBar() => ListenableBuilder(
    listenable: composer,
    builder: (context, _) {
      final idle = !c.transmitting;
      return Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 8, 6),
        child: Row(
          children: [
            IconButton(
              tooltip: 'Take a photo',
              onPressed: idle ? () => _load(c.platform.takePicture()) : null,
              icon: const Icon(Icons.photo_camera_outlined),
            ),
            IconButton(
              key: const Key('choose picture'),
              tooltip: 'Choose from the gallery',
              onPressed: idle ? () => _load(c.platform.pickPicture()) : null,
              icon: const Icon(Icons.photo_library_outlined),
            ),
            IconButton(
              tooltip: composer.ready ? 'Edit' : 'Plain background',
              onPressed: idle
                  ? () {
                      if (!composer.ready) {
                        composer.useBackground(composer.background);
                      }
                      _edit();
                    }
                  : null,
              icon: Icon(
                composer.ready ? Icons.edit_outlined : Icons.format_color_fill,
              ),
            ),
            IconButton(
              tooltip: 'Layouts',
              onPressed: idle && composer.ready
                  ? () => showLayouts(context, c)
                  : null,
              icon: const Icon(Icons.dashboard_customize_outlined),
            ),
            const Spacer(),
            if (idle)
              FilledButton.icon(
                key: const Key('send picture'),
                onPressed: composer.ready ? _send : null,
                icon: const Icon(Icons.cell_tower),
                label: const Text('Send'),
              )
            else
              _stopButton(),
          ],
        ),
      );
    },
  );

  Widget _stopButton() => FilledButton.icon(
    key: const Key('stop picture'),
    style: FilledButton.styleFrom(
      backgroundColor: Theme.of(context).colorScheme.error,
      foregroundColor: Theme.of(context).colorScheme.onError,
    ),
    onPressed: c.stopTransmitting,
    icon: const Icon(Icons.stop),
    label: const Text('Stop'),
  );
}

/// The row of the picture that is on the air; what is still to be sent is
/// darker.
class ScanLinePainter extends CustomPainter {
  const ScanLinePainter(this.scan);

  /// From 0 at the top to 1 at the bottom.
  final double scan;

  static const _glow = 28.0;
  static const _color = Color(0xff64ffda);

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height * scan;
    final glow = Rect.fromLTRB(0, math.max(0, y - _glow), size.width, y);
    canvas.drawRect(
      Rect.fromLTRB(0, y, size.width, size.height),
      Paint()..color = const Color(0x90000000),
    );
    if (glow.height > 0) {
      canvas.drawRect(
        glow,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              _color.withValues(alpha: 0),
              _color.withValues(alpha: 0.5),
            ],
          ).createShader(glow),
      );
    }
    canvas.drawLine(
      Offset(0, y),
      Offset(size.width, y),
      Paint()
        ..strokeWidth = 2
        ..color = _color,
    );
  }

  @override
  bool shouldRepaint(ScanLinePainter old) => old.scan != scan;
}
