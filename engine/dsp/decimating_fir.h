// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// Filters complex (IQ) samples and keeps one of every few.
#ifndef SIGNALQUEST_DSP_DECIMATING_FIR_H_
#define SIGNALQUEST_DSP_DECIMATING_FIR_H_

#include <volk/volk.h>

#include <complex>
#include <cstddef>
#include <vector>

namespace dsp {

class DecimatingFir {
 public:
  /// Needs at least one tap, and a decimation of at least 1.
  DecimatingFir(const std::vector<float> &taps, unsigned int decimation);
  ~DecimatingFir();
  DecimatingFir(const DecimatingFir &) = delete;
  DecimatingFir &operator=(const DecimatingFir &) = delete;

  /// Filters size samples and returns the number written to out, which needs
  /// room for size / decimation + 1. Blocks may have any size; in and out may
  /// be the same.
  std::size_t Process(const std::complex<float> *in, std::size_t size,
                      std::complex<float> *out);
  /// Forgets the samples so far.
  void Reset();

 private:
  static const std::size_t kBlock = 4096;

  const std::size_t tap_count_;
  const std::size_t decimation_;
  float *taps_;           // in reverse
  lv_32fc_t *samples_;    // the last tap_count_ - 1 samples, then a new block
  std::size_t skip_ = 0;  // new samples before the next result
};

}  // namespace dsp

#endif  // SIGNALQUEST_DSP_DECIMATING_FIR_H_
