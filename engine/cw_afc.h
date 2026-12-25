// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// Receiving Morse code with a filter that fits its speed. Such a filter is so
// narrow that a finger on the waterfall cannot hit a signal well enough, so the
// receiver also looks for the carrier around the frequency that was chosen.
#ifndef FLDIGI_HEADLESS_CW_AFC_H_
#define FLDIGI_HEADLESS_CW_AFC_H_

#include <algorithm>
#include <cmath>
#include <vector>

#include "dsp/kernels.h"

/// The width of the receive filter in Hz. Measured: wider ones let in more
/// noise, and narrower ones blur the dots or need a more exact frequency.
inline int CwFilterWidth(double wpm) {
  return std::max(40, (int)std::lround(1.5 * wpm));
}

class CwAfc {
 public:
  /// Takes received samples and the frequency the receiver is tuned to.
  /// Returns the frequency it should have, which is mostly the same.
  double Add(const double *samples, size_t size, double frequency, int rate,
             int filter_width) {
    if (frequency != tuned_ || rate != rate_) Start(frequency, rate);
    // Each change disturbs the decoder, and a wide filter allows a larger error
    tolerance_ = std::max(4.0, filter_width / 8.0);
    for (size_t i = 0; i < size; i++) {
      frame_[filled_++] = samples[i];
      if (filled_ < kFrame) continue;
      Measure();
      std::copy(frame_.begin() + kFrame / 2, frame_.end(), frame_.begin());
      filled_ = kFrame / 2;
      if (++frames_ >= kFirst) tuned_ = Best();
    }
    return tuned_;
  }

  /// How far from the chosen frequency to look, up to 50 Hz. Applies from the
  /// next change of the frequency.
  void SetRange(double hz) { next_range_ = hz; }

  /// The receiver could not take exactly the frequency that Add() returned.
  void Accept(double frequency) { tuned_ = frequency; }

 private:
  static const size_t kFrame = 4096;  // half a second
  static const int kSide = 20;        // steps to each side
  static const int kCount = 2 * kSide + 1;
  static const int kFirst = 4;  // frames before the first decision
  static constexpr double kStep = 2.5;

  void Start(double frequency, int rate) {
    chosen_ = tuned_ = frequency;
    reach_ =
        std::min(kSide, std::max(1, (int)std::lround(next_range_ / kStep)));
    rate_ = rate;
    filled_ = 0;
    frames_ = 0;
    frame_.assign(kFrame, 0);
    power_.assign(kCount, 0);
    waves_.clear();  // made when they are needed: tuning may still go on
  }

  void MakeWaves() {
    waves_.resize(2 * kCount * kFrame);
    double *out = waves_.data();
    for (int k = 0; k < kCount; k++) {
      const double w = 2 * M_PI * (chosen_ + (k - kSide) * kStep) / rate_;
      for (size_t i = 0; i < kFrame; i++) {
        const double hann = 0.5 - 0.5 * cos(2 * M_PI * i / kFrame);
        out[i] = hann * cos(w * i);
        out[i + kFrame] = hann * sin(w * i);
      }
      out += 2 * kFrame;
    }
  }

  void Measure() {
    if (waves_.empty()) MakeWaves();
    const double *wave = waves_.data();
    for (double &p : power_) {
      const double re = dsp::DotProduct(frame_.data(), wave, kFrame);
      const double im = dsp::DotProduct(frame_.data(), wave + kFrame, kFrame);
      p += (re * re + im * im - p) * std::max(0.2, 1.0 / (frames_ + 1));
      wave += 2 * kFrame;
    }
  }

  double Best() const {
    std::vector<double> sorted(power_);
    std::nth_element(sorted.begin(), sorted.begin() + kSide, sorted.end());
    const double noise = sorted[kSide];
    const int best = std::max_element(power_.begin() + kSide - reach_,
                                      power_.begin() + kSide + reach_ + 1) -
                     power_.begin();
    if (power_[best] < 8 * noise) return tuned_;

    double at = best;
    if (best > 0 && best < kCount - 1) {
      // The top of a parabola through three points
      const double a = power_[best - 1], b = power_[best], c = power_[best + 1];
      if (a + c < 2 * b) at += 0.5 * (a - c) / (a - 2 * b + c);
    }
    const double found = std::round(chosen_ + (at - kSide) * kStep);
    const double away = std::fabs(found - tuned_);
    if (away < tolerance_) return tuned_;
    if (away <= 3 * kStep) return found;

    // Another station has to be much stronger than the one being received.
    double here = 0;
    for (int k = 0; k < kCount; k++)
      if (std::fabs(chosen_ + (k - kSide) * kStep - tuned_) <= 2 * kStep)
        here = std::max(here, power_[k]);
    return power_[best] > 4 * here ? found : tuned_;
  }

  double chosen_ = -1, tuned_ = -1;
  double next_range_ = kSide * kStep, tolerance_ = 4;
  int reach_ = kSide;  // steps
  int rate_ = 0, frames_ = 0;
  size_t filled_ = 0;
  dsp::Buffer frame_, waves_;
  std::vector<double> power_;
};

#endif  // FLDIGI_HEADLESS_CW_AFC_H_
