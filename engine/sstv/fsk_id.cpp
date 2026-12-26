// Copyright (C) 2026 MihajloPi and SignalQuest contributors
// SPDX-License-Identifier: GPL-3.0-or-later

#include "sstv/fsk_id.h"

#include <algorithm>
#include <cctype>
#include <cmath>
#include <utility>

namespace sstv {
namespace {

constexpr double kRate = 11025;
constexpr double kOneHz = 1900;
constexpr double kZeroHz = 2100;
constexpr double kBitSteps = 0.022 * kRate / 22;
// Zero is sent for 100 ms before the first bit.
constexpr int kPauseBits = 4;
// A start bit and the character 0x2a, lowest bit first.
constexpr int kStart[] = {1, 0, 1, 0, 1, 0, 1};
constexpr int kStartBits = 7;
constexpr int kEnd = 0x01;
constexpr int kMaxLength = 16;
constexpr float kGoodMatch = 0.35;
// The beginning of a bit contains the most echo of the one before.
constexpr int kSkipped = 2;
// The receiver notices the end of a picture a few lines late.
constexpr double kStepsPerSecond = kRate / 22;
constexpr int64_t kEarliest = 2 * kStepsPerSecond;
constexpr int64_t kLatest = 2 * kStepsPerSecond;

std::complex<float> Turn(double hz, double samples) {
  const double angle = -2 * M_PI * std::fmod(hz * samples / kRate, 1.0);
  return std::complex<float>(std::cos(angle), std::sin(angle));
}

}  // namespace

FskIdDecoder::FskIdDecoder(Callback on_callsign)
    : on_callsign_(std::move(on_callsign)),
      block_(kStep),
      one_tone_(kStep),
      zero_tone_(kStep),
      one_(kHistory),
      zero_(kHistory) {
  for (int i = 0; i < kStep; ++i) {
    one_tone_[i] = Turn(kOneHz, i);
    zero_tone_[i] = Turn(kZeroHz, i);
  }
  Reset();
}

void FskIdDecoder::Reset() {
  filled_ = 0;
  steps_ = 0;
  one_phase_ = zero_phase_ = 1;
  std::fill(one_.begin(), one_.end(), 0);
  std::fill(zero_.begin(), zero_.end(), 0);
  starts_.clear();
  expected_from_ = expected_to_ = 0;
  last_match_ = match_before_ = 0;
}

void FskIdDecoder::Expect() {
  expected_from_ = steps_ - kEarliest;
  expected_to_ = steps_ + kLatest;
}

void FskIdDecoder::Process(const double* samples, int count) {
  for (int i = 0; i < count; ++i) {
    block_[filled_++] = samples[i];
    if (filled_ == kStep) {
      filled_ = 0;
      Measure();
    }
  }
}

void FskIdDecoder::Measure() {
  const int at = steps_ % kHistory;
  one_[at] =
      one_phase_ * dsp::DotProduct(one_tone_.data(), block_.data(), kStep);
  zero_[at] =
      zero_phase_ * dsp::DotProduct(zero_tone_.data(), block_.data(), kStep);
  ++steps_;
  one_phase_ = Turn(kOneHz, static_cast<double>(steps_) * kStep);
  zero_phase_ = Turn(kZeroHz, static_cast<double>(steps_) * kStep);

  // The best match of the start is where it decreases again.
  const int64_t start = steps_ - std::ceil((kStartBits + 1) * kBitSteps);
  if (start < kPauseBits * kBitSteps + kStep) return;
  const float match = MatchStart(start);
  if (last_match_ > kGoodMatch && last_match_ >= match &&
      last_match_ > match_before_) {
    starts_.push_back({start - 1, last_match_});
  }
  match_before_ = last_match_;
  last_match_ = match;
  if (steps_ % 32 == 0 && !starts_.empty()) TryToDecode();
}

FskIdDecoder::Bit FskIdDecoder::Energy(double start, int size) const {
  std::complex<float> one = 0;
  std::complex<float> zero = 0;
  const int64_t first = std::llround(start);
  for (int64_t i = first + kSkipped; i < first + size; ++i) {
    one += one_[i % kHistory];
    zero += zero_[i % kHistory];
  }
  return {std::norm(one), std::norm(zero)};
}

float FskIdDecoder::MatchStart(int64_t start) const {
  float sum = 0;
  for (int bit = -kPauseBits; bit < kStartBits; ++bit) {
    const Bit energy = Energy(start + bit * kBitSteps, kBitSteps);
    const float value =
        (energy.one - energy.zero) / (energy.one + energy.zero + 1e-20f);
    sum += bit >= 0 && kStart[bit] ? value : -value;
  }
  return sum / (kPauseBits + kStartBits);
}

bool FskIdDecoder::Decode(double start, float echo,
                          std::string* callsign) const {
  callsign->clear();
  int sum = 0;
  bool ended = false;
  double at = start + kStartBits * kBitSteps;
  Bit before = Energy(at - kBitSteps, kBitSteps);
  while (true) {
    if (at + 6 * kBitSteps + 1 > steps_) return false;  // Not complete yet.
    int code = 0;
    for (int bit = 0; bit < 6; ++bit, at += kBitSteps) {
      const Bit energy = Energy(at, kBitSteps);
      if (energy.one - echo * before.one > energy.zero - echo * before.zero) {
        code |= 1 << bit;
      }
      before = energy;
    }
    if (ended) return code == sum;
    if (code == kEnd) {
      if (callsign->size() < 3) return false;
      ended = true;
      continue;
    }
    // Only what callsigns contain, so that noise is not taken for one.
    const char c = static_cast<char>(code + 0x20);
    if (!std::isalnum(c) && c != '/' && c != '-') return false;
    if (callsign->size() == kMaxLength) return false;
    *callsign += c;
    sum ^= code;
  }
}

void FskIdDecoder::TryToDecode() {
  std::string callsign;
  std::sort(starts_.begin(), starts_.end(),
            [](const Start& a, const Start& b) { return a.match > b.match; });
  for (const Start& start : starts_) {
    if (start.step < expected_from_ || start.step > expected_to_) continue;
    for (const float echo : {0.0f, 0.15f, 0.3f, 0.5f}) {
      for (const int shift : {0, 1, -1, 2, -2}) {
        if (!Decode(start.step + shift, echo, &callsign)) continue;
        if (std::none_of(callsign.begin(), callsign.end(), ::isdigit) ||
            std::none_of(callsign.begin(), callsign.end(), ::isalpha)) {
          continue;
        }
        starts_.clear();
        expected_to_ = 0;
        on_callsign_(callsign);
        return;
      }
    }
  }
  // The longest identification takes 20 characters.
  const int64_t oldest = steps_ - static_cast<int64_t>(20 * 6 * kBitSteps);
  starts_.erase(std::remove_if(starts_.begin(), starts_.end(),
                               [oldest](const Start& start) {
                                 return start.step < oldest;
                               }),
                starts_.end());
}

}  // namespace sstv
