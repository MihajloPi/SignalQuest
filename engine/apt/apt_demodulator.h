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
  /// Adds one value for each sample to out.
  void Process(const double* samples, int count, std::vector<float>* out);
  /// True if the upper sideband is missing.
  bool single_sideband() const { return single_; }
  /// How far the carrier is from kCarrierHz.
  double offset_hz() const;

 private:
  void FollowCarrier(std::complex<float> sum);
  void CompareSidebands();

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

  // Changes of the two sidebands since the last sample, squared and averaged.
  std::complex<float> last_lower_ = 0, last_upper_ = 0;
  double lower_power_ = 0, upper_power_ = 0;
  bool single_ = false;
};

}  // namespace apt

#endif  // SIGNALQUEST_APT_APT_DEMODULATOR_H_
