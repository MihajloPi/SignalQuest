// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// The spectrum of the sound card's signal for the display, up to 24 kHz. The
// modems work with lower sample rates, which do not contain these frequencies.
#ifndef SIGNALQUEST_DSP_SOUND_SPECTRUM_H_
#define SIGNALQUEST_DSP_SOUND_SPECTRUM_H_

#include <samplerate.h>

#include <functional>

#include "dsp/kernels.h"

struct PFFFT_Setup;

namespace dsp {

class SoundSpectrum {
 public:
  /// Has a multiple of the PFFFT block length, and bins of 1 Hz.
  static constexpr int kSampleRate = 48000;
  static constexpr int kSize = 48000;
  /// Samples between two spectra, 64 ms.
  static constexpr int kStep = 3072;

  /// Gets the power in dB of each frequency from 0 to kSize / 2 - 1 Hz.
  typedef std::function<void(const float *db)> Sink;

  explicit SoundSpectrum(Sink sink);
  ~SoundSpectrum();
  SoundSpectrum(const SoundSpectrum &) = delete;
  SoundSpectrum &operator=(const SoundSpectrum &) = delete;

  void Process(const float *samples, int count, int rate);

 private:
  void Add(const float *samples, int count);
  void Transform();

  const Sink sink_;
  PFFFT_Setup *const setup_;
  SRC_STATE *resampler_;
  FloatBuffer window_, history_, windowed_, work_, power_;
  ComplexBuffer bins_;
  std::vector<float> resampled_;
  int filled_ = 0;  // samples at the end of history_ that are new
};

}  // namespace dsp

#endif  // SIGNALQUEST_DSP_SOUND_SPECTRUM_H_
