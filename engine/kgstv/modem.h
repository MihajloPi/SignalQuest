// SPDX-License-Identifier: MIT
// KG-STV, ported from Open KG-STV (Python).
// Copyright (c) 2026 Open KG-STV contributors. MIT licence, see
// app/assets/licenses/open-kgstv.txt.
//
// The audio side: a frequency shift modulator and a streaming receiver.
#ifndef FLDIGI_HEADLESS_KGSTV_MODEM_H_
#define FLDIGI_HEADLESS_KGSTV_MODEM_H_

#include <complex>
#include <cstddef>
#include <cstdint>
#include <deque>
#include <functional>
#include <string>
#include <vector>

#include "kgstv/protocol.h"

namespace kgstv {

constexpr int kSampleRate = 12000;
constexpr int kSamplesPerSymbol = kSampleRate / kBaud;

// Decodes each packet on its own as soon as it has been received, so that
// damaged packets do not affect others.
class Receiver {
 public:
  using FrameCallback = std::function<void(const Frame&)>;

  explicit Receiver(FrameCallback on_frame);

  // Samples at kSampleRate, any level.
  void Process(const double* samples, int count);
  void Reset();

  // Signal quality from 0 to 1.
  double quality() const { return quality_; }

 private:
  using Complex = std::complex<float>;

  // Possible starts of one packet, at neighbouring samples.
  struct Candidate {
    int64_t start;
    float score;
  };

  void ProcessSample(float sample);
  void FindSync();
  // Returns false if more samples are needed.
  bool DecodeGroup(const std::vector<Candidate>& group);
  bool DecodePayload(const Header& header, int64_t start, Bits* bits);
  std::vector<float> DecodeFourLevel(int64_t start, int count, double phase);

  // Values for an absolute sample number.
  const Complex& analytic(int64_t n) const { return analytic_[n - base_]; }
  float soft(int64_t n) const { return soft_[n - base_]; }

  FrameCallback on_frame_;
  std::vector<float> hilbert_;  // The coefficients of the filter,
  std::vector<float> history_;  // and its input.
  size_t history_position_ = 0;
  std::vector<Complex> mixer_;     // One second of 1200 Hz and 1800 Hz.
  std::vector<Complex> analytic_;  // From sample base_ on.
  // For the symbol that starts at each sample: from -1, 1200 Hz, to 1,
  // 1800 Hz.
  std::vector<float> soft_;
  int64_t base_ = 0;
  int64_t next_sync_ = 0;  // The next start to look at.
  std::deque<std::vector<Candidate>> groups_;
  double quality_ = 0;
};

// Frequency modulated audio of a list of packets, with preamble and end.
class Transmitter {
 public:
  // frames must not be empty.
  void Start(const std::vector<Frame>& frames);

  // Fills in up to count samples between -1 and 1. Returns 0 at the end.
  int Read(double* samples, int count);

  double progress() const;

 private:
  std::vector<uint8_t> tones_;  // One per symbol, in steps of 200 Hz.
  size_t position_ = 0;         // In samples.
  double phase_ = 0;
};

// The packets of a picture. rgb has 320 x 240 pixels.
std::vector<Frame> MakeImageFrames(const std::vector<uint8_t>& rgb,
                                   const std::string& callsign, bool four_level,
                                   bool fec, int scale);

}  // namespace kgstv

#endif  // FLDIGI_HEADLESS_KGSTV_MODEM_H_
