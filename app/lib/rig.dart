// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

/// Controls a radio through Hamlib's network daemon, rigctld.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Why the radio did not do what it was asked.
class RigException implements Exception {
  const RigException(this.message);
  final String message;

  /// From a negative Hamlib error code.
  factory RigException.fromCode(int code) => RigException(switch (code) {
    -5 || -6 => 'The radio does not answer rigctld',
    -9 => 'The radio refused',
    -4 || -11 => 'The radio cannot do this through rigctld',
    _ => 'rigctld reports error $code',
  });

  @override
  String toString() => message;
}

/// Reads what rigctld answers in its extended response protocol.
class RigReply {
  final values = <String, String>{};

  /// 0 for success; null until the answer is complete.
  int? code;

  void add(String line) {
    if (line.startsWith('RPRT ')) {
      code = int.tryParse(line.substring(5).trim()) ?? -8;
      return;
    }
    final colon = line.indexOf(':');
    if (colon < 0) return;
    values[line.substring(0, colon)] = line.substring(colon + 1).trim();
  }
}

/// The connection to rigctld. While enabled it connects again by itself.
class Rig extends ChangeNotifier {
  Rig(this.prefs, {this.pollInterval = const Duration(seconds: 1)});

  static const defaultPort = 4532;

  /// Those that suit digital modes, by Hamlib's names. rigctld accepts
  /// unknown names without an error, so no others are offered.
  static const modes = [
    'PKTUSB',
    'PKTLSB',
    'PKTFM',
    'USB',
    'LSB',
    'FM',
    'AM',
    'CW',
    'CWR',
    'RTTY',
    'RTTYR',
  ];

  static const _timeout = Duration(seconds: 4);
  static const _retry = Duration(seconds: 5);

  final SharedPreferences prefs;
  final Duration pollInterval;

  late bool enabled = prefs.getBool('rig_on') ?? false;
  late String host = prefs.getString('rig_host') ?? '';
  late int port = prefs.getInt('rig_port') ?? defaultPort;

  /// Whether to switch the radio to transmit through rigctld.
  late bool controlsPtt = prefs.getBool('rig_ptt') ?? true;

  /// Whether there is a radio that has to transmit before the sound starts.
  bool get switchesRadio => enabled && controlsPtt && connected;

  /// In Hz; null if unknown.
  int? frequency;
  String mode = '';
  bool connected = false;

  /// What is wrong, or empty.
  String error = '';

  Socket? _socket;
  Timer? _timer;
  bool _running = false;
  bool _disposed = false;
  bool _vfoMode = false;

  /// The radio was told to transmit, and has not confirmed the opposite.
  bool _keyed = false;

  /// Counts connections, so that an old one cannot disturb a new one.
  int _session = 0;
  void Function(String line)? _onLine;
  Completer<void>? _waiting;
  Future<void> _queue = Future.value();

  void start() {
    if (_running) return;
    _running = true;
    if (enabled && host.isNotEmpty) unawaited(_connect());
  }

  /// Disconnects, after ending a transmission.
  Future<void> stop() async {
    if (!_running) return;
    _running = false;
    _timer?.cancel();
    if (_keyed) await setPtt(on: false);
    if (!_running) _close('');
  }

  void configure({bool? enabled, String? host, int? port, bool? controlsPtt}) {
    if (enabled != null) unawaited(prefs.setBool('rig_on', enabled));
    if (host != null) unawaited(prefs.setString('rig_host', host.trim()));
    if (port != null) unawaited(prefs.setInt('rig_port', port));
    if (controlsPtt != null) unawaited(prefs.setBool('rig_ptt', controlsPtt));
    this.controlsPtt = controlsPtt ?? this.controlsPtt;
    if (enabled == null && host == null && port == null) {
      _notify();
      return;
    }
    unawaited(
      _reconnect(() {
        this.enabled = enabled ?? this.enabled;
        this.host = host?.trim() ?? this.host;
        this.port = port ?? this.port;
      }),
    );
  }

  Future<void> _reconnect(void Function() change) async {
    final running = _running;
    if (_keyed) await setPtt(on: false);
    change();
    _timer?.cancel();
    _close('');
    if (running && _running && enabled && host.isNotEmpty) await _connect();
  }

  Future<void> _connect() async {
    if (_socket != null) _close('');
    final session = ++_session;
    try {
      final socket = await Socket.connect(host, port, timeout: _timeout);
      if (session != _session || !_running) {
        socket.destroy();
        return;
      }
      _socket = socket..setOption(SocketOption.tcpNoDelay, true);
      // Otherwise a failed write is reported here and nowhere else.
      unawaited(socket.done.then((_) {}, onError: (Object _) {}));
      socket
          .cast<List<int>>()
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .listen(
            (line) {
              if (session == _session) _onLine?.call(line);
            },
            onError: (Object _) => _lost(session),
            onDone: () => _lost(session),
          );
      _vfoMode = await _enqueue(_checkVfo);
      if (session != _session) return;
      connected = true;
      error = '';
      // The connection may have been lost during a transmission.
      if (_keyed) await setPtt(on: false);
      await _poll(session);
    } on SocketException {
      _lost(session, 'No rigctld at $host, port $port');
    } on RigException catch (e) {
      _lost(session, e.message);
    }
  }

  void _lost(int session, [String why = 'The connection to rigctld was lost']) {
    if (session != _session) return;
    _close(_running ? why : '');
    if (!_running || !enabled) return;
    _timer?.cancel();
    _timer = Timer(_retry, () => unawaited(_connect()));
  }

  void _close(String why) {
    _session++;
    _socket?.destroy();
    _socket = null;
    connected = false;
    frequency = null;
    mode = '';
    error = why;
    final waiting = _waiting;
    _waiting = null;
    _onLine = null;
    if (waiting != null && !waiting.isCompleted) {
      waiting.completeError(
        const RigException('The connection to rigctld was lost'),
      );
    }
    _notify();
  }

  Future<void> _poll(int session) async {
    if (session != _session || !_running) return;
    // A transmission is not disturbed by questions.
    if (!_keyed) {
      try {
        await _readRadio();
      } on RigException catch (e) {
        if (session != _session) return;
        error = e.message;
        _notify();
      }
    }
    if (session != _session || !_running) return;
    _timer?.cancel();
    _timer = Timer(pollInterval, () => unawaited(_poll(session)));
  }

  Future<void> _readRadio() async {
    final hz = double.tryParse(
      (await _command('get_freq')).values['Frequency'] ?? '',
    )?.round();
    var newMode = (await _command('get_mode')).values['Mode'] ?? '';
    // The name that Hamlib 4.6 gives back for PKTFM.
    if (newMode == 'FM-D') newMode = 'PKTFM';
    if (hz == frequency && newMode == mode && error.isEmpty) return;
    frequency = hz;
    mode = newMode;
    error = '';
    _notify();
  }

  /// Returns why it failed, or null.
  Future<String?> _change(String name, String arguments) async {
    try {
      await _command(name, arguments);
      await _readRadio();
      return null;
    } on RigException catch (e) {
      return e.message;
    }
  }

  Future<String?> setFrequency(int hz) => _change('set_freq', '$hz');

  /// Sets one of [modes] with the radio's usual filter.
  Future<String?> setMode(String mode) {
    assert(modes.contains(mode));
    return _change('set_mode', '$mode 0');
  }

  /// Switches between receiving and transmitting. Returns why it failed, or
  /// null. A failure to stop is tried again once the connection is back.
  Future<String?> setPtt({required bool on}) async {
    if (on && !connected) {
      return error.isEmpty ? 'rigctld is not connected' : error;
    }
    if (!on && !_keyed) return null;
    if (on) _keyed = true; // even if the answer gets lost
    try {
      await _command('set_ptt', on ? '1' : '0');
      _keyed = on;
      return null;
    } on RigException catch (e) {
      if (!on) {
        error = 'The radio may still be transmitting. ${e.message}';
        _notify();
      }
      return e.message;
    }
  }

  /// One command at a time, because answers do not say which they belong to.
  Future<T> _enqueue<T>(Future<T> Function() action) {
    final result = _queue.then((_) => action());
    _queue = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<RigReply> _command(String name, [String arguments = '']) =>
      _enqueue(() async {
        final reply = RigReply();
        // A daemon started with --vfo never answers without a VFO.
        final words = [
          '+\\$name',
          if (_vfoMode) 'currVFO',
          if (arguments.isNotEmpty) arguments,
        ];
        await _exchange(words.join(' '), (line) {
          reply.add(line);
          return reply.code != null;
        });
        if (reply.code != 0) throw RigException.fromCode(reply.code!);
        return reply;
      });

  /// The only command that is not answered with RPRT. The manual shows
  /// "CHKVFO 1"; version 4.6 writes "ChkVFO: 1".
  Future<bool> _checkVfo() async {
    var on = false;
    await _exchange(r'\chk_vfo', (line) {
      final match = RegExp(
        r'^(?:chkvfo:?\s*)?([01])$',
        caseSensitive: false,
      ).firstMatch(line.trim());
      if (match != null) on = match[1] == '1';
      return match != null || line.startsWith('RPRT');
    });
    return on;
  }

  /// Sends [line] and hands over the answer until [isComplete] returns true.
  Future<void> _exchange(
    String line,
    bool Function(String line) isComplete,
  ) async {
    final socket = _socket;
    if (socket == null) throw const RigException('rigctld is not connected');
    final session = _session;
    final done = _waiting = Completer<void>();
    _onLine = (answer) {
      if (!done.isCompleted && isComplete(answer)) done.complete();
    };
    socket.write('$line\n');
    try {
      await done.future.timeout(_timeout);
    } on TimeoutException {
      // A late answer would be taken for that of the next command.
      _lost(session, 'rigctld does not answer');
      throw const RigException('rigctld does not answer');
    } finally {
      if (session == _session) {
        _onLine = null;
        _waiting = null;
      }
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// 14070000 as "14.07", for the logbook.
String megahertz(int hz) => (hz / 1e6)
    .toStringAsFixed(6)
    .replaceFirst(RegExp(r'0+$'), '')
    .replaceFirst(RegExp(r'\.$'), '');

/// Reads a frequency in MHz, with a point or a comma; null if it is none.
int? parseMegahertz(String text) {
  final mhz = double.tryParse(text.trim().replaceAll(',', '.'));
  if (mhz == null || !mhz.isFinite || mhz <= 0 || mhz > 300000) return null;
  return (mhz * 1e6).round();
}
