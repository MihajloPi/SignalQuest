// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

/// The modes that carry files, and how fast they are.
library;

import 'engine.dart';

/// Characters per second, measured with the modems of this app. Only modes
/// that pass base64 text unchanged are listed.
const _speeds = <String, double>{
  'BPSK-31': 3.3,
  'BPSK-63': 6.5,
  'BPSK-125': 13.2,
  'BPSK-63F': 4.0,
  'BPSK-250': 26.3,
  'BPSK-500': 51.9,
  'BPSK-1000': 101.1,
  '12xPSK125': 147.7,
  '6xPSK250': 160.0,
  '2xPSK500': 106.7,
  '4xPSK500': 213.3,
  '2xPSK800': 174.5,
  '2xPSK1000': 213.3,
  'PSK-125R': 8.0,
  'PSK-250R': 16.1,
  'PSK-500R': 32.0,
  'PSK-1000R': 64.0,
  '2xPSK250R': 32.0,
  '3xPSK250R': 49.2,
  '2xPSK500R': 64.0,
  '3xPSK500R': 96.0,
  '2xPSK800R': 106.7,
  '2xPSK1000R': 128.0,
  'QPSK-31': 3.3,
  'QPSK-63': 6.5,
  'QPSK-125': 13.2,
  'QPSK-250': 26.3,
  'QPSK-500': 51.9,
  '8PSK-125': 48.0,
  '8PSK-250': 96.0,
  '8PSK-125FL': 24.0,
  '8PSK-500': 192.0,
  '8PSK-250FL': 48.0,
  '8PSK-1000': 384.0,
  '8PSK-125F': 24.0,
  '8PSK-500F': 128.0,
  '8PSK-1000F': 274.3,
  'OLIVIA': 2.9,
  '8PSK-1200F': 320.0,
  'OL 4-125': 1.0,
  '8PSK-250F': 48.0,
  'OL 4-500': 3.9,
  'OL 4-250': 1.9,
  'OL 4-2K': 15.5,
  'OL 4-1K': 7.7,
  'OL 8-250': 1.4,
  'OL 8-125': 0.7,
  'OL 8-500': 2.9,
  'OL 8-1K': 5.8,
  'OL 8-2K': 11.6,
  'OL 16-500': 2.0,
  'OL 16-1K': 3.9,
  'OL 16-2K': 7.8,
  'OL 32-1K': 2.4,
  'OL 32-2K': 4.8,
  'OL 64-1K': 1.4,
  'OL 64-2K': 2.8,
  'OL 64-500': 0.7,
  'MFSK-8': 2.5,
  'MFSK-32': 8.1,
  'MFSK-16': 4.0,
  'MFSK-11': 2.8,
  'MFSK-31': 6.0,
  'MFSK-22': 5.5,
  'MFSK-4': 1.3,
  'MFSK-64': 16.1,
  'MFSK-128': 32.5,
  'MFSK-64L': 16.1,
  'MFSK-128L': 32.0,
  'THOR 8': 2.0,
  'THOR 4': 1.0,
  'THOR 5': 1.4,
  'THOR 11': 2.8,
  'THOR Micro': 0.5,
  'THOR 16': 4.0,
  'THOR 22': 5.5,
  'THOR 32': 8.0,
  'THOR 25': 6.4,
  'THOR 44': 11.1,
  'THOR 56': 14.2,
  'THOR 50 x1': 12.8,
  'THOR 50 x2': 12.8,
  'THOR 25 x4': 6.4,
  'THOR 100': 25.6,
  'DominoEX 8': 4.0,
  'DominoEX 4': 2.0,
  'DominoEX Micro': 1.0,
  'DominoEX 5': 2.7,
  'DominoEX 16': 7.9,
  'DominoEX 11': 5.5,
  'DominoEX 22': 11.0,
  'DominoEX 44': 21.8,
  'MT63-500S': 4.9,
  'MT63-500L': 4.9,
  'DominoEX 88': 43.6,
  'MT63-1000S': 9.8,
  'MT63-1000L': 9.8,
  'MT63-2000S': 19.8,
  'MT63-2000L': 19.8,
  'FSQ-4.5': 2.4,
  'FSQ-3': 1.8,
  'FSQ-2': 1.2,
  'FSQ-1.5': 0.9,
  'FSQ-6': 3.6,
  'IFKP-2': 4.8,
  'IFKP-1': 2.4,
  'IFKP-0.5': 1.2,
  '4xPSK63R': 16.0,
  '5xPSK63R': 20.0,
  '10xPSK63R': 40.0,
  '4xPSK125R': 32.0,
  '20xPSK63R': 80.0,
  '32xPSK63R': 128.0,
  '5xPSK125R': 40.0,
  '10xPSK125R': 80.0,
  '12xPSK125R': 96.0,
  '16xPSK125R': 128.0,
  '5xPSK250R': 83.5,
  '6xPSK250R': 96.0,
  '7xPSK250R': 112.9,
  '4xPSK500R': 128.0,
};

/// Modes that did not get from the speaker of a phone to a microphone in the
/// same room, although the signal was 20 dB above the noise.
const _cleanLinkOnly = {
  '8PSK-1000',
  '8PSK-1000F',
  '8PSK-1200F', // not tested, but faster than the others
  '8PSK-500',
  '8PSK-500F',
  '8PSK-250',
  'PSK-1000R',
};

bool needsCleanLink(Mode mode) => _cleanLinkOnly.contains(mode.name);

/// Its speed depends on the baud rate, and it needs 7 or 8 bit characters.
const customRtty = 'RTTY custom';

/// Baud rates of [customRtty], in the order of the option `rtty_baud`.
const rttyBauds = <double>[45, 45.45, 50, 56, 75, 100, 110, 150, 200, 300];

const _rttyBits = 9.7; // per character of 7 bits, with start, stop and idle

/// Characters per second, or null if [mode] cannot carry files.
double? fileSpeed(Mode mode, {int rttyBaud = 1}) => mode.name == customRtty
    ? rttyBauds[rttyBaud] / _rttyBits
    : _speeds[mode.name];
