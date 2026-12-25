// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:math';
import 'dart:typed_data';

import 'package:signalquest/file_transfer.dart';
import 'package:signalquest/reed_solomon.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _random(int size, int seed) {
  final random = Random(seed);
  return Uint8List.fromList([
    for (var i = 0; i < size; i++) random.nextInt(256),
  ]);
}

void main() {
  group('Reed-Solomon', () {
    test('has the parity of a known example', () {
      // The QR code example of ISO/IEC 18004, "01234567" in version 1-M.
      expect(
        rsParity([
          0x10, 0x20, 0x0c, 0x56, 0x61, 0x80, 0xec, 0x11, //
          0xec, 0x11, 0xec, 0x11, 0xec, 0x11, 0xec, 0x11,
        ], 10),
        [0xa5, 0x24, 0xd4, 0xc1, 0xed, 0x36, 0xc7, 0x87, 0x2c, 0x55],
      );
    });

    test('corrects every mixture of errors and erasures it can', () {
      final random = Random(1);
      for (var round = 0; round < 3000; round++) {
        final parity = 2 + random.nextInt(30);
        final data = _random(1 + random.nextInt(200), round);
        final good = Uint8List.fromList([...data, ...rsParity(data, parity)]);
        final bad = Uint8List.fromList(good);
        final places = List.generate(good.length, (i) => i)..shuffle(random);
        final erasures = min(random.nextInt(parity + 1), good.length);
        final errors = min((parity - erasures) ~/ 2, good.length - erasures);
        for (final p in places.take(erasures)) {
          bad[p] = random.nextInt(256);
        }
        for (final p in places.skip(erasures).take(errors)) {
          bad[p] ^= 1 + random.nextInt(255);
        }
        expect(
          rsCorrect(bad, parity, places.take(erasures).toList()),
          isTrue,
          reason: 'round $round: $errors errors, $erasures erasures',
        );
        expect(bad, good);
      }
    });
  });

  group('file transfer', () {
    TransferredFile? receive(String text) {
      final receiver = FileReceiver();
      TransferredFile? file;
      // In small pieces, as the modem delivers it.
      for (var i = 0; i < text.length; i += 7) {
        for (final f in receiver.add(
          text.substring(i, min(i + 7, text.length)),
        )) {
          expect(file, isNull, reason: 'delivered twice');
          file = f;
        }
      }
      return file;
    }

    test('returns the same file for all sizes', () {
      for (final size in [0, 1, 28, 29, 30, 500, 7000, maxFileSize]) {
        final bytes = _random(size, size);
        final file = receive(
          'noise ${encodeFile('a b.bin', bytes, redundancy: 0.25)} more',
        );
        expect(file?.name, 'a b.bin', reason: '$size bytes');
        expect(file?.bytes, bytes);
      }
    });

    test('compresses text', () {
      final bytes = Uint8List.fromList(('CQ DE N0CALL ' * 200).codeUnits);
      final text = encodeFile('log.txt', bytes, redundancy: 0.1);
      expect(text.length, lessThan(bytes.length / 2));
      expect(receive(text)?.bytes, bytes);
    });

    test('survives wrong, missing and additional characters', () {
      final bytes = _random(3000, 5);
      final text = encodeFile('x.jpg', bytes, redundancy: 0.5);
      final random = Random(2);
      final damaged = StringBuffer();
      for (final c in text.split('')) {
        final dice = random.nextDouble();
        if (dice < 0.02) {
          damaged.writeCharCode(32 + random.nextInt(95));
        } else if (dice < 0.023) {
          continue;
        } else if (dice < 0.026) {
          damaged.write('$c${c}x');
        } else {
          damaged.write(c);
        }
      }
      expect(receive(damaged.toString())?.bytes, bytes);
    });

    test('survives a fade as long as the redundancy', () {
      final bytes = _random(6000, 6);
      final text = encodeFile('x', bytes, redundancy: 0.5);
      final gap = (text.length * 0.3).round();
      for (final start in [0, 3000, text.length - gap]) {
        expect(
          receive(text.replaceRange(start, start + gap, ''))?.bytes,
          bytes,
          reason: 'gap at $start',
        );
      }
    });

    test('a second try completes the first one', () {
      final bytes = _random(3000, 7);
      final text = encodeFile('x', bytes, redundancy: 0.1);
      final half = text.length ~/ 2;
      expect(receive(text.substring(0, half)), isNull);
      expect(
        receive(text.substring(0, half) + text.substring(half - 500))?.bytes,
        bytes,
      );
    });

    test('rejects what is not a file', () {
      final random = Random(3);
      final noise = String.fromCharCodes([
        for (var i = 0; i < 200000; i++) 32 + random.nextInt(95),
      ]);
      expect(receive(noise), isNull);
    });

    test('does not keep directories in the name', () {
      final text = encodeFile('../../etc/x', _random(5, 1), redundancy: 1);
      expect(receive(text)?.name, isNot(contains('/')));
    });

    test('tells the name and the sender while the file arrives', () {
      final bytes = _random(3000, 8);
      final text = encodeFile('map.png', bytes, redundancy: 0.25);
      final receiver = FileReceiver();
      expect(receiver.incoming, isNull);
      receiver.add('noise ${announceFile('YT1GS', 'map.png', 3000)}\r\n');
      expect(receiver.incoming!.size, 3000);
      expect(receiver.incoming!.callsign, 'YT1GS');
      expect(receiver.incoming!.name, 'map.png');
      expect(receiver.incoming!.total, isNull);

      receiver.add(text.substring(0, text.length ~/ 3));
      final half = receiver.incoming!;
      expect(half.callsign, 'YT1GS');
      expect(half.raw, contains(text.substring(200, 250)));
      expect(half.progress, inExclusiveRange(0.2, 0.8));
      final beginning = half.beginning();
      expect(beginning.length, greaterThan(500));
      expect(beginning, bytes.sublist(0, beginning.length));
      expect(half.finished, isFalse);

      receiver.add(text.substring(text.length ~/ 3));
      expect(receiver.incoming!.finished, isTrue);
      expect(receiver.incoming!.beginning(), bytes);

      // The next one, without its announcement, is not from the same station.
      receiver.add(encodeFile('b.bin', _random(90, 9), redundancy: 0.25));
      expect(receiver.incoming!.name, 'b.bin');
      expect(receiver.incoming!.callsign, isNull);
      expect(receiver.incoming!.size, 90, reason: 'from the description');
    });

    test('catches the header although the start is lost', () {
      final bytes = _random(300, 8);
      final all = EncodedFile(
        'map.png',
        bytes,
        redundancy: 0.25,
        callsign: 'YT1GS',
        qth: 'Nis',
      ).transmission();
      expect('de YT1GS file map.png 300 bytes'.allMatches(all), hasLength(3));
      for (final lost in [0, 40, 100, 200]) {
        final receiver = FileReceiver();
        final files = [
          for (var i = lost; i < all.length; i += 7)
            ...receiver.add(
              all.substring(i, i + 7 > all.length ? all.length : i + 7),
            ),
        ];
        expect(files.single.bytes, bytes);
        expect(receiver.incoming!.callsign, 'YT1GS');
        expect(receiver.incoming!.qth, 'Nis');
        expect(receiver.incoming!.name, 'map.png');
      }
    });

    test('missing chunks are asked for and sent again', () {
      for (final size in [200, 3000, 20000, maxFileSize]) {
        final bytes = _random(size, 5);
        final file = EncodedFile(
          'x.bin',
          bytes,
          redundancy: 0.1,
          callsign: 'YT1GS',
          qth: 'Nis',
        );
        final all = file.transmission();
        // Fading takes away a third.
        final faded = all.replaceRange(
          all.length ~/ 3,
          all.length * 2 ~/ 3,
          '',
        );
        final receiver = FileReceiver();
        expect(receiver.add(faded), isEmpty);
        final request = receiver.incoming!.request!;
        expect(request.chunks, isNotEmpty);
        expect(request.chunks.length, lessThan(file.chunks * 0.4 + 2));

        final sender = FileReceiver()
          ..add('xx${request.text('AJ7GO').substring(90)}');
        expect(sender.incoming, isNull);
        expect(sender.request!.crc, file.crc);
        expect(sender.request!.chunks, request.chunks);

        final files = receiver.add(file.transmission(sender.request!.chunks));
        expect(files.single.bytes, bytes, reason: '$size bytes');
        expect(receiver.incoming!.request, isNull);
      }
    });

    test('shows compressed text before it is complete', () {
      final random = Random(4);
      final content = [
        for (var i = 0; i < 900; i++) 'line $i ${random.nextInt(1 << 30)}',
      ].join('\n');
      final text = encodeFile(
        'log.txt',
        Uint8List.fromList(content.codeUnits),
        redundancy: 0.1,
      );
      final receiver = FileReceiver()..add(text.substring(0, text.length ~/ 2));
      final beginning = String.fromCharCodes(receiver.incoming!.beginning());
      expect(beginning.length, greaterThan(content.length ~/ 4));
      expect(content, startsWith(beginning));
    });

    test('restores a lost line of the beginning', () {
      final bytes = _random(3000, 10);
      final lines = encodeFile('x.bin', bytes, redundancy: 0.5).split('\n');
      // The first data line, which holds the name.
      final text = (lines..removeAt(3)).join('\n');
      final receiver = FileReceiver()..add(text.substring(0, text.length ~/ 3));
      expect(receiver.incoming!.name, isNull);
      expect(receiver.incoming!.beginning(), isEmpty);
      receiver.add(text.substring(text.length ~/ 3));
      expect(receiver.incoming!.name, 'x.bin');
      expect(receiver.incoming!.beginning(), bytes);
    });
  });
}
