// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#include "dsp/sound_spectrum.h"

#include <pffft/pffft.h>

#include <algorithm>
#include <cmath>
#include <utility>

namespace dsp {

SoundSpectrum::SoundSpectrum(Sink sink)
    : sink_(std::move(sink)),
      setup_(pffft_new_setup(kSize, PFFFT_REAL)),
      window_(kSize),
      history_(kSize),
      windowed_(kSize),
      work_(kSize),
      power_(kSize / 2),
      bins_(kSize / 2) {
  int error;
  resampler_ = src_new(SRC_SINC_FASTEST, 1, &error);
  for (int i = 0; i < kSize; i++) {  // Blackman
    const double angle = 2 * M_PI * i / (kSize - 1);
    window_[i] =
        (0.42 - 0.5 * std::cos(angle) + 0.08 * std::cos(2 * angle)) * 2 / kSize;
  }
}

SoundSpectrum::~SoundSpectrum() {
  src_delete(resampler_);
  pffft_destroy_setup(setup_);
}

void SoundSpectrum::Process(const float *samples, int count, int rate) {
  if (rate == kSampleRate) {
    Add(samples, count);
    return;
  }
  SRC_DATA data = SRC_DATA();
  data.src_ratio = static_cast<double>(kSampleRate) / rate;
  resampled_.resize(static_cast<size_t>(count * data.src_ratio) + 64);
  data.data_in = samples;
  data.input_frames = count;
  data.data_out = resampled_.data();
  data.output_frames = resampled_.size();
  src_set_ratio(resampler_, data.src_ratio);
  if (src_process(resampler_, &data)) return;
  Add(resampled_.data(), data.output_frames_gen);
}

void SoundSpectrum::Add(const float *samples, int count) {
  while (count > 0) {
    if (filled_ == 0) {
      std::copy(history_.begin() + kStep, history_.end(), history_.begin());
    }
    const int size = std::min(count, kStep - filled_);
    std::copy(samples, samples + size, history_.end() - kStep + filled_);
    samples += size;
    count -= size;
    filled_ += size;
    if (filled_ == kStep) {
      filled_ = 0;
      Transform();
    }
  }
}

void SoundSpectrum::Transform() {
  Multiply(windowed_.data(), window_.data(), history_.data(), kSize);
  pffft_transform_ordered(setup_, windowed_.data(),
                          reinterpret_cast<float *>(bins_.data()), work_.data(),
                          PFFFT_FORWARD);
  // PFFFT puts the highest frequency into the imaginary part of the first bin.
  bins_[0] = 0;
  PowerDb(power_.data(), bins_.data(), kSize / 2);
  sink_(power_.data());
}

}  // namespace dsp
