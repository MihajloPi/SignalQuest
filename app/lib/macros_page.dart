// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import 'package:material_ui/material_ui.dart';

import 'ascii.dart';
import 'controller.dart';
import 'macros.dart';
import 'station.dart';

class MacrosPage extends StatelessWidget {
  const MacrosPage({super.key, required this.controller});
  final Controller controller;

  static Future<void> edit(BuildContext context, Controller c, int? index) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => _MacroEditor(controller: c, index: index),
        ),
      );

  Future<void> _reset(BuildContext context) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Replace all macros with the original ones?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Replace'),
          ),
        ],
      ),
    );
    if (yes == true) controller.setMacros([...defaultMacros]);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) => Scaffold(
      appBar: AppBar(
        title: const Text('Macros'),
        actions: [
          TextButton(
            onPressed: () => _reset(context),
            child: const Text('Reset'),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => edit(context, controller, null),
        icon: const Icon(Icons.add),
        label: const Text('New macro'),
      ),
      body: ReorderableListView(
        padding: const EdgeInsets.only(bottom: 88),
        onReorderItem: (from, to) {
          final list = [...controller.macros];
          list.insert(to, list.removeAt(from));
          controller.setMacros(list);
        },
        children: [
          for (final (i, m) in controller.macros.indexed)
            ListTile(
              key: ValueKey('$i ${m.name}'),
              title: Text(m.name),
              subtitle: Text(
                m.text.trim().replaceAll('\n', ' ⏎ '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: const Icon(Icons.drag_handle),
              onTap: () => edit(context, controller, i),
            ),
        ],
      ),
    ),
  );
}

class _MacroEditor extends StatefulWidget {
  const _MacroEditor({required this.controller, required this.index});
  final Controller controller;
  final int? index;

  @override
  State<_MacroEditor> createState() => _MacroEditorState();
}

class _MacroEditorState extends State<_MacroEditor> {
  late final Macro _old = widget.index == null
      ? const Macro('', '')
      : widget.controller.macros[widget.index!];
  late final _name = TextEditingController(text: _old.name);
  late final _text = TextEditingController(text: _old.text);

  @override
  void dispose() {
    _name.dispose();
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

  void _finish(Macro? m) {
    final list = [...widget.controller.macros];
    if (widget.index case final i?) {
      list.removeAt(i);
      if (m != null) list.insert(i, m);
    } else if (m != null) {
      list.add(m);
    }
    widget.controller.setMacros(list);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.index == null ? 'New macro' : 'Edit macro'),
      actions: [
        if (widget.index != null)
          IconButton(
            tooltip: 'Delete',
            onPressed: () => _finish(null),
            icon: const Icon(Icons.delete_outline),
          ),
        Padding(
          padding: const EdgeInsets.only(right: 12),
          child: ListenableBuilder(
            listenable: Listenable.merge([_name, _text]),
            builder: (_, _) => FilledButton(
              onPressed: _name.text.trim().isEmpty || _text.text.trim().isEmpty
                  ? null
                  : () => _finish(Macro(_name.text.trim(), _text.text)),
              child: const Text('Save'),
            ),
          ),
        ),
      ],
    ),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        TextField(
          controller: _name,
          decoration: const InputDecoration(
            labelText: 'Button name',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          key: const Key('macro text'),
          controller: _text,
          inputFormatters: const [AsciiFormatter()],
          minLines: 6,
          maxLines: 12,
          autocorrect: false,
          style: const TextStyle(fontFamily: 'monospace'),
          decoration: const InputDecoration(
            labelText: 'Text to send',
            border: OutlineInputBorder(),
          ),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Text(
            'Tap to insert. A line with a station detail that you have not '
            'filled in is left out.',
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final f in stationFields)
              ActionChip(label: Text(f.label), onPressed: () => _insert(f.tag)),
            for (final e in contactTags.entries)
              ActionChip(label: Text(e.value), onPressed: () => _insert(e.key)),
          ],
        ),
      ],
    ),
  );
}
