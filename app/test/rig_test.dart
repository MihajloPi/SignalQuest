// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:signalquest/rig.dart';

/// Answers as rigctld 4.6.5 does.
class FakeDaemon {
  FakeDaemon(this.server, {this.vfoMode = false}) {
    server.listen((socket) {
      clients.add(socket);
      socket.done.ignore();
      utf8.decoder.bind(socket).transform(const LineSplitter()).listen((line) {
        commands.add(line);
        final answer = reply(line);
        if (answer != null) socket.write(answer);
      }, onError: (Object _) {});
    });
  }
  static Future<FakeDaemon> start({bool vfoMode = false, int port = 0}) async =>
      FakeDaemon(
        await ServerSocket.bind(InternetAddress.loopbackIPv4, port),
        vfoMode: vfoMode,
      );

  final ServerSocket server;
  final bool vfoMode;
  final clients = <Socket>[];
  final commands = <String>[];
  String frequency = '14070000', mode = 'USB', ptt = '0';
  int code = 0;
  bool silent = false;

  String? reply(String line) {
    if (silent) return null;
    if (line == r'\chk_vfo') return 'ChkVFO: ${vfoMode ? 1 : 0}\n';
    final words = line.split(' ');
    if (vfoMode && (words.length < 2 || words.removeAt(1) != 'currVFO')) {
      return null; // it waits for the rest
    }
    final name = words[0].substring(2);
    if (code != 0) return '$name:\nRPRT $code\n';
    switch (name) {
      case 'set_freq':
        frequency = words[1];
      case 'set_mode':
        mode = words[1];
      case 'set_ptt':
        ptt = words[1];
    }
    final data = switch (name) {
      'get_freq' => 'Frequency: $frequency\n',
      'get_mode' => 'Mode: $mode\nPassband: 0\n',
      _ => '',
    };
    return '$name: ${words.skip(1).join(' ')}\n${data}RPRT 0\n';
  }

  Future<void> stop() async {
    for (final c in clients) {
      c.destroy();
    }
    await server.close();
  }
}

Future<void> until(bool Function() condition) async {
  final watch = Stopwatch()..start();
  while (!condition()) {
    if (watch.elapsed > const Duration(seconds: 12)) fail('took too long');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<Rig> connect(int port) async {
    SharedPreferences.setMockInitialValues({
      'rig_on': true,
      'rig_host': '127.0.0.1',
      'rig_port': port,
    });
    final rig = Rig(
      await SharedPreferences.getInstance(),
      pollInterval: const Duration(milliseconds: 50),
    )..start();
    addTearDown(rig.stop);
    return rig;
  }

  test('reads and writes frequencies', () {
    expect(megahertz(14070000), '14.07');
    expect(megahertz(7000000), '7');
    expect(megahertz(145500001), '145.500001');
    expect(parseMegahertz(' 14,0705 '), 14070500);
    expect(parseMegahertz('0'), isNull);
    expect(parseMegahertz('1.2.3'), isNull);
  });

  for (final vfoMode in [false, true]) {
    test('controls a radio${vfoMode ? ' in VFO mode' : ''}', () async {
      final daemon = await FakeDaemon.start(vfoMode: vfoMode);
      addTearDown(daemon.stop);
      final rig = await connect(daemon.server.port);
      await until(() => rig.frequency == 14070000 && rig.mode == 'USB');
      daemon.frequency = '14071000'; // turned by hand
      await until(() => rig.frequency == 14071000);
      expect(await rig.setFrequency(7040000), isNull);
      expect(rig.frequency, 7040000);
      expect(await rig.setMode('PKTUSB'), isNull);
      expect(rig.mode, 'PKTUSB');
      expect(await rig.setPtt(on: true), isNull);
      expect(daemon.ptt, '1');
      await rig.stop(); // leaving the app ends the transmission
      expect(daemon.ptt, '0');
    });
  }

  test('reports what the radio refuses, and recovers', () async {
    final daemon = await FakeDaemon.start();
    addTearDown(daemon.stop);
    final rig = await connect(daemon.server.port);
    await until(() => rig.frequency != null);
    daemon.code = -9;
    expect(await rig.setPtt(on: true), 'The radio refused');
    daemon.code = 0;
    await rig.setPtt(on: false);
    await until(() => rig.error.isEmpty);
    expect(rig.connected, isTrue);
  });

  test('does not warn of a radio that was never reached', () async {
    final daemon = await FakeDaemon.start();
    final port = daemon.server.port;
    await daemon.stop(); // nobody listens there now
    final rig = await connect(port);
    await until(() => rig.error.isNotEmpty);
    expect(await rig.setPtt(on: true), contains('No rigctld'));
    expect(await rig.setPtt(on: false), isNull);
    expect(rig.error, isNot(contains('transmitting')));
  });

  test('gives up on a daemon that does not answer', () async {
    final daemon = await FakeDaemon.start();
    addTearDown(daemon.stop);
    final rig = await connect(daemon.server.port);
    await until(() => rig.frequency != null);
    daemon.silent = true;
    expect(await rig.setPtt(on: true), 'rigctld does not answer');
    expect(rig.connected, isFalse);
  });

  test('ends a transmission after the connection was lost', () async {
    var daemon = await FakeDaemon.start();
    final port = daemon.server.port;
    final rig = await connect(port);
    await until(() => rig.frequency != null);
    await rig.setPtt(on: true);
    await daemon.stop();
    await until(() => !rig.connected);
    expect(rig.error, isNotEmpty);
    daemon = await FakeDaemon.start(port: port)
      ..ptt = '1';
    addTearDown(daemon.stop);
    await until(() => daemon.ptt == '0' && rig.frequency != null);
    expect(rig.error, isEmpty);
  });

  // RIGCTLD=<port> flutter test test/rig_test.dart, with "rigctld -m 1" there.
  final port = int.tryParse(Platform.environment['RIGCTLD'] ?? '');
  test('controls the simulated radio of Hamlib', () async {
    final rig = await connect(port!);
    await until(() => rig.frequency != null);
    expect(await rig.setFrequency(14070000), isNull);
    expect(rig.frequency, 14070000);
    for (final mode in Rig.modes) {
      expect(await rig.setMode(mode), isNull, reason: mode);
      expect(rig.mode, mode);
    }
    expect(await rig.setPtt(on: true), isNull);
    expect(await rig.setPtt(on: false), isNull);
  }, skip: port == null ? 'needs RIGCTLD' : false);
}
