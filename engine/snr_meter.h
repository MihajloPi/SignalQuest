// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// Estimates the signal-to-noise ratio of the selected signal from the
// spectrum, in the same way for every mode.
#ifndef FLDIGI_HEADLESS_SNR_METER_H_
#define FLDIGI_HEADLESS_SNR_METER_H_

#include <algorithm>
#include <cmath>
#include <vector>

class SnrMeter {
 public:
  /// Reported while no signal is found.
  static constexpr double kNoSignal = -100;

  /// Takes a new spectrum with the power of each Hz, and the band of the
  /// signal. Returns the average power of the signal relative to the noise in
  /// 2500 Hz, in dB.
  double Add(const std::vector<double> &power, int low, int high) {
    if (average_.size() != power.size()) average_ = recent_ = power;
    for (size_t i = 0; i < power.size(); i++) {
      average_[i] += kSmoothing * (power[i] - average_[i]);
      recent_[i] += kRecentSmoothing * (power[i] - recent_[i]);
    }
    // The average of a strong signal stays high long after its end.
    if (Measure(recent_, low, high) > kNoSignal) {
      silent_ = 0;
    } else if (++silent_ > kMaxSilent) {
      average_ = recent_;
    }
    return Measure(average_, low, high);
  }

  void Reset() { average_.clear(); }

 private:
  static constexpr double kReference = 2500;  // Hz
  static constexpr double kMax = 60;
  static constexpr double kSmoothing = 0.04;       // about 1.6 s
  static constexpr double kRecentSmoothing = 0.1;  // about 0.6 s
  static constexpr double kUnevenness = 0.25;
  static constexpr int kMaxSilent = 32;  // 2 s, longer than pauses in Morse

  static double Measure(const std::vector<double> &power, int low, int high) {
    const int size = power.size();
    // Modulation spreads a little beyond the nominal bandwidth.
    const int margin = std::max(10, (high - low) / 5);
    low = std::max(1, low - margin);
    high = std::min(size - 1, high + margin);
    if (high <= low) return kNoSignal;
    const double noise = NoiseDensity(power, low, high);
    if (noise <= 0) return kNoSignal;

    const int width = high - low + 1;
    double signal = -noise * width;
    for (int i = low; i <= high; i++) signal += power[i];
    // The noise in the band fluctuates, and that of a room or a receiver is
    // not quite flat.
    const double uncertain =
        noise * std::max(3 * std::sqrt(width), kUnevenness * width);
    if (signal < uncertain) return kNoSignal;
    return std::min(kMax, 10 * std::log10(signal / (noise * kReference)));
  }

  /// Noise power per Hz next to the signal, since a receiver's filter removes
  /// the noise further away.
  static double NoiseDensity(const std::vector<double> &power, int low,
                             int high) {
    const int size = power.size();
    const int reach = std::max(300, high - low);
    std::vector<double> bins;
    for (int i = std::max(100, low - reach); i < low; i++)
      bins.push_back(power[i]);
    for (int i = high + 1; i < std::min(size, high + 1 + reach); i++)
      bins.push_back(power[i]);
    if (bins.empty()) return 0;
    std::nth_element(bins.begin(), bins.begin() + bins.size() / 2, bins.end());
    // Leaves out other signals.
    const double limit = 3 * bins[bins.size() / 2];
    double sum = 0;
    int count = 0;
    for (double b : bins) {
      if (b > limit) continue;
      sum += b;
      count++;
    }
    return sum / count;
  }

  std::vector<double> average_, recent_;
  int silent_ = 0;  // spectra without a signal
};

#endif  // FLDIGI_HEADLESS_SNR_METER_H_
