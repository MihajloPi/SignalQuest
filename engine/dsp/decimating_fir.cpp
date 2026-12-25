// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#include "dsp/decimating_fir.h"

#include <algorithm>
#include <new>
#include <stdexcept>

namespace dsp {

const std::size_t DecimatingFir::kBlock;

DecimatingFir::DecimatingFir(const std::vector<float> &taps,
                             unsigned int decimation)
    : tap_count_(taps.size()), decimation_(decimation) {
  if (taps.empty() || !decimation)
    throw std::invalid_argument("DecimatingFir needs taps and a decimation");
  const std::size_t alignment = volk_get_alignment();
  taps_ =
      static_cast<float *>(volk_malloc(tap_count_ * sizeof(*taps_), alignment));
  samples_ = static_cast<lv_32fc_t *>(
      volk_malloc((tap_count_ - 1 + kBlock) * sizeof(*samples_), alignment));
  if (!taps_ || !samples_) {
    volk_free(taps_);
    volk_free(samples_);
    throw std::bad_alloc();
  }
  std::reverse_copy(taps.begin(), taps.end(), taps_);
  Reset();
}

DecimatingFir::~DecimatingFir() {
  volk_free(taps_);
  volk_free(samples_);
}

void DecimatingFir::Reset() {
  std::fill(samples_, samples_ + tap_count_ - 1, lv_cmake(0.0f, 0.0f));
  skip_ = 0;
}

std::size_t DecimatingFir::Process(const std::complex<float> *in,
                                   std::size_t size, std::complex<float> *out) {
  std::size_t written = 0;
  while (size) {
    const std::size_t n = std::min(size, kBlock);
    std::copy(in, in + n, samples_ + tap_count_ - 1);
    for (; skip_ < n; skip_ += decimation_)
      volk_32fc_32f_dot_prod_32fc(&out[written++], samples_ + skip_, taps_,
                                  tap_count_);
    skip_ -= n;
    std::copy(samples_ + n, samples_ + n + tap_count_ - 1, samples_);
    in += n;
    size -= n;
  }
  return written;
}

}  // namespace dsp
