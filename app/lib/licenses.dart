// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

/// Adds the licences of the native code and the data to Flutter's own list.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Asset name (in assets/licenses) and the parts of the app it covers.
const _licenses = {
  'GPL-3.0': ['SignalQuest', 'fldigi'],
  'LGPL-3.0': ['MMSSTV', 'VOLK'],
  'cpu_features': ['cpu_features'],
  'LGPL-2.0': ['tiniconv', 'Hamlib locator'],
  'open-kgstv': ['Open KG-STV'],
  'scamp': ['SCAMP protocol'],
  'portaudio-ringbuffer': ['PortAudio ring buffer'],
  'libsamplerate': ['libsamplerate'],
  'pffft': ['PFFFT'],
  'libjpeg-turbo': ['libjpeg-turbo'],
  'llvm-libcxx': ['LLVM libc++'],
  'Apache-2.0': ['AndroidX', 'Guava', 'JSpecify', 'Kotlin', 'Okio', 'ReLinker'],
  'protobuf': ['Protocol Buffers'],
  'brand': ['SignalQuest name and logo'],
  'data': ['GeoNames', 'Natural Earth', 'OpenWeatherMap', 'SDR++ color maps'],
};

void registerLicenses() => LicenseRegistry.addLicense(() async* {
  for (final MapEntry(key: name, value: packages) in _licenses.entries) {
    yield LicenseEntryWithLineBreaks(
      packages,
      await rootBundle.loadString('assets/licenses/$name.txt'),
    );
  }
});
