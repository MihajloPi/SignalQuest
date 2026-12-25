// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

/// Colors of the waterfall, and the sheet to choose them.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'controller.dart';

/// A color map: from no signal to the strongest one.
class WaterfallColors {
  const WaterfallColors(this.id, this.name, this.author, this.colors);

  /// Reads a color map file of SDR++.
  factory WaterfallColors.parse(String id, String json) {
    final map = jsonDecode(json) as Map<String, Object?>;
    return WaterfallColors(
      id,
      map['name']! as String,
      map['author'] as String?,
      [
        for (final color in map['map']! as List<Object?>)
          Color(
            0xff000000 | int.parse((color! as String).substring(1), radix: 16),
          ),
      ],
    );
  }

  /// The color map of a new installation: Classic, by Youssef Touil.
  static const defaultId = 'classic';

  /// The only color map that is not in a file.
  static const signalQuest = WaterfallColors('', 'SignalQuest', null, [
    Color(0xff000018),
    Color(0xff00206e),
    Color(0xff0082be),
    Color(0xfff0dc3c),
    Color(0xffff5a14),
    Color(0xffffffff),
  ]);

  /// The files in assets/waterfall/, which come from SDR++ unchanged.
  static const files = [
    'classic',
    'classic_green',
    'electric',
    'gqrx',
    'greyscale',
    'inferno',
    'magma',
    'plasma',
    'smoke',
    'temper_colors',
    'turbo',
    'viridis',
    'vivid',
    'websdr',
  ];

  static Future<WaterfallColors> load(String id) async => files.contains(id)
      ? WaterfallColors.parse(
          id,
          await rootBundle.loadString('assets/waterfall/$id.json'),
        )
      : signalQuest;

  final String id, name;
  final String? author;
  final List<Color> colors;

  String get credit => author == null ? '' : '$author, from SDR++';

  /// 256 evenly spaced colors as red, green and blue bytes.
  Uint8List get palette {
    final bytes = Uint8List(256 * 3);
    for (var i = 0; i < 256; i++) {
      final at = i / 255 * (colors.length - 1);
      final low = at.floor().clamp(0, colors.length - 2);
      final color = Color.lerp(colors[low], colors[low + 1], at - low)!;
      bytes
        ..[3 * i] = (255 * color.r).round()
        ..[3 * i + 1] = (255 * color.g).round()
        ..[3 * i + 2] = (255 * color.b).round();
    }
    return bytes;
  }
}

class WaterfallColorsPreview extends StatelessWidget {
  const WaterfallColorsPreview(this.colors, {super.key});
  final WaterfallColors colors;

  @override
  Widget build(BuildContext context) => Container(
    width: 96,
    height: 28,
    decoration: BoxDecoration(
      gradient: LinearGradient(colors: colors.colors),
      border: Border.all(color: Theme.of(context).colorScheme.outline),
      borderRadius: BorderRadius.circular(4),
    ),
  );
}

Future<void> chooseWaterfallColors(BuildContext context, Controller c) async {
  final all = [
    WaterfallColors.signalQuest,
    ...await Future.wait(WaterfallColors.files.map(WaterfallColors.load)),
  ];
  if (!context.mounted) return;
  final chosen = await showModalBottomSheet<WaterfallColors>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.7,
      ),
      child: ListView(
        shrinkWrap: true,
        children: [
          for (final colors in all)
            ListTile(
              key: Key('waterfall ${colors.id}'),
              title: Text(colors.name),
              subtitle: colors.author == null ? null : Text(colors.credit),
              trailing: WaterfallColorsPreview(colors),
              selected: colors.id == c.waterfallColors.value.id,
              onTap: () => Navigator.pop(context, colors),
            ),
        ],
      ),
    ),
  );
  if (chosen != null) c.setWaterfallColors(chosen);
}
