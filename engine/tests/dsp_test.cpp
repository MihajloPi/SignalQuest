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

#include "cw_afc.h"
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

// Dots of 1/15 s, with noise.
static std::vector<double> Morse(double hz, double level, double noise) {
  std::mt19937 gen(2);
  std::normal_distribution<double> dist(0, noise);
  std::vector<double> out(8 * 8000);
  double key = 0;
  for (size_t i = 0; i < out.size(); i++) {
    key += ((i / 533 % 2 ? 0 : level) - key) * 0.03;
    out[i] = key * sin(2 * M_PI * hz * i / 8000) + dist(gen);
  }
  return out;
}

static double Tune(CwAfc *afc, const std::vector<double> &in, double hz) {
  for (size_t i = 0; i + 512 <= in.size(); i += 512)
    hz = afc->Add(&in[i], 512, hz, 8000, 40);
  return hz;
}

// The strongest frequency near 1000 Hz, by the definition of the spectrum.
static double ScalarPeak(const std::vector<double> &in) {
  double best = 0, best_hz = 0;
  for (double hz = 950; hz <= 1050; hz++) {
    std::complex<double> sum = 0;
    for (size_t i = 0; i < in.size(); i++)
      sum += in[i] * std::polar(1.0, -2 * M_PI * hz * i / 8000);
    if (std::norm(sum) > best) best = std::norm(sum), best_hz = hz;
  }
  return best_hz;
}

static void TestCwAfc() {
  for (int offset = -45; offset <= 45; offset += 15) {
    const std::vector<double> in = Morse(1000 + offset, 1, 1);
    CwAfc afc;
    const double found = Tune(&afc, in, 1000);
    Check(fabs(found - ScalarPeak(in)) < 5, "CW frequency", offset, found);
  }
  {
    CwAfc afc;
    Check(Tune(&afc, Morse(1000, 0, 1), 1000) == 1000, "CW noise", 0, 0);
  }
  {
    CwAfc afc;
    afc.SetRange(12.5);  // zoomed: the other station is not meant
    Check(Tune(&afc, Morse(1040, 1, 0.3), 1000) == 1000, "CW range", 0, 0);
  }
  {
    // Stays with a station when another one appears that is a little stronger.
    CwAfc afc;
    std::vector<double> in = Morse(1000, 1, 0.3);
    const std::vector<double> other = Morse(1040, 1.3, 0);
    for (size_t i = in.size() / 2; i < in.size(); i++) in[i] += other[i];
    Check(fabs(Tune(&afc, in, 1000) - 1000) < 5, "CW neighbour", 0, 0);
  }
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
  TestCwAfc();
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
