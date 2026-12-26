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
#include "dsp/channel_picker.h"
#include "dsp/decimating_fir.h"
#include "dsp/kernels.h"
#include "dsp/sound_spectrum.h"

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

/// Against the sum that defines a Fourier transform, and at another rate.
static void TestSoundSpectrum() {
  const int size = dsp::SoundSpectrum::kSize;
  std::mt19937 gen(2);
  std::normal_distribution<float> dist(0, 0.01);
  std::vector<float> in(size);
  for (int i = 0; i < size; i++)
    in[i] = 0.3 * sin(2 * M_PI * 1000 * i / size) +
            0.01 * sin(2 * M_PI * 19000.0 * i / size) + dist(gen);
  std::vector<float> db;
  dsp::SoundSpectrum spectrum(
      [&](const float *power) { db.assign(power, power + size / 2); });
  // Whole steps, so that the last spectrum has exactly these samples.
  const int lead = dsp::SoundSpectrum::kStep - size % dsp::SoundSpectrum::kStep;
  const std::vector<float> silence(lead);
  spectrum.Process(silence.data(), lead, size);
  for (int i = 0; i < size; i += 1000) spectrum.Process(&in[i], 1000, size);
  for (int hz : {1, 500, 999, 1000, 1001, 7777, 19000, 19999}) {
    std::complex<double> sum = 0;
    for (int i = 0; i < size; i++) {
      const double x = 2 * M_PI * i / (size - 1);
      sum += in[i] * (0.42 - 0.5 * cos(x) + 0.08 * cos(2 * x)) * 2.0 /
             (double)size * std::polar(1.0, -2 * M_PI * hz * (double)i / size);
    }
    const double want = 10 * log10(std::norm(sum));
    Check(fabs(db[hz] - want) < 0.2, "sound spectrum", hz, db[hz] - want);
  }
  // A Bluetooth microphone can deliver 16 kHz.
  std::vector<float> slow(32000);
  for (size_t i = 0; i < slow.size(); i++)
    slow[i] = 0.3 * sin(2 * M_PI * 3000 * i / 16000);
  spectrum.Process(slow.data(), slow.size(), 16000);
  const int peak = std::max_element(db.begin(), db.end()) - db.begin();
  Check(peak == 3000, "sound spectrum at 16 kHz", 3000, peak);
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

// The stronger channel is taken as it is, also when the hum of a room is
// stronger in the other one. A small difference changes nothing, and neither
// does speech near the other microphone.
static void TestChannelPicker() {
  const int kRate = 48000, kBlock = 960;
  std::mt19937 gen(3);
  std::normal_distribution<double> dist(0, 0.001);
  struct {
    double left, right;
    int channel;
    double speech;
  } const cases[] = {
      {0.1, 0.01, 0, 0}, {0.03, 0.1, 1, 0}, {0.1, 0.12, 0, 0}, {0.1, 0.05, 0, 1}};
  for (const auto &c : cases) {
    dsp::ChannelPicker picker;
    std::vector<float> pairs(2 * kBlock), out(kBlock);
    bool same = true;
    for (int block = 0; block < 500; block++) {  // 10 s
      for (int i = 0; i < kBlock; i++) {
        const double t = double(block * kBlock + i) / kRate;
        const double tone = sin(2 * M_PI * 2400 * t);
        const double hum = 0.2 * sin(2 * M_PI * 50 * t);
        // Words of 0.8 s with pauses of 0.4 s
        const double speech =
            fmod(t, 1.2) < 0.8 ? c.speech * sin(2 * M_PI * 700 * t) : 0;
        pairs[2 * i] = c.left * tone + (c.channel == 1 ? hum : 0) + dist(gen);
        pairs[2 * i + 1] =
            c.right * tone + (c.channel == 0 ? hum : 0) + speech + dist(gen);
      }
      picker.Process(pairs.data(), kBlock, kRate, out.data());
      for (int i = 0; i < kBlock; i++)
        same &= out[i] == pairs[2 * i + picker.channel()];
    }
    Check(picker.channel() == c.channel && same, "channel picker",
          picker.channel(), c.channel);
  }
  for (int size = 0; size < 70; size++) {
    std::vector<Sample> pairs(size);
    for (Sample &s : pairs) s = Sample(dist(gen), dist(gen));
    std::vector<float> a(size), b(size), c(size), d(size);
    dsp::Deinterleave(a.data(), b.data(), pairs.data(), size);
    dsp::DeinterleaveScalar(c.data(), d.data(), pairs.data(), size);
    Check(a == c && b == d, "deinterleave", size, 0);
  }
}

int main(int argc, char **) {
  TestChannelPicker();
  TestCwAfc();
  TestSoundSpectrum();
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

  dsp::ComplexBuffer tone(64);
  dsp::FloatBuffer sound(64);
  for (auto &t : tone) t = std::complex<float>(dist(gen), dist(gen));
  for (float &s : sound) s = dist(gen);
  for (int size = 0; size <= 64; size++)
    Check(
        std::abs(dsp::DotProduct(tone.data(), sound.data(), size) -
                 dsp::DotProductScalar(tone.data(), sound.data(), size)) < 1e-4,
        "complex dot product", size, 0);

  dsp::ComplexBuffer other(64);
  for (auto &t : other) t = std::complex<float>(dist(gen), dist(gen));
  const std::complex<float> step = std::polar(1.0f, 0.3f);
  for (unsigned size = 0; size <= 64; size++) {
    Check(
        std::abs(dsp::DotProduct(tone.data(), other.data(), size) -
                 dsp::DotProductScalar(tone.data(), other.data(), size)) < 1e-4,
        "dot product of complex numbers", size, 0);
    Check(fabs(dsp::DotProduct(sound.data(), sound.data(), size) -
               dsp::DotProductScalar(sound.data(), sound.data(), size)) < 1e-4,
          "float dot product", size, 0);
    dsp::ComplexBuffer got(64), want(64);
    std::complex<float> phase = 1, want_phase = 1;
    dsp::Shift(got.data(), tone.data(), step, &phase, size);
    dsp::ShiftScalar(want.data(), tone.data(), step, &want_phase, size);
    float worst = std::abs(phase - want_phase);
    for (unsigned i = 0; i < size; i++)
      worst = std::max(worst, std::abs(got[i] - want[i]));
    Check(worst < 1e-4, "frequency shift", size, worst);
  }

  dsp::FloatBuffer db(64), want(64);
  for (int size = 0; size <= 64; size++) {
    dsp::PowerDb(db.data(), tone.data(), size);
    dsp::PowerDbScalar(want.data(), tone.data(), size);
    bool same = true;
    for (int i = 0; i < size; i++) same &= fabs(db[i] - want[i]) < 0.01;
    Check(same, "power in dB", size, 0);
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
    dsp::SoundSpectrum spectrum([&](const float *db) { sink = db[1000]; });
    const std::vector<float> step(dsp::SoundSpectrum::kStep, 0.1f);
    const double time = Nanoseconds(300, [&] {
      spectrum.Process(step.data(), step.size(),
                       dsp::SoundSpectrum::kSampleRate);
    });
    printf("sound spectrum: %.2f ms, %.1f ms per second of sound\n", time / 1e6,
           time / 1e6 * dsp::SoundSpectrum::kSampleRate / step.size());
    printf("%s\n", volk_get_machine());
  }
  printf(failures ? "%d failures\n" : "PASS dsp\n", failures);
  return failures != 0;
}
