// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ascii.dart';
import 'engine.dart';
import 'file_transfer.dart';
import 'locator.dart';
import 'logbook.dart';
import 'look.dart';
import 'macros.dart';
import 'picture_composer.dart';
import 'picture_store.dart';
import 'platform.dart';
import 'radiogram_page.dart';
import 'positioning.dart';
import 'rig.dart';
import 'station.dart';
import 'storm.dart';
import 'storm_job.dart';
import 'text_store.dart';
import 'updates.dart';
import 'waterfall_colors.dart';
import 'waterfall_image.dart';
import 'weather.dart';
import 'world.dart';

/// One stretch of the receive window written by the same source.
/// Tells its listeners that something has changed, without saying what.
class Signal extends ChangeNotifier {
  bool _disposed = false;

  void notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class LogEntry {
  LogEntry(this.kind, this.text) : picture = null;

  /// A picture between the text, which grows while it is received.
  LogEntry.picture(this.kind, PictureData data)
    : text = '',
      picture = ValueNotifier(data);

  final TextKind kind;
  String text;
  final ValueNotifier<PictureData>? picture;

  /// The saved copy of a complete [picture].
  PictureRecord? record;

  /// The text from [start] to [end], or the same picture.
  LogEntry copy([int start = 0, int? end]) =>
      picture == null ? LogEntry(kind, text.substring(start, end)) : this;
}

/// A place in the log, which goes on growing.
class _LogPosition {
  LogEntry? _entry;
  int _length = 0;

  void moveToEnd(List<LogEntry> log) {
    _entry = log.lastOrNull;
    _length = _entry?.text.length ?? 0;
  }

  /// The first [count] letters of [entry] were removed.
  void cut(LogEntry entry, int count) {
    if (identical(entry, _entry)) _length = math.max(0, _length - count);
  }

  /// What came since.
  List<LogEntry> after(List<LogEntry> log) {
    final i = _entry == null ? -1 : log.indexOf(_entry!);
    if (i < 0) return [...log];
    return [
      if (_entry!.picture == null && _entry!.text.length > _length)
        _entry!.copy(_length),
      ...log.skip(i + 1),
    ];
  }
}

/// Owns the engine and everything the screens show.
class Controller extends ChangeNotifier {
  Controller(
    this.engine,
    this.platform,
    this.prefs,
    this.logbook, {
    this.positioning = const Positioning(),
    WeatherService? weather,
    StormService? stormService,
    Rig? rig,
    UpdateService? updates,
  }) : rig = rig ?? Rig(prefs),
       _updates = updates ?? UpdateService(),
       _weather = weather ?? WeatherService(),
       _stormService = stormService ?? StormService() {
    for (final e in optionDefaults.entries) {
      options[e.key] = prefs.getDouble(e.key) ?? e.value;
    }
    for (final f in stationFields) {
      station[f.key] = prefs.getString(f.key) ?? '';
    }
    final saved = prefs.getString('macros');
    macros = saved == null
        ? [...defaultMacros]
        : [
            for (final m in jsonDecode(saved) as List)
              Macro(m['name'] as String, m['text'] as String),
          ];
    clearQso();
    this.rig.addListener(_onRig);
  }

  final UpdateService _updates;

  bool get checksForUpdates =>
      hasUpdateCheck && (prefs.getBool('check_updates') ?? true);

  void setCheckForUpdates(bool on) {
    unawaited(prefs.setBool('check_updates', on));
    update = null;
    if (on) unawaited(_checkForUpdate());
    notifyListeners();
  }

  /// A newer version than this one, until the user has seen it.
  Version? update;
  bool _updateChecked = false;

  Future<void> _checkForUpdate() async {
    _updateChecked = true;
    final own = Version.parse(await platform.appVersion());
    final latest = own == null ? null : await _updates.latest();
    if (latest == null || !checksForUpdates || !_started) return;
    if (latest.compareTo(own!) <= 0) return;
    update = latest;
    notifyListeners();
  }

  void dismissUpdate() {
    update = null;
    notifyListeners();
  }

  /// The radio, if rigctld controls it.
  final Rig rig;
  int? _rigFrequency;

  void _onRig() {
    if (_keyed && !rig.connected) {
      _keyed = false;
      rigError = 'Stopped, because the connection to rigctld was lost';
      stopTransmitting();
    }
    final hz = rig.frequency;
    if (hz == null || hz == _rigFrequency) return;
    _rigFrequency = hz;
    qso['FREQ'] = megahertz(hz);
  }

  /// The radio is being switched to transmit; the sound follows.
  bool _keying = false;

  /// The radio transmits, and has to be switched back afterwards.
  bool _keyed = false;
  bool _keyedStarted = false;
  int _keyedPolls = 0;

  /// A signal is being sent, or the radio is switched to transmit.
  bool get onAir => transmitting || _keyed;

  /// Why the radio did not transmit, or empty.
  String rigError = '';

  /// Calls [send] once the radio transmits, so that nothing is cut off.
  /// Without a connected radio it does so at once, and the phone plays it.
  /// Returns whether it was called.
  Future<bool> _onAir(void Function() send) {
    if (inBackground || _keying) return Future.value(false);
    if (!rig.switchesRadio || transmitting || _keyed) {
      rigError = '';
      send();
      return Future.value(true);
    }
    return _keyAndSend(send);
  }

  Future<bool> _keyAndSend(void Function() send) async {
    _keying = true;
    rigError = '';
    final error = await rig.setPtt(on: true);
    // Stop was pressed, or the app has left the screen.
    final cancelled = !_keying || inBackground || !_started;
    _keying = false;
    if (cancelled || error != null) {
      if (error != null) rigError = 'Not sent. $error';
      await rig.setPtt(on: false);
      if (_started) notifyListeners();
      return false;
    }
    _keyed = true;
    _keyedStarted = false;
    _keyedPolls = 0;
    send();
    return true;
  }

  static const _bluetoothDelay = Duration(milliseconds: 400);

  /// Switches the radio back when the sound has ended or did not start.
  void _followRig() {
    if (!_keyed) return;
    if (transmitting) {
      _keyedStarted = true;
    } else if (_keyedStarted || ++_keyedPolls >= _maxUnstartedPolls) {
      _keyed = false;
      final bluetooth = audioDevice(input: false)?.port == AudioPort.bluetooth;
      if (!bluetooth) {
        unawaited(rig.setPtt(on: false));
        return;
      }
      // The last sound is still on its way.
      Timer(_bluetoothDelay, () {
        if (!_keyed && !_keying) unawaited(rig.setPtt(on: false));
      });
    }
  }

  /// Sends a tone to adjust the radio.
  void sendTone() => _onAir(engine.tune);

  late final composer = PictureComposer(prefs);
  late final texts = TextStore(Directory('${logbook.file.parent.path}/texts'));

  late final pictures = PictureStore(
    Directory('${logbook.file.parent.path}/pictures'),
    platform,
  );

  static const optionDefaults = <String, double>{
    'squelch_on': 1,
    'squelch': 5,
    'afc': 1,
    'reverse': 0,
    'tx_level': -6,
    'rsid_rx': 1,
    'rsid_tx': 1,
    'kgstv_scale': 10,
    'apt_ssb': 0,
    'sstv_detector': 2,
    'sstv_differentiator': 0,
    'cw_wpm': 18,
    'cw_match': 1, // used here, not by the engine
    'rtty_baud': 1,
    'rtty_shift': 3,
    'rtty_bits': 0,
  };
  static const _maxLog = 30000;
  static const _maxRaster = 400;

  final Engine engine;
  final Platform platform;
  final SharedPreferences prefs;
  final Logbook logbook;
  final Positioning positioning;
  final WeatherService _weather;
  final StormService _stormService;

  final options = <String, double>{};

  /// Values of [stationFields] by key.
  final station = <String, String>{};
  late List<Macro> macros;

  /// The contact in progress, by ADIF field name.
  final Contact qso = {};

  /// When the other station's callsign was entered.
  DateTime? qsoStart;

  /// True until the station page of the first start has been answered.
  late bool needsSetup =
      station['mycall']!.isEmpty && prefs.getBool('setup_skipped') != true;

  StatusSnapshot status = const StatusSnapshot();
  final log = <LogEntry>[];
  String message = '';
  String secondary = '';
  bool microphoneDenied = false;

  /// Connected sound devices, and the connectors chosen in Settings.
  List<AudioDevice> audioDevices = const [];
  late AudioPort inputPort = _savedPort('audio_in');
  late AudioPort outputPort = _savedPort('audio_out');

  /// Changes whenever the corresponding image should be drawn again.
  late final waterfall = WaterfallImage(engine.waterfall);
  late final spectrum = SpectrumLine(engine.spectrum);

  /// Tunes to a frequency chosen on the waterfall. The closer it is shown, the
  /// less the engine looks for a CW signal beside it.
  void tune(double hz) {
    engine.setOption(
      'cw_search',
      math.min(50, 50 / waterfall.range.zoom).toDouble(),
    );
    // The modems hear less than the waterfall shows.
    final highest = 4000 - status.bandwidth / 2;
    engine.setFrequency(math.min(hz, highest));
  }

  /// Tells when only the level, the quality, the SNR, the frequency or
  /// [message] has changed. That happens many times a second, so the screen
  /// does not listen to it as a whole.
  final live = Signal();

  /// Tells when text was added to [log].
  final logChanged = Signal();

  // Some things depend on the time alone, such as a transfer that stopped.
  static const _longestSilence = Duration(seconds: 1);
  DateTime _lastNotice = DateTime(0);
  final raster = ValueNotifier<List<Uint8List>>(const []);
  final picture = ValueNotifier<PictureData?>(null);

  Timer? _timer;
  bool _started = false;

  Mode? get mode {
    for (final m in engine.modes) {
      if (m.id == status.mode) return m;
    }
    return null;
  }

  bool get transmitting =>
      status.state == EngineState.transmitting ||
      status.state == EngineState.tuning;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    if (checksForUpdates && !_updateChecked) unawaited(_checkForUpdate());
    if (storms.enabled) {
      unawaited(platform.watchStorms(on: true));
      _watchStorms();
    }
    if (prefs.getBool('permissions_asked') != true) {
      await prefs.setBool('permissions_asked', true);
      await platform.requestPermissions();
      if (!_started) return;
    }
    microphoneDenied = !await platform.requestMicrophone();
    if (!_started) return;
    if (microphoneDenied) {
      _started = false;
      notifyListeners();
      return;
    }
    final saved = prefs.getInt('mode');
    if (status.mode < 0 && engine.modes.any((m) => m.id == saved)) {
      _manualMode = saved!;
      engine.setMode(autoMode ? _waitingMode : saved);
    } else if (status.mode < 0 && autoMode) {
      engine.setMode(_waitingMode);
    }
    engine.setWaterfallColors(waterfallColors.value.palette);
    unawaited(_restoreWaterfallColors());
    options.forEach(engine.setOption);
    _applyReceivers();
    engine.setCallsign(station['mycall']!);
    platform.listen(
      devicesChanged: refreshAudioDevices,
      receptionStopped: _onReceptionStopped,
    );
    await refreshAudioDevices();
    if (!_started) return;
    engine.start(_deviceId(input: true), _deviceId(input: false));
    _pollEvery(_visiblePoll);
    rig.start();
    if (background) await _startReception();
    notifyListeners();
  }

  static const _visiblePoll = Duration(milliseconds: 60);
  static const _backgroundPoll = Duration(milliseconds: 250);

  void _pollEvery(Duration interval) {
    _timer?.cancel();
    _timer = Timer.periodic(interval, (_) => poll());
  }

  /// Whether to go on receiving when the app leaves the screen.
  late bool background = prefs.getBool('background') ?? false;
  bool _serviceRunning = false;
  String _receptionText = '';

  /// True while the app receives without being on the screen. It never
  /// transmits then, because nobody would be supervising it.
  bool inBackground = false;

  Future<void> setBackground(bool on) async {
    background = on;
    unawaited(prefs.setBool('background', on));
    notifyListeners();
    if (on && _started) {
      await _startReception();
    } else if (!on) {
      _stopReception();
    }
  }

  Future<void> _startReception() async {
    _receptionText = _describeReception();
    _serviceRunning = await platform.startReception(_receptionText);
    // It may have been switched off while Android asked the user.
    if (!_started || !background) _stopReception();
  }

  void _stopReception() {
    if (_serviceRunning) unawaited(platform.stopReception());
    _serviceRunning = false;
  }

  void _onReceptionStopped() {
    _serviceRunning = false;
    if (inBackground) stop();
  }

  String _describeReception() {
    if (waiting) return 'Auto: waiting for a signal';
    final name = mode?.name ?? '';
    return autoMode ? 'Auto: $name' : name;
  }

  /// The app is no longer on the screen.
  void leave() {
    if (!_serviceRunning || !_started) {
      stop();
      return;
    }
    inBackground = true;
    _keying = false;
    if (transmitting || _keyed) engine.receive(immediate: true);
    _applyReceivers();
    _pollEvery(_backgroundPoll);
  }

  /// The app is on the screen again.
  Future<void> enter() async {
    inBackground = false;
    if (!_started) return start();
    _applyReceivers();
    _pollEvery(_visiblePoll);
  }

  /// Waits for a signal that tells its mode, and changes to that mode. In the
  /// background it waits again after the signal.
  late bool autoMode = prefs.getBool('auto_mode') ?? false;

  /// The mode before [autoMode].
  int _manualMode = -1;

  /// It decodes nothing by itself, so that noise does not become text.
  late final int _waitingMode = engine.modes
      .where((m) => m.group == 'Waterfall only')
      .last
      .id;

  /// True while no mode has been recognized.
  bool get waiting => autoMode && status.mode == _waitingMode;

  /// The engine has been [waiting] since the last recognized signal.
  bool _wasWaiting = false;

  DateTime _lastActivity = DateTime.now();

  /// Slow modes deliver the last text long after the signal.
  static const _autoReturn = Duration(seconds: 30);

  void setAutoMode(bool on) {
    if (on == autoMode) return;
    autoMode = on;
    _wasWaiting = false;
    prefs.setBool('auto_mode', on);
    if (on) {
      if (status.mode >= 0) _manualMode = status.mode;
      engine.setMode(_waitingMode);
    } else if (status.mode == _waitingMode && _manualMode >= 0) {
      engine.setMode(_manualMode);
    }
    _applyReceivers();
    notifyListeners();
  }

  /// Selects a mode by hand, which ends [autoMode].
  void chooseMode(int id) {
    _manualMode = id;
    if (autoMode) setAutoMode(false);
    engine.setMode(id);
  }

  /// In the background only the chosen mode is received, unless [autoMode] is
  /// on.
  void _applyReceivers() {
    // 2 receives pictures without changing to their mode.
    final watching = inBackground ? 2.0 : 1.0;
    engine.setOption('auto_mode', autoMode ? watching : 0);
    final rsid = autoMode || (!inBackground && options['rsid_rx'] != 0);
    engine.setOption('rsid_rx', rsid ? 1 : 0);
  }

  @visibleForTesting
  void expireActivity() => _lastActivity = DateTime(0);

  /// Seconds of signal, less half of the silence since. Short noises do not
  /// reach [_enoughSignal].
  double _signalSeconds = 0;
  static const _enoughSignal = 2.0;
  DateTime _lastPoll = DateTime.now();

  double _bestSnr = double.negativeInfinity;
  static const _fadingDb = 10;

  /// Noise is decoded to random characters, many of which are rare.
  String _recentText = '';
  static final _rare = RegExp(r'[^A-Za-z0-9 \r\n.,:;/?()+=-]');
  bool get _isNoise =>
      _recentText.length == 40 && _rare.allMatches(_recentText).length >= 4;

  void _followRecognizedMode() {
    if (waiting) _wasWaiting = true;
    if (autoMode && _wasWaiting && !waiting && !inBackground) {
      setAutoMode(false);
      showSentPictures.value = false;
    }
  }

  /// Only happens in the background.
  void _returnToWaiting() {
    final now = DateTime.now();
    final passed = math.min(
      1.0,
      now.difference(_lastPoll).inMilliseconds / 1000,
    );
    _lastPoll = now;
    if (!autoMode || waiting) {
      _lastActivity = now;
      _signalSeconds = 0;
      _bestSnr = double.negativeInfinity;
      _recentText = '';
      return;
    }
    // Noise has an SNR too, but a lower one than the signal before it.
    final snr = status.snr;
    if (snr != null) _bestSnr = math.max(_bestSnr, snr);
    final heard = snr != null && snr > _bestSnr - _fadingDb && !_isNoise;
    _signalSeconds += heard ? passed : -passed / 2;
    _signalSeconds = _signalSeconds.clamp(0, _enoughSignal + 1);
    if (_signalSeconds >= _enoughSignal) {
      _lastActivity = now;
    } else if (inBackground && now.difference(_lastActivity) > _autoReturn) {
      _wasWaiting = false;
      engine.setMode(_waitingMode);
    }
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    outgoing = null;
    inBackground = false;
    _stopReception();
    if (_started && !microphoneDenied) {
      engine.stop();
      poll();
    }
    _keying = _keyed = false;
    unawaited(rig.stop());
    if (inputPort == AudioPort.bluetooth) {
      unawaited(platform.useBluetoothMicrophone(on: false));
    }
    _started = false;
  }

  /// True when no sound has come in for a while. The input also closes for a
  /// moment after each transmission, which is no reason for a warning.
  bool inputMissing = false;
  final _inputGone = Stopwatch();

  /// Returns whether [inputMissing] has changed.
  bool _checkInput() {
    if (status.state == EngineState.receiving && !status.inputOk) {
      _inputGone.start();
    } else {
      _inputGone
        ..stop()
        ..reset();
    }
    final was = inputMissing;
    inputMissing = _inputGone.elapsed > const Duration(seconds: 2);
    return inputMissing != was;
  }

  @visibleForTesting
  void poll() {
    final old = status;
    status = engine.status();
    _followRig();
    _keepRunning();
    if (status.mode != old.mode) message = secondary = '';
    var changed = _checkInput();
    var textAdded = false, messageChanged = false;
    for (final run in engine.readText()) {
      final before = _receivedState;
      _append(run);
      switch (run.kind) {
        case TextKind.status || TextKind.secondary:
          messageChanged = true;
        case TextKind.callsign:
          changed = true;
        default:
          textAdded = true;
          changed |= outgoing != null || before != _receivedState;
      }
      if (run.kind == TextKind.rx) {
        final text = _recentText + run.text;
        _recentText = text.substring(math.max(0, text.length - 40));
      }
    }
    Future<void>? waterfallLoads;
    if (status.waterfallSeq != old.waterfallSeq && !inBackground) {
      waterfallLoads = waterfall.update(status.waterfallSeq);
      spectrum.update(waterfall.range);
    }
    if (status.rasterSeq != old.rasterSeq) _readRaster();
    if (status.pictureSeq != old.pictureSeq && status.pictureWidth > 0) {
      final data = PictureData(
        status.pictureWidth,
        status.pictureHeight,
        engine.picture(status.pictureWidth, status.pictureHeight),
      );
      if (status.pictureCount != old.pictureCount) {
        _clearedRows = 0;
        _clearedPixels = null;
        _aptInColor = null;
      }
      _wholePicture = data;
      _channels = engine.aptChannels(saved: false);
      _showPicture();
      if (status.pictureCount != old.pictureCount) {
        pictureArriving = true;
        if (mode?.group == 'SSTV') pictureCall = '';
        _incoming = _picturesInText
            ? LogEntry.picture(TextKind.rx, data)
            : null;
        if (_incoming case final entry?) _addToLog(entry);
        changed = true;
      } else {
        _incoming?.picture!.value = data;
      }
    }
    if (!transmitting && _wasTransmitting(old)) {
      _unsentPictures.clear();
      sendingPicture.value = null;
    }
    _matchCwSpeed();
    if (_followOutgoing()) changed = true;
    if (status.savedSeq != old.savedSeq &&
        status.savedWidth > 0 &&
        !_savedBefore(status.savedSeq)) {
      pictureArriving = false;
      final data = PictureData(
        status.savedWidth,
        status.savedHeight,
        engine.savedPicture(status.savedWidth, status.savedHeight),
      );
      _incoming?.picture!.value = data;
      final channels = status.savedSource == PictureSource.apt
          ? engine.aptChannels(saved: true)
          : null;
      final shown = _rendered(data, channels);
      final kept = _clearedRows > 0 ? shown.from(_clearedRows) : shown;
      if (kept != null) {
        savePicture(
          kept,
          source: status.savedSource,
          entry: _incoming,
          channels: _clearedRows > 0 ? channels?.from(_clearedRows) : channels,
        );
      }
      _incoming = null;
    }
    _followRecognizedMode();
    _returnToWaiting();
    if (_serviceRunning && _receptionText != _describeReception()) {
      _receptionText = _describeReception();
      unawaited(platform.updateReception(_receptionText));
    }
    if (status.mode != old.mode && status.mode >= 0) {
      _showWholeSignal();
      _lastActivity = DateTime.now();
      if (!autoMode) prefs.setInt('mode', status.mode);
      raster.value = const [];
    }
    if (changed ||
        DateTime.now().difference(_lastNotice) >= _longestSilence ||
        status.state != old.state ||
        status.mode != old.mode ||
        status.bandwidth != old.bandwidth ||
        status.cwRxWpm != old.cwRxWpm ||
        status.txPercent != old.txPercent ||
        status.txScan != old.txScan ||
        status.inputOk != old.inputOk ||
        status.outputOk != old.outputOk) {
      _lastNotice = DateTime.now();
      notifyListeners();
    }
    if (textAdded) logChanged.notify();
    if (status.frequency != old.frequency) waterfall.show(status.frequency);
    if (messageChanged ||
        status.frequency != old.frequency ||
        status.metric != old.metric ||
        status.peak != old.peak ||
        status.snr != old.snr) {
      // Together with the new row, the screen is drawn once instead of twice.
      waterfallLoads == null
          ? live.notify()
          : unawaited(waterfallLoads.then((_) => live.notify()));
    }
  }

  /// A new window finds the last picture still in the engine, which runs as
  /// long as the process. True if an earlier window has saved it.
  bool _savedBefore(int seq) {
    final id = '$pid:$seq';
    if (prefs.getString('saved_picture') == id) return true;
    unawaited(prefs.setString('saved_picture', id));
    return false;
  }

  /// The picture in the log that is being received.
  LogEntry? _incoming;

  /// The pictures of the radiogram on the air whose turn has not come yet.
  final _unsentPictures = <LogEntry>[];

  /// The modes for pictures have a screen of their own.
  bool get _picturesInText =>
      !const {'SSTV', 'KG-STV', 'WEFAX', 'APT'}.contains(mode?.group);

  static const _maxLogPictures = 50;

  void _addToLog(LogEntry entry) {
    log.add(entry);
    final pictures = log.where((e) => e.picture != null);
    if (pictures.length > _maxLogPictures) log.remove(pictures.first);
  }

  static final _announcement = RegExp(r'Sending Pic:\d+x\d+C?(p\d)?;$');

  static const _maxStoppedPolls = 16; // about a second
  int _stoppedPolls = 0;

  /// When Android recreates the window, the old one can stop the engine after
  /// the new one has started it.
  void _keepRunning() {
    if (!_started || status.state != EngineState.stopped) {
      _stoppedPolls = 0;
    } else if (++_stoppedPolls > _maxStoppedPolls) {
      _stoppedPolls = 0;
      engine.start(_deviceId(input: true), _deviceId(input: false));
    }
  }

  void _readRaster() {
    final r = engine.readRaster();
    if (r.height == 0 || r.bytes.isEmpty) return;
    final all = [
      ...raster.value.where((c) => c.length == r.height),
      for (var i = 0; i + r.height <= r.bytes.length; i += r.height)
        Uint8List.sublistView(r.bytes, i, i + r.height),
    ];
    raster.value = all.length > _maxRaster
        ? all.sublist(all.length - _maxRaster)
        : all;
  }

  /// What received text can change besides the end of [log].
  Object get _receivedState =>
      (log.isEmpty, _fileProgress, _incomingState, requestedParts, message);

  /// Removes received text that the engine has decoded better in the meantime.
  void _undoText(int count) {
    _recentText = '';
    while (count > 0 && log.isNotEmpty) {
      final entry = log.last;
      if (entry.picture != null || entry.kind == TextKind.tx) return;
      final runes = entry.text.runes.toList();
      if (runes.length > count) {
        entry.text = String.fromCharCodes(runes, 0, runes.length - count);
        return;
      }
      count -= runes.length;
      log.removeLast();
    }
  }

  void _append(TextRun run) {
    if (run.kind == TextKind.undo) {
      _undoText(int.parse(run.text));
      return;
    }
    if (run.kind == TextKind.rx) _receiveFiles(run.text);
    if (run.kind == TextKind.tx && outgoing != null) {
      // The text of a file would only push other text out of the log.
      outgoing!.sent += run.text.length;
      return;
    }
    if (run.kind == TextKind.callsign) {
      _hearCallsign(run.text.trim().toUpperCase());
      return;
    }
    if (run.kind == TextKind.status) {
      final text = run.text.trim();
      // Each modem measures it in its own way; the engine's SNR is shown.
      if (!text.toLowerCase().startsWith('s/n')) message = text;
      return;
    }
    if (run.kind == TextKind.secondary) {
      secondary += run.text.replaceAll('\r', ' ');
      if (secondary.length > 60) {
        secondary = secondary.substring(secondary.length - 60);
      }
      return;
    }
    if (log.isEmpty || log.last.kind != run.kind || log.last.picture != null) {
      log.add(LogEntry(run.kind, ''));
    }
    final entry = log.last;
    final out = StringBuffer();
    for (final rune in run.text.runes) {
      if (rune == 8) {
        // Operators correct typing with backspace; it is sent on the air
        final s = entry.text + out.toString();
        entry.text = s.isEmpty ? s : s.substring(0, s.length - 1);
        out.clear();
      } else if (rune == 10 || rune >= 32) {
        out.writeCharCode(rune);
      }
    }
    entry.text += out.toString();
    if (run.kind == TextKind.rx && run.text.contains('\n')) _findRadiogram();
    if (run.kind == TextKind.tx &&
        _unsentPictures.isNotEmpty &&
        _announcement.hasMatch(entry.text)) {
      _addToLog(_unsentPictures.removeAt(0));
    }

    var total = log.fold(0, (n, e) => n + e.text.length);
    while (total > _maxLog && log.length > 1) {
      total -= log.removeAt(0).text.length;
    }
    if (total > _maxLog) {
      final cut = entry.text.length - _maxLog;
      entry.text = entry.text.substring(cut);
      _contactEnd.cut(entry, cut);
      _radiogramEnd.cut(entry, cut);
    }
  }

  static bool _wasTransmitting(StatusSnapshot s) =>
      s.state == EngineState.transmitting;

  /// The file being sent, if any.
  OutgoingFile? outgoing;

  /// Why the last file was not sent, or empty.
  String fileError = '';

  static const _maxUnstartedPolls = 48; // about three seconds

  /// Forgets [outgoing] when its transmission has ended or did not start.
  /// Returns whether it did.
  bool _followOutgoing() {
    final file = outgoing;
    if (file == null) return false;
    if (transmitting) {
      file.started = true;
      return false;
    }
    if (!file.started) {
      if (++file.unstartedPolls < _maxUnstartedPolls) return false;
      fileError = '${file.name} was not sent: the transmitter did not start';
    }
    outgoing = null;
    return true;
  }

  /// Ends a transmission at once, or a file whose sending has not begun.
  void stopTransmitting() {
    _keying = false;
    engine.receive(immediate: true);
    if (!transmitting) outgoing = null;
    notifyListeners();
  }

  final _fileReceiver = FileReceiver();
  double? _fileProgress;
  DateTime _fileProgressTime = DateTime(0);

  /// The last file that arrived.
  final receivedFile = ValueNotifier<ReceivedFile?>(null);

  /// How much of a file has arrived. A transfer that has not made progress
  /// for some time has been given up.
  double? get incomingProgress =>
      DateTime.now().difference(_fileProgressTime) < const Duration(minutes: 5)
      ? _fileProgress
      : null;

  Directory get _receivedDirectory =>
      Directory('${logbook.file.parent.path}/received');

  /// The files that have arrived, newest first.
  List<ReceivedFile> receivedFiles() {
    final directory = _receivedDirectory;
    if (!directory.existsSync()) return const [];
    return [
      for (final file in directory.listSync().whereType<File>())
        ReceivedFile(file),
    ]..sort((a, b) => b.file.path.compareTo(a.file.path));
  }

  void deleteReceivedFile(ReceivedFile received) {
    received.file.deleteSync();
    notifyListeners();
  }

  /// The mode in which [incomingFile] arrives.
  int _fileMode = -1;

  /// Whether [incomingFile] has stopped before it was complete.
  bool get fileIncomplete =>
      (incomingFile?.request?.chunks.isNotEmpty ?? false) &&
      DateTime.now().difference(_fileProgressTime) >
          const Duration(seconds: 15);

  /// The file that is arriving, or has arrived in the last minutes.
  IncomingFile? get incomingFile =>
      DateTime.now().difference(_fileProgressTime) < const Duration(minutes: 30)
      ? _fileReceiver.incoming
      : null;

  (String?, int)? _incomingState;

  void _receiveFiles(String text) {
    for (final transferred in _fileReceiver.add(text)) {
      final now = DateTime.now().toUtc();
      // The time makes the name unique, also if it is "..".
      final file = File(
        '${_receivedDirectory.path}/'
        '${adifDate(now)}_${adifTime(now)}_${transferred.name}',
      );
      try {
        file.parent.createSync(recursive: true);
        file.writeAsBytesSync(transferred.bytes);
        receivedFile.value = ReceivedFile(file);
      } on FileSystemException catch (e) {
        message = 'Could not store ${transferred.name}: ${e.message}';
      }
    }
    _checkRequest();
    final progress = _fileReceiver.progress;
    final incoming = _fileReceiver.incoming;
    final state = incoming == null ? null : (incoming.name, incoming.received);
    if (progress != _fileProgress || state != _incomingState) {
      _incomingState = state;
      _fileProgress = progress;
      _fileProgressTime = DateTime.now();
      _fileMode = status.mode;
    }
  }

  /// The file that was sent last, for stations that ask for missing parts.
  EncodedFile? sentFile;

  /// The parts of [sentFile] that another station asks for.
  List<int> requestedParts = const [];

  /// Sends [file] in the current mode, or only the [parts] of it.
  void sendFile(EncodedFile file, {List<int>? parts}) {
    _onAir(() {
      sentFile = file;
      requestedParts = const [];
      _transmitFileText(file.name, file.transmission(parts));
    });
  }

  /// Asks the sender of [incomingFile] for what is missing, in its mode.
  void requestMissingParts() {
    final request = incomingFile?.request;
    if (request == null || request.chunks.isEmpty) return;
    _onAir(() {
      if (_fileMode >= 0 && status.mode != _fileMode) engine.setMode(_fileMode);
      _transmitFileText('request', request.text(station['mycall']!));
    });
  }

  void _transmitFileText(String name, String text) {
    fileError = '';
    outgoing = OutgoingFile(name, text.length);
    // More chances for the other station to recognize the mode.
    engine.setOption('rsid_repeats', 3);
    engine.transmit(text, end: true);
    notifyListeners();
  }

  void _checkRequest() {
    final request = _fileReceiver.request;
    if (request == null) return;
    _fileReceiver.request = null;
    final file = sentFile;
    if (file == null || request.crc != file.crc) return;
    requestedParts = [
      for (final c in request.chunks)
        if (c < file.chunks) c,
    ];
    message =
        'Another station asks for ${missingParts(requestedParts.length)} of '
        '${file.name}. Open Files to send them.';
  }

  /// Sends a picture made for the current mode, and keeps a copy.
  /// The parts of the line that a picture of any height can take.
  static const pictureWidths = [1.0, 0.75, 0.5, 0.25];
  late double _pictureWidth = prefs.getDouble('picture_width') ?? 0.5;
  double get pictureWidth => _pictureWidth;
  set pictureWidth(double part) {
    _pictureWidth = part;
    prefs.setDouble('picture_width', part);
    notifyListeners();
  }

  /// Longer pictures are made smaller. More than 40 minutes of APT.
  static const _maxRows = 5000;

  /// The size of the picture to send in this mode, or null if it sends none.
  /// Where any height is possible, the picture has the shape of the photo.
  ({int width, int height})? get pictureSize {
    final size = engine.pictureSize(status.mode);
    if (size == null || size.height > 0) return size;
    final width = math.max(
      1,
      math
          .min(size.width * pictureWidth, _maxRows * composer.aspectRatio)
          .round(),
    );
    return (
      width: width,
      height: math.max(1, (width / composer.aspectRatio).round()),
    );
  }

  /// The time to send that picture, or null if the mode has a fixed height.
  /// Two lines in a second, with eleven black ones around the picture.
  static Duration _aptTime(int height) =>
      Duration(milliseconds: 500 * (height + 24));

  /// The end of [picture] is still to come.
  bool pictureArriving = false;

  Duration? get pictureTime {
    if (engine.pictureSize(status.mode)?.height != 0) return null;
    return _aptTime(pictureSize!.height);
  }

  /// Unless the user has chosen another zoom.
  void _showWholeSignal() {
    if (mode?.group == 'APT') {
      if (identical(waterfall.range, WaterfallRange.standard)) {
        waterfall.range = WaterfallRange.apt;
      }
    } else if (identical(waterfall.range, WaterfallRange.apt)) {
      waterfall.range = WaterfallRange.standard;
    }
  }

  /// [picture] with what was cleared.
  PictureData? _wholePicture;

  AptChannels? _channels;

  /// How the user wants to see the APT picture on the screen; null as it was
  /// recognized.
  bool? _aptInColor;

  /// Whether the picture on the screen is in color, or null if it is not an
  /// APT picture and has no choice.
  bool? get aptInColor => _channels == null || picture.value == null
      ? null
      : _aptInColor ?? _channels!.isColor;
  set aptInColor(bool? color) {
    _aptInColor = color;
    _showPicture();
    notifyListeners();
  }

  PictureData _rendered(PictureData data, AptChannels? channels) {
    final color = _aptInColor;
    if (channels == null || color == null || color == channels.isColor) {
      return data;
    }
    return engine.renderApt(channels, color: color);
  }

  void _showPicture() {
    final whole = _wholePicture;
    if (whole == null) return;
    picture.value = _withoutCleared(_rendered(whole, _channels));
  }

  /// Shows a saved APT picture in color or in the regular way.
  Future<PictureRecord> renderSaved(
    PictureRecord record, {
    required bool color,
  }) => pictures.replace(
    record,
    engine.renderApt(
      AptChannels.fromFile(record.channelsFile.readAsBytesSync()),
      color: color,
    ),
    color: color,
  );

  /// What was cleared: rows at the top of a picture that grows, or else the
  /// contents at that time.
  int _clearedRows = 0;
  Uint8List? _clearedPixels;

  /// The height of a fax or a satellite picture is not known before its end.
  bool get _pictureGrows => mode?.group == 'APT' || mode?.group == 'WEFAX';

  /// Removes what is on the screen, such as noise before the picture. If more
  /// arrives, it is shown without that.
  void clearPicture() {
    final whole = _wholePicture;
    if (pictureArriving && whole != null) {
      if (_pictureGrows) {
        _clearedRows = whole.usedRows;
      } else {
        _clearedPixels = whole.rgba;
      }
    }
    picture.value = null;
  }

  PictureData? _withoutCleared(PictureData p) => _clearedRows > 0
      ? p.from(_clearedRows)
      : _clearedPixels == null
      ? p
      : p.changedSince(_clearedPixels!);

  /// The picture on the air, except in a radiogram.
  final sendingPicture = ValueNotifier<PictureData?>(null);
  Duration? _sendingTime;

  Duration? get sendingTimeLeft => _sendingTime == null
      ? null
      : _sendingTime! * (1 - status.txPercent / 100);

  void sendPicture(PictureData p) {
    _onAir(() {
      _sendingTime = mode?.group == 'APT' ? _aptTime(p.height) : null;
      sendingPicture.value = p;
      final width = engine.pictureSize(status.mode)?.width ?? p.width;
      engine.transmitPicture(p.centredIn(width).rgba);
      unawaited(savePicture(p, sent: true));
    });
  }

  /// The radiogram that is being written.
  final radiogram = <RadiogramPart>[];

  /// Sends [text] with the [pictures] in the places of [pictureMark], and the
  /// callsign before and after it.
  void sendRadiogram(String text, List<OutgoingPicture> pictures) {
    _onAir(() {
      final call = station['mycall']!;
      engine.transmitRadiogram('de $call\n${text}de $call\n', pictures);
      _unsentPictures.clear();
      final entries = <LogEntry>[];
      final texts = text.split(pictureMark);
      for (final p in pictures) {
        final entry = LogEntry.picture(TextKind.tx, p.data);
        _unsentPictures.add(entry);
        unawaited(savePicture(p.data, sent: true, entry: entry));
        if (texts.isNotEmpty) {
          entries.add(LogEntry(TextKind.tx, texts.removeAt(0)));
        }
        entries.add(entry);
      }
      entries.addAll([for (final t in texts) LogEntry(TextKind.tx, t)]);
      unawaited(_saveText(TextGroup.sent, entries, call: qso['CALL']!));
    });
  }

  /// Up to where [log] is in a saved contact, or in a found radiogram.
  final _contactEnd = _LogPosition(), _radiogramEnd = _LogPosition();

  final _savingPictures = <Future<void>>{};

  static final _picMark = RegExp(r'(Sending )?Pic:\d+x\d+C?(p\d)?;');

  /// Keeps [entries] in [texts], once their pictures are saved.
  Future<void> _saveText(
    TextGroup group,
    List<LogEntry> entries, {
    String call = '',
  }) async {
    final modeName = mode?.name ?? '';
    final time = DateTime.now().toUtc();
    if (_savingPictures.isNotEmpty) await Future.wait([..._savingPictures]);
    final parts = <TextPart>[];
    for (final e in entries) {
      final sent = e.kind == TextKind.tx;
      if (e.picture == null) {
        final text = e.text.replaceAll(_picMark, '');
        if (text.trim().isNotEmpty) parts.add(TextPart(text, sent: sent));
      } else if (e.record case final record?) {
        parts.add(TextPart(record.name, sent: record.sent, isPicture: true));
      }
    }
    if (parts.isEmpty) return;
    try {
      texts.add(
        TextRecord(
          group: group,
          time: time,
          mode: modeName,
          call: call,
          parts: parts,
        ),
      );
    } on FileSystemException catch (e) {
      message = 'The text was not saved: ${e.osError?.message ?? e.message}';
      notifyListeners();
    }
  }

  /// Keeps the text on the screen; the user asked for it.
  Future<void> saveLog() => _saveText(
    log.any((e) => e.kind == TextKind.tx)
        ? TextGroup.contact
        : TextGroup.received,
    [for (final e in log) e.copy()],
    call: qso['CALL']!,
  );

  static final _radiogramCall = RegExp(
    r'^de ([A-Z0-9/]{3,})[ \r]*\n',
    multiLine: true,
  );

  /// SignalQuest sends "de" and its callsign on a line before and after each
  /// radiogram.
  void _findRadiogram() {
    if (!radiogramModes.contains(mode?.name)) return;
    final entries = _radiogramEnd.after(log);
    int? first;
    late RegExpMatch start;
    for (final (i, e) in entries.indexed) {
      if (e.kind != TextKind.rx || e.picture != null) continue;
      for (final match in _radiogramCall.allMatches(e.text)) {
        if (first == null || match[1] != start[1]) {
          first = i;
          start = match;
          continue;
        }
        final found = [
          for (var k = first; k <= i; k++)
            entries[k].copy(
              k == first ? start.end : 0,
              k == i ? match.start : null,
            ),
        ];
        if (found.every((e) => e.picture == null && e.text.trim().isEmpty)) {
          // The end of one whose start was not received, and the next start.
          first = i;
          start = match;
          continue;
        }
        _radiogramEnd.moveToEnd(log);
        unawaited(_saveText(TextGroup.received, found, call: match[1]!));
        return;
      }
    }
  }

  /// Clears the received text and returns it for [restoreLog].
  List<LogEntry> clearLog() {
    final old = [...log];
    log.clear();
    raster.value = const [];
    message = secondary = '';
    notifyListeners();
    return old;
  }

  void restoreLog(List<LogEntry> old) {
    log.insertAll(0, old);
    notifyListeners();
  }

  /// Whether the picture screen shows what is sent instead of received.
  final showSentPictures = ValueNotifier(false);

  /// The tab on the screen: 0 for the radio, 1 for pictures, 2 for text.
  final tab = ValueNotifier(0);

  /// The station that sent the last picture. SSTV sends the callsign after
  /// the picture, KG-STV before it.
  String heardCall = '';

  /// The sender of the picture that is shown, or empty.
  String pictureCall = '';

  void _hearCallsign(String call) {
    if (!looksLikeCallsign(call)) return;
    // A callsign that the operator has typed is not replaced.
    if (qso['CALL']!.isEmpty || qso['CALL'] == heardCall) setQso('CALL', call);
    heardCall = pictureCall = call;
    pictures.nameLastReceived(call);
  }

  /// Keeps a copy in the app and in the gallery; the result is shown as status
  /// message.
  Future<void> savePicture(
    PictureData p, {
    bool sent = false,
    PictureSource source = PictureSource.mode,
    LogEntry? entry,
    AptChannels? channels,
  }) {
    late final Future<void> saving;
    saving = _savePicture(
      p,
      sent: sent,
      source: source,
      entry: entry,
      channels: channels,
      inColor: _aptInColor ?? channels?.isColor ?? false,
    ).whenComplete(() => _savingPictures.remove(saving));
    _savingPictures.add(saving);
    return saving;
  }

  Future<void> _savePicture(
    PictureData p, {
    required bool sent,
    required PictureSource source,
    LogEntry? entry,
    AptChannels? channels,
    required bool inColor,
  }) async {
    try {
      final name = await pictures.add(
        p,
        channels: channels,
        inColor: inColor,
        sent: sent,
        // The format of a received SSTV picture is not the chosen one.
        mode: switch (source) {
          PictureSource.sstv => 'SSTV',
          PictureSource.kgstv => 'KG-STV',
          PictureSource.apt => 'APT',
          PictureSource.mode => mode?.name ?? '',
        },
        call: sent
            ? qso['CALL']!
            : source == PictureSource.kgstv
            ? heardCall
            : '',
      );
      message = 'Saved Pictures/SignalQuest/$name';
      entry?.record = pictures
          .list(sent: sent)
          .where((r) => r.name == name)
          .firstOrNull;
      final last = pictures.list(sent: false).firstOrNull;
      if (inBackground && !sent && last != null) {
        await platform.notifyPicture(
          last.description,
          last.file.readAsBytesSync(),
        );
      }
    } on Exception catch (e) {
      message = 'Could not save the picture: $e';
    }
    notifyListeners();
  }

  void setOption(String name, double value) {
    options[name] = value;
    prefs.setDouble(name, value);
    engine.setOption(name, value);
    if (name == 'rsid_rx') _applyReceivers();
    notifyListeners();
  }

  static const minCwSpeed = 5, maxCwSpeed = 60;

  /// Choosing a speed by hand switches matching off, or the next received
  /// character would undo it.
  void setCwSpeed(double wpm) {
    setOption('cw_match', 0);
    setOption('cw_wpm', wpm.clamp(minCwSpeed, maxCwSpeed).toDouble());
  }

  void setCwMatch(bool on) {
    setOption('cw_match', on ? 1 : 0);
    _matchCwSpeed();
  }

  void _matchCwSpeed() {
    final wpm = status.cwRxWpm.toDouble();
    if (options['cw_match'] != 0 &&
        status.state == EngineState.receiving &&
        wpm >= minCwSpeed &&
        wpm <= maxCwSpeed &&
        wpm != options['cw_wpm']) {
      setOption('cw_wpm', wpm);
    }
  }

  Future<Cities>? _cities;

  /// The list is large, so it is only read when needed.
  Future<Cities> cities() =>
      _cities ??= rootBundle.loadString('assets/cities.tsv').then(Cities.parse);

  Future<Regions>? _regions;
  Future<Regions> regions() => _regions ??= () async {
    final names = await rootBundle.loadString('assets/regions.txt');
    return Regions(names, await rootBundle.load('assets/places.bin'));
  }();

  Future<WorldOutline>? _world;
  Future<WorldOutline> world() => _world ??= rootBundle
      .loadString('assets/world.txt')
      .then(WorldOutline.parse);

  late final look = ValueNotifier<AppLook>(
    AppLook.values.asNameMap()[prefs.getString('look')] ?? AppLook.standard,
  );

  void setLook(AppLook value) {
    look.value = value;
    prefs.setString('look', value.name);
  }

  final waterfallColors = ValueNotifier(WaterfallColors.signalQuest);

  void setWaterfallColors(WaterfallColors colors) {
    waterfallColors.value = colors;
    engine.setWaterfallColors(colors.palette);
    unawaited(waterfall.update(status.waterfallSeq, all: true));
    prefs.setString('waterfall_colors', colors.id);
  }

  Future<void> _restoreWaterfallColors() async {
    String saved() =>
        prefs.getString('waterfall_colors') ?? WaterfallColors.defaultId;
    final id = saved();
    if (id == waterfallColors.value.id) return;
    final colors = await WaterfallColors.load(id);
    // Others may have been chosen while the file was read.
    if (id != saved()) return;
    waterfallColors.value = colors;
    engine.setWaterfallColors(waterfallColors.value.palette);
    unawaited(waterfall.update(status.waterfallSeq, all: true));
  }

  late QthStyle qthStyle =
      QthStyle.values.asNameMap()[prefs.getString('qth_style')] ??
      QthStyle.both;

  void setQthStyle(QthStyle style) {
    qthStyle = style;
    prefs.setString('qth_style', style.name);
    notifyListeners();
  }

  String get weatherKey => prefs.getString('weather_key') ?? '';
  void setWeatherKey(String key) {
    prefs.setString('weather_key', cleanWeatherKey(key));
    // The new key should be tried at once.
    prefs.remove('storm_tried');
  }

  late final _weatherCache = WeatherCache(prefs);

  /// The picture for a kind of weather. Each is downloaded only once.
  Future<Uint8List?> weatherIcon(String code) =>
      _weatherPicture(code, () => _weather.icon(code));

  /// OpenWeather's logo, also downloaded only once.
  Future<Uint8List?> weatherLogo() => _weatherPicture('logo', _weather.logo);

  Future<Uint8List?> _weatherPicture(
    String name,
    Future<Uint8List?> Function() download,
  ) async {
    final file = File('${logbook.file.parent.path}/weather/$name.png');
    if (file.existsSync()) return file.readAsBytesSync();
    final png = await download();
    if (png != null) {
      file.parent.createSync(recursive: true);
      file.writeAsBytesSync(png);
    }
    return png;
  }

  /// The current weather at the own locator. Throws a [WeatherException].
  Future<WeatherReport> weather() async {
    final locator = station['myloc']!;
    final point = parseMaidenhead(locator);
    if (point == null) {
      throw const WeatherException('Fill in your locator in Settings first');
    }
    if (weatherKey.isEmpty) {
      throw const WeatherException(
        'Fill in your OpenWeatherMap API key in Settings first',
      );
    }
    if (weatherKeyProblem(weatherKey) case final problem?) {
      throw WeatherException(problem);
    }
    await prefs.reload(); // the background job may have asked
    final now = DateTime.now();
    if (_weatherCache.get(locator, now) case final report?) return report;
    final report = await _weather.fetch(point, weatherKey);
    await _weatherCache.put(locator, report, now);
    return report;
  }

  void setStation(String key, String value) {
    prefs.setString(key, station[key] = value.trim());
    if (key == 'mycall') engine.setCallsign(station[key]!);
    notifyListeners();
  }

  late final storms = StormWatch(
    prefs,
    _stormService,
    (report) => platform.notifyStorm(stormNotice(report)),
  );
  Timer? _stormTimer;

  /// Why the last check for thunderstorms failed; empty if it did not.
  String stormError = '';

  Future<void> setStormWatch({required bool on}) async {
    await storms.setEnabled(value: on);
    stormError = '';
    notifyListeners();
    await platform.watchStorms(on: on);
    _watchStorms();
  }

  /// Checks now and then every few minutes, while the app runs.
  void _watchStorms() {
    _stormTimer?.cancel();
    _stormTimer = null;
    if (!storms.enabled) return;
    _stormTimer = Timer.periodic(
      const Duration(minutes: 1),
      (_) => unawaited(checkStorms()),
    );
    unawaited(checkStorms());
  }

  /// Only asks OpenWeatherMap if the last answer is old, or with [force].
  Future<void> checkStorms({bool force = false}) async {
    try {
      await storms.check(force: force);
      stormError = '';
    } on WeatherException catch (e) {
      stormError = e.message;
    } on Exception {
      stormError = 'Could not check for thunderstorms';
    }
    notifyListeners();
  }

  /// An empty map means that the user skipped it.
  void finishSetup(Map<String, String> values) {
    if (values.isEmpty) prefs.setBool('setup_skipped', true);
    values.forEach(setStation);
    needsSetup = false;
    notifyListeners();
  }

  void setMacros(List<Macro> list) {
    macros = list;
    prefs.setString(
      'macros',
      jsonEncode([
        for (final m in list) {'name': m.name, 'text': m.text},
      ]),
    );
    notifyListeners();
  }

  void setQso(String field, String value) {
    final v = value.trim();
    if (field == 'CALL') {
      if (v.isEmpty) qsoStart = null;
      if (v.isNotEmpty && qso['CALL']!.isEmpty) {
        qsoStart = DateTime.now().toUtc();
      }
    }
    qso[field] = v;
  }

  void clearQso() {
    qso
      ..clear()
      ..addAll({
        'CALL': '',
        'RST_SENT': '599',
        'RST_RCVD': '599',
        'NAME': '',
        'QTH': '',
        'GRIDSQUARE': '',
        'COUNTRY': '',
        'FREQ': rig.frequency == null
            ? prefs.getString('frequency') ?? ''
            : megahertz(rig.frequency!),
        'NOTES': '',
      });
    qsoStart = null;
  }

  /// Adds the contact in progress to the logbook, with the mode and the
  /// station data of this moment.
  void logQso(Contact fields) {
    unawaited(
      _saveText(TextGroup.contact, [
        for (final e in _contactEnd.after(log)) e.copy(),
      ], call: fields['CALL'] ?? ''),
    );
    _contactEnd.moveToEnd(log);
    final power = RegExp(r'[0-9.]+').stringMatch(station['mypower']!) ?? '';
    final now = DateTime.now().toUtc();
    logbook.contacts.add({
      ...fields,
      'QSO_DATE_OFF': adifDate(now),
      'TIME_OFF': adifTime(now),
      for (final f in stationFields) f.adif: station[f.key]!,
      'MY_CNTY': adifCounty(station),
      'TX_PWR': power,
    });
    logbook.save();
    prefs.setString('frequency', fields['FREQ'] ?? '');
    clearQso();
    notifyListeners();
  }

  void replaceContact(int index, Contact? fields) {
    if (fields == null) {
      logbook.contacts.removeAt(index);
    } else {
      logbook.contacts[index] = fields;
    }
    logbook.save();
    notifyListeners();
  }

  AudioPort _savedPort(String key) =>
      AudioPort.values.asNameMap()[prefs.getString(key)] ?? AudioPort.auto;

  /// Without a connected headset, Bluetooth works like Automatic.
  AudioDevice? audioDevice({required bool input}) {
    final port = input ? inputPort : outputPort;
    return findDevice(audioDevices, port, input: input) ??
        (port == AudioPort.bluetooth
            ? findDevice(audioDevices, AudioPort.auto, input: input)
            : null);
  }

  /// Automatic leaves it to Android when no known device is found. A chosen
  /// cable is never replaced by another connector.
  int _deviceId({required bool input}) =>
      audioDevice(input: input)?.id ??
      switch (input ? inputPort : outputPort) {
        AudioPort.auto || AudioPort.bluetooth => 0,
        _ => -1,
      };

  /// The chosen connector that has nothing plugged in, if any.
  AudioPort? missingPort({required bool input}) =>
      _deviceId(input: input) < 0 ? (input ? inputPort : outputPort) : null;

  Future<void> refreshAudioDevices() async {
    await platform.useBluetoothMicrophone(
      on: _started && inputPort == AudioPort.bluetooth,
    );
    audioDevices = await platform.audioDevices();
    _applyAudio();
  }

  void setAudioPort(AudioPort port, {required bool input}) {
    if (input) {
      inputPort = port;
    } else {
      outputPort = port;
    }
    prefs.setString(input ? 'audio_in' : 'audio_out', port.name);
    _applyAudio();
    // The other way of a headset may have to be used now.
    unawaited(refreshAudioDevices());
  }

  void _applyAudio() {
    engine
      ..setAudioDevices(_deviceId(input: true), _deviceId(input: false))
      ..setOneSide(on: audioDevice(input: false)?.manySpeakers ?? false)
      ..setUnprocessed(on: audioDevice(input: true)?.unprocessed ?? false);
    notifyListeners();
  }

  /// Sends [text]. Details saved by older versions, or read from a logbook
  /// file, may still hold other characters, so they are removed here.
  /// Returns false if the radio did not transmit.
  Future<bool> transmit(String text) =>
      _onAir(() => engine.transmit(ascii(text), end: true));

  Expansion expand(String template, {String weather = ''}) {
    final now = DateTime.now().toUtc();
    final values = {
      for (final f in stationFields) f.tag: station[f.key]!,
      '<CALL>': qso['CALL']!,
      '<NAME>': qso['NAME']!,
      '<QTH>': qso['QTH']!,
      '<LOC>': qso['GRIDSQUARE']!,
      '<RST>': qso['RST_SENT']!,
      '<MYRST>': qso['RST_RCVD']!,
      '<FREQ>': qso['FREQ']!,
      '<MODE>': mode?.name ?? '',
      '<ZDT>': '${now.toIso8601String().substring(0, 16)}Z',
      weatherTag: weather,
    };
    return expandMacro(qthStyle.apply(template, values), values);
  }

  @override
  void dispose() {
    stop();
    rig
      ..removeListener(_onRig)
      ..dispose();
    _stormTimer?.cancel();
    waterfall.dispose();
    spectrum.dispose();
    live.dispose();
    sendingPicture.dispose();
    logChanged.dispose();
    raster.dispose();
    picture.dispose();
    composer.dispose();
    showSentPictures.dispose();
    tab.dispose();
    pictures.dispose();
    receivedFile.dispose();
    super.dispose();
  }
}

class OutgoingFile {
  OutgoingFile(this.name, this.length);
  final String name;

  /// Characters to send, and sent so far.
  final int length;
  int sent = 0;

  /// Whether the transmitter has begun, and how often it had not when asked.
  bool started = false;
  int unstartedPolls = 0;

  double get progress => (sent / length).clamp(0, 1);
}

/// A file in the app's storage; its name there starts with the date and time.
class ReceivedFile {
  const ReceivedFile(this.file);
  final File file;

  String get _stored => file.uri.pathSegments.last;
  static const _prefix = 'YYYYMMDD_HHMMSS_'.length;

  String get name => _stored.substring(_prefix);
  String get time {
    final s = _stored;
    return '${s.substring(0, 4)}-${s.substring(4, 6)}-${s.substring(6, 8)} '
        '${s.substring(9, 11)}:${s.substring(11, 13)}';
  }
}
