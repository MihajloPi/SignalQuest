// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import 'controller.dart';
import 'look.dart';
import 'picture_gallery.dart';
import 'text_store.dart';

/// The texts of contacts, and the received and sent radiograms.
class TextsPage extends StatelessWidget {
  const TextsPage({super.key, required this.controller});
  final Controller controller;

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 3,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Text'),
        bottom: const TabBar(
          tabs: [
            Tab(text: 'Contacts'),
            Tab(text: 'Received'),
            Tab(text: 'Sent'),
          ],
        ),
      ),
      body: ListenableBuilder(
        listenable: controller.texts,
        builder: (context, _) => TabBarView(
          children: [
            _list(
              context,
              TextGroup.contact,
              'The text of a contact is saved when you log it.',
            ),
            _list(
              context,
              TextGroup.received,
              'Radiograms from SignalQuest are saved by themselves. Save keeps '
              'any other text on the Radio tab.',
            ),
            _list(
              context,
              TextGroup.sent,
              'Radiograms that you send are saved here.',
            ),
          ],
        ),
      ),
    ),
  );

  Widget _list(BuildContext context, TextGroup group, String hint) {
    final records = controller.texts.list(group);
    if (records.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(hint, textAlign: TextAlign.center),
        ),
      );
    }
    return ListView.builder(
      itemCount: records.length,
      itemBuilder: (context, i) {
        final r = records[i];
        return ListTile(
          leading: Icon(
            r.parts.any((p) => p.isPicture)
                ? Icons.art_track
                : Icons.notes_outlined,
          ),
          title: Text(r.title),
          subtitle: Text(
            '${r.description}\n${r.plainText.replaceAll(RegExp(r'\s+'), ' ')}',
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => _TextViewer(controller: controller, record: r),
            ),
          ),
        );
      },
    );
  }
}

class _TextViewer extends StatelessWidget {
  const _TextViewer({required this.controller, required this.record});
  final Controller controller;
  final TextRecord record;

  Future<void> _delete(BuildContext context) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this text?'),
        content: const Text('Its pictures and the logbook are not deleted.'),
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
    if (yes != true || !context.mounted) return;
    controller.texts.delete(record);
    Navigator.pop(context);
  }

  void _share() => controller.platform.shareFile(
    'SignalQuest_${record.name.split('.').first}.txt',
    utf8.encode(
      '${record.title}, ${record.description}\n\n${record.plainText}\n',
    ),
    type: 'text/plain',
  );

  Widget _picture(BuildContext context, TextPart part) {
    final picture = controller.pictures
        .list(sent: part.sent)
        .where((p) => p.name == part.text)
        .firstOrNull;
    if (picture == null) return const Text('[deleted picture]');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: InkWell(
        onTap: () => showPicture(context, controller, picture),
        child: Image.file(
          picture.file,
          height: 280,
          errorBuilder: (_, _, _) => const Text('[damaged picture]'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(record.title),
      actions: [
        IconButton(
          tooltip: 'Share as text',
          onPressed: _share,
          icon: const Icon(Icons.share_outlined),
        ),
        IconButton(
          tooltip: 'Delete',
          onPressed: () => _delete(context),
          icon: const Icon(Icons.delete_outline),
        ),
      ],
    ),
    body: SelectionArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            record.description,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          for (final p in record.parts)
            if (p.isPicture)
              Align(
                alignment: Alignment.centerLeft,
                child: _picture(context, p),
              )
            else
              Text(
                p.text,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 15,
                  color: p.sent
                      ? Theme.of(context).colorScheme.error
                      : receivedColor(context),
                ),
              ),
        ],
      ),
    ),
  );
}
