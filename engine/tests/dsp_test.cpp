// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

// Compares the array math of VOLK with plain C++. With an argument, it also
// measures both.
#include <chrono>
#include <cmath>
#include <complex>
#include <cstdio>
#include <random>
#include <vector>

#include "dsp/decimating_fir.h"
#include "dsp/kernels.h"

typedef std::complex<float> Sample;

static int failures = 0;

static void Check(bool ok, const char *what, int a, int b) {
  if (ok) return;
  failures++;
  printf("FAIL %s %d %d\n", what, a, b);
}

// Every result is the sum over the taps, newest sample first.
static std::vector<Sample> ScalarFir(const std::vector<float> &taps, int step,
                                     const std::vector<Sample> &in) {
  std::vector<Sample> out;
  for (size_t i = 0; i < in.size(); i += step) {
    std::complex<double> sum = 0;
    for (size_t k = 0; k < taps.size() && k <= i; k++)
      sum += std::complex<double>(in[i - k]) * double(taps[k]);
    out.push_back(Sample(sum));
  }
  return out;
}

template <class F>
static double Nanoseconds(int times, F f) {
  const auto start = std::chrono::steady_clock::now();
  for (int i = 0; i < times; i++) f();
  return std::chrono::duration<double, std::nano>(
             std::chrono::steady_clock::now() - start)
             .count() /
         times;
}

int main(int argc, char **) {
  std::mt19937 gen(1);
  std::normal_distribution<double> dist(0, 1);
  std::vector<double> a(5000), b(5000), c(5000);
  for (double &d : a) d = dist(gen);
  for (double &d : b) d = dist(gen);

  // Also sizes and addresses that do not suit the processor.
  for (int size = 0; size < 300; size++)
    for (int offset = 0; offset < 4; offset++) {
      const double *x = &a[offset], *y = &b[2 * offset];
      Check(fabs(dsp::DotProduct(x, y, size) -
                 dsp::DotProductScalar(x, y, size)) < 1e-11,
            "dot product", size, offset);
      dsp::Multiply(&c[offset], x, y, size);
      bool same = true;
      for (int i = 0; i < size; i++) same &= c[offset + i] == x[i] * y[i];
      Check(same, "multiply", size, offset);
    }

  std::vector<Sample> in(10007);
  for (Sample &s : in) s = Sample(dist(gen), dist(gen));
  for (int count : {1, 2, 7, 64, 129})
    for (int step : {1, 2, 5, 48, 200}) {
      std::vector<float> taps(count);
      for (float &t : taps) t = dist(gen) / count;
      const std::vector<Sample> want = ScalarFir(taps, step, in);
      dsp::DecimatingFir fir(taps, step);
      for (int round = 0; round < 2; round++) {  // whole, then in pieces
        std::vector<Sample> got(in.size() + 200);
        size_t n = 0;
        for (size_t at = 0, piece; at < in.size(); at += piece) {
          piece = std::min(round ? 1 + gen() % 600 : in.size(), in.size() - at);
          n += fir.Process(&in[at], piece, &got[n]);
        }
        Check(n == want.size(), "number of results", count, step);
        float worst = 0;
        for (size_t i = 0; i < want.size() && i < n; i++)
          worst = std::max(worst, std::abs(got[i] - want[i]));
        Check(worst < 1e-5f, "decimating filter", count, step);
        fir.Reset();
      }
    }

  if (argc > 1) {
    volatile double sink = 0;
    for (int size : {16, 64, 128, 512}) {
      const double plain = Nanoseconds(200000, [&] {
        sink = sink + dsp::DotProductScalar(&a[1], &b[0], size);
      });
      const double fast = Nanoseconds(
          200000, [&] { sink = sink + dsp::DotProduct(&a[1], &b[0], size); });
      printf("dot product %4d: plain %6.1f ns, VOLK %6.1f ns, %.2fx\n", size,
             plain, fast, plain / fast);
    }
    printf("%s\n", volk_get_machine());
  }
  printf(failures ? "%d failures\n" : "PASS dsp\n", failures);
  return failures != 0;
}
