// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#ifndef SIGNALQUEST_SSTV_FSK_ID_H_
#define SIGNALQUEST_SSTV_FSK_ID_H_

#include <complex>
#include <cstdint>
#include <functional>
#include <string>
#include <vector>

#include "dsp/kernels.h"

namespace sstv {

/// Decodes the callsign that follows an SSTV picture (FSKID): 45.45 baud, 1900
/// Hz for one and 2100 Hz for zero, six bits a character.
///
/// Unlike the decoder of MMSSTV it uses the whole length of each bit, finds the
/// timing from the known start, and tries to remove the echo of the bit before.
/// That makes it work in rooms, from a speaker to a microphone.
class FskIdDecoder {
 public:
  using Callback = std::function<void(const std::string &)>;
  explicit FskIdDecoder(Callback on_callsign);

  /// Samples at 11025 Hz of any level.
  void Process(const double *samples, int count);
  void Reset();
  /// A picture has just ended. Identifications are accepted only here: their
  /// checksum is short, and in a picture something always fits by chance.
  void Expect();

 private:
  // The tones are measured in steps of 2 ms.
  static constexpr int kStep = 22;
  static constexpr int kHistory = 2048;

  struct Bit {
    float one, zero;  // Energy of the tones.
  };

  void Measure();
  // From 0 to size steps after the start.
  Bit Energy(double start, int size) const;
  // How well the start of an identification fits, from -1 to 1.
  float MatchStart(int64_t start) const;
  bool Decode(double start, float echo, std::string *callsign) const;
  void TryToDecode();

  Callback on_callsign_;
  dsp::FloatBuffer block_;
  dsp::ComplexBuffer one_tone_, zero_tone_;
  int filled_ = 0;
  std::vector<std::complex<float>> one_, zero_;  // Rings of steps.
  std::complex<float> one_phase_, zero_phase_;
  int64_t steps_ = 0;
  struct Start {
    int64_t step;
    float match;
  };
  std::vector<Start> starts_;  // Of what may be identifications.
  int64_t expected_from_ = 0, expected_to_ = 0;
  float last_match_ = 0;
  float match_before_ = 0;
};

}  // namespace sstv

#endif  // SIGNALQUEST_SSTV_FSK_ID_H_
