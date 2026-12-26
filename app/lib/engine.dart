// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

/// dart:ffi bindings for engine/mobile_api.h.
library;

import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

const waterfallWidth = 750;
const waterfallHeight = 160;

/// The audio frequencies that the waterfall can show, from 0.
const waterfallHz = 20000.0;

/// The part of the waterfall that is shown.
class WaterfallRange {
  const WaterfallRange(this.first, this.span);

  /// [span] Hz, as near to [center] as possible.
  factory WaterfallRange.around(double center, double span) {
    final s = span.clamp(standard.span / maxZoom, waterfallHz);
    return WaterfallRange((center - s / 2).clamp(0, waterfallHz - s), s);
  }

  /// What an SSB radio lets through, zoomed 1 time.
  static const standard = WaterfallRange(0, 2700);

  /// Both sidebands of a satellite picture.
  static const apt = WaterfallRange(0, 5000);
  static const maxZoom = 8.0;

  final double first, span;
  double get last => first + span;
  double get zoom => standard.span / span;
  bool contains(double hz) => hz >= first && hz <= last;

  @override
  bool operator ==(Object other) =>
      other is WaterfallRange && other.first == first && other.span == span;
  @override
  int get hashCode => Object.hash(first, span);
}

enum EngineState { stopped, receiving, transmitting, tuning }

/// The chosen mode, or a receiver that listens in the automatic mode.
enum PictureSource { mode, sstv, kgstv, apt }

enum TextKind {
  rx,
  tx,
  control,
  secondary,
  status,

  /// The callsign of the station that sends a picture.
  callsign,

  /// How many of the last received characters the next text replaces.
  undo,
}

class Mode {
  const Mode(
    this.id,
    this.name,
    this.group, {
    this.canTransmit = true,
    this.adif = '',
    this.adifSubmode = '',
  });
  final int id;
  final String name;
  final String group;
  final bool canTransmit;

  /// ADIF MODE and SUBMODE; empty for modes without contacts.
  final String adif, adifSubmode;
}

class PictureData {
  const PictureData(this.width, this.height, this.rgba);
  final int width, height;
  final Uint8List rgba;

  /// Without the empty rows at the end.
  int get usedRows {
    var i = rgba.length - 1;
    // The fourth value of each pixel is its opacity.
    while (i >= 0 && (i % 4 == 3 || rgba[i] == 0)) {
      i--;
    }
    return i < 0 ? 0 : i ~/ (width * 4) + 1;
  }

  /// Without the rows above [row], or null if there are no others.
  PictureData? from(int row) => row >= height
      ? null
      : PictureData(
          width,
          height - row,
          Uint8List.sublistView(rgba, row * width * 4),
        );

  /// Black where it is the same as in [old].
  PictureData changedSince(Uint8List old) {
    final changed = Uint8List.fromList(rgba);
    for (var i = 0; i + 3 < changed.length && i + 3 < old.length; i += 4) {
      if (changed[i] == old[i] &&
          changed[i + 1] == old[i + 1] &&
          changed[i + 2] == old[i + 2]) {
        changed.fillRange(i, i + 3, 0);
      }
    }
    return PictureData(width, height, changed);
  }

  /// In the middle of black rows of [rowWidth] pixels.
  PictureData centredIn(int rowWidth) {
    if (rowWidth <= width) return this;
    final wide = Uint8List(rowWidth * height * 4);
    final left = (rowWidth - width) ~/ 2;
    for (var y = 0; y < height; y++) {
      final from = y * width * 4;
      wide.setRange(
        (y * rowWidth + left) * 4,
        (y * rowWidth + left + width) * 4,
        rgba,
        from,
      );
    }
    return PictureData(rowWidth, height, wide);
  }
}

/// Both channels of a received APT picture as they arrived, so that it can be
/// shown in color or with the channels side by side.
class AptChannels {
  const AptChannels(this.grey, this.about);

  /// Pixels in a row: 909 of channel A, then as many of channel B.
  static const rowWidth = 1818;

  final Uint8List grey;

  /// The format and, if the sender announced it, the width.
  final int about;

  bool get isColor => about & 15 == 1;
  int get height => grey.length ~/ rowWidth;

  AptChannels from(int row) =>
      AptChannels(Uint8List.sublistView(grey, row * rowWidth), about);

  static const _header = 'SQAPT1\n';

  Uint8List toFile() => Uint8List.fromList([
    ...ascii.encode(_header),
    about,
    ...gzip.encode(grey),
  ]);

  /// Throws a [FormatException] if it is something else.
  static AptChannels fromFile(Uint8List bytes) {
    if (bytes.length <= _header.length ||
        ascii.decode(bytes.sublist(0, _header.length), allowInvalid: true) !=
            _header) {
      throw const FormatException('Not a file with APT channels');
    }
    final grey = gzip.decode(bytes.sublist(_header.length + 1));
    return AptChannels(Uint8List.fromList(grey), bytes[_header.length]);
  }
}

/// Stands for a picture in the text of a radiogram.
const pictureMark = '\x05';

class OutgoingPicture {
  const OutgoingPicture(
    this.data, {
    required this.color,
    required this.samples,
  });
  final PictureData data;
  final bool color;

  /// Samples per byte: 8, 4 or 2.
  final int samples;
}

class TextRun {
  const TextRun(this.kind, this.text);
  final TextKind kind;
  final String text;
}

const _noSignal = -100;

final class FdStatus extends Struct {
  @Double()
  external double frequency;
  @Double()
  external double metric;
  @Double()
  external double peak;
  @Int32()
  external int state;
  @Int32()
  external int mode;
  @Int32()
  external int bandwidth;
  @Int32()
  external int inputOk;
  @Int32()
  external int outputOk;
  @Int32()
  external int waterfallSeq;
  @Int32()
  external int rasterSeq;
  @Int32()
  external int pictureSeq;
  @Int32()
  external int pictureWidth;
  @Int32()
  external int pictureHeight;
  @Int32()
  external int savedSeq;
  @Int32()
  external int savedWidth;
  @Int32()
  external int savedHeight;
  @Int32()
  external int cwRxWpm;
  @Int32()
  external int txPercent;
  @Int32()
  external int savedSource;
  @Int32()
  external int pictureCount;
  @Double()
  external double snr;
  @Double()
  external double txScan;
}

/// The interface the UI uses, so that widget tests can substitute a fake.
abstract class Engine {
  List<Mode> get modes;

  /// Android device ids; 0 is the system default, -1 none.
  void start(int input, int output);
  void stop();
  void setAudioDevices(int input, int output);

  /// Play on the left side only, for devices with several loudspeakers.
  void setOneSide({required bool on});

  /// Whether the phone has a microphone source without processing.
  void setUnprocessed({required bool on});
  void setMode(int id);
  void setFrequency(double hz);
  void setCallsign(String call);

  /// WEFAX: receive a picture now, or wait for the next one.
  void fax({required bool receive});
  void transmit(String text, {required bool end});
  void tune();

  /// The size of the pictures that a mode sends, or null if it sends none. A
  /// height of 0 stands for any height.
  ({int width, int height})? pictureSize(int mode);

  /// Sends RGBA pixels of that size.
  void transmitPicture(Uint8List rgba);

  /// Sends [text] with a picture in the place of each [pictureMark]. Only for
  /// MFSK modes with pictures.
  void transmitRadiogram(String text, List<OutgoingPicture> pictures);
  void receive({required bool immediate});
  void setOption(String name, double value);

  StatusSnapshot status();
  List<TextRun> readText();

  /// The newest rows of the waterfall as RGBA, newest first, and the number of
  /// all rows so far.
  ({int total, Uint8List rgba}) waterfall(int rows, WaterfallRange range);

  /// The signal strength in the newest row, [waterfallWidth] bytes: 0 is 3 dB
  /// below the noise and 255 is 42 dB above it.
  Uint8List spectrum(WaterfallRange range);

  /// Sets 256 colors of 3 bytes, from no signal to the strongest one.
  void setWaterfallColors(Uint8List palette);

  /// New Feld Hell columns, each [RasterColumns.height] grey bytes.
  RasterColumns readRaster();
  Uint8List picture(int width, int height);

  /// The last complete fax.
  Uint8List savedPicture(int width, int height);

  /// Of the APT picture that arrives, or with [saved] of the last complete
  /// one; null for other pictures.
  AptChannels? aptChannels({required bool saved});
  PictureData renderApt(AptChannels channels, {required bool color});

  /// Makes a JPEG file of at most [maxBytes], if necessary smaller in width
  /// and height; null if that fails.
  Future<JpegFile?> makeJpeg(
    PictureData picture, {
    required int maxBytes,
    required bool progressive,
  });
}

class JpegFile {
  const JpegFile(this.bytes, this.width, this.height);
  final Uint8List bytes;
  final int width, height;
}

typedef _MakeJpegNative = Pointer<Uint8> Function(
  Pointer<Uint8>,
  Int32,
  Int32,
  Int32,
  Int32,
  Pointer<Int32>,
);
typedef _MakeJpeg = Pointer<Uint8> Function(
  Pointer<Uint8>,
  int,
  int,
  int,
  int,
  Pointer<Int32>,
);

JpegFile? _makeJpeg(PictureData picture, int maxBytes, bool progressive) =>
    using((a) {
      final lib = DynamicLibrary.open(_library);
      final rgba = a<Uint8>(picture.rgba.length);
      rgba.asTypedList(picture.rgba.length).setAll(0, picture.rgba);
      final info = a<Int32>(4);
      final jpeg = lib.lookupFunction<_MakeJpegNative, _MakeJpeg>('FdMakeJpeg')(
        rgba,
        picture.width,
        picture.height,
        maxBytes,
        progressive ? 1 : 0,
        info,
      );
      if (jpeg == nullptr) return null;
      final file = JpegFile(
        Uint8List.fromList(jpeg.asTypedList(info[0])),
        info[1],
        info[2],
      );
      lib.lookupFunction<
        Void Function(Pointer<Uint8>),
        void Function(Pointer<Uint8>)
      >('FdFreeJpeg')(jpeg);
      return file;
    });

const _library = 'libsignalquest.so';

class RasterColumns {
  const RasterColumns(this.height, this.bytes);
  final int height;
  final Uint8List bytes;
}

class StatusSnapshot {
  const StatusSnapshot({
    this.frequency = 1500,
    this.metric = 0,
    this.peak = 0,
    this.state = EngineState.stopped,
    this.mode = -1,
    this.bandwidth = 0,
    this.inputOk = false,
    this.outputOk = true,
    this.waterfallSeq = 0,
    this.rasterSeq = 0,
    this.pictureSeq = 0,
    this.pictureWidth = 0,
    this.pictureHeight = 0,
    this.savedSeq = 0,
    this.savedWidth = 0,
    this.savedHeight = 0,
    this.cwRxWpm = 0,
    this.txPercent = 0,
    this.txScan = -1,
    this.savedSource = PictureSource.mode,
    this.pictureCount = 0,
    this.snr,
  });
  final double frequency, metric, peak;
  final EngineState state;
  final int mode, bandwidth;
  final bool inputOk, outputOk;
  final int waterfallSeq, rasterSeq, pictureSeq, pictureWidth, pictureHeight;
  final int savedSeq, savedWidth, savedHeight;

  /// Speed of the received Morse code, 0 while it is not certain.
  final int cwRxWpm;

  bool get hasSignal => snr != null;

  /// What received the last saved picture.
  final PictureSource savedSource;

  /// How many pictures have begun.
  final int pictureCount;

  /// Where in the picture an SSTV transmission is, from 0 at the top to 1, or
  /// -1.
  final double txScan;

  /// How much of the picture has been sent.
  final int txPercent;

  /// Signal-to-noise ratio in dB in 2500 Hz, or null if there is no signal.
  final double? snr;
}

class NativeEngine implements Engine {
  NativeEngine() : _lib = DynamicLibrary.open(_library) {
    final count = _lib.lookupFunction<Int32 Function(), int Function()>(
      'FdModeCount',
    );
    final id = _lib.lookupFunction<Int32 Function(Int32), int Function(int)>(
      'FdModeId',
    );
    Pointer<Utf8> Function(int) str(String n) =>
        _lib.lookupFunction<
          Pointer<Utf8> Function(Int32),
          Pointer<Utf8> Function(int)
        >(n);
    final name = str('FdModeName'), group = str('FdModeGroup');
    final adif = str('FdModeAdif'), submode = str('FdModeAdifSubmode');
    final canTransmit = _lib
        .lookupFunction<Int32 Function(Int32), int Function(int)>(
          'FdModeCanTransmit',
        );
    modes = [
      for (var i = 0; i < count(); i++)
        Mode(
          id(i),
          name(i).toDartString(),
          group(i).toDartString(),
          canTransmit: canTransmit(i) != 0,
          adif: adif(i).toDartString(),
          adifSubmode: submode(i).toDartString(),
        ),
    ];
  }

  static const _bufSize = 16384;

  final DynamicLibrary _lib;
  // These live as long as the process.
  final _status = calloc<FdStatus>();
  final _buf = calloc<Uint8>(_bufSize);
  final _int = calloc<Int32>();
  final _wf = calloc<Uint8>(waterfallWidth * waterfallHeight * 4);

  @override
  late final List<Mode> modes;

  void Function() _void(String n) =>
      _lib.lookupFunction<Void Function(), void Function()>(n);
  void Function(int) _voidInt(String n) =>
      _lib.lookupFunction<Void Function(Int32), void Function(int)>(n);

  void Function(int, int) _voidInt2(String n) => _lib
      .lookupFunction<Void Function(Int32, Int32), void Function(int, int)>(n);

  late final _start = _voidInt2('FdStart');
  late final _stop = _void('FdStop');
  late final _setAudio = _voidInt2('FdSetAudioDevices');
  late final _setMode = _voidInt('FdSetMode');
  late final _setOneSide = _voidInt('FdSetOneSide');
  late final _setUnprocessed = _voidInt('FdSetUnprocessed');
  late final _setFrequency = _lib
      .lookupFunction<Void Function(Double), void Function(double)>(
        'FdSetFrequency',
      );
  late final _fax = _voidInt('FdFax');
  late final _setCallsign = _lib
      .lookupFunction<
        Void Function(Pointer<Utf8>),
        void Function(Pointer<Utf8>)
      >('FdSetCallsign');
  late final _transmit = _lib
      .lookupFunction<
        Void Function(Pointer<Utf8>, Int32),
        void Function(Pointer<Utf8>, int)
      >('FdTransmit');
  late final _pictureSize = _lib
      .lookupFunction<
        Int32 Function(Int32, Pointer<Int32>, Pointer<Int32>),
        int Function(int, Pointer<Int32>, Pointer<Int32>)
      >('FdPictureSize');
  late final _addPicture = _lib
      .lookupFunction<
        Void Function(Pointer<Uint8>, Int32, Int32, Int32, Int32),
        void Function(Pointer<Uint8>, int, int, int, int)
      >('FdAddPicture');
  late final _transmitRadiogram = _lib
      .lookupFunction<
        Void Function(Pointer<Utf8>),
        void Function(Pointer<Utf8>)
      >('FdTransmitRadiogram');
  late final _transmitPicture = _pictureReader('FdTransmitPicture');
  late final _tune = _void('FdTune');
  late final _receive = _voidInt('FdReceive');
  late final _setOption = _lib
      .lookupFunction<
        Int32 Function(Pointer<Utf8>, Double),
        int Function(Pointer<Utf8>, double)
      >('FdSetOption');
  late final _getStatus = _lib
      .lookupFunction<
        Void Function(Pointer<FdStatus>),
        void Function(Pointer<FdStatus>)
      >('FdGetStatus');
  late final _readText = _readBuf('FdReadText');
  late final _readRaster = _readBuf('FdReadRaster');
  late final _getWaterfall = _lib
      .lookupFunction<
        Int32 Function(Pointer<Uint8>, Int32, Double, Double),
        int Function(Pointer<Uint8>, int, double, double)
      >('FdGetWaterfall');
  late final _getSpectrum = _lib
      .lookupFunction<
        Void Function(Pointer<Uint8>, Double, Double),
        void Function(Pointer<Uint8>, double, double)
      >('FdGetSpectrum');
  late final _aptChannels = _lib
      .lookupFunction<
        Int32 Function(Int32, Pointer<Uint8>, Int32, Pointer<Int32>),
        int Function(int, Pointer<Uint8>, int, Pointer<Int32>)
      >('FdAptChannels');
  late final _renderApt = _lib
      .lookupFunction<
        Void Function(Pointer<Uint8>, Int32, Int32, Int32, Pointer<Uint8>),
        void Function(Pointer<Uint8>, int, int, int, Pointer<Uint8>)
      >('FdRenderApt');
  late final _aptWidth = _lib
      .lookupFunction<Int32 Function(Int32, Int32), int Function(int, int)>(
        'FdAptWidth',
      );
  late final _getPicture = _pictureReader('FdGetPicture');
  late final _getSavedPicture = _pictureReader('FdGetSavedPicture');

  void Function(Pointer<Uint8>, int) _pictureReader(String n) =>
      _lib.lookupFunction<
        Void Function(Pointer<Uint8>, Int32),
        void Function(Pointer<Uint8>, int)
      >(n);

  int Function(Pointer<Uint8>, int, Pointer<Int32>) _readBuf(String n) =>
      _lib.lookupFunction<
        Int32 Function(Pointer<Uint8>, Int32, Pointer<Int32>),
        int Function(Pointer<Uint8>, int, Pointer<Int32>)
      >(n);

  @override
  void start(int input, int output) => _start(input, output);
  @override
  void stop() => _stop();
  @override
  void setAudioDevices(int input, int output) => _setAudio(input, output);
  @override
  void setOneSide({required bool on}) => _setOneSide(on ? 1 : 0);

  @override
  void setUnprocessed({required bool on}) => _setUnprocessed(on ? 1 : 0);
  @override
  void setMode(int id) => _setMode(id);
  @override
  void setFrequency(double hz) => _setFrequency(hz);
  @override
  void setCallsign(String call) =>
      using((a) => _setCallsign(call.toNativeUtf8(allocator: a)));
  @override
  void fax({required bool receive}) => _fax(receive ? 1 : 0);
  @override
  ({int width, int height})? pictureSize(int mode) => using((a) {
    final size = a<Int32>(2);
    if (_pictureSize(mode, size, size + 1) == 0) return null;
    return (width: size[0], height: size[1]);
  });
  @override
  void transmitPicture(Uint8List rgba) => using((a) {
    final p = a<Uint8>(rgba.length);
    p.asTypedList(rgba.length).setAll(0, rgba);
    _transmitPicture(p, rgba.length);
  });
  @override
  void transmitRadiogram(String text, List<OutgoingPicture> pictures) =>
      using((a) {
        for (final OutgoingPicture(:data, :color, :samples) in pictures) {
          final p = a<Uint8>(data.rgba.length);
          p.asTypedList(data.rgba.length).setAll(0, data.rgba);
          _addPicture(p, data.width, data.height, color ? 1 : 0, samples);
        }
        _transmitRadiogram(text.toNativeUtf8(allocator: a));
      });
  @override
  void tune() => _tune();
  @override
  void receive({required bool immediate}) => _receive(immediate ? 1 : 0);

  @override
  void transmit(String text, {required bool end}) => using((a) {
    _transmit(text.toNativeUtf8(allocator: a), end ? 1 : 0);
  });

  @override
  void setOption(String name, double value) => using((a) {
    final ok = _setOption(name.toNativeUtf8(allocator: a), value);
    assert(ok != 0, 'unknown option $name');
  });

  @override
  StatusSnapshot status() {
    _getStatus(_status);
    final s = _status.ref;
    return StatusSnapshot(
      frequency: s.frequency,
      metric: s.metric,
      peak: s.peak,
      state: EngineState.values[s.state],
      mode: s.mode,
      bandwidth: s.bandwidth,
      inputOk: s.inputOk != 0,
      outputOk: s.outputOk != 0,
      waterfallSeq: s.waterfallSeq,
      rasterSeq: s.rasterSeq,
      pictureSeq: s.pictureSeq,
      pictureWidth: s.pictureWidth,
      pictureHeight: s.pictureHeight,
      savedSeq: s.savedSeq,
      savedWidth: s.savedWidth,
      savedHeight: s.savedHeight,
      cwRxWpm: s.cwRxWpm,
      txPercent: s.txPercent,
      txScan: s.txScan,
      savedSource: PictureSource.values[s.savedSource],
      pictureCount: s.pictureCount,
      snr: s.snr <= _noSignal ? null : s.snr,
    );
  }

  @override
  List<TextRun> readText() {
    final runs = <TextRun>[];
    int n;
    while ((n = _readText(_buf, _bufSize, _int)) > 0) {
      runs.add(
        TextRun(
          TextKind.values[_int.value],
          utf8.decode(_buf.asTypedList(n), allowMalformed: true),
        ),
      );
    }
    return runs;
  }

  @override
  Future<JpegFile?> makeJpeg(
    PictureData picture, {
    required int maxBytes,
    required bool progressive,
    // It can take seconds.
  }) => Isolate.run(() => _makeJpeg(picture, maxBytes, progressive));

  late final _setWaterfallColors = _lib
      .lookupFunction<
        Void Function(Pointer<Uint8>),
        void Function(Pointer<Uint8>)
      >('FdSetWaterfallColors');

  @override
  void setWaterfallColors(Uint8List palette) => using((a) {
    final p = a<Uint8>(palette.length);
    p.asTypedList(palette.length).setAll(0, palette);
    _setWaterfallColors(p);
  });

  @override
  ({int total, Uint8List rgba}) waterfall(int rows, WaterfallRange range) {
    final total = _getWaterfall(
      _wf,
      rows,
      range.first,
      range.span / waterfallWidth,
    );
    return (
      total: total,
      rgba: Uint8List.fromList(_wf.asTypedList(waterfallWidth * rows * 4)),
    );
  }

  @override
  Uint8List spectrum(WaterfallRange range) {
    _getSpectrum(_wf, range.first, range.span / waterfallWidth);
    return Uint8List.fromList(_wf.asTypedList(waterfallWidth));
  }

  @override
  RasterColumns readRaster() {
    final columns = _readRaster(_buf, _bufSize, _int);
    final height = _int.value;
    return RasterColumns(
      height,
      Uint8List.fromList(_buf.asTypedList(columns * height)),
    );
  }

  @override
  Uint8List picture(int width, int height) => _read(_getPicture, width, height);
  @override
  Uint8List savedPicture(int width, int height) =>
      _read(_getSavedPicture, width, height);

  @override
  AptChannels? aptChannels({required bool saved}) => using((a) {
    final which = saved ? 1 : 0;
    final about = a<Int32>();
    final size = _aptChannels(which, nullptr, 0, about);
    if (size == 0) return null;
    final p = a<Uint8>(size);
    // The receiver may have begun another picture meanwhile.
    final now = _aptChannels(which, p, size, about);
    if (now == 0) return null;
    return AptChannels(
      Uint8List.fromList(p.asTypedList(now < size ? now : size)),
      about.value,
    );
  });

  @override
  PictureData renderApt(AptChannels channels, {required bool color}) =>
      using((a) {
        final AptChannels(:grey, :height, :about) = channels;
        final width = _aptWidth(about, color ? 1 : 0);
        final from = a<Uint8>(grey.length);
        from.asTypedList(grey.length).setAll(0, grey);
        final to = a<Uint8>(width * height * 4);
        _renderApt(from, height, about, color ? 1 : 0, to);
        return PictureData(
          width,
          height,
          Uint8List.fromList(to.asTypedList(width * height * 4)),
        );
      });

  Uint8List _read(
    void Function(Pointer<Uint8>, int) get,
    int width,
    int height,
  ) => using((a) {
    final size = width * height * 4;
    final p = a<Uint8>(size);
    get(p, size);
    return Uint8List.fromList(p.asTypedList(size));
  });
}
