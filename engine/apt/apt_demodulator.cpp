// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#include "apt/apt_demodulator.h"

#include <algorithm>
#include <cmath>

#include "apt/apt_codec.h"

namespace apt {
namespace {

constexpr int kTaps = 127;
constexpr double kCutoffHz = 2350;
constexpr double kCarrier = 2 * M_PI * kCarrierHz / kSampleRate;
// The carrier for SSB is lower, and radios can be mistuned. Between signals the
// oscillator waits in the middle.
constexpr double kLowest = 2 * M_PI * -200 / kSampleRate;
constexpr double kHighest = 2 * M_PI * 100 / kSampleRate;
constexpr double kMiddle = (kLowest + kHighest) / 2;

// The oscillator is corrected after so many samples.
constexpr int kStep = 32;
constexpr double kPhaseGain = 0.05;
constexpr double kFrequencyGain = 0.0013 / kStep;
constexpr double kTurnSmoothing = 0.02;  // 0.15 seconds
constexpr double kTurnGain = 0.007;
// A larger error cannot be corrected by the phase.
constexpr double kLargeTurn = 2 * M_PI * 4 * kStep / kSampleRate;

double Sinc(double x) {
  return std::abs(x) < 1e-9 ? 1 : std::sin(M_PI * x) / (M_PI * x);
}

}  // namespace

Demodulator::Demodulator()
    : both_taps_(kTaps),
      lower_taps_(kTaps),
      input_(kStep),
      mixed_(kTaps - 1 + kStep) {
  double both_sum = 0;
  double lower_sum = 0;
  std::vector<double> lower(kTaps);
  for (int i = 0; i < kTaps; ++i) {
    const double x = i - (kTaps - 1) / 2;
    const double window = 0.54 + 0.46 * std::cos(2 * M_PI * x / (kTaps - 1));
    both_taps_[i] = Sinc(2 * kCutoffHz / kSampleRate * x) * window;
    both_sum += both_taps_[i];
    lower[i] = Sinc(kCutoffHz / kSampleRate * x) * window;
    lower_sum += lower[i];
  }
  for (int i = 0; i < kTaps; ++i) {
    both_taps_[i] /= both_sum;
    // Moved down by half its width, so that its edge is at the carrier. There
    // both sides of the edge add up to 1 when the imaginary part is dropped.
    const double angle = M_PI * kCutoffHz / kSampleRate * (i - (kTaps - 1) / 2);
    lower_taps_[i] = std::polar(lower[i] / lower_sum, angle);
  }
  Reset();
}

void Demodulator::Reset() {
  std::fill(mixed_.begin(), mixed_.end(), 0);
  phase_ = 1;
  frequency_ = kMiddle;
  strength_ = power_ = 0;
  filled_ = 0;
  sum_ = previous_ = last_sum_ = last_lower_ = last_upper_ = 0;
  turn_ = 0;
  lower_power_ = upper_power_ = 0;
  single_ = false;
}

double Demodulator::offset_hz() const {
  return frequency_ * kSampleRate / (2 * M_PI);
}

void Demodulator::Process(const double* samples, int count,
                          std::vector<float>* out) {
  while (count > 0) {
    const int size = std::min(count, kStep - filled_);
    std::copy(samples, samples + size, input_.begin());
    const std::complex<float> step =
        std::polar(1.0f, static_cast<float>(-kCarrier - frequency_));
    dsp::Shift(&mixed_[kTaps - 1], input_.data(), step, &phase_, size);
    for (int i = 0; i < size; ++i) {
      const std::complex<float> both =
          dsp::DotProduct(&mixed_[i], both_taps_.data(), kTaps);
      const std::complex<float> lower =
          dsp::DotProduct(&mixed_[i], lower_taps_.data(), kTaps);
      const std::complex<float> upper = both - lower;
      lower_power_ += std::norm(lower - last_lower_);
      upper_power_ += std::norm(upper - last_upper_);
      last_lower_ = lower;
      last_upper_ = upper;
      sum_ += both;
      out->push_back(single_ ? std::max(0.0f, 2 * lower.real())
                             : std::abs(both));
    }
    samples += size;
    count -= size;
    filled_ += size;
    if (filled_ == kStep) {
      filled_ = 0;
      // Two steps, so that only what is near the carrier counts. Even SSB
      // radios let that through on both of its sides.
      FollowCarrier(sum_ + previous_);
      CompareSidebands();
      previous_ = sum_;
      sum_ = 0;
    }
    // The next samples follow the last ones.
    std::copy(mixed_.begin() + size, mixed_.begin() + size + kTaps - 1,
              mixed_.begin());
  }
}

void Demodulator::FollowCarrier(std::complex<float> sum) {
  phase_ /= std::abs(phase_);
  // The brightness is never negative, so the carrier dominates.
  const double size = std::abs(sum);
  strength_ += 0.01 * (size - strength_);
  turn_ += kTurnSmoothing *
           (std::complex<double>(sum * std::conj(last_sum_)) - turn_);
  power_ += kTurnSmoothing * (size * size - power_);
  last_sum_ = sum;
  if (std::abs(turn_) < 0.5 * power_) {  // only noise
    frequency_ += 0.01 * (kMiddle - frequency_);
    return;
  }
  const double turn = std::arg(turn_);
  if (std::abs(turn) > kLargeTurn) {
    frequency_ += kTurnGain * turn / kStep;
  } else if (strength_ > 0) {
    // Dark parts say little about the phase.
    const double error = std::arg(sum) * std::min(1.0, size / strength_);
    frequency_ += kFrequencyGain * error;
    phase_ *= std::polar(1.0f, static_cast<float>(-kPhaseGain * error));
  }
  frequency_ = std::min(kHighest, std::max(kLowest, frequency_));
}

void Demodulator::CompareSidebands() {
  // Noise has both, too. A part of the upper one only distorts the picture.
  if (upper_power_ < 0.5 * lower_power_) single_ = true;
  if (upper_power_ > 0.7 * lower_power_) single_ = false;
  lower_power_ *= 0.99;  // for 0.3 seconds
  upper_power_ *= 0.99;
}

}  // namespace apt
