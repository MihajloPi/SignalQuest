// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'ascii.dart';
import 'controller.dart';
import 'picture_store.dart';
import 'radiogram_page.dart';

/// Small versions of the received or the sent pictures, in one row.
class PictureStrip extends StatelessWidget {
  const PictureStrip({super.key, required this.controller, required this.sent});
  final Controller controller;
  final bool sent;

  static const height = 60.0;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller.pictures,
    builder: (context, _) {
      final records = controller.pictures.list(sent: sent);
      if (records.isEmpty) return const SizedBox();
      return SizedBox(
        height: height,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          itemCount: records.length + 1,
          separatorBuilder: (_, _) => const SizedBox(width: 6),
          itemBuilder: (_, i) => i == 0
              ? IconButton(
                  tooltip: 'All pictures',
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          PicturesPage(controller: controller, sent: sent),
                    ),
                  ),
                  icon: const Icon(Icons.photo_library_outlined),
                )
              : _Thumbnail(
                  controller: controller,
                  records: records,
                  index: i - 1,
                  width: height * 1.25,
                ),
        ),
      );
    },
  );
}

/// Opens a saved picture, with what can be done with it.
Future<void> showPicture(
  BuildContext context,
  Controller controller,
  PictureRecord record,
) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) =>
        _Viewer(controller: controller, records: [record], index: 0),
  ),
);

/// Lets the user choose one of the received pictures.
Future<PictureRecord?> chooseReceivedPicture(
  BuildContext context,
  Controller controller,
) => showModalBottomSheet<PictureRecord>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => DraggableScrollableSheet(
    expand: false,
    builder: (_, scroll) => _PictureGrid(
      controller: controller,
      sent: false,
      scroll: scroll,
      onTap: Navigator.pop<PictureRecord>,
    ),
  ),
);

/// Puts [record] small on the picture to send. Returns whether it could.
Future<bool> useAsInset(Controller c, PictureRecord record) async {
  try {
    await c.composer.loadInset(await record.file.readAsBytes());
  } on Exception {
    messengerKey.currentState?.showSnackBar(
      const SnackBar(content: Text('This picture cannot be read')),
    );
    return false;
  }
  // The answer goes to its sender.
  if (record.call.isNotEmpty && c.qso['CALL']!.isEmpty) {
    c.composer.update(() => c.setQso('CALL', record.call));
  }
  return true;
}

class _Thumbnail extends StatelessWidget {
  const _Thumbnail({
    required this.controller,
    required this.records,
    required this.index,
    this.width,
    this.onTap,
  });
  final Controller controller;
  final List<PictureRecord> records;
  final int index;
  final double? width;

  /// Instead of showing the picture.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    label: records[index].description,
    button: true,
    child: InkWell(
      onTap:
          onTap ??
          () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => _Viewer(
                controller: controller,
                records: records,
                index: index,
              ),
            ),
          ),
      child: Image.file(
        records[index].file,
        width: width,
        cacheWidth: 320,
        fit: BoxFit.cover,
        errorBuilder: _broken,
      ),
    ),
  );
}

Widget _broken(BuildContext _, Object _, StackTrace? _) =>
    const Center(child: Icon(Icons.broken_image_outlined));

/// Chooses how an APT picture is shown: receivers cannot always tell.
class AptColorSwitch extends StatelessWidget {
  const AptColorSwitch({
    super.key,
    required this.color,
    required this.onChanged,
  });

  /// Null if it is not known.
  final bool? color;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => SegmentedButton<bool>(
    style: SegmentedButton.styleFrom(
      visualDensity: VisualDensity.compact,
      // It lies on the picture.
      backgroundColor: Theme.of(context).colorScheme.surface,
    ),
    showSelectedIcon: false,
    emptySelectionAllowed: true,
    segments: const [
      ButtonSegment(value: false, label: Text('Regular')),
      ButtonSegment(value: true, label: Text('Colour')),
    ],
    selected: {?color},
    onSelectionChanged: (s) {
      if (s.isNotEmpty) onChanged(s.first);
    },
  );
}

/// All received and sent pictures.
class PicturesPage extends StatelessWidget {
  const PicturesPage({super.key, required this.controller, this.sent = false});
  final Controller controller;
  final bool sent;

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    initialIndex: sent ? 1 : 0,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Pictures'),
        bottom: const TabBar(
          tabs: [
            Tab(text: 'Received'),
            Tab(text: 'Sent'),
          ],
        ),
      ),
      body: ListenableBuilder(
        listenable: controller.pictures,
        builder: (_, _) => TabBarView(
          children: [
            _PictureGrid(controller: controller, sent: false),
            _PictureGrid(controller: controller, sent: true),
          ],
        ),
      ),
    ),
  );
}

class _PictureGrid extends StatelessWidget {
  const _PictureGrid({
    required this.controller,
    required this.sent,
    this.scroll,
    this.onTap,
  });
  final Controller controller;
  final bool sent;
  final ScrollController? scroll;

  /// Instead of showing the picture.
  final void Function(BuildContext, PictureRecord)? onTap;

  @override
  Widget build(BuildContext context) {
    final records = controller.pictures.list(sent: sent);
    if (records.isEmpty) {
      return Center(
        child: Text(sent ? 'Nothing sent yet' : 'Nothing received yet'),
      );
    }
    return GridView.builder(
      controller: scroll,
      padding: const EdgeInsets.all(8),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 220,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: 1.1,
      ),
      itemCount: records.length,
      itemBuilder: (context, i) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _Thumbnail(
              controller: controller,
              records: records,
              index: i,
              onTap: onTap == null ? null : () => onTap!(context, records[i]),
            ),
          ),
          Text(
            records[i].description,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

/// One picture at a time; swipe for the next one.
class _Viewer extends StatefulWidget {
  const _Viewer({
    required this.controller,
    required this.records,
    required this.index,
  });
  final Controller controller;
  final List<PictureRecord> records;
  final int index;

  @override
  State<_Viewer> createState() => _ViewerState();
}

class _ViewerState extends State<_Viewer> {
  late final _pages = PageController(initialPage: widget.index);
  late int _index = widget.index;

  /// The records change when a picture is shown in another way.
  late final _records = [...widget.records];
  PictureRecord get _record => _records[_index];
  bool _rendering = false;

  Future<void> _render({required bool color}) async {
    if (_rendering) return;
    _rendering = true;
    final i = _index;
    try {
      final changed = await widget.controller.renderSaved(
        _records[i],
        color: color,
      );
      if (mounted) setState(() => _records[i] = changed);
    } on Exception {
      messengerKey.currentState?.showSnackBar(
        const SnackBar(content: Text('This picture cannot be read')),
      );
    } finally {
      _rendering = false;
    }
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _reuse() async {
    final c = widget.controller;
    final navigator = Navigator.of(context);
    try {
      await c.composer.load(await _record.file.readAsBytes());
    } on Exception {
      messengerKey.currentState?.showSnackBar(
        const SnackBar(content: Text('This picture cannot be read')),
      );
      return;
    }
    _showComposition(navigator);
  }

  Future<void> _answer() async {
    final navigator = Navigator.of(context);
    if (await useAsInset(widget.controller, _record)) {
      _showComposition(navigator);
    }
  }

  void _showComposition(NavigatorState navigator) {
    final c = widget.controller;
    c.showSentPictures.value = true;
    c.tab.value = 0;
    navigator.popUntil((route) => route.isFirst);
    final String hint;
    if (radiogramModes.contains(c.mode?.name)) {
      hint = 'Open Radiogram and tap Compose to send the picture';
    } else if (c.pictureSize == null) {
      hint = 'Choose an SSTV, KG-STV or APT mode to send the picture';
    } else {
      return;
    }
    messengerKey.currentState?.showSnackBar(SnackBar(content: Text(hint)));
  }

  Future<void> _delete() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this picture?'),
        content: const Text(
          'The copy in the gallery, in Pictures/SignalQuest, is not deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    widget.controller.pictures.delete(_record);
    Navigator.pop(context);
  }

  Future<void> _share(PictureRecord r) async {
    try {
      await widget.controller.platform.shareFile(
        r.name,
        await r.file.readAsBytes(),
        type: 'image/png',
      );
    } on FileSystemException {
      messengerKey.currentState?.showSnackBar(
        const SnackBar(content: Text('This picture cannot be read')),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(_record.sent ? 'Sent' : 'Received'),
      actions: [
        if (!_record.sent)
          IconButton(
            tooltip: 'Answer with this picture in the corner',
            onPressed: _answer,
            icon: const Icon(Icons.reply),
          ),
        IconButton(
          tooltip: 'Edit and send',
          onPressed: _reuse,
          icon: const Icon(Icons.edit_outlined),
        ),
        IconButton(
          tooltip: 'Share',
          onPressed: () => _share(_record),
          icon: const Icon(Icons.share_outlined),
        ),
        IconButton(
          tooltip: 'Delete',
          onPressed: _delete,
          icon: const Icon(Icons.delete_outline),
        ),
      ],
    ),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            child: PageView.builder(
              controller: _pages,
              itemCount: _records.length,
              onPageChanged: (i) => setState(() => _index = i),
              itemBuilder: (_, i) => InteractiveViewer(
                maxScale: 6,
                child: SizedBox.expand(
                  child: Image.file(
                    _records[i].file,
                    fit: BoxFit.contain,
                    errorBuilder: _broken,
                  ),
                ),
              ),
            ),
          ),
          if (_record.channelsFile.existsSync())
            AptColorSwitch(
              onChanged: (color) => _render(color: color),
              color: _record.inColor,
            ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(_record.description, textAlign: TextAlign.center),
          ),
        ],
      ),
    ),
  );
}
