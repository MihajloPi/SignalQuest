// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';

import 'engine.dart';

/// Where the sound goes in or out.
enum AudioPort {
  auto('Automatic'),
  phone('Phone'),
  jack('Headphone jack'),
  usb('USB-C'),
  bluetooth('Bluetooth');

  const AudioPort(this.label);
  final String label;
}

/// A connected sound device. [id] changes every time it is plugged in.
class AudioDevice {
  const AudioDevice(
    this.id,
    this.port,
    this.name, {
    required this.input,
    this.manySpeakers = false,
    this.unprocessed = false,
  });
  final int id;
  final AudioPort port;
  final String name;
  final bool input;

  /// Tablets have some on each side. Close to them, the sounds of both sides
  /// can cancel each other.
  final bool manySpeakers;

  /// An input that Android can give without noise suppression.
  final bool unprocessed;
}

/// The device to use for [port], or null if it is not connected. Automatic
/// prefers what is plugged in: that is where the radio is.
AudioDevice? findDevice(
  List<AudioDevice> devices,
  AudioPort port, {
  required bool input,
}) {
  final ports = port == AudioPort.auto
      ? const [AudioPort.usb, AudioPort.jack, AudioPort.phone]
      : [port];
  for (final p in ports) {
    for (final d in devices) {
      if (d.input == input && d.port == p) return d;
    }
  }
  return null;
}

class PickedFile {
  const PickedFile(this.name, this.bytes, [this.picture]);
  final String name;

  /// Null if the file is too large to be sent as it is.
  final Uint8List? bytes;

  /// The pixels, if it is a picture that Android can read.
  final PictureData? picture;
}

/// Android facilities implemented in MainActivity.kt.
class Platform {
  static const _channel = MethodChannel(
    'io.github.mihajlopi.signalquest/platform',
  );

  /// Asks for everything that the app can use: microphone, notifications and
  /// location. The app works without those that are refused.
  Future<void> requestPermissions() =>
      _channel.invokeMethod('requestPermissions');

  /// Asks for the microphone permission if needed; true when granted.
  Future<bool> requestMicrophone() async =>
      await _channel.invokeMethod<bool>('requestMicrophone') ?? false;

  /// Calls [devicesChanged] whenever a sound device is plugged in or removed,
  /// and [receptionStopped] when the user stops it with the notification.
  void listen({
    required void Function() devicesChanged,
    required void Function() receptionStopped,
  }) => _channel.setMethodCallHandler((call) async {
    switch (call.method) {
      case 'audioDevicesChanged':
        devicesChanged();
      case 'receptionStopped':
        receptionStopped();
    }
  });

  /// Keeps the microphone in use when the app leaves the screen, with [text]
  /// in a notification. Only possible while the app is on the screen.
  Future<bool> startReception(String text) async =>
      await _channel.invokeMethod<bool>('startReception', text) ?? false;

  Future<void> updateReception(String text) =>
      _channel.invokeMethod('updateReception', text);

  /// Opens a web page in the browser; false if there is none.
  /// The version name of this app, such as 1.0.5.
  Future<String> appVersion() async =>
      await _channel.invokeMethod<String>('appVersion') ?? '';

  Future<bool> openPage(String url) async =>
      await _channel.invokeMethod<bool>('openPage', url) ?? false;

  Future<void> stopReception() => _channel.invokeMethod('stopReception');

  /// Turns the checks for thunderstorms while the app is closed on or off.
  Future<void> watchStorms({required bool on}) =>
      _channel.invokeMethod('watchStorms', on);

  /// Shows the notice made by stormNotice(), or removes it if null.
  Future<void> notifyStorm(Map<String, Object>? notice) =>
      _channel.invokeMethod('notifyStorm', notice);

  Future<void> notifyPicture(String text, Uint8List png) =>
      _channel.invokeMethod('notifyPicture', {'text': text, 'png': png});

  /// Opens or closes the connection that carries the microphone of a Bluetooth
  /// headset. It changes which devices [audioDevices] lists first.
  Future<void> useBluetoothMicrophone({required bool on}) =>
      _channel.invokeMethod('useBluetoothMicrophone', on);

  Future<List<AudioDevice>> audioDevices() async {
    final list =
        await _channel.invokeListMethod<Map<Object?, Object?>>(
          'audioDevices',
        ) ??
        const [];
    return [
      for (final d in list)
        AudioDevice(
          d['id'] as int,
          AudioPort.values.byName(d['port'] as String),
          d['name'] as String,
          input: d['input'] as bool,
          manySpeakers: d['manySpeakers'] == true,
          unprocessed: d['unprocessed'] == true,
        ),
    ];
  }

  /// The app's private directory.
  Future<String> filesDir() async =>
      (await _channel.invokeMethod<String>('filesDir'))!;

  /// Lets the user choose where to save a file; false if cancelled.
  Future<bool> saveFile(String name, Uint8List bytes) async =>
      await _channel.invokeMethod<bool>('saveFile', {
        'name': name,
        'bytes': bytes,
      }) ??
      false;

  /// Offers a file to other apps.
  Future<void> shareFile(
    String name,
    Uint8List bytes, {
    String type = 'application/octet-stream',
  }) => _channel.invokeMethod('shareFile', {
    'name': name,
    'bytes': bytes,
    'type': type,
  });

  /// Lets the user choose a picture; null if cancelled.
  Future<Uint8List?> pickPicture() =>
      _channel.invokeMethod<Uint8List>('pickPicture');

  /// Lets the user choose any file; null if cancelled. Pictures are decoded
  /// too. Throws a [PlatformException] if another file is larger than
  /// [maxSize].
  Future<PickedFile?> pickFile(int maxSize) async {
    final file = await _channel.invokeMapMethod<String, Object?>('pickFile', {
      'maxSize': maxSize,
    });
    if (file == null) return null;
    final pixels = file['pixels'] as Uint8List?;
    return PickedFile(
      file['name']! as String,
      file['bytes'] as Uint8List?,
      pixels == null
          ? null
          : PictureData(file['width']! as int, file['height']! as int, pixels),
    );
  }

  /// Takes a photo with the camera app; null if cancelled.
  Future<Uint8List?> takePicture() =>
      _channel.invokeMethod<Uint8List>('takePicture');

  Future<Uint8List> encodePng(Uint8List rgba, int width, int height) async {
    final decoded = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      rgba,
      width,
      height,
      ui.PixelFormat.rgba8888,
      decoded.complete,
    );
    final image = await decoded.future;
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return png!.buffer.asUint8List();
  }

  /// Saves a PNG in the gallery (Pictures/SignalQuest).
  Future<void> savePicture(String name, Uint8List png) =>
      _channel.invokeMethod('savePicture', {'name': name, 'png': png});
}
