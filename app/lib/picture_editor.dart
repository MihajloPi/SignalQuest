// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'ascii.dart';
import 'contact_fields.dart';
import 'controller.dart';
import 'macros.dart';
import 'picture_composer.dart';
import 'picture_gallery.dart';
import 'station.dart';

/// Draws a composition, with a frame around the text at [selected].
class CompositionPainter extends CustomPainter {
  CompositionPainter(
    this.composer,
    this.texts, {
    this.selected,
    this.insetSelected = false,
  }) : _revision = composer.revision,
       _labels = [for (final t in texts) t.text].join('\u0000');

  final PictureComposer composer;
  final List<ResolvedText> texts;
  final int? selected;

  /// Draws the frame around the small picture instead.
  final bool insetSelected;
  final int _revision;
  final String _labels;

  @override
  void paint(Canvas canvas, Size size) {
    composer.paint(canvas, size, texts);
    final index = selected;
    final Rect? frame;
    if (insetSelected) {
      frame = composer.insetRect(size);
    } else if (index != null && index < texts.length) {
      final t = texts[index];
      frame = PictureComposer.textRect(size, t.source, t.text);
    } else {
      frame = null;
    }
    if (frame == null) return;
    canvas.drawRect(
      frame.inflate(4),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Colors.tealAccent,
    );
  }

  @override
  bool shouldRepaint(CompositionPainter old) =>
      old._revision != _revision ||
      old._labels != _labels ||
      old.insetSelected != insetSelected ||
      old.selected != selected;
}

const _colors = [
  0xffffffff,
  0xff000000,
  0xffffeb3b,
  0xffff9100,
  0xffff1744,
  0xffff80ab,
  0xff69f0ae,
  0xff40c4ff,
  0xff1a237e,
];

/// Changes the picture to send: the photo with fingers, and the texts on it.
class PictureEditor extends StatefulWidget {
  const PictureEditor({super.key, required this.controller});
  final Controller controller;

  @override
  State<PictureEditor> createState() => _PictureEditorState();
}

class _PictureEditorState extends State<PictureEditor> {
  Controller get c => widget.controller;
  PictureComposer get composer => c.composer;

  int? _selected;

  /// The shape of the picture.
  Size _canvas = const Size(320, 240);

  /// The small picture is selected instead of a text.
  bool _insetSelected = false;
  Offset _startInset = Offset.zero;
  double _startInsetWidth = 0;

  /// The text or the photo at the start of a gesture.
  PictureText? _startText;
  double _startZoom = 1;
  Offset _moved = Offset.zero;
  Offset _startPan = Offset.zero;

  /// A missing value is shown by its tag, so that the text can be moved.
  List<ResolvedText> _texts() => [
    for (final t in PictureComposer.resolve(c, composer.texts))
      ResolvedText(t.source, t.label, t.missing),
  ];

  int? _textAt(Offset point, Size size) {
    final texts = _texts();
    for (var i = texts.length - 1; i >= 0; i--) {
      final rect = PictureComposer.textRect(
        size,
        texts[i].source,
        texts[i].text,
      );
      if (rect.inflate(10).contains(point)) return i;
    }
    return null;
  }

  void _select(Offset point, Size size) => setState(() {
    _selected = _textAt(point, size);
    _insetSelected =
        _selected == null &&
        (composer.insetRect(size)?.contains(point) ?? false);
  });

  void _start(ScaleStartDetails d, Size size) {
    _select(d.localFocalPoint, size);
    if (composer.insetRect(size) case final rect? when _insetSelected) {
      // It may have been moved inside the picture.
      _startInset = Offset(
        rect.center.dx / size.width,
        rect.center.dy / size.height,
      );
      _startInsetWidth = rect.width / size.width;
    }
    final index = _selected;
    _startText = index == null ? null : composer.texts[index];
    _startZoom = composer.zoom;
    _startPan = composer.pan;
    _moved = Offset.zero;
  }

  void _update(ScaleUpdateDetails d, Size size) {
    _moved += Offset(
      d.focalPointDelta.dx / size.width,
      d.focalPointDelta.dy / size.height,
    );
    if (_insetSelected) {
      composer.update(() {
        final centre = _startInset + _moved;
        composer
          ..insetCentre = Offset(
            centre.dx.clamp(0.0, 1.0),
            centre.dy.clamp(0.0, 1.0),
          )
          ..insetWidth = (_startInsetWidth * d.scale).clamp(
            PictureComposer.minInset,
            PictureComposer.maxInset,
          );
      });
      return;
    }
    final text = _startText, index = _selected;
    if (text == null || index == null) {
      composer.place(_startZoom * d.scale, _startPan + _moved, size);
      return;
    }
    composer.setText(
      index,
      text.copyWith(
        x: (text.x + _moved.dx).clamp(0.0, 1.0),
        y: (text.y + _moved.dy).clamp(0.0, 1.0),
        size: (text.size * d.scale).clamp(
          PictureText.minSize,
          PictureText.maxSize,
        ),
      ),
    );
  }

  Future<void> _addText() async {
    final text = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (label, text) in const [
              ('My callsign', '<MYCALL>'),
              ('Their callsign', '<CALL>'),
              ('RST report', 'UR <RST>'),
              ('My QTH', '<MYQTH>'),
              ('My locator', '<MYLOC>'),
              ('My own text…', ''),
            ])
              ListTile(
                title: Text(label),
                onTap: () => Navigator.pop(context, text),
              ),
          ],
        ),
      ),
    );
    if (text == null || !mounted) return;
    final wanted = text.isEmpty ? await _askText('') : text;
    if (wanted == null || !mounted) return;
    composer.addText(PictureText(wanted));
    setState(() {
      _selected = composer.texts.length - 1;
      _insetSelected = false;
    });
  }

  static void _tell(String text) => messengerKey.currentState
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _choosePhoto() async {
    try {
      final bytes = await c.platform.pickPicture();
      if (bytes != null) await composer.load(bytes);
    } on PlatformException catch (e) {
      _tell(e.message ?? 'This picture cannot be read');
    } on Exception {
      _tell('This picture cannot be read');
    }
  }

  Future<void> _addInset() async {
    final record = await chooseReceivedPicture(context, c);
    if (record == null || !mounted) return;
    if (await useAsInset(c, record) && mounted) {
      setState(() {
        _selected = null;
        _insetSelected = true;
      });
    }
  }

  Future<String?> _askText(String text) => Navigator.of(context).push(
    MaterialPageRoute<String>(
      fullscreenDialog: true,
      builder: (_) => _TextPage(text: text),
    ),
  );

  Future<void> _editText(int index) async {
    final text = await _askText(composer.texts[index].text);
    if (text == null || index >= composer.texts.length) return;
    composer.setText(index, composer.texts[index].copyWith(text: text));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Edit picture'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Done'),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: composer,
          builder: (context, _) {
            // A layout can have fewer texts.
            if ((_selected ?? 0) >= composer.texts.length) _selected = null;
            if (composer.inset == null) _insetSelected = false;
            final picture = c.pictureSize ?? (width: 320, height: 240);
            _canvas = Size(picture.width.toDouble(), picture.height.toDouble());
            return Column(
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(
                    // The keyboard needs room as well.
                    maxHeight: MediaQuery.viewInsetsOf(context).bottom > 0
                        ? 180
                        : 420,
                  ),
                  child: AspectRatio(
                    aspectRatio: picture.width / picture.height,
                    child: LayoutBuilder(
                      builder: (_, box) => GestureDetector(
                        key: const Key('canvas'),
                        onTapUp: (d) => _select(d.localPosition, box.biggest),
                        onScaleStart: (d) => _start(d, box.biggest),
                        onScaleUpdate: (d) => _update(d, box.biggest),
                        child: CustomPaint(
                          size: box.biggest,
                          painter: CompositionPainter(
                            composer,
                            _texts(),
                            selected: _selected,
                            insetSelected: _insetSelected,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                    children: [
                      ContactFields(controller: c),
                      const SizedBox(height: 8),
                      _tools(),
                      if (_selected case final index?)
                        ..._textTools(index)
                      else if (_insetSelected)
                        ..._insetTools()
                      else if (composer.photo != null)
                        ..._photoTools()
                      else
                        _palette(
                          'Background',
                          composer.background,
                          (color) => composer.update(
                            () => composer.background = color,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _tools() => Wrap(
    spacing: 8,
    runSpacing: 4,
    children: [
      FilledButton.tonalIcon(
        onPressed: _addText,
        icon: const Icon(Icons.title),
        label: const Text('Add text'),
      ),
      FilledButton.tonalIcon(
        onPressed: () => showLayouts(context, c),
        icon: const Icon(Icons.dashboard_customize_outlined),
        label: const Text('Layouts'),
      ),
      FilledButton.tonalIcon(
        onPressed: _choosePhoto,
        icon: const Icon(Icons.photo_library_outlined),
        label: const Text('Photo'),
      ),
      FilledButton.tonalIcon(
        key: const Key('inset'),
        onPressed: _addInset,
        icon: const Icon(Icons.picture_in_picture_alt),
        label: const Text('Received picture'),
      ),
      if (composer.photo != null) ...[
        IconButton(
          tooltip: 'Turn',
          onPressed: () => composer.turn(),
          icon: const Icon(Icons.rotate_90_degrees_cw_outlined),
        ),
        IconButton(
          tooltip: 'Mirror',
          onPressed: () =>
              composer.update(() => composer.mirrored = !composer.mirrored),
          icon: const Icon(Icons.flip),
        ),
        IconButton(
          tooltip: 'Undo all changes of the photo',
          onPressed: composer.resetPhoto,
          icon: const Icon(Icons.restart_alt),
        ),
      ],
    ],
  );

  static const _corners = [
    ('Top left', Offset.zero, Icons.north_west),
    ('Top right', Offset(1, 0), Icons.north_east),
    ('Bottom left', Offset(0, 1), Icons.south_west),
    ('Bottom right', Offset(1, 1), Icons.south_east),
  ];

  List<Widget> _insetTools() => [
    Row(
      children: [
        const SizedBox(width: 100, child: Text('Corner')),
        for (final (label, corner, icon) in _corners)
          IconButton(
            tooltip: label,
            isSelected: composer.insetCentre == corner,
            onPressed: () =>
                composer.update(() => composer.insetCentre = corner),
            icon: Icon(icon),
          ),
        const Spacer(),
        IconButton(
          tooltip: 'Remove the received picture',
          onPressed: composer.removeInset,
          icon: const Icon(Icons.delete_outline),
        ),
      ],
    ),
    Row(
      children: [
        const SizedBox(width: 100, child: Text('Size')),
        Expanded(
          child: Slider(
            key: const Key('inset size'),
            value: composer.insetWidth,
            min: PictureComposer.minInset,
            max: PictureComposer.maxInset,
            onChanged: (v) => composer.update(() => composer.insetWidth = v),
          ),
        ),
      ],
    ),
    const Text('You can also move it with one finger and zoom it with two.'),
  ];

  List<Widget> _photoTools() => [
    const Padding(
      padding: EdgeInsets.symmetric(vertical: 8),
      child: Text(
        'Move the photo with one finger and resize it with two. Tap a text to '
        'change it.',
      ),
    ),
    Align(
      alignment: Alignment.centerLeft,
      child: SegmentedButton<PhotoFit>(
        showSelectedIcon: false,
        segments: [
          for (final fit in PhotoFit.values)
            ButtonSegment(value: fit, label: Text(fit.label)),
        ],
        selected: {composer.fit},
        onSelectionChanged: (s) => composer.setFit(s.single),
      ),
    ),
    _sizeSlider(
      'Size',
      composer.zoom,
      PictureComposer.minZoom,
      PictureComposer.maxZoom,
      (v) => composer.place(v, composer.pan, _canvas),
    ),
    _sizeSlider(
      'Width',
      composer.widen,
      1 / PictureComposer.maxWiden,
      PictureComposer.maxWiden,
      (v) {
        composer
          ..widen = v
          ..place(composer.zoom, composer.pan, _canvas);
      },
    ),
    _slider('Brightness', composer.brightness, (v) => composer.brightness = v),
    _slider('Contrast', composer.contrast, (v) => composer.contrast = v),
    _slider('Colour', composer.saturation, (v) => composer.saturation = v),
  ];

  /// A factor. 1 is reached exactly.
  Widget _sizeSlider(
    String label,
    double value,
    double min,
    double max,
    void Function(double) set,
  ) => Row(
    children: [
      SizedBox(width: 100, child: Text(label)),
      Expanded(
        child: Slider(
          key: Key(label),
          value: math.log(value.clamp(min, max)),
          min: math.log(min),
          max: math.log(max),
          onChanged: (v) => set(v.abs() < 0.05 ? 1 : math.exp(v)),
        ),
      ),
      SizedBox(
        width: 48,
        child: Text('${(100 * value).round()}%', textAlign: TextAlign.end),
      ),
    ],
  );

  Widget _slider(String label, double value, void Function(double) set) => Row(
    children: [
      SizedBox(width: 100, child: Text(label)),
      Expanded(
        child: Slider(
          key: Key(label),
          value: value,
          min: -1,
          // Snaps to the middle, which changes nothing.
          onChanged: (v) => composer.update(() => set(v.abs() < 0.05 ? 0 : v)),
        ),
      ),
    ],
  );

  List<Widget> _textTools(int index) {
    final t = composer.texts[index];
    return [
      Row(
        children: [
          Expanded(
            child: Text(
              t.text.replaceAll('\n', ' '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          IconButton(
            tooltip: 'Change the text',
            onPressed: () => _editText(index),
            icon: const Icon(Icons.edit_outlined),
          ),
          IconButton(
            tooltip: 'Remove the text',
            onPressed: () {
              setState(() => _selected = null);
              composer.removeText(index);
            },
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      ),
      Row(
        children: [
          const SizedBox(width: 100, child: Text('Size')),
          Expanded(
            child: Slider(
              key: const Key('Size'),
              value: t.size,
              min: PictureText.minSize,
              max: PictureText.maxSize,
              onChanged: (v) => composer.setText(index, t.copyWith(size: v)),
            ),
          ),
        ],
      ),
      _palette(
        'Text colour',
        t.color,
        (color) => composer.setText(index, t.copyWith(color: color)),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Dark box behind the text'),
        value: t.boxed,
        onChanged: (on) => composer.setText(index, t.copyWith(boxed: on)),
      ),
    ];
  }

  Widget _palette(String label, int current, void Function(int) set) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Wrap(
      spacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SizedBox(width: 100, child: Text(label)),
        for (final (i, color) in _colors.indexed)
          IconButton(
            tooltip: '$label ${i + 1}',
            visualDensity: VisualDensity.compact,
            onPressed: () => set(color),
            icon: DecoratedBox(
              decoration: BoxDecoration(
                color: Color(color),
                shape: BoxShape.circle,
                border: Border.all(
                  color: color == current
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).colorScheme.outlineVariant,
                  width: color == current ? 4 : 1,
                ),
              ),
              child: const SizedBox.square(dimension: 30),
            ),
          ),
      ],
    ),
  );
}

/// Asks for a text that may contain tags.
class _TextPage extends StatefulWidget {
  const _TextPage({required this.text});
  final String text;

  @override
  State<_TextPage> createState() => _TextPageState();
}

class _TextPageState extends State<_TextPage> {
  late final _text = TextEditingController(text: widget.text);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _insert(String tag) {
    final s = _text.selection;
    final start = s.isValid ? s.start : _text.text.length;
    final end = s.isValid ? s.end : _text.text.length;
    _text.value = TextEditingValue(
      text: _text.text.replaceRange(start, end, tag),
      selection: TextSelection.collapsed(offset: start + tag.length),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Text on the picture'),
      actions: [
        Padding(
          padding: const EdgeInsets.only(right: 12),
          child: ListenableBuilder(
            listenable: _text,
            builder: (_, _) => FilledButton(
              onPressed: _text.text.trim().isEmpty
                  ? null
                  : () => Navigator.pop(context, _text.text.trim()),
              child: const Text('OK'),
            ),
          ),
        ),
      ],
    ),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        TextField(
          key: const Key('picture text'),
          controller: _text,
          autofocus: true,
          autocorrect: false,
          inputFormatters: const [AsciiFormatter()],
          minLines: 1,
          maxLines: 4,
          decoration: const InputDecoration(border: OutlineInputBorder()),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Text(
            'Tap to insert a value that is filled in for every contact.',
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final f in stationFields)
              ActionChip(label: Text(f.label), onPressed: () => _insert(f.tag)),
            for (final e in contactTags.entries)
              if (e.key != weatherTag)
                ActionChip(
                  label: Text(e.value),
                  onPressed: () => _insert(e.key),
                ),
          ],
        ),
      ],
    ),
  );
}

/// Lets the user lay a layout over the picture, and keep the current texts as
/// one.
Future<void> showLayouts(BuildContext context, Controller c) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _Layouts(controller: c),
    );

class _Layouts extends StatelessWidget {
  const _Layouts({required this.controller});
  final Controller controller;

  Future<void> _save(BuildContext context) async {
    final composer = controller.composer;
    final field = TextEditingController(text: composer.layoutName);
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Save the texts as a layout'),
        content: TextField(
          key: const Key('layout name'),
          controller: field,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Name',
            helperText: 'A layout with the same name is replaced.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, field.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (name != null && name.isNotEmpty) composer.saveLayout(name);
  }

  void _delete(PictureLayout layout) {
    final composer = controller.composer;
    final index = composer.layouts.indexOf(layout);
    composer.deleteLayout(layout);
    messengerKey.currentState
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Layout ${layout.name} deleted'),
          persist: false,
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () => composer.insertLayout(index, layout),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final composer = controller.composer;
    final size = controller.pictureSize ?? (width: 320, height: 240);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.7,
        ),
        child: ListenableBuilder(
          listenable: composer,
          builder: (context, _) => ListView(
            shrinkWrap: true,
            children: [
              for (final layout in composer.layouts)
                ListTile(
                  selected: layout.name == composer.layoutName,
                  leading: SizedBox(
                    height: 54,
                    child: AspectRatio(
                      aspectRatio: size.width / size.height,
                      child: CustomPaint(
                        painter: CompositionPainter(composer, [
                          for (final t in PictureComposer.resolve(
                            controller,
                            layout.texts,
                          ))
                            ResolvedText(t.source, t.label, t.missing),
                        ]),
                      ),
                    ),
                  ),
                  title: Text(layout.name),
                  onTap: () {
                    composer.useLayout(layout);
                    Navigator.pop(context);
                  },
                  trailing: IconButton(
                    tooltip: 'Delete ${layout.name}',
                    onPressed: () => _delete(layout),
                    icon: const Icon(Icons.delete_outline),
                  ),
                ),
              ListTile(
                leading: const Icon(Icons.layers_clear_outlined),
                title: const Text('No texts'),
                onTap: () {
                  composer.useLayout(const PictureLayout('', []));
                  Navigator.pop(context);
                },
              ),
              ListTile(
                leading: const Icon(Icons.save_outlined),
                title: const Text('Save the current texts as a layout'),
                enabled: composer.texts.isNotEmpty,
                onTap: () => _save(context),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
