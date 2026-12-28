// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:math' show Random;
import 'dart:ui' as ui;

import 'package:signalquest/ascii.dart';
import 'package:signalquest/controller.dart';
import 'package:signalquest/engine.dart';
import 'package:signalquest/file_transfer.dart';
import 'package:signalquest/home.dart';
import 'package:signalquest/licenses.dart';
import 'package:signalquest/logbook.dart';
import 'package:signalquest/station.dart';
import 'package:signalquest/storm.dart';
import 'package:signalquest/updates.dart';
import 'package:signalquest/weather.dart';
import 'package:signalquest/weather_sheet.dart';
import 'package:signalquest/positioning.dart';
import 'package:signalquest/mode_picker.dart';
import 'package:signalquest/rig.dart';
import 'package:signalquest/locator.dart';
import 'package:signalquest/files_page.dart';
import 'package:signalquest/look.dart';
import 'package:signalquest/macros.dart';
import 'package:signalquest/main.dart';
import 'package:signalquest/picture_composer.dart';
import 'package:signalquest/radiogram_page.dart';
import 'package:signalquest/picture_gallery.dart';
import 'package:signalquest/picture_store.dart';
import 'package:signalquest/picture_view.dart';
import 'package:signalquest/text_store.dart';
import 'package:signalquest/texts_page.dart';
import 'package:signalquest/waterfall.dart';
import 'package:signalquest/waterfall_colors.dart';
import 'package:signalquest/waterfall_image.dart';
import 'package:signalquest/platform.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A radio that is always connected, but slow to switch.
class FakeRig extends Rig {
  FakeRig(super.prefs, this.calls) {
    enabled = connected = true;
    host = 'shack';
    frequency = 14070000;
    mode = 'PKTUSB';
  }
  final List<String> calls;
  String? failure;

  @override
  void start() {}
  @override
  Future<void> stop() async {}
  @override
  Future<String?> setPtt({required bool on}) async {
    calls.add('ptt $on');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    return failure;
  }

  @override
  Future<String?> setFrequency(int hz) async {
    calls.add('rig $hz');
    frequency = hz;
    notifyListeners();
    return null;
  }

  void lose() {
    connected = false;
    notifyListeners();
  }
}

class FakeEngine implements Engine {
  /// Of received pictures.
  int brightness = 0;
  final calls = <String>[];
  final text = <TextRun>[];
  var next = const StatusSnapshot(
    state: EngineState.receiving,
    mode: 1,
    bandwidth: 31,
    inputOk: true,
  );

  @override
  final modes = const [
    Mode(1, 'BPSK-31', 'PSK', adif: 'PSK', adifSubmode: 'PSK31'),
    Mode(2, 'BPSK-63', 'PSK'),
    Mode(3, 'RTTY', 'RTTY'),
    Mode(4, 'WEFAX-IOC576', 'WEFAX', canTransmit: false),
    Mode(6, 'CW', 'CW', adif: 'CW'),
    Mode(7, 'Martin 1', 'SSTV'),
    Mode(8, 'MSK', 'KG-STV'),
    Mode(11, 'NOAA APT', 'APT'),
    Mode(12, 'APT colour', 'APT'),
    Mode(10, 'MFSK-32', 'MFSK'),
    Mode(5, 'Freq Analysis', 'Measurement', canTransmit: false),
    Mode(9, 'NULL', 'Waterfall only', canTransmit: false),
  ];
  @override
  void start(int input, int output) => calls
    ..add('start')
    ..add('audio $input $output');
  @override
  void stop() => calls.add('stop');
  @override
  void setAudioDevices(int input, int output) =>
      calls.add('audio $input $output');
  @override
  void setOneSide({required bool on}) => oneSide = on;
  @override
  void setUnprocessed({required bool on}) => unprocessed = on;
  bool unprocessed = false;
  bool oneSide = false;
  @override
  void setMode(int id) => calls.add('mode $id');
  @override
  void setFrequency(double hz) => calls.add('freq ${hz.round()}');
  @override
  void transmit(String text, {required bool end}) => calls.add('tx $text');
  @override
  void setCallsign(String call) => calls.add('call $call');
  @override
  void fax({required bool receive}) => calls.add('fax $receive');
  @override
  ({int width, int height})? pictureSize(int mode) => mode == 7 || mode == 8
      ? (width: 320, height: 256)
      : mode == 11 || mode == 12
      ? (width: 909, height: 0)
      : null;
  @override
  void transmitPicture(Uint8List rgba) => calls.add('picture ${rgba.length}');
  @override
  void transmitRadiogram(String text, List<OutgoingPicture> pictures) => calls
    ..add('radiogram $text')
    ..addAll([
      for (final p in pictures)
        '${p.data.width}x${p.data.height} ${p.color} ${p.samples}',
    ]);
  @override
  void tune() => calls.add('tune');
  @override
  void receive({required bool immediate}) => calls.add('rx $immediate');
  @override
  void setOption(String name, double value) => calls.add('$name $value');
  @override
  StatusSnapshot status() => next;
  @override
  List<TextRun> readText() {
    final r = [...text];
    text.clear();
    return r;
  }

  @override
  Uint8List spectrum(WaterfallRange range) =>
      Uint8List(waterfallWidth)..fillRange(300, 310, 255);

  @override
  ({int total, Uint8List rgba}) waterfall(int rows, WaterfallRange range) {
    waterfallRows.add(rows);
    return (
      total: next.waterfallSeq,
      rgba: Uint8List(waterfallWidth * rows * 4),
    );
  }

  final waterfallRows = <int>[];
  Uint8List palette = Uint8List(0);
  @override
  void setWaterfallColors(Uint8List palette) => this.palette = palette;
  @override
  RasterColumns readRaster() => RasterColumns(0, Uint8List(0));
  @override
  Uint8List picture(int width, int height) =>
      Uint8List(width * height * 4)
        ..fillRange(0, width * height * 4, brightness);
  AptChannels? channels;
  @override
  AptChannels? aptChannels({required bool saved}) => channels;
  @override
  PictureData renderApt(AptChannels channels, {required bool color}) {
    final width = color ? 909 : 1818;
    return PictureData(
      width,
      channels.height,
      Uint8List(width * channels.height * 4)..fillRange(0, 4, 200),
    );
  }

  @override
  Uint8List savedPicture(int width, int height) => picture(width, height);
  @override
  Future<JpegFile?> makeJpeg(
    PictureData picture, {
    required int maxBytes,
    required bool progressive,
  }) async {
    calls.add('jpeg ${picture.width} $maxBytes $progressive');
    return JpegFile(Uint8List(maxBytes ~/ 2), 40, 30);
  }
}

class FakeUpdates extends UpdateService {
  FakeUpdates(this.version);
  final Version? version;
  int checks = 0;
  @override
  Future<Version?> latest() async {
    checks++;
    return version;
  }
}

class FakePlatform extends Platform {
  @override
  Future<String> appVersion() async => '1.0.9';
  final pages = <String>[];
  @override
  Future<bool> openPage(String url) async {
    pages.add(url);
    return true;
  }

  FakePlatform({this.granted = true});
  bool granted;
  int permissionRounds = 0;
  @override
  Future<void> requestPermissions() async => permissionRounds++;
  @override
  Future<bool> requestMicrophone() async => granted;
  @override
  Future<List<AudioDevice>> audioDevices() async => devices;
  @override
  void listen({
    required void Function() devicesChanged,
    required void Function() receptionStopped,
  }) {
    plugged = devicesChanged;
    stopped = receptionStopped;
  }

  void Function()? stopped;
  final reception = <String>[];
  final stormNotices = <Map<String, Object>?>[];
  bool? watching;
  @override
  Future<void> watchStorms({required bool on}) async => watching = on;
  @override
  Future<void> notifyStorm(Map<String, Object>? notice) async =>
      stormNotices.add(notice);
  @override
  Future<bool> startReception(String text) async {
    reception.add('start $text');
    return true;
  }

  @override
  Future<void> updateReception(String text) async => reception.add(text);
  @override
  Future<void> stopReception() async => reception.add('stop');
  @override
  Future<void> notifyPicture(String text, Uint8List png) async =>
      reception.add('picture');

  void Function()? plugged;
  bool bluetoothMicrophone = false;
  @override
  Future<void> useBluetoothMicrophone({required bool on}) async =>
      bluetoothMicrophone = on;

  static const builtIn = [
    AudioDevice(1, AudioPort.phone, 'mic', input: true),
    AudioDevice(2, AudioPort.phone, 'speaker', input: false),
  ];
  List<AudioDevice> devices = builtIn;

  final files = <String, String>{};
  final pictures = <String>[];
  PickedFile? picked;
  @override
  Future<PickedFile?> pickFile(int maxSize) async => picked;

  @override
  Future<bool> saveFile(String name, Uint8List bytes) async {
    files[name] = utf8.decode(bytes);
    return true;
  }

  Uint8List? photo;
  @override
  Future<Uint8List?> takePicture() async => photo;
  @override
  Future<Uint8List?> pickPicture() async => photo;
  @override
  Future<Uint8List> encodePng(Uint8List rgba, int w, int h) async =>
      utf8.encode('$w x $h');
  @override
  Future<void> savePicture(String name, Uint8List png) async =>
      pictures.add('${name.split('_').take(2).join('_')} ${utf8.decode(png)}');
}

class FakePositioning extends Positioning {
  final sink = StreamController<Map<Object?, Object?>>();
  @override
  Future<bool> requestPermission() async => true;
  @override
  Stream<Map<Object?, Object?>> events() => sink.stream;
}

class FakeStorms extends StormService {
  StormData data = const StormData();
  int fetches = 0;
  WeatherException? error;
  @override
  Future<StormData> fetch(
    GeoPoint point,
    String apiKey, {
    WeatherReport? here,
  }) async {
    fetches++;
    if (error case final e?) throw e;
    return data;
  }
}

class FakeWeather extends WeatherService {
  int fetches = 0;
  int icons = 0;
  @override
  Future<Uint8List?> icon(String code) async {
    icons++;
    return null;
  }

  @override
  Future<Uint8List?> logo() async => null;

  WeatherException? error;
  @override
  Future<WeatherReport> fetch(GeoPoint point, String apiKey) async {
    fetches++;
    if (error case final e?) throw e;
    return WeatherReport.fromJson(const {
      'weather': [
        {'id': 800, 'description': 'clear sky', 'icon': '01n'},
      ],
      'main': {'temp': 12.4},
      'wind': {'speed': 4, 'deg': 320},
    });
  }
}

void main() {
  late FakeEngine engine;
  late Controller controller;
  late FakePlatform platform;
  late FakeStorms storms;
  late File logFile;
  late FakePositioning positioning;
  late FakeWeather weather;
  late FakeUpdates updates;

  Future<void> launch(
    WidgetTester tester, {
    Map<String, Object> prefs = const {'setup_skipped': true},
    bool microphone = true,
    Rig Function(SharedPreferences prefs)? rig,
    Version? latest,
  }) async {
    tester.view.physicalSize = const Size(1220, 2712);
    tester.view.devicePixelRatio = 2.8;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues(prefs);
    // A file being read by a finished test would never arrive.
    rootBundle.clear();
    engine = FakeEngine();
    platform = FakePlatform(granted: microphone);
    final dir = Directory.systemTemp.createTempSync('fldigi_test');
    addTearDown(() => dir.deleteSync(recursive: true));
    logFile = File('${dir.path}/logbook.adi');
    controller = Controller(
      engine,
      platform,
      await SharedPreferences.getInstance(),
      Logbook(logFile),
      positioning: positioning = FakePositioning(),
      weather: weather = FakeWeather(),
      stormService: storms = FakeStorms(),
      updates: updates = FakeUpdates(latest),
      rig: rig?.call(await SharedPreferences.getInstance()),
    );
    await tester.pumpWidget(SignalQuestApp(controller: controller));
    await tester.pump(const Duration(milliseconds: 100));
    addTearDown(controller.stop);
  }

  Future<void> finish(WidgetTester tester) async {
    controller.stop();
    await tester.pump();
  }

  test('versions are compared as numbers', () {
    Version v(String s) => Version.parse(s)!;
    expect(v('v1.0.10').compareTo(v('1.0.9')), 1);
    expect(v('1.2.0').compareTo(v('1.10.0')), -1);
    expect(v('2.0.0').compareTo(v('1.9.9')), 1);
    expect(v('1.0.5').compareTo(v('v1.0.5')), 0);
    for (final s in ['', '1.0', 'v1.0.5-beta', 'v1.0.5/../x', 'nightly']) {
      expect(Version.parse(s), isNull);
    }
    expect('${UpdateService.parse('{"tag_name": "v1.0.6"}')}', '1.0.6');
    for (final s in ['', '[]', '{}', '{"tag_name": 5}', '<html>']) {
      expect(UpdateService.parse(s), isNull);
    }
  });

  testWidgets('a newer version is offered once per start', (tester) async {
    await launch(tester, latest: const Version(1, 0, 10));
    await tester.pump();
    expect(find.text('Version 1.0.10 is available'), findsOne);
    await tester.tap(find.text('Open'));
    await tester.pump();
    expect(platform.pages, [
      'https://github.com/MihajloPi/SignalQuest/releases/tag/v1.0.10',
    ]);
    expect(find.textContaining('is available'), findsNothing);
    expect(updates.checks, 1);
    await finish(tester);
  });

  testWidgets('the update check can be turned off', (tester) async {
    await launch(
      tester,
      prefs: {'setup_skipped': true, 'check_updates': false},
      latest: const Version(9, 0, 0),
    );
    await tester.pump();
    expect(updates.checks, 0);
    controller.setCheckForUpdates(true);
    await tester.pump();
    await tester.pump();
    expect(find.text('Version 9.0.0 is available'), findsOne);
    controller.setCheckForUpdates(false);
    await tester.pump();
    expect(find.textContaining('is available'), findsNothing);
    expect(controller.prefs.getBool('check_updates'), isFalse);
    await finish(tester);
  });

  testWidgets('the installed version is not offered', (tester) async {
    await launch(tester, latest: const Version(1, 0, 9));
    await tester.pump();
    expect(updates.checks, 1);
    expect(find.textContaining('is available'), findsNothing);
    await finish(tester);
  });

  test('level meter is logarithmic', () {
    expect(levelBar(0), 0);
    expect(levelBar(0.0316), closeTo(0.5, 0.01));
    expect(levelBar(1), 1);
  });

  testWidgets('the licences of all included work can be read', (tester) async {
    registerLicenses();
    final packages = <String>{};
    await tester.runAsync(() async {
      await for (final entry in LicenseRegistry.licenses) {
        if (entry.paragraphs.isNotEmpty) packages.addAll(entry.packages);
      }
    });
    expect(
      packages,
      containsAll([
        ...['fldigi', 'MMSSTV', 'Open KG-STV', 'tiniconv', 'GeoNames'],
        ...['AndroidX', 'Kotlin', 'Okio', 'Protocol Buffers'],
      ]),
    );
  });

  testWidgets('received text is shown, backspace corrects it', (tester) async {
    await launch(tester);
    engine.text.addAll(const [
      TextRun(TextKind.rx, 'CQ de Y'),
      TextRun(TextKind.rx, 'X\bU7TST\r\n'),
    ]);
    await tester.pump(const Duration(milliseconds: 100));
    expect(controller.log.single.text, 'CQ de YU7TST\n');
    expect(find.textContaining('CQ de YU7TST', findRichText: true), findsOne);
    await finish(tester);
  });

  testWidgets('send transmits and becomes stop', (tester) async {
    await launch(tester);
    await tester.enterText(find.byKey(const Key('tx')), 'hello');
    await tester.tap(find.byKey(const Key('send')));
    expect(engine.calls, contains('tx hello\n'));

    engine.next = const StatusSnapshot(
      state: EngineState.transmitting,
      mode: 1,
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byKey(const Key('stop')));
    expect(engine.calls.last, 'rx true');
    await finish(tester);
  });

  testWidgets('macros refuse to send incomplete calls', (tester) async {
    await launch(tester);
    await tester.tap(find.text('CQ'));
    await tester.pump();
    expect(engine.calls.where((c) => c.startsWith('tx ')), isEmpty);
    expect(find.text('Fill in your station details first'), findsOne);

    controller.setStation('mycall', 'YU7TST');
    await tester.tap(find.text('CQ'));
    expect(engine.calls.last, 'tx CQ CQ CQ de YU7TST YU7TST YU7TST pse k\n');
    await finish(tester);
  });

  testWidgets('tapping the waterfall tunes', (tester) async {
    await launch(tester);
    await tester.tap(find.bySemanticsLabel('Waterfall, tap to tune'));
    expect(engine.calls.last, 'freq 1350');
    await finish(tester);
  });

  testWidgets('mode picker selects a mode', (tester) async {
    await launch(tester);
    await tester.tap(find.byKey(const Key('mode')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('BPSK-63'));
    await tester.pump(const Duration(seconds: 1));
    expect(engine.calls.last, 'mode 2');
    await finish(tester);
  });

  testWidgets('mode change clears status and keeps the keyboard closed', (
    tester,
  ) async {
    await launch(tester);
    engine.text.add(const TextRun(TextKind.status, '45 /170'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('45 /170'), findsOne);

    await tester.tap(find.byKey(const Key('tx')));
    await tester.pump();
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.tap(find.byKey(const Key('mode')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('BPSK-63'));
    engine.next = const StatusSnapshot(state: EngineState.receiving, mode: 2);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('45 /170'), findsNothing);
    expect(tester.testTextInput.isVisible, isFalse);
    await finish(tester);
  });

  testWidgets('saved mode and settings are restored', (tester) async {
    await launch(
      tester,
      prefs: {'mode': 3, 'cw_wpm': 25.0, 'setup_skipped': true},
    );
    expect(
      engine.calls,
      containsAllInOrder(['mode 3', 'cw_wpm 25.0', 'start']),
    );
    await finish(tester);
  });

  testWidgets('without the microphone the engine is not started', (
    tester,
  ) async {
    await launch(tester, microphone: false);
    expect(engine.calls, isNot(contains('start')));
    expect(find.text('Allow'), findsOne);
  });

  testWidgets('going to the background stops the engine', (tester) async {
    await launch(tester);
    for (final s in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    expect(engine.calls.last, 'stop');
    for (final s in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await tester.pump(const Duration(milliseconds: 100));
    expect(engine.calls.sublist(engine.calls.length - 2), [
      'start',
      'audio 1 2',
    ]);
    await finish(tester);
  });

  testWidgets('reverse is visible while on and can be turned off', (
    tester,
  ) async {
    await launch(tester, prefs: {'reverse': 1.0, 'setup_skipped': true});
    await tester.tap(find.text('REV'));
    await tester.pump();
    expect(engine.calls.last, 'reverse 0.0');
    expect(find.text('REV'), findsNothing);
    await finish(tester);
  });

  testWidgets('settings page changes options', (tester) async {
    await launch(tester);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.scrollUntilVisible(
      find.text('AFC'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('AFC'));
    expect(engine.calls.last, 'afc 0.0');
    await finish(tester);
  });

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('first start asks for the station, then never again', (
    tester,
  ) async {
    await launch(tester, prefs: {});
    expect(find.text('Your station'), findsOne);
    expect(engine.calls, isNot(contains('start')));

    await tester.tap(find.text('Continue')); // disabled without a callsign
    await tester.pump();
    expect(find.text('Your station'), findsOne);

    await tester.enterText(find.byKey(const Key('mycall')), 'n0call');
    await tester.enterText(find.byKey(const Key('myrig')), 'IC-7300');
    await tester.pump();
    await tester.tap(find.text('Continue'));
    await settle(tester);
    expect(find.text('Your station'), findsNothing);
    expect(engine.calls, containsAllInOrder(['call N0CALL', 'start']));
    expect(controller.prefs.getString('mycall'), 'N0CALL');
    expect(controller.prefs.getString('myrig'), 'IC-7300');
    await finish(tester);
  });

  test('formatters keep only what can be sent', () {
    expect(const CallsignFormatter().clean('n0 call/pЦ'), 'N0CALL/P');
    expect(
      const AsciiFormatter().clean('Žika, Niš: 5W\n“73” Ћ~'),
      'ika, Ni: 5W\n73 ~',
    );
  });

  testWidgets('only ASCII is accepted and sent', (tester) async {
    await launch(tester, prefs: {'mycall': 'N0CALL', 'myname': 'Žika'});
    await tester.enterText(find.byKey(const Key('tx')), 'abc Ниш š 1');
    await tester.pump();
    expect(find.text('abc   1'), findsOne);
    expect(find.textContaining('Only ASCII'), findsOne);
    await tester.enterText(find.byType(TextField).first, 'n1цtst');
    await tester.pump();
    expect(controller.qso['CALL'], 'N1TST');

    // A name saved by an older version
    controller.transmit(controller.expand('Name <MYNAME>').text);
    expect(engine.calls.last, 'tx Name ika');
    await finish(tester);
  });

  testWidgets('skipping the station page is remembered', (tester) async {
    await launch(tester, prefs: {});
    await tester.tap(find.text('Skip, receive only'));
    await settle(tester);
    expect(find.byKey(const Key('tx')), findsOne);
    expect(controller.prefs.getBool('setup_skipped'), isTrue);
    await finish(tester);
  });

  testWidgets('clear empties the text and can be undone', (tester) async {
    await launch(tester);
    expect(find.text('Clear'), findsNothing);
    engine.text.add(const TextRun(TextKind.rx, 'old text'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('Clear'));
    await settle(tester);
    expect(controller.log, isEmpty);
    await tester.tap(find.text('Undo'));
    await tester.pump();
    expect(controller.log.single.text, 'old text');
    await finish(tester);
  });

  test('brag macro uses the station and drops what is not set', () {
    final brag = defaultMacros.firstWhere((m) => m.name == 'Brag').text;
    final values = {
      '<CALL>': 'N1TST',
      '<MYCALL>': 'N0CALL',
      '<MYRIG>': 'IC-7300',
      '<TX_PWR>': '50',
      '<MYANT>': 'dipole',
      '<MYQTH>': '',
      '<MYLOC>': '',
    };
    final e = expandMacro(brag, values);
    expect(e.missing, Missing.nothing);
    expect(
      e.text,
      'N1TST de N0CALL\nRig: IC-7300\nPower: 50 W\nAnt: dipole\n'
      'Software: SignalQuest on Android\nBTU N1TST de N0CALL k\n',
    );
    expect(
      expandMacro(brag, {...values, '<CALL>': ''}).missing,
      Missing.theirCall,
    );
  });

  testWidgets('macros can be edited and are kept', (tester) async {
    await launch(tester);
    await tester.ensureVisible(find.text('73'));
    await tester.longPress(find.text('73'));
    await settle(tester);
    await tester.enterText(find.byKey(const Key('macro text')), 'bye ');
    await tester.tap(find.text('Rig'));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await settle(tester);
    expect(controller.macros.last.text, 'bye <MYRIG>');
    expect((jsonDecode(controller.prefs.getString('macros')!) as List).last, {
      'name': '73',
      'text': 'bye <MYRIG>',
    });
    await finish(tester);
  });

  testWidgets('a contact is logged, stored and exported', (tester) async {
    await launch(
      tester,
      prefs: {'mycall': 'N0CALL', 'mypower': '50 W', 'myrig': 'IC-7300'},
    );
    await tester.enterText(find.byType(TextField).first, 'n1tst');
    await tester.tap(find.byTooltip('Log this contact'));
    await settle(tester);
    await tester.enterText(find.byKey(const Key('NAME')), 'Zika');
    await tester.enterText(find.byKey(const Key('FREQ')), 'abc');
    await tester.enterText(find.byKey(const Key('when')), '2026-02-30 10:00');
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(find.text('Not a frequency'), findsOne);
    expect(find.text('Use YYYY-MM-DD HH:MM'), findsOne);
    expect(controller.logbook.contacts, isEmpty);

    await tester.enterText(find.byKey(const Key('FREQ')), '14,070');
    await tester.enterText(find.byKey(const Key('when')), '2026-02-28 10:05');
    await tester.tap(find.text('Save'));
    await settle(tester);
    expect(controller.qso['CALL'], ''); // ready for the next one

    final stored = Logbook(logFile).contacts.single;
    expect(
      stored,
      controller.logbook.contacts.single..removeWhere((_, v) => v.isEmpty),
    );
    expect(stored, containsPair('CALL', 'N1TST'));
    expect(stored, containsPair('NAME', 'Zika'));
    expect(stored, containsPair('FREQ', '14.070'));
    expect(stored, containsPair('BAND', '20m'));
    expect(stored, containsPair('MODE', 'PSK'));
    expect(stored, containsPair('SUBMODE', 'PSK31'));
    expect(stored, containsPair('QSO_DATE', '20260228'));
    expect(stored, containsPair('TIME_ON', '100500'));
    expect(stored, containsPair('RST_SENT', '599'));
    expect(stored, containsPair('TX_PWR', '50'));
    expect(stored, containsPair('MY_RIG', 'IC-7300'));
    expect(stored, containsPair('STATION_CALLSIGN', 'N0CALL'));

    await tester.tap(find.byTooltip('Logbook'));
    await settle(tester);
    expect(find.text('N1TST  Zika'), findsOne);
    await tester.tap(find.byTooltip('Export ADIF'));
    await settle(tester);
    await tester.tap(find.text('Save ADIF file'));
    await settle(tester);
    final text = platform.files.values.single;
    expect(platform.files.keys.single, endsWith('.adi'));
    expect(text, contains('<NAME:4>Zika'));
    expect(text, contains('<EOH>'));
    expect(text.trim(), endsWith('<EOR>'));

    await tester.tap(find.text('N1TST  Zika'));
    await settle(tester);
    await tester.tap(find.byTooltip('Delete'));
    await settle(tester);
    await tester.tap(find.text('Delete'));
    await settle(tester);
    expect(Logbook(logFile).contacts, isEmpty);
    await finish(tester);
  });

  testWidgets('receive-only modes cannot transmit; faxes are saved', (
    tester,
  ) async {
    await launch(tester);
    engine.next = const StatusSnapshot(
      state: EngineState.receiving,
      mode: 4,
      inputOk: true,
      savedSeq: 1,
      savedWidth: 20,
      savedHeight: 10,
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(find.byKey(const Key('tx')), findsNothing);
    expect(find.text('CQ'), findsNothing);
    expect(platform.pictures, ['SignalQuest_RX 20 x 10']);
    await tester.tap(find.text('Receive now'));
    expect(engine.calls.last, 'fax true');

    engine.next = const StatusSnapshot(state: EngineState.receiving, mode: 5);
    engine.text.add(const TextRun(TextKind.status, '1502.300 Hz'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('1502.300 Hz'), findsAtLeast(1));
    await finish(tester);
  });

  testWidgets('audio follows the chosen connector', (tester) async {
    await launch(tester);
    expect(engine.calls.last, 'audio 1 2');

    // Automatic prefers what is plugged in
    platform.devices = const [
      ...FakePlatform.builtIn,
      AudioDevice(7, AudioPort.usb, 'USB Audio', input: true),
      AudioDevice(8, AudioPort.usb, 'USB Audio', input: false),
      AudioDevice(9, AudioPort.jack, 'jack', input: false),
    ];
    platform.plugged!();
    await tester.pump();
    expect(engine.calls.last, 'audio 7 8');

    await tester.tap(find.byTooltip('Settings'));
    await settle(tester);
    await tester.scrollUntilVisible(
      find.byKey(const Key('audio_out')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('audio_out')));
    await settle(tester);
    await tester.tap(find.text('USB-C').last);
    await settle(tester);
    expect(controller.prefs.getString('audio_out'), 'usb');

    // Unplugged: the chosen connector is not replaced by the speaker
    platform.devices = FakePlatform.builtIn;
    platform.plugged!();
    await tester.pump();
    expect(engine.calls.last, 'audio 1 -1');
    await tester.pageBack();
    await settle(tester);
    expect(find.text('Audio output: nothing is connected to USB-C'), findsOne);
    await finish(tester);
  });

  testWidgets('ON AIR lights up while transmitting and stops it', (
    tester,
  ) async {
    await launch(tester);
    OnAirLamp lamp() => tester.widget(find.byType(OnAirLamp));
    expect(lamp().on, isFalse);
    await tester.tap(find.byKey(const Key('on air')));
    expect(engine.calls, isNot(contains('rx true')));
    for (final state in [EngineState.transmitting, EngineState.tuning]) {
      engine.next = StatusSnapshot(state: state, mode: 1, outputOk: true);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump();
      expect(lamp().on, isTrue);
    }
    await tester.tap(find.byKey(const Key('on air')));
    expect(engine.calls, contains('rx true'));
    engine.next = const StatusSnapshot(state: EngineState.receiving, mode: 1);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(lamp().on, isFalse);
    await finish(tester);
  });

  testWidgets('better decoded text replaces the last characters', (
    tester,
  ) async {
    await launch(tester);
    String shown() => controller.log.map((e) => e.text).join('|');
    Future<void> hear(List<TextRun> runs) async {
      engine.text.addAll(runs);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump();
    }

    await hear(const [
      TextRun(TextKind.tx, 'HI'),
      TextRun(TextKind.rx, 'OLD É'),
      TextRun(TextKind.control, '<AR>'),
      TextRun(TextKind.rx, ' NST'),
    ]);
    await hear(const [
      TextRun(TextKind.undo, '10'),
      TextRun(TextKind.rx, 'CQ TEST'),
    ]);
    expect(shown(), 'HI|OLDCQ TEST');
    // Never more than was received since the last transmission
    await hear(const [
      TextRun(TextKind.undo, '99'),
      TextRun(TextKind.rx, 'CQ'),
    ]);
    expect(shown(), 'HI|CQ');
    await finish(tester);
  });

  testWidgets('a Bluetooth headset is used when chosen', (tester) async {
    await launch(tester);
    platform.devices = const [
      ...FakePlatform.builtIn,
      AudioDevice(11, AudioPort.bluetooth, 'Headset', input: true),
      AudioDevice(12, AudioPort.bluetooth, 'Headset', input: false),
    ];
    platform.plugged!();
    await tester.pump();
    // Automatic does not send into headphones by surprise.
    expect(engine.calls.last, 'audio 1 2');
    controller.setAudioPort(AudioPort.bluetooth, input: false);
    await tester.pump();
    expect(engine.calls.last, 'audio 1 12');
    expect(platform.bluetoothMicrophone, isFalse);
    controller.setAudioPort(AudioPort.bluetooth, input: true);
    await tester.pump();
    expect(engine.calls.last, 'audio 11 12');
    expect(platform.bluetoothMicrophone, isTrue);
    // Switched off: works like Automatic until it is back
    final connected = platform.devices;
    platform.devices = FakePlatform.builtIn;
    platform.plugged!();
    await tester.pump();
    expect(engine.calls.last, 'audio 1 2');
    expect(controller.missingPort(input: false), isNull);
    platform.devices = connected;
    platform.plugged!();
    await tester.pump();
    expect(engine.calls.last, 'audio 11 12');
    controller.setAudioPort(AudioPort.phone, input: true);
    await tester.pump();
    expect(platform.bluetoothMicrophone, isFalse);
    controller.setAudioPort(AudioPort.bluetooth, input: true);
    await tester.pump();
    await finish(tester);
    expect(platform.bluetoothMicrophone, isFalse);
  });

  testWidgets('CW speed follows the other station unless set by hand', (
    tester,
  ) async {
    await launch(tester);
    Future<void> hear(int wpm, [EngineState s = EngineState.receiving]) async {
      engine.next = StatusSnapshot(state: s, mode: 6, cwRxWpm: wpm);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump();
    }

    await hear(0);
    expect(find.text('Send 18 WPM'), findsOne);
    await hear(25);
    expect(find.text('Send 25 WPM'), findsOne);
    expect(find.text('Heard 25'), findsOne);
    await hear(0); // the signal is gone; keep the speed
    expect(controller.options['cw_wpm'], 25);
    await hear(30, EngineState.transmitting); // never while sending
    expect(controller.options['cw_wpm'], 25);

    await tester.tap(find.byTooltip('Slower'));
    await hear(30);
    expect(controller.options['cw_wpm'], 24);
    await tester.tap(find.text('Match'));
    await tester.pump();
    expect(find.text('Send 30 WPM'), findsOne);
    await finish(tester);
  });

  test('locators and nearest cities', () {
    const vienna = GeoPoint(48.19, 16.37);
    expect(maidenhead(vienna), 'JN88ee');
    expect(maidenhead(const GeoPoint(-90, -180)), 'AA00aa');
    expect(maidenhead(const GeoPoint(90, 180)), 'RR99xx');
    final back = parseMaidenhead('jn88EE')!;
    expect(distanceKm(back, vienna), lessThan(5));
    expect(parseMaidenhead('KN0'), isNull);
    expect(parseMaidenhead('ZZ00'), isNull);

    final cities = Cities.parse(File('assets/cities.tsv').readAsStringSync());
    expect(cities.describe(vienna), matches(RegExp(r'Vienna$')));
    // 0.0954 degrees south and 0.1311 degrees east: 15 km away.
    expect(
      cities.describe(const GeoPoint(43.2246, 22.0311)),
      anyOf('15km SE from Nis', matches(RegExp(r'^\d+km [NSEW]+ from \w+'))),
    );
  });

  test('positions have a country, state and county', () {
    final regions = Regions(
      File('assets/regions.txt').readAsStringSync(),
      ByteData.sublistView(File('assets/places.bin').readAsBytesSync()),
    );
    String at(double latitude, double longitude) =>
        regions.at(GeoPoint(latitude, longitude))?.description ?? '';
    expect(at(43.32, 21.90), 'Nisava, Central Serbia, Serbia');
    expect(at(25.774, -80.194), 'Miami-Dade, FL, United States');
    expect(at(49.283, -123.121), contains('BC, Canada'));
    expect(at(-33.868, 151.207), contains('NSW, Australia'));
    expect(at(48.137, 11.575), contains('Bavaria, Germany'));
    expect(at(30, -40), ''); // the Atlantic
    // At the date line and the poles.
    expect(at(-16.80, 179.99), contains('Fiji'));
    expect(at(-16.80, -179.99), contains('Fiji'));
    expect(at(90, 0), '');
    expect(at(-90, 0), '');

    // The same as going through all places.
    final random = math.Random(1);
    final data = ByteData.sublistView(
      File('assets/places.bin').readAsBytesSync(),
    );
    final names = File('assets/regions.txt').readAsLinesSync();
    for (var n = 0; n < 40; n++) {
      final p = GeoPoint(
        random.nextDouble() * 120 - 50,
        random.nextDouble() * 360 - 180,
      );
      var best = -1;
      var bestKm = Regions.maxKm;
      for (var i = 0; i < data.lengthInBytes; i += 6) {
        final km = distanceKm(
          p,
          GeoPoint(
            data.getInt16(i, Endian.little) * 90 / 32767,
            data.getInt16(i + 2, Endian.little) * 180 / 32767,
          ),
        );
        if (km < bestKm) {
          bestKm = km;
          best = data.getUint16(i + 4, Endian.little);
        }
      }
      final region = regions.at(p);
      expect(
        region == null
            ? null
            : [region.country, region.state, region.county].join('\t'),
        best < 0 ? null : names[best],
      );
    }
  });

  test('a county in the logbook has its state in the USA', () {
    String county(String country, String state, String county) => adifCounty({
      'mycountry': country,
      'mystate': state,
      'mycounty': county,
    });
    expect(county('United States', 'FL', 'Miami-Dade'), 'FL,Miami-Dade');
    expect(county('United States', 'FL', 'FL,Miami-Dade'), 'FL,Miami-Dade');
    expect(county('United States', 'FL', ''), '');
    expect(county('Serbia', 'Central Serbia', 'Nisava'), 'Nisava');
  });

  test('the place is sent in the chosen form', () {
    const template = 'QTH <MYQTH>\nLoc <MYLOC>\nk';
    String send(QthStyle style, String name, String locator) {
      final values = {'<MYQTH>': name, '<MYLOC>': locator};
      return expandMacro(style.apply(template, values), values).text;
    }

    expect(send(QthStyle.both, 'Nis', 'JN88ee'), 'QTH Nis\nLoc JN88ee\nk');
    expect(send(QthStyle.name, 'Nis', 'JN88ee'), 'QTH Nis\nk');
    expect(send(QthStyle.locator, 'Nis', 'JN88ee'), 'QTH JN88ee\nk');
    expect(send(QthStyle.locator, 'Nis', ''), 'QTH Nis\nk');
    expect(send(QthStyle.name, '', ''), 'k');
    final values = {'<MYLOC>': 'JN88ee'};
    expect(QthStyle.name.apply('Loc <MYLOC>', values), 'Loc <MYLOC>');
  });

  test('weather is one line of ASCII', () {
    final json = jsonDecode(
      '{"weather":[{"description":"clear sky"}],"main":{"temp":11.6,'
      '"humidity":60,"pressure":1015},"wind":{"speed":3.1,"deg":135}}',
    ) as Map<String, Object?>;
    expect(
      describeWeather(json),
      'clear sky, 12C, humidity 60%, 1015 hPa, wind 3 m/s SE',
    );
    expect(describeWeather(const {}), '');
  });

  test('a report has a picture for every kind of weather', () {
    final report = WeatherReport.fromJson(const {
      'weather': [
        {'description': 'light rain', 'icon': '10d'},
      ],
      'main': {'temp': 4.99, 'feels_like': 1.78},
      'dt': 1798200708,
    });
    expect(report.icon, '10d');
    expect(report.temperature, 4.99);
    expect(report.time!.toUtc().year, 2026);
    expect(WeatherReport.fromJson(const {}).temperature, isNull);
    expect(weatherIcon('01d'), Icons.sunny);
    expect(weatherIcon('01n'), Icons.bedtime);
    expect(weatherIcon('13n'), Icons.ac_unit);
    expect(weatherIcon(''), Icons.cloud);
  });

  testWidgets('asks for all permissions once, after the setup', (tester) async {
    await launch(tester, prefs: {});
    expect(find.text('Android will ask you for'), findsOne);
    expect(platform.permissionRounds, 0);
    await tester.tap(find.text('Skip, receive only'));
    await settle(tester);
    expect(platform.permissionRounds, 1);
    controller.stop();
    await controller.start();
    expect(platform.permissionRounds, 1);
    await finish(tester);
  });

  testWidgets('warns of a thunderstorm that comes closer', (tester) async {
    await launch(
      tester,
      prefs: {
        'setup_skipped': true,
        'myloc': 'JN88ee',
        'weather_key': '0a' * 16,
      },
    );
    expect(find.byIcon(Icons.thunderstorm), findsNothing);
    await tester.tap(find.byTooltip('Settings'));
    await settle(tester);
    final button = find.byKey(const Key('storm_watch'));
    await tester.scrollUntilVisible(
      button,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(button);
    await settle(tester);
    await tester.tap(button);
    await settle(tester);
    expect(platform.watching, isTrue);
    expect(platform.stormNotices, isEmpty);
    expect(find.textContaining('No thunderstorm within 75 km'), findsOne);

    storms.data = const StormData(cells: [StormCell(75, 225)]);
    await controller.checkStorms(force: true);
    storms.data = const StormData(cells: [StormCell(50, 225)]);
    await controller.checkStorms(force: true);
    expect(platform.stormNotices, hasLength(2));
    expect(platform.stormNotices.first!['urgent'], isFalse);
    expect(platform.stormNotices.last!['urgent'], isTrue);
    expect(
      platform.stormNotices.last!['text'],
      startsWith('Thunderstorm about 50 km SW, coming closer'),
    );
    await tester.pageBack();
    await settle(tester);
    expect(find.textContaining('about 50 km SW'), findsOne);

    // Within ten minutes nothing is asked again.
    final fetches = storms.fetches;
    await controller.checkStorms();
    await controller.setStormWatch(on: false);
    await controller.setStormWatch(on: true);
    await settle(tester);
    expect(storms.fetches, fetches);

    // A failure keeps the last report.
    storms.error = const WeatherException('No connection');
    await controller.checkStorms(force: true);
    await settle(tester);
    expect(find.textContaining('about 50 km SW'), findsOne);

    storms
      ..error = null
      ..data = const StormData();
    await controller.checkStorms(force: true);
    await settle(tester);
    expect(platform.stormNotices.last, isNull);
    expect(find.byIcon(Icons.thunderstorm), findsNothing);
    await controller.setStormWatch(on: false);
    expect(platform.watching, isFalse);
    await finish(tester);
  });

  testWidgets('shows the weather with the nearest city', (tester) async {
    await launch(tester);
    controller
      ..setStation('myloc', 'JN88ee')
      ..setWeatherKey('0a' * 16);
    await tester.runAsync(controller.cities);
    await tester.tap(find.byTooltip('Settings'));
    await settle(tester);
    final button = find.text('Show the weather now');
    await tester.scrollUntilVisible(
      button,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(button);
    await settle(tester);
    await tester.tap(button);
    await settle(tester);
    // The list of cities was loaded in real time and answers there.
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await settle(tester);
    expect(find.text('12\u00b0C'), findsOne);
    expect(find.text('Clear sky'), findsOne);
    expect(find.byIcon(Icons.bedtime), findsOne);
    expect(find.text('4 m/s NW'), findsOne);
    final place = tester.widget<Text>(find.byKey(const Key('weather place')));
    expect(place.data, contains('Vienna'));
    final credit = find.byKey(const Key('weather credit'));
    await tester.ensureVisible(credit);
    await tester.tap(credit);
    await settle(tester);
    expect(platform.pages, ['https://openweathermap.org']);
    await finish(tester);
  });

  test('modes are divided by what they carry', () {
    ModeKind kind(String group) => ModeKind.of(Mode(1, '', group));
    expect(kind('PSK'), ModeKind.text);
    expect(kind('SSTV'), ModeKind.images);
    expect(kind('WEFAX'), ModeKind.images);
    expect(kind('MFSK'), ModeKind.mixed);
    expect(kind('KG-STV'), ModeKind.mixed);
  });

  testWidgets('an engine stopped by somebody else is restarted', (
    tester,
  ) async {
    await launch(tester);
    int starts() => engine.calls.where((c) => c == 'start').length;
    expect(starts(), 1);
    engine.next = const StatusSnapshot(state: EngineState.stopped, mode: 1);
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
    expect(starts(), 2);
    await finish(tester);
  });

  /// Lets the engine report [status].
  Future<void> report(WidgetTester tester, StatusSnapshot status) async {
    engine.next = status;
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('auto changes to the recognized mode', (tester) async {
    await launch(tester);
    await report(
      tester,
      const StatusSnapshot(state: EngineState.receiving, mode: 1),
    );
    await tester.tap(find.byKey(const Key('auto')));
    await tester.pump();
    expect(engine.calls, containsAllInOrder(['mode 9', 'auto_mode 1.0']));

    // The engine still reports the old mode, which is not a recognized one.
    await report(tester, engine.next);
    expect(controller.autoMode, isTrue);
    await report(
      tester,
      const StatusSnapshot(state: EngineState.receiving, mode: 9),
    );
    expect(controller.waiting, isTrue);
    expect(find.textContaining('Waiting for a signal'), findsOne);
    expect(controller.prefs.getInt('mode'), 1);

    // The engine has recognized RTTY.
    engine.calls.clear();
    await report(
      tester,
      const StatusSnapshot(state: EngineState.receiving, mode: 3, snr: 12),
    );
    expect(controller.autoMode, isFalse);
    expect(engine.calls, contains('auto_mode 0.0'));
    expect(controller.prefs.getInt('mode'), 3);
    controller.expireActivity();
    await report(tester, engine.next);
    expect(engine.calls.where((c) => c.startsWith('mode ')), isEmpty);

    // A mode chosen by hand ends it too.
    await tester.tap(find.byKey(const Key('auto')));
    await tester.pump();
    controller.chooseMode(2);
    expect(controller.autoMode, isFalse);
    expect(engine.calls, containsAllInOrder(['auto_mode 0.0', 'mode 2']));
    await finish(tester);
  });

  testWidgets('auto waits again in the background', (tester) async {
    await launch(
      tester,
      prefs: {'setup_skipped': true, 'background': true, 'auto_mode': true},
    );
    await report(
      tester,
      const StatusSnapshot(state: EngineState.receiving, mode: 9),
    );
    controller.leave();
    expect(controller.inBackground, isTrue);
    expect(engine.calls, contains('auto_mode 2.0'));
    engine
      ..calls.clear()
      ..next = const StatusSnapshot(state: EngineState.receiving, mode: 3);
    await tester.pump(const Duration(seconds: 3));
    expect(controller.autoMode, isTrue);
    controller.expireActivity();
    await tester.pump(const Duration(seconds: 3));
    expect(engine.calls, contains('mode 9'));

    // Back on the screen the app stays in the mode of a new signal.
    engine.next = const StatusSnapshot(state: EngineState.receiving, mode: 9);
    await tester.pump(const Duration(seconds: 3));
    engine.next = const StatusSnapshot(state: EngineState.receiving, mode: 2);
    await tester.pump(const Duration(seconds: 3));
    await controller.enter();
    await report(tester, engine.next);
    expect(controller.autoMode, isFalse);
    expect(controller.status.mode, 2);
    await finish(tester);
  });

  testWidgets('goes on receiving in the background when allowed', (
    tester,
  ) async {
    await launch(tester, prefs: {'setup_skipped': true, 'background': true});
    await report(
      tester,
      const StatusSnapshot(state: EngineState.transmitting, mode: 1),
    );
    expect(platform.reception.first, startsWith('start'));
    expect(platform.reception.last, 'BPSK-31');
    engine.calls.clear();
    controller.leave();
    expect(engine.calls, isNot(contains('stop')));
    // Nobody supervises it there.
    expect(engine.calls, contains('rx true'));
    controller.transmit('x');
    expect(engine.calls.where((c) => c.startsWith('tx')), isEmpty);
    // Only the chosen mode.
    expect(engine.calls, contains('rsid_rx 0.0'));

    await report(
      tester,
      const StatusSnapshot(
        state: EngineState.receiving,
        mode: 1,
        savedSeq: 1,
        savedWidth: 20,
        savedHeight: 10,
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
    expect(platform.reception, contains('picture'));

    await controller.enter();
    expect(engine.calls.last, 'rsid_rx 1.0');
    controller.leave();
    platform.stopped!();
    expect(engine.calls, contains('stop'));
    await finish(tester);
  });

  testWidgets('RSID is on by default', (tester) async {
    await launch(tester);
    expect(engine.calls, containsAll(['rsid_rx 1.0', 'rsid_tx 1.0']));
    await finish(tester);
  });

  testWidgets('SNR is shown while there is a signal', (tester) async {
    await launch(tester);
    expect(find.text('SNR –'), findsOne);
    engine.next = const StatusSnapshot(
      state: EngineState.receiving,
      mode: 1,
      snr: -7.4,
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('SNR -7 dB'), findsOne);
    await finish(tester);
  });

  testWidgets('the weather macro fetches once, and sends nothing on errors', (
    tester,
  ) async {
    await launch(tester);
    controller
      ..setStation('mycall', 'N0CALL')
      ..setMacros([const Macro('WX', 'WX <MYQTH>: <WX>')]);
    await tester.pump();
    Iterable<String> sent() => engine.calls.where((c) => c.startsWith('tx '));

    Future<void> tap() async {
      messengerKey.currentState!.clearSnackBars(); // covers the buttons
      await settle(tester);
      await tester.tap(find.text('WX'));
      await settle(tester);
    }

    await tap();
    expect(find.textContaining('Fill in your locator'), findsOne);
    controller
      ..setStation('myloc', 'JN88ee')
      ..setStation('myqth', 'Nis');
    await tap();
    expect(find.textContaining('API key'), findsOne);
    controller.setWeatherKey('key');
    await tap();
    expect(find.textContaining('has 32 characters'), findsOne);
    controller.setWeatherKey(' ${'0a' * 8} ${'1b' * 8}\n');
    expect(controller.weatherKey, '0a' * 8 + '1b' * 8);
    controller.setWeatherKey('https://x/y?appid=${'0a' * 16}&units=metric');
    expect(controller.weatherKey, '0a' * 16);
    weather.error = const WeatherException('no network');
    await tap();
    expect(find.text('no network'), findsOne);
    expect(sent(), isEmpty);

    weather.error = null;
    await tap();
    await tap();
    const report = 'tx WX Nis: clear sky, 12C, wind 4 m/s NW';
    expect(sent(), [report, report]);
    expect(weather.fetches, 2); // the error and one report
    await finish(tester);
  });

  testWidgets('a found position fills in the station', (tester) async {
    await launch(tester);
    await tester.runAsync(() async {
      await controller.cities();
      await controller.regions();
    });
    await tester.tap(find.byTooltip('Settings'));
    await settle(tester);
    await tester.scrollUntilVisible(
      find.byKey(const Key('find position')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('find position')));
    await settle(tester);
    positioning.sink
      ..add({'type': 'providers', 'network': true, 'satellite': true})
      ..add({
        'type': 'fix',
        'source': 'network',
        'latitude': 48.19,
        'longitude': 16.37,
        'accuracy': 800.0,
        'time': 0,
      })
      ..add({
        'type': 'satellites',
        'list': [
          {
            'system': 'GPS',
            'id': 5,
            'signal': 33.0,
            'elevation': 40.0,
            'azimuth': 120.0,
            'used': true,
          },
        ],
      })
      ..add({'type': 'heading', 'degrees': 90.0});
    await settle(tester);
    expect(find.text('JN88ee'), findsOne);
    await tester.tap(find.text('Sky'));
    await settle(tester);
    expect(find.byKey(const Key('sky')), findsOne);
    expect(find.text('1'), findsNWidgets(2)); // in view, in use
    await tester.tap(find.text('Signals'));
    await settle(tester);
    expect(find.text('No Fix'), findsOne);
    expect(find.byKey(const Key('signals')), findsOne);
    await tester.tap(find.byTooltip('Satellite filter'));
    await settle(tester);
    await tester.tap(find.text('GPS'));
    await tester.tap(find.text('Save'));
    await settle(tester);
    expect(find.text('1'), findsNothing);
    expect(controller.prefs.getStringList('hidden_satellites'), ['gps']);
    await tester.tap(find.text('Position'));
    await settle(tester);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await settle(tester);
    expect(find.text('Wien Stadt, Vienna, Austria'), findsOne);
    controller.setStation('mycounty', 'Elsewhere');
    await tester.tap(find.text('Use'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await settle(tester);
    expect(controller.station['myloc'], 'JN88ee');
    expect(controller.station['myqth'], endsWith('Vienna'));
    expect(controller.station['mycountry'], 'Austria');
    expect(controller.station['mystate'], 'Vienna');
    expect(controller.station['mycounty'], 'Wien Stadt');
    await finish(tester);
  });

  testWidgets('a file is sent in the chosen mode and received', (tester) async {
    await launch(tester);
    controller.setStation('mycall', 'N0CALL');
    platform.picked = PickedFile('a.txt', utf8.encode('Zdravo!'));
    await tester.tap(find.byTooltip('Files'));
    await settle(tester);
    await tester.tap(find.textContaining('Choose a photo'));
    await settle(tester);
    expect(find.textContaining('a.txt, 7 bytes'), findsOne);
    expect(find.textContaining('Takes about'), findsOne);
    await tester.tap(find.byKey(const Key('send file')));
    await tester.pump();
    final sent = engine.calls.last;
    expect(sent, startsWith('tx de N0CALL file a.txt 7 bytes\n'));

    // The echo moves the progress bar and stays out of the log.
    engine.next = const StatusSnapshot(
      state: EngineState.transmitting,
      mode: 1,
    );
    engine.text.add(TextRun(TextKind.tx, sent.substring(3, sent.length ~/ 2)));
    await tester.pump(const Duration(milliseconds: 100));
    expect(controller.outgoing!.progress, closeTo(0.5, 0.05));
    // The waterfall runs, but touching it does not change the frequency.
    final waterfall = find.bySemanticsLabel('Waterfall, tap to tune');
    expect(waterfall, findsOne);
    final calls = engine.calls.length;
    await tester.tap(waterfall, warnIfMissed: false);
    await tester.pump();
    expect(engine.calls.length, calls);
    expect(controller.log, isEmpty);
    engine.next = const StatusSnapshot(state: EngineState.receiving, mode: 1);
    await tester.pump(const Duration(milliseconds: 100));
    expect(controller.outgoing, isNull);

    engine.text.add(TextRun(TextKind.rx, sent.substring(3)));
    await tester.pump(const Duration(milliseconds: 100));
    final file = controller.receivedFiles().single;
    expect(file.name, 'a.txt');
    expect(file.file.readAsStringSync(), 'Zdravo!');
    await settle(tester);
    expect(find.widgetWithText(ListTile, 'a.txt'), findsOne);
    expect(find.byKey(const Key('incoming name')), findsOne);
    await finish(tester);
  });

  testWidgets('a large photo is sent as JPEG', (tester) async {
    await launch(tester);
    controller.setStation('mycall', 'N0CALL');
    platform.picked = PickedFile(
      'IMG 1.HEIC',
      null,
      PictureData(400, 300, Uint8List(400 * 300 * 4)),
    );
    await tester.tap(find.byTooltip('Files'));
    await settle(tester);
    await tester.tap(find.textContaining('Choose a photo'));
    await settle(tester);
    expect(engine.calls.last, 'jpeg 400 32768 true');
    expect(find.text('IMG 1.jpg, 16384 bytes'), findsOne);
    expect(find.text('40 x 30 pixels, 16384 bytes'), findsOne);
    // It is too large to be sent as it is.
    await tester.tap(find.text('JPEG up to 32 KB'));
    await settle(tester);
    expect(find.textContaining('As it is'), findsNothing);
    await tester.tap(find.text('JPEG up to 8 KB').last);
    await settle(tester);
    expect(engine.calls.last, 'jpeg 400 8192 true');
    await tester.tap(find.byKey(const Key('progressive')));
    await settle(tester);
    expect(engine.calls.last, 'jpeg 400 8192 false');
    await tester.ensureVisible(find.byKey(const Key('send file')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('send file')));
    await tester.pump();
    expect(
      engine.calls.last,
      startsWith('tx de N0CALL file IMG 1.jpg 4096 bytes\n'),
    );
    await finish(tester);
  });

  testWidgets('a file whose sending does not start is given up', (
    tester,
  ) async {
    await launch(tester);
    engine.next = const StatusSnapshot(state: EngineState.receiving, mode: 1);
    controller.sendFile(EncodedFile('a.txt', Uint8List(4), redundancy: 0.25));
    await tester.pump(const Duration(milliseconds: 200));
    expect(controller.outgoing, isNotNull);

    // Stop works although nothing is on the air.
    controller.stopTransmitting();
    expect(engine.calls.last, 'rx true');
    expect(controller.outgoing, isNull);

    controller.sendFile(EncodedFile('a.txt', Uint8List(4), redundancy: 0.25));
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(controller.outgoing, isNull);
    expect(controller.fileError, contains('a.txt was not sent'));

    controller.sendFile(EncodedFile('a.txt', Uint8List(4), redundancy: 0.25));
    expect(controller.fileError, isEmpty);
    await finish(tester);
  });

  testWidgets('sends the parts of a file that another station misses', (
    tester,
  ) async {
    await launch(tester);
    final file = EncodedFile(
      'a.txt',
      Uint8List.fromList([
        for (var i = 0, r = Random(1); i < 2000; i++) r.nextInt(256),
      ]),
      redundancy: 0.1,
      callsign: 'YT1GS',
    );
    controller.sendFile(file);
    expect(engine.calls, contains('rsid_repeats 3.0'));
    controller.stopTransmitting();

    // Not a request for this file.
    engine.text.add(
      TextRun(TextKind.rx, const FileRequest(12, [1]).text('AJ7GO')),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(controller.requestedParts, isEmpty);

    engine.text.add(
      TextRun(TextKind.rx, FileRequest(file.crc, const [1, 3]).text('AJ7GO')),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(controller.requestedParts, [1, 3]);
    expect(find.textContaining('asks for 2 missing parts'), findsOne);

    await tester.tap(find.byTooltip('Files'));
    await settle(tester);
    await tester.tap(find.byKey(const Key('send parts')));
    await tester.pump();
    final sent = engine.calls.lastWhere((c) => c.startsWith('tx '));
    expect(sent.length, lessThan(file.transmission().length));
    expect(controller.requestedParts, isEmpty);
    await finish(tester);
  });

  testWidgets('SSTV has a picture screen instead of text', (tester) async {
    await launch(tester);
    engine.next = const StatusSnapshot(state: EngineState.receiving, mode: 7);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('RX received'), findsOne);
    expect(find.byKey(const Key('choose picture')), findsNothing);
    await tester.tap(find.text('TX send'));
    await tester.pump();
    expect(find.byKey(const Key('choose picture')), findsOne);
    expect(find.byKey(const Key('tx')), findsNothing);
    engine.next = const StatusSnapshot(state: EngineState.receiving, mode: 8);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const Key('choose picture')), findsOne);
    expect(find.byKey(const Key('tx')), findsOne);
    await finish(tester);
  });

  Future<Uint8List> png(WidgetTester tester, int width, int height) async =>
      (await tester.runAsync(() async {
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawColor(const Color(0xff2040c0), BlendMode.src);
        final image = await recorder.endRecording().toImage(width, height);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        return data!.buffer.asUint8List();
      }))!;

  testWidgets('a radiogram has text and pictures', (tester) async {
    await launch(tester, prefs: {'setup_skipped': true, 'mycall': 'YT1GS'});
    engine.next = const StatusSnapshot(state: EngineState.receiving, mode: 10);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byKey(const Key('radiogram')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('add text')));
    await tester.pump();
    await tester.enterText(find.byType(TextField).last, 'Hello');
    platform.photo = await png(tester, 400, 300);
    await tester.tap(find.byKey(const Key('add picture')));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await settle(tester);
    expect(find.textContaining('160x120'), findsOne);
    await tester.tap(find.text('Color'));
    await tester.pump();
    await tester.tap(find.byKey(const Key('send radiogram')));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await settle(tester);
    expect(
      engine.calls,
      containsAllInOrder([
        'radiogram de YT1GS\nHello\n${pictureMark}de YT1GS\n',
        '160x120 false 8',
      ]),
    );
    expect(find.byKey(const Key('send radiogram')), findsNothing);
    await finish(tester);
  });

  testWidgets('a picture on the air has its own window', (tester) async {
    await launch(tester, prefs: {'setup_skipped': true, 'mycall': 'YT1GS'});
    final c = tester.widget<HomePage>(find.byType(HomePage)).controller;
    await report(
      tester,
      const StatusSnapshot(state: EngineState.receiving, mode: 12),
    );
    c.sendPicture(PictureData(909, 96, Uint8List(909 * 96 * 4)));
    await report(
      tester,
      const StatusSnapshot(
        state: EngineState.transmitting,
        mode: 12,
        txPercent: 25,
        txScan: 0.2,
      ),
    );
    await settle(tester);
    expect(find.text('Sending APT colour'), findsOne);
    expect(find.text('25%, 0:45 left'), findsOne);

    // Sending continues while another tab is open, and the bar leads back.
    engine.calls.clear();
    await tester.tap(find.byKey(const Key('minimize sending')));
    await settle(tester);
    expect(find.text('Sending APT colour'), findsNothing);
    await tester.tap(find.byKey(const Key('pictures_tab')));
    await settle(tester);
    expect(find.text('Sending 25%, 0:45 left'), findsOne);
    expect(engine.calls.where((call) => call.startsWith('receive')), isEmpty);
    await tester.tap(find.byKey(const Key('sending bar')));
    await settle(tester);
    expect(find.text('Sending APT colour'), findsOne);

    // Both disappear at the end.
    await report(
      tester,
      const StatusSnapshot(state: EngineState.receiving, mode: 12),
    );
    await settle(tester);
    expect(find.text('Sending APT colour'), findsNothing);
    expect(find.byKey(const Key('sending bar')), findsNothing);
    await finish(tester);
  });

  testWidgets('a satellite picture grows from the top', (tester) async {
    await launch(tester);
    Future<PixelView> received(int height, {int saved = 0}) async {
      await report(
        tester,
        StatusSnapshot(
          state: EngineState.receiving,
          mode: 12,
          pictureCount: 1,
          pictureSeq: height + saved,
          pictureWidth: 909,
          pictureHeight: height,
          savedSeq: saved,
          savedWidth: saved * 909,
          savedHeight: saved * height,
        ),
      );
      return tester.widget(find.byKey(const Key('received picture')));
    }

    var view = await received(20);
    expect((view.fit, view.alignment), (BoxFit.fitWidth, Alignment.topCenter));
    // The newest lines stay visible when it is higher than its place.
    view = await received(4000);
    expect(
      (view.fit, view.alignment),
      (BoxFit.fitWidth, Alignment.bottomCenter),
    );
    view = await received(4000, saved: 1);
    expect((view.fit, view.alignment), (BoxFit.contain, Alignment.topCenter));

    // All of its spectrum is visible, and that of other modes again later.
    final c = tester.widget<HomePage>(find.byType(HomePage)).controller;
    expect(c.waterfall.range, WaterfallRange.apt);
    await report(
      tester,
      const StatusSnapshot(state: EngineState.receiving, mode: 1),
    );
    expect(c.waterfall.range, WaterfallRange.standard);
    await finish(tester);
  });

  test('clearing removes what came before', () {
    PictureData rows(List<int> values) => PictureData(
      1,
      values.length,
      Uint8List.fromList([
        for (final v in values) ...[v, v, v, 255],
      ]),
    );
    List<int> values(PictureData p) => [
      for (var i = 0; i < p.rgba.length; i += 4) p.rgba[i],
    ];
    expect(rows([5, 0, 7, 0, 0]).usedRows, 3);
    expect(rows([0, 0]).usedRows, 0);
    expect(values(rows([5, 6, 7]).from(2)!), [7]);
    expect(rows([5, 6]).from(2), null);
    expect(values(rows([5, 6, 9]).changedSince(rows([5, 6, 0]).rgba)), [
      0,
      0,
      9,
    ]);
  });

  testWidgets('noise before a picture can be cleared', (tester) async {
    await launch(tester);
    Future<void> receive(int mode, int count, int height) => report(
      tester,
      StatusSnapshot(
        state: EngineState.receiving,
        mode: mode,
        pictureCount: count,
        pictureSeq: 1000 * count + height,
        pictureWidth: 20,
        pictureHeight: height,
      ),
    );
    final c = tester.widget<HomePage>(find.byType(HomePage)).controller;
    engine.brightness = 9;
    await receive(12, 1, 30);
    await tester.tap(find.byKey(const Key('clear picture')));
    await tester.pump();
    expect(find.byKey(const Key('received picture')), findsNothing);
    await receive(12, 1, 34);
    expect(c.picture.value!.height, 4);
    await receive(12, 2, 30);
    expect(c.picture.value!.height, 30);
    await finish(tester);
  });

  testWidgets('a new window does not save the last picture again', (
    tester,
  ) async {
    await launch(
      tester,
      prefs: {'setup_skipped': true, 'saved_picture': '$pid:1'},
    );
    StatusSnapshot saved(int seq) => StatusSnapshot(
      state: EngineState.receiving,
      mode: 7,
      savedSeq: seq,
      savedWidth: 20,
      savedHeight: 10,
    );
    await report(tester, saved(1));
    expect(platform.pictures, isEmpty);
    await report(tester, saved(2));
    expect(platform.pictures, hasLength(1));
    await finish(tester);
  });

  testWidgets('pictures appear between the text and are kept', (tester) async {
    await launch(tester);
    StatusSnapshot receiving({int count = 0, int seq = 0, int saved = 0}) =>
        StatusSnapshot(
          state: EngineState.receiving,
          mode: 10,
          pictureCount: count,
          pictureSeq: seq,
          pictureWidth: 20,
          pictureHeight: 10,
          savedSeq: saved,
          savedWidth: 20,
          savedHeight: 10,
        );
    await report(tester, receiving());
    engine.text.add(const TextRun(TextKind.rx, 'before Pic:20x10C;'));
    await report(tester, receiving(count: 1, seq: 1));
    await report(tester, receiving(count: 1, seq: 5));
    await tester.runAsync(() async {
      engine.next = receiving(count: 1, seq: 6, saved: 1);
      controller.poll();
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    engine.text.add(const TextRun(TextKind.rx, 'after'));
    await report(tester, receiving(count: 1, seq: 6, saved: 1));
    expect(
      [for (final e in controller.log) e.picture == null ? e.text : 'picture'],
      ['before Pic:20x10C;', 'picture', 'after'],
    );
    expect(controller.log[1].record, isNotNull);
    final before = tester.getTopLeft(find.textContaining('before')).dy;
    final picture = tester.getTopLeft(find.byType(PixelView).last).dy;
    final after = tester.getTopLeft(find.textContaining('after')).dy;
    expect(before < picture && picture < after, isTrue);
    expect(controller.pictures.list(sent: false), hasLength(1));
    await finish(tester);
  });

  testWidgets('a picture that arrives on the TX side is shown there', (
    tester,
  ) async {
    await launch(
      tester,
      prefs: {'setup_skipped': true, 'mycall': 'YT1GS', 'myqth': 'Nis'},
    );
    StatusSnapshot status(int count, EngineState state) => StatusSnapshot(
      state: state,
      mode: 7,
      pictureCount: count,
      pictureSeq: count,
      pictureWidth: 20,
      pictureHeight: 10,
    );
    await report(tester, status(0, EngineState.receiving));
    await tester.tap(find.text('TX send'));
    await tester.pump();
    expect(find.byKey(const Key('incoming preview')), findsNothing);

    await report(tester, status(1, EngineState.receiving));
    await tester.pump();
    expect(controller.showSentPictures.value, isTrue);
    expect(find.byKey(const Key('incoming preview')), findsOne);

    await tester.tap(find.byKey(const Key('incoming preview')));
    await tester.pump();
    expect(controller.showSentPictures.value, isFalse);
    expect(find.byKey(const Key('incoming preview')), findsNothing);
    await finish(tester);
  });

  testWidgets('a photo is edited, sent and kept', (tester) async {
    await launch(
      tester,
      prefs: {'setup_skipped': true, 'mycall': 'YT1GS', 'myqth': 'Nis'},
    );
    engine.next = const StatusSnapshot(state: EngineState.receiving, mode: 7);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('TX send'));
    await tester.pump();
    platform.photo = await png(tester, 400, 200);
    await tester.runAsync(() async {
      await controller.composer.load(platform.photo!);
    });
    await tester.pump();
    expect(find.byKey(const Key('composition')), findsOne);

    // The layout with their callsign waits for it.
    await tester.tap(find.byKey(const ValueKey('layout Report')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('send picture')));
    await tester.pump();
    expect(engine.calls.where((c) => c.startsWith('picture')), isEmpty);
    expect(find.textContaining("other station's callsign"), findsOne);

    // It is taken from the received picture.
    engine.text.add(const TextRun(TextKind.callsign, 'Q1TEST'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(controller.qso['CALL'], 'Q1TEST');
    expect(
      PictureComposer.resolve(
        controller,
        controller.composer.texts,
      ).map((t) => t.text),
      ['Q1TEST', 'UR 599', 'de YT1GS', 'Nis'],
    );
    messengerKey.currentState!.removeCurrentSnackBar();
    await tester.pump();
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('send picture')));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    expect(engine.calls, contains('picture ${320 * 256 * 4}'));
    expect(platform.pictures, ['SignalQuest_TX 320 x 256']);
    await settle(tester);
    await tester.tap(find.byKey(const Key('minimize sending')));
    await settle(tester);
    engine.next = const StatusSnapshot(
      state: EngineState.transmitting,
      mode: 7,
      txPercent: 50,
      txScan: 0.4,
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(
      tester
          .widgetList<CustomPaint>(find.byType(CustomPaint))
          .map((p) => p.foregroundPainter)
          .whereType<ScanLinePainter>()
          .single
          .scan,
      0.4,
    );
    final sent = controller.pictures.list(sent: true).single;
    expect(sent.call, 'Q1TEST');
    expect(sent.mode, 'Martin 1');
    expect(
      PictureStore(sent.file.parent, platform).list(sent: true),
      hasLength(1),
    );
    await finish(tester);
  });

  testWidgets('editor moves texts and keeps layouts', (tester) async {
    await launch(tester, prefs: {'setup_skipped': true, 'mycall': 'YT1GS'});
    engine.next = const StatusSnapshot(state: EngineState.receiving, mode: 7);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('TX send'));
    await tester.pump();
    await tester.tap(find.byTooltip('Plain background'));
    await settle(tester);
    final composer = controller.composer;
    expect(composer.texts.single.text, '<MYCALL>');

    await tester.tap(find.text('Add text'));
    await settle(tester);
    await tester.tap(find.text('RST report'));
    await settle(tester);
    expect(composer.texts.last.text, 'UR <RST>');
    final canvas = tester.getRect(find.byKey(const Key('canvas')));
    await tester.dragFrom(canvas.center, Offset(0, canvas.height / 4));
    await tester.pump();
    expect(composer.texts.last.y, closeTo(0.75, 0.1));
    expect(composer.texts.first.y, 0.08);

    await tester.tap(find.text('Layouts'));
    await settle(tester);
    await tester.tap(find.text('Save the current texts as a layout'));
    await settle(tester);
    await tester.enterText(find.byKey(const Key('layout name')), 'Mine');
    await tester.tap(find.text('Save'));
    await settle(tester);
    expect(find.text('Mine'), findsOne);
    final restored = PictureComposer(controller.prefs);
    expect(restored.layoutName, 'Mine');
    expect(restored.texts.map((t) => t.text), ['<MYCALL>', 'UR <RST>']);
    await finish(tester);
  });

  testWidgets('a received picture is answered in a corner', (tester) async {
    await launch(tester, prefs: {'setup_skipped': true, 'mycall': 'YT1GS'});
    engine.next = const StatusSnapshot(state: EngineState.receiving, mode: 7);
    await tester.pump(const Duration(milliseconds: 100));
    platform.photo = await png(tester, 320, 256);
    await tester.runAsync(
      () => controller.pictures.add(
        PictureData(320, 256, Uint8List(320 * 256 * 4)),
        sent: false,
        mode: 'SSTV',
        call: 'Q1TEST',
      ),
    );
    final record = controller.pictures.list(sent: false).single;
    record.file.writeAsBytesSync(platform.photo!);
    await tester.tap(find.byKey(const Key('pictures_tab')));
    await settle(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(PicturesPage),
        matching: find.byType(Image),
      ),
    );
    await settle(tester);
    await tester.runAsync(() async {
      await tester.tap(
        find.byTooltip('Answer with this picture in the corner'),
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await settle(tester);
    // Back on the radio, ready to choose the picture around it.
    expect(controller.tab.value, 0);
    expect(controller.qso['CALL'], 'Q1TEST');
    expect(find.textContaining('will be in its corner'), findsOne);
    final composer = controller.composer;
    expect(composer.inset, isNotNull);

    await tester.tap(find.byTooltip('Plain background'));
    await settle(tester);
    final canvas = tester.getRect(find.byKey(const Key('canvas')));
    Rect inset() => composer.insetRect(canvas.size)!;
    await tester.tapAt(canvas.topLeft + inset().center);
    await tester.pump();
    for (final (corner, x, y) in const [
      ('Top left', 0.0, 0.0),
      ('Top right', 1.0, 0.0),
      ('Bottom left', 0.0, 1.0),
      ('Bottom right', 1.0, 1.0),
    ]) {
      await tester.tap(find.byTooltip(corner));
      await tester.pump();
      expect(composer.insetCentre, Offset(x, y));
    }
    await tester.dragFrom(
      canvas.topLeft + inset().center,
      Offset(-canvas.width, 0),
    );
    await tester.pump();
    expect(inset().left, lessThan(canvas.width * 0.05));
    expect(inset().bottom, greaterThan(canvas.height * 0.9));

    // It is sent there, and nothing else is covered.
    composer
      ..background = 0xffff0000
      ..insetWidth = 0.3;
    final sent = (await tester.runAsync(
      () => composer.render(320, 256, const []),
    ))!;
    List<int> pixel(int x, int y) =>
        sent.rgba.sublist((y * 320 + x) * 4, (y * 320 + x) * 4 + 3);
    expect(pixel(50, 210), [0x20, 0x40, 0xc0]);
    expect(pixel(270, 210), [255, 0, 0]);
    expect(pixel(50, 40), [255, 0, 0]);

    // A photo chosen later keeps it.
    await tester.runAsync(() => composer.load(platform.photo!));
    expect(composer.inset, isNotNull);
    await tester.pump();
    await tester.tap(find.byTooltip('Remove the received picture'));
    await tester.pump();
    expect(composer.inset, isNull);
    await finish(tester);
  });

  testWidgets('a composed picture goes into a radiogram', (tester) async {
    await launch(tester, prefs: {'setup_skipped': true, 'mycall': 'YT1GS'});
    engine.next = const StatusSnapshot(state: EngineState.receiving, mode: 10);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byKey(const Key('radiogram')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('compose')));
    await settle(tester);
    await tester.runAsync(() async {
      await tester.tap(find.text('Done'));
      await tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await settle(tester);
    final part = controller.radiogram.whereType<RadiogramPicture>().single;
    expect(part.image.width, 640);
    await finish(tester);
  });

  testWidgets('a photo is turned, coloured and never leaves a gap', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final composer = PictureComposer(await SharedPreferences.getInstance());
    final bytes = await png(tester, 400, 200);
    const size = Size(320, 256);
    Future<List<int>> centre() async => (await tester.runAsync(() async {
      final p = await composer.render(320, 256, const []);
      const at = (128 * 320 + 160) * 4;
      return p.rgba.sublist(at, at + 3);
    }))!;
    await tester.runAsync(() => composer.load(bytes));
    expect(await centre(), [0x20, 0x40, 0xc0]);
    // 2:1 in 5:4: the edges of the photo are 0.3 pictures outside.
    expect(composer.photoSize(size), const Size(512, 256));
    composer.place(1, const Offset(0.31, 0.01), size);
    expect(composer.pan.dx, closeTo(0.3, 0.001));
    expect(composer.pan.dy, 0);
    // It can be moved out, but a part stays visible.
    composer.place(1, const Offset(9, -9), size);
    expect(composer.pan.dx, closeTo(1.15, 0.001));
    expect(composer.pan.dy, closeTo(-0.85, 0.001));
    composer.setFit(PhotoFit.fit);
    expect(composer.pan, Offset.zero);
    expect(composer.photoSize(size), const Size(320, 160));
    composer.place(0.5, const Offset(0.2, 0.1), size);
    expect(composer.photoSize(size), const Size(160, 80));
    expect(composer.pan, const Offset(0.2, 0.1));
    composer
      ..setFit(PhotoFit.stretch)
      ..widen = 0.5;
    expect(composer.photoSize(size), const Size(160, 256));
    composer
      ..setFit(PhotoFit.fill)
      ..turn();
    expect(composer.photoSize(size), const Size(320, 640));
    composer.resetPhoto();
    composer.update(() => composer.saturation = -1);
    final grey = await centre();
    expect(grey.toSet(), hasLength(1));
    composer.update(() => composer.brightness = 1);
    expect((await centre()).first, greaterThan(grey.first + 100));
    composer.dispose();
  });

  testWidgets('an APT picture can be shown in color or regularly', (
    tester,
  ) async {
    await launch(tester);
    engine.channels = AptChannels(Uint8List(1818 * 30), 0);
    StatusSnapshot status(int seq, {int saved = 0}) => StatusSnapshot(
      state: EngineState.receiving,
      mode: 11,
      pictureSeq: seq,
      pictureCount: 1,
      pictureWidth: 1818,
      pictureHeight: 30,
      savedSeq: saved,
      savedWidth: 1818,
      savedHeight: 30,
      savedSource: PictureSource.apt,
    );
    engine.next = status(1);
    await settle(tester);
    expect(controller.aptInColor, isFalse);
    await tester.tap(find.text('Colour'));
    await settle(tester);
    expect(controller.aptInColor, isTrue);
    expect(controller.picture.value!.width, 909);
    // The choice stays while more lines arrive, and when it is saved.
    engine.next = status(2);
    await settle(tester);
    expect(controller.picture.value!.width, 909);
    engine.next = status(3, saved: 1);
    await tester.runAsync(() async {
      await tester.pump(const Duration(milliseconds: 300));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await settle(tester);
    expect(platform.pictures.single, endsWith('909 x 30'));
    final record = controller.pictures.list(sent: false).single;
    expect(record.inColor, isTrue);
    expect(
      AptChannels.fromFile(record.channelsFile.readAsBytesSync()).height,
      30,
    );
    late PictureRecord regular;
    await tester.runAsync(() async {
      regular = await controller.renderSaved(record, color: false);
    });
    expect(platform.pictures.last, endsWith('1818 x 30'));
    expect(controller.pictures.list(sent: false).single, regular);
    expect(regular.inColor, isFalse);
    expect(record.file.existsSync(), isFalse);
    expect(regular.file.existsSync(), isTrue);
    controller.pictures.delete(regular);
    expect(regular.channelsFile.existsSync(), isFalse);
    await settle(tester);
    await finish(tester);
  });

  testWidgets('tablets play on one side', (tester) async {
    await launch(tester);
    expect(engine.oneSide, isFalse);
    platform.devices = const [
      AudioDevice(
        2,
        AudioPort.phone,
        'speaker',
        input: false,
        manySpeakers: true,
      ),
    ];
    await controller.refreshAudioDevices();
    expect(engine.oneSide, isTrue);
    platform.devices = [
      ...platform.devices,
      const AudioDevice(8, AudioPort.usb, 'USB Audio', input: false),
    ];
    await controller.refreshAudioDevices();
    expect(engine.oneSide, isFalse);
    await finish(tester);
  });

  testWidgets('the unprocessed microphone is used where it exists', (
    tester,
  ) async {
    await launch(tester);
    expect(engine.unprocessed, isFalse);
    platform.devices = const [
      AudioDevice(1, AudioPort.phone, 'mic', input: true, unprocessed: true),
    ];
    await controller.refreshAudioDevices();
    expect(engine.unprocessed, isTrue);
    await finish(tester);
  });

  test('received pictures get their callsign', () async {
    final dir = Directory.systemTemp.createTempSync('fldigi_test');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = PictureStore(dir, FakePlatform());
    final picture = PictureData(2, 1, Uint8List(8));
    await store.add(picture, sent: false, mode: 'SSTV', call: '');
    await store.add(picture, sent: true, mode: 'Robot 36', call: '');
    store.nameLastReceived('Q1TEST');
    expect(store.list(sent: false).single.call, 'Q1TEST');
    expect(store.list(sent: true).single.call, '');
    store.nameLastReceived('Q2TEST');
    expect(store.list(sent: false).single.call, 'Q1TEST');
    store.delete(store.list(sent: false).single);
    expect(store.list(sent: false), isEmpty);
  });

  test('both signal paths go around the Earth', () {
    const nis = GeoPoint(43.32, 21.90), sydney = GeoPoint(-33.87, 151.21);
    final paths = signalPaths(nis, sydney);
    expect(paths.short.km, closeTo(15557.4, 1));
    expect(paths.short.km + paths.long.km, closeTo(40030, 1));
    expect(
      (paths.long.bearing - paths.short.bearing).abs(),
      closeTo(180, 1e-6),
    );
    expect(paths.short.milliseconds, closeTo(51.9, 0.1));
    for (final p in [paths.short, paths.long]) {
      expect(distanceKm(p.points.first, nis), lessThan(1));
      expect(p.points.last, sydney);
      var length = 0.0;
      for (var i = 1; i < p.points.length; i++) {
        length += distanceKm(p.points[i - 1], p.points[i]);
      }
      expect(length, closeTo(p.km, 1));
    }
    expect(signalPaths(nis, nis).short.km, 0);
  });

  test('locators are found in received text', () {
    expect(findLocator('UR 599 LOC JO62QM RR73'), 'JO62qm');
    expect(findLocator('loc jn88fe', own: 'JN88ee'), isNull);
    expect(findLocator('CQ de Q1TEST'), isNull);
  });

  testWidgets('the map shows both ways to the other station', (tester) async {
    await launch(
      tester,
      prefs: {'setup_skipped': true, 'mycall': 'YT1GS', 'myloc': 'JN88ee'},
    );
    controller.setQso('CALL', 'Q1TEST');
    engine.text.add(const TextRun(TextKind.rx, 'my loc is QF56od k'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.runAsync(() async {
      await controller.world();
      await controller.cities();
    });
    await tester.tap(find.byTooltip('Map'));
    await settle(tester);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await settle(tester);
    expect(find.byKey(const Key('globe')), findsOne);
    await tester.tap(find.textContaining('QF56od'));
    await tester.pump();
    expect(controller.qso['GRIDSQUARE'], 'QF56od');
    expect(find.textContaining(' km   '), findsNWidgets(2));
    await tester.drag(find.byKey(const Key('globe')), const Offset(80, 30));
    await tester.pump();
    await tester.tap(find.text('Map'));
    await tester.pump();
    expect(find.byKey(const Key('flat map')), findsOne);
    await tester.enterText(find.byKey(const Key('their place')), 'Paris');
    await tester.pump();
    expect(find.textContaining(' km   '), findsNWidgets(2));
    await tester.enterText(find.byKey(const Key('their place')), 'Xyzzy');
    await tester.pump();
    expect(find.textContaining('neither a locator'), findsOne);
    await settle(tester);
    await finish(tester);
  });

  testWidgets('CQ needs neither a photo nor another station', (tester) async {
    await launch(
      tester,
      prefs: {'setup_skipped': true, 'mycall': 'YT1GS', 'myqth': 'Nis'},
    );
    engine.next = const StatusSnapshot(state: EngineState.receiving, mode: 7);
    await settle(tester);
    await tester.tap(find.text('TX send'));
    await settle(tester);
    expect(find.byKey(const Key('picture call')), findsOne);
    await tester.tap(find.byKey(const ValueKey('layout CQ')));
    await settle(tester);
    expect(find.byKey(const Key('picture call')), findsNothing);
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('send picture')));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    expect(engine.calls, contains('picture ${320 * 256 * 4}'));
    await settle(tester);
    await tester.tap(find.byKey(const Key('minimize sending')));
    await settle(tester);

    // The answer asks for the callsign.
    await tester.tap(find.byKey(const ValueKey('layout Report')));
    await settle(tester);
    expect(find.byKey(const Key('picture call')), findsOne);
    await settle(tester);
    await finish(tester);
  });

  testWidgets('an APT picture has the shape of the photo', (tester) async {
    await launch(
      tester,
      prefs: {'setup_skipped': true, 'mycall': 'YT1GS', 'picture_width': 1.0},
    );
    engine.next = const StatusSnapshot(state: EngineState.receiving, mode: 12);
    final photo = await png(tester, 100, 300);
    await tester.runAsync(() => controller.composer.load(photo));
    controller.composer.useLayout(const PictureLayout('', []));
    await settle(tester);
    expect(find.text('APT colour'), findsOne);
    await tester.tap(find.text('TX send'));
    await settle(tester);
    // 2731 lines, two in a second.
    expect(find.textContaining('909 × 2727, 22:55'), findsOne);
    await tester.tap(find.byKey(const Key('picture width')));
    await settle(tester);
    await tester.tap(find.text('25%').last);
    await settle(tester);
    expect(find.textContaining('227 × 681'), findsOne);
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('send picture')));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    // Whole lines are sent, black beside the picture.
    expect(engine.calls, contains('picture ${909 * 681 * 4}'));
    final line = PictureData(
      1,
      2,
      Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8]),
    ).centredIn(3).rgba;
    expect(line.sublist(4, 8), [1, 2, 3, 4]);
    expect(line.sublist(16, 20), [5, 6, 7, 8]);
    expect(line.sublist(8, 16), everyElement(0));
    await settle(tester);
    await finish(tester);
  });

  testWidgets('the editor fits, stretches and resizes a photo', (tester) async {
    await launch(tester, prefs: {'setup_skipped': true, 'mycall': 'YT1GS'});
    engine.next = const StatusSnapshot(state: EngineState.receiving, mode: 7);
    final photo = await png(tester, 400, 200);
    final composer = controller.composer;
    await tester.runAsync(() => composer.load(photo));
    await settle(tester);
    await tester.tap(find.text('TX send'));
    await settle(tester);
    await tester.tap(find.byKey(const Key('composition')));
    await settle(tester);
    const size = Size(320, 256);
    await tester.tap(find.text('Fit'));
    await settle(tester);
    expect(composer.photoSize(size), const Size(320, 160));
    await tester.tap(find.text('Stretch'));
    await settle(tester);
    expect(composer.photoSize(size), size);
    await tester.tapAt(tester.getCenter(find.byKey(const Key('Size'))));
    await settle(tester);
    expect(composer.zoom, lessThan(1));
    expect(tester.takeException(), isNull);
    await finish(tester);
  });

  testWidgets('the spectrum is above the waterfall if there is room', (
    tester,
  ) async {
    await launch(tester);
    for (final size in const [
      Size(1152, 720),
      Size(720, 1152),
      Size(392, 871),
    ]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      engine.next = StatusSnapshot(
        state: EngineState.receiving,
        mode: 2,
        waterfallSeq: size.width.round(),
      );
      await settle(tester);
      expect(find.byKey(const Key('spectrum')), findsOne);
      expect(controller.spectrum.levels[305], greaterThan(0.5));
      expect(controller.spectrum.levels[100], 0);
    }
    expect(tester.takeException(), isNull);
    // Not while typing.
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await settle(tester);
    expect(find.byKey(const Key('spectrum')), findsNothing);
    tester.view.resetViewInsets();
    await finish(tester);
  });

  testWidgets('a tablet in landscape has text beside the waterfall', (
    tester,
  ) async {
    await launch(tester);
    tester.view.physicalSize = const Size(1152, 720);
    tester.view.devicePixelRatio = 1;
    engine.next = const StatusSnapshot(state: EngineState.receiving, mode: 2);
    engine.text.add(const TextRun(TextKind.rx, 'CQ de YT1GS'));
    await settle(tester);
    final waterfall = tester.getRect(find.byType(WaterfallView));
    final text = tester.getRect(find.textContaining('CQ de YT1GS'));
    final box = tester.getRect(find.byKey(const Key('tx')));
    expect(waterfall.right, lessThanOrEqualTo(text.left));
    expect(waterfall.right, lessThanOrEqualTo(box.left));
    expect(text.bottom, lessThan(box.top));
    expect(waterfall.height, greaterThan(150));
    expect(tester.getRect(find.text('Tune')).right, lessThan(box.left));

    // The keyboard covers neither the text nor the box.
    await tester.tap(find.byKey(const Key('tx')));
    tester.view.viewInsets = const FakeViewPadding(bottom: 380);
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(
      tester.getRect(find.byKey(const Key('tx'))).bottom,
      lessThan(720 - 380),
    );
    tester.view.resetViewInsets();
    await settle(tester);
    await finish(tester);
  });

  testWidgets('a tablet in landscape shows pictures large', (tester) async {
    await launch(tester);
    tester.view.physicalSize = const Size(1152, 720);
    tester.view.devicePixelRatio = 1;
    engine.next = const StatusSnapshot(state: EngineState.receiving, mode: 7);
    await settle(tester);
    await tester.tap(find.text('TX send'));
    await settle(tester);
    await tester.tap(find.byKey(const ValueKey('layout Report')));
    await settle(tester);
    final picture = tester.getRect(find.byKey(const Key('composition')));
    final waterfall = tester.getRect(find.byType(WaterfallView));
    expect(picture.height, greaterThan(450));
    expect(waterfall.right, lessThanOrEqualTo(picture.left));
    expect(waterfall.height, greaterThan(150));

    // The field stays visible above the keyboard.
    await tester.tap(find.byKey(const Key('picture call')));
    tester.view.viewInsets = const FakeViewPadding(bottom: 380);
    await settle(tester);
    expect(tester.takeException(), isNull);
    expect(
      tester.getRect(find.byKey(const Key('picture call'))).bottom,
      lessThan(720 - 380),
    );
    tester.view.resetViewInsets();
    await settle(tester);
    await finish(tester);
  });

  test('describeDuration', () {
    expect(describeDuration(12.2), '13 s');
    expect(describeDuration(200), '3 min');
    expect(describeDuration(3900), '1 h 5 min');
  });

  for (final size in const [Size(1280, 800), Size(800, 1280)]) {
    testWidgets('fits a tablet of $size', (tester) async {
      await launch(tester);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      await settle(tester);
      expect(find.byKey(const Key('send')), findsOne);
      for (final page in ['Files', 'Logbook', 'Settings', 'Map']) {
        await tester.tap(find.byTooltip(page));
        await settle(tester);
        expect(tester.takeException(), isNull, reason: page);
        await tester.pageBack();
        await settle(tester);
      }
      // The keyboard leaves less room.
      tester.view.viewInsets = const FakeViewPadding(bottom: 380);
      await settle(tester);
      tester.view.resetViewInsets();
      for (final mode in [2, 7]) {
        engine.next = StatusSnapshot(state: EngineState.receiving, mode: mode);
        await settle(tester);
        expect(tester.takeException(), isNull, reason: 'mode $mode');
      }
      await finish(tester);
    });
  }

  for (final look in AppLook.values) {
    for (final size in const [Size(1080, 1920), Size(1800, 2880)]) {
      testWidgets('look ${look.name} fits ${size.width.round()}', (
        tester,
      ) async {
        await launch(tester, prefs: {'setup_skipped': true, 'look': look.name});
        tester.view.physicalSize = size;
        for (final mode in [1, 6, 7, 8, 4, 5]) {
          engine.next = StatusSnapshot(
            state: EngineState.receiving,
            mode: mode,
            bandwidth: 31,
            inputOk: true,
            peak: 0.3,
            metric: 60,
          );
          await tester.pump(const Duration(milliseconds: 300));
          await tester.pump(const Duration(milliseconds: 300));
          expect(tester.takeException(), isNull, reason: 'mode $mode');
        }
        expect(LookStyle.of(tester.element(find.byType(AppBar))), look);
        await finish(tester);
      });
    }
  }

  test('the color maps of SDR++ are read', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    // A file being read by a finished test would never arrive.
    rootBundle.clear();
    for (final id in WaterfallColors.files) {
      final map = await WaterfallColors.load(id);
      expect(map.name, isNotEmpty);
      expect(map.author, isNotEmpty);
      final bytes = map.palette;
      final first = map.colors.first, last = map.colors.last;
      expect(bytes.length, 768);
      expect(bytes.take(3), [first.r, first.g, first.b].map((v) => 255 * v));
      expect(bytes.skip(765), [last.r, last.g, last.b].map((v) => 255 * v));
    }
    expect(WaterfallColors.signalQuest.palette.take(3), [0, 0, 24]);
  });

  for (final (saved, name, blue) in [
    (null, 'Classic', 0x20),
    ('', 'SignalQuest', 24),
    ('magma', 'Magma', null),
  ]) {
    testWidgets('waterfall colors at the start: $name', (tester) async {
      await launch(
        tester,
        prefs: {'setup_skipped': true, 'waterfall_colors': ?saved},
      );
      // The color map is read from a file, outside of the time of the test.
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await tester.pump();
      }
      expect(controller.waterfallColors.value.name, name);
      expect(engine.palette, controller.waterfallColors.value.palette);
      if (blue != null) expect(engine.palette.take(3), [0, 0, blue]);
      await finish(tester);
    });
  }

  testWidgets('waterfall colors are chosen with their author', (tester) async {
    await launch(tester);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('waterfall_colors')));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
    await tester.tap(find.text('Classic'));
    await tester.pumpAndSettle();
    // The sheet was opened outside of the time of the test.
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    expect(find.text('Classic by Youssef Touil, from SDR++'), findsOne);
    expect(engine.palette.take(3), [0, 0, 0x20]);
    expect(controller.prefs.getString('waterfall_colors'), 'classic');
    await finish(tester);
  });

  group('with a radio', () {
    late FakeRig rig;
    const receiving = StatusSnapshot(
      state: EngineState.receiving,
      mode: 1,
      bandwidth: 31,
      inputOk: true,
    );
    const sending = StatusSnapshot(
      state: EngineState.transmitting,
      mode: 1,
      bandwidth: 31,
      inputOk: true,
      outputOk: true,
    );
    Future<void> begin(WidgetTester tester) async {
      await launch(tester, rig: (p) => rig = FakeRig(p, engine.calls));
      engine.calls.clear();
    }

    List<String> calls() => [
      for (final c in engine.calls)
        if (RegExp('^(ptt|tx|rx|tune|rig)').hasMatch(c)) c,
    ];

    testWidgets('it transmits before the sound and until its end', (
      tester,
    ) async {
      await begin(tester);
      controller.transmit('test');
      await tester.pump(const Duration(milliseconds: 100));
      expect(calls(), ['ptt true']);
      await tester.pump(const Duration(milliseconds: 300));
      expect(calls(), ['ptt true', 'tx test']);
      engine.next = sending;
      await tester.pump(const Duration(seconds: 5));
      expect(calls(), ['ptt true', 'tx test']);
      engine.next = receiving;
      await tester.pump(const Duration(milliseconds: 100));
      expect(calls(), ['ptt true', 'tx test', 'ptt false']);
      await tester.pump(const Duration(seconds: 1));
      await finish(tester);
    });

    testWidgets('Stop while it switches sends nothing', (tester) async {
      await begin(tester);
      controller.sendTone();
      await tester.pump(const Duration(milliseconds: 100));
      controller.stopTransmitting();
      await tester.pump(const Duration(seconds: 1));
      expect(calls(), ['ptt true', 'rx true', 'ptt false']);
      await finish(tester);
    });

    testWidgets('nothing is sent if it does not switch', (tester) async {
      await begin(tester);
      rig.failure = 'The radio refused';
      controller.transmit('test');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(calls(), ['ptt true', 'ptt false']);
      expect(find.text('Not sent. The radio refused'), findsOne);
      await finish(tester);
    });

    testWidgets('a text that was not sent comes back', (tester) async {
      await begin(tester);
      rig.failure = 'The radio refused';
      await tester.enterText(find.byKey(const Key('tx')), 'hello');
      await tester.pump();
      await tester.tap(find.byKey(const Key('send')));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('hello'), findsOne);
      await finish(tester);
    });

    testWidgets('without it the phone plays the sound at once', (tester) async {
      await begin(tester);
      rig.lose();
      unawaited(controller.transmit('test'));
      expect(calls(), ['tx test']);
      await finish(tester);
    });

    testWidgets('it does not stay on if the sound does not start', (
      tester,
    ) async {
      await begin(tester);
      controller.transmit('test');
      await tester.pump(const Duration(milliseconds: 400));
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(calls(), ['ptt true', 'tx test', 'ptt false']);
      await tester.pump(const Duration(seconds: 1));
      await finish(tester);
    });

    testWidgets('losing it ends the transmission', (tester) async {
      await begin(tester);
      controller.transmit('test');
      await tester.pump(const Duration(milliseconds: 400));
      engine.next = sending;
      await tester.pump(const Duration(milliseconds: 100));
      rig.lose();
      expect(calls(), ['ptt true', 'tx test', 'rx true']);
      await finish(tester);
    });

    testWidgets('its frequency is shown, changed and logged', (tester) async {
      await begin(tester);
      expect(find.text('14.07 MHz  PKTUSB'), findsOne);
      await tester.tap(find.byKey(const Key('rig')));
      await settle(tester);
      await tester.enterText(find.byKey(const Key('rig_frequency')), '7,0405');
      await tester.tap(find.byKey(const Key('rig_set')));
      await settle(tester);
      expect(calls(), ['rig 7040500']);
      expect(controller.qso['FREQ'], '7.0405');
      controller.clearQso();
      expect(controller.qso['FREQ'], '7.0405');
      await finish(tester);
    });
  });

  testWidgets('the text of a contact is kept when it is logged', (
    tester,
  ) async {
    await launch(tester);
    await report(
      tester,
      const StatusSnapshot(state: EngineState.receiving, mode: 2),
    );
    Future<void> hear(TextKind kind, String text) async {
      engine.text.add(TextRun(kind, text));
      await report(
        tester,
        const StatusSnapshot(state: EngineState.receiving, mode: 2),
      );
    }

    await hear(TextKind.rx, 'CQ de Q1ABC\n');
    await hear(TextKind.tx, 'Q1ABC de ME\n');
    controller.logQso({...controller.qso, 'CALL': 'Q1ABC'});
    await hear(TextKind.tx, 'QRZ?\n');
    await hear(TextKind.rx, 'ME de Q2DEF\n');
    controller.logQso({...controller.qso, 'CALL': 'Q2DEF'});

    final [second, first] = controller.texts.list(TextGroup.contact);
    expect(first.call, 'Q1ABC');
    expect(first.plainText, 'CQ de Q1ABC\nQ1ABC de ME');
    expect(second.plainText, 'QRZ?\nME de Q2DEF');

    await tester.tap(find.byKey(const Key('text_tab')));
    await settle(tester);
    await tester.tap(find.text('Q1ABC').last);
    await settle(tester);
    expect(find.text('CQ de Q1ABC\n'), findsOne);
    await tester.tap(find.byTooltip('Delete'));
    await settle(tester);
    await tester.tap(find.text('Delete').last);
    await settle(tester);
    expect(controller.texts.list(TextGroup.contact), hasLength(1));
    // What remains is on the disk.
    expect(
      TextStore(controller.texts.directory).list(TextGroup.contact).single.call,
      'Q2DEF',
    );
    await finish(tester);
  });

  testWidgets('radiograms are kept with their pictures', (tester) async {
    await launch(
      tester,
      prefs: {'setup_skipped': true, 'mycall': 'YT1GS', 'myqth': 'Nis'},
    );
    StatusSnapshot status({int seq = 0, int saved = 0}) => StatusSnapshot(
      state: EngineState.receiving,
      mode: 10,
      pictureCount: math.min(seq, 1),
      pictureSeq: seq,
      pictureWidth: 20,
      pictureHeight: 10,
      savedSeq: saved,
      savedWidth: 20,
      savedHeight: 10,
    );
    await report(tester, status());
    // The end of one whose start was missed.
    engine.text.add(const TextRun(TextKind.rx, 'lost\nde Q1ABC\n'));
    await report(tester, status());
    expect(controller.texts.list(TextGroup.received), isEmpty);
    engine.text.add(
      const TextRun(TextKind.rx, 'de Q1ABC\nHello\nSending Pic:20x10C;'),
    );
    await report(tester, status());
    await report(tester, status(seq: 1));
    await tester.runAsync(() async {
      engine.next = status(seq: 2, saved: 1);
      controller.poll();
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    engine.text.add(const TextRun(TextKind.rx, '\nBye\nde Q1ABC\n'));
    await report(tester, status(seq: 2, saved: 1));
    final received = controller.texts.list(TextGroup.received).single;
    expect(received.call, 'Q1ABC');
    expect(received.plainText, 'Hello\n[picture]\nBye');

    await tester.runAsync(() async {
      controller.sendRadiogram('One\n${pictureMark}Two\n', [
        OutgoingPicture(
          PictureData(20, 10, Uint8List(20 * 10 * 4)),
          color: true,
          samples: 8,
        ),
      ]);
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    expect(
      controller.texts.list(TextGroup.sent).single.plainText,
      'One\n[picture]\nTwo',
    );
    await finish(tester);
  });

  testWidgets('other text is kept with Save', (tester) async {
    await launch(tester);
    engine.text.add(const TextRun(TextKind.rx, 'A bulletin'));
    await report(
      tester,
      const StatusSnapshot(state: EngineState.receiving, mode: 2),
    );
    await tester.tap(find.byKey(const Key('save')));
    await settle(tester);
    expect(
      controller.texts.list(TextGroup.received).single.plainText,
      'A bulletin',
    );
    await tester.tap(find.text('Show'));
    await settle(tester);
    expect(find.byType(TextsPage), findsOne);
    await finish(tester);
  });

  testWidgets('pictures have a tab of their own', (tester) async {
    await launch(tester);
    expect(find.byKey(const Key('send')), findsOne);
    await tester.tap(find.byKey(const Key('pictures_tab')));
    await settle(tester);
    expect(find.text('Received'), findsOne);
    expect(find.text('Sent'), findsOne);
    expect(find.byKey(const Key('send')), findsNothing);
    // Back leads to the radio, not out of the app.
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.byKey(const Key('send')), findsOne);

    await tester.tap(find.byTooltip('Settings'));
    await settle(tester);
    for (var i = 0; i < 12; i++) {
      expect(find.text('Received and sent pictures'), findsNothing);
      expect(find.text('RTTY custom'), findsNothing);
      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.pump();
    }
    expect(find.textContaining('Based on fldigi'), findsOne);
    await finish(tester);
  });

  testWidgets('RTTY custom is set up among the RTTY modes', (tester) async {
    await launch(tester);
    Widget picker(int current) => MaterialApp(
      home: Scaffold(
        body: ModePicker(
          key: ValueKey(current),
          modes: const [
            Mode(1, 'BPSK-31', 'PSK'),
            Mode(2, 'BPSK-63', 'PSK'),
            Mode(3, 'RTTY-45', 'RTTY'),
            Mode(11, 'RTTY custom', 'RTTY'),
          ],
          current: current,
          controller: controller,
        ),
      ),
    );
    await tester.pumpWidget(picker(1)); // opens the group PSK
    await settle(tester);
    expect(find.byKey(const Key('rtty_shift')), findsNothing);
    await tester.pumpWidget(picker(3));
    await settle(tester);
    await tester.tap(find.byKey(const Key('rtty_shift')));
    await settle(tester);
    await tester.tap(find.text('850 Hz').last);
    await settle(tester);
    expect(controller.options['rtty_shift'], 9);
    expect(engine.calls, contains('rtty_shift 9.0'));
    expect(find.text('850 Hz'), findsOne);
    await finish(tester);
  });

  testWidgets('the picture quality is among the KG-STV modes', (tester) async {
    await launch(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ModePicker(
            modes: const [
              Mode(4, 'THOR 16', 'THOR'),
              Mode(5, 'KG-STV MSK', 'KG-STV'),
              Mode(6, 'KG-STV 4L-FSK', 'KG-STV'),
            ],
            current: 5,
            controller: controller,
          ),
        ),
      ),
    );
    await settle(tester);
    await tester.tap(find.byKey(const Key('kgstv_scale')));
    await settle(tester);
    await tester.tap(find.text('Fine, slow').last);
    await settle(tester);
    expect(engine.calls, contains('kgstv_scale 7.0'));
    expect(find.text('Fine, slow'), findsOne);
    await finish(tester);
  });

  testWidgets('the detector of SSTV is chosen with its modes', (tester) async {
    await launch(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: ModePicker(
            modes: const [
              Mode(5, 'Scottie 1', 'SSTV'),
              Mode(6, 'Robot 36', 'SSTV'),
            ],
            current: 5,
            controller: controller,
          ),
        ),
      ),
    );
    await settle(tester);
    await tester.tap(find.byKey(const Key('sstv_detector')));
    await settle(tester);
    await tester.tap(find.text('PLL').last);
    await settle(tester);
    await tester.tap(find.byKey(const Key('sstv_differentiator')));
    await settle(tester);
    expect(
      engine.calls,
      containsAllInOrder(['sstv_detector 0.0', 'sstv_differentiator 1.0']),
    );
    await finish(tester);
  });

  testWidgets('auto shows the picture it recognized and its sender', (
    tester,
  ) async {
    await launch(tester, prefs: {'setup_skipped': true, 'auto_mode': true});
    controller.showSentPictures.value = true;
    await report(
      tester,
      const StatusSnapshot(state: EngineState.receiving, mode: 9),
    );
    await report(
      tester,
      const StatusSnapshot(state: EngineState.receiving, mode: 7),
    );
    expect(controller.autoMode, isFalse);
    expect(controller.showSentPictures.value, isFalse);
    engine.text.add(const TextRun(TextKind.callsign, 'Q1TEST'));
    await settle(tester);
    expect(find.text('From Q1TEST'), findsOne);
    await finish(tester);
  });

  testWidgets('a new installation has the standard look', (tester) async {
    await launch(tester);
    expect(controller.prefs.getString('look'), isNull);
    expect(controller.look.value, AppLook.standard);
    expect(
      LookStyle.of(tester.element(find.byTooltip('Settings'))),
      AppLook.standard,
    );
    await finish(tester);
  });

  testWidgets('the look is chosen in the settings and kept', (tester) async {
    await launch(tester);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('look')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Terminal').last);
    await tester.pumpAndSettle();
    expect(
      LookStyle.of(tester.element(find.text('Appearance'))),
      AppLook.terminal,
    );
    expect(controller.prefs.getString('look'), 'terminal');
    await finish(tester);
  });

  testWidgets('level and SNR do not redraw the whole screen', (tester) async {
    await launch(tester);
    var redrawn = 0;
    controller.addListener(() => redrawn++);
    for (var i = 1; i <= 10; i++) {
      engine.next = StatusSnapshot(
        state: EngineState.receiving,
        mode: 1,
        bandwidth: 31,
        inputOk: true,
        frequency: 1500.0 + i,
        peak: i / 10,
        snr: i.toDouble(),
      );
      engine.text.add(TextRun(TextKind.rx, '$i'));
      await tester.pump(const Duration(milliseconds: 60));
    }
    await tester.pump();
    expect(find.text('1510 Hz'), findsOne);
    expect(find.textContaining('10 dB'), findsOne);
    expect(find.textContaining('12345678910', findRichText: true), findsOne);
    // For the first text, and perhaps once because a second has passed.
    expect(redrawn, lessThanOrEqualTo(2));
    await finish(tester);
  });

  testWidgets('the waterfall zooms, and tapping stays exact', (tester) async {
    await launch(tester);
    final view = find.bySemanticsLabel('Waterfall, tap to tune');
    final box = tester.getRect(view);
    Offset at(double part) =>
        Offset(box.left + part * box.width, box.center.dy);
    WaterfallRange range() => controller.waterfall.range;
    engine.next = StatusSnapshot(
      state: engine.next.state,
      mode: engine.next.mode,
      frequency: 1000,
    );
    await tester.pump(const Duration(milliseconds: 200));

    await tester.tapAt(at(0.25));
    await tester.pump();
    expect(engine.calls, containsAllInOrder(['cw_search 50.0', 'freq 675']));

    for (final (zoom, first) in [(2, 325.0), (4, 662.5), (8, 831.25)]) {
      await tester.tap(find.byKey(const Key('zoom')));
      await tester.pump();
      expect(find.text('$zoom×'), findsOne);
      expect(range().first, first);
    }
    engine.calls.clear();
    await tester.tapAt(at(0.4));
    await tester.pump();
    expect(engine.calls, ['cw_search 6.25', 'freq 966']);

    // A frequency from elsewhere stays visible.
    engine.next = StatusSnapshot(
      state: engine.next.state,
      mode: engine.next.mode,
      frequency: 2900,
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(range().contains(2900), isTrue);
    // This is the closest; the button does not go round.
    await tester.tap(find.byKey(const Key('zoom')));
    await tester.pump();
    expect(find.text('8×'), findsOne);
    for (final span in [675, 1350, 2700]) {
      await tester.tap(find.byKey(const Key('zoom out')));
      await tester.pump();
      expect(range().span, span);
    }
    expect(range().contains(2900), isTrue);

    // Zooming out shows more than the modems hear, but does not tune there.
    for (final (label, span) in [
      ('5 kHz', 5000),
      ('10 kHz', 10000),
      ('20 kHz', 20000),
    ]) {
      await tester.tap(find.byKey(const Key('zoom out')));
      await tester.pump();
      expect(find.text(label), findsOne);
      expect(range().span, span);
    }
    engine.calls.clear();
    await tester.tapAt(at(0.5));
    await tester.pump();
    expect(engine.calls, ['cw_search 50.0', 'freq 4000']);
    for (final span in [10000, 5000, 2700]) {
      await tester.tap(find.byKey(const Key('zoom')));
      await tester.pump();
      expect(range().span, span);
    }

    // Two fingers zoom without tuning.
    engine.calls.clear();
    final middle = (range().first + range().last) / 2;
    final one = await tester.startGesture(at(0.45), pointer: 11);
    final two = await tester.startGesture(at(0.55), pointer: 12);
    for (var i = 0; i < 10; i++) {
      await one.moveBy(Offset(-box.width * 0.02, 0));
      await two.moveBy(Offset(box.width * 0.02, 0));
      await tester.pump();
    }
    expect(range().zoom, greaterThan(2));
    expect((range().first + range().last) / 2, closeTo(middle, 60));
    await two.up();
    await one.moveBy(const Offset(60, 0));
    await one.up();
    await tester.pump();
    expect(engine.calls.where((call) => call.startsWith('freq')), isEmpty);
    await finish(tester);
  });

  testWidgets('the waterfall loads only new rows', (tester) async {
    // Row n has the red value n % 251; green tells the colors apart.
    var total = 0, green = 0;
    final loaded = <int>[];
    final image = WaterfallImage((rows, _) {
      loaded.add(rows);
      final rgba = Uint8List(waterfallWidth * rows * 4);
      for (var row = 0; row < rows; row++) {
        final n = total - 1 - row;
        for (var x = 0; x < waterfallWidth; x++) {
          rgba.setAll((row * waterfallWidth + x) * 4, [
            n < 0 ? 0 : n % 251,
            green,
            0,
            255,
          ]);
        }
      }
      return (total: total, rgba: rgba);
    });
    addTearDown(image.dispose);

    Future<void> check() async {
      final recorder = ui.PictureRecorder();
      image.paint(
        Canvas(recorder),
        Size(waterfallWidth.toDouble(), waterfallHeight.toDouble()),
      );
      final picture = await recorder.endRecording().toImage(
        waterfallWidth,
        waterfallHeight,
      );
      final data = (await picture.toByteData())!;
      for (var row = 0; row < waterfallHeight && row < total; row++) {
        final at = (row * waterfallWidth + 7) * 4;
        expect(
          (data.getUint8(at), data.getUint8(at + 1)),
          ((total - 1 - row) % 251, green),
          reason: 'row $row of $total',
        );
      }
    }

    await tester.runAsync(() async {
      for (final step in [1, 1, 5, 9, 1, 40, 3, 100, 16, 17, 400, 1, 2]) {
        total += step;
        await image.update(total);
        await check();
      }
      loaded.clear();
      for (var i = 0; i < 40; i++) {
        await image.update(++total);
      }
      await check();
      expect(loaded.reduce((a, b) => a + b) / 40, lessThan(20));

      green = 200;
      await image.update(total, all: true);
      await check();

      // More rows arrive while the first ones are loaded.
      total += 3;
      final first = image.update(total);
      total += 60;
      await image.update(total);
      await first;
      await check();
    });
  });

  testWidgets('the support link is only in builds that ask for it', (
    tester,
  ) async {
    await launch(tester);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.textContaining('Based on fldigi'),
      400,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pumpAndSettle();
    final link = find.byKey(const Key('support'));
    if (const bool.fromEnvironment('SUPPORT_LINK')) {
      await tester.tap(link);
      final sponsor = find.byKey(const Key('sponsor'));
      await tester.ensureVisible(sponsor);
      await tester.pumpAndSettle();
      await tester.tap(sponsor);
      expect(platform.pages, [
        'https://ko-fi.com/mihajlopi',
        'https://github.com/sponsors/MihajloPi',
      ]);
    } else {
      expect(link, findsNothing);
    }
    await finish(tester);
  });
}
