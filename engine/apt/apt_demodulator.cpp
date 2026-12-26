// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#include "apt/apt_demodulator.h"

#include <algorithm>
#include <cmath>

#include "apt/apt_codec.h"

namespace apt {
namespace {

// A sideband is 2080 Hz wide. What is below it is the hum of a room.
constexpr int kTaps = 255;
constexpr double kCutoffHz = 2130;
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

// The sidebands are compared where both sync patterns have their tones, 1040
// and 832 Hz from the carrier. Low noise does not reach that far.
constexpr double kToneHz = 936;
constexpr float kToneMemory = 0.94;  // about 200 Hz wide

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
  sum_ = previous_ = last_sum_ = 0;
  lower_tone_ = upper_tone_ = last_both_ = 0;
  turn_ = 0;
  lower_power_ = upper_power_ = 0;
  single_ = false;
  squares_ = 0;
  norms_ = 0;
  square_ = mean_ = 0;
  norm_ = coherent_ = total_ = 0;
  synchronous_ = false;
}

double Demodulator::offset_hz() const {
  return frequency_ * kSampleRate / (2 * M_PI);
}

void Demodulator::Process(const double* samples, int count,
                          std::vector<float>* out,
                          std::vector<float>* envelope) {
  const std::complex<float> tone_turn = std::polar(
      kToneMemory, static_cast<float>(2 * M_PI * kToneHz / kSampleRate));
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
      // The difference removes the carrier.
      lower_tone_ = lower_tone_ * std::conj(tone_turn) + both - last_both_;
      upper_tone_ = upper_tone_ * tone_turn + both - last_both_;
      last_both_ = both;
      lower_power_ += std::norm(lower_tone_);
      upper_power_ += std::norm(upper_tone_);
      sum_ += both;
      squares_ += both * both;
      norms_ += std::norm(both);
      const float size_now = std::abs(both);
      envelope->push_back(size_now);
      out->push_back(single_        ? std::max(0.0f, 2 * lower.real())
                     : synchronous_ ? both.real()
                                    : size_now);
    }
    samples += size;
    count -= size;
    filled_ += size;
    if (filled_ == kStep) {
      filled_ = 0;
      // Two steps, so that only what is near the carrier counts. Even SSB
      // radios let that through on both of its sides.
      JudgeSidebands();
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
  if (synchronous_) {
    // The square of both sidebands together has twice the phase of the carrier.
    // Dark parts say little about it.
    const double error =
        std::arg(square_) / 2 * std::min(1.0, norm_ / std::max(1e-30, total_));
    frequency_ += kFrequencyGain * error;
    frequency_ = std::min(kHighest, std::max(kLowest, frequency_));
    std::complex<double> turn = std::polar(1.0, -kPhaseGain * error);
    // That leaves two possibilities. The rest of the carrier decides.
    if (mean_.real() < 0) {
      turn = -turn;
      mean_ = -mean_;
    }
    phase_ *= std::complex<float>(turn);
    square_ *= turn * turn;
    return;
  }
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

void Demodulator::JudgeSidebands() {
  square_ += 0.05 * (std::complex<double>(squares_) - square_);
  norm_ += 0.05 * (norms_ - norm_);
  // About a second. If this changed within a line, the line would be lost.
  constexpr double kSlow = 0.003;
  coherent_ += kSlow * (std::abs(square_) - coherent_);
  total_ += kSlow * (norms_ - total_);
  mean_ += kSlow * (std::complex<double>(sum_) - mean_);
  squares_ = 0;
  norms_ = 0;
  // 1 for a signal that is only brighter and darker, 0 for noise.
  const double order = coherent_ / std::max(1e-30, total_);
  if (order > 0.7 && !single_) synchronous_ = true;
  if (order < 0.5 || single_) synchronous_ = false;
}

void Demodulator::CompareSidebands() {
  // Noise has both, too. A room can weaken one of them.
  if (upper_power_ < 0.15 * lower_power_) single_ = true;
  if (upper_power_ > 0.3 * lower_power_) single_ = false;
  lower_power_ *= 0.99;  // for 0.3 seconds
  upper_power_ *= 0.99;
}

}  // namespace apt
