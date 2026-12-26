// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// Finds the brightness of an APT signal. APT has two sidebands with the same
// content, from 320 to 4480 Hz. Radios for SSB only let the lower one through,
// which is enough together with the carrier.
#ifndef SIGNALQUEST_APT_APT_DEMODULATOR_H_
#define SIGNALQUEST_APT_APT_DEMODULATOR_H_

#include <complex>
#include <vector>

#include "dsp/kernels.h"

namespace apt {

class Demodulator {
 public:
  Demodulator();
  void Reset();
  /// Adds one value for each sample to out, and the envelope of the signal to
  /// envelope. That is worse for SSB and when the carrier is weak, but echoes
  /// cannot mislead it.
  void Process(const double* samples, int count, std::vector<float>* out,
               std::vector<float>* envelope);
  /// True if the upper sideband is missing.
  bool single_sideband() const { return single_; }
  /// How far the carrier is from kCarrierHz.
  double offset_hz() const;

 private:
  void FollowCarrier(std::complex<float> sum);
  void CompareSidebands();
  void JudgeSidebands();

  dsp::FloatBuffer both_taps_;     // passes both sidebands
  dsp::ComplexBuffer lower_taps_;  // passes the lower one and half the carrier
  dsp::ComplexBuffer input_, mixed_;

  // The oscillator that follows the carrier. In radians, for one sample.
  std::complex<float> phase_ = 1;
  double frequency_ = 0;
  int filled_ = 0;  // samples in sum_
  std::complex<float> sum_ = 0, previous_ = 0, last_sum_ = 0;
  std::complex<double> turn_ = 0;    // between two sums, averaged
  double strength_ = 0, power_ = 0;  // of the sums, averaged

  // What the two sidebands have near the tones of the sync patterns, and its
  // power, averaged.
  std::complex<float> lower_tone_ = 0, upper_tone_ = 0, last_both_ = 0;
  double lower_power_ = 0, upper_power_ = 0;
  bool single_ = false;

  // Where both sidebands arrive alike, their sum has the phase of the carrier.
  // The brightness is then known even if the carrier was cancelled on the way.
  std::complex<float> squares_ = 0;  // sum over the samples of a step
  float norms_ = 0;
  std::complex<double> square_ = 0;  // averaged over a part of a line
  double norm_ = 0;
  // Averaged over some lines.
  std::complex<double> mean_ = 0;
  double coherent_ = 0, total_ = 0;
  bool synchronous_ = false;
};

}  // namespace apt

#endif  // SIGNALQUEST_APT_APT_DEMODULATOR_H_
