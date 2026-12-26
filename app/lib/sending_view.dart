// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:material_ui/material_ui.dart';

import 'controller.dart';
import 'engine.dart';
import 'look.dart';
import 'picture_view.dart';
import 'waterfall.dart';

/// How much of the picture on the air is sent, in words.
String _progress(Controller c) {
  final percent = '${c.status.txPercent}%';
  final left = c.sendingTimeLeft;
  if (left == null) return percent;
  final seconds = (left.inSeconds % 60).toString().padLeft(2, '0');
  return '$percent, ${left.inMinutes}:$seconds left';
}

/// The picture on the air, as large as the screen allows. Closing it does not
/// stop the transmission; [SendingBar] leads back.
class SendingPage extends StatefulWidget {
  const SendingPage({super.key, required this.controller});
  final Controller controller;

  static Future<void> open(BuildContext context, Controller c) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          fullscreenDialog: true,
          builder: (_) => SendingPage(controller: c),
        ),
      );

  @override
  State<SendingPage> createState() => _SendingPageState();
}

class _SendingPageState extends State<SendingPage> {
  Controller get c => widget.controller;
  late final PictureData? _picture = c.sendingPicture.value;

  @override
  void initState() {
    super.initState();
    c.sendingPicture.addListener(_onEnd);
  }

  @override
  void dispose() {
    c.sendingPicture.removeListener(_onEnd);
    super.dispose();
  }

  void _onEnd() {
    if (!mounted || c.sendingPicture.value != null) return;
    final route = ModalRoute.of(context);
    if (route != null && route.isActive) {
      Navigator.of(context).removeRoute(route);
    }
  }

  @override
  Widget build(BuildContext context) => LookBackground(
    child: Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        leading: IconButton(
          key: const Key('minimize sending'),
          tooltip: 'Continue sending in the background',
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.keyboard_arrow_down),
        ),
        title: Text('Sending ${c.mode?.name ?? ''}'),
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: Listenable.merge([c, c.live]),
          builder: (context, _) => Column(
            children: [
              Expanded(
                child: _picture == null ? const SizedBox() : _image(_picture),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: LinearProgressIndicator(value: c.status.txPercent / 100),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Row(
                  children: [
                    Expanded(child: Text(_progress(c))),
                    StopButton(controller: c),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _image(PictureData picture) => InteractiveViewer(
    maxScale: 6,
    child: Center(
      child: AspectRatio(
        aspectRatio: picture.width / picture.height,
        child: CustomPaint(
          foregroundPainter: c.status.txScan >= 0
              ? ScanLinePainter(c.status.txScan)
              : null,
          child: PixelView(
            rgba: picture.rgba,
            width: picture.width,
            height: picture.height,
          ),
        ),
      ),
    ),
  );
}

/// Stands on every tab while a picture is on the air.
class SendingBar extends StatelessWidget {
  const SendingBar({super.key, required this.controller});
  final Controller controller;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: controller.sendingPicture,
    builder: (context, picture, _) => picture == null
        ? const SizedBox()
        : Material(
            color: Theme.of(context).colorScheme.surfaceContainerHigh,
            child: InkWell(
              key: const Key('sending bar'),
              onTap: () => SendingPage.open(context, controller),
              child: ListenableBuilder(
                listenable: Listenable.merge([controller, controller.live]),
                builder: (context, _) => Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    LinearProgressIndicator(
                      value: controller.status.txPercent / 100,
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
                      child: Row(
                        spacing: 12,
                        children: [
                          SizedBox(
                            width: 40,
                            height: 40,
                            child: PixelView(
                              rgba: picture.rgba,
                              width: picture.width,
                              height: picture.height,
                              fit: BoxFit.contain,
                            ),
                          ),
                          Expanded(
                            child: Text('Sending ${_progress(controller)}'),
                          ),
                          const Icon(Icons.open_in_full, size: 18),
                          StopButton(controller: controller),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
  );
}

class StopButton extends StatelessWidget {
  const StopButton({super.key, required this.controller});
  final Controller controller;

  @override
  Widget build(BuildContext context) => FilledButton.icon(
    key: const Key('stop sending'),
    style: FilledButton.styleFrom(
      backgroundColor: Theme.of(context).colorScheme.error,
      foregroundColor: Theme.of(context).colorScheme.onError,
    ),
    onPressed: controller.stopTransmitting,
    icon: const Icon(Icons.stop),
    label: const Text('Stop'),
  );
}
