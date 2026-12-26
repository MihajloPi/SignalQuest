// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// Phones have several microphones. Android averages them when an app asks for
// one channel. They are at different places, so that some frequencies cancel.
// This takes the better one of two channels.
#ifndef SIGNALQUEST_DSP_CHANNEL_PICKER_H_
#define SIGNALQUEST_DSP_CHANNEL_PICKER_H_

#include <algorithm>

#include "dsp/kernels.h"

namespace dsp {

/// A change would disturb a picture, so short sounds near the other microphone
/// do not count: each channel is judged by its quietest part of some seconds.
class ChannelPicker {
 public:
  void Reset() {
    channel_ = 0;
    filled_ = parts_ = 0;
    for (Level &level : levels_) level = Level();
  }
  int channel() const { return channel_; }

  /// Takes count pairs of samples and writes the chosen ones to out.
  void Process(const float *pairs, int count, int rate, float *out) {
    if (count <= 0) return;
    for (int i = 0; i < 2; ++i) channels_[i].resize(count);
    Deinterleave(channels_[0].data(), channels_[1].data(),
                 reinterpret_cast<const std::complex<float> *>(pairs), count);
    for (int i = 0; i < 2; ++i) {
      // The difference leaves out the hum of a room, which has the most power.
      const float *x = channels_[i].data();
      const int size = count - 1;
      levels_[i].sum +=
          2.0 * (DotProduct(x, x, size) - DotProduct(x, x + 1, size));
    }
    filled_ += count;
    if (filled_ >= rate / 4) {
      for (Level &level : levels_) {
        level.parts[parts_ % kParts] = level.sum / filled_;
        level.sum = 0;
      }
      filled_ = 0;
      ++parts_;
      const int other = 1 - channel_;
      if (parts_ >= kParts && Quietest(other) > kMargin * Quietest(channel_)) {
        channel_ = other;
      }
    }
    std::copy(channels_[channel_].begin(), channels_[channel_].end(), out);
  }

 private:
  /// Quarters of a second.
  static constexpr int kParts = 16;
  /// 4 dB, so that it does not change often.
  static constexpr double kMargin = 2.5;

  struct Level {
    double sum = 0;
    double parts[kParts] = {};
  };

  double Quietest(int channel) const {
    const double *parts = levels_[channel].parts;
    return *std::min_element(parts, parts + kParts);
  }

  FloatBuffer channels_[2];
  Level levels_[2];
  int filled_ = 0;  // samples in the sums
  int parts_ = 0;
  int channel_ = 0;
};

}  // namespace dsp

#endif  // SIGNALQUEST_DSP_CHANNEL_PICKER_H_
