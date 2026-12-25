// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:signalquest/file_preview.dart';
import 'package:signalquest/file_transfer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Uint8List _read(String name) => File('test/data/$name').readAsBytesSync();

void main() {
  for (final name in ['fractal.png', 'fractal.jpg']) {
    testWidgets('draws the beginning of $name', (tester) async {
      await tester.runAsync(() async {
        final bytes = _read(name);
        Future<ByteData> pixels(ui.Image image) async =>
            (await image.toByteData())!;
        final whole = await pixels((await decodePartialPicture(bytes))!);
        for (final part in [0.3, 0.6, 0.9]) {
          final length = (bytes.length * part).round();
          final image = await decodePartialPicture(
            Uint8List.sublistView(bytes, 0, length),
          );
          expect(image, isNotNull, reason: '$part');
          expect((image!.width, image.height), (200, 150));
          // The rows that must have arrived are the same.
          final some = await pixels(image);
          final rows = (150 * part * 0.4).floor();
          expect(
            some.buffer.asUint8List(0, rows * 800),
            whole.buffer.asUint8List(0, rows * 800),
            reason: '$part',
          );
        }
        expect(await decodePartialPicture(bytes.sublist(0, 20)), isNull);
      });
    });
  }

  testWidgets('shows the whole progressive picture early', (tester) async {
    await tester.runAsync(() async {
      final bytes = _read('progressive.jpg');
      final whole = await decodePartialPicture(bytes);
      final part = await decodePartialPicture(
        bytes.sublist(0, bytes.length * 4 ~/ 10),
      );
      expect((part!.width, part.height), (whole!.width, whole.height));
      final a = (await whole.toByteData())!.buffer.asUint8List();
      final b = (await part.toByteData())!.buffer.asUint8List();
      // Also the last rows are already there.
      final start = a.length * 9 ~/ 10;
      var difference = 0;
      for (var i = start; i < a.length; i++) {
        difference += (a[i] - b[i]).abs();
      }
      expect(difference / (a.length - start), lessThan(12));
    });
  });

  test('refuses huge and damaged pictures', () {
    final bytes = Uint8List.fromList(_read('fractal.png'));
    ByteData.sublistView(bytes).setUint32(16, 0x7fffffff);
    expect(completePicture(bytes), isNull);
    expect(completePicture(Uint8List.fromList([1, 2, 3])), isNull);
  });

  testWidgets('switches between base64 and preview', (tester) async {
    final receiver = FileReceiver()..add('de YT1GS file note.txt\n');
    Future<void> show() => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: IncomingFileView(file: receiver.incoming!)),
      ),
    );
    await show();
    expect(find.text('note.txt'), findsOne);
    expect(find.textContaining('from YT1GS'), findsOne);

    const message = 'Dobar dan from Nis, this is a test of the file preview.';
    final text = encodeFile(
      'note.txt',
      Uint8List.fromList(message.codeUnits),
      redundancy: 1,
    );
    receiver.add(text);
    await show();
    // The content of a known type is shown without asking.
    expect(find.text(message), findsOne);
    await tester.tap(find.text('Base64'));
    await tester.pump();
    expect(find.textContaining(text.split('\n')[1]), findsOne);
    expect(find.text(message), findsNothing);
    await tester.tap(find.text('Preview'));
    await tester.pump();
    expect(find.text(message), findsOne);
  });
}
