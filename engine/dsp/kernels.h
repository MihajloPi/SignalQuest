// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// Array math for the engine: VOLK, or plain C++ when it is built without it.
#ifndef SIGNALQUEST_DSP_KERNELS_H_
#define SIGNALQUEST_DSP_KERNELS_H_

#include <algorithm>
#include <cmath>
#include <complex>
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
typedef std::vector<float, Allocator<float>> FloatBuffer;
typedef std::vector<std::complex<float>, Allocator<std::complex<float>>>
    ComplexBuffer;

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

/// The plain version, which the tests compare with.
inline std::complex<float> DotProductScalar(const std::complex<float> *a,
                                            const float *b, unsigned int size) {
  std::complex<float> sum = 0;
  for (unsigned int i = 0; i < size; i++) sum += a[i] * b[i];
  return sum;
}

inline std::complex<float> DotProduct(const std::complex<float> *a,
                                      const float *b, unsigned int size) {
#ifdef SIGNALQUEST_VOLK
  std::complex<float> sum = 0;
  volk_32fc_32f_dot_prod_32fc(&sum, a, b, size);
  return sum;
#else
  return DotProductScalar(a, b, size);
#endif
}

/// The plain version, which the tests compare with.
inline std::complex<float> DotProductScalar(const std::complex<float> *a,
                                            const std::complex<float> *b,
                                            unsigned int size) {
  std::complex<float> sum = 0;
  for (unsigned int i = 0; i < size; i++) sum += a[i] * b[i];
  return sum;
}

inline std::complex<float> DotProduct(const std::complex<float> *a,
                                      const std::complex<float> *b,
                                      unsigned int size) {
#ifdef SIGNALQUEST_VOLK
  std::complex<float> sum = 0;
  volk_32fc_x2_dot_prod_32fc(&sum, a, b, size);
  return sum;
#else
  return DotProductScalar(a, b, size);
#endif
}

inline float DotProductScalar(const float *a, const float *b,
                              unsigned int size) {
  float sum = 0;
  for (unsigned int i = 0; i < size; i++) sum += a[i] * b[i];
  return sum;
}

inline float DotProduct(const float *a, const float *b, unsigned int size) {
#ifdef SIGNALQUEST_VOLK
  float sum = 0;
  volk_32f_x2_dot_prod_32f(&sum, a, b, size);
  return sum;
#else
  return DotProductScalar(a, b, size);
#endif
}

/// The plain version, which the tests compare with.
inline void ShiftScalar(std::complex<float> *out, const std::complex<float> *in,
                        std::complex<float> step, std::complex<float> *phase,
                        unsigned int size) {
  for (unsigned int i = 0; i < size; i++) {
    out[i] = in[i] * *phase;
    *phase *= step;
  }
}

/// Moves the frequency: multiplies by phase, which turns by step each time.
inline void Shift(std::complex<float> *out, const std::complex<float> *in,
                  std::complex<float> step, std::complex<float> *phase,
                  unsigned int size) {
#ifdef SIGNALQUEST_VOLK
  volk_32fc_s32fc_x2_rotator2_32fc(out, in, &step, phase, size);
#else
  ShiftScalar(out, in, step, phase, size);
#endif
}

/// The plain version, which the tests compare with.
inline void DeinterleaveScalar(float *a, float *b,
                               const std::complex<float> *pairs,
                               unsigned int size) {
  for (unsigned int i = 0; i < size; i++) {
    a[i] = pairs[i].real();
    b[i] = pairs[i].imag();
  }
}

/// Separates the first and the second value of each pair.
inline void Deinterleave(float *a, float *b, const std::complex<float> *pairs,
                         unsigned int size) {
#ifdef SIGNALQUEST_VOLK
  volk_32fc_deinterleave_32f_x2(a, b, pairs, size);
#else
  DeinterleaveScalar(a, b, pairs, size);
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

inline void Multiply(std::complex<float> *out, const std::complex<float> *a,
                     const float *b, unsigned int size) {
#ifdef SIGNALQUEST_VOLK
  volk_32fc_32f_multiply_32fc(out, a, b, size);
#else
  for (unsigned int i = 0; i < size; i++) out[i] = a[i] * b[i];
#endif
}

inline void Multiply(float *out, const float *a, const float *b,
                     unsigned int size) {
#ifdef SIGNALQUEST_VOLK
  volk_32f_x2_multiply_32f(out, a, b, size);
#else
  for (unsigned int i = 0; i < size; i++) out[i] = a[i] * b[i];
#endif
}

/// The plain version, which the tests compare with.
inline void PowerDbScalar(float *out, const std::complex<float> *in,
                          unsigned int size) {
  for (unsigned int i = 0; i < size; i++) {
    out[i] = 10 * std::log10(std::max(1e-20f, std::norm(in[i])));
  }
}

/// 10 * log10(|in[i]|^2), but at least -200.
inline void PowerDb(float *out, const std::complex<float> *in,
                    unsigned int size) {
#ifdef SIGNALQUEST_VOLK
  volk_32fc_magnitude_squared_32f(out, in, size);
  volk_32f_log2_32f(out, out, size);
  volk_32f_s32f_multiply_32f(out, out, 3.0102999566f, size);
  for (unsigned int i = 0; i < size; i++) out[i] = std::max(-200.0f, out[i]);
#else
  PowerDbScalar(out, in, size);
#endif
}

}  // namespace dsp

#endif  // SIGNALQUEST_DSP_KERNELS_H_
