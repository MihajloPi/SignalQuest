// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// Array math for the engine: VOLK, or plain C++ when it is built without it.
#ifndef SIGNALQUEST_DSP_KERNELS_H_
#define SIGNALQUEST_DSP_KERNELS_H_

#include <cstddef>
#include <cstdlib>
#include <new>
#include <vector>

#ifdef SIGNALQUEST_VOLK
#include <volk/volk.h>
#endif

namespace dsp {

/// Memory at addresses that suit the kernels.
template <class T>
struct Allocator {
  typedef T value_type;
  Allocator() = default;
  template <class U>
  Allocator(const Allocator<U> &) {}

  T *allocate(std::size_t count) {
#ifdef SIGNALQUEST_VOLK
    void *memory = volk_malloc(count * sizeof(T), volk_get_alignment());
#else
    void *memory = std::malloc(count * sizeof(T));
#endif
    if (!memory) throw std::bad_alloc();
    return static_cast<T *>(memory);
  }
  void deallocate(T *memory, std::size_t) {
#ifdef SIGNALQUEST_VOLK
    volk_free(memory);
#else
    std::free(memory);
#endif
  }
  template <class U>
  bool operator==(const Allocator<U> &) const {
    return true;
  }
  template <class U>
  bool operator!=(const Allocator<U> &) const {
    return false;
  }
};

typedef std::vector<double, Allocator<double>> Buffer;

/// The plain version, which the tests compare with.
inline double DotProductScalar(const double *a, const double *b,
                               unsigned int size) {
  double sum = 0.0, sum2 = 0.0, sum3 = 0.0, sum4 = 0.0;
  // Separate sums do not wait for each other.
  for (; size > 3; size -= 4, a += 4, b += 4) {
    sum += a[0] * b[0];
    sum2 += a[1] * b[1];
    sum3 += a[2] * b[2];
    sum4 += a[3] * b[3];
  }
  for (; size; --size) sum += (*a++) * (*b++);
  return sum + sum2 + sum3 + sum4;
}

inline double DotProduct(const double *a, const double *b, unsigned int size) {
#ifdef SIGNALQUEST_VOLK
  double sum = 0;
  volk_64f_x2_dot_prod_64f(&sum, a, b, size);
  return sum;
#else
  return DotProductScalar(a, b, size);
#endif
}

/// out[i] = a[i] * b[i]
inline void Multiply(double *out, const double *a, const double *b,
                     unsigned int size) {
#ifdef SIGNALQUEST_VOLK
  volk_64f_x2_multiply_64f(out, a, b, size);
#else
  for (unsigned int i = 0; i < size; i++) out[i] = a[i] * b[i];
#endif
}

}  // namespace dsp

#endif  // SIGNALQUEST_DSP_KERNELS_H_
